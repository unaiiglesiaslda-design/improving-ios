import Foundation
import LocalAuthentication
import Observation
import SwiftUI
#if os(iOS)
import UIKit
#endif

#if os(iOS)
/// Hosts `AppPrivacyAndLockOverlayView` in a dedicated top-level `UIWindow` (`windowLevel = .alert + 1`)
/// so presented SwiftUI `.sheet`, `.fullScreenCover`, and `UIAlertController` modals NEVER render above
/// the App Switcher privacy blur or Face ID lock wall (OWASP MASVS-AUTH-2 / MASVS-STORAGE-2).
@MainActor
final class PrivacyShieldWindowPresenter {
    static let shared = PrivacyShieldWindowPresenter()
    private var shieldWindow: UIWindow?
    private var hostingController: UIHostingController<AppPrivacyAndLockOverlayView>?

    func update(visible: Bool, lockManager: AppBiometricLockManager) {
        if visible {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            guard let scene = scenes.first(where: { $0.activationState == .foregroundActive || $0.activationState == .foregroundInactive })
                    ?? scenes.first else {
                return
            }
            if shieldWindow == nil || shieldWindow?.windowScene !== scene {
                let win = UIWindow(windowScene: scene)
                win.windowLevel = .alert + 1
                win.backgroundColor = .clear
                win.accessibilityViewIsModal = true
                let host = UIHostingController(rootView: AppPrivacyAndLockOverlayView(lockManager: lockManager))
                host.view.backgroundColor = .clear
                win.rootViewController = host
                self.shieldWindow = win
                self.hostingController = host
            } else {
                hostingController?.rootView = AppPrivacyAndLockOverlayView(lockManager: lockManager)
            }
            shieldWindow?.isHidden = false
            shieldWindow?.makeKeyAndVisible()
        } else {
            let scene = shieldWindow?.windowScene
            shieldWindow?.isHidden = true
            shieldWindow?.resignKey()
            if let mainWindow = scene?.windows.first(where: { $0 !== shieldWindow && !$0.isHidden }) {
                mainWindow.makeKey()
            }
        }
    }
}
#endif

/// Biometric / Device-Passcode App Lock & App Switcher Privacy Shield manager (OWASP MASVS-AUTH-2 / MASVS-STORAGE-2).
/// - Persists lightweight boot flags in `UserDefaults` + Keychain sentinel so the lock screen
///   engages synchronously BEFORE any medical/biometric view renders on cold launch and resists plist tampering.
/// - Uses Apple's `LAContext` with `.deviceOwnerAuthentication` (Face ID / Touch ID with automatic iOS passcode fallback).
@MainActor
@Observable
final class AppBiometricLockManager {
    static let shared = AppBiometricLockManager()

    private static let biometricLockKey = "improving_security_biometric_lock_v1"
    private static let biometricLockKeychainAccount = "biometric_lock_enabled_sentinel_v1"
    private static let privacyBlurKey = "improving_security_privacy_blur_v1"

    var isBiometricLockEnabled: Bool = false {
        didSet {
            UserDefaults.standard.set(isBiometricLockEnabled, forKey: Self.biometricLockKey)
            if isBiometricLockEnabled {
                KeychainSecretStore.saveString("1", account: Self.biometricLockKeychainAccount)
            } else {
                KeychainSecretStore.delete(account: Self.biometricLockKeychainAccount)
                isLocked = false
                lastAuthError = nil
            }
        }
    }

    /// Enabled by default so iOS never captures sensitive blood-lab, journal, or biometric screens in the App Switcher snapshot!
    var isPrivacyBlurEnabled: Bool = true {
        didSet {
            UserDefaults.standard.set(isPrivacyBlurEnabled, forKey: Self.privacyBlurKey)
        }
    }

    var isLocked: Bool = false {
        didSet { syncShieldWindow() }
    }
    var isAppObscuredForSwitcher: Bool = false {
        didSet { syncShieldWindow() }
    }
    var isAuthenticating: Bool = false
    var lastAuthError: String? = nil

    @ObservationIgnored private var backgroundedAt: Date? = nil
    @ObservationIgnored private var lastSuccessfulUnlockAt: Date = .distantPast
    /// Brief 2-second grace after unlocking so iOS system Face ID sheet `.inactive` -> `.active` transitions never loop!
    private let postUnlockGraceSeconds: TimeInterval = 2.0

    init() {
        let defaultsLock = UserDefaults.standard.bool(forKey: Self.biometricLockKey)
        let keychainLock = KeychainSecretStore.loadString(account: Self.biometricLockKeychainAccount) == "1"
        let lockEnabled = defaultsLock || keychainLock
        let blurEnabled: Bool = {
            if UserDefaults.standard.object(forKey: Self.privacyBlurKey) == nil {
                return true
            }
            return UserDefaults.standard.bool(forKey: Self.privacyBlurKey)
        }()
        self.isBiometricLockEnabled = lockEnabled
        self.isPrivacyBlurEnabled = blurEnabled
        self.isLocked = lockEnabled
        if lockEnabled && !defaultsLock {
            UserDefaults.standard.set(true, forKey: Self.biometricLockKey)
        }
    }

    func syncShieldWindow() {
        #if os(iOS)
        PrivacyShieldWindowPresenter.shared.update(
            visible: isLocked || isAppObscuredForSwitcher,
            lockManager: self
        )
        #endif
    }

    @ObservationIgnored private var cachedBiometryType: LABiometryType? = nil
    @ObservationIgnored private var cachedCanEvaluateDeviceAuth: Bool? = nil

    private func refreshBiometryCapabilitiesIfNeeded(force: Bool = false) {
        if !force && cachedBiometryType != nil && cachedCanEvaluateDeviceAuth != nil { return }
        let ctx = LAContext()
        var err: NSError?
        _ = ctx.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &err)
        cachedBiometryType = ctx.biometryType
        var authErr: NSError?
        cachedCanEvaluateDeviceAuth = ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authErr)
    }

    var biometryDisplayName: String {
        refreshBiometryCapabilitiesIfNeeded()
        switch cachedBiometryType ?? .none {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return "Código / Biometría"
        }
    }

    var biometrySystemImage: String {
        refreshBiometryCapabilitiesIfNeeded()
        switch cachedBiometryType ?? .none {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.shield.fill"
        }
    }

    var canEvaluateDeviceAuthentication: Bool {
        refreshBiometryCapabilitiesIfNeeded()
        return cachedCanEvaluateDeviceAuth ?? false
    }

    func syncFromStore(biometricEnabled: Bool, privacyBlurEnabled: Bool) {
        if isBiometricLockEnabled != biometricEnabled {
            isBiometricLockEnabled = biometricEnabled
        }
        if isPrivacyBlurEnabled != privacyBlurEnabled {
            isPrivacyBlurEnabled = privacyBlurEnabled
        }
    }

    func handleScenePhaseChange(_ newPhase: ScenePhase) {
        switch newPhase {
        case .active:
            isAppObscuredForSwitcher = false
            if isBiometricLockEnabled {
                if let bgAt = backgroundedAt {
                    backgroundedAt = nil
                    // Lock immediately whenever the app truly went to background (unless we just unlocked during Face ID sheet)
                    if Date().timeIntervalSince(lastSuccessfulUnlockAt) > postUnlockGraceSeconds,
                       Date().timeIntervalSince(bgAt) >= 0.4 {
                        isLocked = true
                    }
                }
                if isLocked && !isAuthenticating {
                    Task { await authenticateToUnlock() }
                }
            }
        case .inactive:
            // Show blur shield during App Switcher & Control Center previews (unless Face ID prompt itself caused `.inactive`)
            if isPrivacyBlurEnabled && !isAuthenticating {
                isAppObscuredForSwitcher = true
            }
        case .background:
            if isPrivacyBlurEnabled {
                isAppObscuredForSwitcher = true
            }
            if isBiometricLockEnabled {
                backgroundedAt = Date()
                isLocked = true
            }
        @unknown default:
            break
        }
    }

    /// Requests biometric/passcode verification before enabling or disabling the app lock in Settings
    /// so an unauthorized person holding an unlocked phone cannot silently turn off Face ID protection!
    func verifyOwnerIdentity(reason: String) async -> Bool {
        let ctx = LAContext()
        ctx.localizedCancelTitle = "Cancelar"
        var authErr: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &authErr) else {
            lastAuthError = "Configura Face ID, Touch ID o un código en Ajustes de iOS para activar el bloqueo."
            return false
        }
        isAuthenticating = true
        lastAuthError = nil
        defer { isAuthenticating = false }
        do {
            let ok = try await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
            if ok {
                lastSuccessfulUnlockAt = Date()
            }
            return ok
        } catch let err as LAError {
            if err.code != .userCancel && err.code != .appCancel && err.code != .systemCancel {
                lastAuthError = "No se pudo verificar tu identidad. Inténtalo de nuevo."
            }
            return false
        } catch {
            lastAuthError = "Error al verificar identidad."
            return false
        }
    }

    func authenticateToUnlock() async {
        guard isBiometricLockEnabled, isLocked, !isAuthenticating else { return }
        let ok = await verifyOwnerIdentity(reason: "Desbloquea Improving para proteger tus datos médicos y biométricos.")
        if ok {
            isLocked = false
            isAppObscuredForSwitcher = false
            lastAuthError = nil
        }
    }
}

/// Full-screen opaque blurred shield shown in iOS App Switcher (`.inactive`/`.background`)
/// and interactive Face ID / Touch ID unlock wall when `AppBiometricLockManager.isLocked` is true.
struct AppPrivacyAndLockOverlayView: View {
    var lockManager: AppBiometricLockManager

    var body: some View {
        ZStack {
            Rectangle()
                .fill(.ultraThinMaterial)
                .ignoresSafeArea()

            LinearGradient(
                colors: [
                    Color(hex: 0x0B0F17).opacity(0.92),
                    Color(hex: 0x0F172A).opacity(0.96)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: 18) {
                ZStack {
                    Circle()
                        .fill(Color(hex: 0x10B981).opacity(0.16))
                        .frame(width: 84, height: 84)
                    Circle()
                        .strokeBorder(Color(hex: 0x10B981).opacity(0.45), lineWidth: 1.5)
                        .frame(width: 84, height: 84)
                    Image(systemName: lockManager.isLocked ? lockManager.biometrySystemImage : "lock.shield.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundColor(Color(hex: 0x34D399))
                }

                VStack(spacing: 6) {
                    Text("Improving")
                        .font(ImprovingFont.displayLarge(24))
                        .fontWeight(.bold)
                        .foregroundColor(.white)

                    Text(
                        lockManager.isLocked
                            ? "Tus datos médicos y biométricos están protegidos"
                            : "Vista protegida"
                    )
                    .font(ImprovingFont.caption(13.5))
                    .foregroundColor(.white.opacity(0.72))
                    .multilineTextAlignment(.center)
                }

                if lockManager.isLocked {
                    Button {
                        Task { await lockManager.authenticateToUnlock() }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: lockManager.biometrySystemImage)
                                .font(.system(size: 16, weight: .semibold))
                            Text(lockManager.isAuthenticating ? "Verificando…" : "Desbloquear con \(lockManager.biometryDisplayName)")
                                .font(ImprovingFont.body(15))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(.black)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(Color(hex: 0x34D399)))
                    }
                    .disabled(lockManager.isAuthenticating)
                    .padding(.top, 6)

                    if let err = lockManager.lastAuthError {
                        Text(err)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(Color(hex: 0xFCA5A5))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                }
            }
            .padding(24)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(lockManager.isLocked ? "Improving bloqueado" : "Pantalla protegida")
    }
}
