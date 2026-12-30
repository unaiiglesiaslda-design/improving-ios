import Foundation
import SwiftUI

// MARK: - Amigos 2.0 Phase 1 & 2 Models (Moments, Scoring Modes, Cooperative Goals, Pulse & H2H)

enum SocialMoodTag: String, CaseIterable, Codable, Identifiable, Sendable {
    case onFire = "on_fire"
    case recovering = "recovering"
    case tired = "tired"
    case prHunting = "pr_hunting"
    case restDay = "rest_day"
    case travel = "travel"

    var id: String { rawValue }

    var emoji: String {
        switch self {
        case .onFire: return "🔥"
        case .recovering: return "🌿"
        case .tired: return "😴"
        case .prHunting: return "🎯"
        case .restDay: return "🧘"
        case .travel: return "✈️"
        }
    }

    var label: String {
        switch self {
        case .onFire: return "A tope"
        case .recovering: return "Recuperando"
        case .tired: return "Cansado"
        case .prHunting: return "A por PR"
        case .restDay: return "Descanso"
        case .travel: return "Viaje"
        }
    }

    var tintColor: Color {
        switch self {
        case .onFire: return DetailSemanticColors.strainWarm
        case .recovering: return DetailSemanticColors.recoveryGreen
        case .tired: return DetailSemanticColors.hrCoral
        case .prHunting: return AiRedesignPalette.primaryAccent
        case .restDay: return DetailSemanticColors.sleepBlue
        case .travel: return AiRedesignPalette.amberPillFg
        }
    }
}

enum SocialChallengeScoringMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case total = "total"
    case average = "average"
    case consistency = "consistency"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .total: return "Acumulado"
        case .average: return "Media justa"
        case .consistency: return "Consistencia"
        }
    }

    var shortBadge: String {
        switch self {
        case .total: return "Total 7d"
        case .average: return "Media/día"
        case .consistency: return "Días ganados"
        }
    }

    var subtitle: String {
        switch self {
        case .total: return "Suma total de puntos o pasos en 7 días."
        case .average: return "Media diaria: justo aunque faltes 1 día de sync."
        case .consistency: return "Gana 1 punto por cada día que superes el objetivo (o a tu rival)."
        }
    }

    var icon: String {
        switch self {
        case .total: return "sum"
        case .average: return "chart.line.uptrend.xyaxis"
        case .consistency: return "checkmark.seal.fill"
        }
    }
}

enum SocialChallengeDayWinner: Equatable, Sendable {
    case me
    case opponent
    case tie
    case future
    case noData
}

struct SocialChallengeDayOutcome: Equatable, Identifiable, Sendable {
    var id: String { dateIso }
    let dateIso: String
    let weekdayInitial: String
    let myValue: Double?
    let opponentValue: Double?
    let winner: SocialChallengeDayWinner
}

enum SocialCircleGoalMetric: String, CaseIterable, Codable, Identifiable, Sendable {
    case workouts = "workouts"
    case activeMinutes = "active_minutes"
    case steps = "steps"
    case strainPoints = "strain_points"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .workouts: return "Entrenos"
        case .activeMinutes: return "Min activos"
        case .steps: return "Pasos"
        case .strainPoints: return "Pts esfuerzo"
        }
    }

    var unitSuffix: String {
        switch self {
        case .workouts: return "entrenos"
        case .activeMinutes: return "min"
        case .steps: return "pasos"
        case .strainPoints: return "pts"
        }
    }

    var icon: String {
        switch self {
        case .workouts: return "figure.run"
        case .activeMinutes: return "timer"
        case .steps: return "figure.walk"
        case .strainPoints: return "flame.fill"
        }
    }

    var defaultWeeklyTarget: Double {
        switch self {
        case .workouts: return 15
        case .activeMinutes: return 600
        case .steps: return 150_000
        case .strainPoints: return 1_200
        }
    }

    var accentColor: Color {
        switch self {
        case .workouts: return DetailSemanticColors.recoveryGreen
        case .activeMinutes: return AiRedesignPalette.primaryAccent
        case .steps: return DetailSemanticColors.sleepBlue
        case .strainPoints: return DetailSemanticColors.strainWarm
        }
    }

    func formatted(_ value: Double) -> String {
        let n = Int(value.rounded())
        switch self {
        case .steps:
            if n >= 10_000 {
                return String(format: "%.1fk", locale: AppFormatters.esLocale, value / 1000.0)
            }
            return NumberFormatter.localizedString(from: NSNumber(value: n), number: .decimal)
        case .workouts, .activeMinutes, .strainPoints:
            return NumberFormatter.localizedString(from: NSNumber(value: n), number: .decimal)
        }
    }
}

struct SocialCircleGoal: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let circleId: String
    let createdBy: String
    var title: String
    var metric: String
    var targetValue: Double
    let startDateIso: String
    let endDateIso: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case circleId = "circle_id"
        case createdBy = "created_by"
        case title
        case metric
        case targetValue = "target_value"
        case startDateIso = "start_date_iso"
        case endDateIso = "end_date_iso"
        case createdAt = "created_at"
    }

    var resolvedMetric: SocialCircleGoalMetric {
        SocialCircleGoalMetric(rawValue: metric) ?? .activeMinutes
    }
}

struct SocialCircleGoalContribution: Equatable, Identifiable, Sendable {
    var id: String { profile.userId }
    let profile: SocialProfile
    let value: Double
    let shareFraction: Double
    let isCurrentUser: Bool
}

struct SocialCircleGoalProgress: Equatable, Sendable {
    let currentValue: Double
    let targetValue: Double
    let fraction: Double
    let daysRemaining: Int
    let isCompleted: Bool
    let contributions: [SocialCircleGoalContribution]
}

struct SocialHeadToHeadRecord: Equatable, Sendable {
    let wins: Int
    let draws: Int
    let losses: Int
    let completedCount: Int
}

struct SocialCirclePulseSnapshot: Equatable, Sendable {
    let avgRecoveryPct: Int?
    let avgSleepPct: Int?
    let avgStrainPct: Int?
    let trainedTodayCount: Int
    let activeMembersCount: Int
    let totalMembersCount: Int
    let sparkline7d: [Double]
    let mvpRecovery: (profile: SocialProfile, value: Int)?
    let mvpStrain: (profile: SocialProfile, value: Int)?
    let mvpSleep: (profile: SocialProfile, value: Int)?

    static func == (lhs: SocialCirclePulseSnapshot, rhs: SocialCirclePulseSnapshot) -> Bool {
        lhs.avgRecoveryPct == rhs.avgRecoveryPct
            && lhs.avgSleepPct == rhs.avgSleepPct
            && lhs.avgStrainPct == rhs.avgStrainPct
            && lhs.trainedTodayCount == rhs.trainedTodayCount
            && lhs.activeMembersCount == rhs.activeMembersCount
            && lhs.totalMembersCount == rhs.totalMembersCount
            && lhs.sparkline7d == rhs.sparkline7d
            && lhs.mvpRecovery?.profile.userId == rhs.mvpRecovery?.profile.userId
            && lhs.mvpStrain?.profile.userId == rhs.mvpStrain?.profile.userId
            && lhs.mvpSleep?.profile.userId == rhs.mvpSleep?.profile.userId
    }
}

enum SocialActivityHighlightKind: Equatable, Sendable {
    case workout(SocialWorkoutPill)
    case peakRecovery(Int)
    case lowRecoveryEmpathy(Int)
    case dailyMoment(note: String, mood: SocialMoodTag?)
}

struct SocialActivityHighlight: Equatable, Identifiable, Sendable {
    let id: String
    let profile: SocialProfile
    let dateIso: String
    let kind: SocialActivityHighlightKind
}

// MARK: - Pure Analytics & Computation Helpers on ImprovingFriendsService

extension ImprovingFriendsService {

    static let celebrationReactionEmojis: [String] = ["🔥", "💪", "👑", "⚡"]
    static let empathyReactionEmojis: [String] = ["🫶", "😴", "👏"]

    func goals(in circleId: String) -> [SocialCircleGoal] {
        circleGoals.filter { $0.circleId == circleId }
    }

    /// Returns past/completed 1v1 challenges (either explicitly `completed` or past `endDateIso`).
    func completedChallenges(asOf todayIso: String) -> [SocialChallenge] {
        challenges.filter { ch in
            ch.status == "completed" || (ch.status == "active" && ch.endDateIso < todayIso)
        }
    }

    /// Returns strictly live/pending 1v1 challenges that have not yet ended.
    func liveChallenges(asOf todayIso: String) -> [SocialChallenge] {
        challenges.filter { ch in
            (ch.status == "active" && ch.endDateIso >= todayIso)
                || (ch.status == "pending" && ch.challengerId == currentUserId)
        }
    }

    nonisolated static func trailingMetricSeries(
        for userId: String,
        metric: SocialRankingMetric,
        days: Int,
        todayIso: String,
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        calendar: Calendar = .current
    ) -> [Double?] {
        let anchor = AppFormatters.parseIsoDay(todayIso, calendar: calendar) ?? Date()
        let userMap = snapshotsByUser[userId] ?? [:]
        var out: [Double?] = []
        out.reserveCapacity(days)
        for back in stride(from: days - 1, through: 0, by: -1) {
            guard let dt = calendar.date(byAdding: .day, value: -back, to: anchor) else {
                out.append(nil)
                continue
            }
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            guard let snap = userMap[iso] else {
                out.append(nil)
                continue
            }
            let val: Double? = switch metric {
            case .strain: snap.strainPct.map(Double.init)
            case .recovery: snap.recoveryPct.map(Double.init)
            case .sleep: snap.sleepPct.map(Double.init)
            case .steps: snap.steps.map(Double.init)
            }
            out.append(val)
        }
        return out
    }

    nonisolated static func computeActiveStreakDays(
        userId: String,
        todayIso: String,
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        calendar: Calendar = .current
    ) -> Int {
        let userMap = snapshotsByUser[userId] ?? [:]
        guard !userMap.isEmpty else { return 0 }
        let anchor = AppFormatters.parseIsoDay(todayIso, calendar: calendar) ?? Date()
        var streak = 0
        for back in 0..<14 {
            guard let dt = calendar.date(byAdding: .day, value: -back, to: anchor) else { break }
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            if let snap = userMap[iso],
               snap.recoveryPct != nil || snap.sleepPct != nil || snap.strainPct != nil || !snap.workoutsSummary.isEmpty {
                streak += 1
            } else if back == 0 {
                // Allow today not yet synced without breaking yesterday's streak
                continue
            } else {
                break
            }
        }
        return streak
    }

    nonisolated static func computeHeadToHead(
        myUserId: String,
        opponentUserId: String? = nil,
        challenges: [SocialChallenge],
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        todayIso: String,
        calendar: Calendar = .current
    ) -> SocialHeadToHeadRecord {
        let finished = challenges.filter { ch in
            let isDone = (ch.status == "completed") || (ch.status == "active" && ch.endDateIso < todayIso)
            guard isDone else { return false }
            if let opp = opponentUserId {
                return (ch.challengerId == myUserId && ch.opponentId == opp)
                    || (ch.challengerId == opp && ch.opponentId == myUserId)
            }
            return ch.challengerId == myUserId || ch.opponentId == myUserId
        }
        var w = 0, d = 0, l = 0
        for ch in finished {
            let p = computeChallengeProgress(
                challenge: ch,
                myUserId: myUserId,
                snapshotsByUser: snapshotsByUser,
                todayIso: todayIso,
                calendar: calendar
            )
            if p.isTied { d += 1 }
            else if p.myWinning { w += 1 }
            else { l += 1 }
        }
        return SocialHeadToHeadRecord(wins: w, draws: d, losses: l, completedCount: finished.count)
    }

    nonisolated static func computeCirclePulse(
        members: [SocialProfile],
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        currentUserId: String?,
        focusMetric: SocialRankingMetric,
        todayIso: String,
        calendar: Calendar = .current
    ) -> SocialCirclePulseSnapshot {
        var recs: [Int] = []
        var slps: [Int] = []
        var strs: [Int] = []
        var trainedCount = 0
        var activeCount = 0

        var bestRec: (SocialProfile, Int)? = nil
        var bestStr: (SocialProfile, Int)? = nil
        var bestSlp: (SocialProfile, Int)? = nil

        for member in members {
            let isMe = (member.userId == currentUserId)
            if member.stealthMode && !isMe { continue }
            guard let snap = snapshotsByUser[member.userId]?[todayIso] else { continue }
            activeCount += 1
            if !snap.workoutsSummary.isEmpty { trainedCount += 1 }
            if let r = snap.recoveryPct {
                recs.append(r)
                if bestRec == nil || r > bestRec!.1 { bestRec = (member, r) }
            }
            if let s = snap.sleepPct {
                slps.append(s)
                if bestSlp == nil || s > bestSlp!.1 { bestSlp = (member, s) }
            }
            if let st = snap.strainPct {
                strs.append(st)
                if bestStr == nil || st > bestStr!.1 { bestStr = (member, st) }
            }
        }

        let anchor = AppFormatters.parseIsoDay(todayIso, calendar: calendar) ?? Date()
        var spark7: [Double] = []
        spark7.reserveCapacity(7)
        for back in stride(from: 6, through: 0, by: -1) {
            guard let dt = calendar.date(byAdding: .day, value: -back, to: anchor) else { continue }
            let iso = AppFormatters.isoDayString(from: dt, calendar: calendar)
            var vals: [Double] = []
            for member in members {
                if member.stealthMode && member.userId != currentUserId { continue }
                guard let snap = snapshotsByUser[member.userId]?[iso] else { continue }
                let v: Double? = switch focusMetric {
                case .strain: snap.strainPct.map(Double.init)
                case .recovery: snap.recoveryPct.map(Double.init)
                case .sleep: snap.sleepPct.map(Double.init)
                case .steps: snap.steps.map(Double.init)
                }
                if let v { vals.append(v) }
            }
            if !vals.isEmpty {
                spark7.append(vals.reduce(0.0, +) / Double(vals.count))
            }
        }

        return SocialCirclePulseSnapshot(
            avgRecoveryPct: recs.isEmpty ? nil : Int((Double(recs.reduce(0, +)) / Double(recs.count)).rounded()),
            avgSleepPct: slps.isEmpty ? nil : Int((Double(slps.reduce(0, +)) / Double(slps.count)).rounded()),
            avgStrainPct: strs.isEmpty ? nil : Int((Double(strs.reduce(0, +)) / Double(strs.count)).rounded()),
            trainedTodayCount: trainedCount,
            activeMembersCount: activeCount,
            totalMembersCount: members.count,
            sparkline7d: spark7,
            mvpRecovery: bestRec,
            mvpStrain: bestStr,
            mvpSleep: bestSlp
        )
    }

    nonisolated static func computeCircleGoalProgress(
        goal: SocialCircleGoal,
        members: [SocialProfile],
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        currentUserId: String?,
        todayIso: String,
        calendar: Calendar = .current
    ) -> SocialCircleGoalProgress {
        let startDate = AppFormatters.parseIsoDay(goal.startDateIso, calendar: calendar) ?? Date()
        let endDate = AppFormatters.parseIsoDay(goal.endDateIso, calendar: calendar) ?? startDate
        let todayDate = AppFormatters.parseIsoDay(todayIso, calendar: calendar) ?? Date()
        let metric = goal.resolvedMetric

        var dates: [String] = []
        var cur = startDate
        var guardDays = 0
        while cur <= endDate && guardDays < 31 {
            dates.append(AppFormatters.isoDayString(from: cur, calendar: calendar))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cur) else { break }
            cur = next
            guardDays += 1
        }

        var rawContribs: [(SocialProfile, Double)] = []
        var grandTotal = 0.0
        for member in members {
            let isMe = (member.userId == currentUserId)
            if member.stealthMode && !isMe { continue }
            let map = snapshotsByUser[member.userId] ?? [:]
            var memberSum = 0.0
            for iso in dates {
                guard let snap = map[iso] else { continue }
                switch metric {
                case .workouts:
                    memberSum += Double(snap.workoutsSummary.count)
                case .activeMinutes:
                    memberSum += Double(snap.workoutsSummary.reduce(0) { $0 + $1.durationMin })
                case .steps:
                    memberSum += Double(snap.steps ?? 0)
                case .strainPoints:
                    memberSum += Double(snap.strainPct ?? 0)
                }
            }
            grandTotal += memberSum
            rawContribs.append((member, memberSum))
        }

        let sortedContribs = rawContribs
            .sorted { $0.1 > $1.1 }
            .map { (prof, val) in
                SocialCircleGoalContribution(
                    profile: prof,
                    value: val,
                    shareFraction: grandTotal > 0 ? (val / grandTotal) : 0,
                    isCurrentUser: prof.userId == currentUserId
                )
            }

        let remaining = max(0, (calendar.dateComponents([.day], from: todayDate, to: endDate).day ?? 0) + 1)
        let target = max(goal.targetValue, 1.0)
        let frac = min(max(grandTotal / target, 0.0), 1.0)
        return SocialCircleGoalProgress(
            currentValue: grandTotal,
            targetValue: target,
            fraction: frac,
            daysRemaining: remaining,
            isCompleted: grandTotal >= target,
            contributions: sortedContribs
        )
    }

    nonisolated static func computeActivityHighlights(
        friends: [SocialProfile],
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        dateIso: String
    ) -> [SocialActivityHighlight] {
        var items: [SocialActivityHighlight] = []
        for friend in friends where !friend.stealthMode {
            guard let snap = snapshotsByUser[friend.userId]?[dateIso] else { continue }
            // 1. Daily Moment note (WHOOP Humans style)
            if let note = snap.dailyNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
                items.append(SocialActivityHighlight(
                    id: "moment_\(friend.userId)_\(dateIso)",
                    profile: friend,
                    dateIso: dateIso,
                    kind: .dailyMoment(note: note, mood: snap.moodTag.flatMap(SocialMoodTag.init(rawValue:)))
                ))
            }
            // 2. Top workout of the day
            if let topWk = snap.workoutsSummary.max(by: { $0.strainPct < $1.strainPct }) {
                items.append(SocialActivityHighlight(
                    id: "wk_\(friend.userId)_\(dateIso)_\(topWk.id)",
                    profile: friend,
                    dateIso: dateIso,
                    kind: .workout(topWk)
                ))
            }
            // 3. Empathetic low-recovery alert (< 34%) OR Peak recovery celebration (>= 85%)
            if let rec = snap.recoveryPct {
                if rec < 34 {
                    items.append(SocialActivityHighlight(
                        id: "empathy_\(friend.userId)_\(dateIso)",
                        profile: friend,
                        dateIso: dateIso,
                        kind: .lowRecoveryEmpathy(rec)
                    ))
                } else if rec >= 85 {
                    items.append(SocialActivityHighlight(
                        id: "peak_\(friend.userId)_\(dateIso)",
                        profile: friend,
                        dateIso: dateIso,
                        kind: .peakRecovery(rec)
                    ))
                }
            }
        }
        return Array(items.prefix(8))
    }
}
