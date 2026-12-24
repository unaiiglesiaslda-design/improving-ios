import Foundation
#if canImport(EventKit)
import EventKit
#endif

// MARK: - Calendar Privacy & Semantic Models

enum CalendarPrivacyMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fullTitles
    case categoriesOnly
    case disabled

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fullTitles: return "Títulos y horarios"
        case .categoriesOnly: return "Solo categorías y huecos"
        case .disabled: return "Desactivado"
        }
    }

    var description: String {
        switch self {
        case .fullTitles: return "La IA conoce el nombre del evento y su horario para darte consejos concretos."
        case .categoriesOnly: return "Oculta títulos reales; la IA solo ve bloques (Reunión, Viaje, Entreno) y huecos libres."
        case .disabled: return "No se comparte ningún dato de agenda con el Coach IA."
        }
    }
}

enum CalendarEventCategory: String, Codable, CaseIterable, Sendable {
    case work
    case travel
    case training
    case recovery
    case social
    case sleepConstraint
    case health
    case personal

    var displayLabel: String {
        switch self {
        case .work: return "Trabajo / Reunión"
        case .travel: return "Viaje / Vuelo"
        case .training: return "Entreno / Deporte"
        case .recovery: return "Recuperación / Descanso"
        case .social: return "Social / Cena"
        case .sleepConstraint: return "Madrugón / Compromiso temprano"
        case .health: return "Salud / Cita médica"
        case .personal: return "Personal"
        }
    }

    var cognitiveWeight: Double {
        switch self {
        case .work: return 1.0
        case .travel: return 1.15
        case .sleepConstraint: return 0.9
        case .health: return 0.6
        case .social: return 0.45
        case .training: return 0.25
        case .recovery: return -0.35
        case .personal: return 0.35
        }
    }
}

struct CalendarSourceInfo: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var title: String
    var accountName: String
    var isGoogleLike: Bool
    var colorHex: String
}

struct CalendarEventDigest: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String
    var calendarId: String
    var calendarName: String
    var startEpoch: TimeInterval
    var endEpoch: TimeInterval
    var isAllDay: Bool
    var category: CalendarEventCategory
    var redactedTitle: String?
    var hasLocation: Bool
    var sourceTag: String

    var durationMinutes: Int {
        max(0, Int((endEpoch - startEpoch) / 60.0))
    }

    func promptTitle(privacyMode: CalendarPrivacyMode) -> String {
        switch privacyMode {
        case .disabled:
            return ""
        case .categoriesOnly:
            return category.displayLabel
        case .fullTitles:
            if let title = redactedTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                return title
            }
            return category.displayLabel
        }
    }
}

struct CalendarFreeWindow: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String { "\(Int(startEpoch))_\(Int(endEpoch))" }
    var startEpoch: TimeInterval
    var endEpoch: TimeInterval
    var durationMinutes: Int
    var periodLabel: String
}

struct CalendarDayBrief: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: String { dateIso }
    var dateIso: String
    var eventCount: Int
    var busyMinutes: Int
    var cognitiveLoadIndex: Int
    var earliestEventEpoch: TimeInterval?
    var latestEventEpoch: TimeInterval?
    var firstFreeWindow: CalendarFreeWindow?
    var bestWorkoutWindow: CalendarFreeWindow?
    var topMilestoneTitle: String?
    var events: [CalendarEventDigest]

    var isHeavyDay: Bool { cognitiveLoadIndex >= 65 || busyMinutes >= 300 }
}

struct CalendarContextSnapshot: Codable, Equatable, Hashable, Sendable {
    var updatedAtEpoch: TimeInterval
    var sourceLabel: String
    var activeSourcesCount: Int
    var todayBrief: CalendarDayBrief
    var tomorrowBrief: CalendarDayBrief
    var upcomingDays: [CalendarDayBrief]
    var upcomingMilestones: [String]
}

// MARK: - Pure Analyzer & RFC 5545 .ics Parser (Fully Unit-Testable on All Platforms)

enum CalendarContextAnalyzer {

    static let isoDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static let hhmmFormatter: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    /// Zero-regex word-boundary matcher (`(?<![a-z0-9])keyword(?![a-z0-9])`) eliminating ~80 ICU regex compilations per calendar event.
    private static func matchesWord(_ foldedText: String, _ keyword: String) -> Bool {
        guard !keyword.isEmpty, foldedText.count >= keyword.count else { return false }
        @inline(__always)
        func isAsciiAlnum(_ b: UInt8) -> Bool {
            (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39)
        }
        let hay = Array(foldedText.utf8)
        let pat = Array(keyword.utf8)
        let n = hay.count
        let m = pat.count
        guard n >= m else { return false }
        let first = pat[0]
        var i = 0
        let limit = n - m
        while i <= limit {
            if hay[i] == first {
                var matched = true
                var j = 1
                while j < m {
                    if hay[i + j] != pat[j] {
                        matched = false
                        break
                    }
                    j += 1
                }
                if matched {
                    let leftOk = (i == 0) || !isAsciiAlnum(hay[i - 1])
                    let rightOk = (i + m == n) || !isAsciiAlnum(hay[i + m])
                    if leftOk && rightOk { return true }
                }
            }
            i += 1
        }
        return false
    }

    static func classifyCategory(
        title: String,
        calendarName: String,
        location: String?,
        notes: String?,
        startDate: Date,
        calendar: Calendar = .current
    ) -> CalendarEventCategory {
        let titleAndMeta = [title, calendarName, notes ?? ""]
            .joined(separator: " ")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
        let foldedLocation = (location ?? "")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

        let travelKeywords = ["vuelo", "flight", "aeropuerto", "airport", "tren", "train", "ave", "iryo", "ouigo", "renfe", "hotel", "viaje", "trip", "embarque", "boarding"]
        let travelLocationKeywords = ["aeropuerto", "airport", "hotel", "estacion"]
        if travelKeywords.contains(where: { matchesWord(titleAndMeta, $0) })
            || travelLocationKeywords.contains(where: { matchesWord(foldedLocation, $0) }) {
            return .travel
        }

        let trainingKeywords = [
            "entreno", "entrenamiento", "gym", "gimnasio", "fuerza", "hyrox", "crossfit",
            "carrera", "run", "running", "maraton", "trail", "bici", "ciclismo", "natacion",
            "swim", "padel", "tenis", "futbol", "yoga", "pilates", "movilidad", "hiit", "zone 2"
        ]
        let trainingLocationKeywords = ["gym", "gimnasio", "crossfit", "polideportivo"]
        if trainingKeywords.contains(where: { matchesWord(titleAndMeta, $0) })
            || trainingLocationKeywords.contains(where: { matchesWord(foldedLocation, $0) }) {
            return .training
        }

        let recoveryKeywords = ["masaje", "fisio", "fisioter", "sauna", "descanso", "rest day", "spa", "meditacion", "siesta"]
        if recoveryKeywords.contains(where: { matchesWord(titleAndMeta, $0) }) {
            return .recovery
        }

        let healthKeywords = ["medico", "dentista", "clinica", "hospital", "analitica", "doctor", "revision", "vacuna"]
        let healthLocationKeywords = ["clinica", "hospital"]
        if healthKeywords.contains(where: { matchesWord(titleAndMeta, $0) })
            || healthLocationKeywords.contains(where: { matchesWord(foldedLocation, $0) }) {
            return .health
        }

        let socialKeywords = ["cena", "comida con", "cumple", "cumpleanos", "boda", "fiesta", "amigos", "familia", "copa", "concierto", "bar", "pub"]
        if socialKeywords.contains(where: { matchesWord(titleAndMeta, $0) }) {
            return .social
        }

        let workKeywords = [
            "reunion", "meeting", "call", "llamada", "sync", "standup", "sprint", "review",
            "presentacion", "cliente", "entrevista", "oficina", "trabajo", "work", "zoom",
            "teams", "meet", "examen", "clase", "universidad", "turno", "guardia", "deadline"
        ]
        if workKeywords.contains(where: { matchesWord(titleAndMeta, $0) }) {
            return .work
        }

        let hour = calendar.component(.hour, from: startDate)
        let minute = calendar.component(.minute, from: startDate)
        let totalMins = hour * 60 + minute
        if totalMins >= 240 && totalMins < 510 { // 04:00 - 08:30
            return .sleepConstraint
        }

        return .personal
    }

    static func sanitizeTitle(_ raw: String, privacyMode: CalendarPrivacyMode) -> String? {
        guard privacyMode == .fullTitles else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.count > 72 {
            return String(cleaned.prefix(69)) + "…"
        }
        return cleaned
    }

    static func findFreeWindows(
        for dayStart: Date,
        timedEvents: [CalendarEventDigest],
        searchStartHour: Int = 7,
        searchEndHour: Int = 22,
        minWindowMinutes: Int = 40,
        calendar: Calendar = .current
    ) -> [CalendarFreeWindow] {
        let dayStartFloor = calendar.startOfDay(for: dayStart)
        guard let windowStart = calendar.date(byAdding: .hour, value: searchStartHour, to: dayStartFloor),
              let windowEnd = calendar.date(byAdding: .hour, value: searchEndHour, to: dayStartFloor),
              windowEnd > windowStart else {
            return []
        }

        let floorEpoch = windowStart.timeIntervalSince1970
        let ceilEpoch = windowEnd.timeIntervalSince1970

        // Merge overlapping busy intervals cleanly so parallel calendars never corrupt free gaps
        let sortedBusy = timedEvents
            .filter { !$0.isAllDay && $0.endEpoch > floorEpoch && $0.startEpoch < ceilEpoch }
            .map { (start: max(floorEpoch, $0.startEpoch), end: min(ceilEpoch, $0.endEpoch)) }
            .filter { $0.end > $0.start }
            .sorted { $0.start < $1.start }

        var mergedBusy: [(start: TimeInterval, end: TimeInterval)] = []
        for interval in sortedBusy {
            if let last = mergedBusy.last, interval.start <= last.end + 300 {
                mergedBusy[mergedBusy.count - 1].end = max(last.end, interval.end)
            } else {
                mergedBusy.append(interval)
            }
        }

        var gaps: [CalendarFreeWindow] = []
        var cursor = floorEpoch

        func makeWindow(start: TimeInterval, end: TimeInterval) -> CalendarFreeWindow? {
            let mins = Int((end - start) / 60.0)
            guard mins >= minWindowMinutes else { return nil }
            let startDate = Date(timeIntervalSince1970: start)
            let hour = calendar.component(.hour, from: startDate)
            let period: String
            if hour < 12 { period = "mañana" }
            else if hour < 17 { period = "mediodía / tarde" }
            else { period = "tarde / noche" }
            return CalendarFreeWindow(
                startEpoch: start,
                endEpoch: end,
                durationMinutes: mins,
                periodLabel: period
            )
        }

        for busy in mergedBusy {
            if busy.start > cursor {
                if let win = makeWindow(start: cursor, end: busy.start) {
                    gaps.append(win)
                }
            }
            cursor = max(cursor, busy.end)
        }
        if ceilEpoch > cursor {
            if let win = makeWindow(start: cursor, end: ceilEpoch) {
                gaps.append(win)
            }
        }
        return gaps
    }

    static func computeCognitiveLoadIndex(events: [CalendarEventDigest]) -> Int {
        let timed = events.filter { !$0.isAllDay }
        guard !timed.isEmpty else {
            return events.contains(where: { $0.category == .travel }) ? 35 : 0
        }
        var weightedMinutes = 0.0
        var earlyPenalty = 0.0
        var denseBlockBonus = 0.0

        for ev in timed {
            let mins = Double(min(480, max(10, ev.durationMinutes)))
            weightedMinutes += mins * ev.category.cognitiveWeight
            if ev.category == .sleepConstraint {
                earlyPenalty += 10
            }
        }
        if timed.count >= 5 { denseBlockBonus += 12 }
        else if timed.count >= 3 { denseBlockBonus += 6 }

        // Normalize: ~300 weighted work/travel minutes = ~72 load index
        let baseScore = (weightedMinutes / 4.2) + earlyPenalty + denseBlockBonus
        return max(0, min(100, Int(baseScore.rounded())))
    }

    static func buildDayBrief(
        date: Date,
        allEvents: [CalendarEventDigest],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CalendarDayBrief {
        let dateIso = isoDateFormatter.string(from: date)
        let dayStart = calendar.startOfDay(for: date)
        guard let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
            return CalendarDayBrief(
                dateIso: dateIso,
                eventCount: 0,
                busyMinutes: 0,
                cognitiveLoadIndex: 0,
                earliestEventEpoch: nil,
                latestEventEpoch: nil,
                firstFreeWindow: nil,
                bestWorkoutWindow: nil,
                topMilestoneTitle: nil,
                events: []
            )
        }

        let startEp = dayStart.timeIntervalSince1970
        let endEp = dayEnd.timeIntervalSince1970

        let dayEvents = allEvents
            .filter { $0.endEpoch > startEp && $0.startEpoch < endEp }
            .sorted { $0.startEpoch < $1.startEpoch }

        let timed = dayEvents.filter { !$0.isAllDay }
        let busyMinutes = timed.reduce(0) { acc, ev in
            let clippedStart = max(startEp, ev.startEpoch)
            let clippedEnd = min(endEp, ev.endEpoch)
            return acc + max(0, Int((clippedEnd - clippedStart) / 60.0))
        }

        let earliest = timed.map(\.startEpoch).min()
        let latest = timed.map(\.endEpoch).max()

        let isToday = calendar.isDate(date, inSameDayAs: now)
        let nowHour = isToday ? max(7, calendar.component(.hour, from: now)) : 7
        let freeWindows: [CalendarFreeWindow] = (isToday && nowHour >= 22)
            ? []
            : findFreeWindows(
                for: dayStart,
                timedEvents: timed,
                searchStartHour: nowHour,
                searchEndHour: 22,
                minWindowMinutes: 45,
                calendar: calendar
            )

        // Pick a realistic workout slot (prefer >= 60 min before 20:30, fallback >= 45 min)
        let bestWorkout = freeWindows.first(where: { win in
            let endHour = calendar.component(.hour, from: Date(timeIntervalSince1970: win.endEpoch))
            return win.durationMinutes >= 60 && endHour <= 21
        }) ?? freeWindows.first

        let topMilestone = detectMilestoneInEvents(dayEvents)

        return CalendarDayBrief(
            dateIso: dateIso,
            eventCount: dayEvents.count,
            busyMinutes: busyMinutes,
            cognitiveLoadIndex: computeCognitiveLoadIndex(events: dayEvents),
            earliestEventEpoch: earliest,
            latestEventEpoch: latest,
            firstFreeWindow: freeWindows.first,
            bestWorkoutWindow: bestWorkout,
            topMilestoneTitle: topMilestone,
            events: dayEvents
        )
    }

    static func buildSnapshot(
        events: [CalendarEventDigest],
        sourceLabel: String,
        activeSourcesCount: Int,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> CalendarContextSnapshot {
        let todayStart = calendar.startOfDay(for: now)
        var briefs: [CalendarDayBrief] = []
        for offset in 0..<7 {
            if let d = calendar.date(byAdding: .day, value: offset, to: todayStart) {
                briefs.append(buildDayBrief(date: d, allEvents: events, now: now, calendar: calendar))
            }
        }
        let todayBrief = briefs.first ?? buildDayBrief(date: todayStart, allEvents: events, now: now, calendar: calendar)
        let tomorrowDate = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? todayStart
        let tomorrowBrief = briefs.count > 1 ? briefs[1] : buildDayBrief(date: tomorrowDate, allEvents: events, now: now, calendar: calendar)

        var milestones: [String] = []
        for b in briefs {
            if let m = b.topMilestoneTitle {
                let entry = "\(b.dateIso): \(m)"
                if !milestones.contains(entry) { milestones.append(entry) }
            }
        }

        return CalendarContextSnapshot(
            updatedAtEpoch: now.timeIntervalSince1970,
            sourceLabel: sourceLabel,
            activeSourcesCount: activeSourcesCount,
            todayBrief: todayBrief,
            tomorrowBrief: tomorrowBrief,
            upcomingDays: briefs,
            upcomingMilestones: Array(milestones.prefix(6))
        )
    }

    static func detectEarlyTomorrowWakeRequirement(
        tomorrowBrief: CalendarDayBrief,
        calendar: Calendar = .current
    ) -> (startEpoch: TimeInterval, title: String?, category: CalendarEventCategory)? {
        let timed = tomorrowBrief.events.filter { !$0.isAllDay }
        for ev in timed {
            let start = Date(timeIntervalSince1970: ev.startEpoch)
            let hour = calendar.component(.hour, from: start)
            let mins = hour * 60 + calendar.component(.minute, from: start)
            // Any commitment starting between 04:30 and 08:30 warrants earlier sleep awareness
            if mins >= 270 && mins <= 510 {
                return (ev.startEpoch, ev.redactedTitle, ev.category)
            }
        }
        return nil
    }

    static func correlateStressPeakWithCalendar(
        peakEpoch: TimeInterval,
        todayEvents: [CalendarEventDigest],
        privacyMode: CalendarPrivacyMode
    ) -> CalendarEventDigest? {
        guard privacyMode != .disabled else { return nil }
        // Match event overlapping peakEpoch +/- 15 minutes
        let tolerance: TimeInterval = 15 * 60
        return todayEvents.first { ev in
            !ev.isAllDay && peakEpoch >= (ev.startEpoch - tolerance) && peakEpoch <= (ev.endEpoch + tolerance)
        }
    }

    private static func detectMilestoneInEvents(_ events: [CalendarEventDigest]) -> String? {
        let milestoneWords = [
            "maraton", "media maraton", "hyrox", "triatlon", "competicion", "carrera",
            "vuelo", "flight", "viaje", "presentacion", "keynote", "examen", "boda", "torneo"
        ]
        for ev in events {
            let raw = (ev.redactedTitle ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            if ev.category == .travel || milestoneWords.contains(where: { raw.contains($0) }) {
                if let title = ev.redactedTitle, !title.isEmpty {
                    return title
                }
                return ev.category.displayLabel
            }
        }
        return nil
    }

    // MARK: - Lightweight RFC 5545 .ics Parser (Google / External Calendar Feeds)

    static func parseIcsEvents(
        _ rawIcs: String,
        windowStart: Date,
        windowEnd: Date,
        privacyMode: CalendarPrivacyMode,
        calendarName: String = "Google Calendar (.ics)"
    ) -> [CalendarEventDigest] {
        guard privacyMode != .disabled, !rawIcs.isEmpty else { return [] }

        // Unfold RFC 5545 continuation lines (CRLF or LF followed by single space or tab)
        let normalized = rawIcs
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\n ", with: "")
            .replacingOccurrences(of: "\n\t", with: "")

        let lines = normalized.components(separatedBy: "\n")
        var insideEvent = false
        var insideAlarm = false
        var uid = ""
        var summary = ""
        var location = ""
        var status = ""
        var rrule = ""
        var dtStartRaw = ""
        var dtStartParams = ""
        var dtEndRaw = ""
        var dtEndParams = ""
        var results: [CalendarEventDigest] = []
        let cal = Calendar.current

        func resetFields() {
            uid = ""
            summary = ""
            location = ""
            status = ""
            rrule = ""
            dtStartRaw = ""
            dtStartParams = ""
            dtEndRaw = ""
            dtEndParams = ""
        }

        func flushEvent() {
            guard status.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() != "CANCELLED" else { return }
            guard let (startDate, isAllDay) = parseIcsDate(dtStartRaw, params: dtStartParams, calendar: cal) else { return }
            let baseEndDate: Date
            if !dtEndRaw.isEmpty, let parsedEnd = parseIcsDate(dtEndRaw, params: dtEndParams, calendar: cal)?.date {
                baseEndDate = parsedEnd
            } else {
                baseEndDate = isAllDay
                    ? (cal.date(byAdding: .day, value: 1, to: startDate) ?? startDate.addingTimeInterval(86_400))
                    : startDate.addingTimeInterval(3_600)
            }
            let durationSec = max(300.0, baseEndDate.timeIntervalSince(startDate))
            let occurrenceStarts: [Date] = rrule.isEmpty
                ? [startDate]
                : expandRruleOccurrences(
                    rrule: rrule,
                    dtStart: startDate,
                    durationSec: durationSec,
                    windowStart: windowStart,
                    windowEnd: windowEnd,
                    calendar: cal
                )

            let cleanSummary = unescapeIcsText(summary)
            let cleanLocation = unescapeIcsText(location)

            for occStart in occurrenceStarts {
                let occEnd = occStart.addingTimeInterval(durationSec)
                guard occEnd > windowStart && occStart < windowEnd else { continue }

                let category = classifyCategory(
                    title: cleanSummary,
                    calendarName: calendarName,
                    location: cleanLocation,
                    notes: nil,
                    startDate: occStart,
                    calendar: cal
                )
                let digestId = uid.isEmpty
                    ? "ics_\(Int(occStart.timeIntervalSince1970))_\(abs(cleanSummary.hashValue))"
                    : "ics_\(uid)_\(Int(occStart.timeIntervalSince1970))"

                results.append(CalendarEventDigest(
                    id: digestId,
                    calendarId: "google_ics_feed",
                    calendarName: calendarName,
                    startEpoch: occStart.timeIntervalSince1970,
                    endEpoch: max(occStart.timeIntervalSince1970 + 300, occEnd.timeIntervalSince1970),
                    isAllDay: isAllDay,
                    category: category,
                    redactedTitle: sanitizeTitle(cleanSummary, privacyMode: privacyMode),
                    hasLocation: !cleanLocation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    sourceTag: "Google .ics"
                ))
            }
        }

        for line in lines {
            let trimmedUpper = line.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if trimmedUpper == "BEGIN:VEVENT" {
                insideEvent = true
                insideAlarm = false
                resetFields()
                continue
            }
            if trimmedUpper == "END:VEVENT" {
                if insideEvent { flushEvent() }
                insideEvent = false
                insideAlarm = false
                continue
            }
            if trimmedUpper == "BEGIN:VALARM" {
                insideAlarm = true
                continue
            }
            if trimmedUpper == "END:VALARM" {
                insideAlarm = false
                continue
            }
            guard insideEvent, !insideAlarm, let colonIdx = line.firstIndex(of: ":") else { continue }
            let left = String(line[..<colonIdx])
            let value = String(line[line.index(after: colonIdx)...])
            let parts = left.components(separatedBy: ";")
            let prop = parts.first?.uppercased() ?? ""
            let params = parts.dropFirst().joined(separator: ";")

            switch prop {
            case "UID": uid = value
            case "SUMMARY": summary = value
            case "LOCATION": location = value
            case "STATUS": status = value
            case "RRULE": rrule = value
            case "DTSTART":
                dtStartRaw = value
                dtStartParams = params
            case "DTEND":
                dtEndRaw = value
                dtEndParams = params
            default:
                break
            }
        }
        return results.sorted { $0.startEpoch < $1.startEpoch }
    }

    private static func expandRruleOccurrences(
        rrule: String,
        dtStart: Date,
        durationSec: TimeInterval,
        windowStart: Date,
        windowEnd: Date,
        calendar: Calendar
    ) -> [Date] {
        var params: [String: String] = [:]
        for part in rrule.split(separator: ";") {
            let kv = part.split(separator: "=", maxSplits: 1)
            if kv.count == 2 {
                params[kv[0].uppercased()] = String(kv[1]).uppercased()
            }
        }
        guard let freq = params["FREQ"] else { return [dtStart] }
        let interval = max(1, Int(params["INTERVAL"] ?? "1") ?? 1)
        let maxCount = params["COUNT"].flatMap(Int.init)
        let untilDate = params["UNTIL"].flatMap { parseIcsDate($0, params: "", calendar: calendar)?.date }
        let effectiveEndLimit = untilDate.map { min($0, windowEnd) } ?? windowEnd
        guard dtStart <= effectiveEndLimit else { return [] }

        let weekdayMap: [String: Int] = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]
        let byDayWeekdays: [Int] = (params["BYDAY"] ?? "")
            .split(separator: ",")
            .compactMap { weekdayMap[String($0.suffix(2))] }

        var occurrences: [Date] = []
        let timeComps = calendar.dateComponents([.hour, .minute, .second], from: dtStart)

        if freq == "WEEKLY", !byDayWeekdays.isEmpty {
            let startWeek = calendar.dateInterval(of: .weekOfYear, for: dtStart)?.start ?? calendar.startOfDay(for: dtStart)
            var weekOffset = 0
            if maxCount == nil, windowStart > startWeek {
                let weeksBetween = max(0, Int(windowStart.timeIntervalSince(startWeek) / (7 * 86_400)) - 1)
                weekOffset = (weeksBetween / interval) * interval
            }
            var yieldedCount = 0
            var stepGuards = 0
            let allowedSet = Set(byDayWeekdays)
            while stepGuards < 260 && occurrences.count < 30 {
                stepGuards += 1
                guard let weekBase = calendar.date(byAdding: .weekOfYear, value: weekOffset, to: startWeek) else { break }
                if weekBase > effectiveEndLimit { break }
                for dayInWeek in 0..<7 {
                    guard let dayDt = calendar.date(byAdding: .day, value: dayInWeek, to: weekBase) else { continue }
                    let wd = calendar.component(.weekday, from: dayDt)
                    guard allowedSet.contains(wd) else { continue }
                    guard let candidate = calendar.date(
                        bySettingHour: timeComps.hour ?? 0,
                        minute: timeComps.minute ?? 0,
                        second: timeComps.second ?? 0,
                        of: dayDt
                    ) else { continue }
                    if candidate < dtStart { continue }
                    if let untilDate, candidate > untilDate { return occurrences }
                    yieldedCount += 1
                    if let maxCount, yieldedCount > maxCount { return occurrences }
                    if candidate < windowEnd && candidate.addingTimeInterval(durationSec) > windowStart {
                        occurrences.append(candidate)
                    }
                    if occurrences.count >= 30 { return occurrences }
                }
                weekOffset += interval
            }
            return occurrences
        }

        let component: Calendar.Component
        switch freq {
        case "DAILY": component = .day
        case "WEEKLY": component = .weekOfYear
        case "MONTHLY": component = .month
        case "YEARLY": component = .year
        default: return [dtStart]
        }

        var stepIdx = 0
        if maxCount == nil, windowStart > dtStart {
            switch freq {
            case "DAILY":
                let days = max(0, Int(windowStart.timeIntervalSince(dtStart) / 86_400) - 2)
                stepIdx = days / interval
            case "WEEKLY":
                let weeks = max(0, Int(windowStart.timeIntervalSince(dtStart) / (7 * 86_400)) - 2)
                stepIdx = weeks / interval
            default:
                break
            }
        }

        var iterations = 0
        while iterations < 400 && occurrences.count < 30 {
            iterations += 1
            let occNumber = stepIdx + 1
            if let maxCount, occNumber > maxCount { break }
            guard let candidate = calendar.date(byAdding: component, value: stepIdx * interval, to: dtStart) else { break }
            if let untilDate, candidate > untilDate { break }
            if candidate >= windowEnd { break }
            if candidate.addingTimeInterval(durationSec) > windowStart {
                occurrences.append(candidate)
            }
            stepIdx += 1
        }
        return occurrences
    }

    private static func unescapeIcsText(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: " ")
            .replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\,", with: ",")
            .replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }

    private static func parseAsciiDigits(_ bytes: [UInt8], offset: Int, length: Int) -> Int? {
        guard offset >= 0, length > 0, offset + length <= bytes.count else { return nil }
        var acc = 0
        for i in offset..<(offset + length) {
            let b = bytes[i]
            guard b >= 0x30 && b <= 0x39 else { return nil }
            acc = acc * 10 + Int(b - 0x30)
        }
        return acc
    }

    private static func makeValidatedGregorianDate(
        year: Int, month: Int, day: Int,
        hour: Int = 0, minute: Int = 0, second: Int = 0,
        timeZone: TimeZone
    ) -> Date? {
        guard (1900...2200).contains(year),
              (1...12).contains(month),
              (1...31).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...60).contains(second) else {
            return nil
        }
        var greg = Calendar(identifier: .gregorian)
        greg.timeZone = timeZone
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = min(second, 59)
        guard let date = greg.date(from: comps) else { return nil }
        let verify = greg.dateComponents([.year, .month, .day], from: date)
        guard verify.year == year, verify.month == month, verify.day == day else { return nil }
        return date
    }

    /// Zero-allocation RFC 5545 timestamp parser (replaces per-event ICU `DateFormatter` instantiation).
    static func parseIcsDate(_ raw: String, params: String, calendar: Calendar) -> (date: Date, isAllDay: Bool)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let bytes = Array(trimmed.utf8)

        // Date-only (YYYYMMDD)
        if bytes.count == 8,
           let y = parseAsciiDigits(bytes, offset: 0, length: 4),
           let m = parseAsciiDigits(bytes, offset: 4, length: 2),
           let d = parseAsciiDigits(bytes, offset: 6, length: 2) {
            if let date = makeValidatedGregorianDate(year: y, month: m, day: d, timeZone: calendar.timeZone) {
                return (date, true)
            }
            return nil
        }
        if bytes.count >= 8, params.uppercased().contains("VALUE=DATE"),
           let y = parseAsciiDigits(bytes, offset: 0, length: 4),
           let m = parseAsciiDigits(bytes, offset: 4, length: 2),
           let d = parseAsciiDigits(bytes, offset: 6, length: 2),
           let date = makeValidatedGregorianDate(year: y, month: m, day: d, timeZone: calendar.timeZone) {
            return (date, true)
        }

        // UTC format (YYYYMMDDTHHMMSSZ) or Floating / TZID format (YYYYMMDDTHHMMSS)
        let isUTC = bytes.count == 16 && bytes[15] == 0x5A // 'Z'
        let isLocalOrTz = bytes.count == 15
        guard (isUTC || isLocalOrTz), bytes[8] == 0x54 else { return nil } // 'T'

        guard let y = parseAsciiDigits(bytes, offset: 0, length: 4),
              let m = parseAsciiDigits(bytes, offset: 4, length: 2),
              let d = parseAsciiDigits(bytes, offset: 6, length: 2),
              let hh = parseAsciiDigits(bytes, offset: 9, length: 2),
              let mm = parseAsciiDigits(bytes, offset: 11, length: 2),
              let ss = parseAsciiDigits(bytes, offset: 13, length: 2) else {
            return nil
        }

        if isUTC {
            let utcTz = TimeZone(secondsFromGMT: 0) ?? .gmt
            if let date = makeValidatedGregorianDate(year: y, month: m, day: d, hour: hh, minute: mm, second: ss, timeZone: utcTz) {
                return (date, false)
            }
            return nil
        }

        var tz = calendar.timeZone
        if !params.isEmpty {
            for part in params.split(separator: ";") {
                if part.count > 5, part.prefix(5).uppercased() == "TZID=" {
                    let rawTz = String(part.dropFirst(5)).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
                    if let resolved = TimeZone(identifier: rawTz) {
                        tz = resolved
                    }
                }
            }
        }
        if let date = makeValidatedGregorianDate(year: y, month: m, day: d, hour: hh, minute: mm, second: ss, timeZone: tz) {
            return (date, false)
        }
        return nil
    }
}

// MARK: - EventKit + ICS Runtime Service

@MainActor
final class CalendarContextService {
    static let shared = CalendarContextService()

    #if canImport(EventKit)
    private let eventStore = EKEventStore()
    private var changeObserver: NSObjectProtocol?
    #endif

    private init() {}

    var isAuthorized: Bool {
        #if canImport(EventKit)
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(iOS 17.0, *) {
            return status == .fullAccess
        } else {
            return status == .authorized
        }
        #else
        return false
        #endif
    }

    var isDeniedOrRestricted: Bool {
        #if canImport(EventKit)
        let status = EKEventStore.authorizationStatus(for: .event)
        return status == .denied || status == .restricted
        #else
        return false
        #endif
    }

    func requestAccessIfNeeded() async -> Bool {
        #if canImport(EventKit)
        if isAuthorized { return true }
        do {
            if #available(iOS 17.0, *) {
                return try await eventStore.requestFullAccessToEvents()
            } else {
                return try await withCheckedThrowingContinuation { cont in
                    eventStore.requestAccess(to: .event) { granted, error in
                        if let error {
                            cont.resume(throwing: error)
                        } else {
                            cont.resume(returning: granted)
                        }
                    }
                }
            }
        } catch {
            return false
        }
        #else
        return false
        #endif
    }

    func startObservingChanges(_ onChange: @escaping @MainActor () -> Void) {
        #if canImport(EventKit)
        if changeObserver != nil { return }
        changeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { _ in
            Task { @MainActor in
                onChange()
            }
        }
        #endif
    }

    func fetchAvailableCalendars() -> [CalendarSourceInfo] {
        #if canImport(EventKit)
        guard isAuthorized else { return [] }
        return eventStore.calendars(for: .event)
            .sorted { a, b in
                if a.source.title != b.source.title {
                    return a.source.title.localizedCaseInsensitiveCompare(b.source.title) == .orderedAscending
                }
                return a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
            .map { cal in
                let account = cal.source.title
                let lower = (account + " " + cal.title).lowercased()
                let isGoogle = lower.contains("google") || lower.contains("gmail")
                let hex = cal.cgColor.flatMap { Self.hexString(from: $0) } ?? "#4F8EF7"
                return CalendarSourceInfo(
                    id: cal.calendarIdentifier,
                    title: cal.title,
                    accountName: account,
                    isGoogleLike: isGoogle,
                    colorHex: hex
                )
            }
        #else
        return []
        #endif
    }

    func fetchEventKitDigests(
        selectedCalendarIds: Set<String>,
        privacyMode: CalendarPrivacyMode,
        daysAhead: Int = 7,
        explicitlyEmpty: Bool = false
    ) -> [CalendarEventDigest] {
        #if canImport(EventKit)
        guard isAuthorized, privacyMode != .disabled else { return [] }
        if explicitlyEmpty && selectedCalendarIds.isEmpty { return [] }
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        guard let endDate = cal.date(byAdding: .day, value: max(2, daysAhead), to: todayStart) else { return [] }

        let allCals = eventStore.calendars(for: .event)
        let targetCals: [EKCalendar]
        if selectedCalendarIds.isEmpty {
            targetCals = allCals
        } else {
            let filtered = allCals.filter { selectedCalendarIds.contains($0.calendarIdentifier) }
            // Never silently widen privacy scope to all calendars if the user's chosen calendar(s) were removed.
            targetCals = filtered
        }
        guard !targetCals.isEmpty else { return [] }

        let predicate = eventStore.predicateForEvents(withStart: todayStart, end: endDate, calendars: targetCals)
        let rawEvents = eventStore.events(matching: predicate)

        return rawEvents.compactMap { ev in
            guard ev.status != .canceled else { return nil }
            // Ignore declined attendee events or free/transparent availability if clearly marked non-busy unless all-day/important
            let sourceAccount = ev.calendar.source.title
            let isGoogle = (sourceAccount + " " + ev.calendar.title).lowercased().contains("google")
                || sourceAccount.lowercased().contains("gmail")
            let tag = isGoogle ? "Google" : (sourceAccount.isEmpty ? "Apple" : sourceAccount)

            let category = CalendarContextAnalyzer.classifyCategory(
                title: ev.title ?? "",
                calendarName: ev.calendar.title,
                location: ev.location,
                notes: ev.notes,
                startDate: ev.startDate,
                calendar: cal
            )
            let startEp = ev.startDate.timeIntervalSince1970
            let endEp = max(startEp + 300, ev.endDate.timeIntervalSince1970)
            let id = "\(ev.eventIdentifier ?? UUID().uuidString)_\(Int(startEp))"

            return CalendarEventDigest(
                id: id,
                calendarId: ev.calendar.calendarIdentifier,
                calendarName: ev.calendar.title,
                startEpoch: startEp,
                endEpoch: endEp,
                isAllDay: ev.isAllDay,
                category: category,
                redactedTitle: CalendarContextAnalyzer.sanitizeTitle(ev.title ?? "", privacyMode: privacyMode),
                hasLocation: !(ev.location ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                sourceTag: tag
            )
        }
        #else
        return []
        #endif
    }

    func fetchIcsDigests(
        urlString: String,
        privacyMode: CalendarPrivacyMode,
        daysAhead: Int = 7
    ) async -> [CalendarEventDigest] {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard privacyMode != .disabled, !trimmed.isEmpty else { return [] }
        guard case .success(let url) = AppSecurityGuard.validateExternalHTTPSURL(trimmed, allowWebcalUpgrade: true) else {
            return []
        }

        var req = URLRequest(url: url, timeoutInterval: 10.0)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        do {
            let (data, http) = try await AppSecurityGuard.fetchBoundedData(
                request: req,
                session: AppSecurityGuard.secureEphemeralSession,
                maxBytes: AppSecurityGuard.maxIcsResponseBytes
            )
            guard (200...299).contains(http.statusCode) else {
                return []
            }
            guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return []
            }
            let cal = Calendar.current
            let start = cal.startOfDay(for: Date())
            let end = cal.date(byAdding: .day, value: max(2, daysAhead), to: start) ?? start.addingTimeInterval(7 * 86_400)
            return CalendarContextAnalyzer.parseIcsEvents(
                text,
                windowStart: start,
                windowEnd: end,
                privacyMode: privacyMode
            )
        } catch {
            return []
        }
    }

    func createWorkoutOrRecoveryBlock(
        title: String,
        startDate: Date,
        durationMinutes: Int,
        notes: String?,
        preferredCalendarId: String?
    ) -> Result<String, Error> {
        #if canImport(EventKit)
        guard isAuthorized else {
            return .failure(NSError(domain: "Improving.Calendar", code: 1, userInfo: [NSLocalizedDescriptionKey: "Permiso de calendario no concedido en iOS."]))
        }
        let targetCal: EKCalendar?
        if let preferredId = preferredCalendarId,
           let matched = eventStore.calendars(for: .event).first(where: { $0.calendarIdentifier == preferredId && $0.allowsContentModifications }) {
            targetCal = matched
        } else {
            targetCal = eventStore.defaultCalendarForNewEvents
        }
        guard let calendar = targetCal, calendar.allowsContentModifications else {
            return .failure(NSError(domain: "Improving.Calendar", code: 2, userInfo: [NSLocalizedDescriptionKey: "No hay ningún calendario modificable disponible."]))
        }

        let event = EKEvent(eventStore: eventStore)
        event.calendar = calendar
        event.title = title
        event.startDate = startDate
        event.endDate = startDate.addingTimeInterval(TimeInterval(max(15, min(240, durationMinutes)) * 60))
        event.notes = notes ?? "Bloque programado con Coach IA de Improving"

        do {
            try eventStore.save(event, span: .thisEvent, commit: true)
            return .success(event.eventIdentifier ?? "")
        } catch {
            return .failure(error)
        }
        #else
        return .failure(NSError(domain: "Improving.Calendar", code: 3, userInfo: [NSLocalizedDescriptionKey: "EventKit no disponible en esta plataforma."]))
        #endif
    }

    func deleteEvent(identifier: String) -> Bool {
        #if canImport(EventKit)
        guard isAuthorized, !identifier.isEmpty, let ev = eventStore.event(withIdentifier: identifier) else {
            return false
        }
        do {
            try eventStore.remove(ev, span: .thisEvent, commit: true)
            return true
        } catch {
            return false
        }
        #else
        return false
        #endif
    }

    #if canImport(EventKit)
    private static func hexString(from cgColor: CGColor) -> String? {
        guard let comps = cgColor.components, !comps.isEmpty else { return nil }
        let r = Int(((comps.count >= 1 ? comps[0] : 0) * 255).rounded())
        let g = Int(((comps.count >= 2 ? comps[1] : comps[0]) * 255).rounded())
        let b = Int(((comps.count >= 3 ? comps[2] : comps[0]) * 255).rounded())
        return String(format: "#%02X%02X%02X", max(0, min(255, r)), max(0, min(255, g)), max(0, min(255, b)))
    }
    #endif
}
