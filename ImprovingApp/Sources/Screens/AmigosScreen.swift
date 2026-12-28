import AuthenticationServices
import CoreImage.CIFilterBuiltins
import SwiftUI
import UIKit

// MARK: - Amigos Tab (Cross-Wearable Friends, Circles & 1v1 Challenges — v1.17.1)

private enum AmigosSubTab: String, CaseIterable, Identifiable {
    case amigos = "Amigos"
    case grupos = "Grupos"
    case retos = "Retos"
    var id: String { rawValue }
}

struct AmigosScreen: View {
    var store: ImprovingStore

    var body: some View {
        let friends = store.friendsService
        ZStack {
            BevelColors.canvas.ignoresSafeArea()
            if friends.showLinkPasswordResetFlow {
                AmigosLinkPasswordResetView(store: store, friends: friends)
            } else if friends.requiresMfaVerification {
                AmigosMfaChallengeView(store: store, friends: friends)
            } else if friends.isSignedIn {
                AmigosAuthenticatedHubView(store: store, friends: friends)
            } else {
                AmigosAuthOnboardingView(store: store, friends: friends)
            }
        }
    }
}

// MARK: - Deep-Link Password Reset View (improving://auth-callback#type=recovery)

private struct AmigosLinkPasswordResetView: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""

    private var passwordsMatch: Bool { !newPassword.isEmpty && newPassword == confirmPassword }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Nueva contraseña")
                    .font(ImprovingFont.displayLarge(28))
                    .foregroundColor(BevelColors.textPrimary)
                    .padding(.top, 12)

                if let err = friends.errorMessage {
                    AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                }
                if let msg = friends.statusBanner {
                    AmigosBannerView(text: msg, isError: false) { friends.statusBanner = nil }
                }

                BevelCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 13) {
                        HStack(spacing: 10) {
                            Image(systemName: "key.fill")
                                .font(.system(size: 22, weight: .bold))
                                .foregroundColor(BevelColors.emeraldEnd)
                                .frame(width: 44, height: 44)
                                .background(Circle().fill(BevelColors.greenSoftBg))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Enlace verificado")
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Elige una nueva contraseña segura para tu cuenta.")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        SecureField("Nueva contraseña (mín. 8 caracteres)", text: $newPassword)
                            .textContentType(.newPassword)
                            .font(ImprovingFont.body(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                        if !newPassword.isEmpty {
                            PasswordStrengthMeterView(evaluation: ImprovingFriendsService.evaluatePasswordStrength(newPassword))
                        }

                        SecureField("Repite la nueva contraseña", text: $confirmPassword)
                            .textContentType(.newPassword)
                            .font(ImprovingFont.body(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                        if !confirmPassword.isEmpty && !passwordsMatch {
                            Text("Las contraseñas no coinciden.")
                                .font(ImprovingFont.microLabel(11))
                                .foregroundColor(BevelColors.coralHigh)
                        }

                        Button {
                            AppHaptics.mediumImpact()
                            Task {
                                let ok = await friends.finishLinkPasswordReset(newPassword: newPassword, store: store)
                                if ok {
                                    AppHaptics.success()
                                    newPassword = ""
                                    confirmPassword = ""
                                }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                Text("Guardar contraseña y entrar")
                                    .font(ImprovingFont.cardTitle(15))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .disabled(friends.isAuthBusy || !passwordsMatch)
                        .buttonStyle(.plain)

                        Button("Cancelar") {
                            friends.cancelLinkPasswordReset()
                        }
                        .font(ImprovingFont.caption(13))
                        .foregroundColor(BevelColors.textSecondary)
                        .frame(maxWidth: .infinity)
                    }
                    .padding(16)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - 2FA (AAL2) Sign-In Verification Gate

private struct AmigosMfaChallengeView: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var totpCode: String = ""

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                Text("Verificación 2FA")
                    .font(ImprovingFont.displayLarge(28))
                    .foregroundColor(BevelColors.textPrimary)
                    .padding(.top, 12)

                if let err = friends.errorMessage {
                    AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                }

                BevelCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            Image(systemName: "lock.shield.fill")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(BevelColors.emeraldEnd)
                                .frame(width: 48, height: 48)
                                .background(Circle().fill(BevelColors.greenSoftBg))
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Introduce tu código de 6 dígitos")
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(friends.session?.email ?? "Cuenta protegida con doble factor")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }

                        Text("Abre tu app Contraseñas de Apple, Google Authenticator o 1Password y escribe el código temporal de Improving para desbloquear tu sesión (AAL2).")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)

                        TextField("000000", text: $totpCode)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .multilineTextAlignment(.center)
                            .font(ImprovingFont.metricHero(28))
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.cardSubtle))

                        Button {
                            AppHaptics.mediumImpact()
                            Task {
                                let ok = await friends.verifyMfaSignIn(code: totpCode, store: store)
                                if ok {
                                    AppHaptics.success()
                                    totpCode = ""
                                }
                            }
                        } label: {
                            HStack(spacing: 8) {
                                if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                Text("Verificar y entrar")
                                    .font(ImprovingFont.cardTitle(15))
                                    .foregroundColor(.white)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .disabled(friends.isAuthBusy || totpCode.filter(\.isNumber).count < 6)
                        .buttonStyle(.plain)

                        Button {
                            Task { await friends.signOut() }
                        } label: {
                            Text("Cancelar y cerrar sesión")
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(BevelColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.top, 4)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(18)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
    }
}

// MARK: - Unauthenticated Onboarding & Email Verification

private struct AmigosAuthOnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var isSignUpMode: Bool = true
    @State private var displayName: String = ""
    @State private var email: String = ""
    @State private var password: String = ""
    @State private var otpCode: String = ""
    @State private var didSeedName: Bool = false
    @State private var pendingAppleNonce: String = ""
    @State private var showPasswordRecoverySheet: Bool = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center) {
                    Text("Amigos")
                        .font(ImprovingFont.displayLarge(28))
                        .foregroundColor(BevelColors.textPrimary)
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "lock.shield.fill")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Privacidad RLS")
                            .font(ImprovingFont.microLabel(10.5))
                    }
                    .foregroundColor(BevelColors.emeraldEnd)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(BevelColors.greenSoftBg))
                }
                .padding(.top, 8)

                // Cross-wearable value hero card
                BevelCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(spacing: 12) {
                            ZStack {
                                Circle()
                                    .fill(
                                        LinearGradient(
                                            colors: [BevelColors.emeraldStart, BevelColors.skyBlue],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .frame(width: 46, height: 46)
                                Image(systemName: "person.2.fill")
                                    .font(.system(size: 20, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Entrena unido, lleven el reloj que lleven")
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text("Compara recuperación, sueño, esfuerzo y retos 1v1 entre WHOOP, Apple Watch y Helio Strap.")
                                    .font(ImprovingFont.body(12.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }

                        HStack(spacing: 6) {
                            wearableChip("WHOOP 4.0 / 5.0", color: BevelColors.emeraldEnd)
                            wearableChip("Apple Watch", color: BevelColors.skyBlue)
                            wearableChip("Helio Strap", color: BevelColors.amberStart)
                        }

                        VStack(alignment: .leading, spacing: 7) {
                            privacyBullet("Solo por invitación", detail: "Añade amigos con tu código privado IMPR-XXXXX, sin búsquedas públicas.")
                            privacyBullet("Tú decides qué se ve", detail: "Activa o apaga cada métrica (sueño, recuperación, pasos, VFC) cuando quieras.")
                            privacyBullet("Modo Sigilo en 1 toque", detail: "Oculta todos tus datos en servidor al instante sin salir de tus grupos.")
                        }
                    }
                    .padding(16)
                }

                if let err = friends.errorMessage {
                    AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                }
                if let msg = friends.statusBanner {
                    AmigosBannerView(text: msg, isError: false) { friends.statusBanner = nil }
                }

                if let pendingEmail = friends.pendingConfirmationEmail {
                    confirmationCard(pendingEmail: pendingEmail)
                } else {
                    credentialsCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .onAppear {
            if !didSeedName {
                didSeedName = true
                let existing = store.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !existing.isEmpty { displayName = existing }
            }
        }
    }

    private func wearableChip(_ text: String, color: Color) -> some View {
        Text(text)
            .font(ImprovingFont.microLabel(10))
            .foregroundColor(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(color.opacity(0.14)))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
    }

    private func privacyBullet(_ title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "checkmark.shield.fill")
                .font(.system(size: 13))
                .foregroundColor(BevelColors.emeraldEnd)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.semibold)
                    .foregroundColor(BevelColors.textPrimary)
                Text(detail)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(BevelColors.textSecondary)
            }
        }
    }

    private var credentialsCard: some View {
        BevelCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 6) {
                    modeSegmentButton(title: "Crear cuenta", selected: isSignUpMode) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            isSignUpMode = true
                            friends.errorMessage = nil
                        }
                    }
                    modeSegmentButton(title: "Iniciar sesión", selected: !isSignUpMode) {
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.85)) {
                            isSignUpMode = false
                            friends.errorMessage = nil
                        }
                    }
                }
                .padding(4)
                .background(Capsule().fill(BevelColors.cardSubtle))

                if isSignUpMode {
                    VStack(alignment: .leading, spacing: 5) {
                        Text("NOMBRE VISIBLE")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.textMuted)
                        TextField("Tu nombre o apodo", text: $displayName)
                            .textInputAutocapitalization(.words)
                            .autocorrectionDisabled()
                            .font(ImprovingFont.body(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 11)
                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                    }
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("CORREO ELECTRÓNICO")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    TextField("nombre@correo.com", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text("CONTRASEÑA")
                        .font(ImprovingFont.microLabel(10))
                        .foregroundColor(BevelColors.textMuted)
                    SecureField(isSignUpMode ? "Mínimo 8 caracteres (letras + número)" : "Tu contraseña", text: $password)
                        .textContentType(isSignUpMode ? .newPassword : .password)
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 11)
                        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                }

                if isSignUpMode && !password.isEmpty {
                    PasswordStrengthMeterView(evaluation: ImprovingFriendsService.evaluatePasswordStrength(password))
                }

                if !isSignUpMode {
                    HStack {
                        Spacer()
                        Button("¿Olvidaste tu contraseña?") {
                            AppHaptics.selection()
                            showPasswordRecoverySheet = true
                        }
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.skyBlue)
                    }
                }

                Button {
                    AppHaptics.mediumImpact()
                    Task {
                        if isSignUpMode {
                            await friends.signUp(email: email, password: password, displayName: displayName, store: store)
                        } else {
                            let fallback = displayName.isEmpty ? store.userProfile.fullName : displayName
                            await friends.signIn(email: email, password: password, fallbackDisplayName: fallback, store: store)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if friends.isAuthBusy {
                            ProgressView().tint(.white).scaleEffect(0.85)
                        }
                        Text(isSignUpMode ? "Crear mi perfil de Amigos" : "Entrar a Amigos")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(.white)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(
                        Capsule().fill(
                            LinearGradient(
                                colors: [BevelColors.emeraldEnd, BevelColors.bioTeal],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                    )
                }
                .disabled(friends.isAuthBusy)
                .buttonStyle(.plain)

                HStack(spacing: 10) {
                    Rectangle().fill(BevelColors.divider).frame(height: 1)
                    Text("o continúa con")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.textMuted)
                    Rectangle().fill(BevelColors.divider).frame(height: 1)
                }
                .padding(.vertical, 2)

                SignInWithAppleButton(.continue) { request in
                    let rawNonce = ImprovingFriendsService.generateRandomNonce()
                    pendingAppleNonce = rawNonce
                    request.requestedScopes = [.fullName, .email]
                    request.nonce = ImprovingFriendsService.sha256Hex(rawNonce)
                } onCompletion: { result in
                    handleAppleSignInResult(result)
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .id(colorScheme)
                .frame(height: 46)
                .clipShape(Capsule())
                .disabled(friends.isAuthBusy)
            }
            .padding(16)
        }
        .sheet(isPresented: $showPasswordRecoverySheet) {
            PasswordRecoverySheet(store: store, friends: friends, initialEmail: email)
        }
    }

    private func handleAppleSignInResult(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8) else {
                friends.errorMessage = "No se pudo obtener el token de identidad de Apple."
                return
            }
            let nonce = pendingAppleNonce
            pendingAppleNonce = ""
            let appleFullName: String? = {
                guard let comps = credential.fullName else { return nil }
                let joined = [comps.givenName, comps.familyName]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                    .joined(separator: " ")
                return joined.isEmpty ? nil : joined
            }()
            Task {
                await friends.signInWithApple(
                    idToken: idToken,
                    rawNonce: nonce,
                    appleFullName: appleFullName,
                    store: store
                )
            }
        case .failure(let error):
            if let asErr = error as? ASAuthorizationError, asErr.code == .canceled {
                return
            }
            friends.errorMessage = "Error con Iniciar sesión con Apple: \(error.localizedDescription)"
        }
    }

    private func confirmationCard(pendingEmail: String) -> some View {
        BevelCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Image(systemName: "envelope.badge.shield.half.filled")
                        .font(.system(size: 24))
                        .foregroundColor(BevelColors.skyBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Confirma tu correo")
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(pendingEmail)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                Text("Abre el enlace de confirmación que hemos enviado a tu bandeja (revisa spam) o pega el código de 6 dígitos si aparece en el correo.")
                    .font(ImprovingFont.body(12.5))
                    .foregroundColor(BevelColors.textSecondary)

                HStack(spacing: 8) {
                    TextField("Código 6 dígitos (opcional)", text: $otpCode)
                        .keyboardType(.numberPad)
                        .font(ImprovingFont.body(14))
                        .foregroundColor(BevelColors.textPrimary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))

                    Button {
                        AppHaptics.mediumImpact()
                        Task {
                            await friends.verifyEmailOtp(
                                email: pendingEmail,
                                code: otpCode,
                                fallbackDisplayName: friends.pendingDisplayName ?? displayName,
                                store: store
                            )
                        }
                    } label: {
                        Text("Verificar")
                            .font(ImprovingFont.caption(13))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(Capsule().fill(BevelColors.skyBlue))
                    }
                    .disabled(friends.isAuthBusy || otpCode.trimmingCharacters(in: .whitespaces).count < 6)
                    .buttonStyle(.plain)
                }

                if !password.isEmpty {
                    Button {
                        AppHaptics.mediumImpact()
                        Task {
                            await friends.signIn(
                                email: pendingEmail,
                                password: password,
                                fallbackDisplayName: friends.pendingDisplayName ?? displayName,
                                store: store
                            )
                        }
                    } label: {
                        HStack(spacing: 6) {
                            if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.8) }
                            Text("Ya pulsé el enlace · Entrar ahora")
                                .font(ImprovingFont.cardTitle(14.5))
                                .foregroundColor(.white)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                    .disabled(friends.isAuthBusy)
                    .buttonStyle(.plain)
                }

                HStack {
                    Button("Reenviar correo") {
                        Task { await friends.resendConfirmationEmail(email: pendingEmail) }
                    }
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.skyBlue)

                    Spacer()

                    Button("Cambiar correo") {
                        friends.clearPendingConfirmation()
                        isSignUpMode = false
                    }
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(BevelColors.textSecondary)
                }
            }
            .padding(16)
        }
    }

    private func modeSegmentButton(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(ImprovingFont.caption(13))
                .fontWeight(selected ? .bold : .medium)
                .foregroundColor(selected ? .white : BevelColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Capsule().fill(selected ? BevelColors.floatingDarkButton : .clear))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Authenticated Social Hub

private struct AmigosAuthenticatedHubView: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var selectedSubTab: AmigosSubTab = .amigos
    @State private var showAddFriendSheet: Bool = false
    @State private var showPrivacySheet: Bool = false
    @State private var showCircleSheet: Bool = false
    @State private var showChallengeSheet: Bool = false
    @State private var selectedFriendForDetail: SocialProfile? = nil
    @State private var selectedCircleId: String? = nil
    @State private var selectedMetric: SocialRankingMetric = .strain
    @State private var selectedTimeframe: SocialTimeframe = .today
    @State private var copiedCodeToast: Bool = false

    private var todayIso: String { store.isoFormatter.string(from: Date()) }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                headerBar
                    .padding(.top, 8)

                if let err = friends.errorMessage {
                    AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                }
                if let msg = friends.statusBanner {
                    AmigosBannerView(text: msg, isError: false) { friends.statusBanner = nil }
                }

                if !friends.incomingFriendRequests.isEmpty || !friends.pendingIncomingChallenges.isEmpty {
                    pendingInboxSection
                }

                subTabPicker

                switch selectedSubTab {
                case .amigos:
                    AmigosFeedSection(
                        store: store,
                        friends: friends,
                        todayIso: todayIso,
                        copiedCodeToast: $copiedCodeToast,
                        onOpenAddFriend: { showAddFriendSheet = true },
                        onOpenPrivacy: { showPrivacySheet = true },
                        onSelectFriend: { selectedFriendForDetail = $0 }
                    )
                case .grupos:
                    AmigosCirclesSection(
                        store: store,
                        friends: friends,
                        todayIso: todayIso,
                        selectedCircleId: $selectedCircleId,
                        selectedMetric: $selectedMetric,
                        selectedTimeframe: $selectedTimeframe,
                        onOpenCircleSheet: { showCircleSheet = true }
                    )
                case .retos:
                    AmigosChallengesSection(
                        store: store,
                        friends: friends,
                        todayIso: todayIso,
                        onCreateChallenge: { showChallengeSheet = true }
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        .refreshable {
            await friends.refreshAll(store: store, forceBioUpload: true)
        }
        .task {
            if friends.lastSyncedAt == nil {
                await friends.refreshAll(store: store, forceBioUpload: true)
            }
        }
        .sheet(isPresented: $showAddFriendSheet) {
            AddFriendSheet(store: store, friends: friends)
        }
        .sheet(isPresented: $showPrivacySheet) {
            FriendPrivacyProfileSheet(store: store, friends: friends)
        }
        .sheet(isPresented: $showCircleSheet) {
            CreateOrJoinCircleSheet(store: store, friends: friends) { created in
                if let created { selectedCircleId = created.id }
            }
        }
        .sheet(isPresented: $showChallengeSheet) {
            CreateChallengeSheet(store: store, friends: friends, preselectedFriendId: nil)
        }
        .sheet(item: $selectedFriendForDetail) { friend in
            FriendDetailSheet(store: store, friends: friends, friend: friend, todayIso: todayIso)
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Amigos")
                    .font(ImprovingFont.displayLarge(28))
                    .foregroundColor(BevelColors.textPrimary)

                Button {
                    AppHaptics.selection()
                    showPrivacySheet = true
                } label: {
                    let stealth = friends.myProfile?.stealthMode == true
                    HStack(spacing: 5) {
                        Circle()
                            .fill(stealth ? BevelColors.indigoEnd : BevelColors.emeraldEnd)
                            .frame(width: 7, height: 7)
                        Text(stealth ? "Modo Sigilo activo" : "Compartiendo · \(friends.activeWearableBadge(from: store))")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(stealth ? BevelColors.periwinkleStart : BevelColors.textSecondary)
                            .lineLimit(1)
                        if friends.isMfaEnabled {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(BevelColors.emeraldEnd)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(BevelColors.card))
                    .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if friends.isLoading {
                ProgressView()
                    .scaleEffect(0.8)
                    .tint(BevelColors.textSecondary)
            }

            Button {
                AppHaptics.lightImpact()
                showAddFriendSheet = true
            } label: {
                Image(systemName: "person.badge.plus")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(BevelColors.textPrimary)
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(BevelColors.card))
                    .overlay(Circle().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Añadir amigo")

            Button {
                AppHaptics.lightImpact()
                showPrivacySheet = true
            } label: {
                let emoji = friends.myProfile?.avatarEmoji ?? "🏃"
                let col = ImprovingFriendsService.avatarColor(fromHex: friends.myProfile?.avatarColorHex ?? "10B981")
                Text(emoji)
                    .font(.system(size: 17))
                    .frame(width: 38, height: 38)
                    .background(Circle().fill(col.opacity(0.24)))
                    .overlay(Circle().strokeBorder(col.opacity(0.55), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Perfil y privacidad")
        }
    }

    private var subTabPicker: some View {
        HStack(spacing: 5) {
            ForEach(AmigosSubTab.allCases) { tab in
                let isSelected = (selectedSubTab == tab)
                let badgeCount: Int = {
                    switch tab {
                    case .amigos: return friends.incomingFriendRequests.count
                    case .grupos: return 0
                    case .retos: return friends.pendingIncomingChallenges.count
                    }
                }()
                Button {
                    if !isSelected { AppHaptics.selection() }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                        selectedSubTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(tab.rawValue)
                            .font(ImprovingFont.caption(13))
                            .fontWeight(isSelected ? .bold : .medium)
                        if badgeCount > 0 {
                            Text("\(badgeCount)")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(BevelColors.coralHigh))
                        }
                    }
                    .foregroundColor(isSelected ? .white : BevelColors.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        Capsule().fill(isSelected ? BevelColors.floatingDarkButton : .clear)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(BevelColors.card))
        .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
    }

    private var pendingInboxSection: some View {
        VStack(spacing: 8) {
            ForEach(friends.incomingFriendRequests) { item in
                BevelCard(cornerRadius: 16, borderColor: BevelColors.skyBlue.opacity(0.35)) {
                    HStack(spacing: 10) {
                        AmigosAvatarCircle(
                            emoji: item.otherProfile?.avatarEmoji ?? "🏃",
                            colorHex: item.otherProfile?.avatarColorHex ?? "3B82F6",
                            size: 38
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.otherProfile?.displayName ?? "Nuevo amigo")
                                .font(ImprovingFont.cardTitle(14))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Quiere conectar contigo en Improving")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            AppHaptics.lightImpact()
                            Task { await friends.respondToFriendRequest(friendshipId: item.friendship.id, accept: false, store: store) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(BevelColors.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.success()
                            Task { await friends.respondToFriendRequest(friendshipId: item.friendship.id, accept: true, store: store) }
                        } label: {
                            Text("Aceptar")
                                .font(ImprovingFont.microLabel(11.5))
                                .foregroundColor(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                }
            }

            ForEach(friends.pendingIncomingChallenges) { challenge in
                let sender = friends.profilesById[challenge.challengerId]
                let metric = SocialRankingMetric(rawValue: challenge.metric) ?? .strain
                BevelCard(cornerRadius: 16, borderColor: Color(hex: metric.accentHex).opacity(0.4)) {
                    HStack(spacing: 10) {
                        Image(systemName: metric.icon)
                            .font(.system(size: 17, weight: .bold))
                            .foregroundColor(Color(hex: metric.accentHex))
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(Color(hex: metric.accentHex).opacity(0.15)))

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Reto 7d de \(sender?.displayName ?? "tu amigo")")
                                .font(ImprovingFont.cardTitle(13.5))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Competición 1v1 de \(metric.label)")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            Task { await friends.respondToChallenge(challengeId: challenge.id, accept: false, store: store) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(BevelColors.textSecondary)
                                .frame(width: 30, height: 30)
                                .background(Circle().fill(BevelColors.cardSubtle))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.success()
                            Task { await friends.respondToChallenge(challengeId: challenge.id, accept: true, store: store) }
                        } label: {
                            Text("Aceptar")
                                .font(ImprovingFont.microLabel(11.5))
                                .foregroundColor(.white)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(Color(hex: metric.accentHex)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(12)
                }
            }
        }
    }
}

// MARK: - Sub-Tab 1: Amigos 1-to-1 Feed

private struct AmigosFeedSection: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let todayIso: String
    @Binding var copiedCodeToast: Bool
    let onOpenAddFriend: () -> Void
    let onOpenPrivacy: () -> Void
    let onSelectFriend: (SocialProfile) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            myCodeAndStatusCard

            if friends.acceptedFriends.isEmpty {
                BevelCard(cornerRadius: 20) {
                    VStack(spacing: 12) {
                        Image(systemName: "figure.run.circle.fill")
                            .font(.system(size: 38))
                            .foregroundColor(BevelColors.emeraldEnd)
                        Text("Todavía no tienes amigos añadidos")
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Comparte tu código de arriba o introduce el código de un amigo para ver su recuperación, sueño y entrenos diarios.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)
                            .multilineTextAlignment(.center)
                        Button {
                            AppHaptics.lightImpact()
                            onOpenAddFriend()
                        } label: {
                            Label("Añadir amigo por código", systemImage: "person.badge.plus")
                                .font(ImprovingFont.cardTitle(14))
                                .foregroundColor(.white)
                                .padding(.horizontal, 18)
                                .padding(.vertical, 11)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else {
                HStack {
                    Text("HOY · TUS AMIGOS (\(friends.acceptedFriends.count))")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.textMuted)
                    Spacer()
                    if let synced = friends.lastSyncedAt {
                        Text("Act. \(AppFormatters.hhmm.string(from: synced))")
                            .font(ImprovingFont.microLabel(10))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }
                .padding(.top, 2)

                ForEach(friends.acceptedFriends) { friend in
                    FriendTodayCardView(
                        friend: friend,
                        snapshot: friends.snapshot(for: friend.userId, dateIso: todayIso),
                        reactions: friends.reactions(for: friend.userId, dateIso: todayIso),
                        myEmoji: friends.myReactionEmoji(to: friend.userId, dateIso: todayIso),
                        onTapCard: { onSelectFriend(friend) },
                        onReact: { emoji in
                            AppHaptics.lightImpact()
                            Task { await friends.sendReaction(toUserId: friend.userId, dateIso: todayIso, emoji: emoji) }
                        }
                    )
                }
            }
        }
    }

    private var myCodeAndStatusCard: some View {
        let profile = friends.myProfile
        let code = profile?.friendCode ?? "IMPR-..."
        let mySnap = friends.currentUserId.flatMap { friends.snapshot(for: $0, dateIso: todayIso) }
        let shareMsg = "Añádeme en Improving para compartir recuperación, sueño y retos con cualquier reloj. Mi código: \(code)"

        return BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 11) {
                HStack(spacing: 10) {
                    AmigosAvatarCircle(
                        emoji: profile?.avatarEmoji ?? "🏃",
                        colorHex: profile?.avatarColorHex ?? "10B981",
                        size: 40
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(profile?.displayName ?? "Mi perfil")
                                .font(ImprovingFont.cardTitle(15))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Tú")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(BevelColors.emeraldEnd)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(BevelColors.greenSoftBg))
                        }
                        Text(profile?.stealthMode == true ? "Modo Sigilo · Nadie ve tus cifras" : "Código privado: \(code)")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()

                    Button {
                        UIPasteboard.general.string = code
                        AppHaptics.success()
                        copiedCodeToast = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_800_000_000)
                            copiedCodeToast = false
                        }
                    } label: {
                        Image(systemName: copiedCodeToast ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(copiedCodeToast ? BevelColors.emeraldEnd : BevelColors.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)

                    ShareLink(item: shareMsg) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(BevelColors.cardSubtle))
                    }
                }

                if profile?.stealthMode == true {
                    Button(action: onOpenPrivacy) {
                        HStack(spacing: 6) {
                            Image(systemName: "eye.slash.fill")
                                .font(.system(size: 12))
                            Text("Modo Sigilo activo · Toca aquí para volver a compartir")
                                .font(ImprovingFont.caption(12))
                        }
                        .foregroundColor(BevelColors.periwinkleStart)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.indigoSoftBg))
                    }
                    .buttonStyle(.plain)
                } else if let s = mySnap {
                    AmigosKpiPillRow(snapshot: s)
                }
            }
            .padding(14)
        }
    }
}

private struct FriendTodayCardView: View {
    let friend: SocialProfile
    let snapshot: SocialDailySnapshot?
    let reactions: [SocialReaction]
    let myEmoji: String?
    let onTapCard: () -> Void
    let onReact: (String) -> Void

    var body: some View {
        BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: onTapCard) {
                    HStack(spacing: 10) {
                        AmigosAvatarCircle(emoji: friend.avatarEmoji, colorHex: friend.avatarColorHex, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(friend.displayName)
                                    .font(ImprovingFont.cardTitle(15.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .lineLimit(1)
                                Text(snapshot?.wearableLabel ?? friend.wearableBadge)
                                    .font(ImprovingFont.microLabel(9.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                            }
                            Text(statusSubtitle)
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }
                .buttonStyle(.plain)

                if friend.stealthMode {
                    HStack(spacing: 7) {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 12))
                            .foregroundColor(BevelColors.periwinkleStart)
                        Text("En Modo Sigilo hoy")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
                } else if let snap = snapshot {
                    AmigosKpiPillRow(snapshot: snap)

                    if let extraLine = extraVitalsLine(for: snap) {
                        Text(extraLine)
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }

                    if !snap.workoutsSummary.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(snap.workoutsSummary.prefix(4)) { wk in
                                    HStack(spacing: 4) {
                                        Image(systemName: "flame.fill")
                                            .font(.system(size: 10))
                                            .foregroundColor(BevelColors.amberStart)
                                        Text("\(wk.title) · \(wk.durationMin)m · \(wk.strainPct)%")
                                            .font(ImprovingFont.microLabel(10.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(BevelColors.orangeSoftBg))
                                }
                            }
                        }
                    }
                } else {
                    Text("Aún no ha sincronizado datos de hoy.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textMuted)
                }

                // Reaction bar
                HStack(spacing: 6) {
                    ForEach(ImprovingFriendsService.allowedReactionEmojis, id: \.self) { emoji in
                        let count = reactions.filter { $0.emoji == emoji }.count
                        let active = (myEmoji == emoji)
                        Button {
                            onReact(emoji)
                        } label: {
                            HStack(spacing: 3) {
                                Text(emoji)
                                    .font(.system(size: 13.5))
                                if count > 0 {
                                    Text("\(count)")
                                        .font(ImprovingFont.microLabel(10))
                                        .foregroundColor(active ? .white : BevelColors.textSecondary)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(
                                Capsule().fill(active ? BevelColors.floatingDarkButton : BevelColors.cardSubtle)
                            )
                            .overlay(
                                Capsule().strokeBorder(active ? BevelColors.emeraldEnd.opacity(0.6) : .clear, lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer(minLength: 0)
                }
            }
            .padding(14)
        }
    }

    private var statusSubtitle: String {
        if friend.stealthMode { return "Privacidad activa" }
        guard let snap = snapshot else { return "Sin sincronización hoy" }
        if !snap.workoutsSummary.isEmpty {
            return "\(snap.workoutsSummary.count) entreno\(snap.workoutsSummary.count == 1 ? "" : "s") hoy"
        }
        return "Sincronizado hoy"
    }

    private func extraVitalsLine(for snap: SocialDailySnapshot) -> String? {
        var parts: [String] = []
        if let eng = snap.energyPct { parts.append("Energía \(eng)%") }
        if let stp = snap.steps {
            let fmt = NumberFormatter.localizedString(from: NSNumber(value: stp), number: .decimal)
            parts.append("\(fmt) pasos")
        }
        if let hrv = snap.hrvMs { parts.append("VFC \(Int(hrv.rounded())) ms") }
        if let rhr = snap.rhrBpm { parts.append("FCR \(Int(rhr.rounded())) ppm") }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
}

private struct AmigosKpiPillRow: View {
    let snapshot: SocialDailySnapshot

    var body: some View {
        HStack(spacing: 8) {
            kpiTile(
                label: "Rec.",
                value: snapshot.recoveryPct.map { "\($0)%" } ?? "—",
                color: BevelColors.emeraldEnd
            )
            kpiTile(
                label: "Sueño",
                value: sleepDisplay,
                color: BevelColors.periwinkleStart
            )
            kpiTile(
                label: "Esfuerzo",
                value: snapshot.strainPct.map { "\($0)%" } ?? "—",
                color: BevelColors.amberStart
            )
        }
    }

    private var sleepDisplay: String {
        if let pct = snapshot.sleepPct {
            if let mins = snapshot.sleepMinutes, mins > 0 {
                return "\(pct)% · \(mins / 60)h\(String(format: "%02d", mins % 60))"
            }
            return "\(pct)%"
        }
        return "—"
    }

    private func kpiTile(label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(ImprovingFont.microLabel(9.5))
                .foregroundColor(color)
            Text(value)
                .font(ImprovingFont.cardTitle(14.5))
                .foregroundColor(BevelColors.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))
    }
}

// MARK: - Sub-Tab 2: Grupos / Círculos & Leaderboards

private struct AmigosCirclesSection: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let todayIso: String
    @Binding var selectedCircleId: String?
    @Binding var selectedMetric: SocialRankingMetric
    @Binding var selectedTimeframe: SocialTimeframe
    let onOpenCircleSheet: () -> Void

    @State private var circlePendingLeave: SocialCircle? = nil
    @State private var copiedCircleCode: Bool = false

    private var activeCircle: SocialCircle? {
        if let id = selectedCircleId, let match = friends.circles.first(where: { $0.id == id }) {
            return match
        }
        return friends.circles.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    AppHaptics.lightImpact()
                    onOpenCircleSheet()
                } label: {
                    Label("Crear o unirme a un grupo", systemImage: "plus.circle.fill")
                        .font(ImprovingFont.caption(13))
                        .fontWeight(.semibold)
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(Capsule().fill(BevelColors.indigoEnd))
                }
                .buttonStyle(.plain)
            }

            if friends.circles.isEmpty {
                BevelCard(cornerRadius: 20) {
                    VStack(spacing: 11) {
                        Image(systemName: "trophy.fill")
                            .font(.system(size: 34))
                            .foregroundColor(BevelColors.amberStart)
                        Text("Crea tu círculo de entrenamiento")
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Arma un grupo con tu equipo de fútbol, gimnasio o familia y compite en tablas de Esfuerzo, Recuperación, Sueño o Pasos.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(friends.circles) { circle in
                            let selected = (activeCircle?.id == circle.id)
                            Button {
                                AppHaptics.selection()
                                selectedCircleId = circle.id
                                if let m = SocialRankingMetric(rawValue: circle.focusMetric) {
                                    selectedMetric = m
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Text(circle.iconEmoji)
                                    Text(circle.name)
                                        .font(ImprovingFont.caption(13))
                                        .fontWeight(selected ? .bold : .medium)
                                        .lineLimit(1)
                                }
                                .foregroundColor(selected ? .white : BevelColors.textSecondary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(selected ? BevelColors.floatingDarkButton : BevelColors.card))
                                .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if let circle = activeCircle {
                    circleLeaderboardCard(circle)
                }
            }
        }
        .alert(
            circlePendingLeave?.ownerId == friends.currentUserId ? "¿Eliminar este grupo?" : "¿Salir de este grupo?",
            isPresented: Binding(get: { circlePendingLeave != nil }, set: { if !$0 { circlePendingLeave = nil } })
        ) {
            Button("Cancelar", role: .cancel) { circlePendingLeave = nil }
            Button(circlePendingLeave?.ownerId == friends.currentUserId ? "Eliminar" : "Salir", role: .destructive) {
                if let c = circlePendingLeave {
                    circlePendingLeave = nil
                    Task { await friends.leaveOrDeleteCircle(c, store: store) }
                }
            }
        } message: {
            Text(circlePendingLeave?.ownerId == friends.currentUserId
                 ? "Se eliminará el grupo para todos sus miembros."
                 : "Dejarás de aparecer en la clasificación de este grupo.")
        }
    }

    private func circleLeaderboardCard(_ circle: SocialCircle) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let isos: [String] = (0..<selectedTimeframe.daysCount).compactMap { back in
            cal.date(byAdding: .day, value: -back, to: today).map { store.isoFormatter.string(from: $0) }
        }
        let members = friends.members(in: circle.id)
        let entries = ImprovingFriendsService.computeLeaderboard(
            profiles: members,
            snapshotsByUser: friends.snapshotsByUser,
            currentUserId: friends.currentUserId,
            metric: selectedMetric,
            timeframe: selectedTimeframe,
            dateIsos: isos
        )
        let inviteShare = "Únete a mi grupo «\(circle.name)» en Improving con el código: \(circle.inviteCode)"

        return BevelCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Text(circle.iconEmoji)
                        .font(.system(size: 26))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(BevelColors.cardSubtle))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(circle.name)
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("\(members.count) miembro\(members.count == 1 ? "" : "s") · Código \(circle.inviteCode)")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()

                    Button {
                        UIPasteboard.general.string = circle.inviteCode
                        AppHaptics.success()
                        copiedCircleCode = true
                        Task {
                            try? await Task.sleep(nanoseconds: 1_600_000_000)
                            copiedCircleCode = false
                        }
                    } label: {
                        Image(systemName: copiedCircleCode ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(copiedCircleCode ? BevelColors.emeraldEnd : BevelColors.textPrimary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)

                    ShareLink(item: inviteShare) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(BevelColors.cardSubtle))
                    }
                }

                // Metric switcher
                HStack(spacing: 5) {
                    ForEach(SocialRankingMetric.allCases) { m in
                        let sel = (selectedMetric == m)
                        Button {
                            AppHaptics.selection()
                            selectedMetric = m
                        } label: {
                            Text(m.label)
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(sel ? .white : BevelColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(sel ? Color(hex: m.accentHex) : BevelColors.cardSubtle))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Timeframe switcher
                HStack(spacing: 5) {
                    ForEach(SocialTimeframe.allCases) { tf in
                        let sel = (selectedTimeframe == tf)
                        Button {
                            AppHaptics.selection()
                            selectedTimeframe = tf
                        } label: {
                            Text(tf.rawValue)
                                .font(ImprovingFont.microLabel(11))
                                .foregroundColor(sel ? BevelColors.textPrimary : BevelColors.textMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(RoundedRectangle(cornerRadius: 9).fill(sel ? BevelColors.cardHeaderStrip : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))

                // Ranked rows
                VStack(spacing: 7) {
                    ForEach(entries) { entry in
                        leaderboardRow(entry)
                    }
                }

                Divider().background(BevelColors.divider)

                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        circlePendingLeave = circle
                    } label: {
                        Label(
                            circle.ownerId == friends.currentUserId ? "Eliminar grupo" : "Salir del grupo",
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.coralHigh)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(15)
        }
    }

    private func leaderboardRow(_ entry: SocialLeaderboardEntry) -> some View {
        let medal: String = switch entry.rank {
        case 1: "🥇"
        case 2: "🥈"
        case 3: "🥉"
        default: "#\(entry.rank)"
        }
        return HStack(spacing: 10) {
            Text(medal)
                .font(ImprovingFont.cardTitle(entry.rank <= 3 ? 17 : 13))
                .foregroundColor(BevelColors.textMuted)
                .frame(width: 28)

            AmigosAvatarCircle(emoji: entry.profile.avatarEmoji, colorHex: entry.profile.avatarColorHex, size: 34)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(entry.profile.displayName)
                        .font(ImprovingFont.cardTitle(14))
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                    if entry.isCurrentUser {
                        Text("Tú")
                            .font(ImprovingFont.microLabel(9))
                            .foregroundColor(BevelColors.emeraldEnd)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(BevelColors.greenSoftBg))
                    }
                }
                Text(entry.profile.wearableBadge)
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(BevelColors.textMuted)
            }

            Spacer()

            if entry.isStealthHidden {
                Image(systemName: "eye.slash.fill")
                    .font(.system(size: 13))
                    .foregroundColor(BevelColors.periwinkleStart)
            } else if entry.daysWithData == 0 {
                Text("—")
                    .font(ImprovingFont.cardTitle(14))
                    .foregroundColor(BevelColors.textMuted)
            } else {
                VStack(alignment: .trailing, spacing: 1) {
                    Text(selectedMetric.formattedValue(entry.scoreValue))
                        .font(ImprovingFont.cardTitle(15))
                        .foregroundColor(Color(hex: selectedMetric.accentHex))
                    if selectedTimeframe != .today {
                        Text("media \(entry.daysWithData)d")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(entry.isCurrentUser ? Color(hex: selectedMetric.accentHex).opacity(0.10) : BevelColors.cardSubtle)
        )
    }
}

// MARK: - Sub-Tab 3: Retos 1v1 (7 días)

private struct AmigosChallengesSection: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let todayIso: String
    let onCreateChallenge: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                AppHaptics.lightImpact()
                onCreateChallenge()
            } label: {
                Label("Lanzar reto 1v1 de 7 días", systemImage: "bolt.fill")
                    .font(ImprovingFont.caption(13.5))
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(
                        Capsule().fill(
                            friends.acceptedFriends.isEmpty
                                ? BevelColors.trackGroove
                                : BevelColors.amberStart
                        )
                    )
            }
            .disabled(friends.acceptedFriends.isEmpty)
            .buttonStyle(.plain)

            if friends.activeChallenges.isEmpty {
                BevelCard(cornerRadius: 20) {
                    VStack(spacing: 11) {
                        Image(systemName: "flag.2.crossed.fill")
                            .font(.system(size: 34))
                            .foregroundColor(BevelColors.amberStart)
                        Text("Sin retos activos esta semana")
                            .font(ImprovingFont.cardTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                        Text(friends.acceptedFriends.isEmpty
                             ? "Añade al menos un amigo en la pestaña «Amigos» para poder retarle durante 7 días."
                             : "Desafía a un amigo en Esfuerzo, Recuperación, Sueño o Pasos durante 7 días seguidos.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(BevelColors.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else {
                ForEach(friends.activeChallenges) { ch in
                    challengeCard(ch)
                }
            }
        }
    }

    private func challengeCard(_ ch: SocialChallenge) -> some View {
        let me = friends.currentUserId ?? ""
        let oppId = (ch.challengerId == me) ? ch.opponentId : ch.challengerId
        let opp = friends.profilesById[oppId]
        let metric = SocialRankingMetric(rawValue: ch.metric) ?? .strain
        let accent = Color(hex: metric.accentHex)
        let prog = ImprovingFriendsService.computeChallengeProgress(
            challenge: ch,
            myUserId: me,
            snapshotsByUser: friends.snapshotsByUser,
            todayIso: todayIso
        )
        let totalSum = max(prog.myTotal + prog.opponentTotal, 1.0)
        let myFraction = min(max(prog.myTotal / totalSum, 0.08), 0.92)

        return BevelCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    Image(systemName: metric.icon)
                        .font(.system(size: 16, weight: .bold))
                        .foregroundColor(accent)
                        .frame(width: 34, height: 34)
                        .background(Circle().fill(accent.opacity(0.16)))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reto \(metric.label) · vs \(opp?.displayName ?? "Amigo")")
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                        Text(ch.status == "pending"
                             ? "Esperando a que acepte el reto"
                             : "Día \(prog.daysElapsed) de \(prog.daysTotal) · \(ch.startDateIso) → \(ch.endDateIso)")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()

                    Button {
                        Task { await friends.deleteChallenge(challengeId: ch.id, store: store) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12.5))
                            .foregroundColor(BevelColors.textMuted)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(BevelColors.cardSubtle))
                    }
                    .buttonStyle(.plain)
                }

                if ch.status == "active" {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TÚ")
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(accent)
                            Text(formatChallengeTotal(prog.myTotal, metric: metric))
                                .font(ImprovingFont.metricTile(19))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        Spacer()
                        Text(prog.isTied ? "Empate" : (prog.myWinning ? "Vas delante" : "Remontando"))
                            .font(ImprovingFont.microLabel(10.5))
                            .foregroundColor(prog.myWinning ? BevelColors.emeraldEnd : BevelColors.amberStart)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(BevelColors.cardSubtle))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text((opp?.displayName ?? "Rival").uppercased())
                                .font(ImprovingFont.microLabel(9.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .lineLimit(1)
                            Text(formatChallengeTotal(prog.opponentTotal, metric: metric))
                                .font(ImprovingFont.metricTile(19))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }

                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(BevelColors.trackGroove)
                            Capsule()
                                .fill(accent)
                                .frame(width: geo.size.width * myFraction)
                        }
                    }
                    .frame(height: 8)
                }
            }
            .padding(14)
        }
    }

    private func formatChallengeTotal(_ total: Double, metric: SocialRankingMetric) -> String {
        switch metric {
        case .steps:
            return metric.formattedValue(total)
        case .strain, .recovery, .sleep:
            return "\(Int(total.rounded())) pts"
        }
    }
}

// MARK: - Modals: Add Friend, Circle, Privacy/Profile, Create Challenge & Friend Detail

private struct AddFriendSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var codeInput: String = ""
    @State private var copied: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    let myCode = friends.myProfile?.friendCode ?? "IMPR-..."
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("TU CÓDIGO DE INVITACIÓN")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            HStack {
                                Text(myCode)
                                    .font(ImprovingFont.metricHero(24))
                                    .foregroundColor(BevelColors.emeraldEnd)
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = myCode
                                    AppHaptics.success()
                                    copied = true
                                } label: {
                                    Label(copied ? "Copiado" : "Copiar", systemImage: copied ? "checkmark" : "doc.on.doc")
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(.white)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 8)
                                        .background(Capsule().fill(BevelColors.floatingDarkButton))
                                }
                                .buttonStyle(.plain)
                            }
                            Text("Envía este código a quien quieras añadir. Nadie puede encontrarte sin él.")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        .padding(15)
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("INTRODUCIR CÓDIGO DE UN AMIGO")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            TextField("Ej. IMPR-7K4Q9", text: $codeInput)
                                .textInputAutocapitalization(.characters)
                                .autocorrectionDisabled()
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 12)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                            Button {
                                AppHaptics.mediumImpact()
                                Task {
                                    let ok = await friends.sendFriendRequest(code: codeInput, store: store)
                                    if ok { dismiss() }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if friends.isLoading { ProgressView().tint(.white).scaleEffect(0.85) }
                                    Text("Enviar solicitud de amistad")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                            }
                            .disabled(friends.isLoading || codeInput.trimmingCharacters(in: .whitespaces).count < 5)
                            .buttonStyle(.plain)
                        }
                        .padding(15)
                    }

                    if !friends.outgoingFriendRequests.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("SOLICITUDES ENVIADAS")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            ForEach(friends.outgoingFriendRequests) { item in
                                HStack {
                                    Text(item.otherProfile?.displayName ?? "Pendiente")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    Button("Cancelar") {
                                        Task { await friends.removeFriendship(friendshipId: item.friendship.id, store: store) }
                                    }
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.coralHigh)
                                }
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 13).fill(BevelColors.card))
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Añadir amigo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct CreateOrJoinCircleSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let onCreated: (SocialCircle?) -> Void

    @State private var isCreating: Bool = true
    @State private var circleName: String = ""
    @State private var iconEmoji: String = "🔥"
    @State private var focusMetric: SocialRankingMetric = .strain
    @State private var inviteCodeInput: String = ""

    private let circleEmojis = ["🔥", "⚽️", "🏋️", "🏃", "🚴", "🏆", "⚡️", "💪"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    HStack(spacing: 6) {
                        segBtn("Crear grupo", active: isCreating) { isCreating = true }
                        segBtn("Unirme con código", active: !isCreating) { isCreating = false }
                    }
                    .padding(4)
                    .background(Capsule().fill(BevelColors.card))

                    if isCreating {
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 13) {
                                Text("NOMBRE DEL GRUPO")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                TextField("Ej. Fútbol Jueves, Equipo Gym...", text: $circleName)
                                    .font(ImprovingFont.body(15))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                Text("ICONO")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                HStack(spacing: 8) {
                                    ForEach(circleEmojis, id: \.self) { em in
                                        Button {
                                            iconEmoji = em
                                        } label: {
                                            Text(em)
                                                .font(.system(size: 20))
                                                .frame(width: 36, height: 36)
                                                .background(Circle().fill(iconEmoji == em ? BevelColors.indigoEnd.opacity(0.3) : BevelColors.cardSubtle))
                                                .overlay(Circle().strokeBorder(iconEmoji == em ? BevelColors.indigoEnd : .clear, lineWidth: 1.5))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                Text("MÉTRICA PRINCIPAL")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                HStack(spacing: 6) {
                                    ForEach(SocialRankingMetric.allCases) { m in
                                        Button {
                                            focusMetric = m
                                        } label: {
                                            Text(m.label)
                                                .font(ImprovingFont.microLabel(10.5))
                                                .foregroundColor(focusMetric == m ? .white : BevelColors.textSecondary)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 8)
                                                .background(Capsule().fill(focusMetric == m ? Color(hex: m.accentHex) : BevelColors.cardSubtle))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let created = await friends.createCircle(
                                            name: circleName,
                                            iconEmoji: iconEmoji,
                                            focusMetric: focusMetric,
                                            store: store
                                        )
                                        if created != nil {
                                            onCreated(created)
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    Text("Crear grupo y generar código")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Capsule().fill(BevelColors.indigoEnd))
                                }
                                .disabled(friends.isLoading || circleName.trimmingCharacters(in: .whitespaces).isEmpty)
                                .buttonStyle(.plain)
                            }
                            .padding(15)
                        }
                    } else {
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("CÓDIGO DE INVITACIÓN DEL GRUPO")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                TextField("Ej. TEAM-9P2X4", text: $inviteCodeInput)
                                    .textInputAutocapitalization(.characters)
                                    .autocorrectionDisabled()
                                    .font(ImprovingFont.cardTitle(16))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.joinCircle(code: inviteCodeInput, store: store)
                                        if ok {
                                            onCreated(nil)
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    Text("Unirme al grupo")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isLoading || inviteCodeInput.trimmingCharacters(in: .whitespaces).count < 5)
                                .buttonStyle(.plain)
                            }
                            .padding(15)
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Grupos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func segBtn(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(ImprovingFont.caption(13))
                .fontWeight(active ? .bold : .medium)
                .foregroundColor(active ? .white : BevelColors.textSecondary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(Capsule().fill(active ? BevelColors.floatingDarkButton : .clear))
        }
        .buttonStyle(.plain)
    }
}

private struct FriendPrivacyProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var draft: SocialProfile? = nil
    @State private var showDeleteConfirm: Bool = false
    @State private var showTwoFactorSheet: Bool = false
    @State private var showChangePasswordSheet: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let binding = Binding($draft) {
                    VStack(alignment: .leading, spacing: 15) {
                        // Identity card
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("TU IDENTIDAD SOCIAL")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                HStack(spacing: 12) {
                                    AmigosAvatarCircle(
                                        emoji: binding.wrappedValue.avatarEmoji,
                                        colorHex: binding.wrappedValue.avatarColorHex,
                                        size: 52
                                    )
                                    TextField("Nombre visible", text: binding.displayName)
                                        .font(ImprovingFont.cardTitle(16))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
                                }

                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        ForEach(ImprovingFriendsService.avatarEmojiOptions, id: \.self) { em in
                                            Button {
                                                binding.wrappedValue.avatarEmoji = em
                                            } label: {
                                                Text(em)
                                                    .font(.system(size: 19))
                                                    .frame(width: 34, height: 34)
                                                    .background(Circle().fill(binding.wrappedValue.avatarEmoji == em ? BevelColors.floatingDarkButton : BevelColors.cardSubtle))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }

                                HStack(spacing: 10) {
                                    ForEach(ImprovingFriendsService.avatarColorOptions, id: \.self) { hex in
                                        let col = ImprovingFriendsService.avatarColor(fromHex: hex)
                                        Button {
                                            binding.wrappedValue.avatarColorHex = hex
                                        } label: {
                                            Circle()
                                                .fill(col)
                                                .frame(width: 26, height: 26)
                                                .overlay(
                                                    Circle().strokeBorder(.white, lineWidth: binding.wrappedValue.avatarColorHex == hex ? 2.5 : 0)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(15)
                        }

                        // Stealth Mode master switch
                        BevelCard(cornerRadius: 18, borderColor: binding.wrappedValue.stealthMode ? BevelColors.indigoEnd : nil) {
                            VStack(alignment: .leading, spacing: 8) {
                                Toggle(isOn: binding.stealthMode) {
                                    HStack(spacing: 9) {
                                        Image(systemName: "eye.slash.fill")
                                            .foregroundColor(BevelColors.periwinkleStart)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Modo Sigilo")
                                                .font(ImprovingFont.cardTitle(15))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Oculta todas tus métricas en servidor (RLS) y pausa la subida.")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                    }
                                }
                                .tint(BevelColors.indigoEnd)
                            }
                            .padding(15)
                        }

                        // Granular privacy toggles
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("QUÉ COMPARTES CON TUS AMIGOS")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)
                                privacyToggle("Recuperación (%)", isOn: binding.shareRecovery)
                                privacyToggle("Sueño (% y duración)", isOn: binding.shareSleep)
                                privacyToggle("Esfuerzo (% y escala 0–21)", isOn: binding.shareStrain)
                                privacyToggle("Batería / Energía (%)", isOn: binding.shareEnergy)
                                privacyToggle("Pasos diarios", isOn: binding.shareSteps)
                                privacyToggle("Entrenamientos del día", isOn: binding.shareWorkouts)
                                privacyToggle("Biometría avanzada (VFC y FCR)", isOn: binding.shareAdvancedVitals)
                            }
                            .opacity(binding.wrappedValue.stealthMode ? 0.45 : 1.0)
                            .disabled(binding.wrappedValue.stealthMode)
                            .padding(15)
                        }

                        // Account Security Card (2FA TOTP, Change Password, Face ID App Lock)
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("SEGURIDAD DE LA CUENTA")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                Button {
                                    AppHaptics.selection()
                                    showTwoFactorSheet = true
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "lock.shield.fill")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(friends.isMfaEnabled ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill((friends.isMfaEnabled ? BevelColors.emeraldEnd : BevelColors.skyBlue).opacity(0.15)))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Autenticación en 2 pasos (2FA)")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(friends.isMfaEnabled
                                                 ? "Activa (AAL2) · Protegida en servidor"
                                                 : "Usa Contraseñas de Apple o Authenticator")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(friends.isMfaEnabled ? BevelColors.emeraldEnd : BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .buttonStyle(.plain)

                                Divider().background(BevelColors.divider)

                                Button {
                                    AppHaptics.selection()
                                    showChangePasswordSheet = true
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "key.fill")
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(BevelColors.amberStart)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(BevelColors.orangeSoftBg))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Cambiar contraseña")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(friends.session?.email ?? "Actualiza tu clave de acceso")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                .buttonStyle(.plain)

                                Divider().background(BevelColors.divider)

                                Toggle(
                                    isOn: Binding(
                                        get: { store.biometricAppLockEnabled },
                                        set: { store.setBiometricAppLockEnabled($0) }
                                    )
                                ) {
                                    HStack(spacing: 10) {
                                        Image(systemName: AppBiometricLockManager.shared.biometrySystemImage)
                                            .font(.system(size: 15, weight: .semibold))
                                            .foregroundColor(BevelColors.periwinkleStart)
                                            .frame(width: 30, height: 30)
                                            .background(Circle().fill(BevelColors.indigoSoftBg))
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Bloquear app con \(AppBiometricLockManager.shared.biometryDisplayName)")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Protege tus datos locales y de Amigos al abrir la app")
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                    }
                                }
                                .tint(BevelColors.emeraldEnd)
                            }
                            .padding(15)
                        }

                        Button {
                            AppHaptics.success()
                            let savedDraft = binding.wrappedValue
                            Task {
                                await friends.updateMyProfile(savedDraft, store: store)
                                dismiss()
                            }
                        } label: {
                            Text("Guardar cambios y sincronizar")
                                .font(ImprovingFont.cardTitle(15))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                        }
                        .disabled(friends.isLoading)
                        .buttonStyle(.plain)

                        HStack(spacing: 10) {
                            Button {
                                Task {
                                    await friends.signOut()
                                    dismiss()
                                }
                            } label: {
                                Text("Cerrar sesión")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.card))
                                    .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                            }
                            .buttonStyle(.plain)

                            Button(role: .destructive) {
                                showDeleteConfirm = true
                            } label: {
                                Text("Eliminar cuenta")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.coralHigh)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.coralSoftBg))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(16)
                }
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Perfil y Seguridad")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onAppear {
            draft = friends.myProfile
            Task { await friends.fetchMfaFactors() }
        }
        .sheet(isPresented: $showTwoFactorSheet) {
            TwoFactorSetupSheet(store: store, friends: friends)
        }
        .sheet(isPresented: $showChangePasswordSheet) {
            ChangePasswordSheet(friends: friends)
        }
        .alert("¿Eliminar tu cuenta y datos sociales?", isPresented: $showDeleteConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Eliminar permanentemente", role: .destructive) {
                Task {
                    await friends.deleteMyAccountCompletely()
                    dismiss()
                }
            }
        } message: {
            Text("Se borrarán de forma permanente tu cuenta de inicio de sesión, perfil social, amistades, grupos y snapshots en la nube. Tus datos locales de salud en este iPhone NO se tocan.")
        }
    }

    private func privacyToggle(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            .font(ImprovingFont.body(14))
            .foregroundColor(BevelColors.textPrimary)
            .tint(BevelColors.emeraldEnd)
    }
}

private struct CreateChallengeSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let preselectedFriendId: String?

    @State private var chosenFriendId: String = ""
    @State private var chosenMetric: SocialRankingMetric = .strain

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("ELIGE A TU RIVAL")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            ForEach(friends.acceptedFriends) { f in
                                let sel = (chosenFriendId == f.userId)
                                Button {
                                    AppHaptics.selection()
                                    chosenFriendId = f.userId
                                } label: {
                                    HStack(spacing: 10) {
                                        AmigosAvatarCircle(emoji: f.avatarEmoji, colorHex: f.avatarColorHex, size: 34)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(f.displayName)
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(f.wearableBadge)
                                                .font(ImprovingFont.microLabel(10))
                                                .foregroundColor(BevelColors.textMuted)
                                        }
                                        Spacer()
                                        Image(systemName: sel ? "checkmark.circle.fill" : "circle")
                                            .foregroundColor(sel ? BevelColors.emeraldEnd : BevelColors.textMuted)
                                    }
                                    .padding(9)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(sel ? BevelColors.greenSoftBg : BevelColors.cardSubtle))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(14)
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("MÉTRICA DEL RETO (7 DÍAS)")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            HStack(spacing: 6) {
                                ForEach(SocialRankingMetric.allCases) { m in
                                    Button {
                                        AppHaptics.selection()
                                        chosenMetric = m
                                    } label: {
                                        Text(m.label)
                                            .font(ImprovingFont.microLabel(11))
                                            .foregroundColor(chosenMetric == m ? .white : BevelColors.textSecondary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 9)
                                            .background(Capsule().fill(chosenMetric == m ? Color(hex: m.accentHex) : BevelColors.cardSubtle))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                        .padding(14)
                    }

                    Button {
                        AppHaptics.success()
                        Task {
                            let ok = await friends.createChallenge(opponentId: chosenFriendId, metric: chosenMetric, store: store)
                            if ok { dismiss() }
                        }
                    } label: {
                        Text("Enviar reto de 7 días")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.amberStart))
                    }
                    .disabled(chosenFriendId.isEmpty || friends.isLoading)
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Nuevo reto 1v1")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onAppear {
            chosenFriendId = preselectedFriendId ?? friends.acceptedFriends.first?.userId ?? ""
        }
        .presentationDetents([.medium, .large])
    }
}

private struct FriendDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let friend: SocialProfile
    let todayIso: String

    @State private var showRemoveConfirm: Bool = false
    @State private var showQuickChallenge: Bool = false

    private var recentDays: [SocialDailySnapshot] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let userMap = friends.snapshotsByUser[friend.userId] ?? [:]
        return (0..<7).compactMap { back in
            guard let dt = cal.date(byAdding: .day, value: -back, to: today) else { return nil }
            let iso = store.isoFormatter.string(from: dt)
            return userMap[iso]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    BevelCard(cornerRadius: 20) {
                        HStack(spacing: 13) {
                            AmigosAvatarCircle(emoji: friend.avatarEmoji, colorHex: friend.avatarColorHex, size: 54)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(friend.displayName)
                                    .font(ImprovingFont.sectionTitle(19))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(friend.wearableBadge)
                                    .font(ImprovingFont.caption(12.5))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            Spacer()
                            Button {
                                showQuickChallenge = true
                            } label: {
                                Label("Retar", systemImage: "bolt.fill")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(BevelColors.amberStart))
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(15)
                    }

                    Text("ÚLTIMOS 7 DÍAS")
                        .font(ImprovingFont.microLabel(10.5))
                        .foregroundColor(BevelColors.textMuted)

                    if friend.stealthMode {
                        BevelCard(cornerRadius: 16) {
                            HStack(spacing: 8) {
                                Image(systemName: "eye.slash.fill")
                                    .foregroundColor(BevelColors.periwinkleStart)
                                Text("\(friend.displayName) tiene activado el Modo Sigilo.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            .padding(15)
                        }
                    } else if recentDays.isEmpty {
                        Text("Sin historial compartido en los últimos 7 días.")
                            .font(ImprovingFont.caption(13))
                            .foregroundColor(BevelColors.textMuted)
                    } else {
                        ForEach(recentDays) { snap in
                            BevelCard(cornerRadius: 16) {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(snap.dateIso == todayIso ? "Hoy (\(snap.dateIso))" : snap.dateIso)
                                        .font(ImprovingFont.microLabel(11))
                                        .foregroundColor(BevelColors.textSecondary)
                                    AmigosKpiPillRow(snapshot: snap)
                                }
                                .padding(12)
                            }
                        }
                    }

                    Button(role: .destructive) {
                        showRemoveConfirm = true
                    } label: {
                        Text("Eliminar de mis amigos")
                            .font(ImprovingFont.caption(13))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.coralHigh)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(BevelColors.coralSoftBg))
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 6)
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle(friend.displayName)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .sheet(isPresented: $showQuickChallenge) {
            CreateChallengeSheet(store: store, friends: friends, preselectedFriendId: friend.userId)
        }
        .alert("¿Eliminar amigo?", isPresented: $showRemoveConfirm) {
            Button("Cancelar", role: .cancel) {}
            Button("Eliminar", role: .destructive) {
                if let fid = friends.friendshipId(with: friend.userId) {
                    Task {
                        await friends.removeFriendship(friendshipId: fid, store: store)
                        dismiss()
                    }
                }
            }
        } message: {
            Text("Dejaréis de ver vuestras métricas compartidas hasta que os volváis a invitar.")
        }
    }
}

// MARK: - Shared Reusable Pieces

private struct AmigosAvatarCircle: View {
    let emoji: String
    let colorHex: String
    let size: CGFloat

    var body: some View {
        let col = ImprovingFriendsService.avatarColor(fromHex: colorHex)
        Text(emoji)
            .font(.system(size: size * 0.46))
            .frame(width: size, height: size)
            .background(Circle().fill(col.opacity(0.22)))
            .overlay(Circle().strokeBorder(col.opacity(0.5), lineWidth: 1))
    }
}

private struct AmigosBannerView: View {
    let text: String
    let isError: Bool
    let onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .font(.system(size: 14))
                .foregroundColor(isError ? BevelColors.coralHigh : BevelColors.emeraldEnd)
            Text(text)
                .font(ImprovingFont.caption(12.5))
                .foregroundColor(BevelColors.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundColor(BevelColors.textMuted)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isError ? BevelColors.coralSoftBg : BevelColors.greenSoftBg)
        )
    }
}

// MARK: - Password Strength Meter, Password Recovery, Change Password & 2FA TOTP Setup Sheets

private struct PasswordStrengthMeterView: View {
    let evaluation: PasswordStrengthEvaluation

    private var barColor: Color {
        switch evaluation.score {
        case 0, 1: return BevelColors.coralHigh
        case 2: return BevelColors.amberStart
        default: return BevelColors.emeraldEnd
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { idx in
                    Capsule()
                        .fill(idx < evaluation.score ? barColor : BevelColors.trackGroove)
                        .frame(height: 4)
                }
                Text(evaluation.label)
                    .font(ImprovingFont.microLabel(10))
                    .foregroundColor(barColor)
                    .padding(.leading, 4)
            }

            HStack(spacing: 10) {
                checkPill("8+ caracteres", ok: evaluation.hasMinLength)
                checkPill("Letras", ok: evaluation.hasLetter)
                checkPill("Núm./símbolo", ok: evaluation.hasDigitOrSymbol)
            }

            if !evaluation.isValidForSignup {
                Text(evaluation.hintText)
                    .font(ImprovingFont.microLabel(10.5))
                    .foregroundColor(BevelColors.coralHigh)
            }
        }
    }

    private func checkPill(_ label: String, ok: Bool) -> some View {
        HStack(spacing: 3) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 10))
            Text(label)
                .font(ImprovingFont.microLabel(10))
        }
        .foregroundColor(ok ? BevelColors.emeraldEnd : BevelColors.textMuted)
    }
}

private struct PasswordRecoverySheet: View {
    @Environment(\.dismiss) private var dismiss
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let initialEmail: String

    @State private var emailInput: String = ""
    @State private var recoveryCode: String = ""
    @State private var newPassword: String = ""
    @State private var codeSent: Bool = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let err = friends.errorMessage {
                        AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                    }
                    if let msg = friends.statusBanner {
                        AmigosBannerView(text: msg, isError: false) { friends.statusBanner = nil }
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(codeSent ? "PASO 2 · NUEVA CONTRASEÑA" : "PASO 1 · RECUPERAR ACCESO")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)

                            TextField("tu@correo.com", text: $emailInput)
                                .keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                            if !codeSent {
                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.requestPasswordRecovery(email: emailInput)
                                        if ok { codeSent = true }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Enviar código de recuperación")
                                            .font(ImprovingFont.cardTitle(14.5))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.skyBlue))
                                }
                                .disabled(friends.isAuthBusy || !emailInput.contains("@"))
                                .buttonStyle(.plain)
                            } else {
                                Text("Abre el correo en tu iPhone y pulsa «Reset password»: Improving se abrirá solo para elegir tu nueva contraseña. Si tu correo trae código de 6 dígitos, también puedes pegarlo aquí:")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)

                                TextField("Código de 6 dígitos (opcional)", text: $recoveryCode)
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .font(ImprovingFont.body(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                SecureField("Nueva contraseña (mín. 8 caracteres)", text: $newPassword)
                                    .textContentType(.newPassword)
                                    .font(ImprovingFont.body(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                if !newPassword.isEmpty {
                                    PasswordStrengthMeterView(evaluation: ImprovingFriendsService.evaluatePasswordStrength(newPassword))
                                }

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.completePasswordRecovery(
                                            email: emailInput,
                                            code: recoveryCode,
                                            newPassword: newPassword,
                                            store: store
                                        )
                                        if ok {
                                            AppHaptics.success()
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isAuthBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Restablecer contraseña y entrar")
                                            .font(ImprovingFont.cardTitle(14.5))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isAuthBusy || recoveryCode.filter(\.isNumber).count < 6)
                                .buttonStyle(.plain)

                                Button("Reenviar correo") {
                                    Task { _ = await friends.requestPasswordRecovery(email: emailInput) }
                                }
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.skyBlue)
                            }
                        }
                        .padding(15)
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Recuperar contraseña")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .onAppear {
            if emailInput.isEmpty {
                emailInput = friends.pendingRecoveryEmail ?? initialEmail
            }
            if friends.pendingRecoveryEmail != nil {
                codeSent = true
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct ChangePasswordSheet: View {
    @Environment(\.dismiss) private var dismiss
    var friends: ImprovingFriendsService

    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""

    private var passwordsMatch: Bool { !newPassword.isEmpty && newPassword == confirmPassword }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let err = friends.errorMessage {
                        AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("NUEVA CONTRASEÑA")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)

                            SecureField("Mínimo 8 caracteres (letras + número)", text: $newPassword)
                                .textContentType(.newPassword)
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                            if !newPassword.isEmpty {
                                PasswordStrengthMeterView(evaluation: ImprovingFriendsService.evaluatePasswordStrength(newPassword))
                            }

                            SecureField("Repite la nueva contraseña", text: $confirmPassword)
                                .textContentType(.newPassword)
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                            if !confirmPassword.isEmpty && !passwordsMatch {
                                Text("Las contraseñas no coinciden.")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(BevelColors.coralHigh)
                            }

                            Button {
                                AppHaptics.mediumImpact()
                                Task {
                                    let ok = await friends.changePassword(newPassword: newPassword)
                                    if ok {
                                        AppHaptics.success()
                                        dismiss()
                                    }
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    if friends.isMfaBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                    Text("Actualizar contraseña")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                            }
                            .disabled(friends.isMfaBusy || !passwordsMatch)
                            .buttonStyle(.plain)
                        }
                        .padding(15)
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Cambiar contraseña")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium])
    }
}

private struct TwoFactorSetupSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var verifyCode: String = ""
    @State private var copiedSecret: Bool = false
    @State private var factorPendingDisable: SocialMfaFactor? = nil

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let err = friends.errorMessage {
                        AmigosBannerView(text: err, isError: true) { friends.errorMessage = nil }
                    }

                    if friends.isMfaEnabled {
                        BevelCard(cornerRadius: 18, borderColor: BevelColors.emeraldEnd.opacity(0.45)) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 10) {
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.system(size: 24))
                                        .foregroundColor(BevelColors.emeraldEnd)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Doble factor (2FA) activo")
                                            .font(ImprovingFont.cardTitle(16))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Nivel actual: \(friends.currentAal.uppercased()) · Exigido por servidor RLS")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.emeraldEnd)
                                    }
                                }
                                Text("Nadie podrá leer tus datos ni entrar a tu perfil aunque conociera tu contraseña sin tu código temporal de 6 dígitos.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)

                                ForEach(friends.verifiedTotpFactors) { factor in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(factor.friendlyName ?? "App autenticadora (TOTP)")
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Verificado · TOTP")
                                                .font(ImprovingFont.microLabel(10.5))
                                                .foregroundColor(BevelColors.textMuted)
                                        }
                                        Spacer()
                                        Button("Desactivar") {
                                            factorPendingDisable = factor
                                        }
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.coralHigh)
                                    }
                                    .padding(12)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                                }
                            }
                            .padding(15)
                        }
                    } else if let enrollment = friends.pendingMfaEnrollment {
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 13) {
                                Text("CONFIGURA TU APP AUTENTICADORA")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                Text("Pulsa el botón para abrirlo en Contraseñas de Apple, escanea el QR desde otro dispositivo o copia la clave secreta:")
                                    .font(ImprovingFont.body(12.5))
                                    .foregroundColor(BevelColors.textSecondary)

                                if let qrImg = Self.makeQrCodeImage(from: enrollment.uri) {
                                    HStack {
                                        Spacer()
                                        Image(uiImage: qrImg)
                                            .interpolation(.none)
                                            .resizable()
                                            .scaledToFit()
                                            .frame(width: 170, height: 170)
                                            .padding(12)
                                            .background(RoundedRectangle(cornerRadius: 16).fill(Color.white))
                                        Spacer()
                                    }
                                }

                                if let otpUrl = URL(string: enrollment.uri) {
                                    Button {
                                        AppHaptics.lightImpact()
                                        openURL(otpUrl)
                                    } label: {
                                        Label("Abrir en Contraseñas / Authenticator", systemImage: "key.viewfinder")
                                            .font(ImprovingFont.caption(13.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(.white)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 12)
                                            .background(Capsule().fill(BevelColors.skyBlue))
                                    }
                                    .buttonStyle(.plain)
                                }

                                HStack(spacing: 8) {
                                    Text(enrollment.secret)
                                        .font(ImprovingFont.caption(12))
                                        .monospaced()
                                        .foregroundColor(BevelColors.textPrimary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer()
                                    Button {
                                        UIPasteboard.general.string = enrollment.secret
                                        AppHaptics.success()
                                        copiedSecret = true
                                    } label: {
                                        Label(copiedSecret ? "Copiada" : "Copiar clave", systemImage: copiedSecret ? "checkmark" : "doc.on.doc")
                                            .font(ImprovingFont.microLabel(11))
                                            .foregroundColor(BevelColors.emeraldEnd)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 11)
                                .padding(.vertical, 9)
                                .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))

                                Divider().background(BevelColors.divider)

                                Text("INTRODUCE EL CÓDIGO DE 6 DÍGITOS PARA ACTIVAR")
                                    .font(ImprovingFont.microLabel(10))
                                    .foregroundColor(BevelColors.textMuted)

                                TextField("000000", text: $verifyCode)
                                    .keyboardType(.numberPad)
                                    .textContentType(.oneTimeCode)
                                    .multilineTextAlignment(.center)
                                    .font(ImprovingFont.metricHero(26))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(.vertical, 11)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task {
                                        let ok = await friends.confirmTotpEnrollment(code: verifyCode, store: store)
                                        if ok {
                                            AppHaptics.success()
                                            verifyCode = ""
                                            dismiss()
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isMfaBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Confirmar y activar 2FA")
                                            .font(ImprovingFont.cardTitle(15))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isMfaBusy || verifyCode.filter(\.isNumber).count < 6)
                                .buttonStyle(.plain)
                            }
                            .padding(15)
                        }
                    } else {
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 11) {
                                    Image(systemName: "lock.shield.fill")
                                        .font(.system(size: 24))
                                        .foregroundColor(BevelColors.skyBlue)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Protege tu cuenta con 2FA")
                                            .font(ImprovingFont.cardTitle(16))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Compatible con Contraseñas de Apple, Google Authenticator y 1Password")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                }
                                Text("Al activarlo, el servidor Postgres bloqueará automáticamente cualquier acceso a tus datos sociales hasta verificar el código de 6 dígitos (nivel AAL2).")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)

                                Button {
                                    AppHaptics.mediumImpact()
                                    Task { await friends.startTotpEnrollment() }
                                } label: {
                                    HStack(spacing: 6) {
                                        if friends.isMfaBusy { ProgressView().tint(.white).scaleEffect(0.85) }
                                        Text("Configurar 2FA ahora")
                                            .font(ImprovingFont.cardTitle(15))
                                            .foregroundColor(.white)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 13)
                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                                .disabled(friends.isMfaBusy)
                                .buttonStyle(.plain)
                            }
                            .padding(16)
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas.ignoresSafeArea())
            .navigationTitle("Autenticación 2FA")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") {
                        Task { await friends.cancelTotpEnrollment() }
                        dismiss()
                    }
                }
            }
        }
        .onAppear {
            Task { await friends.fetchMfaFactors() }
        }
        .alert("¿Desactivar 2FA?", isPresented: Binding(get: { factorPendingDisable != nil }, set: { if !$0 { factorPendingDisable = nil } })) {
            Button("Cancelar", role: .cancel) { factorPendingDisable = nil }
            Button("Desactivar", role: .destructive) {
                if let f = factorPendingDisable {
                    factorPendingDisable = nil
                    Task { await friends.disableTotpFactor(factorId: f.id) }
                }
            }
        } message: {
            Text("Tu cuenta volverá a iniciar sesión solo con contraseña o Apple ID.")
        }
        .presentationDetents([.medium, .large])
    }

    private static func makeQrCodeImage(from string: String) -> UIImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        guard let cgImg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImg)
    }
}
