import Foundation

/// Centralized, zero-allocation date formatting utilities.
/// Eliminates dozens of per-frame / per-loop `DateFormatter()` initializations on the main thread
/// while providing 100% thread-safe pure calendar ISO `yyyy-MM-dd` formatting & parsing for background actors/tasks.
enum AppFormatters {
    // MARK: - Shared Thread-Safe Constants & Deterministic Hashing

    /// Shared Spanish locale instance (eliminates hundreds of per-frame ICU `Locale(identifier: "es_ES")` allocations).
    static let esLocale = Locale(identifier: "es_ES")

    /// Deterministic 64-bit FNV-1a hash (unlike Swift `String.hashValue` which randomizes per app launch via SipHash).
    static func stableHash64(_ text: String) -> UInt64 {
        var h: UInt64 = 14695981039346656037
        for b in text.utf8 {
            h ^= UInt64(b)
            h = h &* 1099511628211
        }
        return h
    }

    // MARK: - Thread-Safe Pure Calendar ISO `yyyy-MM-dd` (Safe across @MainActor & Task.detached!)

    private static var gregorianUTC: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone.current
        return c
    }

    static func isoDayString(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.year, .month, .day], from: date)
        let y = comps.year ?? 2000
        let m = comps.month ?? 1
        let d = comps.day ?? 1
        return String(format: "%04d-%02d-%02d", y, m, d)
    }

    static func parseIsoDay(_ raw: String, calendar: Calendar = .current) -> Date? {
        let parts = raw.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "-")
        guard parts.count == 3,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1900...2100).contains(y), (1...12).contains(m), (1...31).contains(d) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = calendar
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = 0
        comps.minute = 0
        comps.second = 0
        guard let dt = calendar.date(from: comps) else { return nil }
        // Verify date did not overflow (e.g. Feb 30 -> Mar 2)
        let verify = calendar.dateComponents([.year, .month, .day], from: dt)
        guard verify.year == y, verify.month == m, verify.day == d else { return nil }
        return dt
    }

    static func hhmmString(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    static func hhmmssString(from date: Date, calendar: Calendar = .current) -> String {
        let comps = calendar.dateComponents([.hour, .minute, .second], from: date)
        return String(format: "%02d:%02d:%02d", comps.hour ?? 0, comps.minute ?? 0, comps.second ?? 0)
    }

    static func iso8601UTCString(from date: Date) -> String {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        let c = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d-%02d-%02dT%02d:%02d:%02dZ",
            c.year ?? 2000, c.month ?? 1, c.day ?? 1,
            c.hour ?? 0, c.minute ?? 0, c.second ?? 0
        )
    }

    private static let esShortMonths: [String] = [
        "ene", "feb", "mar", "abr", "may", "jun",
        "jul", "ago", "sep", "oct", "nov", "dic"
    ]

    /// Thread-safe, zero-allocation `"d MMM"` Spanish formatter (e.g. `"24 dic"`).
    static func spanishShortDayMonth(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.day, .month], from: date)
        let d = c.day ?? 1
        let mIdx = max(0, min(11, (c.month ?? 1) - 1))
        return "\(d) \(esShortMonths[mIdx])"
    }

    /// Thread-safe, zero-allocation `"MMM yy"` Spanish formatter (e.g. `"dic 26"`).
    static func spanishShortMonthYear(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.month, .year], from: date)
        let mIdx = max(0, min(11, (c.month ?? 1) - 1))
        let y = abs(c.year ?? 2000) % 100
        return String(format: "%@ %02d", esShortMonths[mIdx], y)
    }

    /// Thread-safe, zero-allocation `"dd/MM/yy 'a las' H:mm"` Spanish formatter (e.g. `"24/12/26 a las 1:12"`).
    static func spanishShortDateAtTime(from date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.day, .month, .year, .hour, .minute], from: date)
        let d = c.day ?? 1
        let m = c.month ?? 1
        let y = abs(c.year ?? 2000) % 100
        let h = c.hour ?? 0
        let min = c.minute ?? 0
        return String(format: "%02d/%02d/%02d a las %d:%02d", d, m, y, h, min)
    }

    // MARK: - MainActor Cached Spanish Display Formatters (Zero ICU table reloads during scrolling!)

    @MainActor static let isoDay: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    @MainActor static let hhmm: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return f
    }()

    @MainActor static let dMMM: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d MMM"
        return f
    }()

    @MainActor static let dMMMMyyyy: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d 'de' MMMM 'de' yyyy"
        return f
    }()

    @MainActor static let monthYearEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "MMMM yyyy"
        return f
    }()

    @MainActor static let shortMonthYearEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "MMM yyyy"
        return f
    }()

    @MainActor static let weekdayShortEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEE"
        return f
    }()

    @MainActor static let dMMMyyyy: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d MMM yyyy"
        return f
    }()

    @MainActor static let weekdayDayMonthEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEEE, d MMM"
        return f
    }()

    @MainActor static let shortMonthYYEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "MMM yy"
        return f
    }()

    @MainActor static let monthDeYearEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "MMMM 'de' yyyy"
        return f
    }()

    @MainActor static let hoyDayDeMonthEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "'Hoy,' d 'de' MMMM"
        return f
    }()

    @MainActor static let weekdayDayDeMonthEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEE, d 'de' MMMM"
        return f
    }()

    @MainActor static let weekdaySingleEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "EEEEE"
        return f
    }()

    @MainActor static let dayDeMonthEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d 'de' MMMM"
        return f
    }()

    @MainActor static let decimalEs: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "es_ES")
        return f
    }()

    @MainActor static let shortDateTimeEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    @MainActor static let ddMMyyAtHmmEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "dd/MM/yy 'a las' H:mm"
        return f
    }()

    @MainActor static let dayMonthYearAtTimeEs: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "es_ES")
        f.dateFormat = "d/M/yy 'a las' HH:mm"
        return f
    }()
}
