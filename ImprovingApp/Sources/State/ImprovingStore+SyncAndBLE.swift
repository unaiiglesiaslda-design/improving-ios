import Foundation
import Combine
import SwiftUI
import UIKit
import CoreLocation
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

extension ImprovingStore {
    // MARK: - Apple Health & WHOOP Export Importer

    func importExportFiles(urls: [URL]) {
        guard !urls.isEmpty else { return }
        importStatus = ExportImportStatus(
            isImporting: true,
            summaryMessage: "Leyendo exportación de Apple Health / WHOOP..."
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
        var merged = WhoopExportImporter.mergeDays(existing: self.realHistory, imported: result.days)
        self.recomputeContinuousEnergy(in: &merged)
        self.realHistory = merged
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
    /// and automatically returns straight back into Improving (`improving://sync?from=shortcut_ok`).
    static func buildShortcutCallbackURL(shortcutName: String) -> URL? {
        let trimmed = shortcutName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var comps = URLComponents()
        comps.scheme = "shortcuts"
        comps.host = "x-callback-url"
        comps.path = "/run-shortcut"
        comps.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "x-success", value: "improving://sync?from=shortcut_ok"),
            URLQueryItem(name: "x-cancel", value: "improving://sync?from=shortcut_cancel"),
            URLQueryItem(name: "x-error", value: "improving://sync?from=shortcut_error")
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
        #if os(iOS)
        if healthKitAuthorized && !healthKitSyncing {
            await syncRecentAppleHealth(days: 3, showBanner: true)
        }
        #endif
        try? await Task.sleep(nanoseconds: 450_000_000)
    }

    /// Called whenever the app enters `.background` (or wakes silently in background for BLE).
    /// Pauses 1 Hz live HR custom flood (saving battery & avoiding iOS jetsam) while keeping the BLE link
    /// 100% connected, flushes any pending coalesced WHOOP fusion, and commits dirty state to disk.
    func handleAppEnteredBackground(flushDisk: Bool = true) {
        whoopBleReader.setAppInBackground(true)
        if !pendingWhoopFusionDates.isEmpty {
            pendingWhoopFusionTask?.cancel()
            pendingWhoopFusionTask = nil
            let datesToFuse = pendingWhoopFusionDates
            pendingWhoopFusionDates.removeAll()
            fuseWhoopCacheIntoHistory(forDates: datesToFuse)
        }
        if flushDisk {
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
        whoopBleReader.setAppInBackground(false)
        if !whoopConnected && !whoopScanning {
            _ = whoopBleReader.reconnectLastStrapIfKnown(model: preferredWhoopModel)
        }

        #if os(iOS)
        if healthKitAuthorized && !healthKitSyncing {
            let now = Date()
            if dayChanged || now.timeIntervalSince(lastForegroundHealthKitSyncAt) >= 15 * 60 {
                lastForegroundHealthKitSyncAt = now
                Task {
                    await self.syncRecentAppleHealth(days: dayChanged ? 4 : 2, showBanner: false)
                }
            }
        }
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

        guard let url = Self.buildShortcutCallbackURL(shortcutName: shortcutSyncName) else {
            scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
            return false
        }

        lastShortcutTriggerAt = Date()
        awaitingShortcutCallback = true
        autoSyncStatusText = "Ejecutando atajo «\(shortcutSyncName)»…"
        presentSyncBanner(.syncing("Sincronizando…"))

        // Safety timeout: never let the floating bubble stay stuck if user switches away from Shortcuts
        shortcutTimeoutTask?.cancel()
        shortcutTimeoutTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 22_000_000_000)
            guard !Task.isCancelled, let self, self.awaitingShortcutCallback else { return }
            self.awaitingShortcutCallback = false
            self.scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
        }

        #if os(iOS)
        UIApplication.shared.open(url, options: [:]) { [weak self] opened in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if !opened {
                    self.awaitingShortcutCallback = false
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
        if isAutoSyncing {
            let prev = pendingInboxRescan
            pendingInboxRescan = (force: (prev?.force ?? false) || force, showBanner: (prev?.showBanner ?? false) || showBanner)
            return
        }
        let files = ShortcutsHealthSyncImporter.discoverInboxFiles()
        let pending: [(URL, String)] = files.compactMap { url in
            let sig = ShortcutsHealthSyncImporter.fileSignature(for: url)
            let alreadySeen = processedAutoSyncSignatures.contains(sig)
            if !force && alreadySeen { return nil }
            // On forced refresh (pull-to-refresh / shortcut callback), avoid re-parsing multi-MB exportar.zip archives whose signature didn't change!
            if force && alreadySeen && !ShortcutsHealthSyncImporter.isLightweightAutoSyncFile(url: url) {
                return nil
            }
            return (url, sig)
        }
        guard !pending.isEmpty else {
            if force {
                let hhmm = Self.currentHHMM()
                autoSyncStatusText = "Revisado a las \(hhmm) · Sin archivos nuevos en Atajos/Carpeta"
                if showBanner {
                    presentSyncBanner(.synced("Sincronizado"), autoDismissAfter: 1.8)
                }
            }
            return
        }

        isAutoSyncing = true
        autoSyncStatusText = "Sincronizando desde Atajos / Carpeta..."
        if showBanner || syncBannerState != .hidden {
            presentSyncBanner(.syncing("Sincronizando…"))
        }
        let profileSnapshot = userProfile
        let priorSnapshot = realHistory
        let pendingURLs = pending.map(\.0)
        let pendingSigs = pending.map(\.1)
        let newestFileName = pendingURLs.last?.lastPathComponent ?? "Atajos"

        Task.detached(priority: .userInitiated) {
            let result = WhoopExportImporter.importURLs(pendingURLs, profile: profileSnapshot, priorHistory: priorSnapshot)
            await MainActor.run {
                self.isAutoSyncing = false
                if !result.days.isEmpty {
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
                    if force {
                        self.autoSyncStatusText = result.errorMessage ?? "Archivo detectado sin muestras válidas (\(newestFileName))"
                    }
                    if showBanner || self.syncBannerState != .hidden {
                        self.presentSyncBanner(.hidden)
                    }
                    // Retry once after 1.1s in case Apple Shortcuts was still flushing `health_sync.json`!
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 1_100_000_000)
                        self?.scanAutoSyncInboxIfNeeded(force: false, showBanner: showBanner)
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

    func handleDeepLinkRoute(_ route: String) {
        let key = route.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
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
        case "fitness", "workout", "entrenamiento":
            dest = .fitness
        case "biologia", "biología", "biology":
            dest = .biologia
        case "settings", "dispositivos", "ajustes":
            dest = .dispositivos
        case "ask", "coach", "askbevel":
            dest = .askBevel
        default:
            dest = .hoy
        }
        pendingDeepLinkRoute = DeepLinkRequest(destination: dest)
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
        if host == "open" {
            publishWidgetSnapshot(triggerReload: true, forceReload: false)
            return
        }
        if ["hoy", "home", "diario", "journal", "sleep", "sueno", "nutrition", "nutricion", "esfuerzo", "strain", "fitness", "biologia", "biology", "settings", "dispositivos"].contains(host) {
            handleDeepLinkRoute(host)
            return
        }
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let items = comps?.queryItems ?? []
        let fromParam = items.first(where: { $0.name.lowercased() == "from" })?.value?.lowercased()
        let sourceParam = items.first(where: { $0.name.lowercased() == "source" })?.value?.lowercased()
        let rawParam = items.first(where: { $0.name.lowercased() == "data" || $0.name.lowercased() == "payload" || $0.name.lowercased() == "text" })?.value

        // Clear pending shortcut callback & refresh anti-loop timestamp immediately!
        if let from = fromParam, from.hasPrefix("shortcut") {
            awaitingShortcutCallback = false
            shortcutTimeoutTask?.cancel()
            lastShortcutTriggerAt = Date()

            if from == "shortcut_cancel" {
                autoSyncStatusText = "Sincronización cancelada"
                presentSyncBanner(.hidden)
                return
            }
            if from == "shortcut_error" {
                autoSyncStatusText = "No se pudo ejecutar «\(shortcutSyncName)» · Revisa el nombre en Dispositivos"
                presentSyncBanner(.notice("Revisa nombre del atajo"), autoDismissAfter: 2.6)
                return
            }
            // from == "shortcut_ok": scan inbox only (direct URL payload arrives via ?data= without touching Pasteboard!)
            scanAutoSyncInboxIfNeeded(force: false, showBanner: true)
            return
        }

        if sourceParam == "clipboard" {
            awaitingShortcutCallback = false
            shortcutTimeoutTask?.cancel()
            presentSyncBanner(.syncing("Sincronizando…"))
            let paste = UIPasteboard.general.string ?? ""
            ingestRawShortcutsPayload(paste, sourceLabel: "Sync Improving")
            return
        }

        if let raw = rawParam, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            awaitingShortcutCallback = false
            shortcutTimeoutTask?.cancel()
            presentSyncBanner(.syncing("Sincronizando…"))
            let decoded: String = {
                if raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                    return raw
                }
                let plusFixed = raw.replacingOccurrences(of: "+", with: " ")
                if let pct = plusFixed.removingPercentEncoding, pct.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                    return pct
                }
                if let b64 = Data(base64Encoded: raw), let str = String(data: b64, encoding: .utf8), !str.isEmpty {
                    return str
                }
                return raw
            }()
            ingestRawShortcutsPayload(decoded, sourceLabel: "Sync Improving")
            return
        }

        // Default: scan `En mi iPhone / Improving` & `AutoSync` inbox immediately!
        scanAutoSyncInboxIfNeeded(force: true, showBanner: true)
    }

    func ingestRawShortcutsPayload(_ text: String, sourceLabel: String = "Atajos de Apple") {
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
        let recent90 = Array(activeHistory.keys.sorted().suffix(90)).compactMap { activeHistory[$0] }
        return WhoopPhysiologyEngine.computeObservedPeakHrBpm(history: recent90, profile: userProfile)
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

    func connectAndSyncAppleHealth(days: Int = 60) {
        #if os(iOS)
        guard !healthKitSyncing else { return }
        healthKitSyncing = true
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
                self.healthKitLastSyncText = "Sincronizando \(days) días (\(self.hrvCalculationMethod.displayName))..."
                let historySnaps = await HealthKitReader.shared.syncHistoryDays(days: days)
                self.ingestHealthKitSnapshots(historySnaps)
                let realDays = self.realHistory.count
                let hrvDays = self.realHistory.values.filter { $0.hrvMs != nil }.count
                let workoutsTotal = self.realHistory.values.reduce(0) { $0 + $1.workouts.count }
                self.lastForegroundHealthKitSyncAt = Date()
                self.healthKitLastSyncText = "Sincronizado \(Self.currentHHMM()) · \(realDays)d · \(hrvDays) VFC · \(workoutsTotal) ent."
            } catch {
                self.healthKitLastSyncText = error.localizedDescription
            }
            self.healthKitSyncing = false
        }
        #endif
    }

    func syncRecentAppleHealth(days: Int = 3, showBanner: Bool = false) async {
        #if os(iOS)
        guard healthKitAuthorized, !healthKitSyncing else { return }
        healthKitSyncing = true
        syncHealthKitConfiguration()
        let snaps = await HealthKitReader.shared.syncRecentDays(days: days)
        ingestHealthKitSnapshots(snaps)
        lastForegroundHealthKitSyncAt = Date()
        let realDays = realHistory.count
        let hrvDays = realHistory.values.filter { $0.hrvMs != nil }.count
        healthKitLastSyncText = "Sincronizado \(Self.currentHHMM()) · \(realDays)d · \(hrvDays) VFC (\(hrvCalculationMethod.displayName))"
        healthKitSyncing = false
        if showBanner {
            presentSyncBanner(.synced("Salud sincronizada"), autoDismissAfter: 1.8)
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

        let lowCat = "\(current.title) \(current.categoryLabel)".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        let isPotentiallyOutdoor = !lowCat.contains("indoor") && !lowCat.contains("cinta") && !lowCat.contains("fuerza")
            && (lowCat.contains("bici") || lowCat.contains("ciclism") || lowCat.contains("carrera") || lowCat.contains("run") || lowCat.contains("caminat") || lowCat.contains("sender"))
        let needsTelemetry = current.hrSamples == nil || current.hrZoneSeconds6 == nil || current.sourceName == nil || current.totalKcal == nil || (isPotentiallyOutdoor && current.routePoints == nil)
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
                day.workouts[idx] = current
                realHistory[targetIso] = day
            }
            if selectedWorkoutItem?.id == current.id {
                selectedWorkoutItem = current
            }
            dataRevision += 1
            persistState()
        }
        #endif
    }

    static func mergeWorkoutPreservingUserAnnotations(fresh: EffortEventItem, existing: EffortEventItem) -> EffortEventItem {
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
        return merged
    }

    func bindHealthKit() {
        #if os(iOS)
        HealthKitReader.shared.$latestSnapshot
            .receive(on: RunLoop.main)
            .sink { [weak self] snap in
                guard let self, let snap else { return }
                self.ingestHealthKitSnapshots([snap])
            }
            .store(in: &cancellables)
        #endif
    }

    #if os(iOS)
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
        let popLnHrv = log(max(norms.hrvExpectedMs, 15.0))
        let popRhr = norms.restingHrExpected
        let popResp = (norms.respLowRpm + norms.respHighRpm) / 2.0

        let timeFmt = AppFormatters.hhmm
        let fullFmt = DateFormatter()
        fullFmt.locale = Locale(identifier: "es_ES")
        fullFmt.dateFormat = "dd/MM/yy 'a las' H:mm"

        // Seed causal baselines from any existing realHistory strictly BEFORE the first synced snapshot
        // Keep Bevel RMSSD, WHOOP SWS RMSSD, Bevel Mindfulness RMSSD, Apple Salud SDNN, and high-density AFib pools separated!
        let activeMethod = hrvCalculationMethod
        let firstIso = isoFormatter.string(from: sorted[0].day)
        let learnedBaseSleepMin = WhoopPhysiologyEngine.computeLearnedBaseSleepMinutes(
            history: Array(realHistory.values),
            fallbackMinutes: Int((norms.sleepTargetHours * 60.0).rounded())
        )
        var priorLnHrvBevel: [Double] = []
        var priorLnHrvBevelHighDensity: [Double] = []
        var priorLnHrvWhoop: [Double] = []
        var priorLnHrvWhoopHighDensity: [Double] = []
        var priorLnHrvWhoopBle: [Double] = []
        var priorLnHrvMindful: [Double] = []
        var priorLnHrvSdnn: [Double] = []
        var priorRhr: [Double] = []
        var priorResp: [Double] = []
        var priorTemp: [Double] = []
        var priorWhoopSkinTempRaw: [Double] = []
        let whoop4SkinTempAnchor = DualSensorFusionEngine.computePerDeviceWhoop4SkinTempAnchor(cache: whoopSensorCacheByDate)
        let whoop4TempCal = WhoopPhysiologyEngine.calibrateWhoop4TempAgainstWatch(history: realHistory, cache: whoopSensorCacheByDate)
        let whoopRhrBiasCal = WhoopPhysiologyEngine.calibrateWhoopRhrBiasAgainstWatch(history: realHistory, cache: whoopSensorCacheByDate)
        var priorDaytimeHr: [Double] = []
        var priorDaytimeLnHrv: [Double] = []
        var priorSleepSchedules: [(startMinuteOfDay: Int, endMinuteOfDay: Int)] = []
        var runningSleepDebtMin: Double = 0.0
        var prevDayStrain21: Double = 0.0
        var prevDayStrainPct: Int = 0
        var prevDayNapCredit: Int = 0
        var prevDayEndEnergy: Double? = nil
        var prevDayIso: String? = nil

        func sleepScheduleFromEpochs(_ sEp: Int64?, _ eEp: Int64?) -> (startMinuteOfDay: Int, endMinuteOfDay: Int)? {
            guard let s = sEp, let e = eEp, e > s else { return nil }
            let sc = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(s)))
            let ec = cal.dateComponents([.hour, .minute], from: Date(timeIntervalSince1970: TimeInterval(e)))
            return ((sc.hour ?? 0) * 60 + (sc.minute ?? 0), (ec.hour ?? 0) * 60 + (ec.minute ?? 0))
        }

        for iso in realHistory.keys.sorted() where iso < firstIso {
            if let old = realHistory[iso] {
                if let h = old.hrvMs, h > 2 {
                    let isAfibDense = (old.hrvSampleCount ?? 0) >= 12
                    if old.hrvMethodLabel?.uppercased().contains("MINDFULNESS") == true {
                        priorLnHrvMindful.append(log(h))
                    } else if Self.isWhoopBleHrvLabel(old.hrvMethodLabel) {
                        priorLnHrvWhoopBle.append(log(h))
                    } else {
                        switch HRVCalculationMethod.inferFromLabel(old.hrvMethodLabel, fallback: .bevel) {
                        case .appleHealth:
                            priorLnHrvSdnn.append(log(h))
                        case .whoop:
                            priorLnHrvWhoop.append(log(h))
                            if isAfibDense { priorLnHrvWhoopHighDensity.append(log(h)) }
                        case .bevel:
                            priorLnHrvBevel.append(log(h))
                            if isAfibDense { priorLnHrvBevelHighDensity.append(log(h)) }
                        }
                    }
                }
                if let cachedNight = whoopSensorCacheByDate[iso] {
                    let raws = cachedNight.sortedBins.compactMap(\.skinTempRawMedian)
                    if raws.count >= 3 {
                        let s = raws.sorted()
                        priorWhoopSkinTempRaw.append(Double(s[s.count / 2]))
                    }
                }
                if let r = old.restingHrBpm { priorRhr.append(r) }
                if let rr = old.respRateRpm { priorResp.append(rr) }
                if let t = old.wristTempAbsoluteC { priorTemp.append(t) }
                if let live = old.liveHrBpm, live > 35 { priorDaytimeHr.append(Double(live)) }
                if old.hasRecordedSleep, let sched = sleepScheduleFromEpochs(old.sleepSession?.startEpochSec, old.sleepSession?.endEpochSec) {
                    priorSleepSchedules.append(sched)
                }
                if let debt = old.sleepDebtMinutes { runningSleepDebtMin = Double(debt) }
                if let s21 = old.strain21 { prevDayStrain21 = s21 }
                if let sPct = old.strainPct { prevDayStrainPct = sPct }
                let oldNapMin = max(napMinutesByDate[iso] ?? 0, old.detectedNapMinutes ?? 0)
                prevDayNapCredit = oldNapMin > 0 ? min(Int((Double(oldNapMin) * 0.85).rounded()), 90) : 0
                if let lastE = old.energySamples5m.last?.value ?? old.energyBankPercent.map({ Double($0) }) {
                    prevDayEndEnergy = lastE
                    prevDayIso = iso
                }
            }
        }

        // Build historical best 1RM map from logged strength sets for Biomechanical Muscular Load
        var histBest1RM: [String: Double] = [:]
        for s in strengthLogs where s.completed && s.weightKg > 0 && s.reps > 0 {
            let k = s.exercise.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let e1rm = s.weightKg * (1.0 + Double(s.reps) / 30.0)
            if e1rm > (histBest1RM[k] ?? 0) { histBest1RM[k] = e1rm }
        }

        var updatedAny = false

        for snap in sorted {
            let iso = isoFormatter.string(from: snap.day)
            var d = realHistory[iso] ?? RealBiometricDaySummary(dateIso: iso)
            var hasReal = false
            let isHealthKitOwnedDay = (d.hrvMethodLabel != nil)
                || (d.sleepSession?.sourceName != nil)
                || (snap.sleep != nil)
                || !snap.intradayHrSamples.isEmpty
                || !snap.workouts.isEmpty
                || d.workouts.contains(where: { Self.isHealthKitImportedWorkout($0) })

            // 1. Sleeping HRV (Bevel All-Sleep/Mindfulness RMSSD / WHOOP SWS RMSSD / Apple Salud SDNN)
            // Always preserve fresh Apple Watch values in `watchBaseline*` so Dual-Sensor Fusion stays lossless & reversible!
            if snap.hrv.sampleCount > 0 && snap.hrv.weightedHRV > 2.0 {
                let roundedHrv = AppleHealthExportImporter.round1(snap.hrv.weightedHRV)
                d.hrvMs = roundedHrv
                d.hrvMethodLabel = snap.hrv.method
                d.hrvSampleCount = snap.hrv.sampleCount
                d.hrvSourceDeviceLabel = "Apple Watch"
                d.watchBaselineHrvMs = roundedHrv
                d.watchBaselineHrvLabel = snap.hrv.method
                d.watchBaselineHrvSampleCount = snap.hrv.sampleCount
                hasReal = true
            } else if isHealthKitOwnedDay && (d.hrvMs != nil || d.hrvMethodLabel != nil || d.hrvSampleCount != nil) {
                d.hrvMs = nil
                d.hrvMethodLabel = nil
                d.hrvSampleCount = nil
                d.hrvSourceDeviceLabel = nil
                d.watchBaselineHrvMs = nil
                d.watchBaselineHrvLabel = nil
                d.watchBaselineHrvSampleCount = nil
                hasReal = true
            }

            // 2. Method-calibrated RHR (prefer snap.heartRate.restingHR which honors Bevel / WHOOP SWS / Apple Salud)
            if snap.heartRate.restingHR > 25.0 {
                let roundedRhr = AppleHealthExportImporter.round1(snap.heartRate.restingHR)
                d.restingHrBpm = roundedRhr
                d.watchBaselineRhrBpm = roundedRhr
                hasReal = true
            } else if snap.heartRate.sleepingMeanHR > 25.0 {
                let roundedRhr = AppleHealthExportImporter.round1(snap.heartRate.sleepingMeanHR)
                d.restingHrBpm = roundedRhr
                d.watchBaselineRhrBpm = roundedRhr
                hasReal = true
            } else if isHealthKitOwnedDay && d.restingHrBpm != nil {
                d.restingHrBpm = nil
                d.watchBaselineRhrBpm = nil
                hasReal = true
            }

            // 3. Daytime HR (strictly outside sleep window)
            if let live = snap.liveHeartRate, live > 28.0 {
                d.liveHrBpm = Int(live.rounded())
                hasReal = true
            }

            // 4. Vitals (strictly optional — zero fake 14.5 / 98.0 defaults; clear stale HK values on re-sync!)
            if let resp = snap.vitals.meanRespiratoryRate, resp > 5.0 {
                d.respRateRpm = AppleHealthExportImporter.round1(resp)
                hasReal = true
            } else if isHealthKitOwnedDay && d.respRateRpm != nil {
                d.respRateRpm = nil
                hasReal = true
            }
            if let spo2 = snap.vitals.meanSpO2, spo2 >= 60.0 {
                d.spo2Percent = AppleHealthExportImporter.round1(spo2)
                hasReal = true
            } else if isHealthKitOwnedDay && d.spo2Percent != nil {
                d.spo2Percent = nil
                hasReal = true
            }
            if let tAbs = snap.vitals.tempAbsoluteCelsius {
                d.wristTempAbsoluteC = AppleHealthExportImporter.round1(tAbs)
                let tBase = WhoopPhysiologyEngine.robustMedian(Array(priorTemp.suffix(30))) ?? tAbs
                d.wristTempDeltaC = AppleHealthExportImporter.round1(tAbs - tBase)
                hasReal = true
            } else if let tDelta = snap.vitals.tempDeltaCelsius {
                d.wristTempDeltaC = AppleHealthExportImporter.round1(tDelta)
                hasReal = true
            } else if isHealthKitOwnedDay && (d.wristTempAbsoluteC != nil || d.wristTempDeltaC != nil) {
                d.wristTempAbsoluteC = nil
                d.wristTempDeltaC = nil
                hasReal = true
            }

            // 5. Sleep session + hypnogram stages + overnight vitals + Bevel Sleep Score
            // Strictly requires a genuine primary sleep session (>= 120 min) so early-night / couch micro-sleeps
            // at ~01:00 AM NEVER unlock Sleep % or Recovery %!
            let hadStaleSleepOrRecovery = (d.asleepMinutes != nil || d.sleepPct != nil || d.sleepPerformancePct != nil || d.recoveryPct != nil || d.sleepSession != nil)
            // Snapshot causal pre-sleep debt & yesterday's nap credit so a WHOOP-rescued Watch-off night never double-decays debt!
            let preSleepDebtMin = runningSleepDebtMin
            let preDayNapCredit = prevDayNapCredit
            var sleepStartEp: Int64? = nil
            var sleepEndEp: Int64? = nil
            if let sl = snap.sleep, sl.isPrimary, sl.totalAsleepMinutes >= Double(RealBiometricDaySummary.minimumPrimarySleepMinutes) {
                let asleepMin = Int(sl.totalAsleepMinutes.rounded())
                let inBedMin = Int(sl.inBedMinutes.rounded())
                let deepMin = sl.deepMinutes > 0 ? Int(sl.deepMinutes.rounded()) : nil
                let remMin = sl.remMinutes > 0 ? Int(sl.remMinutes.rounded()) : nil
                let coreMin = sl.coreMinutes > 0 ? Int(sl.coreMinutes.rounded()) : nil
                let awakeMin = sl.awakeMinutes > 0 ? Int(sl.awakeMinutes.rounded()) : nil

                sleepStartEp = Int64(sl.startDate.timeIntervalSince1970)
                sleepEndEp = Int64(sl.endDate.timeIntervalSince1970)

                let awakeBlocks = sl.stages.filter { $0.stageCode == 0 }.count
                let continuityPct: Int? = awakeBlocks > 0
                    ? max(20, min(100, 100 - awakeBlocks * 7 - Int((sl.awakeMinutes) * 0.8)))
                    : nil

                // Stable 7-day daytime resting HR reference so HR Dip is accurate immediately on wake-up and doesn't drift during the day!
                let hrDipPct: Double? = {
                    let refDayHr = WhoopPhysiologyEngine.robustMedian(Array(priorDaytimeHr.suffix(7)))
                        ?? d.liveHrBpm.map { Double($0) }
                    guard let dayHr = refDayHr, dayHr > 35.0, snap.heartRate.sleepingMeanHR > 25 else { return nil }
                    return AppleHealthExportImporter.round1(max(-10.0, min(40.0, (dayHr - snap.heartRate.sleepingMeanHR) / dayHr * 100.0)))
                }()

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

                let toTimed: ([TimedHealthSample]) -> [TimedBiometricPoint] = { arr in
                    arr.map { s in
                        let c = cal.dateComponents([.hour, .minute], from: s.date)
                        let mod = (c.hour ?? 0) * 60 + (c.minute ?? 0)
                        return TimedBiometricPoint(
                            minuteOfDay: mod,
                            value: AppleHealthExportImporter.round1(s.value),
                            epochSec: Int64(s.date.timeIntervalSince1970)
                        )
                    }
                }

                // Capture automatic HealthKit daytime naps (if any) for Sleep Need, Sleep Debt & Energy Bank recharge
                if !snap.naps.isEmpty {
                    let autoNapMins = snap.naps.reduce(0) { $0 + $1.asleepMinutes }
                    d.detectedNapMinutes = autoNapMins
                    d.detectedNapSpans = snap.naps.enumerated().map { idx, n in
                        let sEp = Int64(n.startDate.timeIntervalSince1970)
                        let eEp = max(Int64(n.endDate.timeIntervalSince1970), sEp + Int64(max(n.asleepMinutes, 10) * 60))
                        return SleepStageBlock(id: "hk_nap_\(iso)_\(idx)", stage: .core, startEpochSec: sEp, endEpochSec: eEp)
                    }
                } else {
                    d.detectedNapMinutes = nil
                    d.detectedNapSpans = nil
                }

                // Strictly causal Sleep Need for LAST night uses YESTERDAY's nap credit (prevDayNapCredit),
                // NEVER today's afternoon nap! Today's nap pays down debt going into TONIGHT instead.
                let todayNapMin = max(napMinutesByDate[iso] ?? 0, d.detectedNapMinutes ?? 0)
                let todayNapCredit = todayNapMin > 0 ? min(Int((Double(todayNapMin) * 0.85).rounded()), 90) : 0
                let sleepNeedToday = WhoopPhysiologyEngine.computeDynamicSleepNeed(
                    baseTargetMinutes: learnedBaseSleepMin,
                    accumulatedDebtMinutes: Int(runningSleepDebtMin.rounded()),
                    strain21: prevDayStrain21,
                    strainPct: prevDayStrainPct,
                    napCreditMinutes: prevDayNapCredit,
                    method: activeMethod,
                    goalPct: 100
                )

                let realAsleepStartDate = sl.asleepIntervals.map { $0.0 }.min() ?? sl.startDate
                let explicitLightsOutDate = notificationSettings.bedtimeLightsOutEpochByWakeDate[iso]
                    .map { Date(timeIntervalSince1970: $0) }
                let resolvedLatency = SmartWakeEngine.resolveSleepLatency(
                    explicitLightsOutDate: explicitLightsOutDate,
                    asleepStartDate: realAsleepStartDate,
                    healthKitInBedStartDate: sl.startDate < realAsleepStartDate ? sl.startDate : nil,
                    healthKitFallbackLatencyMinutes: sl.latencyMinutes
                )
                let effectiveInBedMin: Int = {
                    if let lat = resolvedLatency, lat.isExplicitLightsOut {
                        return max(inBedMin, asleepMin + (awakeMin ?? 0) + lat.latencyMinutes)
                    }
                    return inBedMin
                }()
                let effectiveEfficiencyPct: Int = {
                    if effectiveInBedMin > 0 {
                        return min(100, max(1, Int((Double(asleepMin) / Double(effectiveInBedMin) * 100.0).rounded())))
                    }
                    return Int(sl.efficiencyPct.rounded())
                }()

                d.asleepMinutes = asleepMin
                d.inBedMinutes = effectiveInBedMin
                d.deepMinutes = deepMin
                d.remMinutes = remMin
                d.coreMinutes = coreMin
                d.awakeMinutes = awakeMin
                let updatedDebt = WhoopPhysiologyEngine.updateCumulativeSleepDebt(
                    previousDebtMinutes: runningSleepDebtMin,
                    asleepMinutes: asleepMin,
                    targetMinutes: Double(learnedBaseSleepMin),
                    napMinutes: todayNapMin
                )
                runningSleepDebtMin = Double(updatedDebt)
                prevDayNapCredit = todayNapCredit
                d.sleepDebtMinutes = updatedDebt
                d.sleepPerformancePct = WhoopPhysiologyEngine.computeWhoopSleepPerformancePercent(
                    asleepMinutes: asleepMin,
                    sleepNeedMinutes: sleepNeedToday.totalMin
                )
                let todaySched = sleepScheduleFromEpochs(sleepStartEp, sleepEndEp)
                let trailingSchedules = todaySched.map { priorSleepSchedules + [$0] } ?? priorSleepSchedules
                let consistencyToday = WhoopPhysiologyEngine.computeSleepConsistencyPercent(
                    sessions: trailingSchedules,
                    method: activeMethod
                )
                if let ts = todaySched { priorSleepSchedules.append(ts) }
                d.sleepPct = WhoopPhysiologyEngine.computeBevelSleepScore(
                    asleepMinutes: asleepMin,
                    inBedMinutes: effectiveInBedMin > 0 ? effectiveInBedMin : nil,
                    deepMinutes: deepMin,
                    remMinutes: remMin,
                    awakeMinutes: awakeMin,
                    awakeCount: awakeBlocks,
                    hrDipPct: hrDipPct,
                    targetMinutes: Double(sleepNeedToday.totalMin),
                    deepTargetPct: norms.deepTargetPct,
                    remTargetPct: norms.remTargetPct,
                    consistencyPct: consistencyToday
                )
                d.sleepSession = SleepSessionDetail(
                    startEpochSec: sleepStartEp,
                    endEpochSec: sleepEndEp,
                    startTimeLabel: timeFmt.string(from: sl.startDate),
                    endTimeLabel: timeFmt.string(from: sl.endDate),
                    startDateTimeLabel: fullFmt.string(from: sl.startDate),
                    sourceName: sl.sourceName,
                    awakeSeconds: awakeMin.map { $0 * 60 },
                    remSeconds: remMin.map { $0 * 60 },
                    coreSeconds: coreMin.map { $0 * 60 },
                    deepSeconds: deepMin.map { $0 * 60 },
                    latencyMinutes: resolvedLatency?.latencyMinutes ?? sl.latencyMinutes,
                    lightsOutEpochSec: resolvedLatency.map { Int64($0.lightsOutDate.timeIntervalSince1970) },
                    lightsOutTimeLabel: resolvedLatency.map { timeFmt.string(from: $0.lightsOutDate) },
                    asleepStartTimeLabel: timeFmt.string(from: realAsleepStartDate),
                    latencySourceLabel: resolvedLatency?.sourceLabel,
                    efficiencyPct: effectiveEfficiencyPct,
                    hrDipPct: hrDipPct,
                    continuityPct: continuityPct,
                    stages: stageBlocks,
                    sleepHrSamples: toTimed(snap.sleepHrSamples),
                    sleepHrvSamples: toTimed(snap.sleepHrvSamples),
                    sleepRespSamples: toTimed(snap.sleepRespSamples),
                    sleepSpo2Samples: toTimed(snap.sleepSpo2Samples)
                )
                hasReal = true
            } else {
                // Strict real-sleep gating: when HealthKit reports NO real sleep for this date,
                // never retain stale or fabricated sleep score / recovery!
                d.asleepMinutes = nil
                d.inBedMinutes = nil
                d.deepMinutes = nil
                d.remMinutes = nil
                d.coreMinutes = nil
                d.awakeMinutes = nil
                d.sleepPct = nil
                d.sleepPerformancePct = nil
                d.sleepDebtMinutes = nil
                d.sleepSession = nil
                d.recoveryPct = nil
                if hadStaleSleepOrRecovery {
                    hasReal = true
                }
                // Decay carried sleep debt naturally across watch-off / unrecorded nights instead of freezing it
                runningSleepDebtMin = WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(
                    previousDebtMinutes: runningSleepDebtMin,
                    missedDays: 1
                )
                if !snap.naps.isEmpty {
                    let autoNaps = snap.naps.reduce(0) { $0 + $1.asleepMinutes }
                    d.detectedNapMinutes = autoNaps
                    d.detectedNapSpans = snap.naps.enumerated().map { idx, n in
                        let sEp = Int64(n.startDate.timeIntervalSince1970)
                        let eEp = max(Int64(n.endDate.timeIntervalSince1970), sEp + Int64(max(n.asleepMinutes, 10) * 60))
                        return SleepStageBlock(id: "hk_nap_\(iso)_\(idx)", stage: .core, startEpochSec: sEp, endEpochSec: eEp)
                    }
                    let todayNapMin = max(napMinutesByDate[iso] ?? 0, autoNaps)
                    prevDayNapCredit = todayNapMin > 0 ? min(Int((Double(todayNapMin) * 0.85).rounded()), 90) : 0
                    hasReal = true
                } else {
                    let manualNap = napMinutesByDate[iso] ?? 0
                    prevDayNapCredit = manualNap > 0 ? min(Int((Double(manualNap) * 0.85).rounded()), 90) : 0
                }
            }

            // 6. Activity, Workouts, HR Zones & Bevel Strain
            if let steps = snap.steps { d.stepsCount = steps; hasReal = true }
            if let kcal = snap.activeCalories { d.activeKcal = Int(kcal.rounded()); hasReal = true }
            if let basal = snap.basalCalories, basal > 100 { d.basalKcal = Int(basal.rounded()); hasReal = true }
            if let v = snap.vo2Max { d.vo2MaxMlKgMin = AppleHealthExportImporter.round1(v); hasReal = true }
            if let hrr = snap.hrRecoveryBpm { d.hrRecoveryBpm = AppleHealthExportImporter.round1(hrr); hasReal = true }
            if let w = snap.bodyWeightKg { d.bodyWeightKg = AppleHealthExportImporter.round1(w); hasReal = true }
            if let f = snap.bodyFatPct { d.bodyFatPct = AppleHealthExportImporter.round1(f); hasReal = true }
            if let l = snap.leanMassKg { d.leanMassKg = AppleHealthExportImporter.round1(l); hasReal = true }
            if let s = snap.systolicBp { d.systolicBp = s; hasReal = true }
            if let dia = snap.diastolicBp { d.diastolicBp = dia; hasReal = true }
            if let dl = snap.daylightMinutes { d.daylightMinutes = dl; hasReal = true }
            if let noise = snap.sleepNoiseOver50Db { d.sleepNoiseOver50Db = noise; hasReal = true }

            let dayIsMindful = (d.hrvMethodLabel?.uppercased().contains("MINDFULNESS") == true)
            let dayIsAfibHighDensity = (d.hrvSampleCount ?? 0) >= 12
            let poolMethod = HRVCalculationMethod.inferFromLabel(d.hrvMethodLabel, fallback: activeMethod)
            let activePriorHrv: [Double] = {
                if dayIsMindful { return priorLnHrvMindful }
                switch poolMethod {
                case .appleHealth:
                    return priorLnHrvSdnn
                case .whoop:
                    return (dayIsAfibHighDensity && priorLnHrvWhoopHighDensity.count >= 7)
                        ? priorLnHrvWhoopHighDensity
                        : priorLnHrvWhoop
                case .bevel:
                    return (dayIsAfibHighDensity && priorLnHrvBevelHighDensity.count >= 7)
                        ? priorLnHrvBevelHighDensity
                        : priorLnHrvBevel
                }
            }()
            let effectiveHrvScale = dayIsMindful ? 1.15 : poolMethod.hrvPopulationScale
            let hrvPopMean = log(max(norms.hrvExpectedMs * effectiveHrvScale, 15.0))
            let rhrBaseline = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: priorRhr,
                populationMean: popRhr,
                populationSigma: WhoopPhysiologyEngine.baselinePopulationRhrSigma,
                floorSigma: WhoopPhysiologyEngine.baselineFloorRhrSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            let lnHrvBaseline = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: activePriorHrv,
                populationMean: hrvPopMean,
                populationSigma: poolMethod.hrvPopulationSigma,
                floorSigma: poolMethod.hrvFloorSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            let respBaseline = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: priorResp,
                populationMean: popResp,
                populationSigma: WhoopPhysiologyEngine.baselinePopulationRespSigma,
                floorSigma: WhoopPhysiologyEngine.baselineFloorRespSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            let rhrRef = d.restingHrBpm ?? rhrBaseline.mean

            var workoutSpans: [ClosedRange<Int64>] = []
            if !snap.workouts.isEmpty {
                let importedWorkouts: [EffortEventItem] = snap.workouts.map { w in
                    let sEp = Int64(w.startDate.timeIntervalSince1970)
                    let eEp = max(Int64(w.endDate.timeIntervalSince1970), sEp + Int64(w.durationMinutes * 60))
                    workoutSpans.append(sEp...eEp)
                    let zSec6: [Int]? = (w.zoneSeconds6.count == 6 && w.zoneSeconds6.reduce(0, +) > 0) ? w.zoneSeconds6 : nil
                    let zMin6: [Int]? = zSec6.map { arr in arr.map { Int((Double($0) / 60.0).rounded()) } }
                    let hrPts: [TimedBiometricPoint]? = w.hrSamples.isEmpty ? nil : w.hrSamples.map { s in
                        let c = cal.dateComponents([.hour, .minute], from: s.date)
                        return TimedBiometricPoint(
                            minuteOfDay: (c.hour ?? 0) * 60 + (c.minute ?? 0),
                            value: AppleHealthExportImporter.round1(s.value),
                            epochSec: Int64(s.date.timeIntervalSince1970)
                        )
                    }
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
                        avgGroundContactTimeMs: w.avgGroundContactTimeMs,
                        avgVerticalOscillationCm: w.avgVerticalOscillationCm,
                        avgStrideLengthM: w.avgStrideLengthM
                    )
                    if let pRes = WhoopPhysiologyEngine.computePowerTssAndDecoupling(workout: wkItem, ftpW: nil, rhrBpm: rhrRef, maxHrBpm: maxHr) {
                        if pRes.tss > 0 { wkItem.powerTss = pRes.tss }
                        if let dec = pRes.aerobicDecouplingPct { wkItem.aerobicDecouplingPct = dec }
                    }
                    return wkItem
                }
                // Merge HealthKit workouts: preserve user annotations (RPE/exercises/notes) + manual/CSV workouts,
                // while reconciling (removing) HealthKit workouts that were deleted in Apple Health!
                var mergedWorkouts = importedWorkouts
                for existingW in d.workouts {
                    if let dupIdx = mergedWorkouts.firstIndex(where: { $0.id == existingW.id || WhoopExportImporter.workoutsOverlapOrMatch($0, existingW) }) {
                        var combined = Self.mergeWorkoutPreservingUserAnnotations(fresh: mergedWorkouts[dupIdx], existing: existingW)
                        if (combined.loggedExercises?.isEmpty == false) || (combined.totalSets ?? 0) > 0 || combined.rpe != nil {
                            let bioLoad = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(
                                for: combined,
                                userWeightKg: userProfile.weightKg,
                                historicalBest1RMByExercise: histBest1RM
                            )
                            let updatedWs = WhoopPhysiologyEngine.computeWorkoutStrain(
                                durationMin: combined.durationMin,
                                kcal: combined.kcal,
                                avgHrBpm: combined.avgHrBpm,
                                rhrBpm: rhrRef,
                                maxHrBpm: maxHr,
                                banisterB: userProfile.sex.banisterB,
                                totalSets: combined.totalSets ?? 0,
                                totalVolumeKg: combined.totalVolumeKg ?? 0,
                                rpe: combined.rpe,
                                hrSamples: combined.hrSamples,
                                hrZoneSeconds6: combined.hrZoneSeconds6,
                                muscularLoadOverride: bioLoad > 0 ? bioLoad : nil
                            )
                            combined.strainScore = updatedWs.strain21
                            combined.strainPct = updatedWs.strainPct
                        }
                        mergedWorkouts[dupIdx] = combined
                    } else if !Self.isHealthKitImportedWorkout(existingW) {
                        // Keep manual Improving sessions (sourceName == nil) and Shortcuts/WHOOP/XML imports
                        mergedWorkouts.append(existingW)
                        if let sEp = existingW.startEpochSec {
                            workoutSpans.append(sEp...(sEp + Int64(max(existingW.durationMin, 1) * 60)))
                        }
                    }
                }
                d.workouts = mergedWorkouts
                d.strengthMinutes = mergedWorkouts.filter { $0.categoryLabel == "Fuerza" }.reduce(0) { $0 + $1.durationMin }
                // Sum real Z0 minutes from workouts if present
                let wkZ0Sec = mergedWorkouts.compactMap { $0.hrZoneSeconds6?.first }.reduce(0, +)
                d.hrZone0Minutes = wkZ0Sec > 0 ? Int((Double(wkZ0Sec) / 60.0).rounded()) : nil
                hasReal = true
            } else {
                // Reconcile when all HealthKit workouts for this day were deleted in Apple Health (preserve manual/CSV!)
                if d.workouts.contains(where: { Self.isHealthKitImportedWorkout($0) }) {
                    let preserved = d.workouts.filter { !Self.isHealthKitImportedWorkout($0) }
                    d.workouts = preserved
                    d.strengthMinutes = preserved.filter { $0.categoryLabel == "Fuerza" }.reduce(0) { $0 + $1.durationMin }
                    let wkZ0Sec = preserved.compactMap { $0.hrZoneSeconds6?.first }.reduce(0, +)
                    d.hrZone0Minutes = wkZ0Sec > 0 ? Int((Double(wkZ0Sec) / 60.0).rounded()) : nil
                    hasReal = true
                }
                for existingW in d.workouts {
                    if let sEp = existingW.startEpochSec {
                        workoutSpans.append(sEp...(sEp + Int64(max(existingW.durationMin, 1) * 60)))
                    }
                }
            }

            // Unify daily Z0..Z5 from pause-filtered workout hrZoneSeconds6 + strictly non-workout intraday HR samples
            // so workout tables and daily HR zone totals use the exact same source of truth without double counting!
            var coveredWorkoutSpans: [ClosedRange<Int64>] = []
            var exactWorkoutZoneSec6 = [0, 0, 0, 0, 0, 0]
            for wk in d.workouts {
                if let z6 = wk.hrZoneSeconds6, z6.count == 6, z6.reduce(0, +) > 0 {
                    for i in 0..<6 { exactWorkoutZoneSec6[i] += max(z6[i], 0) }
                    if let sEp = wk.startEpochSec {
                        let spanSec = Int64(max(wk.totalDurationSec ?? (wk.durationMin * 60), 60))
                        coveredWorkoutSpans.append(sEp...(sEp + spanSec))
                    }
                }
            }
            let hasExactWorkoutZones = exactWorkoutZoneSec6.reduce(0, +) > 0

            if !snap.intradayHrSamples.isEmpty || hasExactWorkoutZones {
                var dailyZones6 = exactWorkoutZoneSec6.map { Int((Double($0) / 60.0).rounded()) }
                if !snap.intradayHrSamples.isEmpty {
                    let residualSamples: [(Int64, Double)] = snap.intradayHrSamples.compactMap { s in
                        let ep = Int64(s.date.timeIntervalSince1970)
                        if coveredWorkoutSpans.contains(where: { $0.contains(ep) }) { return nil }
                        return (ep, s.value)
                    }
                    let uncoveredWorkoutSpans = workoutSpans.filter { sp in
                        !coveredWorkoutSpans.contains(where: { $0.overlaps(sp) })
                    }
                    if residualSamples.count >= 2 {
                        let residualMin6 = AppleHealthExportImporter.computeHrZoneMinutes6(
                            samples: residualSamples,
                            workoutSpans: uncoveredWorkoutSpans,
                            maxHr: maxHr,
                            rhr: rhrRef
                        )
                        for i in 0..<6 { dailyZones6[i] += residualMin6[i] }
                    }
                }
                d.hrZone0Minutes = dailyZones6[0] > 0 ? dailyZones6[0] : nil
                d.hrZoneMinutes = Array(dailyZones6.dropFirst())
                hasReal = true
            }

            // 6.5 Non-Destructive Dual-Sensor Fusion (WHOOP 4.0 / 5.0 Direct BLE + Apple Watch HealthKit)
            let dayStartEpToday = Int64(cal.startOfDay(for: snap.day).timeIntervalSince1970)
            let daytimeHrvTuples: [(Int64, Double)] = snap.intradayHrvSamples.map { (Int64($0.date.timeIntervalSince1970), $0.value) }
            let daytimeHrvPopMean = log(max(norms.hrvExpectedMs * poolMethod.hrvPopulationScale * 0.72, 12.0))
            let daytimeLnHrvBaseline = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: priorDaytimeLnHrv,
                populationMean: daytimeHrvPopMean,
                populationSigma: poolMethod.hrvPopulationSigma,
                floorSigma: poolMethod.hrvFloorSigma,
                windowDays: 14,
                useEwmaDecay: true,
                ewmaHalfLifeDays: 6.0
            )
            var hrTuples: [(Int64, Int, Double)] = snap.intradayHrSamples.map { s in
                let ep = Int64(s.date.timeIntervalSince1970)
                let c = cal.dateComponents([.hour, .minute], from: s.date)
                return (ep, (c.hour ?? 0) * 60 + (c.minute ?? 0), s.value)
            }
            for wk in d.workouts {
                guard let wkPts = wk.hrSamples, !wkPts.isEmpty else { continue }
                for pt in wkPts where (35.0...235.0).contains(pt.value) {
                    let ep = pt.epochSec ?? (dayStartEpToday + Int64(pt.minuteOfDay * 60))
                    hrTuples.append((ep, min(max(pt.minuteOfDay, 0), 1439), pt.value))
                }
            }

            let prevDayIsoForWhoop: String? = cal.date(byAdding: .day, value: -1, to: snap.day).map { isoFormatter.string(from: $0) }
            let hasWhoopCacheForToday = (whoopSensorCacheByDate[iso] != nil)
                || (prevDayIsoForWhoop.flatMap { whoopSensorCacheByDate[$0] } != nil)
            let hasDayWhoopBins = (whoopSensorCacheByDate[iso]?.binsByMinute.isEmpty == false)
            var fusedStressAlreadyComputed = false
            if hasWhoopCacheForToday {
                let hadWatchSleepBeforeFusion = d.hasRecordedSleep
                let priorWhoopTempMed = WhoopPhysiologyEngine.robustMedian(Array(priorWhoopSkinTempRaw.suffix(30)))
                let dayHrRef7d = WhoopPhysiologyEngine.robustMedian(Array(priorDaytimeHr.suffix(7)))
                let lightsOutForIso = notificationSettings.bedtimeLightsOutEpochByWakeDate[iso].map { Date(timeIntervalSince1970: $0) }
                d = DualSensorFusionEngine.fuseDayWithWhoopCache(
                    day: d,
                    cache: whoopSensorCacheByDate,
                    fusionMode: dualSensorFusionMode,
                    hrvMethod: activeMethod,
                    profile: userProfile,
                    observedPeakHrBpm: observedPeak,
                    priorWhoopSkinTempRawBaseline: priorWhoopTempMed,
                    whoop4AnchorRaw: whoop4TempCal?.anchorRaw ?? whoop4SkinTempAnchor,
                    restingHrHint: rhrRef,
                    lnHrvBaselineMean: lnHrvBaseline.mean,
                    daytimeLnHrvBaselineMean: daytimeLnHrvBaseline.mean,
                    stepBuckets5m: snap.intradayStepBuckets5m,
                    activeKcalBuckets5m: snap.intradayActiveKcalBuckets5m,
                    healthKitIntradayHr: hrTuples,
                    healthKitDaytimeHrv: daytimeHrvTuples,
                    daytimeHrRef: dayHrRef7d,
                    explicitLightsOutDate: lightsOutForIso,
                    calendar: cal,
                    whoop4TempSlopeCPerRaw: whoop4TempCal?.slopeCPerRaw,
                    whoopRhrBiasOffsetBpm: whoopRhrBiasCal?.offsetBpm ?? 0.0
                )
                hasReal = true
                if hasDayWhoopBins && !d.stressSamples5m.isEmpty {
                    fusedStressAlreadyComputed = true
                }
                sleepStartEp = d.sleepSession?.startEpochSec
                sleepEndEp = d.sleepSession?.endEpochSec

                // If WHOOP 4.0 rescued a Watch-off night (>= 120 min), score sleep & sleep debt cleanly from pre-decay causal priors!
                if !hadWatchSleepBeforeFusion, d.hasRecordedSleep, let asleepMin = d.asleepMinutes {
                    let todayNapMin = max(napMinutesByDate[iso] ?? 0, d.detectedNapMinutes ?? 0)
                    let sleepNeedToday = WhoopPhysiologyEngine.computeDynamicSleepNeed(
                        baseTargetMinutes: learnedBaseSleepMin,
                        accumulatedDebtMinutes: Int(preSleepDebtMin.rounded()),
                        strain21: prevDayStrain21,
                        strainPct: prevDayStrainPct,
                        napCreditMinutes: preDayNapCredit,
                        method: activeMethod,
                        goalPct: 100
                    )
                    let updatedDebt = WhoopPhysiologyEngine.updateCumulativeSleepDebt(
                        previousDebtMinutes: preSleepDebtMin,
                        asleepMinutes: asleepMin,
                        targetMinutes: Double(learnedBaseSleepMin),
                        napMinutes: todayNapMin
                    )
                    runningSleepDebtMin = Double(updatedDebt)
                    prevDayNapCredit = todayNapMin > 0 ? min(Int((Double(todayNapMin) * 0.85).rounded()), 90) : 0
                    d.sleepDebtMinutes = updatedDebt
                    d.sleepPerformancePct = WhoopPhysiologyEngine.computeWhoopSleepPerformancePercent(
                        asleepMinutes: asleepMin,
                        sleepNeedMinutes: sleepNeedToday.totalMin
                    )
                    let todaySched = sleepScheduleFromEpochs(sleepStartEp, sleepEndEp)
                    let trailingSchedules = todaySched.map { priorSleepSchedules + [$0] } ?? priorSleepSchedules
                    let consistencyToday = WhoopPhysiologyEngine.computeSleepConsistencyPercent(
                        sessions: trailingSchedules,
                        method: activeMethod
                    )
                    if let ts = todaySched { priorSleepSchedules.append(ts) }
                    d.sleepPct = WhoopPhysiologyEngine.computeBevelSleepScore(
                        asleepMinutes: asleepMin,
                        inBedMinutes: d.inBedMinutes,
                        deepMinutes: d.deepMinutes,
                        remMinutes: d.remMinutes,
                        awakeMinutes: d.awakeMinutes,
                        awakeCount: d.sleepSession?.stages.filter { $0.stage == .awake }.count ?? 0,
                        hrDipPct: d.sleepSession?.hrDipPct,
                        targetMinutes: Double(sleepNeedToday.totalMin),
                        deepTargetPct: norms.deepTargetPct,
                        remTargetPct: norms.remTargetPct,
                        consistencyPct: consistencyToday
                    )
                } else if let whoopNap = d.detectedNapMinutes, whoopNap > 0 {
                    let todayNapMin = max(napMinutesByDate[iso] ?? 0, whoopNap)
                    prevDayNapCredit = min(Int((Double(todayNapMin) * 0.85).rounded()), 90)
                }
            }

            // Re-evaluate active HRV baseline pool after Dual-Sensor Fusion (so WHOOP 4.0 BLE stays in its own clean baseline pool!)
            let finalDayIsMindful = (d.hrvMethodLabel?.uppercased().contains("MINDFULNESS") == true)
            let finalDayIsWhoopBle = Self.isWhoopBleHrvLabel(d.hrvMethodLabel)
            let finalDayIsAfibDense = (d.hrvSampleCount ?? 0) >= 12
            let finalPoolMethod = HRVCalculationMethod.inferFromLabel(d.hrvMethodLabel, fallback: activeMethod)
            let finalPriorHrv: [Double] = {
                if finalDayIsMindful { return priorLnHrvMindful }
                if finalDayIsWhoopBle {
                    return priorLnHrvWhoopBle.count >= 7 ? priorLnHrvWhoopBle : (!priorLnHrvWhoopBle.isEmpty ? priorLnHrvWhoopBle : priorLnHrvWhoop)
                }
                switch finalPoolMethod {
                case .appleHealth:
                    return priorLnHrvSdnn
                case .whoop:
                    return (finalDayIsAfibDense && priorLnHrvWhoopHighDensity.count >= 7)
                        ? priorLnHrvWhoopHighDensity
                        : priorLnHrvWhoop
                case .bevel:
                    return (finalDayIsAfibDense && priorLnHrvBevelHighDensity.count >= 7)
                        ? priorLnHrvBevelHighDensity
                        : priorLnHrvBevel
                }
            }()
            let finalHrvScale = finalDayIsMindful ? 1.15 : finalPoolMethod.hrvPopulationScale
            let finalHrvPopMean = log(max(norms.hrvExpectedMs * finalHrvScale, 15.0))
            let finalLnHrvBaseline = WhoopPhysiologyEngine.computeRollingBaseline(
                priorValues: finalPriorHrv,
                populationMean: finalHrvPopMean,
                populationSigma: finalPoolMethod.hrvPopulationSigma,
                floorSigma: finalPoolMethod.hrvFloorSigma,
                windowDays: activeMethod.baselineWindowDays,
                useEwmaDecay: activeMethod.usesEwmaBaselineDecay,
                ewmaHalfLifeDays: activeMethod.ewmaHalfLifeDays
            )
            let finalRhrRef = d.restingHrBpm ?? rhrBaseline.mean

            // 7. Method-Calibrated Adaptive Recovery % (strictly requires recorded sleep + luteal phase calibration + WHOOP Sleep Performance)
            let hasSleepForRecovery = d.hasRecordedSleep
            let lutealActive = WhoopPhysiologyEngine.computeCyclePhase(
                settings: cycleTrackingSettings,
                referenceDate: snap.day
            )?.isLutealCalibrationActive == true
            let recoverySleepMetric = (activeMethod == .whoop) ? (d.sleepPerformancePct ?? d.sleepPct) : d.sleepPct
            d.recoveryPct = hasSleepForRecovery ? WhoopPhysiologyEngine.computeBevelRecoveryPercent(
                hrvMs: d.hrvMs,
                rhrBpm: d.restingHrBpm,
                respRpm: d.respRateRpm,
                spo2Pct: d.spo2Percent,
                wristTempDeltaC: d.wristTempDeltaC,
                lnHrvBaseline: finalLnHrvBaseline,
                rhrBaseline: rhrBaseline,
                respBaseline: respBaseline,
                profile: userProfile,
                sleepPct: recoverySleepMetric,
                method: activeMethod,
                hrvScaleOverride: finalHrvScale,
                lutealPhaseActive: lutealActive
            ) : nil
            let confEval = WhoopPhysiologyEngine.evaluateDayConfidence(day: d, baselineNights: finalLnHrvBaseline.count)
            d.confidenceTierRaw = confEval.tier.rawValue
            if hasSleepForRecovery, let hVal = d.hrvMs, hVal > 2.0, let rVal = d.restingHrBpm, rVal > 25.0 {
                let zH = (log(hVal) - finalLnHrvBaseline.mean) / max(finalLnHrvBaseline.sigma, activeMethod.hrvFloorSigma)
                let zR = (rhrBaseline.mean - rVal) / max(rhrBaseline.sigma, 1.8)
                d.parasympatheticSaturationFlag = (zH <= -0.80 && zR >= 0.80) ? true : nil
            }

            // 8. High-Resolution Cardio & Biomechanical Muscular Strain
            if let strainPair = WhoopPhysiologyEngine.computeBevelStrain(
                profile: userProfile,
                rhrBpm: finalRhrRef,
                hrZoneMinutes: d.hrZoneMinutes,
                workouts: d.workouts,
                activeKcal: d.activeKcal.map { Double($0) },
                historicalBest1RMByExercise: histBest1RM,
                observedPeakHrBpm: observedPeak
            ) {
                d.strain21 = strainPair.strain21
                d.strainPct = strainPair.strainPct
                prevDayStrain21 = strainPair.strain21
                prevDayStrainPct = strainPair.strainPct
                hasReal = true
            } else {
                if d.strain21 != nil || d.strainPct != nil {
                    d.strain21 = nil
                    d.strainPct = nil
                    hasReal = true
                }
                // Explicitly reset rest-day carryover so 2-day-old strain never inflates tomorrow's Sleep Need!
                prevDayStrain21 = 0.0
                prevDayStrainPct = 0
            }

            // 9. Continuous 5-Minute Stress (Resting Autonomic + Active Workout Stress + EPOC Recovery + ±20m AFib Daytime HRV) + Strain-Scaled Energy Bank!
            let workoutLoadSpans: [(span: ClosedRange<Int64>, strainPct: Int)] = d.workouts.compactMap { w in
                guard let sp = Self.workoutSpanEpochs(for: w, dayStartEpoch: dayStartEpToday) else { return nil }
                return (sp, max(w.strainPct, 1))
            }
            var stress5m: [TimedBiometricPoint] = fusedStressAlreadyComputed ? d.stressSamples5m : []
            if !fusedStressAlreadyComputed && !hrTuples.isEmpty {
                let hrvFactor = WhoopPhysiologyEngine.computeStressHrvFactor(
                    hrvMs: d.hrvMs,
                    lnHrvBaselineMean: finalLnHrvBaseline.mean,
                    method: activeMethod
                )
                stress5m = AppleHealthExportImporter.buildFiveMinuteStressSamples(
                    hrSamples: hrTuples,
                    rhrRef: finalRhrRef,
                    maxHr: maxHr,
                    hrvFactor: hrvFactor,
                    sleepStartEpoch: sleepStartEp,
                    sleepEndEpoch: sleepEndEp,
                    workoutSpans: workoutLoadSpans.isEmpty ? workoutSpans : [],
                    stepBuckets5m: snap.intradayStepBuckets5m,
                    daytimeHrvSamples: daytimeHrvTuples,
                    daytimeLnHrvBaselineMean: daytimeLnHrvBaseline.mean,
                    method: activeMethod,
                    workoutLoadSpans: workoutLoadSpans,
                    activeKcalBuckets5m: snap.intradayActiveKcalBuckets5m,
                    includeWorkoutStress: true
                )
                if !stress5m.isEmpty {
                    d.stressSamples5m = stress5m
                    d.stressScore = WhoopPhysiologyEngine.computeAwakeDailyStressScore(
                        stressSamples5m: stress5m,
                        sleepStartEpoch: sleepStartEp,
                        sleepEndEpoch: sleepEndEp
                    )
                    hasReal = true
                }
            }
            if !snap.intradayHrvSamples.isEmpty {
                let dayMeanHrv = snap.intradayHrvSamples.map(\.value).reduce(0, +) / Double(snap.intradayHrvSamples.count)
                if dayMeanHrv > 2.0 { priorDaytimeLnHrv.append(log(dayMeanHrv)) }
            }

            let napSpansToday: [ClosedRange<Int64>] = (d.detectedNapSpans ?? []).map { $0.startEpochSec...$0.endEpochSec }
            let hasRecordedSleepToday = (sleepStartEp != nil && sleepEndEp != nil) || ((d.asleepMinutes ?? 0) > 0)
            if !stress5m.isEmpty || hasRecordedSleepToday || !napSpansToday.isEmpty {
                let isConsecutiveDay: Bool = {
                    guard let prevIso = prevDayIso,
                          let prevDt = isoFormatter.date(from: prevIso),
                          let diff = cal.dateComponents([.day], from: prevDt, to: snap.day).day else { return false }
                    return diff == 1
                }()
                let startingEnergy: Double = {
                    if isConsecutiveDay, let carried = prevDayEndEnergy {
                        return carried
                    }
                    if hasRecordedSleepToday {
                        return Double(max(min((d.recoveryPct ?? d.sleepPct ?? 65) - 34, 48), 22))
                    }
                    return Double(d.recoveryPct ?? d.sleepPct ?? 58)
                }()

                let heatLevelToday = cal.isDateInToday(snap.day) ? (weatherSnapshot?.heatStressLevel ?? 0) : 0
                let energy5m = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
                    stressSamples: stress5m,
                    startingEnergy: startingEnergy,
                    recoveryPct: d.recoveryPct,
                    sleepPct: d.sleepPct,
                    sleepStartEpoch: sleepStartEp,
                    sleepEndEpoch: sleepEndEp,
                    workoutSpans: workoutLoadSpans.isEmpty ? workoutSpans : [],
                    asleepMinutes: d.asleepMinutes,
                    dayStartEpoch: Int64(cal.startOfDay(for: snap.day).timeIntervalSince1970),
                    napSpans: napSpansToday,
                    workoutLoadSpans: workoutLoadSpans,
                    heatStressLevel: heatLevelToday
                )
                if let lastPt = energy5m.last {
                    d.energySamples5m = energy5m
                    d.energyBankPercent = Int(lastPt.value.rounded())
                    prevDayEndEnergy = lastPt.value
                    prevDayIso = iso
                    hasReal = true
                }
            }

            // Advance causal baselines AFTER computing today (strictly keep Mindfulness, WHOOP BLE & high-density AFib pools separate)
            if let h = d.hrvMs, h > 2 {
                if finalDayIsMindful {
                    priorLnHrvMindful.append(log(h))
                } else if finalDayIsWhoopBle {
                    priorLnHrvWhoopBle.append(log(h))
                } else {
                    switch finalPoolMethod {
                    case .appleHealth:
                        priorLnHrvSdnn.append(log(h))
                    case .whoop:
                        priorLnHrvWhoop.append(log(h))
                        if finalDayIsAfibDense { priorLnHrvWhoopHighDensity.append(log(h)) }
                    case .bevel:
                        priorLnHrvBevel.append(log(h))
                        if finalDayIsAfibDense { priorLnHrvBevelHighDensity.append(log(h)) }
                    }
                }
            }
            if let cachedNight = whoopSensorCacheByDate[iso] {
                let raws = cachedNight.sortedBins.compactMap(\.skinTempRawMedian)
                if raws.count >= 3 {
                    let s = raws.sorted()
                    priorWhoopSkinTempRaw.append(Double(s[s.count / 2]))
                }
            }
            if let r = d.restingHrBpm { priorRhr.append(r) }
            if let rr = d.respRateRpm { priorResp.append(rr) }
            if let t = d.wristTempAbsoluteC { priorTemp.append(t) }
            if let live = d.liveHrBpm, live > 35 { priorDaytimeHr.append(Double(live)) }

            if hasReal {
                realHistory[iso] = d
                updatedAny = true
            }
        }

        if updatedAny {
            hasImportedOrPairedRealData = true
            clearPreviewSeededArtifactsOnRealData()
            healthKitAuthorized = true
            dataRevision += 1
            persistState()
            refreshSmartNotificationSchedules(promptPermission: false)
        }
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

    func setDualSensorFusionMode(_ mode: DualSensorFusionMode) {
        guard dualSensorFusionMode != mode else { return }
        dualSensorFusionMode = mode
        if !whoopSensorCacheByDate.isEmpty {
            fuseWhoopCacheIntoHistory(forDates: nil)
        }
        invalidateSectionCoachingCache(sections: [.hoy, .recuperacion, .sueno, .estres, .energia, .esfuerzo])
        dataRevision += 1
        persistState()
    }

    func setWhoopBroadcastHr(_ enabled: Bool) {
        whoopBroadcastHrEnabled = enabled
        if whoopConnected {
            whoopBleReader.setBroadcastHR(enabled: enabled)
        }
        persistState()
    }

    func setWhoopFirmwareAlarmSync(_ enabled: Bool) {
        whoopFirmwareAlarmSyncEnabled = enabled
        syncWhoopFirmwareAlarmIfConnected()
        persistState()
    }

    func sendWhoopHapticTest() {
        whoopBleReader.sendHapticTest()
    }

    func abortWhoopSync() {
        whoopBleReader.abortHistoricalData()
        whoopOffloadingHistory = false
        bleLogs = (["Descarga histórica WHOOP detenida (los datos sin confirmar siguen a salvo en la pulsera)"] + bleLogs).prefix(20).map { $0 }
    }

    func syncWhoopFirmwareAlarmIfConnected() {
        guard whoopConnected else { return }
        guard whoopFirmwareAlarmSyncEnabled && smartAlarmEnabled else {
            whoopBleReader.disableStrapAlarm()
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
            whoopScanning = true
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

    func forceWhoopSync() {
        whoopBleReader.setRealtimeHR(enabled: true)
        whoopBleReader.requestDataRange()
        whoopBleReader.requestHistoricalData()
    }

    func bindWhoopBle() {
        whoopHasSavedStrap = (whoopBleReader.lastKnownStrapUUID != nil)
        liveBleTelemetry.connectionState = whoopBleReader.connectionState
        liveBleTelemetry.cachedDaysCount = whoopSensorCacheByDate.count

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
                    self.whoopLiveHrBpm = nil
                    self.whoopIsCharging = false
                    self.whoopBatteryPackPct = nil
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
                    if self.whoopBroadcastHrEnabled {
                        self.whoopBleReader.setBroadcastHR(enabled: true)
                    }
                    self.syncWhoopFirmwareAlarmIfConnected()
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
                if self?.whoopOffloadingHistory != active {
                    self?.whoopOffloadingHistory = active
                }
            }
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
                        continue
                    }
                    self.whoopLiveHrBpm = bpm
                    // Buffer clean RR intervals (300..2000 ms) without clobbering overnight sleeping HRV!
                    let validRr = rrMs.map(Double.init).filter { (300.0...2000.0).contains($0) }
                    if !validRr.isEmpty {
                        self.whoopPendingRrBuffer.append(contentsOf: validRr)
                        if self.whoopPendingRrBuffer.count > 120 {
                            self.whoopPendingRrBuffer.removeFirst(self.whoopPendingRrBuffer.count - 120)
                        }
                    }
                    // Fold into NON-@Published WHOOP sensor cache at most every 10s (ZERO SwiftUI redraws!)
                    let now = Date()
                    let shouldCache = self.lastWhoopHistoryCommitAt == nil || now.timeIntervalSince(self.lastWhoopHistoryCommitAt!) >= 10.0
                    if shouldCache {
                        self.lastWhoopHistoryCommitAt = now
                        let family = (self.whoopBleReader.connectedModel ?? self.preferredWhoopModel).deviceFamily
                        let tsSec = Int(ts.timeIntervalSince1970)
                        let liveStream = Streams(
                            hr: (28...235).contains(bpm) ? [HRSample(ts: tsSec, bpm: bpm)] : [],
                            rr: rrMs.filter { (300...2000).contains($0) }.map {
                                RRInterval(ts: tsSec, rrMs: $0, srcChannel: family == .whoop5 ? .whoop5Standard : .whoop4Standard)
                            }
                        )
                        _ = DualSensorFusionEngine.ingestStreamsIntoCache(
                            liveStream,
                            family: family,
                            cache: &self.whoopSensorCacheByDate,
                            isHistoricalOffload: false
                        )
                        if !self.hasImportedOrPairedRealData {
                            self.hasImportedOrPairedRealData = true
                            self.clearPreviewSeededArtifactsOnRealData()
                        }
                    }
                    // Commit liveHrBpm into `@Published realHistory` only when meaningfully changed (>= 2 bpm) AND >= 30s elapsed
                    // so connecting WHOOP NEVER triggers 1 Hz or 10 s whole-app redraw storms across all 4 tabs!
                    let hrChangedEnough = self.lastCommittedLiveHrBpm.map { abs($0 - bpm) >= 2 } ?? true
                    let timeElapsed = self.lastWhoopLiveHrRealHistoryCommitAt == nil || now.timeIntervalSince(self.lastWhoopLiveHrRealHistoryCommitAt!) >= 30.0
                    if hrChangedEnough && timeElapsed {
                        self.lastWhoopLiveHrRealHistoryCommitAt = now
                        self.lastCommittedLiveHrBpm = bpm
                        let iso = self.isoFormatter.string(from: ts)
                        var d = self.realHistory[iso] ?? RealBiometricDaySummary(dateIso: iso)
                        if d.liveHrBpm != bpm {
                            d.liveHrBpm = bpm
                            self.realHistory[iso] = d
                        }
                    }
                case .liveFrame(_, let streams):
                    if let lastHr = streams.hr.last, (28...235).contains(lastHr.bpm) {
                        self.whoopLiveHrBpm = lastHr.bpm
                    }
                    for ev in streams.events {
                        if let transition = WhoopBLEReader.interpretChargingTransition(eventKind: ev.kind) {
                            self.whoopIsCharging = transition
                            if !transition { self.whoopBatteryPackPct = nil }
                        }
                    }
                    if let battCharging = streams.battery.last?.charging {
                        self.whoopIsCharging = battCharging
                    }
                    if !streams.hr.isEmpty || !streams.rr.isEmpty {
                        // @ObservationIgnored cache update -> ZERO main-thread SwiftUI redraws!
                        let family = (self.whoopBleReader.connectedModel ?? self.preferredWhoopModel).deviceFamily
                        _ = DualSensorFusionEngine.ingestStreamsIntoCache(
                            streams,
                            family: family,
                            cache: &self.whoopSensorCacheByDate,
                            isHistoricalOffload: false
                        )
                    }
                case .historicalChunk(_, _, let endData, let streams):
                    self.ingestWhoopHistoricalChunk(streams: streams, endData: endData)
                case .historicalComplete:
                    self.whoopPacketsReceived = self.rawBlePacketCount
                    self.whoopOffloadingHistory = false
                    self.pendingWhoopFusionTask?.cancel()
                    self.pendingWhoopFusionTask = nil
                    let pending = self.pendingWhoopFusionDates
                    self.pendingWhoopFusionDates.removeAll()
                    if !self.whoopSensorCacheByDate.isEmpty {
                        _ = DualSensorFusionEngine.pruneOldCache(&self.whoopSensorCacheByDate, keepDays: 90)
                        let datesToFuse: Set<String>? = pending.isEmpty ? nil : pending
                        self.runOffMainWhoopFusionAndPersist(forDates: datesToFuse, announceCompletion: true)
                    } else {
                        self.appendBleLog("✓ Historial WHOOP al día")
                    }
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

    /// Folds decoded WHOOP 4.0 / 5.0 historical chunk into durable `whoopSensorCacheByDate`,
    /// writes ONLY the dirty `whoopcache` partition asynchronously on `persistenceQueue` (zero main-thread stall!),
    /// sends `ackHistoricalChunk(endData:)` STRICTLY AFTER the atomic disk write completes (100% safe-trim!),
    /// and coalesces heavy physiological fusion off the main thread so the UI stays 120 FPS smooth during offload!
    func ingestWhoopHistoricalChunk(streams: Streams, endData: [UInt8]) {
        guard !streams.hr.isEmpty || !streams.rr.isEmpty || !streams.skinTemp.isEmpty || !streams.gravity.isEmpty || !streams.steps.isEmpty else {
            whoopBleReader.ackHistoricalChunk(endData: endData)
            return
        }
        let family = (whoopBleReader.connectedModel ?? preferredWhoopModel).deviceFamily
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
            let label = (family == .whoop5) ? "WHOOP 5.0" : "WHOOP 4.0"
            appendBleLog("✓ Bloque \(label) guardado (\(touchedDates.count)d · \(streams.hr.count) FC · \(streams.rr.count) R-R)")
            let reader = whoopBleReader
            let ackBytes = endData
            persistWhoopCachePartitionAsync(touchedDates: touchedDates) {
                Task { @MainActor in
                    reader.ackHistoricalChunk(endData: ackBytes)
                }
            }
            scheduleCoalescedWhoopFusion()
        } else {
            whoopBleReader.ackHistoricalChunk(endData: endData)
        }
    }

    private func scheduleCoalescedWhoopFusion() {
        // Coalesce multi-chunk bursts: run off-main fusion once every 2.5s while offload streams, never per-chunk!
        guard pendingWhoopFusionTask == nil else { return }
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

    /// Runs the heavy DualSensorFusionEngine calibration & fusion completely OFF `@MainActor`,
    /// then swaps the fused `realHistory` cleanly in one single UI update!
    private func runOffMainWhoopFusionAndPersist(forDates subset: Set<String>?, announceCompletion: Bool) {
        let historySnap = realHistory
        let cacheSnap = whoopSensorCacheByDate
        let profileSnap = userProfile
        let fusionModeSnap = dualSensorFusionMode
        let hrvMethodSnap = hrvCalculationMethod
        let lightsOutSnap = notificationSettings.bedtimeLightsOutEpochByWakeDate
        let cal = Calendar.current

        Task.detached(priority: .utility) { [weak self] in
            let fusedMap = Self.computeFusedHistorySnapshot(
                baseHistory: historySnap,
                cache: cacheSnap,
                subset: subset,
                profile: profileSnap,
                fusionMode: fusionModeSnap,
                hrvMethod: hrvMethodSnap,
                lightsOutByWakeDate: lightsOutSnap,
                calendar: cal
            )
            await MainActor.run {
                guard let self else { return }
                if let fusedMap {
                    // Merge only fused days so any concurrent live edits on other keys are preserved
                    var merged = self.realHistory
                    for (iso, day) in fusedMap {
                        merged[iso] = day
                    }
                    self.realHistory = merged
                    self.recomputeMetricsForCurrentProfile()
                    self.persistState(immediate: false)
                    self.publishWidgetSnapshot(triggerReload: true, forceReload: false)
                }
                if announceCompletion {
                    self.appendBleLog("✓ Descarga histórica WHOOP completada y fusionada con Apple Watch")
                    self.presentSyncBanner(.synced("WHOOP sincronizada"), autoDismissAfter: 2.0)
                }
            }
        }
    }

    nonisolated static func computeFusedHistorySnapshot(
        baseHistory: [String: RealBiometricDaySummary],
        cache: [String: WhoopBleDailySensorCache],
        subset: Set<String>?,
        profile: UserPhysiologyProfile,
        fusionMode: DualSensorFusionMode,
        hrvMethod: HRVCalculationMethod,
        lightsOutByWakeDate: [String: TimeInterval],
        calendar cal: Calendar
    ) -> [String: RealBiometricDaySummary]? {
        let targetIsos: [String] = {
            var all = Set(cache.keys)
            for iso in cache.keys {
                if let dt = AppFormatters.parseIsoDay(iso, calendar: cal),
                   let nextDt = cal.date(byAdding: .day, value: 1, to: dt),
                   cache[iso]?.binsByMinute.keys.contains(where: { $0 >= 19 * 60 }) == true {
                    all.insert(AppFormatters.isoDayString(from: nextDt, calendar: cal))
                }
            }
            if let sub = subset {
                var expandedSub = sub
                for iso in sub {
                    if let dt = AppFormatters.parseIsoDay(iso, calendar: cal),
                       let nextDt = cal.date(byAdding: .day, value: 1, to: dt),
                       cache[iso]?.binsByMinute.keys.contains(where: { $0 >= 19 * 60 }) == true {
                        expandedSub.insert(AppFormatters.isoDayString(from: nextDt, calendar: cal))
                    }
                }
                all = all.intersection(expandedSub)
            }
            return all.sorted()
        }()
        guard !targetIsos.isEmpty else { return nil }

        let observedPeak = WhoopPhysiologyEngine.computeObservedPeakHrBpm(
            history: Array(baseHistory.values),
            profile: profile
        )
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(
            profile: profile,
            observedPeakHrBpm: observedPeak
        )
        let whoop4Anchor = DualSensorFusionEngine.computePerDeviceWhoop4SkinTempAnchor(cache: cache)
        let whoop4TempCal = WhoopPhysiologyEngine.calibrateWhoop4TempAgainstWatch(history: baseHistory, cache: cache)
        let whoopRhrBiasCal = WhoopPhysiologyEngine.calibrateWhoopRhrBiasAgainstWatch(history: baseHistory, cache: cache)

        var priorWhoopRaws: [Double] = []
        var priorRhrs: [Double] = []
        var priorLnHrvs: [Double] = []
        var priorDayHrs: [Double] = []
        let firstIso = targetIsos[0]
        for iso in baseHistory.keys.sorted() where iso < firstIso {
            if let old = baseHistory[iso] {
                if let r = old.restingHrBpm { priorRhrs.append(r) }
                if let h = old.hrvMs, h > 2.0 { priorLnHrvs.append(log(h)) }
                if let l = old.liveHrBpm, l > 35 { priorDayHrs.append(Double(l)) }
            }
            if let c = cache[iso] {
                let raws = c.sortedBins.compactMap(\.skinTempRawMedian)
                if raws.count >= 3 {
                    let s = raws.sorted()
                    priorWhoopRaws.append(Double(s[s.count / 2]))
                }
            }
        }

        var fusedDays: [String: RealBiometricDaySummary] = [:]
        fusedDays.reserveCapacity(targetIsos.count)
        for iso in targetIsos {
            let baseDay = baseHistory[iso] ?? RealBiometricDaySummary(dateIso: iso)
            let rhrHint = WhoopPhysiologyEngine.robustMedian(Array(priorRhrs.suffix(30))) ?? norms.restingHrExpected
            let lnHrvMean = WhoopPhysiologyEngine.robustMedian(Array(priorLnHrvs.suffix(30))) ?? log(max(norms.hrvExpectedMs, 15.0))
            let tempBaseRaw = WhoopPhysiologyEngine.robustMedian(Array(priorWhoopRaws.suffix(30)))
            let dayHrRef7d = WhoopPhysiologyEngine.robustMedian(Array(priorDayHrs.suffix(7)))
            let lightsOutForIso = lightsOutByWakeDate[iso].map { Date(timeIntervalSince1970: $0) }

            let fused = DualSensorFusionEngine.fuseDayWithWhoopCache(
                day: baseDay,
                cache: cache,
                fusionMode: fusionMode,
                hrvMethod: hrvMethod,
                profile: profile,
                observedPeakHrBpm: observedPeak,
                priorWhoopSkinTempRawBaseline: tempBaseRaw,
                whoop4AnchorRaw: whoop4TempCal?.anchorRaw ?? whoop4Anchor,
                restingHrHint: rhrHint,
                lnHrvBaselineMean: lnHrvMean,
                daytimeLnHrvBaselineMean: log(max(norms.hrvExpectedMs * 0.72, 12.0)),
                daytimeHrRef: dayHrRef7d,
                explicitLightsOutDate: lightsOutForIso,
                calendar: cal,
                whoop4TempSlopeCPerRaw: whoop4TempCal?.slopeCPerRaw,
                whoopRhrBiasOffsetBpm: whoopRhrBiasCal?.offsetBpm ?? 0.0
            )
            fusedDays[iso] = fused
            if let r = fused.restingHrBpm { priorRhrs.append(r) }
            if let h = fused.hrvMs, h > 2.0 { priorLnHrvs.append(log(h)) }
            if let l = fused.liveHrBpm, l > 35 { priorDayHrs.append(Double(l)) }
            if let c = cache[iso] {
                let raws = c.sortedBins.compactMap(\.skinTempRawMedian)
                if raws.count >= 3 {
                    let s = raws.sorted()
                    priorWhoopRaws.append(Double(s[s.count / 2]))
                }
            }
        }
        return fusedDays
    }

    /// Order-independent, non-destructive Dual-Sensor Fusion pass over `whoopSensorCacheByDate` -> `realHistory`.
    /// Safe to invoke synchronously (e.g. mode toggle, background flush, or tests).
    func fuseWhoopCacheIntoHistory(forDates subset: Set<String>? = nil) {
        guard let fusedDays = Self.computeFusedHistorySnapshot(
            baseHistory: realHistory,
            cache: whoopSensorCacheByDate,
            subset: subset,
            profile: userProfile,
            fusionMode: dualSensorFusionMode,
            hrvMethod: hrvCalculationMethod,
            lightsOutByWakeDate: notificationSettings.bedtimeLightsOutEpochByWakeDate,
            calendar: Calendar.current
        ) else { return }

        var updatedHistory = realHistory
        for (iso, day) in fusedDays {
            updatedHistory[iso] = day
        }
        realHistory = updatedHistory
        recomputeMetricsForCurrentProfile()
        publishWidgetSnapshot(triggerReload: true, forceReload: false)
    }

}
