import Foundation
import Combine
import SwiftUI
import UIKit
import CoreLocation
import AppleWatchReader
import WhoopBLE
@preconcurrency import WhoopProtocol

extension ImprovingStore {
    // MARK: - Apple Health & WHOOP Export Importer

    func importExportFiles(urls: [URL]) {
        guard !urls.isEmpty else { return }
        importStatus = ExportImportStatus(
            isImporting: true,
            summaryMessage: "Leyendo exportación de Apple Health / WHOOP / Zepp..."
        )
        let profileSnapshot = userProfile
        let priorSnapshot = realHistory
        Task.detached(priority: .userInitiated) {
            let result = WhoopExportImporter.importURLs(urls, profile: profileSnapshot, priorHistory: priorSnapshot)
            await MainActor.run {
                if let err = result.errorMessage, result.days.isEmpty {
                    self.importStatus = ExportImportStatus(isImporting: false, errorMessage: err)
                    return
                }
                self.applyImportedResult(result, navigateToLatest: true)
            }
        }
    }

    func applyImportedResult(_ result: ExportParseResult, navigateToLatest: Bool) {
        self.hasImportedOrPairedRealData = true
        self.clearPreviewSeededArtifactsOnRealData()

        // Seed imported Zepp / Helio days non-regressively into `watchRawByDate` so subsequent
        // `reconcileAllHistoryFromRawLayers()` NEVER wipes them AND computes full Recovery %, Sleep Debt,
        // Strain, Stress, and isolated Helio baselines!
        var seededAnyZeppRaw = false
        let nowEp = Date().timeIntervalSince1970
        for (iso, day) in result.days {
            let isZeppDay = (day.sleepSourceLabel?.lowercased().contains("zepp") == true)
                || (day.dualSensorFusionLabel?.lowercased().contains("zepp") == true)
                || (day.hrvMethodLabel?.lowercased().contains("zepp") == true)
                || day.workouts.contains(where: { $0.id.hasPrefix("zepp_exp_wk_") })
            guard isZeppDay else { continue }
            seededAnyZeppRaw = true
            let incoming = WatchRawDaySnapshot(
                dateIso: iso,
                capturedAtEpoch: nowEp,
                asleepMinutes: day.asleepMinutes,
                inBedMinutes: day.inBedMinutes,
                deepMinutes: day.deepMinutes,
                remMinutes: day.remMinutes,
                coreMinutes: day.coreMinutes,
                awakeMinutes: day.awakeMinutes,
                sleepSession: day.sleepSession,
                hrvMs: day.hrvMs,
                hrvMethodLabel: day.hrvMethodLabel,
                hrvSampleCount: day.hrvSampleCount,
                restingHrBpm: day.restingHrBpm,
                respRateRpm: day.respRateRpm,
                spo2Percent: day.spo2Percent,
                wristTempAbsoluteC: day.wristTempAbsoluteC,
                stepsCount: day.stepsCount,
                activeKcal: day.activeKcal,
                hrRecoveryBpm: day.hrRecoveryBpm,
                bodyWeightKg: day.bodyWeightKg,
                bodyFatPct: day.bodyFatPct,
                leanMassKg: day.leanMassKg,
                workouts: day.workouts,
                hrZoneMinutes: day.hrZoneMinutes,
                hrZone0Minutes: day.hrZone0Minutes,
                latestHelioHealthKitEpoch: nowEp,
                primaryWearableSourceLabel: "Amazfit Helio Strap",
                wristTempSourceIsHelio: day.wristTempAbsoluteC != nil ? true : nil
            )
            self.watchRawByDate[iso] = WatchRawDaySnapshot.mergeNonRegressively(
                existing: self.watchRawByDate[iso],
                incoming: incoming,
                allowExplicitClear: false
            )
        }

        var merged = WhoopExportImporter.mergeDays(existing: self.realHistory, imported: result.days)
        self.recomputeContinuousEnergy(in: &merged)
        self.realHistory = merged
        if seededAnyZeppRaw {
            self.reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: false)
        }
        for (iso, map) in result.journalByDate {
            var dayJournal = self.journalCheckinsByDate[iso] ?? [:]
            for (k, v) in map { dayJournal[k] = v }
            self.journalCheckinsByDate[iso] = dayJournal
        }
        if navigateToLatest {
            if let latestIso = result.latestDateIso, let latestDate = self.isoFormatter.date(from: latestIso) {
                self.selectDate(latestDate)
            } else {
                self.dayOffset = 0
            }
        }
        let rangeText = (result.earliestDateIso != nil && result.latestDateIso != nil)
            ? "\(result.earliestDateIso!) – \(result.latestDateIso!)"
            : ""
        let hrvDaysCount = result.days.values.filter { $0.hrvMs != nil }.count
        var summary = "✓ \(result.days.count) días reales importados"
        if hrvDaysCount > 0 { summary += " · \(hrvDaysCount) días VFC" }
        if result.workoutsCount > 0 { summary += " · \(result.workoutsCount) entrenamientos" }
        self.importStatus = ExportImportStatus(
            isImporting: false,
            importedDaysCount: result.days.count,
            importedWorkoutsCount: result.workoutsCount,
            dateRangeLabel: rangeText,
            summaryMessage: summary,
            errorMessage: nil
        )
        self.dataRevision += 1
        self.persistState()
        self.publishWidgetSnapshot(triggerReload: true, forceReload: true)
        self.refreshSmartNotificationSchedules(promptPermission: false)
    }

    // MARK: - Zero-Entitlement Automatic Sync Bridge (Apple Shortcuts x-callback-url + Files Watcher + Top Floating Bubble)

    /// Builds Apple's official `shortcuts://x-callback-url/run-shortcut` URL so Shortcuts runs the user's sync shortcut
    /// and automatically returns straight back into Improving (`improving://sync?from=shortcut_ok&nonce=<nonce>`).
    static func buildShortcutCallbackURL(shortcutName: String, nonce: String? = nil) -> URL? {
        let trimmed = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let nonceSuffix = (nonce.map { "&nonce=\($0)" }) ?? ""
        var comps = URLComponents()
        comps.scheme = "shortcuts"
        comps.host = "x-callback-url"
        comps.path = "/run-shortcut"
        comps.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "x-success", value: "improving://sync?from=shortcut_ok\(nonceSuffix)"),
            URLQueryItem(name: "x-cancel", value: "improving://sync?from=shortcut_cancel\(nonceSuffix)"),
            URLQueryItem(name: "x-error", value: "improving://sync?from=shortcut_error\(nonceSuffix)")
        ]
        return comps.url
    }

    func updateShortcutSyncConfig(name: String, autoRunOnOpen: Bool) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        shortcutSyncName = cleaned.isEmpty ? "Sync Improving" : cleaned
        autoRunShortcutOnOpen = autoRunOnOpen
        persistState()
    }

    func presentSyncBanner(_ state: SyncBannerState, autoDismissAfter seconds: Double? = nil) {
        syncBannerDismissTask?.cancel()
        withAnimation(.spring(response: 0.44, dampingFraction: 0.80)) {
            syncBannerState = state
        }
        if let seconds {
            syncBannerDismissTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                guard !Task.isCancelled, let self else { return }
                withAnimation(.spring(response: 0.42, dampingFraction: 0.84)) {
                    self.syncBannerState = .hidden
                }
            }
        }
    }

    /// Deliberate deep pull-to-refresh on `HoyScreen` (>= 135 pt pull):
    /// Quietly runs the user's sync shortcut (if configured) or refreshes inbox/HealthKit WITHOUT vibrating!
    func handlePullToRefresh() async {
        if autoRunShortcutOnOpen {
            triggerShortcutRefreshSync(userInitiated: true)
            try? await Task.sleep(nanoseconds: 350_000_000)
            return
        }
        presentSyncBanner(.syncing("Sincronizando…"))
        scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
        if whoopConnected && !whoopOffloadingHistory && !liveStrengthSession.isSessionActive {
            whoopBleReader.triggerBackfillIfAllowed(manual: true)
        } else if whoopHasSavedStrap && !whoopConnected && !whoopScanning {
            _ = whoopBleReader.reconnectLastStrapIfKnown(model: preferredWhoopModel)
        }
        if helioHasSavedStrap && !helioConnected && helioTelemetry.connectionState != .scanning && helioTelemetry.connectionState != .connecting {
            helioBleReader.connectToSavedStrapIfAvailable(allowFallbackScan: true)
        } else if helioConnected {
            helioBleReader.refreshBatteryIfAvailable()
            if helioTelemetry.isChannelAuthenticated && !helioTelemetry.isSyncingDirectHistory {
                syncHelioDirectHistoryNow(fullResync: false)
            }
        }
        #if os(iOS)
        if healthKitAuthorized && !healthKitSyncing {
            let deltaDays = Self.computeIncrementalHealthKitDays(
                now: Date(),
                lastSyncEpoch: lastHealthKitPersistedSyncEpoch,
                hasExistingWatchHistory: !watchRawByDate.isEmpty,
                dayChanged: false
            )
            await syncRecentAppleHealth(days: deltaDays, showBanner: true)
        }
        #endif
        if calendarSyncEnabled {
            await refreshCalendarContext(force: true)
        }
        await checkForAppUpdate(force: true)
        try? await Task.sleep(nanoseconds: 450_000_000)
    }

    /// Checks the CI-published GitHub Release `version.json` (zero secrets, zero disk cache) and surfaces
    /// an in-app `"Actualización disponible"` banner on `HoyScreen` whenever a newer TestFlight build exists.
    func checkForAppUpdate(force: Bool = false) async {
        guard AppDistributionChannel.supportsTestFlightUpdater else {
            availableAppUpdate = nil
            return
        }
        let now = Date().timeIntervalSince1970
        if !force && (now - lastAppUpdateCheckEpoch) < 900.0 { return }
        guard !appUpdateCheckInProgress else { return }
        appUpdateCheckInProgress = true
        lastAppUpdateCheckEpoch = now
        defer { appUpdateCheckInProgress = false }

        let installed = AppUpdateChecker.installedVersionAndBuild()
        guard let manifest = await AppUpdateChecker.fetchLatestManifest() else {
            if force {
                lastAppUpdateStatusLabel = "v\(installed.version) (Build \(installed.build)) · Sin conexión o sin release"
            }
            return
        }

        if AppUpdateChecker.isRemoteNewer(
            remoteVersion: manifest.version,
            remoteBuild: manifest.build,
            installedVersion: installed.version,
            installedBuild: installed.build
        ) {
            availableAppUpdate = manifest
            lastAppUpdateStatusLabel = "Nueva v\(manifest.version) (Build \(manifest.build)) lista en TestFlight"
        } else {
            availableAppUpdate = nil
            lastAppUpdateStatusLabel = "v\(installed.version) (Build \(installed.build)) · Al día ✓"
        }
    }

    func dismissAvailableAppUpdate() {
        guard let key = availableAppUpdate?.releaseKey else { return }
        dismissedAppUpdateKey = key
        if customPersistenceURL == nil {
            UserDefaults.standard.set(key, forKey: "improving_dismissed_app_update_key_v1")
        }
    }

    func openTestFlightForUpdate() {
        guard AppDistributionChannel.supportsTestFlightUpdater else { return }
        #if os(iOS)
        let primaryURL = AppUpdateChecker.resolvedSafeUpdateURL(from: availableAppUpdate?.testflightUrl)
        UIApplication.shared.open(primaryURL, options: [:]) { opened in
            if !opened {
                UIApplication.shared.open(AppUpdateChecker.testFlightWebFallbackURL, options: [:], completionHandler: nil)
            }
        }
        #endif
    }

    /// Called whenever the app enters `.background` (or wakes silently in background for BLE).
    /// Pauses 1 Hz live HR custom flood (saving battery & avoiding iOS jetsam) while keeping the BLE link
    /// 100% connected, flushes any pending coalesced WHOOP fusion, and commits dirty state to disk.
    func handleAppEnteredBackground(flushDisk: Bool = true) {
        #if os(iOS)
        if customPersistenceURL == nil {
            UIApplication.shared.isIdleTimerDisabled = false
        }
        #endif
        // Clear displayed live HR immediately on background so unlocking post-workout NEVER shows a frozen peak HR!
        whoopLiveHrBpm = nil
        helioTelemetry.liveHrBpm = nil
        whoopBleReader.setAppInBackground(true)
        helioBleReader.setAppInBackground(true)
        drainBufferedWhoopOffloadChunks()
        if !pendingWhoopFusionDates.isEmpty {
            pendingWhoopFusionTask?.cancel()
            pendingWhoopFusionTask = nil
            let datesToFuse = pendingWhoopFusionDates
            pendingWhoopFusionDates.removeAll()
            fuseWhoopCacheIntoHistory(forDates: datesToFuse)
        }
        if flushDisk {
            flushPendingWhoopCompactionAsync(skipStats: true)
            flushPersistenceNow()
            scheduleAutoCloudBackupIfNeeded(force: true)
        }
    }

    /// Called whenever the app becomes `.active`.
    /// Handles midnight calendar rollover, silent inbox check, foreground WHOOP resume + catch-up, and throttled HealthKit refresh.
    func handleAppBecameActive() {
        refreshBackgroundRestTimer()
        let dayChanged = handleCalendarDayRolloverIfNeeded()

        if awaitingShortcutCallback {
            awaitingShortcutCallback = false
            shortcutTimeoutTask?.cancel()
        }
        scanAutoSyncInboxIfNeeded(force: false, showBanner: false)
        liveStrengthSession.ensureLiveActivityActiveIfRunning()
        liveWorkout.ensureLiveActivityActiveIfRunning()
        whoopBleReader.setAppInBackground(false)
        helioBleReader.setAppInBackground(false)
        LocalNotificationManager.shared.cancelPendingHelioFollowUpPulses()
        autoSyncHelioDirectIfNeeded(reason: "foreground")
        if whoopOffloadingHistory {
            updateWhoopOffloadSystemProtection(active: true)
        }
        if !whoopConnected && !whoopScanning {
            _ = whoopBleReader.reconnectLastStrapIfKnown(model: preferredWhoopModel)
        }
        let activeTodayIso = isoFormatter.string(from: Date())
        if whoopSensorCacheByDate[activeTodayIso] != nil && !whoopOffloadingHistory {
            scheduleLiveDaytimeWhoopReconcileIfNeeded(now: Date(), forceToday: true)
        }

        #if os(iOS)
        var launchedHealthKitRefresh = false
        if healthKitAuthorized && !healthKitSyncing {
            let now = Date()
            // Fast today-delta refresh (45s cooldown instead of 20 min) so newly finished Apple Watch
            // workouts, HR, Strain, Cardio Load & Muscular Load sum immediately on opening the app!
            if dayChanged || now.timeIntervalSince(lastForegroundHealthKitSyncAt) >= 45.0 {
                lastForegroundHealthKitSyncAt = now
                launchedHealthKitRefresh = true
                let deltaDays = Self.computeIncrementalHealthKitDays(
                    now: now,
                    lastSyncEpoch: lastHealthKitPersistedSyncEpoch,
                    hasExistingWatchHistory: !watchRawByDate.isEmpty,
                    dayChanged: dayChanged
                )
                Task {
                    await self.syncRecentAppleHealth(days: deltaDays, showBanner: false)
                    self.evaluateAutoSensorFusionModeIfNeeded(force: true)
                }
            }
        }
        if !launchedHealthKitRefresh {
            evaluateAutoSensorFusionModeIfNeeded(force: true)
        }
        if calendarSyncEnabled {
            Task { await self.refreshCalendarContext(force: false) }
        }
        Task { await self.checkForAppUpdate(force: false) }
        #else
        evaluateAutoSensorFusionModeIfNeeded(force: true)
        #endif
    }

    /// Detects midnight calendar day changes both on foreground resume and via `significantTimeChangeNotification`
    /// while the app remains open across 00:00, immediately refreshing UI state & clearing stale yesterday widgets!
    @discardableResult
    func handleCalendarDayRolloverIfNeeded() -> Bool {
        let todayIso = isoFormatter.string(from: Date())
        let dayChanged = !lastActiveCalendarDayIso.isEmpty && lastActiveCalendarDayIso != todayIso
        lastActiveCalendarDayIso = todayIso
        if dayChanged {
            pruneExpiredCoachMemoriesIfNeeded()
            dataRevision += 1
            refreshSmartNotificationSchedules(promptPermission: false)
            publishWidgetSnapshot(triggerReload: true, forceReload: true)
        }
        return dayChanged
    }

    func scheduleSilentAutomationRechecks() {
        // Disabled background polling loops to keep the app calm, battery-friendly, and free of constant reloads.
        backgroundRecheckTask?.cancel()
    }

    /// Launches the user's Apple Shortcut via `shortcuts://x-callback-url/run-shortcut`, shows the floating
    /// `"Sincronizando…"` bubble above the date, and automatically reloads + updates all metrics on return.
    @discardableResult
    func triggerShortcutRefreshSync(userInitiated: Bool) -> Bool {
        if !userInitiated, let last = lastShortcutTriggerAt, Date().timeIntervalSince(last) < 90.0 {
            return false
        }

        let runNonce = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        guard let url = Self.buildShortcutCallbackURL(shortcutName: shortcutSyncName, nonce: runNonce) else {
            scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
            return false
        }

        lastShortcutTriggerAt = Date()
        awaitingShortcutCallback = true
        pendingShortcutNonce = runNonce
        autoSyncStatusText = "Ejecutando atajo «\(shortcutSyncName)»…"
        presentSyncBanner(.syncing("Sincronizando…"))

        // Safety timeout: never let the floating bubble stay stuck if user switches away from Shortcuts
        shortcutTimeoutTask?.cancel()
        shortcutTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 22_000_000_000)
            guard !Task.isCancelled, let self, self.awaitingShortcutCallback else { return }
            self.awaitingShortcutCallback = false
            self.pendingShortcutNonce = nil
            self.scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
        }

        #if os(iOS)
        UIApplication.shared.open(url, options: [:]) { [weak self] opened in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !opened {
                    self.awaitingShortcutCallback = false
                    self.pendingShortcutNonce = nil
                    self.shortcutTimeoutTask?.cancel()
                    self.scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
                }
            }
        }
        return true
        #else
        return false
        #endif
    }

    func scheduleDebouncedInboxScanFromWatcher() {
        inboxDebounceTask?.cancel()
        inboxDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled, let self else { return }
            self.attachDirectSyncFileWatchers()
            self.scanAutoSyncInboxIfNeeded(force: false, showBanner: true)
        }
    }

    func recordProcessedAutoSyncSignatures(_ sigs: [String]) {
        for s in sigs {
            if processedAutoSyncSignatures.insert(s).inserted {
                processedAutoSyncSignaturesOrder.append(s)
            }
        }
        if processedAutoSyncSignaturesOrder.count > 80 {
            let overflow = processedAutoSyncSignaturesOrder.count - 80
            let evicted = processedAutoSyncSignaturesOrder.prefix(overflow)
            processedAutoSyncSignaturesOrder.removeFirst(overflow)
            for old in evicted {
                processedAutoSyncSignatures.remove(old)
            }
        }
    }

    /// Synchronous background inbox processor used by `SyncAppleHealthShortcutIntent` & `BGAppRefreshTask`
    /// so automations parse, save protected JSON, and update WidgetKit even when Improving is closed!
    @discardableResult
    func processPendingInboxSyncNow() -> Int {
        let files = ShortcutsHealthSyncImporter.discoverInboxFiles()
        let pending: [(URL, String)] = files.compactMap { url in
            let sig = ShortcutsHealthSyncImporter.fileSignature(for: url)
            return processedAutoSyncSignatures.contains(sig) ? nil : (url, sig)
        }
        guard !pending.isEmpty else { return 0 }
        let result = WhoopExportImporter.importURLs(
            pending.map(\.0),
            profile: userProfile,
            priorHistory: realHistory
        )
        guard !result.days.isEmpty else { return 0 }
        recordProcessedAutoSyncSignatures(pending.map(\.1))
        // Clean ephemeral `shortcuts_latest.json` envelope after durable ingestion so stale payloads don't linger
        let latestEnvPath = ShortcutsHealthSyncImporter.latestShortcutsEnvelopeURL.standardizedFileURL.path
        if pending.contains(where: { $0.0.standardizedFileURL.path == latestEnvPath }) {
            try? FileManager.default.removeItem(at: ShortcutsHealthSyncImporter.latestShortcutsEnvelopeURL)
        }
        applyImportedResult(result, navigateToLatest: false)
        let hhmm = Self.currentHHMM()
        let newest = pending.last?.0.lastPathComponent ?? "Atajos"
        autoSyncStatusText = "✓ Sync \(hhmm) (\(newest)) · \(result.days.count)d\(Self.formatLatestReadingTag(from: result.days))"
        persistState(immediate: true)
        publishWidgetSnapshot(triggerReload: true, forceReload: false)
        return result.days.count
    }

    /// Live filesystem watchers on BOTH `En mi iPhone / Improving` and `AutoSync` directories PLUS direct
    /// file-level vnode watchers on `health_sync.json` & `shortcuts_latest.json` so in-place APFS overwrites
    /// from Apple Shortcuts trigger an immediate reload!
    func startInboxDirectoryWatcher() {
        func makeDirWatcher(for dirURL: URL) -> DispatchSourceFileSystemObject? {
            let fd = open(dirURL.path, O_EVTONLY)
            guard fd >= 0 else { return nil }
            let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .extend, .attrib], queue: .main)
            source.setEventHandler { [weak self] in
                Task { @MainActor [weak self] in
                    self?.scheduleDebouncedInboxScanFromWatcher()
                }
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            return source
        }
        inboxDirectorySource = makeDirWatcher(for: ShortcutsHealthSyncImporter.publicDocumentsURL)
        autoSyncSubdirSource = makeDirWatcher(for: ShortcutsHealthSyncImporter.autoSyncInboxURL)
        attachDirectSyncFileWatchers()
    }

    func attachDirectSyncFileWatchers() {
        func makeFileWatcher(for fileURL: URL) -> DispatchSourceFileSystemObject? {
            guard FileManager.default.fileExists(atPath: fileURL.path) else { return nil }
            let fd = open(fileURL.path, O_EVTONLY)
            guard fd >= 0 else { return nil }
            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .extend, .attrib, .rename, .delete],
                queue: .main
            )
            source.setEventHandler { [weak self] in
                Task { @MainActor [weak self] in
                    self?.scheduleDebouncedInboxScanFromWatcher()
                }
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
            return source
        }

        let healthSyncURL = ShortcutsHealthSyncImporter.publicDocumentsURL.appendingPathComponent("health_sync.json")
        healthSyncFileSource?.cancel()
        healthSyncFileSource = makeFileWatcher(for: healthSyncURL)

        let latestEnvURL = ShortcutsHealthSyncImporter.latestShortcutsEnvelopeURL
        shortcutsLatestFileSource?.cancel()
        shortcutsLatestFileSource = makeFileWatcher(for: latestEnvURL)
    }

    func scanAutoSyncInboxIfNeeded(force: Bool = false, showBanner: Bool = false) {
        // Never silently drop a fresh sync event while another scan is still running: queue it!
        if isAutoSyncing || isScanningAutoSyncInbox {
            let prev = pendingInboxRescan
            pendingInboxRescan = (force: (prev?.force ?? false) || force, showBanner: (prev?.showBanner ?? false) || showBanner)
            return
        }
        isScanningAutoSyncInbox = true
        let seenSigsSnapshot = processedAutoSyncSignatures
        let profileSnapshot = userProfile
        let priorSnapshot = realHistory

        // Offload directory enumeration + stat() signature checks off MainActor so foreground resume NEVER stalls!
        Task.detached(priority: .utility) { [weak self] in
            let files = ShortcutsHealthSyncImporter.discoverInboxFiles()
            let pending: [(URL, String)] = files.compactMap { url in
                let sig = ShortcutsHealthSyncImporter.fileSignature(for: url)
                let alreadySeen = seenSigsSnapshot.contains(sig)
                if !force && alreadySeen { return nil }
                if force && alreadySeen && !ShortcutsHealthSyncImporter.isLightweightAutoSyncFile(url: url) {
                    return nil
                }
                return (url, sig)
            }
            guard !pending.isEmpty else {
                await MainActor.run {
                    guard let self else { return }
                    self.isScanningAutoSyncInbox = false
                    if force {
                        let hhmm = Self.currentHHMM()
                        self.autoSyncStatusText = "Revisado a las \(hhmm) · Sin archivos nuevos en Atajos/Carpeta"
                        if showBanner {
                            self.presentSyncBanner(.synced("Sincronizado"), autoDismissAfter: 1.8)
                        }
                    }
                    if let queued = self.pendingInboxRescan {
                        self.pendingInboxRescan = nil
                        self.scanAutoSyncInboxIfNeeded(force: queued.force, showBanner: queued.showBanner)
                    }
                }
                return
            }

            let pendingURLs = pending.map(\.0)
            let pendingSigs = pending.map(\.1)
            let newestFileName = pendingURLs.last?.lastPathComponent ?? "Atajos"
            let sigKey = pendingSigs.sorted().joined(separator: "|")

            await MainActor.run {
                guard let self else { return }
                self.isAutoSyncing = true
                self.autoSyncStatusText = "Sincronizando desde Atajos / Carpeta..."
                if showBanner || self.syncBannerState != .hidden {
                    self.presentSyncBanner(.syncing("Sincronizando…"))
                }
            }

            let result = WhoopExportImporter.importURLs(pendingURLs, profile: profileSnapshot, priorHistory: priorSnapshot)
            await MainActor.run {
                guard let self else { return }
                self.isScanningAutoSyncInbox = false
                self.isAutoSyncing = false
                if !result.days.isEmpty {
                    self.inboxRetryCountBySignature.removeValue(forKey: sigKey)
                    // Only mark signatures as processed AFTER a valid parse so partial mid-write reads are NEVER blacklisted!
                    self.recordProcessedAutoSyncSignatures(pendingSigs)
                    let latestEnvPath = ShortcutsHealthSyncImporter.latestShortcutsEnvelopeURL.standardizedFileURL.path
                    if pendingURLs.contains(where: { $0.standardizedFileURL.path == latestEnvPath }) {
                        try? FileManager.default.removeItem(at: ShortcutsHealthSyncImporter.latestShortcutsEnvelopeURL)
                    }
                    let shouldJump = !self.hasImportedOrPairedRealData
                    self.applyImportedResult(result, navigateToLatest: shouldJump)
                    let hhmm = Self.currentHHMM()
                    let latestReading = Self.formatLatestReadingTag(from: result.days)
                    self.autoSyncStatusText = "✓ Sync \(hhmm) (\(newestFileName)) · \(result.days.count)d\(latestReading)"
                    self.persistState()
                    if showBanner || self.syncBannerState != .hidden {
                        self.presentSyncBanner(.synced("Sincronizado"), autoDismissAfter: 2.1)
                    }
                } else {
                    let hasZeroByteFile = pendingURLs.contains { u in
                        (((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0) == 0
                    }
                    let priorRetries = self.inboxRetryCountBySignature[sigKey] ?? 0
                    let maxRetries = hasZeroByteFile ? 4 : 2
                    if priorRetries < maxRetries {
                        self.inboxRetryCountBySignature[sigKey] = priorRetries + 1
                        if force {
                            self.autoSyncStatusText = result.errorMessage ?? "Archivo detectado sin muestras válidas (\(newestFileName))"
                        }
                        if showBanner || self.syncBannerState != .hidden {
                            self.presentSyncBanner(.hidden)
                        }
                        // Bounded retry in case Apple Shortcuts was still flushing `health_sync.json`
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(nanoseconds: 1_100_000_000)
                            self?.scanAutoSyncInboxIfNeeded(force: false, showBanner: showBanner)
                        }
                    } else {
                        self.inboxRetryCountBySignature.removeValue(forKey: sigKey)
                        // Never permanently blacklist a 0-byte transient file while Shortcuts is still writing it
                        if !hasZeroByteFile {
                            self.recordProcessedAutoSyncSignatures(pendingSigs)
                        }
                        self.autoSyncStatusText = result.errorMessage ?? "Archivo sin muestras válidas omitido (\(newestFileName))"
                        if showBanner || self.syncBannerState != .hidden {
                            self.presentSyncBanner(.hidden)
                        }
                    }
                }

                // Drain any queued rescan that arrived while this sync was running!
                if let queued = self.pendingInboxRescan {
                    self.pendingInboxRescan = nil
                    self.scanAutoSyncInboxIfNeeded(force: queued.force, showBanner: queued.showBanner)
                }
            }
        }
    }

    static func formatLatestReadingTag(from days: [String: RealBiometricDaySummary]) -> String {
        guard let latestIso = days.keys.max(), let d = days[latestIso] else { return "" }
        let shortDay: String = {
            guard let dt = AppFormatters.parseIsoDay(latestIso) else { return latestIso }
            return AppFormatters.dMMM.string(from: dt).replacingOccurrences(of: ".", with: "")
        }()
        if let lastMin = d.stressSamples5m.last?.minuteOfDay {
            let timeStr = String(format: "%02d:%02d", (lastMin / 60) % 24, lastMin % 60)
            return " · Últ. FC \(shortDay) \(timeStr)"
        }
        return " · Hasta \(shortDay)"
    }

    func handleDeepLinkRoute(_ route: String, dateIso: String? = nil) {
        let trimmed = route.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = trimmed.lowercased()
        if key.hasPrefix("workout:") {
            let wid = String(trimmed.dropFirst("workout:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !wid.isEmpty {
                pendingDeepLinkRoute = DeepLinkRequest(destination: .workoutDetail, workoutId: wid, dateIso: dateIso)
                return
            }
        }
        let dest: DeepLinkRequest.Destination
        switch key {
        case "diario", "journal":
            dest = .diario
        case "sleep", "sueno", "sueño":
            dest = .sueno
        case "nutrition", "nutricion", "nutrición", "food":
            dest = .nutricion
        case "esfuerzo", "strain":
            dest = .esfuerzo
        case "liveworkout", "directo", "vbt", "live":
            dest = .liveWorkout
        case "fitness", "workout", "entrenamiento":
            dest = .fitness
        case "biologia", "biología", "biology":
            dest = .biologia
        case "amigos", "social", "friends":
            dest = .amigos
        case "settings", "dispositivos", "ajustes":
            dest = .dispositivos
        case "ask", "coach", "askbevel":
            dest = .askBevel
        default:
            dest = .hoy
        }
        pendingDeepLinkRoute = DeepLinkRequest(destination: dest, dateIso: dateIso)
    }

    func handleIncomingURL(_ url: URL) {
        // 1. File opened via Share Sheet / Files app ("Abrir en Improving")
        if url.isFileURL {
            importExportFiles(urls: [url])
            return
        }

        // 2. Custom URL Scheme: improving://<route> or improving://sync[?from=shortcut_ok | ?source=clipboard | ?data=... | ?payload=...]
        guard url.scheme?.lowercased() == "improving" else { return }
        let host = (url.host ?? "").lowercased()
        if host == "auth-callback" {
            pendingDeepLinkRoute = DeepLinkRequest(destination: .amigos)
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.friendsService.handleAuthCallbackURL(url, store: self)
            }
            return
        }
        if host == "open" {
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
            return
        }
        if host == "workout" {
            let rawWid = url.pathComponents.dropFirst().first ?? ""
            if let safeWid = AppSecurityGuard.sanitizedDeepLinkIdentifier(rawWid) {
                handleDeepLinkRoute("workout:\(safeWid)")
                return
            }
            handleDeepLinkRoute("esfuerzo")
            return
        }
        if ["hoy", "home", "diario", "journal", "sleep", "sueno", "nutrition", "nutricion", "esfuerzo", "strain", "liveworkout", "directo", "vbt", "fitness", "biologia", "biology", "amigos", "social", "settings", "dispositivos", "ask", "coach"].contains(host) {
            handleDeepLinkRoute(host)
            return
        }
        // Strict host allowlist: only `improving://sync` may trigger shortcut/inbox sync (rejects unknown hosts)
        guard host == "sync" else { return }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        let fromParam = items.first(where: { $0.name.lowercased() == "from" })?.value?.lowercased()
        let sourceParam = items.first(where: { $0.name.lowercased() == "source" })?.value?.lowercased()
        let nonceParam = items.first(where: { $0.name.lowercased() == "nonce" })?.value
        let rawParam = items.first(where: { $0.name.lowercased() == "data" || $0.name.lowercased() == "payload" || $0.name.lowercased() == "text" })?.value

        let hasValidShortcutSession: Bool = {
            guard awaitingShortcutCallback else { return false }
            if let expected = pendingShortcutNonce, !expected.isEmpty {
                return nonceParam == expected
            }
            return true
        }()

        // Clear pending shortcut callback & refresh anti-loop timestamp when bound to an active run
        if let from = fromParam, from.hasPrefix("shortcut") {
            if hasValidShortcutSession {
                awaitingShortcutCallback = false
                pendingShortcutNonce = nil
                shortcutTimeoutTask?.cancel()
                lastShortcutTriggerAt = Date()
            }

            if from == "shortcut_cancel" {
                guard hasValidShortcutSession else { return }
                autoSyncStatusText = "Sincronización cancelada"
                presentSyncBanner(.hidden)
                return
            }
            if from == "shortcut_error" {
                guard hasValidShortcutSession else { return }
                autoSyncStatusText = "No se pudo ejecutar «\(shortcutSyncName)» · Revisa el nombre en Dispositivos"
                presentSyncBanner(.notice("Revisa nombre del atajo"), autoDismissAfter: 2.6)
                return
            }
            // from == "shortcut_ok" (or scheduled iOS Automation): scan local sandbox inbox only (zero URL/clipboard ingestion)
            scanAutoSyncInboxIfNeeded(force: false, showBanner: true)
            return
        }

        if sourceParam == "clipboard" {
            // Security hardening (CWE-939 / MASVS-PLATFORM-3): never read UIPasteboard from an unsolicited external URL!
            guard hasValidShortcutSession else {
                autoSyncStatusText = "Lectura de portapapeles bloqueada: inicia la sincronización desde Improving."
                return
            }
            awaitingShortcutCallback = false
            pendingShortcutNonce = nil
            shortcutTimeoutTask?.cancel()
            presentSyncBanner(.syncing("Sincronizando…"))
            let paste = UIPasteboard.general.string ?? ""
            guard paste.utf8.count <= AppSecurityGuard.maxShortcutsTextBytes else {
                autoSyncStatusText = "Portapapeles descartado por superar el límite seguro (2 MB)."
                presentSyncBanner(.hidden)
                return
            }
            ingestRawShortcutsPayload(paste, sourceLabel: "Sync Improving")
            return
        }

        if let raw = rawParam, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            // Security hardening (CWE-939): reject unauthenticated URL health-data injection unless bound to an active Shortcut run
            guard hasValidShortcutSession else {
                autoSyncStatusText = "Sincronización URL externa rechazada por seguridad. Usa Atajos o Importar desde Ajustes."
                return
            }
            awaitingShortcutCallback = false
            pendingShortcutNonce = nil
            shortcutTimeoutTask?.cancel()
            guard raw.utf8.count <= AppSecurityGuard.maxShortcutsTextBytes else {
                autoSyncStatusText = "Payload URL descartado por superar el límite seguro (2 MB)."
                presentSyncBanner(.hidden)
                return
            }
            presentSyncBanner(.syncing("Sincronizando…"))
            let decoded: String = {
                if raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                    return raw
                }
                let plusFixed = raw.replacingOccurrences(of: "+", with: " ")
                if let pct = plusFixed.removingPercentEncoding, pct.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                    return pct
                }
                if let b64 = Data(base64Encoded: raw),
                   b64.count <= AppSecurityGuard.maxShortcutsTextBytes,
                   let str = String(data: b64, encoding: .utf8),
                   !str.isEmpty {
                    return str
                }
                return raw
            }()
            ingestRawShortcutsPayload(decoded, sourceLabel: "Sync Improving")
            return
        }

        // Default: scan `AutoSync` inbox immediately (local files only, zero external URL payload ingestion)
        scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
    }

    func ingestRawShortcutsPayload(_ text: String, sourceLabel: String = "Atajos de Apple") {
        guard text.utf8.count <= AppSecurityGuard.maxShortcutsTextBytes else {
            autoSyncStatusText = "Los datos de \(sourceLabel) superan el límite seguro (2 MB)."
            presentSyncBanner(.hidden)
            return
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            autoSyncStatusText = "No había datos de Salud en \(sourceLabel)"
            presentSyncBanner(.hidden)
            return
        }
        // Dedupe back-to-back callback + clipboard URL delivery of the exact same payload within 4s
        let payloadHash = trimmed.hashValue
        if let prevHash = lastIngestedPayloadHash, let prevAt = lastIngestedPayloadAt,
           prevHash == payloadHash, Date().timeIntervalSince(prevAt) < 4.0 {
            presentSyncBanner(.synced("Sincronizado"), autoDismissAfter: 1.8)
            return
        }
        lastIngestedPayloadHash = payloadHash
        lastIngestedPayloadAt = Date()
        isAutoSyncing = true
        autoSyncStatusText = "Procesando \(sourceLabel)..."
        presentSyncBanner(.syncing("Sincronizando…"))
        let profileSnapshot = userProfile
        let priorSnapshot = realHistory

        Task.detached(priority: .userInitiated) {
            let result = ShortcutsHealthSyncImporter.parseRawText(
                trimmed,
                sourceName: sourceLabel,
                profile: profileSnapshot,
                priorHistory: priorSnapshot
            )
            await MainActor.run {
                self.isAutoSyncing = false
                if !result.days.isEmpty {
                    let shouldJump = !self.hasImportedOrPairedRealData
                    self.applyImportedResult(result, navigateToLatest: shouldJump)
                    let hhmm = Self.currentHHMM()
                    let latestReading = Self.formatLatestReadingTag(from: result.days)
                    self.autoSyncStatusText = "✓ \(sourceLabel) \(hhmm) · \(result.days.count)d\(latestReading)"
                    self.persistState()
                    self.presentSyncBanner(.synced("Sincronizado"), autoDismissAfter: 2.1)
                } else {
                    self.autoSyncStatusText = result.errorMessage ?? "Sin lecturas válidas en \(sourceLabel)"
                    self.presentSyncBanner(.hidden)
                }
            }
        }
    }

    static func currentHHMM() -> String {
        AppFormatters.hhmmString(from: Date())
    }

    // MARK: - HealthKit & WHOOP Live Connectors (Full 60-Day Pipeline, Configurable HRV & Workout Telemetry)

    /// Verified 90-day observed workout peak HR (0 when no sustained peak exceeds Tanaka).
    var observedPeakHrBpm90d: Int {
        ensureDerivedCacheFresh(observing: .biometrics)
        if let hit = cachedObservedPeakHrBpm90d { return hit }
        let recent90 = Array(activeHistory.keys.sorted().suffix(90)).compactMap { activeHistory[$0] }
        let peak = WhoopPhysiologyEngine.computeObservedPeakHrBpm(history: recent90, profile: userProfile)
        cachedObservedPeakHrBpm90d = peak
        return peak
    }

    /// Auto-calibrated personal Max HR combining Tanaka age norm with verified 90-day observed workout peaks.
    var observedMaxHeartRateBpm: Int {
        WhoopPhysiologyEngine.computeMaxHeartRate(profile: userProfile, observedPeakBpm: observedPeakHrBpm90d)
    }

    func syncHealthKitConfiguration() {
        #if os(iOS)
        HealthKitReader.shared.configuredAgeYears = Int(userProfile.effectiveAgeYears.rounded())
        HealthKitReader.shared.configuredRestingHrBpm = restingHrBpm > 30 ? restingHrBpm : 55.0
        HealthKitReader.shared.configuredMaxHrOverride = observedMaxHeartRateBpm
        HealthKitReader.shared.hrvCalculationMethod = hrvCalculationMethod
        HealthKitReader.shared.useMindfulMorningHrv = useMindfulMorningHrv
        #endif
    }

    func setUseMindfulMorningHrv(_ enabled: Bool) {
        guard useMindfulMorningHrv != enabled else { return }
        useMindfulMorningHrv = enabled
        syncHealthKitConfiguration()
        invalidateSectionCoachingCache(sections: [.hoy, .recuperacion, .sueno])
        dataRevision += 1
        persistState()
        #if os(iOS)
        if healthKitAuthorized && !healthKitSyncing {
            connectAndSyncAppleHealth(days: 60)
        }
        #endif
    }

    func setHRVCalculationMethod(_ method: HRVCalculationMethod) {
        guard hrvCalculationMethod != method else { return }
        hrvCalculationMethod = method
        syncHealthKitConfiguration()
        invalidateSectionCoachingCache(sections: [.hoy, .recuperacion, .sueno, .estres, .energia, .diario])
        recomputeMetricsForCurrentProfile()
        persistState()
        #if os(iOS)
        if healthKitAuthorized && !healthKitSyncing {
            connectAndSyncAppleHealth(days: 60)
        }
        #endif
    }

    /// Computes the exact incremental day window needed from Apple HealthKit so already-saved
    /// historical days are NEVER re-downloaded on every open or pull-to-refresh.
    nonisolated static func computeIncrementalHealthKitDays(
        now: Date = Date(),
        lastSyncEpoch: TimeInterval,
        hasExistingWatchHistory: Bool,
        dayChanged: Bool,
        calendar: Calendar = .current
    ) -> Int {
        guard hasExistingWatchHistory else { return 60 }
        guard lastSyncEpoch > 0 else { return dayChanged ? 3 : 2 }
        let lastDate = Date(timeIntervalSince1970: lastSyncEpoch)
        let startLast = calendar.startOfDay(for: lastDate)
        let startNow = calendar.startOfDay(for: now)
        let daysDiff = calendar.dateComponents([.day], from: startLast, to: startNow).day ?? 0
        if !dayChanged && daysDiff <= 0 {
            return 1 // Same day: fetch ONLY today's live delta (sleep/steps/workouts/HRV)
        }
        return min(14, max(2, daysDiff + 1))
    }

    func connectAndSyncAppleHealth(days: Int? = nil) {
        #if os(iOS)
        guard !healthKitSyncing else { return }
        healthKitSyncing = true
        let resolvedDays: Int = {
            if let explicit = days { return explicit }
            return Self.computeIncrementalHealthKitDays(
                now: Date(),
                lastSyncEpoch: lastHealthKitPersistedSyncEpoch,
                hasExistingWatchHistory: watchRawByDate.count >= 7,
                dayChanged: false
            )
        }()
        healthKitLastSyncText = "Conectando con Apple Salud..."
        syncHealthKitConfiguration()
        Task {
            do {
                try await HealthKitReader.shared.requestAuthorization()
                self.healthKitAuthorized = HealthKitReader.shared.isAuthorized
                if self.healthKitAuthorized {
                    self.healthKitPreviouslyAuthorized = true
                    self.persistState()
                }
                self.syncHealthKitConfiguration()
                self.healthKitLastSyncText = resolvedDays == 1
                    ? "Actualizando datos nuevos de hoy..."
                    : "Sincronizando \(resolvedDays) días (\(AppDistributionChannel.displayName(for: self.hrvCalculationMethod)))..."
                let historySnaps: [DailyHealthSnapshot]
                if resolvedDays <= 3 {
                    historySnaps = await HealthKitReader.shared.syncRecentDays(days: resolvedDays)
                } else {
                    historySnaps = await HealthKitReader.shared.syncHistoryDays(days: resolvedDays)
                }
                self.ingestHealthKitSnapshots(historySnaps)
                let realDays = self.realHistory.count
                let hrvDays = self.realHistory.values.filter { $0.hrvMs != nil }.count
                let workoutsTotal = self.realHistory.values.reduce(0) { $0 + $1.workouts.count }
                let now = Date()
                self.lastForegroundHealthKitSyncAt = now
                // Only advance the incremental HealthKit cursor when protected data is available AND at least one snapshot
                // actually contained real telemetry (never when iPhone was locked and HealthKit returned empty shells!).
                let hasRealHkData = UIApplication.shared.isProtectedDataAvailable && historySnaps.contains { snap in
                    snap.sleep != nil
                        || snap.hrv.sampleCount > 0
                        || snap.heartRate.restingHR > 0
                        || (snap.steps ?? 0) > 0
                        || (snap.activeCalories ?? 0) > 0
                        || !snap.workouts.isEmpty
                        || !snap.intradayHrSamples.isEmpty
                        || snap.vitals.meanSpO2 != nil
                        || snap.vitals.meanRespiratoryRate != nil
                        || snap.vitals.tempAbsoluteCelsius != nil
                }
                if hasRealHkData {
                    self.lastHealthKitPersistedSyncEpoch = now.timeIntervalSince1970
                    if self.customPersistenceURL == nil {
                        UserDefaults.standard.set(self.lastHealthKitPersistedSyncEpoch, forKey: "improving_hk_last_sync_epoch_v1")
                    }
                }
                self.healthKitLastSyncText = "Al día \(Self.currentHHMM()) · \(realDays)d guardados · \(hrvDays) VFC · \(workoutsTotal) ent."
            } catch {
                self.healthKitLastSyncText = error.localizedDescription
            }
            self.healthKitSyncing = false
        }
        #endif
    }

    func syncRecentAppleHealth(days: Int = 1, showBanner: Bool = false) async {
        #if os(iOS)
        guard healthKitAuthorized, !healthKitSyncing else { return }
        healthKitSyncing = true
        syncHealthKitConfiguration()
        let snaps = await HealthKitReader.shared.syncRecentDays(days: max(1, days))
        ingestHealthKitSnapshots(snaps)
        let now = Date()
        lastForegroundHealthKitSyncAt = now
        let hasRealHkData = UIApplication.shared.isProtectedDataAvailable && snaps.contains { snap in
            snap.sleep != nil
                || snap.hrv.sampleCount > 0
                || snap.heartRate.restingHR > 0
                || (snap.steps ?? 0) > 0
                || (snap.activeCalories ?? 0) > 0
                || !snap.workouts.isEmpty
                || !snap.intradayHrSamples.isEmpty
                || snap.vitals.meanSpO2 != nil
                || snap.vitals.meanRespiratoryRate != nil
                || snap.vitals.tempAbsoluteCelsius != nil
        }
        if hasRealHkData {
            lastHealthKitPersistedSyncEpoch = now.timeIntervalSince1970
            if customPersistenceURL == nil {
                UserDefaults.standard.set(lastHealthKitPersistedSyncEpoch, forKey: "improving_hk_last_sync_epoch_v1")
            }
        }
        let realDays = realHistory.count
        let hrvDays = realHistory.values.filter { $0.hrvMs != nil }.count
        healthKitLastSyncText = "Al día \(Self.currentHHMM()) · \(realDays)d guardados · \(hrvDays) VFC (\(AppDistributionChannel.displayName(for: hrvCalculationMethod)))"
        healthKitSyncing = false
        if showBanner {
            presentSyncBanner(.synced("Salud al día"), autoDismissAfter: 1.8)
        }
        #endif
    }

    /// Hydrates full HealthKit telemetry (HR samples, exact Z0..Z5 seconds, GPS route, per-km splits,
    /// basal+active energy, elevation, device name, HRR) and reverse-geocodes city name on demand!
    func hydrateWorkoutTelemetryIfNeeded(for workout: EffortEventItem) async {
        #if os(iOS)
        let targetIso = workout.dateIso ?? selectedDateIso
        var current = activeHistory[targetIso]?.workouts.first(where: { $0.id == workout.id }) ?? workout
        var mutated = false

        let lowCat = "\(current.title) \(current.categoryLabel)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        let isPotentiallyOutdoor = !lowCat.contains("indoor") && !lowCat.contains("cinta") && !lowCat.contains("fuerza")
            && (lowCat.contains("bici") || lowCat.contains("ciclism") || lowCat.contains("carrera") || lowCat.contains("run") || lowCat.contains("caminat") || lowCat.contains("sender"))
        let samplePeakMismatch: Bool = {
            guard let maxH = current.maxHrBpm, let pts = current.hrSamples, pts.count >= 2,
                  let curveMax = pts.map(\.value).max() else { return false }
            return abs(Int(curveMax.rounded()) - maxH) >= 2
        }()
        let z4Floor = userKarvonenZoneBoundaries(for: targetIso).z4Low
        let needsPeakAnchoredHrr = (current.maxHrBpm ?? 0) >= z4Floor && current.hrRecoveryPeakHrBpm == nil
        let needsTelemetry = current.hrSamples == nil
            || current.hrZoneSeconds6 == nil
            || current.sourceName == nil
            || current.totalKcal == nil
            || samplePeakMismatch
            || needsPeakAnchoredHrr
            || (isPotentiallyOutdoor && current.routePoints == nil)
        if healthKitAuthorized && needsTelemetry {
            syncHealthKitConfiguration()
            let startDt: Date = {
                if let ep = current.startEpochSec { return Date(timeIntervalSince1970: TimeInterval(ep)) }
                if let d = isoFormatter.date(from: targetIso) { return d }
                return Date()
            }()
            let endDt = startDt.addingTimeInterval(TimeInterval(max(current.totalDurationSec ?? (current.durationMin * 60), 60)))
            let wid = UUID(uuidString: current.id)
            if let t = await HealthKitReader.shared.fetchDetailedWorkoutTelemetry(workoutId: wid, startDate: startDt, endDate: endDt) {
                let cal = Calendar.current
                current.activeDurationSec = t.activeDurationSeconds
                current.totalDurationSec = t.totalDurationSeconds
                if t.activeCalories > 0 { current.kcal = t.activeCalories }
                if let totK = t.totalCalories { current.totalKcal = totK }
                if let dist = t.distanceKm { current.distanceKm = dist }
                if let elev = t.elevationAscendedM { current.elevationM = elev }
                if t.avgHeartRate > 0 { current.avgHrBpm = t.avgHeartRate }
                if let minH = t.minHeartRate { current.minHrBpm = minH }
                if t.maxHeartRate > 0 { current.maxHrBpm = t.maxHeartRate }
                if let src = t.sourceName { current.sourceName = src }
                if t.zoneSeconds6.count == 6 && t.zoneSeconds6.reduce(0, +) > 0 {
                    current.hrZoneSeconds6 = t.zoneSeconds6
                    current.hrZoneMinutes6 = t.zoneSeconds6.map { Int((Double($0) / 60.0).rounded()) }
                }
                if !t.hrSamples.isEmpty {
                    current.hrSamples = t.hrSamples.map { s in
                        let c = cal.dateComponents([.hour, .minute], from: s.date)
                        return TimedBiometricPoint(
                            minuteOfDay: (c.hour ?? 0) * 60 + (c.minute ?? 0),
                            value: AppleHealthExportImporter.round1(s.value),
                            epochSec: Int64(s.date.timeIntervalSince1970)
                        )
                    }
                }
                if let hrr = t.hrRecovery1MinBpm {
                    current.hrRecovery1MinBpm = hrr
                }
                if let hrr2 = t.hrRecovery2MinBpm {
                    current.hrRecovery2MinBpm = hrr2
                }
                if let pkHr = t.hrRecoveryPeakHrBpm {
                    current.hrRecoveryPeakHrBpm = pkHr
                }
                if let after1 = t.hrRecoveryAfter1MinBpm {
                    current.hrRecoveryAfter1MinBpm = after1
                }
                if let pkEp = t.hrRecoveryPeakEpochSec {
                    current.hrRecoveryPeakEpochSec = pkEp
                }
                if !t.routePoints.isEmpty {
                    current.routePoints = t.routePoints.map {
                        WorkoutRoutePoint(latitude: $0.latitude, longitude: $0.longitude, altitudeM: $0.altitudeM, speedMps: $0.speedMps, epochSec: $0.epochSec)
                    }
                }
                if !t.splits.isEmpty {
                    current.splits = t.splits.map {
                        WorkoutSplitItem(index: $0.index, segmentKm: $0.segmentKm, cumulativeKm: $0.cumulativeKm, durationSec: $0.durationSec, avgSpeedKmh: $0.avgSpeedKmh, avgHrBpm: $0.avgHrBpm)
                    }
                }
                mutated = true
            }
        }

        // Reverse-geocode city/region label once if a real GPS route exists and locationName is missing
        if current.locationName == nil, let firstPt = current.routePoints?.first {
            let loc = CLLocation(latitude: firstPt.latitude, longitude: firstPt.longitude)
            if let placemarks = try? await CLGeocoder().reverseGeocodeLocation(loc), let pm = placemarks.first {
                let parts = [pm.locality, pm.subAdministrativeArea ?? pm.administrativeArea]
                    .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                var dedup: [String] = []
                for p in parts where !dedup.contains(p) { dedup.append(p) }
                if !dedup.isEmpty {
                    current.locationName = dedup.joined(separator: ", ")
                    mutated = true
                }
            }
        }

        if mutated {
            if var day = realHistory[targetIso], let idx = day.workouts.firstIndex(where: { $0.id == current.id }) {
                day.workouts[idx] = Self.mergeWorkoutPreservingUserAnnotations(fresh: current, existing: day.workouts[idx])
                if let hrr = day.workouts[idx].hrRecovery1MinBpm, hrr >= 4.0 {
                    day.hrRecoveryBpm = AppleHealthExportImporter.round1(hrr)
                }
                realHistory[targetIso] = day
            }
            // Mirror hydrated HealthKit HR/zones/route into watchRawByDate so future reconciles never regress it!
            if var rawDay = watchRawByDate[targetIso], let rawIdx = rawDay.workouts.firstIndex(where: { $0.id == current.id }) {
                rawDay.workouts[rawIdx] = Self.mergeWorkoutPreservingUserAnnotations(fresh: current, existing: rawDay.workouts[rawIdx])
                if let hrr = rawDay.workouts[rawIdx].hrRecovery1MinBpm, hrr >= 4.0 {
                    rawDay.hrRecoveryBpm = AppleHealthExportImporter.round1(hrr)
                }
                watchRawByDate[targetIso] = rawDay
            }
            recomputeWorkoutAndDayStrain(dateIso: targetIso, mutatedWorkoutId: current.id)
        }
        #endif
    }

    nonisolated static func mergeWorkoutPreservingUserAnnotations(fresh: EffortEventItem, existing: EffortEventItem) -> EffortEventItem {
        var merged = fresh
        if let note = existing.reflectionNote, !note.isEmpty {
            merged.reflectionNote = note
        }
        if let rpe = existing.rpe {
            merged.rpe = rpe
        }
        if let exs = existing.loggedExercises, !exs.isEmpty {
            merged.loggedExercises = exs
            merged.totalSets = existing.totalSets
            merged.totalVolumeKg = existing.totalVolumeKg
            merged.targetMuscles = existing.targetMuscles
        } else {
            if merged.totalSets == nil { merged.totalSets = existing.totalSets }
            if merged.totalVolumeKg == nil { merged.totalVolumeKg = existing.totalVolumeKg }
            if merged.targetMuscles == nil { merged.targetMuscles = existing.targetMuscles }
        }
        if merged.locationName == nil { merged.locationName = existing.locationName }
        if merged.routePoints == nil { merged.routePoints = existing.routePoints }
        if merged.splits == nil { merged.splits = existing.splits }
        if merged.hrSamples == nil { merged.hrSamples = existing.hrSamples }
        if merged.hrZoneSeconds6 == nil { merged.hrZoneSeconds6 = existing.hrZoneSeconds6 }
        if merged.hrZoneMinutes6 == nil { merged.hrZoneMinutes6 = existing.hrZoneMinutes6 }
        if merged.totalKcal == nil { merged.totalKcal = existing.totalKcal }
        if merged.sourceName == nil { merged.sourceName = existing.sourceName }
        if merged.distanceKm == nil { merged.distanceKm = existing.distanceKm }
        if merged.elevationM == nil { merged.elevationM = existing.elevationM }
        if merged.hrRecovery1MinBpm == nil { merged.hrRecovery1MinBpm = existing.hrRecovery1MinBpm }
        if merged.hrRecovery2MinBpm == nil { merged.hrRecovery2MinBpm = existing.hrRecovery2MinBpm }
        if merged.hrRecoveryPeakHrBpm == nil { merged.hrRecoveryPeakHrBpm = existing.hrRecoveryPeakHrBpm }
        if merged.hrRecoveryAfter1MinBpm == nil { merged.hrRecoveryAfter1MinBpm = existing.hrRecoveryAfter1MinBpm }
        if merged.hrRecoveryPeakEpochSec == nil { merged.hrRecoveryPeakEpochSec = existing.hrRecoveryPeakEpochSec }
        return merged
    }

    func bindHealthKit() {
        #if os(iOS)
        HealthKitReader.shared.$latestObserverBatch
            .receive(on: RunLoop.main)
            .sink { [weak self] batch in
                guard let self, !batch.isEmpty else { return }
                self.ingestHealthKitSnapshots(batch)
            }
            .store(in: &cancellables)
        #endif
    }

    /// Builds a unified `DualSensorFusionEngine.ReconcileConfig` capturing current store physiology settings.
    func makeReconcileConfig(
        calendar: Calendar = .current,
        bypassMorningLock: Bool = false
    ) -> DualSensorFusionEngine.ReconcileConfig {
        let isManualOverride = !autoSensorModeSwitchingEnabled || manualFusionOverrideCombinationKey != nil
        return DualSensorFusionEngine.ReconcileConfig(
            profile: userProfile,
            fusionMode: dualSensorFusionMode,
            hrvMethod: hrvCalculationMethod,
            cycleSettings: cycleTrackingSettings,
            strengthLogs: strengthLogs,
            manualNapMinutesByDate: napMinutesByDate,
            lightsOutByWakeDate: notificationSettings.bedtimeLightsOutEpochByWakeDate,
            autoNapDetectionEnabled: notificationSettings.autoNapDetectionEnabled,
            requireNapConfirmation: notificationSettings.requireNapConfirmation,
            autoWhoopWorkoutDetectionEnabled: notificationSettings.autoWhoopWorkoutDetectionEnabled,
            autoHelioWorkoutDetectionEnabled: notificationSettings.autoHelioWorkoutDetectionEnabled,
            todayHeatStressLevel: weatherSnapshot?.heatStressLevel ?? 0,
            clockDriftSeconds: whoopClockDriftSeconds ?? 0,
            calendar: calendar,
            autoSensorModeSwitchingEnabled: autoSensorModeSwitchingEnabled,
            isManualFusionModeOverride: isManualOverride,
            isWhoopOffloadInFlight: whoopOffloadingHistory,
            bypassMorningLock: bypassMorningLock,
            whoopPlacement: effectiveWhoopPlacement,
            deletedWorkoutIds: deletedWorkoutIds,
            deletedWorkoutExclusions: Array(deletedWorkoutExclusions.values)
        )
    }

    /// **Single Authoritative Commutative Reconciler** (M1 + M2 + M3):
    /// Rebuilds `realHistory` deterministically from immutable `watchRawByDate` + `whoopSensorCacheByDate`,
    /// guaranteeing `WHOOP -> Apple Health == Apple Health -> WHOOP` and zero overwrites on opening Apple Health!
    func reconcileAllHistoryFromRawLayers(
        triggerNapNotifications: Bool = true,
        persist: Bool = true,
        bypassMorningLock: Bool = false,
        forceSync: Bool = false
    ) {
        guard !watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty else { return }
        // Invalidate any in-flight off-main fusion task so stale snapshots can NEVER overwrite a newer sync!
        reconcileGeneration &+= 1
        let gen = reconcileGeneration
        activeOffMainFusionTask?.cancel()
        activeOffMainFusionTask = nil
        let previousWorkoutIds = Set(realHistory.values.flatMap { $0.workouts.map(\.id) })
        let wasAlreadyInitialized = hasImportedOrPairedRealData
        let config = makeReconcileConfig(bypassMorningLock: bypassMorningLock)

        let shouldRunOffMain = (customPersistenceURL == nil)
            && !forceSync
            && (watchRawByDate.count + whoopSensorCacheByDate.count) > 14

        if shouldRunOffMain {
            let watchSnap = watchRawByDate
            let whoopSnap = whoopSensorCacheByDate
            let existingSnap = realHistory
            activeOffMainFusionTask = Task { @MainActor [weak self] in
                let reconciled = await Task.detached(priority: .userInitiated) {
                    DualSensorFusionEngine.reconcileHistory(
                        watchRawByDate: watchSnap,
                        whoopCacheByDate: whoopSnap,
                        existingHistory: existingSnap,
                        config: config
                    )
                }.value
                guard !Task.isCancelled, let self, self.reconcileGeneration == gen else { return }
                self.activeOffMainFusionTask = nil
                self.applyReconciledHistoryCommit(
                    reconciled,
                    previousWorkoutIds: previousWorkoutIds,
                    wasAlreadyInitialized: wasAlreadyInitialized,
                    triggerNapNotifications: triggerNapNotifications,
                    persist: persist
                )
            }
            return
        }

        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: watchRawByDate,
            whoopCacheByDate: whoopSensorCacheByDate,
            existingHistory: realHistory,
            config: config
        )
        applyReconciledHistoryCommit(
            reconciled,
            previousWorkoutIds: previousWorkoutIds,
            wasAlreadyInitialized: wasAlreadyInitialized,
            triggerNapNotifications: triggerNapNotifications,
            persist: persist
        )
    }

    private func applyReconciledHistoryCommit(
        _ reconciled: [String: RealBiometricDaySummary],
        previousWorkoutIds: Set<String>,
        wasAlreadyInitialized: Bool,
        triggerNapNotifications: Bool,
        persist: Bool
    ) {
        realHistory = reconciled
        _ = liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &realHistory)
        if physiologyCalibrationVersion != Self.currentPhysiologyCalibrationVersion {
            physiologyCalibrationVersion = Self.currentPhysiologyCalibrationVersion
        }
        if !hasImportedOrPairedRealData {
            hasImportedOrPairedRealData = true
        }
        clearPreviewSeededArtifactsOnRealData()
        dataRevision += 1
        if triggerNapNotifications {
            notifyPendingNapsIfNeeded()
            notifyNewlyFinishedWorkoutsIfNeeded(
                previousWorkoutIds: previousWorkoutIds,
                allowDelivery: wasAlreadyInitialized
            )
        }
        if persist {
            persistState()
        } else {
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
        }
        refreshSmartNotificationSchedules(promptPermission: false)
        if customPersistenceURL == nil {
            friendsService.syncMyBiometricsIfNeeded(from: self)
        }
    }

    #if os(iOS)
    /// Converts a live `DailyHealthSnapshot` into an immutable `WatchRawDaySnapshot` (NEVER mutates `realHistory` directly!).
    private func buildWatchRawDaySnapshot(
        from snap: DailyHealthSnapshot,
        priorDaytimeHrRef: Double?,
        observedPeak: Int,
        maxHr: Double,
        rhrFallback: Double,
        histBest1RM: [String: Double],
        cal: Calendar
    ) -> WatchRawDaySnapshot {
        let iso = isoFormatter.string(from: snap.day)
        let timeFmt = AppFormatters.hhmm
        let fullFmt = AppFormatters.ddMMyyAtHmmEs

        let toTimed: ([TimedHealthSample]) -> [TimedBiometricPoint] = { arr in
            arr.map { s in
                let c = cal.dateComponents([.hour, .minute], from: s.date)
                return TimedBiometricPoint(
                    minuteOfDay: (c.hour ?? 0) * 60 + (c.minute ?? 0),
                    value: AppleHealthExportImporter.round1(s.value),
                    epochSec: Int64(s.date.timeIntervalSince1970)
                )
            }
        }

        let hrvMs: Double? = (snap.hrv.sampleCount > 0 && snap.hrv.weightedHRV > 2.0)
            ? AppleHealthExportImporter.round1(snap.hrv.weightedHRV)
            : nil
        let rhrVal: Double? = snap.heartRate.restingHR > 25.0
            ? AppleHealthExportImporter.round1(snap.heartRate.restingHR)
            : (snap.heartRate.sleepingMeanHR > 25.0 ? AppleHealthExportImporter.round1(snap.heartRate.sleepingMeanHR) : nil)
        let sleepMeanHr: Double? = snap.heartRate.sleepingMeanHR > 25.0
            ? AppleHealthExportImporter.round1(snap.heartRate.sleepingMeanHR)
            : nil
        let rhrRef = rhrVal ?? rhrFallback

        // Primary Apple Watch sleep session (>= 120 min)
        var asleepMin: Int? = nil
        var inBedMin: Int? = nil
        var deepMin: Int? = nil
        var remMin: Int? = nil
        var coreMin: Int? = nil
        var awakeMin: Int? = nil
        var sleepSession: SleepSessionDetail? = nil
        if let sl = snap.sleep, sl.isPrimary, sl.totalAsleepMinutes >= Double(RealBiometricDaySummary.minimumPrimarySleepMinutes) {
            let aMin = Int(sl.totalAsleepMinutes.rounded())
            let ibMin = Int(sl.inBedMinutes.rounded())
            let dMin = sl.deepMinutes > 0 ? Int(sl.deepMinutes.rounded()) : nil
            let rMin = sl.remMinutes > 0 ? Int(sl.remMinutes.rounded()) : nil
            let cMin = sl.coreMinutes > 0 ? Int(sl.coreMinutes.rounded()) : nil
            let awMin = sl.awakeMinutes > 0 ? Int(sl.awakeMinutes.rounded()) : nil
            let sEp = Int64(sl.startDate.timeIntervalSince1970)
            let eEp = Int64(sl.endDate.timeIntervalSince1970)
            let stageBlocks: [SleepStageBlock] = sl.stages.enumerated().map { idx, st in
                let kind: SleepStageKind = switch st.stageCode {
                case 0: .awake
                case 1: .rem
                case 3: .deep
                default: .core
                }
                return SleepStageBlock(
                    id: "hk_st_\(iso)_\(idx)",
                    stage: kind,
                    startEpochSec: Int64(st.startDate.timeIntervalSince1970),
                    endEpochSec: Int64(st.endDate.timeIntervalSince1970)
                )
            }
            let continuityPct: Int? = stageBlocks.isEmpty
                ? nil
                : WhoopPhysiologyEngine.computeSleepContinuity(
                    stages: stageBlocks,
                    awakeMinutes: awMin ?? 0
                ).continuityPct
            let hrDipPct: Double? = {
                let refDayHr = priorDaytimeHrRef ?? snap.liveHeartRate
                guard let dayHr = refDayHr, dayHr > 35.0, snap.heartRate.sleepingMeanHR > 25.0 else { return nil }
                return AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - snap.heartRate.sleepingMeanHR) / dayHr * 100.0)))
            }()
            let realAsleepStart = sl.asleepIntervals.map(\.0).min() ?? sl.startDate
            let explicitLO = notificationSettings.bedtimeLightsOutEpochByWakeDate[iso].map { Date(timeIntervalSince1970: $0) }
            let resolvedLat = SmartWakeEngine.resolveSleepLatency(
                explicitLightsOutDate: explicitLO,
                asleepStartDate: realAsleepStart,
                healthKitInBedStartDate: sl.startDate < realAsleepStart ? sl.startDate : nil,
                healthKitFallbackLatencyMinutes: sl.latencyMinutes
            )
            let effInBed = (resolvedLat?.isExplicitLightsOut == true)
                ? max(ibMin, aMin + (awMin ?? 0) + (resolvedLat?.latencyMinutes ?? 0))
                : ibMin
            let effPct = effInBed > 0
                ? min(100, max(1, Int((Double(aMin) / Double(effInBed) * 100.0).rounded())))
                : Int(sl.efficiencyPct.rounded())

            asleepMin = aMin
            inBedMin = effInBed
            deepMin = dMin
            remMin = rMin
            coreMin = cMin
            awakeMin = awMin
            sleepSession = SleepSessionDetail(
                startEpochSec: sEp,
                endEpochSec: eEp,
                startTimeLabel: timeFmt.string(from: sl.startDate),
                endTimeLabel: timeFmt.string(from: sl.endDate),
                startDateTimeLabel: fullFmt.string(from: sl.startDate),
                sourceName: sl.sourceName ?? "Apple Watch",
                awakeSeconds: awMin.map { $0 * 60 },
                remSeconds: rMin.map { $0 * 60 },
                coreSeconds: cMin.map { $0 * 60 },
                deepSeconds: dMin.map { $0 * 60 },
                latencyMinutes: resolvedLat?.latencyMinutes ?? sl.latencyMinutes,
                lightsOutEpochSec: resolvedLat.map { Int64($0.lightsOutDate.timeIntervalSince1970) },
                lightsOutTimeLabel: resolvedLat.map { timeFmt.string(from: $0.lightsOutDate) },
                asleepStartTimeLabel: timeFmt.string(from: realAsleepStart),
                latencySourceLabel: resolvedLat?.sourceLabel,
                efficiencyPct: effPct,
                hrDipPct: hrDipPct,
                continuityPct: continuityPct,
                stages: stageBlocks,
                sleepHrSamples: toTimed(snap.sleepHrSamples),
                sleepHrvSamples: toTimed(snap.sleepHrvSamples),
                sleepRespSamples: toTimed(snap.sleepRespSamples),
                sleepSpo2Samples: toTimed(snap.sleepSpo2Samples)
            )
        }

        // Native HealthKit naps
        let hkNaps: [WatchRawNapSpan] = snap.naps.map { n in
            let sEp = Int64(n.startDate.timeIntervalSince1970)
            let eEp = max(Int64(n.endDate.timeIntervalSince1970), sEp + Int64(max(n.asleepMinutes, 10) * 60))
            return WatchRawNapSpan(startEpochSec: sEp, endEpochSec: eEp, asleepMinutes: n.asleepMinutes, sourceName: n.sourceName)
        }

        // Convert HealthKit workouts preserving exact Karvonen zones, GPS routes, splits & HR samples
        var workoutSpans: [ClosedRange<Int64>] = []
        let workouts: [EffortEventItem] = snap.workouts.map { w in
            let sEp = Int64(w.startDate.timeIntervalSince1970)
            let eEp = max(Int64(w.endDate.timeIntervalSince1970), sEp + Int64(w.durationMinutes * 60))
            workoutSpans.append(sEp...eEp)
            let zSec6: [Int]? = (w.zoneSeconds6.count == 6 && w.zoneSeconds6.reduce(0, +) > 0) ? w.zoneSeconds6 : nil
            let zMin6: [Int]? = zSec6.map { arr in arr.map { Int((Double($0) / 60.0).rounded()) } }
            let hrPts: [TimedBiometricPoint]? = w.hrSamples.isEmpty ? nil : toTimed(w.hrSamples)
            let ws = WhoopPhysiologyEngine.computeWorkoutStrain(
                durationMin: w.durationMinutes,
                kcal: w.activeCalories,
                avgHrBpm: w.avgHeartRate,
                rhrBpm: rhrRef,
                maxHrBpm: maxHr,
                banisterB: userProfile.sex.banisterB,
                hrSamples: hrPts,
                hrZoneSeconds6: zSec6
            )
            let rPts: [WorkoutRoutePoint]? = w.routePoints.isEmpty ? nil : w.routePoints.map {
                WorkoutRoutePoint(latitude: $0.latitude, longitude: $0.longitude, altitudeM: $0.altitudeM, speedMps: $0.speedMps, epochSec: $0.epochSec)
            }
            let splitItems: [WorkoutSplitItem]? = w.splits.isEmpty ? nil : w.splits.map {
                WorkoutSplitItem(index: $0.index, segmentKm: $0.segmentKm, cumulativeKm: $0.cumulativeKm, durationSec: $0.durationSec, avgSpeedKmh: $0.avgSpeedKmh, avgHrBpm: $0.avgHrBpm)
            }
            var wkItem = EffortEventItem(
                id: w.id.uuidString,
                title: w.name,
                timeRange: "\(timeFmt.string(from: w.startDate)) - \(timeFmt.string(from: w.endDate))",
                durationMin: w.durationMinutes,
                avgHrBpm: w.avgHeartRate,
                strainScore: ws.strain21,
                strainPct: ws.strainPct,
                categoryLabel: w.categoryLabel,
                kcal: w.activeCalories,
                distanceKm: w.distanceKm,
                elevationM: w.elevationAscendedM,
                dateIso: iso,
                startEpochSec: sEp,
                avgPowerW: w.avgPowerW,
                hrZoneMinutes6: zMin6,
                hrRecovery1MinBpm: w.hrRecovery1MinBpm,
                activeDurationSec: w.activeDurationSeconds,
                totalDurationSec: w.totalDurationSeconds,
                totalKcal: w.totalCalories,
                minHrBpm: w.minHeartRate,
                maxHrBpm: w.maxHeartRate > 0 ? w.maxHeartRate : nil,
                sourceName: (w.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? w.sourceName : "Apple Salud",
                hrZoneSeconds6: zSec6,
                hrSamples: hrPts,
                routePoints: rPts,
                splits: splitItems,
                hrRecovery2MinBpm: w.hrRecovery2MinBpm,
                avgGroundContactTimeMs: w.avgGroundContactTimeMs,
                avgVerticalOscillationCm: w.avgVerticalOscillationCm,
                avgStrideLengthM: w.avgStrideLengthM,
                hrRecoveryPeakHrBpm: w.hrRecoveryPeakHrBpm,
                hrRecoveryAfter1MinBpm: w.hrRecoveryAfter1MinBpm,
                hrRecoveryPeakEpochSec: w.hrRecoveryPeakEpochSec
            )
            if let pRes = WhoopPhysiologyEngine.computePowerTssAndDecoupling(workout: wkItem, ftpW: nil, rhrBpm: rhrRef, maxHrBpm: maxHr) {
                if pRes.tss > 0 { wkItem.powerTss = pRes.tss }
                if let dec = pRes.aerobicDecouplingPct { wkItem.aerobicDecouplingPct = dec }
            }
            return wkItem
        }

        // Compute daily Watch HR zones Z0..Z5 cleanly from workouts + residual intraday HR
        var coveredWorkoutSpans: [ClosedRange<Int64>] = []
        var exactWorkoutZoneSec6 = [0, 0, 0, 0, 0, 0]
        for wk in workouts {
            if let z6 = wk.hrZoneSeconds6, z6.count == 6, z6.reduce(0, +) > 0 {
                for i in 0..<6 { exactWorkoutZoneSec6[i] += max(z6[i], 0) }
                if let sEp = wk.startEpochSec {
                    let spanSec = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
                    coveredWorkoutSpans.append(sEp...(sEp + spanSec))
                }
            }
        }
        var dailyZones6 = exactWorkoutZoneSec6.map { Int((Double($0) / 60.0).rounded()) }
        if !snap.intradayHrSamples.isEmpty {
            let residualSamples: [(Int64, Double)] = snap.intradayHrSamples.compactMap { s in
                let ep = Int64(s.date.timeIntervalSince1970)
                if coveredWorkoutSpans.contains(where: { $0.contains(ep) }) { return nil }
                return (ep, s.value)
            }
            let uncoveredSpans = workoutSpans.filter { sp in !coveredWorkoutSpans.contains(where: { $0.overlaps(sp) }) }
            if residualSamples.count >= 2 {
                let resMin6 = AppleHealthExportImporter.computeHrZoneMinutes6(
                    samples: residualSamples,
                    workoutSpans: uncoveredSpans,
                    maxHr: maxHr,
                    rhr: rhrRef
                )
                for i in 0..<6 { dailyZones6[i] += resMin6[i] }
            }
        }

        // Compact intraday HR (including workout HR) into 5-min averages (<= 288 points/day) for lossless offline Stress & Energy v3!
        let dayStartEp = Int64(cal.startOfDay(for: snap.day).timeIntervalSince1970)
        var hrBinSums: [Int: (sum: Double, count: Int, maxEp: Int64)] = [:]
        for s in snap.intradayHrSamples where (30.0...235.0).contains(s.value) {
            let c = cal.dateComponents([.hour, .minute], from: s.date)
            let mod = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            let bin = min(max(mod / 5, 0), 287)
            let ep = Int64(s.date.timeIntervalSince1970)
            if var ex = hrBinSums[bin] {
                ex.sum += s.value
                ex.count += 1
                ex.maxEp = max(ex.maxEp, ep)
                hrBinSums[bin] = ex
            } else {
                hrBinSums[bin] = (s.value, 1, ep)
            }
        }
        for wk in workouts {
            for pt in (wk.hrSamples ?? []) where (30.0...235.0).contains(pt.value) {
                let bin = min(max(pt.minuteOfDay / 5, 0), 287)
                let ep = pt.epochSec ?? (dayStartEp + Int64(bin * 5 * 60))
                if var ex = hrBinSums[bin] {
                    ex.sum += pt.value
                    ex.count += 1
                    ex.maxEp = max(ex.maxEp, ep)
                    hrBinSums[bin] = ex
                } else {
                    hrBinSums[bin] = (pt.value, 1, ep)
                }
            }
        }
        let compactHr5m: [TimedBiometricPoint] = hrBinSums.keys.sorted().compactMap { bin in
            guard let item = hrBinSums[bin], item.count > 0 else { return nil }
            return TimedBiometricPoint(
                minuteOfDay: bin * 5,
                value: AppleHealthExportImporter.round1(item.sum / Double(item.count)),
                epochSec: item.maxEp
            )
        }

        let compactDayHrv: [TimedBiometricPoint] = toTimed(snap.intradayHrvSamples)
        let compactDaySpo2: [TimedBiometricPoint] = toTimed(snap.daytimeSpo2Samples)
        let compactDayResp: [TimedBiometricPoint] = toTimed(snap.daytimeRespSamples)

        return WatchRawDaySnapshot(
            dateIso: iso,
            capturedAtEpoch: Date().timeIntervalSince1970,
            asleepMinutes: asleepMin,
            inBedMinutes: inBedMin,
            deepMinutes: deepMin,
            remMinutes: remMin,
            coreMinutes: coreMin,
            awakeMinutes: awakeMin,
            sleepSession: sleepSession,
            healthKitNaps: hkNaps,
            hrvMs: hrvMs,
            hrvMethodLabel: hrvMs != nil ? snap.hrv.method : nil,
            hrvSampleCount: hrvMs != nil ? snap.hrv.sampleCount : nil,
            restingHrBpm: rhrVal,
            sleepingMeanHrBpm: sleepMeanHr,
            liveHrBpm: snap.liveHeartRate.flatMap { $0 > 28.0 ? Int($0.rounded()) : nil },
            respRateRpm: snap.vitals.meanRespiratoryRate.flatMap { $0 > 5.0 ? AppleHealthExportImporter.round1($0) : nil },
            spo2Percent: snap.vitals.meanSpO2.flatMap { $0 >= 60.0 ? AppleHealthExportImporter.round1($0) : nil },
            wristTempAbsoluteC: snap.vitals.tempAbsoluteCelsius.map { ($0 * 100.0).rounded() / 100.0 },
            wristTempDeltaC: snap.vitals.tempDeltaCelsius.map { AppleHealthExportImporter.round1($0) },
            sleepNoiseOver50Db: snap.sleepNoiseOver50Db,
            stepsCount: snap.steps,
            activeKcal: snap.activeCalories.map { Int($0.rounded()) },
            basalKcal: snap.basalCalories.flatMap { $0 > 100 ? Int($0.rounded()) : nil },
            daylightMinutes: snap.daylightMinutes,
            vo2MaxMlKgMin: snap.vo2Max.map { AppleHealthExportImporter.round1($0) },
            hrRecoveryBpm: workouts
                .compactMap({ wk -> (peak: Int, hrr: Double)? in
                    guard let hrr = wk.hrRecovery1MinBpm, hrr >= 4.0 else { return nil }
                    return (wk.hrRecoveryPeakHrBpm ?? wk.maxHrBpm ?? 0, hrr)
                })
                .max(by: { lhs, rhs in
                    if abs(lhs.peak - rhs.peak) >= 2 { return lhs.peak < rhs.peak }
                    return lhs.hrr < rhs.hrr
                })
                .map({ AppleHealthExportImporter.round1($0.hrr) })
                ?? snap.hrRecoveryBpm.map { AppleHealthExportImporter.round1($0) },
            bodyWeightKg: snap.bodyWeightKg.map { AppleHealthExportImporter.round1($0) },
            bodyFatPct: snap.bodyFatPct.map { AppleHealthExportImporter.round1($0) },
            leanMassKg: snap.leanMassKg.map { AppleHealthExportImporter.round1($0) },
            systolicBp: snap.systolicBp,
            diastolicBp: snap.diastolicBp,
            workouts: workouts,
            intradayHr5m: compactHr5m,
            stepBuckets5m: snap.intradayStepBuckets5m,
            activeKcalBuckets5m: snap.intradayActiveKcalBuckets5m,
            daytimeHrvSamples: compactDayHrv,
            daytimeSpo2Samples: compactDaySpo2,
            daytimeRespSamples: compactDayResp,
            hrZoneMinutes: Array(dailyZones6.dropFirst()),
            hrZone0Minutes: dailyZones6[0] > 0 ? dailyZones6[0] : nil,
            latestWatchWearEpoch: snap.latestWatchWearEpoch,
            latestHelioHealthKitEpoch: snap.latestHelioHealthKitEpoch,
            primaryWearableSourceLabel: snap.primaryWearableSourceLabel,
            wristTempSourceIsHelio: snap.vitals.tempSourceIsHelio
        )
    }

    /// **M2 Non-Destructive HealthKit Ingestion**:
    /// ONLY writes incoming Apple Watch snapshots into immutable `watchRawByDate` via `mergeNonRegressively`,
    /// then invokes the single pure commutative reconciler (`reconcileAllHistoryFromRawLayers`) so opening
    /// Apple Health can NEVER overwrite WHOOP Sleep, HRV, RHR, Recovery, or Naps!
    func ingestHealthKitSnapshots(_ snapshots: [DailyHealthSnapshot]) {
        guard !snapshots.isEmpty else { return }
        let sorted = snapshots.sorted { $0.day < $1.day }
        let cal = Calendar.current
        let observedPeak = WhoopPhysiologyEngine.computeObservedPeakHrBpm(
            history: Array(realHistory.values),
            profile: userProfile
        )
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(
            profile: userProfile,
            observedPeakHrBpm: observedPeak
        )
        let maxHr = Double(norms.maxHrBpm)
        var histBest1RM: [String: Double] = [:]
        for s in strengthLogs where s.completed && s.weightKg > 0 && s.reps > 0 {
            let k = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let e1rm = s.weightKg * (1.0 + Double(s.reps) / 30.0)
            if e1rm > (histBest1RM[k] ?? 0) { histBest1RM[k] = e1rm }
        }

        let priorDayHrs = realHistory.keys.sorted().suffix(7).compactMap { realHistory[$0]?.liveHrBpm.map(Double.init) }.filter { $0 > 35.0 }
        let dayHrRef = WhoopPhysiologyEngine.robustMedian(priorDayHrs)

        var updatedRaw = watchRawByDate
        var touchedAny = false
        for snap in sorted {
            let iso = isoFormatter.string(from: snap.day)
            let incomingRaw = buildWatchRawDaySnapshot(
                from: snap,
                priorDaytimeHrRef: dayHrRef,
                observedPeak: observedPeak,
                maxHr: maxHr,
                rhrFallback: norms.restingHrExpected,
                histBest1RM: histBest1RM,
                cal: cal
            )
            if incomingRaw.hasAnyTelemetry || updatedRaw[iso] != nil {
                let merged = WatchRawDaySnapshot.mergeNonRegressively(
                    existing: updatedRaw[iso],
                    incoming: incomingRaw,
                    allowExplicitClear: false
                )
                if merged != updatedRaw[iso] {
                    updatedRaw[iso] = merged
                    touchedAny = true
                }
            }
        }

        let nowEp = Date().timeIntervalSince1970
        let todayIso = isoFormatter.string(from: Date())
        let latestTodayWatchEp: Double? = {
            guard let rawToday = updatedRaw[todayIso] else { return nil }
            let wearEp = rawToday.latestWatchWearEpoch.flatMap { $0 <= nowEp + 300.0 ? $0 : nil }
            // Never let Amazfit Helio Strap / Zepp intraday HR masquerade as an Apple Watch worn signal!
            let isHelioDay = (rawToday.latestHelioHealthKitEpoch != nil) || (rawToday.primaryWearableSourceLabel != nil)
            if isHelioDay {
                return wearEp
            }
            let hrEp = rawToday.intradayHr5m.compactMap(\.epochSec).map(Double.init).filter { $0 <= nowEp + 300.0 }.max()
            return [wearEp, hrEp].compactMap { $0 }.max()
        }()
        if let ep = latestTodayWatchEp {
            lastWatchWornSignalEpoch = max(min(lastWatchWornSignalEpoch ?? 0, nowEp + 300.0), ep)
            if ep > watchReportedStatusAtEpoch + 120.0 {
                watchReportedIsCharging = false
            }
        }

        if touchedAny {
            watchRawByDate = updatedRaw
            healthKitAuthorized = true
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: true, persist: true)
        }
        evaluateAutoSensorFusionModeIfNeeded(force: true)
    }

    /// Identifies workouts originating from live Apple HealthKit (UUID identifier + non-empty HealthKit source name),
    /// distinguishing them cleanly from manual Improving sessions (`sourceName == nil`) and Shortcuts/WHOOP/XML imports (`sh_wk_`/`wh_wk_`/`ah_wk_`).
    static func isHealthKitImportedWorkout(_ workout: EffortEventItem) -> Bool {
        guard UUID(uuidString: workout.id) != nil else { return false }
        guard let src = workout.sourceName?.trimmingCharacters(in: .whitespacesAndNewlines), !src.isEmpty else {
            return false
        }
        return true
    }
    #endif

    /// Identifies HRV labels originating from direct WHOOP 4.0 / 5.0 BLE continuous beat-to-beat R-R
    /// so WHOOP BLE nights maintain their own isolated causal HRV baseline pool without mixing with Watch sparse nights.
    static func isWhoopBleHrvLabel(_ label: String?) -> Bool {
        guard let up = label?.uppercased(), !up.isEmpty else { return false }
        return up.contains("WHOOP 4.0") || up.contains("WHOOP 5.0") || up.contains("WHOOP BLE")
    }

    func setPreferredWhoopModel(_ model: WhoopModel) {
        preferredWhoopModel = model
        UserDefaults.standard.set(model.rawValue, forKey: "selectedWhoopModel")
        if !whoopConnected {
            whoopDeviceName = model.displayName
        }
        persistState()
    }

    func setDualSensorFusionMode(_ mode: DualSensorFusionMode, userInitiated: Bool = true) {
        if userInitiated {
            manualFusionOverrideCombinationKey = currentSensorWearSnapshot.combinationKey
        }
        guard dualSensorFusionMode != mode else { return }
        dualSensorFusionMode = mode
        if !whoopSensorCacheByDate.isEmpty || !watchRawByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(
                triggerNapNotifications: false,
                persist: true,
                bypassMorningLock: userInitiated
            )
        }
        invalidateSectionCoachingCache(sections: [.hoy, .recuperacion, .sueno, .estres, .energia, .esfuerzo])
        dataRevision += 1
        persistState()
    }

    func setAutoSensorModeSwitching(_ enabled: Bool) {
        guard autoSensorModeSwitchingEnabled != enabled else { return }
        autoSensorModeSwitchingEnabled = enabled
        if enabled {
            manualFusionOverrideCombinationKey = nil
            evaluateAutoSensorFusionModeIfNeeded(force: true)
        }
        persistState()
    }

    func recordWatchWornSignal(at date: Date = Date()) {
        let ep = date.timeIntervalSince1970
        let prev = lastWatchWornSignalEpoch
        let transitioned = (prev == nil) || (ep - (prev ?? 0) > 120.0) || (watchReportedIsCharging == true)
        lastWatchWornSignalEpoch = max(prev ?? 0, ep)
        if ep >= watchReportedStatusAtEpoch {
            watchReportedIsCharging = false
        }
        // Only bypass the 15 s fusion throttle on genuine wear-state transition (not on steady 2 Hz Watch telemetry!).
        evaluateAutoSensorFusionModeIfNeeded(now: date, force: transitioned)
    }

    func updateWatchConnectivityState(isPaired: Bool, isAppInstalled: Bool, isReachable: Bool) {
        if isPaired && isAppInstalled {
            watchConnectivityIsReachable = isReachable
        } else {
            watchConnectivityIsReachable = nil
        }
        evaluateAutoSensorFusionModeIfNeeded(force: true)
    }

    func recordWatchDeviceStatus(batteryPct: Int?, isCharging: Bool?, at date: Date = Date()) {
        let ep = date.timeIntervalSince1970
        guard ep >= watchReportedStatusAtEpoch - 5.0 else { return }
        watchReportedStatusAtEpoch = ep
        if let pct = batteryPct, (0...100).contains(pct) {
            watchReportedBatteryPct = pct
        }
        if let charging = isCharging {
            watchReportedIsCharging = charging
            if !charging && (batteryPct ?? 100) > 1 {
                // Watch app actively opened while unplugged -> positive signal Watch is alive & powered on
                lastWatchWornSignalEpoch = max(lastWatchWornSignalEpoch ?? 0, ep)
            }
        }
        evaluateAutoSensorFusionModeIfNeeded(now: date, force: true)
    }

    /// Evaluates current wear state of Apple Watch and WHOOP BLE with anti-flap hysteresis and,
    /// when `autoSensorModeSwitchingEnabled` is ON, switches `dualSensorFusionMode` losslessly between
    /// `.autoBestOfBoth` (both worn), `.whoopPrimary` (Watch off-wrist/charging/dead), and `.appleWatchPrimary` (WHOOP off-wrist).
    func evaluateAutoSensorFusionModeIfNeeded(now: Date = Date(), force: Bool = false) {
        let nowEp = now.timeIntervalSince1970
        if !force && (nowEp - lastWearEvaluationAtEpoch) < 15.0 {
            return
        }
        lastWearEvaluationAtEpoch = nowEp

        let cal = Calendar.current
        let todayIso = isoFormatter.string(from: now)
        let yesterdayIso = cal.date(byAdding: .day, value: -1, to: now).map { isoFormatter.string(from: $0) }

        // Strictly Apple Watch-verified HR & activeEnergyBurned timestamps!
        // NEVER use `stepBuckets5m` (iPhone M-series pedometer writes steps even when Apple Watch is dead at 0%!)
        // and NEVER use unfiltered `activeKcalBuckets5m`.
        var bestWatchHrEp = lastWatchWornSignalEpoch.flatMap { $0 <= nowEp + 300.0 ? $0 : nil }
        var bestWatchActEp: Double? = nil
        for iso in [todayIso, yesterdayIso].compactMap({ $0 }) {
            if let snap = watchRawByDate[iso] {
                if let wearEp = snap.latestWatchWearEpoch, wearEp <= nowEp + 300.0 {
                    bestWatchActEp = max(bestWatchActEp ?? 0, wearEp)
                    bestWatchHrEp = max(bestWatchHrEp ?? 0, wearEp)
                } else if snap.latestHelioHealthKitEpoch == nil && snap.primaryWearableSourceLabel == nil,
                          let ep = snap.intradayHr5m.compactMap(\.epochSec).map(Double.init).filter({ $0 <= nowEp + 300.0 }).max() {
                    bestWatchHrEp = max(bestWatchHrEp ?? 0, ep)
                }
            }
        }

        let effectiveLatestWatchSignal = [bestWatchHrEp, bestWatchActEp].compactMap { $0 }.max()
        let statusAge = nowEp - watchReportedStatusAtEpoch
        let statusFresh = watchReportedStatusAtEpoch > 0 && statusAge <= 45.0 * 60.0
        let newerWristSignalOverridesCharging: Bool = {
            guard let sig = effectiveLatestWatchSignal, watchReportedStatusAtEpoch > 0 else { return false }
            return sig > watchReportedStatusAtEpoch + 120.0
        }()
        let effectiveWatchCharging: Bool? = (statusFresh && !newerWristSignalOverridesCharging) ? watchReportedIsCharging : nil
        let effectiveWatchBattery: Int? = statusFresh ? watchReportedBatteryPct : nil
        let hasRecentHkSync: Bool = {
            if healthKitSyncing { return false }
            if customPersistenceURL != nil { return true }
            return lastHealthKitPersistedSyncEpoch > 0 || !watchRawByDate.isEmpty
        }()

        var bestWhoopEp = whoopLastWornSignalEpoch.flatMap { $0 <= nowEp + 300.0 ? $0 : nil }
        for iso in [todayIso, yesterdayIso].compactMap({ $0 }) {
            if let ep = whoopSensorCacheByDate[iso]?.binsByMinute.values
                .filter({ $0.hrSampleCount > 0 && Double($0.epochSec) <= nowEp + 300.0 })
                .map({ Double($0.epochSec) })
                .max() {
                bestWhoopEp = max(bestWhoopEp ?? 0, ep)
            }
        }

        let watchHasTodaySleep = (watchRawByDate[todayIso]?.asleepMinutes ?? 0) >= RealBiometricDaySummary.minimumPrimarySleepMinutes
        let whoopOvernightBins = DualSensorFusionEngine.overnightBins(forWakeDateIso: todayIso, cache: whoopSensorCacheByDate)
            .filter { ($0.offWristSec ?? 0) < 180 && $0.hrSampleCount > 0 }
            .count
        let todaySleepFromWhoop = (realHistory[todayIso]?.hasRecordedSleep ?? false)
            && (realHistory[todayIso]?.sleepSession?.sourceName?.lowercased().contains("whoop") == true)
        let whoopHasTodaySleep = whoopOvernightBins >= 36 || todaySleepFromWhoop

        let input = SensorWearEvaluationInput(
            nowEpoch: nowEp,
            hasWatchConfigured: healthKitAuthorized || healthKitPreviouslyAuthorized || !watchRawByDate.isEmpty,
            watchLastHrEpoch: bestWatchHrEp,
            watchHasTodayPrimarySleep: watchHasTodaySleep,
            whoopHasStrapOrData: whoopConnected || whoopHasSavedStrap || !whoopSensorCacheByDate.isEmpty,
            whoopConnected: whoopConnected,
            whoopSkinContactDetected: whoopSkinContactDetected,
            whoopOffWristSinceEpoch: whoopOffWristSinceEpoch,
            whoopLastWornEpoch: bestWhoopEp,
            whoopHasTodayPrimarySleep: whoopHasTodaySleep,
            currentMode: dualSensorFusionMode,
            watchLastActivityEpoch: bestWatchActEp,
            watchIsReachable: watchConnectivityIsReachable,
            watchIsCharging: effectiveWatchCharging,
            watchBatteryPct: effectiveWatchBattery,
            hasRecentHealthKitSync: hasRecentHkSync
        )

        let snap = DeviceWearModeEngine.evaluate(input)
        if currentSensorWearSnapshot != snap {
            currentSensorWearSnapshot = snap
        }

        // If physical wear combination changed since a manual user override, resume auto-switching cleanly!
        if let overrideKey = manualFusionOverrideCombinationKey, overrideKey != snap.combinationKey {
            manualFusionOverrideCombinationKey = nil
        }

        guard autoSensorModeSwitchingEnabled,
              manualFusionOverrideCombinationKey == nil,
              let recommended = snap.recommendedMode,
              recommended != dualSensorFusionMode else {
            return
        }

        setDualSensorFusionMode(recommended, userInitiated: false)
        appendBleLog("🤖 Cambio automático de modo → \(recommended.displayName) (\(snap.reason))")
        if !isRestoringPersistedState && customPersistenceURL == nil {
            presentSyncBanner(.notice("Modo auto: \(recommended.displayName)"), autoDismissAfter: 2.6)
        }
    }

    func setWhoopBroadcastHr(_ enabled: Bool) {
        whoopBroadcastHrEnabled = enabled
        if whoopConnected {
            whoopBleReader.setBroadcastHR(enabled: enabled)
        }
        persistState()
    }

    func setPhoneBleHrBroadcaster(_ enabled: Bool) {
        phoneBleHrBroadcasterEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: WhoopHrBroadcaster.defaultsKey)
        if enabled {
            phoneHrBroadcaster.onLog = { [weak self] line in
                self?.appendBleLog(line)
            }
            phoneHrBroadcaster.start()
            if let liveHr = liveBleTelemetry.liveHrBpm ?? helioTelemetry.liveHrBpm {
                phoneHrBroadcaster.update(heartRate: liveHr)
            }
        } else {
            phoneHrBroadcaster.stop()
            liveBleTelemetry.phoneHrBroadcasterAdvertising = false
            liveBleTelemetry.phoneHrBroadcasterSubscribers = 0
            liveBleTelemetry.phoneHrBroadcasterStatusNote = nil
        }
    }

    func verifyWhoopStrapAlarm() {
        guard whoopConnected else {
            appendBleLog("Conecta tu WHOOP antes de verificar la alarma en firmware")
            return
        }
        whoopBleReader.verifyStrapAlarm()
    }

    func testWhoopStrapAlarmNow() {
        guard whoopConnected else {
            appendBleLog("Conecta tu WHOOP antes de probar el motor de alarma")
            return
        }
        whoopBleReader.runStrapAlarmNow()
    }

    func probeWhoopExtendedBattery() {
        guard whoopConnected else {
            appendBleLog("Conecta tu WHOOP antes de consultar batería extendida")
            return
        }
        whoopBleReader.probeExtendedBatteryAndPack()
    }

    func rebootConnectedWhoopStrap() {
        guard whoopConnected else {
            appendBleLog("Conecta tu WHOOP antes de solicitar un reinicio remoto")
            return
        }
        whoopBleReader.rebootStrap()
        presentSyncBanner(.notice("Reiniciando WHOOP (cmd 29)…"), autoDismissAfter: 3.0)
    }

    func setWhoopFirmwareAlarmSync(_ enabled: Bool) {
        if !enabled && whoopFirmwareAlarmSyncEnabled { whoopAlarmDisarmPending = true }
        whoopFirmwareAlarmSyncEnabled = enabled
        syncWhoopFirmwareAlarmIfConnected()
        persistState()
    }

    func setWhoopWorkoutHaptics(_ enabled: Bool) {
        whoopWorkoutHapticsEnabled = enabled
        persistState()
    }

    func sendWhoopHapticTest() {
        whoopBleReader.sendHapticTest()
    }

    func sendWhoopHapticPattern(_ pattern: WhoopHapticPattern, loops: Int? = nil) {
        whoopBleReader.sendHapticPattern(pattern, loops: loops)
    }

    func triggerWhoopWorkoutHapticIfEnabled(_ pattern: WhoopHapticPattern, loops: Int? = nil) {
        guard whoopWorkoutHapticsEnabled, whoopConnected, !whoopOffloadingHistory else { return }
        whoopBleReader.sendHapticPattern(pattern, loops: loops)
    }

    func stopWhoopHaptics() {
        whoopBleReader.stopHaptics()
    }

    func startWhoopOpticalMonitor() {
        guard whoopConnected else {
            appendBleLog("Conecta tu WHOOP 4.0 antes de abrir el monitor óptico PPG")
            return
        }
        guard !whoopOffloadingHistory else {
            appendBleLog("Espera a que termine la sincronización antes de iniciar el monitor óptico PPG")
            return
        }
        guard !liveStrengthSession.isSessionActive else {
            appendBleLog("Monitor óptico PPG no disponible durante una sesión de fuerza VBT 100 Hz")
            return
        }
        whoopOpticalAnalyzer.reset()
        liveBleTelemetry.liveOpticalWaveform = []
        liveBleTelemetry.liveOpticalEstimatedBpm = nil
        liveBleTelemetry.liveOpticalRespRpm = nil
        liveBleTelemetry.liveOpticalQualityPct = 0
        liveBleTelemetry.liveOpticalPerfusionPct = 0
        liveBleTelemetry.liveOpticalPulseDetected = false
        liveBleTelemetry.liveOpticalPacketsCount = 0
        whoopBleReader.startLiveOpticalStream()
    }

    func stopWhoopOpticalMonitor() {
        whoopBleReader.stopLiveOpticalStream()
        liveBleTelemetry.isLiveOpticalStreaming = false
    }

    func probeWhoopBodyLocation() {
        guard whoopConnected else {
            appendBleLog("Conecta tu WHOOP para consultar la ubicación corporal")
            return
        }
        whoopBleReader.probeBodyLocationAndStatus()
    }

    @discardableResult
    func renameWhoopStrap(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let ok = whoopBleReader.renameStrapHarvard(trimmed)
        if ok {
            presentSyncBanner(.notice("Renombrando WHOOP… se reiniciará"), autoDismissAfter: 3.0)
        }
        return ok
    }

    func abortWhoopSync() {
        whoopBleReader.abortHistoricalData()
        whoopOffloadingHistory = false
        appendBleLog("Descarga histórica WHOOP detenida (los datos sin confirmar siguen a salvo en la pulsera)")
        presentSyncBanner(.notice("Descarga WHOOP detenida"), autoDismissAfter: 2.0)
        applyDeferredWhoopSetupIfIdle()
    }

    func syncWhoopFirmwareAlarmIfConnected() {
        guard whoopConnected else { return }
        // Never inject alarm commands mid-offload (they compete with HISTORICAL_DATA_RESULT ACKs on WHOOP 4.0).
        guard !whoopOffloadingHistory else {
            whoopPostOffloadSetupPending = true
            return
        }
        guard whoopFirmwareAlarmSyncEnabled && smartAlarmEnabled else {
            // Only disarm when the user actually turned an armed alarm off (#730) — never on every connect.
            if whoopAlarmDisarmPending {
                whoopBleReader.disableStrapAlarm()
                whoopAlarmDisarmPending = false
            }
            return
        }
        let needMin = tonightSleepNeedBreakdown.totalMin
        let watchCfg = notificationSettings.toWatchConfig(enabled: true, sleepNeedMinutes: needMin)
        if let sched = SmartWakeEngine.computeNextSchedule(config: watchCfg) {
            _ = whoopBleReader.armStrapAlarm(wakeDate: sched.targetWakeDate)
        }
    }

    func toggleWhoopScan() {
        if whoopScanning {
            whoopBleReader.stopScanning()
            whoopScanning = false
        } else {
            // Let WhoopBLEReader.$connectionState drive `whoopScanning` so reconnecting directly to a
            // saved peripheral (.connecting) never leaves the button stuck in "Detener"!
            whoopBleReader.startScanning(for: preferredWhoopModel)
        }
    }

    func disconnectWhoop() {
        whoopBleReader.disconnect()
        whoopConnected = false
        whoopScanning = false
        whoopOffloadingHistory = false
    }

    func forgetPairedWhoopStrap() {
        whoopBleReader.forgetPairedStrap()
        whoopConnected = false
        whoopScanning = false
        whoopOffloadingHistory = false
        whoopHasSavedStrap = false
        bleLogs = (["Pulsera WHOOP olvidada · Pulsa Escanear para emparejar de nuevo"] + bleLogs).prefix(20).map { $0 }
    }

    /// Applies deferred optional WHOOP setup (broadcast HR / firmware alarm) once the link is idle.
    func applyDeferredWhoopSetupIfIdle() {
        guard whoopPostOffloadSetupPending, whoopConnected, !whoopOffloadingHistory else { return }
        whoopPostOffloadSetupPending = false
        if whoopBroadcastHrEnabled {
            whoopBleReader.setBroadcastHR(enabled: true)
        }
        syncWhoopFirmwareAlarmIfConnected()
        if whoopWearPlacementMode == .auto {
            whoopBleReader.probeBodyLocationAndStatus()
        }
    }

    func retryWhoopConnectionAfterPairingIssue() {
        whoopBleReader.retryConnectionClearingPause(model: preferredWhoopModel)
        presentSyncBanner(.syncing("Reconectando WHOOP…"))
    }

    func forceWhoopSync() {
        bleStallRetryCount = 0
        bleStallRetryTask?.cancel()
        bleStallRetryTask = nil
        guard whoopConnected else {
            // Manual tap: the reader queues a .manual sync for when the link becomes ready.
            whoopBleReader.triggerBackfillIfAllowed(manual: true)
            return
        }
        guard !whoopOffloadingHistory else {
            appendBleLog("Descarga histórica WHOOP ya en curso")
            return
        }
        guard !liveStrengthSession.isSessionActive else {
            appendBleLog("Sincronización pausada durante sesión de fuerza VBT 100 Hz")
            return
        }
        // Route cleanly through gated Backfill (refreshes GET_CLOCK + GET_DATA_RANGE before SEND_HISTORICAL_DATA)
        // instead of blasting unguarded commands that could collide or inject 1 Hz HR noise mid-offload!
        presentSyncBanner(.syncing("Sincronizando WHOOP…"))
        whoopBleReader.triggerBackfillIfAllowed(manual: true)
    }

    func bindWhoopBle() {
        whoopHasSavedStrap = (whoopBleReader.lastKnownStrapUUID != nil)
        liveBleTelemetry.connectionState = whoopBleReader.connectionState
        liveBleTelemetry.cachedDaysCount = whoopSensorCacheByDate.count

        // Wire zero-MainActor, zero-JSON binary SQLite WAL chunk journaler so WHOOP receives CMD 23 ACK in < 0.3 ms!
        let sqliteForFastAck = sqliteStore
        whoopBleReader.setImmediateRawChunkPersistHandler { envelope in
            sqliteForFastAck.appendWhoopPendingRawChunk(envelope)
        }
        whoopBleReader.setImmediateChunkPersistHandler { streams, family in
            let familyRaw = (family == .whoop5) ? "whoop5" : "whoop4"
            return sqliteForFastAck.appendWhoopPendingChunk(streams: streams, familyRaw: familyRaw)
        }

        whoopBleReader.$connectionState
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] st in
                guard let self else { return }
                self.liveBleTelemetry.connectionState = st
                let nowConnected = (st == .ready)
                let nowScanning = (st == .scanning)
                if self.whoopConnected != nowConnected {
                    self.whoopConnected = nowConnected
                }
                if !nowConnected {
                    self.whoopDeferredSetupTask?.cancel()
                    self.whoopDeferredSetupTask = nil
                    self.whoopLiveHrBpm = nil
                    self.whoopSkinContactDetected = nil
                    self.whoopOffWristSinceEpoch = nil
                    self.whoopIsCharging = false
                    self.whoopBatteryPackPct = nil
                    self.liveBleTelemetry.isLiveOpticalStreaming = false
                    self.liveBleTelemetry.liveOpticalPulseDetected = false
                    self.whoopOpticalAnalyzer.reset()
                    if self.liveBiofeedback.vagalActive { self.stopVagalResonanceSession() }
                    if self.liveBiofeedback.orthoActive { self.cancelOrthostaticTest() }
                    self.whoopLastRealtimeRrEpoch = 0
                    self.whoopLiveRrActiveSource = nil
                    self.whoopLiveRrBinId = nil
                    self.whoopLiveRrBinSamples.removeAll(keepingCapacity: true)
                    self.whoopLiveRrLastFlushCount = 0
                    if self.whoopOffloadingHistory {
                        self.whoopOffloadingHistory = false
                        self.liveBleTelemetry.isOffloadingHistory = false
                        self.liveBleTelemetry.offloadProgress = nil
                        self.liveBleTelemetry.offloadPagesPerSecond = nil
                        self.liveBleTelemetry.offloadEstimatedSecondsRemaining = nil
                        self.updateWhoopOffloadSystemProtection(active: false)
                        self.drainBufferedWhoopOffloadChunks()
                        self.flushPendingWhoopCompactionAsync(skipStats: true)
                        self.presentSyncBanner(.notice("WHOOP desconectada · datos a salvo en la pulsera"), autoDismissAfter: 2.5)
                    }
                }
                if self.whoopScanning != nowScanning {
                    self.whoopScanning = nowScanning
                }
                if st == .ready {
                    let resolvedModel = self.whoopBleReader.connectedModel ?? self.preferredWhoopModel
                    if self.preferredWhoopModel != resolvedModel {
                        self.preferredWhoopModel = resolvedModel
                    }
                    let resolvedName = self.whoopBleReader.strapName ?? resolvedModel.displayName
                    if self.whoopDeviceName != resolvedName {
                        self.whoopDeviceName = resolvedName
                    }
                    // Truly defer optional setup commands (cmd 84 body location, broadcast HR, alarm) until AFTER
                    // the post-bond GET_CLOCK + GET_DATA_RANGE + SEND_HISTORICAL_DATA window completes!
                    self.whoopPostOffloadSetupPending = true
                    self.whoopDeferredSetupTask?.cancel()
                    self.whoopDeferredSetupTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 5_000_000_000)
                        guard !Task.isCancelled, let self else { return }
                        self.whoopDeferredSetupTask = nil
                        self.applyDeferredWhoopSetupIfIdle()
                    }
                    if self.liveStrengthSession.isSessionActive {
                        self.liveStrengthSession.ensureWhoopImuStreamingIfConnected(store: self)
                    }
                }
                self.evaluateAutoSensorFusionModeIfNeeded(force: true)
            }
            .store(in: &cancellables)

        whoopBleReader.$latestHeartRate
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] hr in
                guard let self else { return }
                // Authoritative sanitized live HR from WhoopBLEReader (RR cross-checked, spike-filtered, 20s stale expiry)
                self.whoopLiveHrBpm = hr
                if self.phoneBleHrBroadcasterEnabled, let hr {
                    self.phoneHrBroadcaster.update(heartRate: hr)
                }
            }
            .store(in: &cancellables)

        whoopBleReader.$latestBatteryPercent
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] pct in
                if let pct {
                    if self?.whoopBatteryPct != pct {
                        self?.whoopBatteryPct = pct
                    }
                    if self?.liveBleTelemetry.batteryPercent != pct {
                        self?.liveBleTelemetry.batteryPercent = pct
                    }
                }
            }
            .store(in: &cancellables)

        whoopBleReader.$isCharging
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] charging in
                self?.whoopIsCharging = charging
            }
            .store(in: &cancellables)

        whoopBleReader.$batteryPackPercent
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] packPct in
                self?.whoopBatteryPackPct = packPct
            }
            .store(in: &cancellables)

        whoopBleReader.$isOffloadingHistory
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] active in
                guard let self else { return }
                let wasOffloading = self.whoopOffloadingHistory
                if active {
                    self.whoopDeferredSetupTask?.cancel()
                    self.whoopDeferredSetupTask = nil
                }
                if self.whoopOffloadingHistory != active {
                    self.whoopOffloadingHistory = active
                }
                if self.liveBleTelemetry.isOffloadingHistory != active {
                    self.liveBleTelemetry.isOffloadingHistory = active
                }
                self.updateWhoopOffloadSystemProtection(active: active)
                if wasOffloading && !active {
                    self.applyDeferredWhoopSetupIfIdle()
                }
            }
            .store(in: &cancellables)

        whoopBleReader.$isLiveOpticalStreaming
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] streaming in
                self?.liveBleTelemetry.isLiveOpticalStreaming = streaming
            }
            .store(in: &cancellables)

        whoopBleReader.$latestBodyLocation
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] loc in
                if let loc {
                    self?.liveBleTelemetry.latestBodyLocation = loc
                }
            }
            .store(in: &cancellables)

        whoopBleReader.$offloadChunksAckedThisSession
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] n in self?.liveBleTelemetry.offloadChunksAcked = n }
            .store(in: &cancellables)

        whoopBleReader.$offloadProgress
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] p in self?.liveBleTelemetry.offloadProgress = p }
            .store(in: &cancellables)

        whoopBleReader.$offloadCurrentChunkUnix
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] u in self?.liveBleTelemetry.offloadCurrentChunkUnix = u }
            .store(in: &cancellables)

        whoopBleReader.$offloadBatchIndex
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] b in self?.liveBleTelemetry.offloadBatchIndex = b }
            .store(in: &cancellables)

        whoopBleReader.$offloadSessionStartBacklogPages
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] sp in self?.liveBleTelemetry.offloadSessionStartBacklogPages = sp }
            .store(in: &cancellables)

        whoopBleReader.$offloadFramesThisSession
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] f in self?.liveBleTelemetry.offloadFramesThisSession = f }
            .store(in: &cancellables)

        whoopBleReader.$offloadPagesPerSecond
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] rate in self?.liveBleTelemetry.offloadPagesPerSecond = rate }
            .store(in: &cancellables)

        whoopBleReader.$offloadEstimatedSecondsRemaining
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] eta in self?.liveBleTelemetry.offloadEstimatedSecondsRemaining = eta }
            .store(in: &cancellables)

        whoopBleReader.$lastSyncedChunkUnix
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] u in self?.liveBleTelemetry.lastSyncedChunkUnix = u }
            .store(in: &cancellables)

        whoopBleReader.$lastDisconnectReasonText
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] r in self?.liveBleTelemetry.lastDisconnectReason = r }
            .store(in: &cancellables)

        whoopBleReader.$pairingGuideHint
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] h in self?.liveBleTelemetry.pairingGuideHint = h }
            .store(in: &cancellables)

        whoopBleReader.$rapidReconnectPaused
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] p in self?.liveBleTelemetry.rapidReconnectPaused = p }
            .store(in: &cancellables)

        whoopBleReader.$firmwareVersion
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] fw in
                if self?.whoopFirmwareVersion != fw {
                    self?.whoopFirmwareVersion = fw
                }
            }
            .store(in: &cancellables)

        whoopBleReader.$backlogPagesBehind
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] pages in
                self?.whoopBacklogPagesBehind = pages
            }
            .store(in: &cancellables)

        whoopBleReader.$strapClockDriftSeconds
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] drift in
                self?.whoopClockDriftSeconds = drift
            }
            .store(in: &cancellables)

        whoopBleReader.$lastKnownStrapUUID
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] uuid in
                let saved = (uuid != nil)
                if self?.whoopHasSavedStrap != saved {
                    self?.whoopHasSavedStrap = saved
                }
            }
            .store(in: &cancellables)

        whoopBleReader.$encryptedBondVerified
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] ok in self?.liveBleTelemetry.encryptedBondVerified = ok }
            .store(in: &cancellables)

        whoopBleReader.$helloSuppressedForStrap
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] sup in self?.liveBleTelemetry.helloSuppressedForStrap = sup }
            .store(in: &cancellables)

        whoopBleReader.$stuckStrapDetected
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] stuck in self?.liveBleTelemetry.stuckStrapDetected = stuck }
            .store(in: &cancellables)

        whoopBleReader.$lastSyncAttributionText
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] txt in self?.liveBleTelemetry.lastSyncAttributionText = txt }
            .store(in: &cancellables)

        whoopBleReader.$pendingSyncDiagnosticText
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] txt in self?.liveBleTelemetry.pendingSyncDiagnosticText = txt }
            .store(in: &cancellables)

        whoopBleReader.$verifiedAlarmEpochSec
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] ep in self?.liveBleTelemetry.verifiedAlarmEpochSec = ep }
            .store(in: &cancellables)

        whoopBleReader.$alarmReadbackStatusText
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] txt in self?.liveBleTelemetry.alarmReadbackStatusText = txt }
            .store(in: &cancellables)

        whoopBleReader.$extendedBatteryVoltageV
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] v in self?.liveBleTelemetry.extendedBatteryVoltageV = v }
            .store(in: &cancellables)

        whoopBleReader.$extendedBatteryReport
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] rep in self?.liveBleTelemetry.extendedBatteryReport = rep }
            .store(in: &cancellables)

        phoneHrBroadcaster.$isAdvertising
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] adv in self?.liveBleTelemetry.phoneHrBroadcasterAdvertising = adv }
            .store(in: &cancellables)

        phoneHrBroadcaster.$subscriberCount
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] cnt in self?.liveBleTelemetry.phoneHrBroadcasterSubscribers = cnt }
            .store(in: &cancellables)

        phoneHrBroadcaster.$statusNote
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] note in self?.liveBleTelemetry.phoneHrBroadcasterStatusNote = note }
            .store(in: &cancellables)

        if customPersistenceURL == nil && phoneBleHrBroadcasterEnabled {
            phoneHrBroadcaster.onLog = { [weak self] line in
                self?.appendBleLog(line)
            }
            phoneHrBroadcaster.start()
        }

        let reader = whoopBleReader
        bleStreamTask = Task { [weak self] in
            for await reading in reader.readings {
                if Task.isCancelled { break }
                guard let self else { break }
                self.rawBlePacketCount += 1
                let nowTs = Date().timeIntervalSince1970
                if (nowTs - self.lastBlePacketUiSyncAt) >= 0.5 || self.rawBlePacketCount <= 3 {
                    self.lastBlePacketUiSyncAt = nowTs
                    self.whoopPacketsReceived = self.rawBlePacketCount
                }
                switch reading {
                case .standardHeartRate(let bpm, let rrMs, let contact, let ts):
                    // Reject off-wrist optical noise cleanly when the strap explicitly flags no skin contact!
                    guard contact != .supportedNotDetected else {
                        self.whoopLiveHrBpm = nil
                        let wasOnWrist = self.whoopSkinContactDetected != false
                        self.whoopSkinContactDetected = false
                        if self.whoopOffWristSinceEpoch == nil {
                            self.whoopOffWristSinceEpoch = nowTs
                        }
                        self.evaluateAutoSensorFusionModeIfNeeded(now: ts, force: wasOnWrist)
                        continue
                    }
                    let transitionedToWorn = (self.whoopSkinContactDetected != true)
                    self.whoopSkinContactDetected = true
                    self.whoopOffWristSinceEpoch = nil
                    self.whoopLastWornSignalEpoch = max(self.whoopLastWornSignalEpoch ?? 0, ts.timeIntervalSince1970)
                    if transitionedToWorn {
                        self.evaluateAutoSensorFusionModeIfNeeded(now: ts, force: true)
                    }
                    if (28...235).contains(bpm) {
                        // Single source of truth: `whoopLiveHrBpm` is driven exclusively by `whoopBleReader.$latestHeartRate`
                        // so 20s stale expiry, background clear & WRIST_OFF clear stay 100% synchronized.
                        if self.liveStrengthSession.isSessionActive {
                            self.liveStrengthSession.ingestExternalLiveHr(bpm)
                        }
                        if self.helioLiveWorkout.isActive {
                            self.helioLiveWorkout.ingestLiveHeartRate(bpm: bpm, at: ts)
                        }
                        if self.liveWorkout.isActive {
                            let src = AppDistributionChannel.supportsProprietaryWearableProtocols ? "WHOOP BLE" : "Sensor BLE"
                            let ch: LiveWorkoutHrChannel = AppDistributionChannel.supportsProprietaryWearableProtocols ? .whoopBle : .genericBle
                            self.liveWorkout.ingestLiveHeartRate(bpm: bpm, sourceName: src, channel: ch, at: ts)
                        }
                        self.ingestLiveHrIntoCardioCoach(bpm, now: ts)
                        self.evaluateCircadianDlmoHapticIfNeeded(now: ts)
                    }
                    // Buffer clean RR intervals (300..2000 ms) into rolling 5-min accumulator so live BLE overnight
                    // stretches preserve continuous 5-min RMSSD bins (never throwing away single-beat ticks!).
                    let validRrInt = rrMs.filter { (300...2000).contains($0) }
                    let validRr = validRrInt.map(Double.init)
                    if !validRr.isEmpty {
                        if nowTs - self.lastWhoopRealtimeRrEpoch >= 5.0 {
                            self.ingestLiveRrIntoBiofeedback(validRrInt, timestamp: ts)
                        }
                        self.whoopPendingRrBuffer.append(contentsOf: validRr)
                        if self.whoopPendingRrBuffer.count > 120 {
                            self.whoopPendingRrBuffer.removeFirst(self.whoopPendingRrBuffer.count - 120)
                        }
                        let family = (self.whoopBleReader.connectedModel ?? self.preferredWhoopModel).deviceFamily
                        let tsSec = Int(ts.timeIntervalSince1970)
                        let stdSrc: RRSourceChannel = (family == .whoop5) ? .whoop5Standard : .whoop4Standard
                        self.appendLiveWhoopRrSamples(
                            validRrInt.map { (ts: tsSec, rrMs: $0) },
                            family: family,
                            sourceChannel: stdSrc,
                            nowEpoch: nowTs
                        )
                    }
                    // Fold HR into NON-@Published WHOOP sensor cache at most every 10s (ZERO SwiftUI redraws!)
                    let now = Date()
                    let shouldCache = self.lastWhoopHistoryCommitAt == nil || now.timeIntervalSince(self.lastWhoopHistoryCommitAt!) >= 10.0
                    if shouldCache {
                        self.lastWhoopHistoryCommitAt = now
                        let family = (self.whoopBleReader.connectedModel ?? self.preferredWhoopModel).deviceFamily
                        let tsSec = Int(ts.timeIntervalSince1970)
                        let liveStream = Streams(
                            hr: (28...235).contains(bpm) ? [HRSample(ts: tsSec, bpm: bpm)] : []
                        )
                        let touchedLive = DualSensorFusionEngine.ingestStreamsIntoCache(
                            liveStream,
                            family: family,
                            cache: &self.whoopSensorCacheByDate,
                            isHistoricalOffload: false
                        )
                        if !self.hasImportedOrPairedRealData {
                            self.hasImportedOrPairedRealData = true
                            self.clearPreviewSeededArtifactsOnRealData()
                        }
                        if !touchedLive.isEmpty {
                            self.scheduleLiveDaytimeWhoopReconcileIfNeeded(now: now)
                        }
                    }
                    // Track live HR pulse in memory (`liveBleTelemetry.liveHrBpm`) without overwriting
                    // `realHistory[iso].liveHrBpm` (which represents the awake daytime mean HR from sensor fusion).
                    self.lastCommittedLiveHrBpm = bpm
                    self.lastWhoopLiveHrRealHistoryCommitAt = now
                case .liveFrame(_, let streams):
                    if let lastHr = streams.hr.last, (28...235).contains(lastHr.bpm) {
                        let realHr = lastHr.bpm
                        let wasOff = (self.whoopSkinContactDetected == false)
                        self.whoopSkinContactDetected = true
                        self.whoopOffWristSinceEpoch = nil
                        self.whoopLastWornSignalEpoch = max(self.whoopLastWornSignalEpoch ?? 0, Double(lastHr.ts))
                        if self.liveStrengthSession.isSessionActive {
                            self.liveStrengthSession.ingestExternalLiveHr(realHr)
                        }
                        let frameDate = Date(timeIntervalSince1970: nowTs)
                        if self.helioLiveWorkout.isActive {
                            self.helioLiveWorkout.ingestLiveHeartRate(bpm: realHr, at: frameDate)
                        }
                        if self.liveWorkout.isActive {
                            let src = AppDistributionChannel.supportsProprietaryWearableProtocols ? "WHOOP BLE" : "Sensor BLE"
                            let ch: LiveWorkoutHrChannel = AppDistributionChannel.supportsProprietaryWearableProtocols ? .whoopBle : .genericBle
                            self.liveWorkout.ingestLiveHeartRate(bpm: realHr, sourceName: src, channel: ch, at: frameDate)
                        }
                        self.ingestLiveHrIntoCardioCoach(realHr, now: frameDate)
                        self.evaluateCircadianDlmoHapticIfNeeded(now: frameDate)
                        if wasOff {
                            self.evaluateAutoSensorFusionModeIfNeeded(force: true)
                        }
                    }
                    for ev in streams.events {
                        if let transition = WhoopBLEReader.interpretChargingTransition(eventKind: ev.kind) {
                            self.whoopIsCharging = transition
                            if !transition { self.whoopBatteryPackPct = nil }
                        } else if ev.kind.hasPrefix("WRIST_OFF") {
                            let wasOn = (self.whoopSkinContactDetected != false)
                            self.whoopSkinContactDetected = false
                            self.whoopLiveHrBpm = nil
                            if self.whoopOffWristSinceEpoch == nil {
                                self.whoopOffWristSinceEpoch = Double(ev.ts > 1_700_000_000 ? ev.ts : Int(nowTs))
                            }
                            if wasOn {
                                self.appendBleLog("WHOOP retirada de la muñeca (WRIST_OFF)")
                                self.evaluateAutoSensorFusionModeIfNeeded(force: true)
                            }
                        } else if ev.kind.hasPrefix("WRIST_ON") {
                            let wasOff = (self.whoopSkinContactDetected == false)
                            self.whoopSkinContactDetected = true
                            self.whoopOffWristSinceEpoch = nil
                            self.whoopLastWornSignalEpoch = max(self.whoopLastWornSignalEpoch ?? 0, nowTs)
                            if wasOff {
                                self.appendBleLog("WHOOP colocada en la muñeca (WRIST_ON)")
                                self.evaluateAutoSensorFusionModeIfNeeded(force: true)
                            }
                        }
                    }
                    if let battCharging = streams.battery.last?.charging {
                        self.whoopIsCharging = battCharging
                    }
                    if !streams.hr.isEmpty || !streams.rr.isEmpty {
                        // @ObservationIgnored cache update -> ZERO main-thread SwiftUI redraws!
                        let family = (self.whoopBleReader.connectedModel ?? self.preferredWhoopModel).deviceFamily
                        if !streams.rr.isEmpty {
                            let validRtRr = streams.rr.map(\.rrMs).filter { (300...2000).contains($0) }
                            if !validRtRr.isEmpty {
                                self.lastWhoopRealtimeRrEpoch = nowTs
                                self.ingestLiveRrIntoBiofeedback(validRtRr, timestamp: Date(timeIntervalSince1970: nowTs))
                            }
                            let rtSrc: RRSourceChannel = (family == .whoop5) ? .whoop5Realtime : .whoop4Realtime
                            self.appendLiveWhoopRrSamples(
                                streams.rr.map { (ts: $0.ts, rrMs: $0.rrMs) },
                                family: family,
                                sourceChannel: rtSrc,
                                nowEpoch: nowTs
                            )
                        }
                        if !streams.hr.isEmpty || !streams.skinTemp.isEmpty || !streams.gravity.isEmpty || !streams.steps.isEmpty {
                            let touchedFrame = DualSensorFusionEngine.ingestStreamsIntoCache(
                                Streams(hr: streams.hr, skinTemp: streams.skinTemp, gravity: streams.gravity, steps: streams.steps),
                                family: family,
                                cache: &self.whoopSensorCacheByDate,
                                isHistoricalOffload: false
                            )
                            if !touchedFrame.isEmpty {
                                self.scheduleLiveDaytimeWhoopReconcileIfNeeded(now: Date(timeIntervalSince1970: nowTs))
                            }
                        }
                    }
                case .rawImu(let batch, _):
                    self.liveStrengthSession.ingestWhoopImuBatch(batch, store: self)
                case .rawOptical(let batch, _):
                    let metrics = self.whoopOpticalAnalyzer.ingest(batch)
                    self.liveBleTelemetry.liveOpticalWaveform = metrics.waveformTail
                    self.liveBleTelemetry.liveOpticalEstimatedBpm = metrics.estimatedBpm
                    self.liveBleTelemetry.liveOpticalRespRpm = metrics.estimatedRespRpm
                    self.liveBleTelemetry.liveOpticalQualityPct = metrics.signalQualityPct
                    self.liveBleTelemetry.liveOpticalPerfusionPct = metrics.perfusionPct
                    self.liveBleTelemetry.liveOpticalPulseDetected = metrics.pulseDetected
                    self.liveBleTelemetry.liveOpticalPacketsCount += 1
                    self.ingestOpticalBatchIntoBiofeedback(batch)
                case .bodyLocation(let reading):
                    self.liveBleTelemetry.latestBodyLocation = reading
                    self.handleBodyLocationCalibration(reading)
                case .historicalChunk(_, _, let endData, let streams, let persistedRowId):
                    self.ingestWhoopHistoricalChunk(streams: streams, endData: endData, persistedRowId: persistedRowId)
                case .historicalComplete:
                    self.bleStallRetryTask?.cancel()
                    self.bleStallRetryTask = nil
                    self.bleStallRetryCount = 0
                    self.whoopPacketsReceived = self.rawBlePacketCount
                    self.whoopOffloadingHistory = false
                    self.liveBleTelemetry.isOffloadingHistory = false
                    self.liveBleTelemetry.offloadProgress = nil
                    self.liveBleTelemetry.offloadPagesPerSecond = nil
                    self.liveBleTelemetry.offloadEstimatedSecondsRemaining = nil
                    self.updateWhoopOffloadSystemProtection(active: false)
                    self.pendingWhoopFusionTask?.cancel()
                    self.pendingWhoopFusionTask = nil
                    self.drainBufferedWhoopOffloadChunks()
                    self.flushPendingWhoopCompactionAsync(skipStats: false)
                    let pending = self.pendingWhoopFusionDates
                    self.pendingWhoopFusionDates.removeAll()
                    if !self.whoopSensorCacheByDate.isEmpty {
                        _ = DualSensorFusionEngine.pruneOldCache(&self.whoopSensorCacheByDate, keepDays: 90)
                        let datesToFuse: Set<String>? = pending.isEmpty ? nil : pending
                        self.runOffMainWhoopFusionAndPersist(forDates: datesToFuse, announceCompletion: true)
                    } else {
                        self.appendBleLog("✓ Historial WHOOP al día")
                        self.presentSyncBanner(.synced("WHOOP al día"), autoDismissAfter: 2.0)
                    }
                    self.applyDeferredWhoopSetupIfIdle()
                    self.refreshStorageAndCloudStatus()
                case .historicalStalled:
                    self.whoopOffloadingHistory = false
                    self.liveBleTelemetry.isOffloadingHistory = false
                    self.liveBleTelemetry.offloadProgress = nil
                    self.liveBleTelemetry.offloadPagesPerSecond = nil
                    self.liveBleTelemetry.offloadEstimatedSecondsRemaining = nil
                    self.updateWhoopOffloadSystemProtection(active: false)
                    self.pendingWhoopFusionTask?.cancel()
                    self.pendingWhoopFusionTask = nil
                    self.drainBufferedWhoopOffloadChunks()
                    self.flushPendingWhoopCompactionAsync(skipStats: true)
                    let partialDates = self.pendingWhoopFusionDates
                    self.pendingWhoopFusionDates.removeAll()
                    if !partialDates.isEmpty || !self.whoopSensorCacheByDate.isEmpty {
                        self.runOffMainWhoopFusionAndPersist(forDates: partialDates.isEmpty ? nil : partialDates, announceCompletion: false)
                    }
                    self.presentSyncBanner(.notice("Sincronización WHOOP en pausa · reintentando pronto"), autoDismissAfter: 2.5)
                    self.applyDeferredWhoopSetupIfIdle()
                    self.scheduleBleStallSoftRetry()
                case .battery(let pct, _, let charging, _):
                    if self.whoopBatteryPct != pct {
                        self.whoopBatteryPct = pct
                    }
                    if self.liveBleTelemetry.batteryPercent != pct {
                        self.liveBleTelemetry.batteryPercent = pct
                    }
                    if let ch = charging {
                        self.whoopIsCharging = ch
                        if !ch { self.whoopBatteryPackPct = nil }
                    }
                case .chargingState(let charging, let packPct, _):
                    self.whoopIsCharging = charging
                    if let packPct {
                        self.whoopBatteryPackPct = packPct
                    } else if !charging {
                        self.whoopBatteryPackPct = nil
                    }
                    self.appendBleLog(charging ? "⚡ WHOOP cargando (pack conectado)" : "✓ Carga WHOOP desconectada")
                case .log(let msg):
                    self.appendBleLog(msg)
                default:
                    break
                }
            }
        }
    }

    func appendBleLog(_ message: String) {
        var next = liveBleTelemetry.bleLogs
        if next.first == message { return }
        next.insert(message, at: 0)
        if next.count > 20 {
            next.removeLast(next.count - 20)
        }
        liveBleTelemetry.bleLogs = next
    }

    /// Keeps iOS BLE in fast foreground connection interval (~15 ms instead of ~400 ms auto-lock throttle)
    /// and protects in-flight SQLite WAL chunk commits with a brief `beginBackgroundTask` ONLY during active offload.
    private func updateWhoopOffloadSystemProtection(active: Bool) {
        #if os(iOS)
        guard customPersistenceURL == nil else { return }
        if active {
            if UIApplication.shared.applicationState == .active {
                UIApplication.shared.isIdleTimerDisabled = true
            }
            if whoopOffloadBackgroundTaskId == .invalid {
                whoopOffloadBackgroundTaskId = UIApplication.shared.beginBackgroundTask(withName: "WHOOPHistoryOffload") { [weak self] in
                    guard let self else { return }
                    // Synchronous contract: end the background task before returning from expirationHandler
                    // after best-effort drain on the main thread when already running there.
                    if Thread.isMainThread {
                        MainActor.assumeIsolated {
                            self.drainBufferedWhoopOffloadChunks()
                            self.flushPendingWhoopCompactionAsync(skipStats: true)
                            self.endWhoopOffloadBackgroundTaskOnly()
                        }
                    } else {
                        DispatchQueue.main.sync {
                            MainActor.assumeIsolated {
                                self.drainBufferedWhoopOffloadChunks()
                                self.flushPendingWhoopCompactionAsync(skipStats: true)
                                self.endWhoopOffloadBackgroundTaskOnly()
                            }
                        }
                    }
                }
            }
        } else {
            UIApplication.shared.isIdleTimerDisabled = false
            endWhoopOffloadBackgroundTaskOnly()
        }
        #endif
    }

    #if os(iOS)
    private func endWhoopOffloadBackgroundTaskOnly() {
        guard whoopOffloadBackgroundTaskId != .invalid else { return }
        let id = whoopOffloadBackgroundTaskId
        whoopOffloadBackgroundTaskId = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }
    #endif

    /// Folds any buffered already-WAL-persisted offload chunks into `whoopSensorCacheByDate` in a single burst.
    func drainBufferedWhoopOffloadChunks() {
        guard !pendingOffloadBufferedChunks.isEmpty else { return }
        let batch = pendingOffloadBufferedChunks
        pendingOffloadBufferedChunks.removeAll(keepingCapacity: true)
        let nowEp = Int64(Date().timeIntervalSince1970)
        var allTouched: Set<String> = []
        var badClockHrCount = 0
        for item in batch {
            badClockHrCount += item.streams.hr.filter { $0.ts < DualSensorFusionEngine.minPlausibleEpochSec || $0.ts > Int(nowEp) + 86_400 }.count
            let touched = DualSensorFusionEngine.ingestStreamsIntoCache(
                item.streams,
                family: item.family,
                cache: &whoopSensorCacheByDate,
                isHistoricalOffload: true,
                nowEpoch: nowEp,
                enforceStrictWallClockCeiling: true
            )
            allTouched.formUnion(touched)
            if item.rowId > pendingWhoopCompactionMaxChunkId {
                pendingWhoopCompactionMaxChunkId = item.rowId
            }
        }
        if badClockHrCount > 0 {
            appendBleLog("⚠ Cuarentena reloj WHOOP: \(badClockHrCount) lecturas con fecha corrupta descartadas")
        }
        if !allTouched.isEmpty {
            if !hasImportedOrPairedRealData {
                hasImportedOrPairedRealData = true
                clearPreviewSeededArtifactsOnRealData()
            }
            pendingWhoopFusionDates.formUnion(allTouched)
            pendingWhoopCompactionDates.formUnion(allTouched)
            pendingWhoopChunksSinceCompaction += batch.count
            let family = batch.last?.family ?? preferredWhoopModel.deviceFamily
            let label = (family == .whoop5) ? "WHOOP 5.0" : "WHOOP 4.0"
            let pctText = liveBleTelemetry.offloadProgress.map { " · \(Int(($0 * 100).rounded()))%" } ?? ""
            appendBleLog("✓ \(label): \(max(liveBleTelemetry.offloadChunksAcked, pendingWhoopChunksSinceCompaction)) bloques guardados (\(allTouched.count)d\(pctText))")
        }
    }

    /// Folds decoded WHOOP 4.0 / 5.0 historical chunk into durable `whoopSensorCacheByDate`,
    /// writes ONLY the dirty `whoopcache` partition asynchronously on `persistenceQueue` (zero main-thread stall!),
    /// sends `ackHistoricalChunk(endData:)` STRICTLY AFTER the atomic disk write completes (100% safe-trim!),
    /// and coalesces heavy physiological fusion off the main thread so the UI stays 120 FPS smooth during offload!
    func ingestWhoopHistoricalChunk(streams: Streams, endData: [UInt8], persistedRowId: Int64? = nil) {
        let alreadyAcked = (persistedRowId != nil)
        guard !streams.hr.isEmpty || !streams.rr.isEmpty || !streams.skinTemp.isEmpty
            || !streams.gravity.isEmpty || !streams.steps.isEmpty || !streams.ppgHr.isEmpty
            || !streams.spo2.isEmpty || !streams.resp.isEmpty
            || !streams.skinContact.isEmpty
            || !streams.signalQuality.isEmpty || !streams.events.isEmpty else {
            if !alreadyAcked {
                whoopBleReader.ackHistoricalChunkFromAnyThread(endData: endData)
            }
            return
        }
        let family = (whoopBleReader.connectedModel ?? preferredWhoopModel).deviceFamily
        // Ultra-fast MainActor path during active offload: chunk is ALREADY durably saved in SQLite WAL & ACKed;
        // buffer in memory and fold in bursts of 40 (compacting & passively checkpointing WAL every 120 chunks)
        // so UI stays 120 FPS and WAL stays tiny even on a 46,000-page backlog!
        if let rowId = persistedRowId, whoopOffloadingHistory {
            // `drainBufferedWhoopOffloadChunks` advances `pendingWhoopCompactionMaxChunkId` only AFTER
            // folding each chunk into `whoopSensorCacheByDate`, so an interrupted batch is never purged prematurely.
            pendingOffloadBufferedChunks.append((streams: streams, family: family, rowId: rowId))
            if pendingOffloadBufferedChunks.count >= 40 {
                drainBufferedWhoopOffloadChunks()
                if pendingWhoopChunksSinceCompaction >= 120 {
                    flushPendingWhoopCompactionAsync(skipStats: true)
                }
            }
            return
        }
        let familyRaw = (family == .whoop5) ? "whoop5" : "whoop4"
        let nowEp = Int64(Date().timeIntervalSince1970)
        let badClockHrCount = streams.hr.filter { $0.ts < DualSensorFusionEngine.minPlausibleEpochSec || $0.ts > Int(nowEp) + 86_400 }.count
        let touchedDates = DualSensorFusionEngine.ingestStreamsIntoCache(
            streams,
            family: family,
            cache: &whoopSensorCacheByDate,
            isHistoricalOffload: true,
            nowEpoch: nowEp,
            enforceStrictWallClockCeiling: true
        )
        if badClockHrCount > 0 {
            appendBleLog("⚠ Cuarentena reloj WHOOP: \(badClockHrCount) lecturas con fecha corrupta descartadas")
        }
        if !touchedDates.isEmpty {
            if !hasImportedOrPairedRealData {
                hasImportedOrPairedRealData = true
                clearPreviewSeededArtifactsOnRealData()
            }
            pendingWhoopFusionDates.formUnion(touchedDates)
            pendingWhoopCompactionDates.formUnion(touchedDates)
            pendingWhoopChunksSinceCompaction += 1

            if pendingWhoopChunksSinceCompaction == 1 || pendingWhoopChunksSinceCompaction % 15 == 0 {
                let label = (family == .whoop5) ? "WHOOP 5.0" : "WHOOP 4.0"
                let pctText = liveBleTelemetry.offloadProgress.map { " · \(Int(($0 * 100).rounded()))%" } ?? ""
                appendBleLog("✓ \(label): \(max(liveBleTelemetry.offloadChunksAcked, pendingWhoopChunksSinceCompaction)) bloques guardados (\(touchedDates.count)d\(pctText))")
            }

            if let rowId = persistedRowId {
                // Fast path: already durably written to SQLite WAL & ACKed off-main; defer full-day compaction
                // until HISTORY_COMPLETE / stall / background so persistenceQueue NEVER blocks mid-offload!
                if rowId > pendingWhoopCompactionMaxChunkId {
                    pendingWhoopCompactionMaxChunkId = rowId
                }
            } else {
                let sqlite = sqliteStore
                let reader = whoopBleReader
                let ackBytes = endData
                persistenceQueue.async { [weak self] in
                    if let rowId = sqlite.appendWhoopPendingChunk(streams: streams, familyRaw: familyRaw) {
                        reader.ackHistoricalChunkFromAnyThread(endData: ackBytes)
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            if self.pendingWhoopCompactionMaxChunkId < rowId {
                                self.pendingWhoopCompactionMaxChunkId = rowId
                            }
                        }
                    } else {
                        Task { @MainActor [weak self] in
                            self?.appendBleLog("⚠ Error al persistir bloque WHOOP en SQLite (trim retenido para no perder datos)")
                        }
                    }
                }
            }
            scheduleCoalescedWhoopFusion()
        } else if !alreadyAcked {
            whoopBleReader.ackHistoricalChunkFromAnyThread(endData: endData)
        }
    }

    private func scheduleCoalescedWhoopFusion() {
        // Coalesce multi-chunk bursts: run off-main fusion once every 2.5s while offload streams, never per-chunk!
        guard pendingWhoopFusionTask == nil else { return }
        // During an active offload keep the persistence queue free for chunk commits; fusion runs on HISTORY_COMPLETE.
        guard !whoopOffloadingHistory else { return }
        pendingWhoopFusionTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled, let self else { return }
            self.pendingWhoopFusionTask = nil
            let dates = self.pendingWhoopFusionDates
            self.pendingWhoopFusionDates.removeAll()
            guard !dates.isEmpty else { return }
            self.runOffMainWhoopFusionAndPersist(forDates: dates, announceCompletion: false)
        }
    }

    /// Accumulates live WHOOP R-R beats per 5-minute bin (`ts / 300`) and flushes complete multi-beat
    /// batches (`>= 25` beats or on bin rollover with `>= 10` beats) into `whoopSensorCacheByDate`
    /// so live overnight BLE connections never discard beat-to-beat RMSSD!
    /// Strictly arbitrates between proprietary `REALTIME_DATA` (type 40) and standard BLE `0x2A37` so
    /// the two simultaneous live transports NEVER interleave duplicate heartbeats into the same bin!
    func appendLiveWhoopRrSamples(
        _ samples: [(ts: Int, rrMs: Int)],
        family: DeviceFamily,
        sourceChannel: RRSourceChannel? = nil,
        nowEpoch: Double = Date().timeIntervalSince1970,
        calendar: Calendar = .current
    ) {
        let resolvedSrc = sourceChannel ?? ((family == .whoop5) ? .whoop5Standard : .whoop4Standard)
        let isRealtimeChannel = (resolvedSrc == .whoop4Realtime || resolvedSrc == .whoop5Realtime)

        if isRealtimeChannel {
            whoopLastRealtimeRrEpoch = nowEpoch
            if whoopLiveRrActiveSource != resolvedSrc {
                whoopLiveRrBinSamples.removeAll(keepingCapacity: true)
                whoopLiveRrLastFlushCount = 0
                whoopLiveRrBinId = nil
                whoopLiveRrActiveSource = resolvedSrc
            }
        } else {
            // While proprietary REALTIME_DATA delivered RR beats within the last 5 s, ignore 0x2A37 RR
            // to guarantee zero interleaved duplicate beats (which would slash RMSSD by ~30% or trigger overCountRejected!).
            if whoopLastRealtimeRrEpoch > 0 && (nowEpoch - whoopLastRealtimeRrEpoch) <= 5.0 {
                return
            }
            if whoopLiveRrActiveSource != resolvedSrc {
                whoopLiveRrBinSamples.removeAll(keepingCapacity: true)
                whoopLiveRrLastFlushCount = 0
                whoopLiveRrBinId = nil
                whoopLiveRrActiveSource = resolvedSrc
            }
        }

        func flushCurrentBuffer() {
            guard whoopLiveRrBinSamples.count >= 10 else { return }
            let rrRows = whoopLiveRrBinSamples.map { RRInterval(ts: $0.ts, rrMs: $0.rrMs, srcChannel: resolvedSrc) }
            let touched = DualSensorFusionEngine.ingestStreamsIntoCache(
                Streams(rr: rrRows),
                family: family,
                cache: &whoopSensorCacheByDate,
                isHistoricalOffload: false,
                calendar: calendar
            )
            whoopLiveRrLastFlushCount = whoopLiveRrBinSamples.count
            if !touched.isEmpty {
                scheduleLiveDaytimeWhoopReconcileIfNeeded(now: Date(timeIntervalSince1970: nowEpoch))
            }
        }
        for s in samples where (300...2000).contains(s.rrMs) && s.ts >= DualSensorFusionEngine.minPlausibleEpochSec {
            let binId = s.ts / 300
            if let curBin = whoopLiveRrBinId, curBin != binId {
                flushCurrentBuffer()
                whoopLiveRrBinSamples.removeAll(keepingCapacity: true)
                whoopLiveRrLastFlushCount = 0
            }
            whoopLiveRrBinId = binId
            whoopLiveRrBinSamples.append(s)
            if whoopLiveRrBinSamples.count > 420 {
                whoopLiveRrBinSamples.removeFirst(whoopLiveRrBinSamples.count - 420)
            }
        }
        if whoopLiveRrBinSamples.count >= 25 && (whoopLiveRrBinSamples.count - whoopLiveRrLastFlushCount) >= 25 {
            flushCurrentBuffer()
        }
    }

    /// Schedules progressive quick retry (8s -> 16s -> 30s) after a stalled historical offload so
    /// backlog never piles up behind 60-second sleeps.
    private func scheduleBleStallSoftRetry() {
        bleStallRetryTask?.cancel()
        guard bleStallRetryCount < 4 else { return }
        let waitSec = WhoopOffloadProgressCalculator.stallRetryBackoffSeconds(attempt: bleStallRetryCount)
        bleStallRetryCount += 1
        bleStallRetryTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(waitSec * 1_000_000_000))
            guard !Task.isCancelled, let self else { return }
            self.bleStallRetryTask = nil
            guard self.whoopConnected, !self.whoopOffloadingHistory, !self.liveStrengthSession.isSessionActive else { return }
            self.appendBleLog("↻ Reintento rápido (\(Int(waitSec))s) tras pausa de descarga WHOOP")
            self.whoopBleReader.triggerBackfillIfAllowed(manual: true)
        }
    }

    /// Runs the unified commutative Dual-Sensor Reconciler completely OFF `@MainActor`,
    /// guarded by a monotonic `reconcileGeneration` token so concurrent HealthKit/BLE updates can NEVER race or overwrite newer state!
    private func runOffMainWhoopFusionAndPersist(forDates subset: Set<String>?, announceCompletion: Bool) {
        reconcileGeneration &+= 1
        let myGen = reconcileGeneration
        activeOffMainFusionTask?.cancel()

        let watchRawSnap = watchRawByDate
        let cacheSnap = whoopSensorCacheByDate
        let historySnap = realHistory
        let config = makeReconcileConfig()

        activeOffMainFusionTask = Task { @MainActor [weak self] in
            let reconciled = await Task.detached(priority: .utility) {
                DualSensorFusionEngine.reconcileHistory(
                    watchRawByDate: watchRawSnap,
                    whoopCacheByDate: cacheSnap,
                    existingHistory: historySnap,
                    config: config
                )
            }.value
            guard !Task.isCancelled, let self else { return }
            guard self.reconcileGeneration == myGen else {
                // Newer synchronous or off-main reconcile already incorporated the updated WHOOP cache ->
                // drop stale payload, but still complete the user-facing sync banner if requested!
                if announceCompletion {
                    self.appendBleLog("✓ Descarga histórica WHOOP completada")
                    self.presentSyncBanner(.synced("WHOOP sincronizada"), autoDismissAfter: 2.0)
                }
                return
            }
            self.activeOffMainFusionTask = nil
            let historyChanged = (reconciled != self.realHistory)
            if historyChanged {
                let previousWorkoutIds = Set(self.realHistory.values.flatMap { $0.workouts.map(\.id) })
                let wasAlreadyInitialized = self.hasImportedOrPairedRealData
                self.realHistory = reconciled
                _ = self.liveStrengthSession.attachPendingLiveExercisesIfMatched(into: &self.realHistory)
                self.physiologyCalibrationVersion = Self.currentPhysiologyCalibrationVersion
                self.dataRevision += 1
                self.notifyPendingNapsIfNeeded()
                self.notifyNewlyFinishedWorkoutsIfNeeded(
                    previousWorkoutIds: previousWorkoutIds,
                    allowDelivery: wasAlreadyInitialized
                )
                self.persistState(immediate: false)
                self.refreshSmartNotificationSchedules(promptPermission: false)
                self.publishWidgetSnapshot(triggerReload: true, forceReload: false)
            }
            self.evaluateAutoSensorFusionModeIfNeeded(force: true)
            if announceCompletion {
                self.appendBleLog(historyChanged ? "✓ Nuevos datos WHOOP guardados y sincronizados" : "✓ WHOOP al día (sin cambios nuevos)")
                self.presentSyncBanner(.synced("WHOOP al día"), autoDismissAfter: 2.0)
            }
        }
    }

    /// Order-independent, non-destructive Dual-Sensor Fusion pass using the single unified reconciler.
    /// Safe to invoke synchronously (e.g. mode toggle, background flush, or unit tests).
    func fuseWhoopCacheIntoHistory(forDates subset: Set<String>? = nil) {
        guard !whoopSensorCacheByDate.isEmpty || !watchRawByDate.isEmpty else { return }
        reconcileAllHistoryFromRawLayers(triggerNapNotifications: true, persist: false)
    }

    /// Throttled live daytime Dual-Mode fusion pass so continuous WHOOP BLE HR / motion / steps
    /// update today's Effort %, Stress timeline, and Body Battery throughout the day without waiting for a historical offload or workout!
    func scheduleLiveDaytimeWhoopReconcileIfNeeded(now: Date = Date(), forceToday: Bool = false) {
        guard customPersistenceURL == nil else { return }
        guard !whoopOffloadingHistory, !liveStrengthSession.isSessionActive else { return }
        #if os(iOS)
        guard UIApplication.shared.applicationState == .active else { return }
        #endif
        let todayIso = isoFormatter.string(from: now)
        let curStrain = realHistory[todayIso]?.strainPct ?? 0
        let minInterval: TimeInterval = forceToday ? 15.0 : (curStrain == 0 ? 25.0 : 90.0)
        guard now.timeIntervalSince(lastLiveWhoopReconcileAt) >= minInterval else { return }
        lastLiveWhoopReconcileAt = now
        runOffMainWhoopFusionAndPersist(forDates: [todayIso], announceCompletion: false)
    }

    // MARK: - Amazfit Helio Strap Standard BLE (0x180D / 0x180F / 0x180A)

    func bindHelioBle() {
        loadHelioPreferences()
        helioTelemetry.deviceName = helioBleReader.savedDeviceName

        helioBleReader.onConnectionStateChanged = { [weak self] state in
            guard let self else { return }
            self.helioTelemetry.connectionState = state
            self.helioTelemetry.deviceName = self.helioBleReader.savedDeviceName
            let isNowConnected = (state == .connected)
            if self.helioConnected != isNowConnected {
                self.helioConnected = isNowConnected
            }
            if !isNowConnected {
                // Flush any partial live R-R bin before clearing so dropouts NEVER bridge disjoint beats!
                if let prevBinId = self.helioLiveRrBinId, self.helioLiveRrBinSamples.count >= 12 {
                    self.flushHelioLiveRrBin(forBinId: prevBinId)
                }
                self.helioLiveRrBinId = nil
                self.helioLiveRrBinSamples.removeAll(keepingCapacity: false)
                self.helioLiveRrLastFlushCount = 0
                self.helioTelemetry.liveHrBpm = nil
                self.helioTelemetry.skinContactLost = false
                self.helioTelemetry.isHrNotifying = false
                self.helioTelemetry.hrServiceMissing = false
                self.helioTelemetry.supportsDirectBleAlert = false
                self.helioTelemetry.sportSessionHrNormalAlert = false
                if !self.whoopConnected {
                    if self.liveBiofeedback.vagalActive { self.stopVagalResonanceSession() }
                    if self.liveBiofeedback.orthoActive { self.cancelOrthostaticTest() }
                    if self.liveBiofeedback.cardioActive { self.stopCardioZoneCoach() }
                }
            }
        }

        helioBleReader.onDiscoveredDevicesChanged = { [weak self] devices in
            self?.helioTelemetry.discoveredDevices = devices
        }

        helioBleReader.onLiveHeartRate = { [weak self] bpm, rrMs, contact, ts in
            guard let self else { return }
            let lostContact = (contact == .supportedNotDetected)
            if self.helioTelemetry.skinContactLost != lostContact {
                self.helioTelemetry.skinContactLost = lostContact
            }
            if lostContact {
                // Break R-R segment across off-wrist dropouts so non-adjacent beats are never diffed
                if let prevBinId = self.helioLiveRrBinId, self.helioLiveRrBinSamples.count >= 12 {
                    self.flushHelioLiveRrBin(forBinId: prevBinId)
                }
                self.helioLiveRrBinSamples.removeAll(keepingCapacity: true)
                self.helioLiveRrLastFlushCount = 0
            }
            let whoopActivelyWorn = self.whoopConnected && (self.whoopSkinContactDetected != false)
            if let bpm {
                if self.helioTelemetry.liveHrBpm != bpm {
                    self.helioTelemetry.liveHrBpm = bpm
                }
                self.helioTelemetry.packetsReceived += 1
                self.helioTelemetry.lastLiveHrEpoch = ts.timeIntervalSince1970
                if !self.hasImportedOrPairedRealData {
                    self.hasImportedOrPairedRealData = true
                    self.clearPreviewSeededArtifactsOnRealData()
                }

                // Route Helio BLE HR to active live workout even if WHOOP is also connected (only while skin contact is intact);
                // `LiveWorkoutCoordinator` strictly filters by `selectedSensorMode` (only accepts Helio in `.helioOnly` / `.fusionWatchHelio` / `.bleSensorOnly` / `.fusionWatchBle`).
                if !lostContact && self.liveWorkout.isActive {
                    let src = AppDistributionChannel.supportsProprietaryWearableProtocols ? "Helio Strap" : "Sensor BLE"
                    let ch: LiveWorkoutHrChannel = AppDistributionChannel.supportsProprietaryWearableProtocols ? .helioBle : .genericBle
                    self.liveWorkout.ingestLiveHeartRate(bpm: bpm, sourceName: src, channel: ch, at: ts)
                }

                if !whoopActivelyWorn {
                    if self.phoneBleHrBroadcasterEnabled {
                        self.phoneHrBroadcaster.update(heartRate: bpm)
                    }
                    if self.liveStrengthSession.isSessionActive {
                        self.liveStrengthSession.ingestExternalLiveHr(bpm)
                    }
                    if self.helioLiveWorkout.isActive {
                        self.helioLiveWorkout.ingestLiveHeartRate(bpm: bpm, at: ts)
                    }
                    if self.liveBiofeedback.cardioActive {
                        self.ingestLiveHrIntoCardioCoach(bpm, now: ts)
                    }
                    self.foldLiveHelioHrIntoTodayIfNeeded(bpm: bpm, timestamp: ts)
                    self.evaluateCircadianDlmoHapticIfNeeded(now: ts)
                }
                self.evaluateHelioSmartAlarmIfNeeded(bpm: bpm, now: ts)
            } else if self.helioTelemetry.liveHrBpm != nil {
                self.helioTelemetry.liveHrBpm = nil
            }
            if !whoopActivelyWorn && !lostContact && !rrMs.isEmpty {
                self.helioTelemetry.rrPacketsReceived += 1
                self.appendLiveHelioRrSamples(rrMs, timestamp: ts)
                if self.liveBiofeedback.vagalActive || self.liveBiofeedback.orthoActive {
                    self.ingestLiveRrIntoBiofeedback(rrMs, timestamp: ts)
                }
            } else if !lostContact,
                      self.helioTelemetry.packetsReceived >= 15,
                      self.helioTelemetry.rrPacketsReceived == 0,
                      !self.helioBleRrUnavailableLogged {
                self.helioBleRrUnavailableLogged = true
                self.appendHelioBleLog("ℹ Esta Helio Strap emite solo FC (BPM) en 0x2A37 sin intervalos R-R latido a latido; la VFC nocturna se sincroniza vía Apple Salud (Zepp o puente compatible).")
            }
        }

        helioBleReader.onBatteryPercent = { [weak self] pct in
            if self?.helioTelemetry.batteryPercent != pct {
                self?.helioTelemetry.batteryPercent = pct
            }
        }

        helioBleReader.onHardwareMetadata = { [weak self] model, fw, hw, mfg in
            guard let self else { return }
            self.helioTelemetry.modelNumber = model
            self.helioTelemetry.firmwareRevision = fw
            self.helioTelemetry.hardwareRevision = hw
            self.helioTelemetry.manufacturerName = mfg
        }

        helioBleReader.onSerialNumber = { [weak self] serial in
            self?.helioTelemetry.serialNumber = serial
        }

        helioBleReader.userProfilePayloadProvider = { [weak self] in
            self?.buildHelioUserProfilePayload()
        }

        helioBleReader.onHrServiceMissing = { [weak self] missing in
            if self?.helioTelemetry.hrServiceMissing != missing {
                self?.helioTelemetry.hrServiceMissing = missing
            }
        }

        helioBleReader.onHrNotifyingChanged = { [weak self] notifying in
            if self?.helioTelemetry.isHrNotifying != notifying {
                self?.helioTelemetry.isHrNotifying = notifying
            }
        }

        helioBleReader.onImmediateAlertSupportChanged = { [weak self] supported in
            if self?.helioTelemetry.supportsDirectBleAlert != supported {
                self?.helioTelemetry.supportsDirectBleAlert = supported
            }
        }

        helioBleReader.savedCursorsProvider = { [weak self] in
            self?.loadHelioGdspCursors() ?? [:]
        }

        helioBleReader.onChannelAuthStateChanged = { [weak self] authed, errMsg in
            guard let self else { return }
            self.helioTelemetry.isChannelAuthenticated = authed
            self.helioTelemetry.authErrorMessage = errMsg
            if authed {
                self.syncHelioNativeWakeAlarmIfConnected()
            }
        }

        helioBleReader.onHealthSettingsChanged = { [weak self] snap in
            self?.helioTelemetry.nativeHealthSettings = snap
        }

        helioBleReader.onNativeAlarmsChanged = { [weak self] alarms in
            self?.helioTelemetry.nativeAlarms = alarms
        }

        helioBleReader.onSleepStateChanged = { [weak self] asleep in
            self?.helioTelemetry.liveSleepStateAsleep = asleep
        }

        helioBleReader.onHealthAlert = { [weak self] alert in
            self?.helioTelemetry.latestHealthAlert = alert
        }

        helioBleReader.onStrapReadiness = { [weak self] scores in
            if let latest = scores.max(by: { $0.dayEpoch < $1.dayEpoch }) {
                self?.helioTelemetry.latestStrapReadiness = latest
            }
        }

        helioBleReader.onPaiRecords = { [weak self] recs in
            if let latest = recs.max(by: { $0.timestamp < $1.timestamp }) {
                self?.helioTelemetry.latestPaiRecord = latest
            }
        }

        helioBleReader.onSportSessionPush = { [weak self] push in
            guard let self else { return }
            if case .status(let code) = push, code == HelioSportSessionCodec.statusHrNormal {
                self.helioTelemetry.sportSessionHrNormalAlert = true
            }
        }

        helioBleReader.onDirectSyncStateChanged = { [weak self] syncing, statusText in
            guard let self else { return }
            self.helioTelemetry.isSyncingDirectHistory = syncing
            self.helioTelemetry.directSyncStatusText = statusText
        }

        helioBleReader.onDirectBatteryChargingChanged = { [weak self] charging in
            self?.helioTelemetry.directBatteryCharging = charging
        }

        helioBleReader.onDirectRealtimeSteps = { [weak self] totals in
            guard let self, self.customPersistenceURL == nil else { return }
            self.helioTelemetry.directRealtimeSteps = totals.steps
            let todayIso = self.isoFormatter.string(from: Date())
            var raw = self.watchRawByDate[todayIso] ?? WatchRawDaySnapshot(
                dateIso: todayIso,
                capturedAtEpoch: Date().timeIntervalSince1970,
                primaryWearableSourceLabel: "Amazfit Helio Strap"
            )
            var changed = false
            if totals.steps > (raw.stepsCount ?? 0) {
                raw.stepsCount = totals.steps
                changed = true
            }
            if let kc = totals.calories, kc > (raw.activeKcal ?? 0) {
                raw.activeKcal = kc
                changed = true
            }
            if changed {
                let now = Date()
                raw.latestHelioHealthKitEpoch = now.timeIntervalSince1970
                self.watchRawByDate[todayIso] = raw
                // Throttle full 60-day reconcile to >= 60 s in active foreground so live step pushes never hammer CPU/battery!
                #if os(iOS)
                let isForeground = (UIApplication.shared.applicationState == .active)
                #else
                let isForeground = true
                #endif
                if isForeground && now.timeIntervalSince(self.lastLiveHelioStepsReconcileAt) >= 60.0 {
                    self.lastLiveHelioStepsReconcileAt = now
                    self.reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: false)
                }
            }
        }

        helioBleReader.onDirectHistoryBundleReady = { [weak self] bundle in
            self?.ingestHelioDirectHistoryBundle(bundle)
        }

        helioBleReader.onDisconnectReason = { [weak self] reason in
            if self?.helioTelemetry.lastDisconnectReason != reason {
                self?.helioTelemetry.lastDisconnectReason = reason
            }
        }

        helioBleReader.onLog = { [weak self] text in
            self?.appendHelioBleLog(text)
        }

        helioBleReader.syncCurrentStateToCallbacks()
        loadHelioPreferences()

        if customPersistenceURL == nil && helioBleReader.hasSavedStrap {
            helioBleReader.connectToSavedStrapIfAvailable(allowFallbackScan: true)
        }
    }

    /// Folds live Helio Strap BLE heart rate into today's 5-min intraday HR layer (at most once per 60s)
    /// strictly when WHOOP isn't connected and Apple Watch hasn't already written a newer reading for that bin,
    /// keeping live Stress, Energy, and HR Zones responsive even before Zepp syncs to Apple Health!
    private func foldLiveHelioHrIntoTodayIfNeeded(bpm: Int, timestamp: Date) {
        guard customPersistenceURL == nil else { return }
        guard !liveStrengthSession.isSessionActive else { return }
        guard timestamp.timeIntervalSince(lastLiveHelioIntradayFoldAt) >= 60.0 else { return }
        lastLiveHelioIntradayFoldAt = timestamp

        let cal = Calendar.current
        let todayIso = isoFormatter.string(from: timestamp)
        let comps = cal.dateComponents([.hour, .minute], from: timestamp)
        let minuteOfDay = ((comps.hour ?? 0) * 60 + (comps.minute ?? 0)) / 5 * 5
        let epochSec = Int64(timestamp.timeIntervalSince1970)

        var rawDay = watchRawByDate[todayIso] ?? WatchRawDaySnapshot(
            dateIso: todayIso,
            capturedAtEpoch: timestamp.timeIntervalSince1970,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        // Do not overwrite an Apple Watch HR reading in the exact same 5-min bucket
        let hasFreshWatchSignal = (rawDay.latestWatchWearEpoch ?? 0) >= timestamp.timeIntervalSince1970 - 300.0
        if hasFreshWatchSignal, rawDay.intradayHr5m.contains(where: { $0.minuteOfDay == minuteOfDay }) {
            return
        }

        var byMin = Dictionary(
            rawDay.intradayHr5m.map { ($0.minuteOfDay, $0) },
            uniquingKeysWith: { _, latest in latest }
        )
        let smoothedVal: Double = {
            if let prev = byMin[minuteOfDay], abs(Double(epochSec - (prev.epochSec ?? 0))) <= 300 {
                return ((prev.value * 0.6 + Double(bpm) * 0.4) * 10.0).rounded() / 10.0
            }
            return Double(bpm)
        }()
        let pt = TimedBiometricPoint(minuteOfDay: minuteOfDay, value: smoothedVal, epochSec: epochSec)
        byMin[minuteOfDay] = pt
        rawDay.intradayHr5m = byMin.keys.sorted().compactMap { byMin[$0] }
        rawDay.liveHrBpm = bpm
        rawDay.latestHelioHealthKitEpoch = max(rawDay.latestHelioHealthKitEpoch ?? 0, timestamp.timeIntervalSince1970)
        if rawDay.latestWatchWearEpoch == nil {
            rawDay.primaryWearableSourceLabel = "Amazfit Helio Strap"
        }
        watchRawByDate[todayIso] = rawDay
        #if os(iOS)
        let isForegroundActive = (UIApplication.shared.applicationState == .active)
        #else
        let isForegroundActive = true
        #endif
        if isForegroundActive {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: false)
        } else if (comps.minute ?? 0) % 5 == 0 {
            // In background overnight, persist raw live Helio bins every 5 min WITHOUT running a full 60d reconcile or notification rebuild!
            persistState(immediate: false)
        }
    }

    /// Accumulates beat-to-beat R-R intervals from Helio Strap BLE (`0x2A37`) into 5-minute buckets and computes
    /// Kubios/Lipponen-Tarvainen artifact-filtered RMSSD directly from hardware whenever WHOOP isn't actively worn.
    /// Splits beat segments across timestamp gaps (> 4s), keeps daytime HRV strictly outside sleep, and only promotes
    /// overnight BLE R-R while sleep is still active/unsynced (never breaking a sealed Morning Lock after waking!).
    private func appendLiveHelioRrSamples(_ rrMs: [Int], timestamp: Date) {
        guard customPersistenceURL == nil else { return }
        let valid = rrMs.filter { (300...2000).contains($0) }
        guard !valid.isEmpty else { return }
        let tsSec = Int(timestamp.timeIntervalSince1970)
        let binId = tsSec / 300

        if let prevBinId = helioLiveRrBinId, prevBinId != binId {
            if helioLiveRrBinSamples.count >= 12 {
                flushHelioLiveRrBin(forBinId: prevBinId)
            }
            helioLiveRrBinSamples.removeAll(keepingCapacity: true)
            helioLiveRrLastFlushCount = 0
        }
        helioLiveRrBinId = binId

        for rr in valid {
            if helioLiveRrBinSamples.count < 900 {
                helioLiveRrBinSamples.append((ts: tsSec, rrMs: rr))
            }
        }
        if helioLiveRrBinSamples.count >= 16 && (helioLiveRrBinSamples.count - helioLiveRrLastFlushCount) >= 35 {
            flushHelioLiveRrBin(forBinId: binId)
            helioLiveRrLastFlushCount = helioLiveRrBinSamples.count
        }
    }

    private func flushHelioLiveRrBin(forBinId binId: Int) {
        guard customPersistenceURL == nil, helioLiveRrBinSamples.count >= 12 else { return }
        // Split into contiguous beat segments whenever packet timestamps jump by > 4 s so dropouts never corrupt RMSSD!
        var segments: [[Double]] = []
        var curSeg: [Double] = []
        var prevTs: Int? = nil
        for item in helioLiveRrBinSamples {
            if let p = prevTs, item.ts - p > 4 {
                if curSeg.count >= 4 { segments.append(curSeg) }
                curSeg.removeAll(keepingCapacity: true)
            }
            curSeg.append(Double(item.rrMs))
            prevTs = item.ts
        }
        if curSeg.count >= 4 { segments.append(curSeg) }
        guard !segments.isEmpty,
              let rmssd = WhoopPhysiologyEngine.computeRmssdFromRRSegments(segments),
              (6.0...260.0).contains(rmssd) else {
            return
        }

        let binEpoch = Int64(binId * 300)
        let binDate = Date(timeIntervalSince1970: TimeInterval(binEpoch))
        let cal = Calendar.current
        let dayIso = isoFormatter.string(from: binDate)
        let comps = cal.dateComponents([.hour, .minute], from: binDate)
        let hour = comps.hour ?? 0
        let minuteOfDay = ((hour * 60 + (comps.minute ?? 0)) / 5) * 5
        let roundedRmssd = (rmssd * 10.0).rounded() / 10.0

        var rawDay = watchRawByDate[dayIso] ?? WatchRawDaySnapshot(
            dateIso: dayIso,
            capturedAtEpoch: binDate.timeIntervalSince1970,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        rawDay.latestHelioHealthKitEpoch = max(rawDay.latestHelioHealthKitEpoch ?? 0, binDate.timeIntervalSince1970)
        if rawDay.latestWatchWearEpoch == nil {
            rawDay.primaryWearableSourceLabel = rawDay.primaryWearableSourceLabel ?? "Amazfit Helio Strap"
        }

        let activeSleep = rawDay.sleepSession ?? realHistory[dayIso]?.sleepSession
        let sleepStartEp = activeSleep?.startEpochSec
        let sleepEndEp = activeSleep?.endEpochSec
        let prevDaySleepEndEp: Int64? = cal.date(byAdding: .day, value: -1, to: binDate)
            .map { isoFormatter.string(from: $0) }
            .flatMap { watchRawByDate[$0]?.sleepSession?.endEpochSec ?? realHistory[$0]?.sleepSession?.endEpochSec }
        let isInsideRecordedSleep: Bool = {
            if let s = sleepStartEp, let e = sleepEndEp, e > s {
                return binEpoch >= s - 600 && binEpoch <= e + 600
            }
            return false
        }()
        let isPostWakeDaytime: Bool = {
            if let e = sleepEndEp, e > 0 {
                return binEpoch > e + 900
            }
            // Live post-midnight awake window (00:00–05:59) continuing yesterday's waking day until today's sleep starts.
            if hour < 6, let prevEnd = prevDaySleepEndEp,
               binEpoch > prevEnd + 900, binEpoch < prevEnd + 24 * 3600 {
                return true
            }
            return hour >= 8 && hour < 22
        }()

        // Keep `daytimeHrvSamples` strictly AWAKE so overnight sleeping RMSSD never inflates daytime Stress v3 baseline!
        // Use `uniquingKeysWith:` (never `uniqueKeysWithValues:`) because HealthKit daytime samples have 1s resolution.
        var didUpdateDaytimeHrv = false
        if isPostWakeDaytime && !isInsideRecordedSleep {
            var byBin = Dictionary(
                rawDay.daytimeHrvSamples.map { ($0.minuteOfDay / 5, $0) },
                uniquingKeysWith: { _, latest in latest }
            )
            byBin[minuteOfDay / 5] = TimedBiometricPoint(minuteOfDay: minuteOfDay, value: roundedRmssd, epochSec: binEpoch)
            rawDay.daytimeHrvSamples = byBin.keys.sorted().compactMap { byBin[$0] }
            didUpdateDaytimeHrv = true
        }

        // Overnight direct BLE R-R promotion: ONLY while inside recorded sleep OR during pre-wake nocturnal window
        // (never overwriting sealed post-wake Morning Lock with awake commuting RMSSD at 08:30–10:59 AM!).
        var didUpdateNocturnalHrv = false
        let inNocturnalWindow = isInsideRecordedSleep || (sleepEndEp == nil && (hour < 9 || hour >= 22))
        if inNocturnalWindow && rawDay.latestWatchWearEpoch == nil {
            let wakeIso: String = {
                if hour >= 21, let nextDay = cal.date(byAdding: .day, value: 1, to: binDate) {
                    return isoFormatter.string(from: nextDay)
                }
                return dayIso
            }()
            var targetDay = (wakeIso == dayIso) ? rawDay : (watchRawByDate[wakeIso] ?? WatchRawDaySnapshot(
                dateIso: wakeIso,
                capturedAtEpoch: binDate.timeIntervalSince1970,
                primaryWearableSourceLabel: "Amazfit Helio Strap"
            ))
            let existingLocked = realHistory[wakeIso]?.morningLock?.isFinal == true
            if !existingLocked {
                // Persist directly into `helioDirectNightHrv5m` (independent of `sleepSession`, which is nil
                // overnight until morning Zepp sync!), so zero overnight BLE R-R buckets are ever dropped!
                var directByBin = Dictionary(
                    targetDay.helioDirectNightHrv5m.map { (Int(($0.epochSec ?? Int64($0.minuteOfDay * 60)) / 300), $0) },
                    uniquingKeysWith: { _, latest in latest }
                )
                directByBin[binId] = TimedBiometricPoint(minuteOfDay: minuteOfDay, value: roundedRmssd, epochSec: binEpoch)
                let updatedDirect = directByBin.keys.sorted().compactMap { directByBin[$0] }
                targetDay.helioDirectNightHrv5m = updatedDirect

                let existingPts: [TimedBiometricPoint] = {
                    if let s = targetDay.sleepSession?.startEpochSec, let e = targetDay.sleepSession?.endEpochSec, e > s {
                        let strict = updatedDirect.filter { pt in
                            guard let ep = pt.epochSec else { return false }
                            return ep >= s && ep <= e
                        }
                        if !strict.isEmpty { return strict }
                        return updatedDirect.filter { pt in
                            guard let ep = pt.epochSec else { return false }
                            return ep >= s - 300 && ep <= e + 300
                        }
                    }
                    return updatedDirect
                }()

                let existingCount = max(targetDay.hrvSampleCount ?? 0, targetDay.sleepSession?.sleepHrvSamples.count ?? 0)
                if existingPts.count >= 4,
                   existingPts.count >= existingCount,
                   let aggRmssd = WhoopPhysiologyEngine.aggregateEntireSleepHrv(existingPts.map(\.value)) {
                    targetDay.hrvMs = (aggRmssd * 10.0).rounded() / 10.0
                    targetDay.hrvMethodLabel = "RMSSD · Helio BLE (R-R directo)"
                    targetDay.hrvSampleCount = existingPts.count
                    if var sess = targetDay.sleepSession {
                        sess.sleepHrvSamples = existingPts
                        sess.sleepHrvSourceLabel = "Amazfit Helio Strap"
                        targetDay.sleepSession = sess
                    }
                    didUpdateNocturnalHrv = true
                }
                if wakeIso == dayIso {
                    rawDay = targetDay
                } else {
                    watchRawByDate[wakeIso] = targetDay
                }
            }
        }

        watchRawByDate[dayIso] = rawDay
        #if os(iOS)
        let isForegroundActive = (UIApplication.shared.applicationState == .active)
        #else
        let isForegroundActive = true
        #endif
        if didUpdateNocturnalHrv && isForegroundActive {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        } else {
            if didUpdateDaytimeHrv && isForegroundActive {
                dataRevision += 1
            }
            persistState(immediate: false)
        }
    }

    /// Evaluates the Smart Light-Sleep Alarm using live Amazfit Helio Strap BLE HR (`0x180D`).
    /// Learns the nocturnal deep-sleep HR floor (30th percentile) during the 3 hours preceding the wake window,
    /// detects light sleep inside the wake window via autonomic HR elevation with 2-epoch hysteresis,
    /// triggers direct BLE Immediate Alert (`0x1802`) if exposed AND fires an immediate Time-Sensitive iPhone alert
    /// (forwarded by iOS ANCS straight to the Helio Strap wrist motor when enabled in Zepp → Alertas de apps).
    private func evaluateHelioSmartAlarmIfNeeded(bpm: Int, now: Date) {
        guard customPersistenceURL == nil else { return }
        guard smartAlarmEnabled, notificationSettings.helioSmartAlarmEnabled else { return }
        guard !isSmartAlarmArmedOnWatch(now: now), !liveStrengthSession.isSessionActive else { return }

        let cfg = currentWatchAlarmConfig
        let nowEp = now.timeIntervalSince1970

        var activeDetector: SmartSleepPhaseDetector? = nil
        if let existing = helioSmartAlarmDetector,
           existing.config.configSignature == cfg.configSignature,
           now <= existing.schedule.targetWakeDate.addingTimeInterval(180) {
            activeDetector = existing
        } else {
            // Look back 35s so a BLE background relaunch right inside the final 30s before `targetWakeDate`
            // still catches today's deadline instead of skipping to tomorrow!
            guard let sched = SmartWakeEngine.computeNextSchedule(config: cfg, now: now.addingTimeInterval(-35)) else { return }
            let targetIso = isoFormatter.string(from: sched.targetWakeDate)
            let alreadyFiredPersisted = notificationSettings.smartAlarmWakeHistory.contains { $0.dateIso == targetIso }
            guard helioSmartAlarmLastFiredDateIso != targetIso, !alreadyFiredPersisted else { return }
            guard now >= sched.windowStartDate.addingTimeInterval(-3.0 * 3600.0) else { return }
            let recentRhrs = realHistory.values.sorted { $0.dateIso > $1.dateIso }.prefix(14).compactMap(\.restingHrBpm)
            let learnedRhr = recentRhrs.isEmpty ? nil : (recentRhrs.reduce(0, +) / Double(recentRhrs.count))
            let baselineHr = currentDaySummary?.restingHrBpm
                ?? watchRawByDate[isoFormatter.string(from: now)]?.restingHrBpm
                ?? learnedRhr
                ?? WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile).restingHrExpected
            let fresh = SmartSleepPhaseDetector(
                config: cfg,
                schedule: sched,
                baselineSleepingHrBpm: baselineHr
            )
            helioSmartAlarmDetector = fresh
            helioSmartAlarmScheduleKey = "\(targetIso)|\(cfg.configSignature)"
            helioSmartAlarmPreWindowHrs = []
            helioSmartAlarmLastEvalEpoch = 0
            activeDetector = fresh
            let winStartTxt = AppFormatters.hhmmString(from: sched.windowStartDate)
            let targetTxt = AppFormatters.hhmmString(from: sched.targetWakeDate)
            appendHelioBleLog("⏰ Alarma inteligente Helio armada para ventana \(winStartTxt)–\(targetTxt).")
        }

        guard var detector = activeDetector else { return }
        let targetIso = isoFormatter.string(from: detector.schedule.targetWakeDate)
        let alreadyFiredPersisted = notificationSettings.smartAlarmWakeHistory.contains { $0.dateIso == targetIso }
        guard helioSmartAlarmLastFiredDateIso != targetIso, !alreadyFiredPersisted else { return }

        if now < detector.schedule.windowStartDate {
            if nowEp - helioSmartAlarmLastEvalEpoch >= 90.0 {
                helioSmartAlarmLastEvalEpoch = nowEp
                helioSmartAlarmPreWindowHrs.append(Double(bpm))
                if helioSmartAlarmPreWindowHrs.count > 36 {
                    helioSmartAlarmPreWindowHrs.removeFirst(helioSmartAlarmPreWindowHrs.count - 36)
                }
                detector.ingestPreWindowNocturnalHrSamples(helioSmartAlarmPreWindowHrs)
                helioSmartAlarmDetector = detector
            }
            return
        }

        let atDeadline = now >= detector.schedule.targetWakeDate
        guard atDeadline || (nowEp - helioSmartAlarmLastEvalEpoch >= 15.0) else { return }
        helioSmartAlarmLastEvalEpoch = nowEp

        let estAsleep: Int? = activeLightsOutDate(now: now).map {
            max(Int((now.timeIntervalSince($0) / 60.0).rounded()) - 12, 0)
        }
        let eval = detector.evaluateHeartRateOnly(
            now: now,
            recentHrBpm: Double(bpm),
            hrSampleAgeSeconds: 0,
            estimatedAsleepMinutes: estAsleep
        )
        helioSmartAlarmDetector = detector

        guard eval.shouldTrigger else { return }
        let reason = eval.reason ?? .lightSleepMotionAndHr
        helioSmartAlarmLastFiredDateIso = targetIso
        helioSmartAlarmDetector = nil
        helioSmartAlarmScheduleKey = nil
        helioSmartAlarmPreWindowHrs = []

        let sentDirectBle = helioBleReader.triggerImmediateAlertHaptic(high: true)
        let targetTimeText = AppFormatters.hhmmString(from: detector.schedule.targetWakeDate)
        let pulseCount: Int = {
            switch notificationSettings.smartAlarmHapticProfile {
            case .soft: return 1
            case .strong: return 3
            case .gentleRamp, .standard: return 2
            }
        }()
        let minutesEarly = max(Int((detector.schedule.targetWakeDate.timeIntervalSince(now) / 60.0).rounded()), 0)
        let backupSoundOn = notificationSettings.smartAlarmBackupSoundEnabled

        let wakeRec = WatchSmartAlarmWakeRecord(
            dateIso: targetIso,
            targetWakeDate: detector.schedule.targetWakeDate,
            actualWakeDate: now,
            windowMinutes: detector.config.effectiveWindowMinutes,
            minutesBeforeDeadline: minutesEarly,
            lightSleepScore: eval.lightSleepScore,
            peakMotionG: 0.0,
            hrElevationBpm: eval.hrElevationBpm,
            reason: reason,
            mode: detector.config.mode,
            snoozeCount: 0
        )

        // Wrap background notification scheduling in a thread-safe UIBackgroundTask and cancel today's fixed backup
        // ONLY AFTER the immediate ANCS alert has been handed to iOS!
        #if os(iOS)
        final class BgTaskHolder: @unchecked Sendable {
            private let lock = NSLock()
            private var id: UIBackgroundTaskIdentifier = .invalid
            func set(_ newId: UIBackgroundTaskIdentifier) {
                lock.lock(); id = newId; lock.unlock()
            }
            func endIfNeeded() {
                lock.lock(); let cur = id; id = .invalid; lock.unlock()
                if cur != .invalid {
                    DispatchQueue.main.async {
                        UIApplication.shared.endBackgroundTask(cur)
                    }
                }
            }
        }
        let bgHolder = BgTaskHolder()
        bgHolder.set(UIApplication.shared.beginBackgroundTask(withName: "HelioSmartAlarmDispatch") {
            bgHolder.endIfNeeded()
        })
        #endif
        Task { @MainActor [weak self] in
            await LocalNotificationManager.shared.deliverHelioSmartAlarmNow(
                reason: reason,
                wakeHrBpm: bpm,
                targetTimeText: targetTimeText,
                pulseCount: pulseCount,
                useCustomChime: backupSoundOn,
                targetDateIso: targetIso
            )
            self?.recordWatchSmartAlarmDismissed(record: wakeRec)
            #if os(iOS)
            bgHolder.endIfNeeded()
            #endif
        }

        let channelNote = sentDirectBle ? "motor Helio directo + ANCS" : "iPhone + ANCS Zepp"
        let earlyNote = minutesEarly > 0 ? " (\(minutesEarly) min antes del límite)" : " (hora límite)"
        appendHelioBleLog("⏰ Despertar Helio disparado · FC \(bpm) ppm\(earlyNote) · \(channelNote).")
    }

    func setHelioSmartAlarmEnabled(_ enabled: Bool) {
        var cfg = notificationSettings
        cfg.helioSmartAlarmEnabled = enabled
        notificationSettings = cfg
        if !enabled {
            helioSmartAlarmDetector = nil
            helioSmartAlarmScheduleKey = nil
            helioSmartAlarmPreWindowHrs = []
        }
        persistState()
        // Single authoritative weekday-aware 7-day rolling scheduler (zero race or double-ring!)
        refreshSmartNotificationSchedules(promptPermission: enabled && smartAlarmEnabled)
        let cfgAlarm = currentWatchAlarmConfig
        appendHelioBleLog(enabled
            ? "⏰ Alarma inteligente por sueño ligero activada para Helio Strap (+ respaldo por días de semana a las \(String(format: "%02d:%02d", cfgAlarm.targetHour, cfgAlarm.targetMinute)))."
            : "Alarma inteligente para Helio Strap desactivada.")
    }

    func setAutoHelioWorkoutDetectionEnabled(_ enabled: Bool) {
        var cfg = notificationSettings
        cfg.autoHelioWorkoutDetectionEnabled = enabled
        notificationSettings = cfg
        persistState()
        reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: false)
        appendHelioBleLog(enabled
            ? "🏃 Auto-detección de entrenamientos Helio activada."
            : "Auto-detección de entrenamientos Helio desactivada.")
    }

    func testHelioAlarmVibration() {
        let sentDirectBle = helioBleReader.triggerImmediateAlertHaptic(high: true)
        Task { @MainActor [weak self] in
            let status = await LocalNotificationManager.shared.deliverHelioVibrationTestNotification()
            guard let self else { return }
            if sentDirectBle {
                self.appendHelioBleLog("📳 Prueba enviada por vibración directa Helio + ANCS. \(status)")
            } else {
                self.appendHelioBleLog(status)
            }
        }
    }

    func scanForHelioStrap() {
        helioBleReader.startScanning()
    }

    func stopHelioScan() {
        helioBleReader.stopScanning()
    }

    func reconnectHelioStrap() {
        helioBleReader.manualReconnectSavedStrap()
    }

    func connectHelioStrap(id: UUID) {
        helioBleReader.connect(peripheralId: id)
    }

    func disconnectHelioStrap() {
        helioBleReader.disconnect()
    }

    func forgetHelioStrap() {
        helioBleReader.forgetSavedStrap()
        helioLiveRrBinId = nil
        helioLiveRrBinSamples.removeAll(keepingCapacity: false)
        helioLiveRrLastFlushCount = 0
        helioBleRrUnavailableLogged = false
        helioTelemetry.rrPacketsReceived = 0
        helioTelemetry.batteryPercent = nil
        helioTelemetry.liveHrBpm = nil
        helioTelemetry.hrServiceMissing = false
        helioTelemetry.isHrNotifying = false
        helioTelemetry.supportsDirectBleAlert = false
        helioTelemetry.serialNumber = nil
        helioTelemetry.nativeHealthSettings = HelioHealthSettingsSnapshot()
        helioTelemetry.nativeAlarms = []
        helioTelemetry.latestStrapReadiness = nil
        helioTelemetry.latestPaiRecord = nil
        helioTelemetry.liveSleepStateAsleep = nil
        helioTelemetry.latestHealthAlert = nil
        helioTelemetry.sportSessionHrNormalAlert = false
        helioTelemetry.lastDisconnectReason = nil
        helioTelemetry.deviceName = "Amazfit Helio Strap"
        helioSmartAlarmDetector = nil
        helioSmartAlarmScheduleKey = nil
        helioSmartAlarmPreWindowHrs = []
    }

    func appendHelioBleLog(_ text: String) {
        let stamp = AppFormatters.hhmmssString(from: Date())
        helioTelemetry.bleLogs.insert("[\(stamp)] \(text)", at: 0)
        if helioTelemetry.bleLogs.count > 40 {
            helioTelemetry.bleLogs.removeLast(helioTelemetry.bleLogs.count - 40)
        }
    }

    // MARK: - Direct Encrypted Helio Strap Sync (Zepp OS v2 Auth Key + GDSP 0x004B)

    private static let helioGdspCursorsDefaultsKey = "improving_helio_gdsp_cursors_v1"
    private static let helioTempBackfillV2DefaultsKey = "improving_helio_temp_baseline_backfill_v2"
    private static let helioHrvBackfillV1DefaultsKey = "improving_helio_hrv_baseline_backfill_v1"
    private static let helioPlacementBicepDefaultsKey = "improving_helio_placement_bicep_v1"
    private static let helioAutoExportHkDefaultsKey = "improving_helio_auto_export_hk_v1"
    private static let helioLastExportHkDefaultsKey = "improving_helio_last_export_hk_epoch_v1"

    func loadHelioPreferences() {
        guard customPersistenceURL == nil else { return }
        helioTelemetry.placementIsBicep = UserDefaults.standard.bool(forKey: Self.helioPlacementBicepDefaultsKey)
        helioTelemetry.autoExportHealthKitEnabled = UserDefaults.standard.bool(forKey: Self.helioAutoExportHkDefaultsKey)
        let ep = UserDefaults.standard.double(forKey: Self.helioLastExportHkDefaultsKey)
        if ep > 1_600_000_000 {
            helioTelemetry.lastHealthKitExportDate = Date(timeIntervalSince1970: ep)
        }
    }

    func setHelioPlacementIsBicep(_ isBicep: Bool) {
        helioTelemetry.placementIsBicep = isBicep
        if customPersistenceURL == nil {
            UserDefaults.standard.set(isBicep, forKey: Self.helioPlacementBicepDefaultsKey)
        }
        if let payload = buildHelioUserProfilePayload() {
            helioBleReader.pushUserProfileNow(payload)
        }
        appendHelioBleLog("📍 Colocación Helio ajustada a \(isBicep ? "Bíceps / Brazo" : "Muñeca").")
    }

    func buildHelioUserProfilePayload() -> [UInt8]? {
        let cal = Calendar(identifier: .gregorian)
        let currentYear = cal.component(.year, from: Date())
        let ageYearsInt = max(Int(userProfile.ageYears.rounded()), 12)
        let birthYear = max(1930, min(currentYear - ageYearsInt, 2020))
        let genderCode: UInt8 = (userProfile.sex == .female) ? 1 : 0
        // Bit 5 wear location: bits 0-6 = place (2 = wrist, 0 = other/bicep), bit 7 = side (0 = left)
        let wearByte: UInt8 = helioTelemetry.placementIsBicep ? 0x00 : 0x02
        return HelioUserProfileCodec.channelPayload(
            birthYear: birthYear,
            birthMonth: 1,
            birthDay: 1,
            genderCode: genderCode,
            heightCm: Int(userProfile.heightCm.rounded()),
            weightKg: userProfile.weightKg,
            wearLocationByte: wearByte
        )
    }

    /// Programs or disarms slot 0 inside the Helio Strap's own firmware alarm table (`0x000F`)
    /// whenever the authenticated `0xFEE0` channel is active.
    func syncHelioNativeWakeAlarmIfConnected() {
        guard customPersistenceURL == nil, helioConnected, helioTelemetry.isChannelAuthenticated else { return }
        let shouldEnable = smartAlarmEnabled && notificationSettings.helioSmartAlarmEnabled
        let cfg = currentWatchAlarmConfig
        helioBleReader.syncNativeWakeAlarm(
            enabled: shouldEnable,
            hour: cfg.targetHour,
            minute: cfg.targetMinute,
            appleWeekdays: cfg.weekdays,
            smartWake: cfg.mode != .exactTime
        )
    }

    func setHelioNativeHealthBoolSetting(key: UInt8, enabled: Bool) {
        helioBleReader.setNativeHealthBoolSetting(key: key, enabled: enabled)
    }

    func setHelioNativeContinuousHr(_ enabled: Bool) {
        helioBleReader.setNativeContinuousHrEnabled(enabled)
    }

    func rebootHelioStrap() {
        helioBleReader.rebootAuthenticatedStrap()
    }

    func startHelioNativeSportSession(sportRawName: String, startEpoch: Int64) {
        helioTelemetry.sportSessionHrNormalAlert = false
        helioBleReader.startNativeSportSession(sportRawName: sportRawName, startEpoch: startEpoch)
    }

    func pauseHelioNativeSportSession(elapsedSec: Int) {
        helioBleReader.pauseNativeSportSession(elapsedSeconds: Int64(max(elapsedSec, 0)))
    }

    func resumeHelioNativeSportSession(elapsedSec: Int) {
        helioBleReader.resumeNativeSportSession(elapsedSeconds: Int64(max(elapsedSec, 0)))
    }

    func stopHelioNativeSportSession(elapsedSec: Int, abandon: Bool = false) {
        helioTelemetry.sportSessionHrNormalAlert = false
        helioBleReader.stopNativeSportSession(elapsedSeconds: Int64(max(elapsedSec, 0)), abandon: abandon)
    }

    func setHelioAutoExportHealthKitEnabled(_ enabled: Bool) {
        helioTelemetry.autoExportHealthKitEnabled = enabled
        if customPersistenceURL == nil {
            UserDefaults.standard.set(enabled, forKey: Self.helioAutoExportHkDefaultsKey)
        }
        guard enabled else {
            helioTelemetry.healthKitExportStatus = "Exportación automática a Apple Salud desactivada."
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                try await HealthKitHelioExporter.shared.requestWriteAuthorization()
                self.appendHelioBleLog("♥ Permiso de escritura en Apple Salud configurado (deduplicado).")
                self.exportHelioDataToAppleHealthNow(daysBack: 14)
            } catch {
                self.helioTelemetry.autoExportHealthKitEnabled = false
                if self.customPersistenceURL == nil {
                    UserDefaults.standard.set(false, forKey: Self.helioAutoExportHkDefaultsKey)
                }
                self.helioTelemetry.healthKitExportStatus = error.localizedDescription
            }
        }
    }

    /// Exports recent Helio-sourced days (and live Helio workouts even on hybrid Watch+Helio days)
    /// to Apple Health with strict deduplication so Apple Watch, Zepp, and prior exports are NEVER duplicated.
    func exportHelioDataToAppleHealthNow(daysBack: Int = 14) {
        guard !helioTelemetry.isExportingHealthKit else { return }
        helioTelemetry.isExportingHealthKit = true
        helioTelemetry.healthKitExportStatus = "Exportando a Apple Salud sin duplicados…"

        let cal = Calendar.current
        let today = Date()
        var payloads: [HelioHealthKitExportDayPayload] = []
        for offset in 0..<max(daysBack, 1) {
            guard let dt = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            guard let raw = watchRawByDate[iso] else { continue }

            let sleepSrcLower = (raw.sleepSession?.sourceName ?? "").lowercased()
            let sleepIsFromHelio = sleepSrcLower.contains("helio") || sleepSrcLower.contains("amazfit")
            let dayHasHelioBiometrics = raw.primaryWearableSourceLabel?.lowercased().contains("helio") == true
                || raw.hrvMethodLabel?.contains("Helio BLE") == true
                || sleepIsFromHelio
            let exportOvernightBiometrics = dayHasHelioBiometrics && (raw.latestWatchWearEpoch == nil || sleepIsFromHelio)

            let wkPayloads: [HelioHealthKitExportWorkout] = raw.workouts.compactMap { wk in
                guard let sEp = wk.startEpochSec else { return nil }
                let isLiveHelio = wk.id.hasPrefix("helio_live_wk_")
                let isNativeHelio = wk.id.hasPrefix("helio_gdsp_wk_")
                let isAutoHelio = wk.id.hasPrefix("helio_ble_wk_") && raw.latestWatchWearEpoch == nil
                guard isLiveHelio || isNativeHelio || isAutoHelio else { return nil }
                let dur = max(wk.totalDurationSec ?? (wk.durationMin * 60), 60)
                let wkHrPts: [HelioHealthKitExportPoint] = (wk.hrSamples ?? []).compactMap { pt in
                    guard let ep = pt.epochSec else { return nil }
                    return HelioHealthKitExportPoint(date: Date(timeIntervalSince1970: TimeInterval(ep)), value: pt.value)
                }
                let wkRoutePts: [HelioHealthKitExportRoutePoint] = (wk.routePoints ?? []).map { rp in
                    HelioHealthKitExportRoutePoint(
                        latitude: rp.latitude,
                        longitude: rp.longitude,
                        altitudeMeters: rp.altitudeM,
                        speedMps: rp.speedMps,
                        date: Date(timeIntervalSince1970: TimeInterval(rp.epochSec))
                    )
                }
                return HelioHealthKitExportWorkout(
                    id: wk.id,
                    categoryLabel: wk.categoryLabel,
                    title: wk.title,
                    startDate: Date(timeIntervalSince1970: TimeInterval(sEp)),
                    endDate: Date(timeIntervalSince1970: TimeInterval(sEp + Int64(dur))),
                    kcal: Double(wk.kcal),
                    distanceMeters: wk.distanceKm.map { $0 * 1000.0 },
                    elevationGainMeters: wk.elevationM,
                    hrSamples: wkHrPts,
                    routePoints: wkRoutePts,
                    pauseIntervals: helioLiveWorkoutPauseIntervalsById[wk.id] ?? []
                )
            }

            guard exportOvernightBiometrics || !wkPayloads.isEmpty else { continue }

            let stages: [HelioHealthKitExportStage] = exportOvernightBiometrics ? (raw.sleepSession?.stages ?? []).compactMap { st in
                guard st.endEpochSec > st.startEpochSec else { return nil }
                let code: Int = switch st.stage {
                case .awake: 0
                case .rem: 1
                case .deep: 3
                case .core: 2
                }
                return HelioHealthKitExportStage(
                    stageCode: code,
                    startDate: Date(timeIntervalSince1970: TimeInterval(st.startEpochSec)),
                    endDate: Date(timeIntervalSince1970: TimeInterval(st.endEpochSec))
                )
            } : []
            let hrvSrc = exportOvernightBiometrics
                ? (!(raw.sleepSession?.sleepHrvSamples.isEmpty ?? true) ? (raw.sleepSession?.sleepHrvSamples ?? []) : raw.helioDirectNightHrv5m)
                : []
            let hrvPts: [HelioHealthKitExportPoint] = hrvSrc.compactMap { pt in
                guard let ep = pt.epochSec else { return nil }
                return HelioHealthKitExportPoint(date: Date(timeIntervalSince1970: TimeInterval(ep)), value: pt.value)
            }
            let hrPts: [HelioHealthKitExportPoint] = (exportOvernightBiometrics && raw.latestWatchWearEpoch == nil) ? raw.intradayHr5m.compactMap { pt in
                guard let ep = pt.epochSec else { return nil }
                return HelioHealthKitExportPoint(date: Date(timeIntervalSince1970: TimeInterval(ep)), value: pt.value)
            } : []
            let spo2Pts: [HelioHealthKitExportPoint] = exportOvernightBiometrics ? (raw.sleepSession?.sleepSpo2Samples ?? []).compactMap { pt in
                guard let ep = pt.epochSec else { return nil }
                return HelioHealthKitExportPoint(date: Date(timeIntervalSince1970: TimeInterval(ep)), value: pt.value)
            } : []
            let respPts: [HelioHealthKitExportPoint] = exportOvernightBiometrics ? (raw.sleepSession?.sleepRespSamples ?? []).compactMap { pt in
                guard let ep = pt.epochSec else { return nil }
                return HelioHealthKitExportPoint(date: Date(timeIntervalSince1970: TimeInterval(ep)), value: pt.value)
            } : []
            let rhrDate: Date? = exportOvernightBiometrics
                ? (raw.sleepSession?.endEpochSec.map { Date(timeIntervalSince1970: TimeInterval($0)) }
                    ?? AppFormatters.parseIsoDay(iso, calendar: cal)?.addingTimeInterval(7 * 3600))
                : nil

            let payload = HelioHealthKitExportDayPayload(
                dateIso: iso,
                sleepStart: exportOvernightBiometrics ? raw.sleepSession?.startEpochSec.map { Date(timeIntervalSince1970: TimeInterval($0)) } : nil,
                sleepEnd: exportOvernightBiometrics ? raw.sleepSession?.endEpochSec.map { Date(timeIntervalSince1970: TimeInterval($0)) } : nil,
                sleepStages: stages,
                hrvSamples: hrvPts,
                hrSamples: hrPts,
                restingHrBpm: exportOvernightBiometrics ? raw.restingHrBpm : nil,
                restingHrDate: rhrDate,
                spo2Samples: spo2Pts,
                respSamples: respPts,
                workouts: wkPayloads
            )
            payloads.append(payload)
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            if HealthKitHelioExporter.shared.hasUndeterminedWriteAuthorization() || !HealthKitHelioExporter.shared.hasAnyWriteAuthorization() {
                try? await HealthKitHelioExporter.shared.requestWriteAuthorization()
            }
            let res = await HealthKitHelioExporter.shared.exportDays(payloads)
            self.helioTelemetry.isExportingHealthKit = false
            self.helioTelemetry.healthKitExportStatus = res.message
            let now = Date()
            self.helioTelemetry.lastHealthKitExportDate = now
            if self.customPersistenceURL == nil {
                UserDefaults.standard.set(now.timeIntervalSince1970, forKey: Self.helioLastExportHkDefaultsKey)
            }
            self.appendHelioBleLog("♥ Apple Salud: \(res.message)")
        }
    }

    /// Persists a live workout recorded directly on iPhone using Helio Strap / WHOOP BLE HR + optional GPS.
    func saveLiveHelioWorkout(_ workout: EffortEventItem, pauseIntervals: [HelioHealthKitExportPauseInterval] = []) {
        let iso = workout.dateIso ?? isoFormatter.string(from: Date())
        let nowEp = Date().timeIntervalSince1970
        if !pauseIntervals.isEmpty {
            helioLiveWorkoutPauseIntervalsById[workout.id] = pauseIntervals
        }
        var raw = watchRawByDate[iso] ?? WatchRawDaySnapshot(
            dateIso: iso,
            capturedAtEpoch: nowEp,
            primaryWearableSourceLabel: workout.sourceName ?? "Amazfit Helio Strap"
        )
        raw.workouts.removeAll { $0.id == workout.id }
        raw.workouts.append(workout)
        raw.workouts = WatchRawDaySnapshot.deduplicateWorkouts(raw.workouts)

        // Fold workout HR samples into 5-min intraday HR so Stress & Energy timelines reflect the session!
        if let wkHrs = workout.hrSamples, !wkHrs.isEmpty {
            var byBin = Dictionary(raw.intradayHr5m.map { ($0.minuteOfDay / 5, $0) }, uniquingKeysWith: { _, latest in latest })
            var wkGrouped: [Int: [TimedBiometricPoint]] = [:]
            for pt in wkHrs { wkGrouped[pt.minuteOfDay / 5, default: []].append(pt) }
            for (bin, pts) in wkGrouped {
                let mean = pts.map(\.value).reduce(0.0, +) / Double(pts.count)
                byBin[bin] = TimedBiometricPoint(minuteOfDay: bin * 5, value: (mean * 10.0).rounded() / 10.0, epochSec: pts.last?.epochSec, isWorkout: true)
            }
            raw.intradayHr5m = byBin.keys.sorted().compactMap { byBin[$0] }
        }

        // Recompute daily HR zones from deduplicated workouts without double-counting overlapping auto-detected bouts
        var dedupZoneSec6 = [0, 0, 0, 0, 0, 0]
        for wk in raw.workouts {
            if let z6 = wk.hrZoneSeconds6, z6.count >= 6 {
                for i in 0..<6 { dedupZoneSec6[i] += max(z6[i], 0) }
            } else if let m6 = wk.hrZoneMinutes6, m6.count >= 6 {
                for i in 0..<6 { dedupZoneSec6[i] += max(m6[i], 0) * 60 }
            }
        }
        let z0Min = Int((Double(dedupZoneSec6[0]) / 60.0).rounded())
        if z0Min > 0 { raw.hrZone0Minutes = max(raw.hrZone0Minutes ?? 0, z0Min) }
        var z5 = raw.hrZoneMinutes.count >= 5 ? Array(raw.hrZoneMinutes.prefix(5)) : [0, 0, 0, 0, 0]
        for i in 0..<5 {
            let wkMin = Int((Double(dedupZoneSec6[i + 1]) / 60.0).rounded())
            z5[i] = max(z5[i], wkMin)
        }
        if z5.reduce(0, +) > 0 { raw.hrZoneMinutes = z5 }

        // Avoid double-counting kcal if daily Helio Type 88 / live steps already include today's calories
        let allWksKcal = raw.workouts.reduce(0) { $0 + max($1.kcal, 0) }
        raw.activeKcal = max(raw.activeKcal ?? 0, allWksKcal)
        if let hrr = workout.hrRecovery1MinBpm {
            raw.hrRecoveryBpm = max(raw.hrRecoveryBpm ?? 0, hrr)
        }
        raw.latestHelioHealthKitEpoch = nowEp
        watchRawByDate[iso] = raw
        if !hasImportedOrPairedRealData {
            hasImportedOrPairedRealData = true
            clearPreviewSeededArtifactsOnRealData()
        }
        reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        pushWatchSnapshotNow(force: true)
        appendHelioBleLog("🏃 Entreno en vivo guardado: \(workout.title) (\(workout.durationMin) min · \(workout.kcal) kcal).")
        if helioTelemetry.autoExportHealthKitEnabled {
            exportHelioDataToAppleHealthNow(daysBack: 2)
        }
    }

    /// Smart automatic incremental GDSP sync on foreground return or reconnect:
    /// runs immediately on morning wake (>= 05:00 when today has no sleep yet), or every >= 15 minutes during the day.
    func autoSyncHelioDirectIfNeeded(reason: String) {
        guard customPersistenceURL == nil,
              helioTelemetry.isChannelAuthenticated,
              !helioTelemetry.isSyncingDirectHistory else { return }
        let now = Date()
        let cal = Calendar.current
        let todayIso = AppFormatters.isoDayString(from: now, calendar: cal)
        let hour = cal.component(.hour, from: now)
        let missingMorningSleep = (hour >= 5) && (realHistory[todayIso]?.hasRecordedSleep != true)
        let needsTempBackfill = !UserDefaults.standard.bool(forKey: Self.helioTempBackfillV2DefaultsKey)
        let needsHrvBackfill = !UserDefaults.standard.bool(forKey: Self.helioHrvBackfillV1DefaultsKey)
        let cooldownSec: TimeInterval = missingMorningSleep ? 180.0 : 900.0
        if !needsTempBackfill && !needsHrvBackfill, let last = helioTelemetry.lastDirectSyncDate, now.timeIntervalSince(last) < cooldownSec {
            return
        }
        appendHelioBleLog("🔄 Auto-sincronización directa Helio (\(reason))…")
        helioBleReader.triggerDirectHistorySync(fullResync: false)
    }

    func loadHelioGdspCursors() -> [UInt8: Int64] {
        guard customPersistenceURL == nil,
              let raw = UserDefaults.standard.dictionary(forKey: Self.helioGdspCursorsDefaultsKey) as? [String: NSNumber] else {
            return [:]
        }
        var out: [UInt8: Int64] = [:]
        for (k, v) in raw {
            if let code = UInt8(k) { out[code] = v.int64Value }
        }
        // One-time v2 clean backfill of Helio Skin Temperature (46) & Sleep (72):
        // earlier 512-chunk cap truncated Type 46 ~19 days before today and incremental 3-sample slices could
        // overwrite full-night averages. Keep retrying until real Type 46 samples actually land in `ingestHelioDirectHistoryBundle`!
        if !UserDefaults.standard.bool(forKey: Self.helioTempBackfillV2DefaultsKey) {
            out.removeValue(forKey: HelioHistoryType.skinTemperature.rawValue)
            out.removeValue(forKey: HelioHistoryType.sleepResult.rawValue)
        }
        // One-time clean 30-day backfill of Helio RMSSD (73) / SDNN (78) with raised 512-chunk cap and strict sleep window!
        if !UserDefaults.standard.bool(forKey: Self.helioHrvBackfillV1DefaultsKey) {
            out.removeValue(forKey: HelioHistoryType.hrvRmssd.rawValue)
            out.removeValue(forKey: HelioHistoryType.hrvSdnn.rawValue)
        }
        return out
    }

    func saveHelioGdspCursors(_ cursors: [UInt8: Int64]) {
        guard customPersistenceURL == nil else { return }
        var dict: [String: NSNumber] = [:]
        for (k, v) in cursors {
            dict[String(k)] = NSNumber(value: v)
        }
        UserDefaults.standard.set(dict, forKey: Self.helioGdspCursorsDefaultsKey)
    }

    /// Validates and stores the user's 32-hex Amazfit Helio Auth Key exclusively in the iOS Keychain,
    /// then starts the encrypted `0xFEE0` direct history channel immediately if connected.
    @discardableResult
    func saveHelioAuthKey(_ rawHex: String) -> (ok: Bool, message: String) {
        guard let keyData = HelioKeychainStore.parseHexAuthKey(rawHex) else {
            return (false, "Clave inválida: introduce exactamente 32 caracteres hexadecimales (0-9, A-F).")
        }
        guard HelioKeychainStore.saveAuthKey(keyData) else {
            return (false, "No se pudo guardar la clave en el Keychain de iOS.")
        }
        let masked = HelioKeychainStore.maskedFingerprint(for: keyData)
        helioTelemetry.hasAuthKey = true
        helioTelemetry.authKeyMasked = masked
        helioTelemetry.authErrorMessage = nil
        appendHelioBleLog("🔐 Auth Key (\(masked)) guardada en Keychain. Desactiva el Bluetooth de la app Zepp en Ajustes de iOS para sincronizar directo.")
        helioBleReader.restartAuthenticatedSessionIfConnected()
        return (true, "Auth Key guardada (\(masked)). Conectando canal directo cifrado…")
    }

    /// Removes the saved Auth Key from Keychain and returns cleanly to standard Zepp / Apple Health + Heart Rate Push mode.
    func deleteHelioAuthKey() {
        _ = HelioKeychainStore.deleteAuthKey()
        UserDefaults.standard.removeObject(forKey: Self.helioGdspCursorsDefaultsKey)
        helioTelemetry.hasAuthKey = false
        helioTelemetry.authKeyMasked = nil
        helioTelemetry.isChannelAuthenticated = false
        helioTelemetry.isSyncingDirectHistory = false
        helioTelemetry.directSyncStatusText = nil
        helioTelemetry.authErrorMessage = nil
        helioTelemetry.nativeHealthSettings = HelioHealthSettingsSnapshot()
        helioTelemetry.nativeAlarms = []
        helioTelemetry.latestStrapReadiness = nil
        helioTelemetry.latestPaiRecord = nil
        helioTelemetry.liveSleepStateAsleep = nil
        helioTelemetry.latestHealthAlert = nil
        helioTelemetry.sportSessionHrNormalAlert = false
        helioBleReader.stopAuthenticatedSession()
    }

    /// Triggers an on-demand GDSP history download (Sleep, dense HRV RMSSD/SDNN, SpO₂, Skin Temp, Resp, RHR, Activity).
    func syncHelioDirectHistoryNow(fullResync: Bool = false) {
        helioBleReader.triggerDirectHistorySync(fullResync: fullResync)
    }

    /// Merges a freshly downloaded `HelioDirectSyncBundle` into `watchRawByDate` and recomputes all biometric metrics.
    func ingestHelioDirectHistoryBundle(_ bundle: HelioDirectSyncBundle) {
        if !bundle.updatedCursorsByType.isEmpty {
            saveHelioGdspCursors(bundle.updatedCursorsByType)
        }
        if customPersistenceURL == nil && !bundle.skinTemp.isEmpty {
            UserDefaults.standard.set(true, forKey: Self.helioTempBackfillV2DefaultsKey)
        }
        if customPersistenceURL == nil && (!bundle.hrvRmssd.isEmpty || !bundle.hrvSdnn.isEmpty) {
            UserDefaults.standard.set(true, forKey: Self.helioHrvBackfillV1DefaultsKey)
        }
        let nowEp = Date().timeIntervalSince1970
        let profileSnap = userProfile
        let placementBicep = helioTelemetry.placementIsBicep
        let autoWorkoutEnabled = notificationSettings.autoHelioWorkoutDetectionEnabled
        var knownSleepSpans: [String: ClosedRange<Int64>] = [:]
        knownSleepSpans.reserveCapacity(watchRawByDate.count)
        for (iso, raw) in watchRawByDate {
            if let s = raw.sleepSession?.startEpochSec, let e = raw.sleepSession?.endEpochSec, e > s {
                knownSleepSpans[iso] = s...e
            }
        }
        let knownSpansImmutable = knownSleepSpans

        // Offload multi-day 1-min + 1 Hz Helio aggregation off MainActor for silky 120 FPS BLE sync!
        Task.detached(priority: .userInitiated) { [weak self] in
            let snapshots = HelioHistoryDayAggregator.buildWatchRawSnapshots(
                from: bundle,
                profile: profileSnap,
                placementIsBicep: placementBicep,
                autoWorkoutDetectionEnabled: autoWorkoutEnabled,
                knownSleepSpansByDate: knownSpansImmutable,
                nowEpoch: nowEp
            )
            await MainActor.run {
                guard let self else { return }
                guard !snapshots.isEmpty else {
                    self.helioTelemetry.lastDirectSyncDate = Date()
                    return
                }
                var updatedRaw = self.watchRawByDate
                var totalAutoWorkouts = 0
                for (iso, incoming) in snapshots {
                    totalAutoWorkouts += incoming.workouts.count
                    updatedRaw[iso] = WatchRawDaySnapshot.mergeNonRegressively(
                        existing: updatedRaw[iso],
                        incoming: incoming,
                        allowExplicitClear: false
                    )
                }
                // Single batched assignment triggers only ONE `@Observable` & `watchRawRevision` update!
                self.watchRawByDate = updatedRaw
                self.helioTelemetry.lastDirectSyncDate = Date()
                if !self.hasImportedOrPairedRealData {
                    self.hasImportedOrPairedRealData = true
                    self.clearPreviewSeededArtifactsOnRealData()
                }
                self.reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
                let wkNote = totalAutoWorkouts > 0 ? " · \(totalAutoWorkouts) entreno(s)" : ""
                self.appendHelioBleLog("✓ \(snapshots.count) días actualizados desde la memoria interna de Helio Strap\(wkNote).")
                if self.helioTelemetry.autoExportHealthKitEnabled {
                    self.exportHelioDataToAppleHealthNow(daysBack: 7)
                }
            }
        }
    }

}
