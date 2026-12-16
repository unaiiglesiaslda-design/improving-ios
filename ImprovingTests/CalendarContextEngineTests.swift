import XCTest
import Foundation
@testable import Improving

final class CalendarContextEngineTests: XCTestCase {

    private var utcCalendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        return cal
    }

    func testCategoryClassificationSpanishAndEarlyHours() {
        let cal = utcCalendar
        let noon = Date(timeIntervalSince1970: 1_760_011_200) // 12:00 UTC
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Vuelo MAD-BCN IB302", calendarName: "Trabajo", location: "T4", notes: nil, startDate: noon, calendar: cal),
            .travel
        )
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Sesión Hyrox Fuerza", calendarName: "Deporte", location: nil, notes: nil, startDate: noon, calendar: cal),
            .training
        )
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Sprint Review con cliente", calendarName: "Google", location: "Zoom", notes: nil, startDate: noon, calendar: cal),
            .work
        )
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Fisioterapia descarga", calendarName: "Salud", location: nil, notes: nil, startDate: noon, calendar: cal),
            .recovery
        )

        var comps = cal.dateComponents([.year, .month, .day], from: noon)
        comps.hour = 6
        comps.minute = 30
        let earlyMorning = cal.date(from: comps)!
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(title: "Salida temprana", calendarName: "Personal", location: nil, notes: nil, startDate: earlyMorning, calendar: cal),
            .sleepConstraint
        )
    }

    func testFreeWindowsMergeOverlappingMeetingsCleanly() {
        let cal = utcCalendar
        let dayStart = cal.startOfDay(for: Date(timeIntervalSince1970: 1_760_000_000))
        let h: (Int) -> TimeInterval = { hour in
            dayStart.addingTimeInterval(TimeInterval(hour * 3600)).timeIntervalSince1970
        }

        let overlapping: [CalendarEventDigest] = [
            CalendarEventDigest(id: "1", calendarId: "a", calendarName: "Trabajo", startEpoch: h(9), endEpoch: h(11), isAllDay: false, category: .work, redactedTitle: "Sync A", hasLocation: false, sourceTag: "Google"),
            CalendarEventDigest(id: "2", calendarId: "b", calendarName: "Personal", startEpoch: h(10), endEpoch: h(12), isAllDay: false, category: .work, redactedTitle: "Sync B", hasLocation: false, sourceTag: "Apple"),
            CalendarEventDigest(id: "3", calendarId: "a", calendarName: "Trabajo", startEpoch: h(14), endEpoch: h(18), isAllDay: false, category: .work, redactedTitle: "Bloque tarde", hasLocation: false, sourceTag: "Google")
        ]

        let gaps = CalendarContextAnalyzer.findFreeWindows(
            for: dayStart,
            timedEvents: overlapping,
            searchStartHour: 7,
            searchEndHour: 22,
            minWindowMinutes: 60,
            calendar: cal
        )
        // Expected windows: 07:00-09:00 (120m), 12:00-14:00 (120m), 18:00-22:00 (240m)
        XCTAssertEqual(gaps.count, 3)
        XCTAssertEqual(gaps[0].durationMinutes, 120)
        XCTAssertEqual(gaps[1].durationMinutes, 120)
        XCTAssertEqual(gaps[2].durationMinutes, 240)
    }

    func testEarlyWakeRequirementAndStressPeakCorrelation() {
        let cal = utcCalendar
        let dayStart = cal.startOfDay(for: Date(timeIntervalSince1970: 1_760_000_000))
        let earlyEv = CalendarEventDigest(
            id: "early",
            calendarId: "c1",
            calendarName: "Trabajo",
            startEpoch: dayStart.addingTimeInterval(6.5 * 3600).timeIntervalSince1970,
            endEpoch: dayStart.addingTimeInterval(8 * 3600).timeIntervalSince1970,
            isAllDay: false,
            category: .travel,
            redactedTitle: "Vuelo a Bilbao",
            hasLocation: true,
            sourceTag: "Google"
        )
        let brief = CalendarContextAnalyzer.buildDayBrief(date: dayStart, allEvents: [earlyEv], now: dayStart, calendar: cal)
        let req = CalendarContextAnalyzer.detectEarlyTomorrowWakeRequirement(tomorrowBrief: brief, calendar: cal)
        XCTAssertNotNil(req)
        XCTAssertEqual(req?.title, "Vuelo a Bilbao")

        let match = CalendarContextAnalyzer.correlateStressPeakWithCalendar(
            peakEpoch: dayStart.addingTimeInterval(7 * 3600).timeIntervalSince1970,
            todayEvents: [earlyEv],
            privacyMode: .categoriesOnly
        )
        XCTAssertEqual(match?.id, "early")
        XCTAssertEqual(match?.promptTitle(privacyMode: .categoriesOnly), CalendarEventCategory.travel.displayLabel)

        let noMatch = CalendarContextAnalyzer.correlateStressPeakWithCalendar(
            peakEpoch: dayStart.addingTimeInterval(15 * 3600).timeIntervalSince1970,
            todayEvents: [earlyEv],
            privacyMode: .fullTitles
        )
        XCTAssertNil(noMatch)
    }

    func testParseIcsEventsHandlesFoldedLinesEscapingAndPrivacy() {
        let ics = """
        BEGIN:VCALENDAR\r
        VERSION:2.0\r
        BEGIN:VEVENT\r
        UID:evt-101\r
        DTSTART:20261210T090000Z\r
        DTEND:20261210T103000Z\r
        SUMMARY:Reunión trimestral\\, equipo\r
         producto\r
        LOCATION:Sala 2\r
        END:VEVENT\r
        BEGIN:VEVENT\r
        UID:evt-102\r
        DTSTART;VALUE=DATE:20261211\r
        SUMMARY:Viaje a Madrid\r
        END:VEVENT\r
        END:VCALENDAR\r
        """

        let isoFmt = ISO8601DateFormatter()
        let start = isoFmt.date(from: "2026-12-10T00:00:00Z")!
        let end = isoFmt.date(from: "2026-12-13T00:00:00Z")!

        let full = CalendarContextAnalyzer.parseIcsEvents(ics, windowStart: start, windowEnd: end, privacyMode: .fullTitles)
        XCTAssertEqual(full.count, 2)
        XCTAssertEqual(full[0].redactedTitle, "Reunión trimestral, equipo producto")
        XCTAssertEqual(full[0].category, .work)
        XCTAssertTrue(full[1].isAllDay)
        XCTAssertEqual(full[1].category, .travel)

        let redacted = CalendarContextAnalyzer.parseIcsEvents(ics, windowStart: start, windowEnd: end, privacyMode: .categoriesOnly)
        XCTAssertEqual(redacted.count, 2)
        XCTAssertNil(redacted[0].redactedTitle)
    }

    func testBedtimeScheduleInjectsEarlyTomorrowNoteOnlyTonight() {
        let cal = utcCalendar
        let comps = DateComponents(year: 2026, month: 12, day: 9, hour: 18, minute: 0)
        let now = cal.date(from: comps)!
        let plan = LocalNotificationManager.computeSleepNotificationPlan(
            wakeHour: 7,
            wakeMinute: 0,
            sleepNeedMinutes: 480,
            leadMinutes: 45
        )
        let entries = LocalNotificationManager.buildRollingBedtimeSchedule(
            now: now,
            calendar: cal,
            plan: plan,
            sleepDebtMinutes: 25,
            strainPercent: 60,
            hasStrainData: true,
            userName: "Aitor",
            daysAhead: 2,
            earlyTomorrowCalendarNote: "Vuelo a las 06:30"
        )
        XCTAssertEqual(entries.count, 3)
        XCTAssertTrue(entries[0].isPersonalizedTonight)
        XCTAssertTrue(entries[0].body.contains("Vuelo a las 06:30"))
        XCTAssertFalse(entries[1].isPersonalizedTonight)
        XCTAssertFalse(entries[1].body.contains("Vuelo a las 06:30"))
    }

    @MainActor
    func testStoreEnforcesPIIRedactionOverrideAndSQLitePersistenceRoundTrip() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("cal_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let snapUrl = tmpDir.appendingPathComponent("improving.json")

        let store = ImprovingStore(persistenceURL: snapUrl)
        store.calendarSyncEnabled = true
        store.calendarPrivacyMode = .fullTitles
        store.selectedCalendarIds = ["cal-work", "cal-google"]
        store.googleCalendarIcsUrl = "https://calendar.google.com/calendar/ical/demo/basic.ics"
        store.calendarAllowCoachWrites = true
        store.redactPIIFromAI = true

        XCTAssertEqual(store.effectiveCalendarPrivacyMode, .categoriesOnly)
        store.redactPIIFromAI = false
        XCTAssertEqual(store.effectiveCalendarPrivacyMode, .fullTitles)

        let now = Date()
        let ev = CalendarEventDigest(
            id: "ev-roundtrip",
            calendarId: "cal-work",
            calendarName: "Google Trabajo",
            startEpoch: now.timeIntervalSince1970 + 3600,
            endEpoch: now.timeIntervalSince1970 + 7200,
            isAllDay: false,
            category: .work,
            redactedTitle: "Comité producto",
            hasLocation: false,
            sourceTag: "Google"
        )
        store.calendarContextSnapshot = CalendarContextAnalyzer.buildSnapshot(
            events: [ev],
            sourceLabel: "Apple + Google (iOS)",
            activeSourcesCount: 2,
            now: now
        )

        let jsonCtx = store.buildBiometricContextJson()
        XCTAssertTrue(jsonCtx.json.contains("agenda_y_calendario"))
        XCTAssertTrue(jsonCtx.json.contains("Comité producto"))

        store.flushPersistenceNow()
        let expectation = expectation(description: "wait persistence")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.35) { expectation.fulfill() }
        wait(for: [expectation], timeout: 2.0)

        let reloaded = ImprovingStore(persistenceURL: snapUrl)
        XCTAssertTrue(reloaded.calendarSyncEnabled)
        XCTAssertEqual(reloaded.calendarPrivacyMode, .fullTitles)
        XCTAssertEqual(reloaded.selectedCalendarIds, ["cal-work", "cal-google"])
        XCTAssertTrue(reloaded.calendarAllowCoachWrites)
        XCTAssertEqual(reloaded.calendarContextSnapshot?.todayBrief.events.first?.id, "ev-roundtrip")
    }

    func testAddressFalsePositivesValarmCancelledAndRruleIcs() throws {
        // 1. Spanish street/country substrings ("Avenida", "Calle", "España") must NOT misclassify events
        let midday = Date(timeIntervalSince1970: 1_765_022_400) // ~12:00
        XCTAssertEqual(
            CalendarContextAnalyzer.classifyCategory(
                title: "Almuerzo tranquilo",
                calendarName: "Personal",
                location: "Avenida de España 14, Calle Mayor",
                notes: nil,
                startDate: midday
            ),
            .personal
        )

        // 2. VALARM SUMMARY must NOT clobber VEVENT SUMMARY, CANCELLED skipped, RRULE DAILY expanded
        let start = Date(timeIntervalSince1970: 1_765_065_600) // 2025-12-07 00:00 UTC approx
        let end = start.addingTimeInterval(4 * 86_400)
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd"
        f.timeZone = TimeZone(secondsFromGMT: 0)
        let day0 = f.string(from: start)
        let ics = """
        BEGIN:VCALENDAR
        VERSION:2.0
        BEGIN:VEVENT
        UID:daily-workout
        SUMMARY:Gimnasio fuerza
        DTSTART:\(day0)T180000Z
        DTEND:\(day0)T190000Z
        RRULE:FREQ=DAILY;COUNT=3
        BEGIN:VALARM
        TRIGGER:-PT15M
        ACTION:DISPLAY
        SUMMARY:Recordatorio alarma
        END:VALARM
        END:VEVENT
        BEGIN:VEVENT
        UID:cancelled-flight
        SUMMARY:Vuelo cancelado
        STATUS:CANCELLED
        DTSTART:\(day0)T090000Z
        DTEND:\(day0)T110000Z
        END:VEVENT
        END:VCALENDAR
        """
        let parsed = CalendarContextAnalyzer.parseIcsEvents(
            ics,
            windowStart: start.addingTimeInterval(-3600),
            windowEnd: end,
            privacyMode: .fullTitles
        )
        XCTAssertEqual(parsed.count, 3, "RRULE DAILY;COUNT=3 should expand to 3 occurrences and skip CANCELLED event")
        XCTAssertTrue(parsed.allSatisfy { $0.redactedTitle == "Gimnasio fuerza" }, "VALARM SUMMARY must never overwrite VEVENT SUMMARY")
        XCTAssertEqual(parsed.first?.category, .training)

        // 3. explicitlyEmpty = true must return [] even if device calendars exist
        let digests = CalendarContextService.shared.fetchEventKitDigests(
            selectedCalendarIds: [],
            privacyMode: .fullTitles,
            daysAhead: 7,
            explicitlyEmpty: true
        )
        XCTAssertTrue(digests.isEmpty)
    }
}
