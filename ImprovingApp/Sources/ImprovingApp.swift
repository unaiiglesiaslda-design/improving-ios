import SwiftUI
import BackgroundTasks
import UIKit
import AppleWatchReader
import WhoopBLE

/// Early UIApplicationDelegate adaptor guaranteeing CoreBluetooth State Preservation & Restoration
/// (`CBCentralManagerOptionRestoreIdentifierKey`) is instantiated synchronously during
/// `application(_:didFinishLaunchingWithOptions:)` — even when iOS launches Improving silently in
/// the background with the screen locked after a WHOOP BLE wake or device reboot!
@MainActor
final class ImprovingAppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Security hardening (OWASP MASVS-STORAGE-2): disable default URLCache disk persistence
        // so API/HTTP responses are never written to an unencrypted Cache.db on disk.
        URLCache.shared = URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 0)
        // Purge stale device-local Keychain credentials ONLY on a genuine fresh install (after uninstall)
        // while preserving 100% of credentials for upgrading users and iCloud-synchronized vault keys.
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let legacyJson = appSupport.appendingPathComponent("improving_store_v3.json")
        KeychainSecretStore.purgeStaleLocalSecretsOnFreshInstall(sqliteURL: ImprovingSQLiteStore.sqliteURL(for: legacyJson))
        AppSecurityGuard.sweepStaleTemporaryExports(maxAgeSeconds: 3600)
        // Assign UNUserNotificationCenter delegate BEFORE didFinishLaunchingWithOptions returns
        // so cold-launch notification taps are NEVER dropped by iOS!
        LocalNotificationManager.shared.registerDelegate()
        // Boot shared store & WhoopBLEReader.shared synchronously on MainActor so CBCentralManager
        // attaches to restored peripherals BEFORE didFinishLaunchingWithOptions returns!
        let store = ImprovingStore.shared
        if launchOptions?[.bluetoothCentrals] != nil || application.applicationState == .background {
            store.handleAppEnteredBackground(flushDisk: false)
        }
        return true
    }
}

@main
struct ImprovingApp: App {
    // Runs BEFORE stored property `ImprovingStore.shared` initializes URLSession/Keychain consumers
    private static let earlySecurityBootstrap: Void = {
        URLCache.shared = URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 0)
    }()

    @UIApplicationDelegateAdaptor(ImprovingAppDelegate.self) private var appDelegate
    private let store: ImprovingStore
    private let lockManager = AppBiometricLockManager.shared
    @Environment(\.scenePhase) private var scenePhase

    private static var bgRefreshId: String {
        "\(Bundle.main.bundleIdentifier ?? "com.improving.health.ios").refresh"
    }

    init() {
        _ = Self.earlySecurityBootstrap
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let legacyJson = appSupport.appendingPathComponent("improving_store_v3.json")
        KeychainSecretStore.purgeStaleLocalSecretsOnFreshInstall(sqliteURL: ImprovingSQLiteStore.sqliteURL(for: legacyJson))
        self.store = ImprovingStore.shared
        LocalNotificationManager.shared.registerDelegate()
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.bgRefreshId, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Self.scheduleBackgroundRefresh()
            let completionLock = NSLock()
            var didComplete = false
            let finishOnce: (Bool) -> Void = { success in
                completionLock.lock()
                let shouldFinish = !didComplete
                didComplete = true
                completionLock.unlock()
                if shouldFinish {
                    refreshTask.setTaskCompleted(success: success)
                }
            }
            let work = Task {
                await ShortcutsHealthSyncImporter.processPendingInboxInBackground()
                await Self.runBackgroundHealthKitAndWhoopSyncIfAuthorized()
                finishOnce(!Task.isCancelled)
            }
            refreshTask.expirationHandler = {
                work.cancel()
                finishOnce(false)
            }
        }
    }

    @MainActor
    private static func runBackgroundHealthKitAndWhoopSyncIfAuthorized() async {
        #if os(iOS)
        let store = ImprovingStore.shared

        // Give persisted WHOOP / Helio BLE straps a silent reconnect & rate-limited historical catch-up window
        if store.whoopHasSavedStrap {
            _ = store.whoopBleReader.reconnectLastStrapIfKnown(model: store.preferredWhoopModel)
            store.whoopBleReader.triggerBackfillIfAllowed(manual: false)
        }
        if store.helioHasSavedStrap && !store.helioConnected {
            store.helioBleReader.connectToSavedStrapIfAvailable(allowFallbackScan: false)
        }

        let shouldSyncHK = store.healthKitAuthorized || store.healthKitPreviouslyAuthorized || HealthKitReader.shared.isAuthorized
        if shouldSyncHK {
            store.syncHealthKitConfiguration()
            if !HealthKitReader.shared.isAuthorized {
                await HealthKitReader.shared.restoreBackgroundObserversIfAuthorized()
            }
            guard !Task.isCancelled else { return }

            // Sync last 2 days so late-arriving overnight sleep / previous evening workouts are never dropped!
            let snaps = await HealthKitReader.shared.syncRecentDays(days: 2)
            if !Task.isCancelled && !snaps.isEmpty {
                store.ingestHealthKitSnapshots(snaps)
            }
        }

        store.flushPersistenceNow()
        #endif
    }

    private static func scheduleBackgroundRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: Self.bgRefreshId)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 30 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                ImprovingRootView()
                    .environment(store)
                    .allowsHitTesting(!(lockManager.isLocked || lockManager.isAppObscuredForSwitcher))
                    .accessibilityHidden(lockManager.isLocked || lockManager.isAppObscuredForSwitcher)

                if lockManager.isLocked || lockManager.isAppObscuredForSwitcher {
                    AppPrivacyAndLockOverlayView(lockManager: lockManager)
                        .transition(.opacity)
                        .zIndex(999)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: lockManager.isLocked)
            .animation(.easeInOut(duration: 0.12), value: lockManager.isAppObscuredForSwitcher)
            .task {
                lockManager.syncShieldWindow()
                if lockManager.isBiometricLockEnabled && lockManager.isLocked {
                    await lockManager.authenticateToUnlock()
                }
                await store.checkForAppUpdate(force: false)
            }
            .onOpenURL { url in
                guard !lockManager.isLocked else { return }
                store.handleIncomingURL(url)
            }
            .onChange(of: lockManager.isLocked) { wasLocked, isNowLocked in
                lockManager.syncShieldWindow()
                if wasLocked && !isNowLocked {
                    if store.pendingDeepLinkRoute == nil,
                       let buffered = LocalNotificationManager.shared.consumePendingLaunchRoute() {
                        store.handleDeepLinkRoute(buffered.route, dateIso: buffered.dateIso)
                    }
                    store.handleAppBecameActive()
                }
            }
            .onChange(of: scenePhase) { _, newPhase in
                lockManager.handleScenePhaseChange(newPhase)
                switch newPhase {
                case .active:
                    if !lockManager.isLocked {
                        if store.pendingDeepLinkRoute == nil,
                           let buffered = LocalNotificationManager.shared.consumePendingLaunchRoute() {
                            store.handleDeepLinkRoute(buffered.route, dateIso: buffered.dateIso)
                        }
                        store.handleAppBecameActive()
                    }
                    // Rely on contentChanged diff rather than burning WidgetKit daily reload quota!
                    store.publishWidgetSnapshot(triggerReload: true, forceReload: false)
                    store.pushWatchSnapshotNow(force: true)
                case .background:
                    Self.scheduleBackgroundRefresh()
                    let bgId = UIApplication.shared.beginBackgroundTask(withName: "ImprovingFlush")
                    store.handleAppEnteredBackground(flushDisk: true)
                    if bgId != .invalid {
                        UIApplication.shared.endBackgroundTask(bgId)
                    }
                case .inactive:
                    break
                @unknown default:
                    break
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .improvingShortcutsSyncDidArrive)) { _ in
                store.scanAutoSyncInboxIfNeeded(force: true)
            }
            .onReceive(NotificationCenter.default.publisher(for: .improvingDeepLinkRequested)) { notif in
                guard !lockManager.isLocked else { return }
                if let route = notif.userInfo?["route"] as? String {
                    let dateIso = notif.userInfo?["dateIso"] as? String
                    store.handleDeepLinkRoute(route, dateIso: dateIso)
                }
            }
        }
    }
}
