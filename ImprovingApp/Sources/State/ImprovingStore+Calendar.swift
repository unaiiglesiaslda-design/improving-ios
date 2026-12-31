import Foundation

extension ImprovingStore {

    /// Effective privacy level sent to Coach / notifications / summaries.
    /// Automatically enforces `redactPIIFromAI`: never transmits raw titles when PII redaction is enabled.
    var effectiveCalendarPrivacyMode: CalendarPrivacyMode {
        guard calendarSyncEnabled else { return .disabled }
        if calendarPrivacyMode == .disabled { return .disabled }
        if redactPIIFromAI && calendarPrivacyMode == .fullTitles {
            return .categoriesOnly
        }
        return calendarPrivacyMode
    }

    var calendarEventKitAuthorized: Bool {
        CalendarContextService.shared.isAuthorized
    }

    var calendarEventKitDenied: Bool {
        CalendarContextService.shared.isDeniedOrRestricted
    }

    @MainActor
    func connectAppleAndGoogleCalendar() async {
        let granted = await CalendarContextService.shared.requestAccessIfNeeded()
        if granted {
            calendarSyncEnabled = true
            let cals = CalendarContextService.shared.fetchAvailableCalendars()
            availableDeviceCalendars = cals
            if selectedCalendarIds.isEmpty && !calendarSelectionExplicitlyEmpty {
                selectedCalendarIds = Set(cals.map(\.id))
            }
            CalendarContextService.shared.startObservingChanges { [weak self] in
                guard let self else { return }
                Task { await self.refreshCalendarContext(force: true) }
            }
            calendarStatusMessage = cals.isEmpty
                ? "Acceso concedido. Añade tus calendarios en Ajustes de iOS o pega un enlace .ics."
                : "Conectado a \(cals.count) calendario(s)."
            await refreshCalendarContext(force: true)
            persistState()
        } else {
            calendarStatusMessage = "Permiso de calendario denegado en iOS. Actívalo en Ajustes → Improving → Calendarios o usa un feed .ics de Google."
        }
    }

    @MainActor
    func refreshCalendarContext(force: Bool = false) async {
        guard calendarSyncEnabled else { return }
        guard !calendarRefreshing else { return }
        let now = Date()
        let throttleSec: TimeInterval = 10 * 60
        if !force && (now.timeIntervalSince1970 - calendarLastRefreshEpoch) < throttleSec && calendarContextSnapshot != nil {
            return
        }

        let privacy = effectiveCalendarPrivacyMode
        guard privacy != .disabled else {
            calendarContextSnapshot = nil
            persistState()
            return
        }

        calendarRefreshing = true
        defer { calendarRefreshing = false }

        let service = CalendarContextService.shared
        var cals: [CalendarSourceInfo] = []
        var eventKitDigests: [CalendarEventDigest] = []
        if service.isAuthorized {
            cals = service.fetchAvailableCalendars()
            availableDeviceCalendars = cals
            eventKitDigests = service.fetchEventKitDigests(
                selectedCalendarIds: selectedCalendarIds,
                privacyMode: privacy,
                daysAhead: 7,
                explicitlyEmpty: calendarSelectionExplicitlyEmpty
            )
            service.startObservingChanges { [weak self] in
                guard let self else { return }
                Task { await self.refreshCalendarContext(force: true) }
            }
        }

        let trimmedIcs = googleCalendarIcsUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        var icsDigests: [CalendarEventDigest] = []
        if !trimmedIcs.isEmpty {
            icsDigests = await service.fetchIcsDigests(urlString: trimmedIcs, privacyMode: privacy, daysAhead: 7)
        }

        // Merge & deduplicate (overlapping slot + identical start/end & matching non-empty title or identical category+duration)
        var combined = eventKitDigests
        for item in icsDigests {
            let duplicate = combined.contains { existing in
                abs(existing.startEpoch - item.startEpoch) < 120
                    && abs(existing.endEpoch - item.endEpoch) < 120
                    && {
                        if let t1 = existing.redactedTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                           let t2 = item.redactedTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !t1.isEmpty, !t2.isEmpty {
                            return t1.caseInsensitiveCompare(t2) == .orderedSame
                        }
                        // In `.categoriesOnly`, redactedTitle is nil on both sides: never treat `nil == nil` as a title match!
                        return existing.category == item.category && existing.calendarName == item.calendarName
                    }()
            }
            if !duplicate {
                combined.append(item)
            }
        }
        combined.sort { $0.startEpoch < $1.startEpoch }

        var sources: [String] = []
        let activeDeviceCalsEmpty = calendarSelectionExplicitlyEmpty && selectedCalendarIds.isEmpty
        let hasGoogleInEk = !activeDeviceCalsEmpty && cals.contains { $0.isGoogleLike && (selectedCalendarIds.isEmpty || selectedCalendarIds.contains($0.id)) }
        if !cals.isEmpty && !activeDeviceCalsEmpty {
            sources.append(hasGoogleInEk ? "Apple + Google (iOS)" : "Apple Calendar")
        }
        if !trimmedIcs.isEmpty {
            sources.append(icsDigests.isEmpty ? "Feed .ics (sin eventos)" : "Google (.ics)")
        }

        let ekCount = activeDeviceCalsEmpty ? 0 : (selectedCalendarIds.isEmpty ? cals.count : selectedCalendarIds.count)
        let activeCount = ekCount + (!trimmedIcs.isEmpty ? 1 : 0)
        let sourceLabel = sources.isEmpty ? "Sin calendarios activos" : sources.joined(separator: " + ")

        let snapshot = CalendarContextAnalyzer.buildSnapshot(
            events: combined,
            sourceLabel: sourceLabel,
            activeSourcesCount: activeCount,
            now: now
        )
        calendarContextSnapshot = snapshot
        calendarLastRefreshEpoch = now.timeIntervalSince1970

        if !combined.isEmpty {
            calendarStatusMessage = "Actualizado · \(snapshot.todayBrief.eventCount) evento(s) hoy · \(snapshot.tomorrowBrief.eventCount) mañana"
        } else if !service.isAuthorized && trimmedIcs.isEmpty {
            calendarStatusMessage = "Conecta Apple Calendar o pega la URL privada (.ics) de Google Calendar."
        } else {
            calendarStatusMessage = "Sin eventos próximos en los calendarios seleccionados."
        }

        refreshSmartNotificationSchedules()
        persistState()
    }

    @MainActor
    func toggleCalendarSelection(_ calendarId: String) {
        if selectedCalendarIds.isEmpty && !calendarSelectionExplicitlyEmpty && !availableDeviceCalendars.isEmpty {
            selectedCalendarIds = Set(availableDeviceCalendars.map(\.id))
        }
        if selectedCalendarIds.contains(calendarId) {
            selectedCalendarIds.remove(calendarId)
        } else {
            selectedCalendarIds.insert(calendarId)
        }
        calendarSelectionExplicitlyEmpty = selectedCalendarIds.isEmpty
        persistState()
        Task { await refreshCalendarContext(force: true) }
    }

    @MainActor
    func setCalendarPrivacyMode(_ mode: CalendarPrivacyMode) {
        calendarPrivacyMode = mode
        if mode == .disabled {
            calendarContextSnapshot = nil
        } else if mode == .categoriesOnly, var snap = calendarContextSnapshot {
            // Immediately strip cached raw titles even if a refresh is currently in flight!
            func redactBrief(_ brief: CalendarDayBrief) -> CalendarDayBrief {
                var b = brief
                b.topMilestoneTitle = nil
                b.events = b.events.map { ev in
                    var e = ev
                    e.redactedTitle = nil
                    return e
                }
                return b
            }
            snap.todayBrief = redactBrief(snap.todayBrief)
            snap.tomorrowBrief = redactBrief(snap.tomorrowBrief)
            snap.upcomingDays = snap.upcomingDays.map(redactBrief)
            snap.upcomingMilestones = []
            calendarContextSnapshot = snap
        }
        persistState()
        Task { await refreshCalendarContext(force: true) }
    }

    @MainActor
    func setGoogleCalendarIcsUrl(_ rawUrl: String) async {
        let cleaned = rawUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            switch AppSecurityGuard.validateExternalHTTPSURL(cleaned, allowWebcalUpgrade: true) {
            case .success(let validatedUrl):
                googleCalendarIcsUrl = validatedUrl.absoluteString
                if customPersistenceURL == nil {
                    KeychainSecretStore.saveString(googleCalendarIcsUrl, account: Self.calendarIcsKeychainAccount)
                }
                calendarSyncEnabled = true
            case .failure(let secErr):
                calendarStatusMessage = secErr.localizedDescription
                return
            }
        } else {
            googleCalendarIcsUrl = ""
            if customPersistenceURL == nil {
                KeychainSecretStore.delete(account: Self.calendarIcsKeychainAccount)
            }
        }
        persistState()
        await refreshCalendarContext(force: true)
    }

    @MainActor
    func setCalendarAllowCoachWrites(_ enabled: Bool) {
        calendarAllowCoachWrites = enabled
        persistState()
    }

    @MainActor
    func disconnectCalendarSync() {
        calendarSyncEnabled = false
        calendarContextSnapshot = nil
        calendarStatusMessage = "Sincronización de calendario desconectada."
        refreshSmartNotificationSchedules()
        persistState()
    }

    func calendarStressPeakCorrelationToday(day: RealBiometricDaySummary?) -> (peakEpoch: TimeInterval, peakStress: Int, event: CalendarEventDigest)? {
        let privacy = effectiveCalendarPrivacyMode
        guard privacy != .disabled,
              let calSnap = calendarContextSnapshot,
              let day,
              day.dateIso == calSnap.todayBrief.dateIso,
              !day.stressSamples5m.isEmpty else {
            return nil
        }
        guard let maxSample = day.stressSamples5m.max(by: { $0.value < $1.value }), maxSample.value >= 58 else {
            return nil
        }
        let peakEpoch: TimeInterval
        if let ep = maxSample.epochSec, ep > 0 {
            peakEpoch = Double(ep)
        } else {
            let dayDate = isoFormatter.date(from: day.dateIso) ?? Calendar.current.startOfDay(for: Date())
            peakEpoch = Calendar.current.startOfDay(for: dayDate).addingTimeInterval(TimeInterval(maxSample.minuteOfDay * 60)).timeIntervalSince1970
        }
        guard let matched = CalendarContextAnalyzer.correlateStressPeakWithCalendar(
            peakEpoch: peakEpoch,
            todayEvents: calSnap.todayBrief.events,
            privacyMode: privacy
        ) else {
            return nil
        }
        return (peakEpoch, Int(maxSample.value.rounded()), matched)
    }

    func upcomingEarlyWakeWarning() -> (startEpoch: TimeInterval, label: String)? {
        let privacy = effectiveCalendarPrivacyMode
        guard privacy != .disabled, let calSnap = calendarContextSnapshot else { return nil }
        guard let req = CalendarContextAnalyzer.detectEarlyTomorrowWakeRequirement(tomorrowBrief: calSnap.tomorrowBrief) else {
            return nil
        }
        let timeStr = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: req.startEpoch))
        if privacy == .fullTitles, let title = req.title, !title.isEmpty {
            return (req.startEpoch, "\(title) a las \(timeStr)")
        }
        return (req.startEpoch, "\(req.category.displayLabel) a las \(timeStr)")
    }
}
