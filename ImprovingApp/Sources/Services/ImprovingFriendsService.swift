import CryptoKit
import Foundation
import Observation
import Security
import SwiftUI

// MARK: - Supabase Friends Models (v1.17.0)

struct SocialAuthSession: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var userId: String
    var email: String
    var expiresAtEpoch: Double

    var isExpiredOrNearExpiry: Bool {
        Date().timeIntervalSince1970 >= (expiresAtEpoch - 90.0)
    }
}

struct SocialProfile: Codable, Equatable, Identifiable, Sendable {
    var id: String { userId }
    let userId: String
    var friendCode: String
    var displayName: String
    var avatarEmoji: String
    var avatarColorHex: String
    var wearableBadge: String
    var stealthMode: Bool
    var shareRecovery: Bool
    var shareSleep: Bool
    var shareStrain: Bool
    var shareEnergy: Bool
    var shareSteps: Bool
    var shareWorkouts: Bool
    var shareAdvancedVitals: Bool
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case friendCode = "friend_code"
        case displayName = "display_name"
        case avatarEmoji = "avatar_emoji"
        case avatarColorHex = "avatar_color_hex"
        case wearableBadge = "wearable_badge"
        case stealthMode = "stealth_mode"
        case shareRecovery = "share_recovery"
        case shareSleep = "share_sleep"
        case shareStrain = "share_strain"
        case shareEnergy = "share_energy"
        case shareSteps = "share_steps"
        case shareWorkouts = "share_workouts"
        case shareAdvancedVitals = "share_advanced_vitals"
        case updatedAt = "updated_at"
    }
}

struct SocialWorkoutPill: Codable, Equatable, Identifiable, Sendable {
    var id: String { "\(title)_\(durationMin)_\(strainPct)_\(kcal)" }
    let title: String
    let durationMin: Int
    let strainPct: Int
    let kcal: Int

    enum CodingKeys: String, CodingKey {
        case title
        case durationMin = "duration_min"
        case strainPct = "strain_pct"
        case kcal
    }
}

struct SocialDailySnapshot: Codable, Equatable, Identifiable, Sendable {
    var id: String { "\(userId)_\(dateIso)" }
    let userId: String
    let dateIso: String
    let recoveryPct: Int?
    let sleepPct: Int?
    let sleepMinutes: Int?
    let strainPct: Int?
    let strain21: Double?
    let energyPct: Int?
    let steps: Int?
    let hrvMs: Double?
    let rhrBpm: Double?
    let workoutsSummary: [SocialWorkoutPill]
    let wearableLabel: String?
    var dailyNote: String?
    var moodTag: String?
    let updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case userId = "user_id"
        case dateIso = "date_iso"
        case recoveryPct = "recovery_pct"
        case sleepPct = "sleep_pct"
        case sleepMinutes = "sleep_minutes"
        case strainPct = "strain_pct"
        case strain21 = "strain_21"
        case energyPct = "energy_pct"
        case steps
        case hrvMs = "hrv_ms"
        case rhrBpm = "rhr_bpm"
        case workoutsSummary = "workouts_summary"
        case wearableLabel = "wearable_label"
        case dailyNote = "daily_note"
        case moodTag = "mood_tag"
        case updatedAt = "updated_at"
    }

    init(
        userId: String,
        dateIso: String,
        recoveryPct: Int? = nil,
        sleepPct: Int? = nil,
        sleepMinutes: Int? = nil,
        strainPct: Int? = nil,
        strain21: Double? = nil,
        energyPct: Int? = nil,
        steps: Int? = nil,
        hrvMs: Double? = nil,
        rhrBpm: Double? = nil,
        workoutsSummary: [SocialWorkoutPill] = [],
        wearableLabel: String? = nil,
        dailyNote: String? = nil,
        moodTag: String? = nil,
        updatedAt: String? = nil
    ) {
        self.userId = userId
        self.dateIso = dateIso
        self.recoveryPct = recoveryPct
        self.sleepPct = sleepPct
        self.sleepMinutes = sleepMinutes
        self.strainPct = strainPct
        self.strain21 = strain21
        self.energyPct = energyPct
        self.steps = steps
        self.hrvMs = hrvMs
        self.rhrBpm = rhrBpm
        self.workoutsSummary = workoutsSummary
        self.wearableLabel = wearableLabel
        self.dailyNote = dailyNote
        self.moodTag = moodTag
        self.updatedAt = updatedAt
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(userId, forKey: .userId)
        try c.encode(dateIso, forKey: .dateIso)
        // Explicitly encode `nil` as JSON `null` so turning OFF a privacy toggle immediately clears
        // previously uploaded columns on PostgREST `resolution=merge-duplicates` upsert!
        try c.encode(recoveryPct, forKey: .recoveryPct)
        try c.encode(sleepPct, forKey: .sleepPct)
        try c.encode(sleepMinutes, forKey: .sleepMinutes)
        try c.encode(strainPct, forKey: .strainPct)
        try c.encode(strain21, forKey: .strain21)
        try c.encode(energyPct, forKey: .energyPct)
        try c.encode(steps, forKey: .steps)
        try c.encode(hrvMs, forKey: .hrvMs)
        try c.encode(rhrBpm, forKey: .rhrBpm)
        try c.encode(workoutsSummary, forKey: .workoutsSummary)
        try c.encode(wearableLabel, forKey: .wearableLabel)
        try c.encode(dailyNote, forKey: .dailyNote)
        try c.encode(moodTag, forKey: .moodTag)
        if let updatedAt {
            try c.encode(updatedAt, forKey: .updatedAt)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userId = try c.decode(String.self, forKey: .userId)
        dateIso = try c.decode(String.self, forKey: .dateIso)
        recoveryPct = try c.decodeIfPresent(Int.self, forKey: .recoveryPct)
        sleepPct = try c.decodeIfPresent(Int.self, forKey: .sleepPct)
        sleepMinutes = try c.decodeIfPresent(Int.self, forKey: .sleepMinutes)
        strainPct = try c.decodeIfPresent(Int.self, forKey: .strainPct)
        strain21 = try c.decodeIfPresent(Double.self, forKey: .strain21)
        energyPct = try c.decodeIfPresent(Int.self, forKey: .energyPct)
        steps = try c.decodeIfPresent(Int.self, forKey: .steps)
        hrvMs = try c.decodeIfPresent(Double.self, forKey: .hrvMs)
        rhrBpm = try c.decodeIfPresent(Double.self, forKey: .rhrBpm)
        workoutsSummary = (try? c.decodeIfPresent([SocialWorkoutPill].self, forKey: .workoutsSummary)) ?? []
        wearableLabel = try c.decodeIfPresent(String.self, forKey: .wearableLabel)
        dailyNote = try c.decodeIfPresent(String.self, forKey: .dailyNote)
        moodTag = try c.decodeIfPresent(String.self, forKey: .moodTag)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }
}

struct SocialFriendship: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let requesterId: String
    let addresseeId: String
    var status: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case requesterId = "requester_id"
        case addresseeId = "addressee_id"
        case status
        case createdAt = "created_at"
    }
}

struct SocialCircle: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let ownerId: String
    var name: String
    var iconEmoji: String
    let inviteCode: String
    var focusMetric: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case ownerId = "owner_id"
        case name
        case iconEmoji = "icon_emoji"
        case inviteCode = "invite_code"
        case focusMetric = "focus_metric"
        case createdAt = "created_at"
    }
}

struct SocialCircleMember: Codable, Equatable, Sendable {
    let circleId: String
    let userId: String
    let role: String
    let joinedAt: String?

    enum CodingKeys: String, CodingKey {
        case circleId = "circle_id"
        case userId = "user_id"
        case role
        case joinedAt = "joined_at"
    }
}

struct SocialReaction: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let senderId: String
    let targetUserId: String
    let dateIso: String
    var emoji: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case senderId = "sender_id"
        case targetUserId = "target_user_id"
        case dateIso = "date_iso"
        case emoji
        case createdAt = "created_at"
    }
}

struct SocialChallenge: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let challengerId: String
    let opponentId: String
    let metric: String
    let startDateIso: String
    let endDateIso: String
    var status: String
    let createdAt: String?
    var scoringMode: String

    enum CodingKeys: String, CodingKey {
        case id
        case challengerId = "challenger_id"
        case opponentId = "opponent_id"
        case metric
        case startDateIso = "start_date_iso"
        case endDateIso = "end_date_iso"
        case status
        case createdAt = "created_at"
        case scoringMode = "scoring_mode"
    }

    init(
        id: String,
        challengerId: String,
        opponentId: String,
        metric: String,
        startDateIso: String,
        endDateIso: String,
        status: String,
        createdAt: String? = nil,
        scoringMode: String = "total"
    ) {
        self.id = id
        self.challengerId = challengerId
        self.opponentId = opponentId
        self.metric = metric
        self.startDateIso = startDateIso
        self.endDateIso = endDateIso
        self.status = status
        self.createdAt = createdAt
        self.scoringMode = scoringMode
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        challengerId = try c.decode(String.self, forKey: .challengerId)
        opponentId = try c.decode(String.self, forKey: .opponentId)
        metric = try c.decode(String.self, forKey: .metric)
        startDateIso = try c.decode(String.self, forKey: .startDateIso)
        endDateIso = try c.decode(String.self, forKey: .endDateIso)
        status = try c.decode(String.self, forKey: .status)
        createdAt = try c.decodeIfPresent(String.self, forKey: .createdAt)
        scoringMode = (try? c.decodeIfPresent(String.self, forKey: .scoringMode)) ?? "total"
    }

    var resolvedScoringMode: SocialChallengeScoringMode {
        SocialChallengeScoringMode(rawValue: scoringMode) ?? .total
    }
}

enum SocialTimeframe: String, CaseIterable, Identifiable, Sendable {
    case today = "Hoy"
    case week7d = "7 días"
    case month30d = "30 días"
    var id: String { rawValue }
    var daysCount: Int {
        switch self {
        case .today: return 1
        case .week7d: return 7
        case .month30d: return 30
        }
    }
}

enum SocialRankingMetric: String, CaseIterable, Identifiable, Sendable {
    case strain = "strain"
    case recovery = "recovery"
    case sleep = "sleep"
    case steps = "steps"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .strain: return "Esfuerzo"
        case .recovery: return "Recuperación"
        case .sleep: return "Sueño"
        case .steps: return "Pasos"
        }
    }

    var icon: String {
        switch self {
        case .strain: return "flame.fill"
        case .recovery: return "bolt.heart.fill"
        case .sleep: return "moon.stars.fill"
        case .steps: return "figure.walk"
        }
    }

    var accentHex: UInt64 {
        switch self {
        case .strain: return 0xFF8A3D
        case .recovery: return 0x10B981
        case .sleep: return 0x7A90EE
        case .steps: return 0x26B4F6
        }
    }

    func formattedValue(_ v: Double, isTotal: Bool = false) -> String {
        switch self {
        case .strain, .recovery, .sleep:
            return "\(Int(v.rounded()))%"
        case .steps:
            let n = Int(v.rounded())
            if n >= 10_000 {
                return String(format: "%.1fk", locale: Locale(identifier: "es_ES"), Double(n) / 1000.0)
            }
            return NumberFormatter.localizedString(from: NSNumber(value: n), number: .decimal)
        }
    }
}

struct SocialLeaderboardEntry: Equatable, Identifiable, Sendable {
    var id: String { profile.userId }
    let rank: Int
    let profile: SocialProfile
    let scoreValue: Double
    let daysWithData: Int
    let isCurrentUser: Bool
    let isStealthHidden: Bool
}

struct SocialChallengeProgress: Equatable, Sendable {
    let myTotal: Double
    let opponentTotal: Double
    let daysElapsed: Int
    let daysTotal: Int
    let myWinning: Bool
    let isTied: Bool
    var scoringMode: SocialChallengeScoringMode = .total
    var myDaysWon: Int = 0
    var opponentDaysWon: Int = 0
    var dailyBreakdown: [SocialChallengeDayOutcome] = []
}

struct PendingFriendRequestItem: Equatable, Identifiable, Sendable {
    var id: String { friendship.id }
    let friendship: SocialFriendship
    let otherProfile: SocialProfile?
}

struct PasswordStrengthEvaluation: Equatable, Sendable {
    let score: Int // 0...4
    let label: String
    let isValidForSignup: Bool
    let hasMinLength: Bool
    let hasLetter: Bool
    let hasDigitOrSymbol: Bool
    let hasMixedCase: Bool
    let isCommonWeak: Bool
    let hintText: String
}

struct SocialMfaFactor: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let friendlyName: String?
    let factorType: String
    let status: String
    let createdAt: String?

    var isVerified: Bool { status == "verified" }

    enum CodingKeys: String, CodingKey {
        case id
        case friendlyName = "friendly_name"
        case factorType = "factor_type"
        case status
        case createdAt = "created_at"
    }
}

struct SocialMfaEnrollment: Equatable, Identifiable, Sendable {
    let id: String
    let secret: String
    let uri: String
    let friendlyName: String
}

struct SocialBlockRecord: Codable, Equatable, Sendable {
    let blockedId: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case blockedId = "blocked_id"
        case createdAt = "created_at"
    }
}

enum SocialReportReason: String, CaseIterable, Identifiable, Sendable {
    case harassment = "harassment"
    case inappropriate = "inappropriate"
    case spam = "spam"
    case impersonation = "impersonation"
    case other = "other"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .harassment: return "Acoso o trato abusivo"
        case .inappropriate: return "Contenido inapropiado u ofensivo"
        case .spam: return "Spam o publicidad"
        case .impersonation: return "Suplantación de identidad"
        case .other: return "Otro motivo"
        }
    }

    var subtitle: String {
        switch self {
        case .harassment: return "Mensajes, notas o conductas intimidatorias"
        case .inappropriate: return "Lenguaje ofensivo, odio o contenido inadecuado"
        case .spam: return "Invitaciones molestas o contenido repetitivo"
        case .impersonation: return "Finge ser otra persona"
        case .other: return "Describe brevemente lo ocurrido"
        }
    }
}

// MARK: - Pure Native Swift Supabase Client & Social Engine (Zero External Dependencies)

@MainActor
@Observable
final class ImprovingFriendsService {
    // Public Supabase project coordinates (Publishable key only — strictly enforced by Postgres RLS!)
    static let supabaseBaseURL = URL(string: "https://hkmybsgqleedrzgupkiv.supabase.co")!
    static let supabasePublishableKey = "sb_publishable_fukWPtol6s-o5Y9B0HQI_w_0thBbDVr"
    static let authRedirectURL = "improving://auth-callback"

    private static let sessionKeychainAccount = "supabase_friends_session_v1"
    private static let pendingEmailDefaultsKey = "improving_friends_pending_email_v1"
    private static let pendingNameDefaultsKey = "improving_friends_pending_name_v1"
    private static let pendingAuthStateDefaultsKey = "improving_friends_pending_auth_state_v1"
    private static let pendingRecoveryEmailDefaultsKey = "improving_friends_pending_recovery_email_v1"
    private static let pendingRecoveryExpiresDefaultsKey = "improving_friends_pending_recovery_exp_v1"
    private nonisolated static let allowedCallbackVerifyTypes: Set<String> = ["signup", "recovery", "email"]

    static let allowedReactionEmojis: [String] = ["🔥", "💪", "👑", "⚡", "🫶", "😴", "👏"]
    static let avatarEmojiOptions: [String] = ["🏃", "🏋️", "⚽️", "🚴", "🏊", "🥊", "🧘", "⚡️", "🦁", "🐺", "🦅", "🔥"]
    static let avatarColorOptions: [String] = ["10B981", "3B82F6", "8B5CF6", "F59E0B", "EC4899", "06B6D4", "EF4444", "6366F1"]

    static func avatarColor(fromHex hexString: String) -> Color {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "# "))
        if let value = UInt64(cleaned, radix: 16) {
            return Color(hex: value)
        }
        return BevelColors.emeraldEnd
    }

    // Observable UI state (only read by AmigosScreen -> zero cross-tab overhead!)
    var session: SocialAuthSession? = nil
    var myProfile: SocialProfile? = nil
    var profilesById: [String: SocialProfile] = [:]
    var friendships: [SocialFriendship] = []
    var circles: [SocialCircle] = []
    var circleMembers: [SocialCircleMember] = []
    var circleGoals: [SocialCircleGoal] = []
    var snapshotsByUser: [String: [String: SocialDailySnapshot]] = [:] // userId -> dateIso -> snapshot
    var reactionsToday: [SocialReaction] = []
    var challenges: [SocialChallenge] = []
    var blockedUserIds: Set<String> = []

    var isLoading: Bool = false
    var isAuthBusy: Bool = false
    var isMfaBusy: Bool = false
    var statusBanner: String? = nil
    var errorMessage: String? = nil
    var pendingConfirmationEmail: String? = nil
    var pendingDisplayName: String? = nil
    var pendingRecoveryEmail: String? = nil
    var lastSyncedAt: Date? = nil

    // Deep-link recovery state (from tapping "Reset password" in default Supabase email -> improving://auth-callback)
    var showLinkPasswordResetFlow: Bool = false
    @ObservationIgnored private var pendingLinkRecoveryToken: String? = nil
    @ObservationIgnored private var pendingLinkRecoveryRefreshToken: String? = nil
    @ObservationIgnored private var pendingAuthCallbackState: String? = nil

    // 2FA / MFA (TOTP) & assurance level state
    var mfaFactors: [SocialMfaFactor] = []
    var pendingMfaEnrollment: SocialMfaEnrollment? = nil
    var requiresMfaVerification: Bool = false
    var mfaChallengeFactorId: String? = nil
    @ObservationIgnored private var pendingMfaDisplayName: String? = nil

    @ObservationIgnored private var lastAutoBioUploadAt: Date? = nil
    @ObservationIgnored private let urlSession: URLSession
    @ObservationIgnored private let useKeychain: Bool

    init(useKeychain: Bool = true) {
        self.useKeychain = useKeychain
        self.urlSession = AppSecurityGuard.makeSecureEphemeralSession(
            timeout: 15,
            resourceTimeout: 25,
            validateRedirects: true
        )

        if useKeychain {
            self.session = Self.loadSessionFromKeychain()
            self.pendingConfirmationEmail = UserDefaults.standard.string(forKey: Self.pendingEmailDefaultsKey)
            self.pendingDisplayName = UserDefaults.standard.string(forKey: Self.pendingNameDefaultsKey)
            self.pendingAuthCallbackState = UserDefaults.standard.string(forKey: Self.pendingAuthStateDefaultsKey)
            let recExp = UserDefaults.standard.double(forKey: Self.pendingRecoveryExpiresDefaultsKey)
            if recExp > Date().timeIntervalSince1970 {
                self.pendingRecoveryEmail = UserDefaults.standard.string(forKey: Self.pendingRecoveryEmailDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pendingRecoveryEmailDefaultsKey)
                UserDefaults.standard.removeObject(forKey: Self.pendingRecoveryExpiresDefaultsKey)
            }
        }
    }

    var isSignedIn: Bool { session != nil }
    var isFullyAuthenticated: Bool { session != nil && !requiresMfaVerification }
    var currentUserId: String? { session?.userId }
    var currentAal: String { session.map { Self.extractJwtAal(from: $0.accessToken) } ?? "aal1" }
    var verifiedTotpFactors: [SocialMfaFactor] { mfaFactors.filter { $0.factorType == "totp" && $0.isVerified } }
    var isMfaEnabled: Bool { !verifiedTotpFactors.isEmpty }

    var acceptedFriends: [SocialProfile] {
        guard let me = currentUserId else { return [] }
        let ids: [String] = friendships.compactMap { f in
            guard f.status == "accepted" else { return nil }
            let other = (f.requesterId == me) ? f.addresseeId : f.requesterId
            return blockedUserIds.contains(other) ? nil : other
        }
        return ids.compactMap { profilesById[$0] }.sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    var incomingFriendRequests: [PendingFriendRequestItem] {
        guard let me = currentUserId else { return [] }
        return friendships
            .filter { $0.status == "pending" && $0.addresseeId == me && !blockedUserIds.contains($0.requesterId) }
            .map { PendingFriendRequestItem(friendship: $0, otherProfile: profilesById[$0.requesterId]) }
    }

    var outgoingFriendRequests: [PendingFriendRequestItem] {
        guard let me = currentUserId else { return [] }
        return friendships
            .filter { $0.status == "pending" && $0.requesterId == me && !blockedUserIds.contains($0.addresseeId) }
            .map { PendingFriendRequestItem(friendship: $0, otherProfile: profilesById[$0.addresseeId]) }
    }

    var pendingIncomingChallenges: [SocialChallenge] {
        guard let me = currentUserId else { return [] }
        return challenges.filter { $0.status == "pending" && $0.opponentId == me && !blockedUserIds.contains($0.challengerId) }
    }

    var activeChallenges: [SocialChallenge] {
        challenges.filter {
            !blockedUserIds.contains($0.challengerId)
                && !blockedUserIds.contains($0.opponentId)
                && ($0.status == "active" || ($0.status == "pending" && $0.challengerId == currentUserId))
        }
    }

    var totalPendingActionCount: Int {
        incomingFriendRequests.count + pendingIncomingChallenges.count
    }

    func friendshipId(with friendUserId: String) -> String? {
        guard let me = currentUserId else { return nil }
        return friendships.first {
            ($0.requesterId == me && $0.addresseeId == friendUserId)
                || ($0.requesterId == friendUserId && $0.addresseeId == me)
        }?.id
    }

    func members(in circleId: String) -> [SocialProfile] {
        let memberIds = circleMembers
            .filter { $0.circleId == circleId && !blockedUserIds.contains($0.userId) }
            .map(\.userId)
        return memberIds.compactMap { profilesById[$0] }
    }

    func snapshot(for userId: String, dateIso: String) -> SocialDailySnapshot? {
        guard !blockedUserIds.contains(userId) else { return nil }
        return snapshotsByUser[userId]?[dateIso]
    }

    func reactions(for targetUserId: String, dateIso: String) -> [SocialReaction] {
        reactionsToday.filter { $0.targetUserId == targetUserId && $0.dateIso == dateIso && !blockedUserIds.contains($0.senderId) }
    }

    func myReactionEmoji(to targetUserId: String, dateIso: String) -> String? {
        guard let me = currentUserId else { return nil }
        return reactionsToday.first { $0.senderId == me && $0.targetUserId == targetUserId && $0.dateIso == dateIso }?.emoji
    }

    // MARK: - Keychain Persistence

    private static func loadSessionFromKeychain() -> SocialAuthSession? {
        guard let raw = KeychainSecretStore.loadString(account: sessionKeychainAccount),
              let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(SocialAuthSession.self, from: data)
    }

    private func persistSession(_ newSession: SocialAuthSession?) {
        self.session = newSession
        guard useKeychain else { return }
        if let s = newSession, let data = try? JSONEncoder().encode(s), let str = String(data: data, encoding: .utf8) {
            KeychainSecretStore.saveString(str, account: Self.sessionKeychainAccount)
        } else {
            KeychainSecretStore.delete(account: Self.sessionKeychainAccount)
        }
    }

    func clearPendingConfirmation() {
        setPendingConfirmation(email: nil, displayName: nil)
    }

    private func setPendingConfirmation(email: String?, displayName: String?) {
        pendingConfirmationEmail = email
        pendingDisplayName = displayName
        guard useKeychain else { return }
        if let email {
            UserDefaults.standard.set(email, forKey: Self.pendingEmailDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.pendingEmailDefaultsKey)
        }
            if let displayName {
                UserDefaults.standard.set(displayName, forKey: Self.pendingNameDefaultsKey)
            } else {
                UserDefaults.standard.removeObject(forKey: Self.pendingNameDefaultsKey)
            }
        }

    private func setPendingRecoveryEmail(_ email: String?) {
        pendingRecoveryEmail = email
        guard useKeychain else { return }
        if let email, !email.isEmpty {
            UserDefaults.standard.set(email, forKey: Self.pendingRecoveryEmailDefaultsKey)
            // 30-minute TTL so legitimate password recovery survives iOS background kill without leaving stale state
            UserDefaults.standard.set(Date().timeIntervalSince1970 + 1800, forKey: Self.pendingRecoveryExpiresDefaultsKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.pendingRecoveryEmailDefaultsKey)
            UserDefaults.standard.removeObject(forKey: Self.pendingRecoveryExpiresDefaultsKey)
        }
    }

    // MARK: - Code Generation & Pure Computation Helpers (Unit-Testable)

    nonisolated static func generateShortCode(prefix: String, length: Int = 5) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        var rng = SystemRandomNumberGenerator()
        let chars = (0..<length).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &rng)] }
        return "\(prefix)-\(String(chars))"
    }

    /// Filters a day's biometric summary strictly through the user's privacy toggles before any network upload.
    /// Returns `nil` when `profile.stealthMode == true` (zero network transmission in Stealth Mode!).
    nonisolated static func buildPrivacyFilteredSnapshot(
        userId: String,
        dateIso: String,
        summary: RealBiometricDaySummary,
        profile: SocialProfile,
        wearableLabel: String
    ) -> SocialDailySnapshot? {
        guard !profile.stealthMode else { return nil }
        let rec: Int? = profile.shareRecovery ? summary.recoveryPct.map { min(max($0, 0), 100) } : nil
        let slpPct: Int? = profile.shareSleep ? summary.sleepPct.map { min(max($0, 0), 100) } : nil
        let slpMin: Int? = profile.shareSleep ? summary.asleepMinutes.map { min(max($0, 0), 1440) } : nil
        let strPct: Int? = profile.shareStrain ? summary.strainPct.map { min(max($0, 0), 150) } : nil
        let str21: Double? = profile.shareStrain ? summary.strain21.map { min(max(($0 * 10.0).rounded() / 10.0, 0.0), 21.0) } : nil
        let engPct: Int? = profile.shareEnergy ? summary.energyBankPercent.map { min(max($0, 0), 100) } : nil
        let stp: Int? = profile.shareSteps ? summary.stepsCount.map { min(max($0, 0), 250_000) } : nil
        let hrv: Double? = profile.shareAdvancedVitals ? summary.hrvMs.flatMap { (5.0...300.0).contains($0) ? (($0 * 10.0).rounded() / 10.0) : nil } : nil
        let rhr: Double? = profile.shareAdvancedVitals ? summary.restingHrBpm.flatMap { (25.0...140.0).contains($0) ? (($0 * 10.0).rounded() / 10.0) : nil } : nil
        let wks: [SocialWorkoutPill] = profile.shareWorkouts
            ? summary.workouts.prefix(8).map { wk in
                SocialWorkoutPill(
                    title: String(wk.title.prefix(36)),
                    durationMin: max(wk.durationMin, 1),
                    strainPct: min(max(wk.strainPct, 0), 150),
                    kcal: max(wk.kcal, 0)
                )
            }
            : []

        let hasAny = rec != nil || slpPct != nil || strPct != nil || engPct != nil || stp != nil || !wks.isEmpty || hrv != nil || rhr != nil
        guard hasAny else { return nil }

        return SocialDailySnapshot(
            userId: userId,
            dateIso: dateIso,
            recoveryPct: rec,
            sleepPct: slpPct,
            sleepMinutes: slpMin,
            strainPct: strPct,
            strain21: str21,
            energyPct: engPct,
            steps: stp,
            hrvMs: hrv,
            rhrBpm: rhr,
            workoutsSummary: wks,
            wearableLabel: String(wearableLabel.prefix(32)),
            updatedAt: nil
        )
    }

    nonisolated static func computeLeaderboard(
        profiles: [SocialProfile],
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        currentUserId: String?,
        metric: SocialRankingMetric,
        timeframe: SocialTimeframe,
        dateIsos: [String]
    ) -> [SocialLeaderboardEntry] {
        var rawEntries: [(profile: SocialProfile, value: Double, days: Int, hidden: Bool)] = []
        for p in profiles {
            let isMe = (p.userId == currentUserId)
            if p.stealthMode && !isMe {
                rawEntries.append((p, -1.0, 0, true))
                continue
            }
            let userMap = snapshotsByUser[p.userId] ?? [:]
            var vals: [Double] = []
            for iso in dateIsos {
                guard let snap = userMap[iso] else { continue }
                let v: Double? = switch metric {
                case .strain: snap.strainPct.map(Double.init)
                case .recovery: snap.recoveryPct.map(Double.init)
                case .sleep: snap.sleepPct.map(Double.init)
                case .steps: snap.steps.map(Double.init)
                }
                if let v { vals.append(v) }
            }
            let score: Double = {
                guard !vals.isEmpty else { return -1.0 }
                if metric == .steps && timeframe != .today {
                    return vals.reduce(0.0, +) / Double(vals.count)
                }
                return vals.reduce(0.0, +) / Double(vals.count)
            }()
            rawEntries.append((p, score, vals.count, false))
        }

        let sorted = rawEntries.sorted { lhs, rhs in
            if lhs.hidden != rhs.hidden { return !lhs.hidden }
            if lhs.value != rhs.value { return lhs.value > rhs.value }
            return lhs.profile.displayName.localizedCaseInsensitiveCompare(rhs.profile.displayName) == .orderedAscending
        }

        return sorted.enumerated().map { idx, item in
            SocialLeaderboardEntry(
                rank: idx + 1,
                profile: item.profile,
                scoreValue: max(item.value, 0),
                daysWithData: item.days,
                isCurrentUser: item.profile.userId == currentUserId,
                isStealthHidden: item.hidden
            )
        }
    }

    nonisolated static func computeChallengeProgress(
        challenge: SocialChallenge,
        myUserId: String,
        snapshotsByUser: [String: [String: SocialDailySnapshot]],
        todayIso: String,
        calendar: Calendar = .current
    ) -> SocialChallengeProgress {
        let startDate = AppFormatters.parseIsoDay(challenge.startDateIso, calendar: calendar) ?? Date()
        let endDate = AppFormatters.parseIsoDay(challenge.endDateIso, calendar: calendar) ?? startDate
        let todayDate = AppFormatters.parseIsoDay(todayIso, calendar: calendar) ?? Date()
        let metric = SocialRankingMetric(rawValue: challenge.metric) ?? .strain
        let mode = challenge.resolvedScoringMode
        let opponentId = (challenge.challengerId == myUserId) ? challenge.opponentId : challenge.challengerId

        var dates: [String] = []
        dates.reserveCapacity(14)
        var cur = startDate
        var guardDays = 0
        while cur <= endDate && guardDays < 14 {
            dates.append(AppFormatters.isoDayString(from: cur, calendar: calendar))
            guard let next = calendar.date(byAdding: .day, value: 1, to: cur) else { break }
            cur = next
            guardDays += 1
        }
        let elapsed = max(1, min(dates.count, (calendar.dateComponents([.day], from: startDate, to: todayDate).day ?? 0) + 1))

        let myMap = snapshotsByUser[myUserId] ?? [:]
        let oppMap = snapshotsByUser[opponentId] ?? [:]
        let weekdayLetters = ["D", "L", "M", "X", "J", "V", "S"]

        func metricValue(in map: [String: SocialDailySnapshot], iso: String) -> Double? {
            guard let snap = map[iso] else { return nil }
            switch metric {
            case .strain: return snap.strainPct.map(Double.init)
            case .recovery: return snap.recoveryPct.map(Double.init)
            case .sleep: return snap.sleepPct.map(Double.init)
            case .steps: return snap.steps.map(Double.init)
            }
        }

        var mySum = 0.0
        var oppSum = 0.0
        var myCount = 0
        var oppCount = 0
        var myDaysWon = 0
        var oppDaysWon = 0
        var breakdown: [SocialChallengeDayOutcome] = []
        breakdown.reserveCapacity(dates.count)

        for iso in dates {
            let dt = AppFormatters.parseIsoDay(iso, calendar: calendar) ?? todayDate
            let wdIdx = max(0, min(6, calendar.component(.weekday, from: dt) - 1))
            let letter = weekdayLetters[wdIdx]
            let isFuture = (iso > todayIso)
            if isFuture {
                breakdown.append(SocialChallengeDayOutcome(dateIso: iso, weekdayInitial: letter, myValue: nil, opponentValue: nil, winner: .future))
                continue
            }
            let mv = metricValue(in: myMap, iso: iso)
            let ov = metricValue(in: oppMap, iso: iso)
            if let mv { mySum += mv; myCount += 1 }
            if let ov { oppSum += ov; oppCount += 1 }

            let winner: SocialChallengeDayWinner
            if mv == nil && ov == nil {
                winner = .noData
            } else {
                let a = mv ?? 0
                let b = ov ?? 0
                if abs(a - b) < 0.01 {
                    winner = .tie
                } else if a > b {
                    winner = .me
                    myDaysWon += 1
                } else {
                    winner = .opponent
                    oppDaysWon += 1
                }
            }
            breakdown.append(SocialChallengeDayOutcome(dateIso: iso, weekdayInitial: letter, myValue: mv, opponentValue: ov, winner: winner))
        }

        let myScore: Double
        let oppScore: Double
        switch mode {
        case .total:
            myScore = mySum
            oppScore = oppSum
        case .average:
            myScore = myCount > 0 ? (mySum / Double(myCount)) : 0
            oppScore = oppCount > 0 ? (oppSum / Double(oppCount)) : 0
        case .consistency:
            myScore = Double(myDaysWon)
            oppScore = Double(oppDaysWon)
        }

        return SocialChallengeProgress(
            myTotal: myScore,
            opponentTotal: oppScore,
            daysElapsed: elapsed,
            daysTotal: max(dates.count, 1),
            myWinning: myScore > oppScore,
            isTied: abs(myScore - oppScore) < 0.01,
            scoringMode: mode,
            myDaysWon: myDaysWon,
            opponentDaysWon: oppDaysWon,
            dailyBreakdown: breakdown
        )
    }

    // MARK: - Cryptography, JWT AAL Inspection & Password Strength (Unit-Testable)

    nonisolated static func generateRandomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var bytes = [UInt8](repeating: 0, count: max(length, 16))
        let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        if status == errSecSuccess {
            return String(bytes.map { charset[Int($0) % charset.count] })
        }
        var rng = SystemRandomNumberGenerator()
        return String((0..<max(length, 16)).map { _ in charset[Int.random(in: 0..<charset.count, using: &rng)] })
    }

    nonisolated static func sha256Hex(_ input: String) -> String {
        let digest = SHA256.hash(data: Data(input.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    nonisolated static func parseAuthCallbackParameters(from url: URL) -> [String: String] {
        var out: [String: String] = [:]
        func ingest(_ raw: String?) {
            guard let raw, !raw.isEmpty else { return }
            var comps = URLComponents()
            comps.percentEncodedQuery = raw
            for item in comps.queryItems ?? [] {
                if let v = item.value {
                    out[item.name] = v
                }
            }
        }
        ingest(url.query)
        ingest(url.fragment)
        return out
    }

    nonisolated static func extractJwtAal(from accessToken: String) -> String {
        let parts = accessToken.split(separator: ".")
        guard parts.count >= 2 else { return "aal1" }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64.append("=") }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let aal = obj["aal"] as? String else {
            return "aal1"
        }
        return aal
    }

    nonisolated static func evaluatePasswordStrength(_ password: String) -> PasswordStrengthEvaluation {
        let hasMinLength = password.count >= 8
        let hasLetter = password.rangeOfCharacter(from: .letters) != nil
        let hasDigit = password.rangeOfCharacter(from: .decimalDigits) != nil
        let hasSymbol = password.rangeOfCharacter(from: CharacterSet.alphanumerics.inverted) != nil
        let hasDigitOrSymbol = hasDigit || hasSymbol
        let hasUpper = password.rangeOfCharacter(from: .uppercaseLetters) != nil
        let hasLower = password.rangeOfCharacter(from: .lowercaseLetters) != nil
        let hasMixedCase = hasUpper && hasLower

        let low = password.lowercased()
        let commonWeakList: Set<String> = [
            "12345678", "123456789", "1234567890", "password", "password1", "password123",
            "qwerty123", "qwertyui", "iloveyou", "admin123", "improving", "improving1",
            "improving123", "aaaaaaaa", "00000000", "abcdef12", "letmein1"
        ]
        let isCommonWeak = commonWeakList.contains(low) || Set(password).count <= 2

        let valid = hasMinLength && hasLetter && hasDigitOrSymbol && !isCommonWeak

        var score = 0
        if hasMinLength { score += 1 }
        if hasLetter && hasDigitOrSymbol { score += 1 }
        if hasMixedCase || (hasDigit && hasSymbol) { score += 1 }
        if password.count >= 12 && hasMixedCase && hasDigitOrSymbol { score += 1 }
        if isCommonWeak || !hasMinLength { score = min(score, 1) }
        if password.isEmpty { score = 0 }

        let label: String
        switch score {
        case 0: label = "Muy débil"
        case 1: label = "Débil"
        case 2: label = "Aceptable"
        case 3: label = "Fuerte"
        default: label = "Muy fuerte"
        }

        let hint: String
        if isCommonWeak && !password.isEmpty {
            hint = "Contraseña demasiado común o repetitiva. Elige una más segura."
        } else if !hasMinLength {
            hint = "Usa al menos 8 caracteres."
        } else if !hasLetter || !hasDigitOrSymbol {
            hint = "Combina letras con al menos un número o símbolo."
        } else if score < 3 {
            hint = "Válida. Añade mayúsculas o un símbolo para máxima protección."
        } else {
            hint = "Contraseña sólida."
        }

        return PasswordStrengthEvaluation(
            score: score,
            label: label,
            isValidForSignup: valid,
            hasMinLength: hasMinLength,
            hasLetter: hasLetter,
            hasDigitOrSymbol: hasDigitOrSymbol,
            hasMixedCase: hasMixedCase,
            isCommonWeak: isCommonWeak,
            hintText: hint
        )
    }

    // MARK: - Authentication (Supabase GoTrue REST API + Apple ID + MFA TOTP)

    private struct AuthResponse: Decodable {
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Double?
        let user: AuthUser?

        struct AuthUser: Decodable {
            let id: String
            let email: String?
            let factors: [SocialMfaFactor]?
        }

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
            case user
        }
    }

    private struct AuthUserResponse: Decodable {
        let id: String
        let email: String?
        let factors: [SocialMfaFactor]?
    }

    private struct TotpEnrollResponse: Decodable {
        let id: String
        let friendlyName: String?
        let totp: TotpPayload

        struct TotpPayload: Decodable {
            let secret: String
            let uri: String
        }

        enum CodingKeys: String, CodingKey {
            case id
            case friendlyName = "friendly_name"
            case totp
        }
    }

    private struct MfaChallengeResponse: Decodable {
        let id: String
    }

    private struct SupabaseErrorBody: Decodable {
        let message: String?
        let msg: String?
        let errorDescription: String?
        let error: String?
        let details: String?

        enum CodingKeys: String, CodingKey {
            case message, msg, error, details
            case errorDescription = "error_description"
        }

        var friendlyText: String {
            let raw = (message ?? msg ?? errorDescription ?? error ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let low = raw.lowercased()
            if low.contains("invalid login credentials") { return "Correo o contraseña incorrectos." }
            if low.contains("email not confirmed") { return "Tu correo todavía no está confirmado. Abre el enlace que te enviamos e inténtalo de nuevo." }
            if low.contains("user already registered") { return "Ya existe una cuenta con ese correo. Pulsa «Iniciar sesión»." }
            if low.contains("password should be at least") { return "La contraseña debe tener al menos 8 caracteres." }
            if low.contains("new password should be different") { return "La nueva contraseña debe ser diferente a la actual." }
            if low.contains("rate limit") || low.contains("too many requests") { return "Demasiados intentos seguidos. Espera un minuto y vuelve a intentarlo." }
            if low.contains("token has expired") || low.contains("invalid otp") { return "El código ha caducado o no es válido." }
            if low.contains("invalid totp") || low.contains("invalid_mfa") { return "El código 2FA de 6 dígitos no es correcto. Comprueba la hora de tu app autenticadora." }
            if low.contains("aal2") || low.contains("2fa verification required") { return "Verifica primero tu código 2FA de 6 dígitos para continuar." }
            if low.contains("unsupported provider") || low.contains("provider is not enabled") {
                return "Falta activar el proveedor Apple en tu panel de Supabase (Authentication → Providers → Apple → Client IDs: com.improving.health.ios)."
            }
            return raw.isEmpty ? "No se pudo conectar con Supabase. Revisa tu conexión." : raw
        }
    }

    func signUp(email: String, password: String, displayName: String, store: ImprovingStore) async {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanName = displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanEmail.contains("@"), cleanEmail.contains(".") else {
            errorMessage = "Introduce un correo electrónico válido."
            return
        }
        let strength = Self.evaluatePasswordStrength(password)
        guard strength.isValidForSignup else {
            errorMessage = strength.hintText
            return
        }
        guard !cleanName.isEmpty else {
            errorMessage = "Escribe un nombre o apodo visible para tus amigos."
            return
        }

        isAuthBusy = true
        errorMessage = nil
        statusBanner = nil
        defer { isAuthBusy = false }

        do {
            // Keep exact registered redirect_to (`improving://auth-callback`) so Supabase GoTrue allowlist always matches
            let encRedirect = Self.authRedirectURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? Self.authRedirectURL
            let body: [String: Any] = ["email": cleanEmail, "password": password]
            let data = try await rawRequest(path: "/auth/v1/signup?redirect_to=\(encRedirect)", method: "POST", jsonBody: body, bearerToken: nil)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            if let at = res.accessToken, let rt = res.refreshToken, let uid = res.user?.id {
                let sess = SocialAuthSession(
                    accessToken: at,
                    refreshToken: rt,
                    userId: uid,
                    email: res.user?.email ?? cleanEmail,
                    expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
                )
                persistSession(sess)
                clearPendingAuthCallbackState()
                setPendingConfirmation(email: nil, displayName: nil)
                try await completePostAuthFlow(fallbackDisplayName: cleanName, store: store)
            } else {
                setPendingConfirmation(email: cleanEmail, displayName: cleanName)
                statusBanner = "Te enviamos un correo de confirmación a \(cleanEmail). Ábrelo y pulsa «Entrar»."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signIn(email: String, password: String, fallbackDisplayName: String, store: ImprovingStore) async {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleanEmail.contains("@"), !password.isEmpty else {
            errorMessage = "Introduce tu correo y contraseña."
            return
        }

        isAuthBusy = true
        errorMessage = nil
        statusBanner = nil
        defer { isAuthBusy = false }

        do {
            let body: [String: Any] = ["email": cleanEmail, "password": password]
            let data = try await rawRequest(path: "/auth/v1/token?grant_type=password", method: "POST", jsonBody: body, bearerToken: nil)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            guard let at = res.accessToken, let rt = res.refreshToken, let uid = res.user?.id else {
                errorMessage = "No se pudo obtener la sesión. Verifica si confirmaste tu correo."
                return
            }
            let sess = SocialAuthSession(
                accessToken: at,
                refreshToken: rt,
                userId: uid,
                email: res.user?.email ?? cleanEmail,
                expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
            )
            persistSession(sess)
            let chosenName = (pendingDisplayName?.isEmpty == false ? pendingDisplayName! : fallbackDisplayName)
            setPendingConfirmation(email: nil, displayName: nil)
            try await completePostAuthFlow(fallbackDisplayName: chosenName, store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signInWithApple(idToken: String, rawNonce: String, appleFullName: String?, store: ImprovingStore) async {
        guard !idToken.isEmpty else {
            errorMessage = "No se recibió el token de identidad de Apple."
            return
        }
        isAuthBusy = true
        errorMessage = nil
        statusBanner = nil
        defer { isAuthBusy = false }

        do {
            let body: [String: Any] = [
                "provider": "apple",
                "id_token": idToken,
                "nonce": rawNonce
            ]
            let data = try await rawRequest(
                path: "/auth/v1/token?grant_type=id_token",
                method: "POST",
                jsonBody: body,
                bearerToken: nil
            )
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            guard let at = res.accessToken, let rt = res.refreshToken, let uid = res.user?.id else {
                errorMessage = "No se pudo iniciar sesión con Apple."
                return
            }
            let sess = SocialAuthSession(
                accessToken: at,
                refreshToken: rt,
                userId: uid,
                email: res.user?.email ?? "Apple ID",
                expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
            )
            persistSession(sess)
            setPendingConfirmation(email: nil, displayName: nil)

            let trimmedAppleName = (appleFullName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedAppleName.isEmpty {
                // Apple only provides fullName on the very first authorization: persist to user_metadata best-effort!
                _ = try? await authedRequest(
                    path: "/auth/v1/user",
                    method: "PUT",
                    jsonBody: ["data": ["full_name": trimmedAppleName]]
                )
            }
            let storeName = store.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            let chosenName = !trimmedAppleName.isEmpty ? trimmedAppleName : (storeName.isEmpty ? "Atleta" : storeName)
            try await completePostAuthFlow(fallbackDisplayName: chosenName, store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func verifyEmailOtp(email: String, code: String, fallbackDisplayName: String, store: ImprovingStore) async {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanCode.count >= 6 else {
            errorMessage = "Introduce el código de 6 dígitos recibido en tu correo."
            return
        }
        isAuthBusy = true
        errorMessage = nil
        defer { isAuthBusy = false }
        do {
            let body: [String: Any] = ["type": "signup", "email": cleanEmail, "token": cleanCode]
            let data = try await rawRequest(path: "/auth/v1/verify", method: "POST", jsonBody: body, bearerToken: nil)
            let res = try JSONDecoder().decode(AuthResponse.self, from: data)
            guard let at = res.accessToken, let rt = res.refreshToken, let uid = res.user?.id else {
                errorMessage = "Código no válido o caducado."
                return
            }
            let sess = SocialAuthSession(
                accessToken: at,
                refreshToken: rt,
                userId: uid,
                email: res.user?.email ?? cleanEmail,
                expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
            )
            persistSession(sess)
            let chosenName = (pendingDisplayName?.isEmpty == false ? pendingDisplayName! : fallbackDisplayName)
            setPendingConfirmation(email: nil, displayName: nil)
            try await completePostAuthFlow(fallbackDisplayName: chosenName, store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func resendConfirmationEmail(email: String) async {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleanEmail.contains("@") else { return }
        isAuthBusy = true
        errorMessage = nil
        defer { isAuthBusy = false }
        do {
            let body: [String: Any] = ["type": "signup", "email": cleanEmail]
            _ = try await rawRequest(path: "/auth/v1/resend", method: "POST", jsonBody: body, bearerToken: nil)
            statusBanner = "Correo de confirmación reenviado a \(cleanEmail)."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Password Recovery & Change Password

    func requestPasswordRecovery(email: String) async -> Bool {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleanEmail.contains("@"), cleanEmail.contains(".") else {
            errorMessage = "Introduce el correo electrónico de tu cuenta."
            return false
        }
        isAuthBusy = true
        errorMessage = nil
        statusBanner = nil
        defer { isAuthBusy = false }
        do {
            // Keep exact registered redirect_to (`improving://auth-callback`) so Supabase GoTrue allowlist always matches
            let encRedirect = Self.authRedirectURL.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? Self.authRedirectURL
            _ = try await rawRequest(
                path: "/auth/v1/recover?redirect_to=\(encRedirect)",
                method: "POST",
                jsonBody: ["email": cleanEmail],
                bearerToken: nil
            )
            setPendingRecoveryEmail(cleanEmail)
            statusBanner = "Te hemos enviado un correo a \(cleanEmail). Pulsa «Reset password» en el email y se abrirá Improving automáticamente."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func completePasswordRecovery(email: String, code: String, newPassword: String, store: ImprovingStore) async -> Bool {
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanCode.count >= 6 else {
            errorMessage = "Introduce el código de 6 dígitos enviado a tu correo."
            return false
        }
        let strength = Self.evaluatePasswordStrength(newPassword)
        guard strength.isValidForSignup else {
            errorMessage = strength.hintText
            return false
        }
        isAuthBusy = true
        errorMessage = nil
        statusBanner = nil
        defer { isAuthBusy = false }
        do {
            let verifyData = try await rawRequest(
                path: "/auth/v1/verify",
                method: "POST",
                jsonBody: ["type": "recovery", "email": cleanEmail, "token": cleanCode],
                bearerToken: nil
            )
            let res = try JSONDecoder().decode(AuthResponse.self, from: verifyData)
            guard let at = res.accessToken, let rt = res.refreshToken, let uid = res.user?.id else {
                errorMessage = "Código de recuperación no válido o caducado."
                return false
            }
            _ = try await rawRequest(
                path: "/auth/v1/user",
                method: "PUT",
                jsonBody: ["password": newPassword],
                bearerToken: at
            )
            let sess = SocialAuthSession(
                accessToken: at,
                refreshToken: rt,
                userId: uid,
                email: res.user?.email ?? cleanEmail,
                expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
            )
            persistSession(sess)
            setPendingRecoveryEmail(nil)
            statusBanner = "Contraseña actualizada correctamente."
            let fallback = store.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            try await completePostAuthFlow(fallbackDisplayName: fallback.isEmpty ? "Atleta" : fallback, store: store)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    private func mintPendingAuthCallbackState() -> String {
        let state = Self.generateRandomNonce(length: 24)
        pendingAuthCallbackState = state
        if useKeychain {
            UserDefaults.standard.set(state, forKey: Self.pendingAuthStateDefaultsKey)
        }
        return state
    }

    private func clearPendingAuthCallbackState() {
        pendingAuthCallbackState = nil
        if useKeychain {
            UserDefaults.standard.removeObject(forKey: Self.pendingAuthStateDefaultsKey)
        }
    }

    /// Pure, unit-testable CSRF/session-fixation validator for `improving://auth-callback` links (CWE-384 / CWE-352).
    nonisolated static func validateAuthCallbackContext(
        callbackType: String,
        hasActiveSession: Bool,
        pendingConfirmationEmail: String?,
        pendingRecoveryEmail: String?,
        expectedState: String?,
        receivedState: String?
    ) -> Result<String, NSError> {
        let normType = callbackType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isRecovery = (normType == "recovery")
        if !normType.isEmpty && !allowedCallbackVerifyTypes.contains(normType) {
            return .failure(NSError(domain: "ImprovingFriends", code: 403, userInfo: [NSLocalizedDescriptionKey: "Tipo de enlace de autenticación no permitido."]))
        }
        if let expected = expectedState, !expected.isEmpty,
           let received = receivedState, !received.isEmpty,
           received != expected {
            return .failure(NSError(domain: "ImprovingFriends", code: 403, userInfo: [NSLocalizedDescriptionKey: "Enlace de acceso rechazado (estado de seguridad no coincide)."]))
        }
        if isRecovery {
            guard let email = pendingRecoveryEmail?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !email.isEmpty else {
                return .failure(NSError(domain: "ImprovingFriends", code: 403, userInfo: [NSLocalizedDescriptionKey: "Enlace de recuperación rechazado: solicítalo primero desde Improving."]))
            }
            return .success(email)
        }
        if hasActiveSession {
            return .failure(NSError(domain: "ImprovingFriends", code: 403, userInfo: [NSLocalizedDescriptionKey: "Ya tienes una sesión iniciada. Cierra sesión primero antes de usar un enlace de acceso."]))
        }
        guard let email = pendingConfirmationEmail?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !email.isEmpty else {
            return .failure(NSError(domain: "ImprovingFriends", code: 403, userInfo: [NSLocalizedDescriptionKey: "Enlace de confirmación rechazado: inicia el registro desde Improving o usa el código de 6 dígitos."]))
        }
        return .success(email)
    }

    private func fetchVerifiedEmail(forAccessToken accessToken: String) async -> String? {
        guard let userData = try? await rawRequest(path: "/auth/v1/user", method: "GET", jsonBody: nil, bearerToken: accessToken),
              let user = try? JSONDecoder().decode(AuthUserResponse.self, from: userData) else {
            return nil
        }
        return user.email?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    func handleAuthCallbackURL(_ url: URL, store: ImprovingStore) async {
        let params = Self.parseAuthCallbackParameters(from: url)
        if let errDesc = params["error_description"] ?? params["error"], !errDesc.isEmpty {
            errorMessage = AppSecurityGuard.sanitizeUntrustedTextForAI(
                errDesc.replacingOccurrences(of: "+", with: " "),
                maxLength: 160
            )
            return
        }

        let callbackType = (params["type"] ?? "").lowercased()
        let expectedEmail: String
        switch Self.validateAuthCallbackContext(
            callbackType: callbackType,
            hasActiveSession: session != nil,
            pendingConfirmationEmail: pendingConfirmationEmail,
            pendingRecoveryEmail: pendingRecoveryEmail,
            expectedState: pendingAuthCallbackState,
            receivedState: params["state"]
        ) {
        case .success(let email):
            expectedEmail = email
        case .failure(let err):
            errorMessage = err.localizedDescription
            return
        }

        // Implicit/fragment redirect from default Supabase emails (#access_token=...&refresh_token=...&type=recovery|signup)
        if let accessToken = params["access_token"], !accessToken.isEmpty {
            let refreshToken = params["refresh_token"] ?? ""
            if callbackType == "recovery" {
                guard let verifiedEmail = await fetchVerifiedEmail(forAccessToken: accessToken),
                      verifiedEmail == expectedEmail else {
                    errorMessage = "El enlace de recuperación no corresponde al correo solicitado."
                    return
                }
                pendingLinkRecoveryToken = accessToken
                pendingLinkRecoveryRefreshToken = refreshToken
                showLinkPasswordResetFlow = true
                clearPendingAuthCallbackState()
                errorMessage = nil
                statusBanner = "Enlace verificado. Elige ahora tu nueva contraseña."
                return
            }
            await finalizeSessionFromLinkTokens(
                accessToken: accessToken,
                refreshToken: refreshToken,
                expiresIn: Double(params["expires_in"] ?? "") ?? 3600,
                expectedEmail: expectedEmail,
                allowAutoBioUpload: false,
                store: store
            )
            return
        }

        // Token-hash style link (?token_hash=...&type=recovery|signup)
        if let tokenHash = params["token_hash"], !tokenHash.isEmpty {
            let verifyType = callbackType.isEmpty ? "signup" : callbackType
            guard Self.allowedCallbackVerifyTypes.contains(verifyType) else { return }
            isAuthBusy = true
            errorMessage = nil
            defer { isAuthBusy = false }
            do {
                let data = try await rawRequest(
                    path: "/auth/v1/verify",
                    method: "POST",
                    jsonBody: ["token_hash": tokenHash, "type": verifyType],
                    bearerToken: nil
                )
                let res = try JSONDecoder().decode(AuthResponse.self, from: data)
                if let at = res.accessToken, let rt = res.refreshToken {
                    if verifyType == "recovery" {
                        guard let verifiedEmail = await fetchVerifiedEmail(forAccessToken: at),
                              verifiedEmail == expectedEmail else {
                            errorMessage = "El enlace de recuperación no corresponde al correo solicitado."
                            return
                        }
                        pendingLinkRecoveryToken = at
                        pendingLinkRecoveryRefreshToken = rt
                        showLinkPasswordResetFlow = true
                        clearPendingAuthCallbackState()
                        statusBanner = "Enlace verificado. Elige ahora tu nueva contraseña."
                    } else {
                        await finalizeSessionFromLinkTokens(
                            accessToken: at,
                            refreshToken: rt,
                            expiresIn: res.expiresIn ?? 3600,
                            expectedEmail: expectedEmail,
                            allowAutoBioUpload: false,
                            store: store
                        )
                    }
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func finalizeSessionFromLinkTokens(
        accessToken: String,
        refreshToken: String,
        expiresIn: Double,
        expectedEmail: String?,
        allowAutoBioUpload: Bool,
        store: ImprovingStore
    ) async {
        isAuthBusy = true
        errorMessage = nil
        defer { isAuthBusy = false }
        do {
            let userData = try await rawRequest(path: "/auth/v1/user", method: "GET", jsonBody: nil, bearerToken: accessToken)
            let user = try JSONDecoder().decode(AuthUserResponse.self, from: userData)
            if let expected = expectedEmail?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !expected.isEmpty {
                let actual = (user.email ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                guard actual == expected else {
                    errorMessage = "El enlace de acceso no coincide con el correo solicitado en este dispositivo."
                    return
                }
            }
            let sess = SocialAuthSession(
                accessToken: accessToken,
                refreshToken: refreshToken,
                userId: user.id,
                email: user.email ?? pendingConfirmationEmail ?? "",
                expiresAtEpoch: Date().timeIntervalSince1970 + expiresIn
            )
            persistSession(sess)
            clearPendingAuthCallbackState()
            let chosenName = (pendingDisplayName?.isEmpty == false ? pendingDisplayName! : store.userProfile.fullName)
            setPendingConfirmation(email: nil, displayName: nil)
            try await completePostAuthFlow(
                fallbackDisplayName: chosenName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Atleta" : chosenName,
                forceBioUpload: allowAutoBioUpload,
                store: store
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func finishLinkPasswordReset(newPassword: String, store: ImprovingStore) async -> Bool {
        guard let at = pendingLinkRecoveryToken, !at.isEmpty else {
            errorMessage = "El enlace de recuperación ha caducado. Solicita uno nuevo."
            return false
        }
        let strength = Self.evaluatePasswordStrength(newPassword)
        guard strength.isValidForSignup else {
            errorMessage = strength.hintText
            return false
        }
        isAuthBusy = true
        errorMessage = nil
        defer { isAuthBusy = false }
        do {
            let expectedEmail = pendingRecoveryEmail
            _ = try await rawRequest(
                path: "/auth/v1/user",
                method: "PUT",
                jsonBody: ["password": newPassword],
                bearerToken: at
            )
            let rt = pendingLinkRecoveryRefreshToken ?? ""
            pendingLinkRecoveryToken = nil
            pendingLinkRecoveryRefreshToken = nil
            showLinkPasswordResetFlow = false
            setPendingRecoveryEmail(nil)
            statusBanner = "Contraseña actualizada correctamente."
            await finalizeSessionFromLinkTokens(
                accessToken: at,
                refreshToken: rt,
                expiresIn: 3600,
                expectedEmail: expectedEmail,
                allowAutoBioUpload: false,
                store: store
            )
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func cancelLinkPasswordReset() {
        pendingLinkRecoveryToken = nil
        pendingLinkRecoveryRefreshToken = nil
        showLinkPasswordResetFlow = false
    }

    func changePassword(newPassword: String) async -> Bool {
        guard isFullyAuthenticated else {
            errorMessage = "Inicia sesión para cambiar tu contraseña."
            return false
        }
        let strength = Self.evaluatePasswordStrength(newPassword)
        guard strength.isValidForSignup else {
            errorMessage = strength.hintText
            return false
        }
        isMfaBusy = true
        errorMessage = nil
        statusBanner = nil
        defer { isMfaBusy = false }
        do {
            _ = try await authedRequest(
                path: "/auth/v1/user",
                method: "PUT",
                jsonBody: ["password": newPassword]
            )
            statusBanner = "Contraseña actualizada con éxito."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - Two-Factor Authentication (2FA / MFA TOTP -> AAL2)

    func fetchMfaFactors() async {
        guard isSignedIn else { return }
        do {
            let data = try await authedRequest(path: "/auth/v1/user", method: "GET")
            let userResp = try JSONDecoder().decode(AuthUserResponse.self, from: data)
            mfaFactors = userResp.factors ?? []
        } catch {
            // Keep existing factor state if momentarily offline
        }
    }

    private func completePostAuthFlow(fallbackDisplayName: String, forceBioUpload: Bool = true, store: ImprovingStore) async throws {
        await fetchMfaFactors()
        if let verifiedFactor = verifiedTotpFactors.first, currentAal != "aal2" {
            requiresMfaVerification = true
            mfaChallengeFactorId = verifiedFactor.id
            pendingMfaDisplayName = fallbackDisplayName
            return
        }
        requiresMfaVerification = false
        mfaChallengeFactorId = nil
        pendingMfaDisplayName = nil
        try await ensureProfileExists(displayName: fallbackDisplayName, wearableBadge: activeWearableBadge(from: store))
        await refreshAll(store: store, forceBioUpload: forceBioUpload)
    }

    func startTotpEnrollment() async {
        guard isFullyAuthenticated else { return }
        isMfaBusy = true
        errorMessage = nil
        defer { isMfaBusy = false }
        do {
            await fetchMfaFactors()
            // Remove stale unverified TOTP factors so re-enrollment never collides on friendly_name
            for stale in mfaFactors where stale.factorType == "totp" && !stale.isVerified {
                _ = try? await authedRequest(path: "/auth/v1/factors/\(stale.id)", method: "DELETE")
            }
            let data = try await authedRequest(
                path: "/auth/v1/factors",
                method: "POST",
                jsonBody: [
                    "factor_type": "totp",
                    "friendly_name": "Improving iOS",
                    "issuer": "Improving"
                ]
            )
            let enrolled = try JSONDecoder().decode(TotpEnrollResponse.self, from: data)
            pendingMfaEnrollment = SocialMfaEnrollment(
                id: enrolled.id,
                secret: enrolled.totp.secret,
                uri: enrolled.totp.uri,
                friendlyName: enrolled.friendlyName ?? "Improving iOS"
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func confirmTotpEnrollment(code: String, store: ImprovingStore) async -> Bool {
        guard let pending = pendingMfaEnrollment else { return false }
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else {
            errorMessage = "Introduce los 6 dígitos que muestra tu app autenticadora."
            return false
        }
        isMfaBusy = true
        errorMessage = nil
        defer { isMfaBusy = false }
        do {
            let challData = try await authedRequest(
                path: "/auth/v1/factors/\(pending.id)/challenge",
                method: "POST",
                jsonBody: [:]
            )
            let chall = try JSONDecoder().decode(MfaChallengeResponse.self, from: challData)
            let verifyData = try await authedRequest(
                path: "/auth/v1/factors/\(pending.id)/verify",
                method: "POST",
                jsonBody: ["challenge_id": chall.id, "code": digits]
            )
            let res = try JSONDecoder().decode(AuthResponse.self, from: verifyData)
            if let at = res.accessToken, let rt = res.refreshToken, let cur = session {
                persistSession(SocialAuthSession(
                    accessToken: at,
                    refreshToken: rt,
                    userId: res.user?.id ?? cur.userId,
                    email: res.user?.email ?? cur.email,
                    expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
                ))
            }
            pendingMfaEnrollment = nil
            requiresMfaVerification = false
            mfaChallengeFactorId = nil
            await fetchMfaFactors()
            statusBanner = "2FA activado (AAL2). Tu cuenta ahora está protegida con doble factor en servidor."
            await refreshAll(store: store, forceBioUpload: false)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func cancelTotpEnrollment() async {
        if let pending = pendingMfaEnrollment {
            _ = try? await authedRequest(path: "/auth/v1/factors/\(pending.id)", method: "DELETE")
        }
        pendingMfaEnrollment = nil
    }

    func verifyMfaSignIn(code: String, store: ImprovingStore) async -> Bool {
        let digits = code.filter(\.isNumber)
        guard digits.count == 6 else {
            errorMessage = "Introduce el código 2FA de 6 dígitos."
            return false
        }
        guard let factorId = mfaChallengeFactorId ?? verifiedTotpFactors.first?.id else {
            errorMessage = "No se encontró el factor 2FA activo."
            return false
        }
        isAuthBusy = true
        errorMessage = nil
        defer { isAuthBusy = false }
        do {
            let challData = try await authedRequest(
                path: "/auth/v1/factors/\(factorId)/challenge",
                method: "POST",
                jsonBody: [:]
            )
            let chall = try JSONDecoder().decode(MfaChallengeResponse.self, from: challData)
            let verifyData = try await authedRequest(
                path: "/auth/v1/factors/\(factorId)/verify",
                method: "POST",
                jsonBody: ["challenge_id": chall.id, "code": digits]
            )
            let res = try JSONDecoder().decode(AuthResponse.self, from: verifyData)
            if let at = res.accessToken, let rt = res.refreshToken, let cur = session {
                persistSession(SocialAuthSession(
                    accessToken: at,
                    refreshToken: rt,
                    userId: res.user?.id ?? cur.userId,
                    email: res.user?.email ?? cur.email,
                    expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
                ))
            }
            requiresMfaVerification = false
            mfaChallengeFactorId = nil
            let fallback = pendingMfaDisplayName ?? store.userProfile.fullName
            pendingMfaDisplayName = nil
            await fetchMfaFactors()
            try await ensureProfileExists(
                displayName: fallback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Atleta" : fallback,
                wearableBadge: activeWearableBadge(from: store)
            )
            await refreshAll(store: store, forceBioUpload: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func disableTotpFactor(factorId: String) async {
        guard isFullyAuthenticated, AppSecurityGuard.isValidUUID(factorId) else { return }
        isMfaBusy = true
        errorMessage = nil
        defer { isMfaBusy = false }
        do {
            _ = try await authedRequest(path: "/auth/v1/factors/\(factorId)", method: "DELETE")
            if let cur = session {
                _ = try? await refreshAccessToken(using: cur)
            }
            await fetchMfaFactors()
            statusBanner = "Autenticación en 2 pasos desactivada."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func signOut() async {
        // Refresh an expired access token first so global server-side refresh_token revocation succeeds!
        let token = (try? await validAccessToken()) ?? session?.accessToken
        if let token {
            _ = try? await rawRequest(
                path: "/auth/v1/logout?scope=global",
                method: "POST",
                jsonBody: nil,
                bearerToken: token
            )
        }
        clearLocalSocialState()
    }

    /// Permanently deletes the entire auth account (`auth.users`) and all cascaded social records
    /// via the deployed Supabase Edge Function `delete-my-account` (never touches local iPhone health data).
    func deleteMyAccountCompletely() async {
        guard currentUserId != nil else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await authedRequest(
                path: "/functions/v1/delete-my-account",
                method: "POST",
                jsonBody: [:]
            )
            clearLocalSocialState()
            statusBanner = "Tu cuenta y todos tus datos sociales han sido eliminados permanentemente."
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteMySocialDataAndSignOut() async {
        await deleteMyAccountCompletely()
    }

    private func clearLocalSocialState() {
        persistSession(nil)
        clearPendingAuthCallbackState()
        setPendingConfirmation(email: nil, displayName: nil)
        setPendingRecoveryEmail(nil)
        pendingLinkRecoveryToken = nil
        pendingLinkRecoveryRefreshToken = nil
        showLinkPasswordResetFlow = false
        myProfile = nil
        profilesById = [:]
        friendships = []
        circles = []
        circleMembers = []
        circleGoals = []
        snapshotsByUser = [:]
        reactionsToday = []
        challenges = []
        blockedUserIds = []
        mfaFactors = []
        pendingMfaEnrollment = nil
        requiresMfaVerification = false
        mfaChallengeFactorId = nil
        pendingMfaDisplayName = nil
        lastSyncedAt = nil
        lastAutoBioUploadAt = nil
        errorMessage = nil
        statusBanner = nil
    }

    // MARK: - Profile & Privacy Management

    func activeWearableBadge(from store: ImprovingStore) -> String {
        if AppDistributionChannel.supportsProprietaryWearableProtocols {
            if store.whoopConnected || store.whoopHasSavedStrap {
                if store.healthKitAuthorized && store.dualSensorFusionMode == .autoBestOfBoth {
                    return "Fusión Dual"
                }
                return store.preferredWhoopModel == .whoop5mg ? "WHOOP 5.0" : "WHOOP 4.0"
            }
            if store.helioConnected || store.helioHasSavedStrap {
                return "Helio Strap"
            }
        } else if store.helioConnected || store.helioHasSavedStrap {
            return "Sensor FC BLE"
        }
        if store.healthKitAuthorized {
            return "Apple Watch"
        }
        return "iPhone"
    }

    private func ensureProfileExists(displayName: String, wearableBadge: String) async throws {
        guard let uid = currentUserId else { return }
        let existingData = try await authedRequest(
            path: "/rest/v1/social_profiles?user_id=eq.\(uid)&select=*",
            method: "GET"
        )
        let existing = try JSONDecoder().decode([SocialProfile].self, from: existingData)
        if let first = existing.first {
            myProfile = first
            profilesById[first.userId] = first
            return
        }

        let safeName = String(displayName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        let finalName = safeName.isEmpty ? "Atleta" : safeName
        for _ in 0..<4 {
            let code = Self.generateShortCode(prefix: "IMPR", length: 5)
            let payload: [String: Any] = [
                "user_id": uid,
                "friend_code": code,
                "display_name": finalName,
                "avatar_emoji": "🏃",
                "avatar_color_hex": "10B981",
                "wearable_badge": String(wearableBadge.prefix(32))
            ]
            do {
                let inserted = try await authedRequest(
                    path: "/rest/v1/social_profiles",
                    method: "POST",
                    jsonBody: payload,
                    extraHeaders: ["Prefer": "return=representation"]
                )
                let decoded = try JSONDecoder().decode([SocialProfile].self, from: inserted)
                if let p = decoded.first {
                    myProfile = p
                    profilesById[p.userId] = p
                    return
                }
            } catch {
                // Retry with new code only if unique friend_code collided
                if !error.localizedDescription.lowercased().contains("duplicate") {
                    throw error
                }
            }
        }
    }

    func updateMyProfile(_ updated: SocialProfile, store: ImprovingStore) async {
        guard let uid = currentUserId else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let cleanName = String(updated.displayName.trimmingCharacters(in: .whitespacesAndNewlines).prefix(32))
        guard !cleanName.isEmpty else {
            errorMessage = "El nombre no puede quedar vacío."
            return
        }
        let body: [String: Any] = [
            "display_name": cleanName,
            "avatar_emoji": updated.avatarEmoji,
            "avatar_color_hex": updated.avatarColorHex,
            "wearable_badge": activeWearableBadge(from: store),
            "stealth_mode": updated.stealthMode,
            "share_recovery": updated.shareRecovery,
            "share_sleep": updated.shareSleep,
            "share_strain": updated.shareStrain,
            "share_energy": updated.shareEnergy,
            "share_steps": updated.shareSteps,
            "share_workouts": updated.shareWorkouts,
            "share_advanced_vitals": updated.shareAdvancedVitals,
            "updated_at": AppFormatters.iso8601UTCString(from: Date())
        ]
        do {
            let data = try await authedRequest(
                path: "/rest/v1/social_profiles?user_id=eq.\(uid)",
                method: "PATCH",
                jsonBody: body,
                extraHeaders: ["Prefer": "return=representation"]
            )
            let decoded = try JSONDecoder().decode([SocialProfile].self, from: data)
            if let saved = decoded.first {
                myProfile = saved
                profilesById[saved.userId] = saved
                if !saved.stealthMode {
                    await syncMyBiometrics(from: store, force: true)
                }
                statusBanner = saved.stealthMode
                    ? "Modo Sigilo activado: tus métricas están ocultas para tus amigos."
                    : "Privacidad y perfil actualizados."
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Biometrics Upload & Full Social Refresh

    func syncMyBiometricsIfNeeded(from store: ImprovingStore) {
        guard isFullyAuthenticated else { return }
        if let last = lastAutoBioUploadAt, Date().timeIntervalSince(last) < 300 {
            return
        }
        Task { @MainActor [weak self] in
            await self?.syncMyBiometrics(from: store, force: false)
        }
    }

    func syncMyBiometrics(from store: ImprovingStore, force: Bool) async {
        guard isFullyAuthenticated, let uid = currentUserId else { return }
        if !force, let last = lastAutoBioUploadAt, Date().timeIntervalSince(last) < 300 {
            return
        }
        if myProfile == nil {
            let profileName = store.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
            let fallbackName = profileName.isEmpty ? "Atleta" : profileName
            try? await ensureProfileExists(displayName: fallbackName, wearableBadge: activeWearableBadge(from: store))
        }
        guard let prof = myProfile, !prof.stealthMode else { return }

        let allTogglesOff = !prof.shareRecovery && !prof.shareSleep && !prof.shareStrain
            && !prof.shareEnergy && !prof.shareSteps && !prof.shareWorkouts && !prof.shareAdvancedVitals
        if allTogglesOff {
            _ = try? await authedRequest(path: "/rest/v1/social_daily_snapshots?user_id=eq.\(uid)", method: "DELETE")
            snapshotsByUser[uid] = [:]
            lastAutoBioUploadAt = Date()
            return
        }

        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let wearableLbl = activeWearableBadge(from: store)
        let nowIso = AppFormatters.iso8601UTCString(from: Date())
        var payloads: [SocialDailySnapshot] = []
        for offset in 0..<14 {
            guard let dt = cal.date(byAdding: .day, value: -offset, to: today) else { continue }
            let iso = store.isoFormatter.string(from: dt)
            guard let summary = store.realHistory[iso] else { continue }
            if var snap = Self.buildPrivacyFilteredSnapshot(
                userId: uid,
                dateIso: iso,
                summary: summary,
                profile: prof,
                wearableLabel: wearableLbl
            ) {
                let existingMoment = snapshotsByUser[uid]?[iso]
                snap = SocialDailySnapshot(
                    userId: snap.userId,
                    dateIso: snap.dateIso,
                    recoveryPct: snap.recoveryPct,
                    sleepPct: snap.sleepPct,
                    sleepMinutes: snap.sleepMinutes,
                    strainPct: snap.strainPct,
                    strain21: snap.strain21,
                    energyPct: snap.energyPct,
                    steps: snap.steps,
                    hrvMs: snap.hrvMs,
                    rhrBpm: snap.rhrBpm,
                    workoutsSummary: snap.workoutsSummary,
                    wearableLabel: snap.wearableLabel,
                    dailyNote: existingMoment?.dailyNote,
                    moodTag: existingMoment?.moodTag,
                    updatedAt: nowIso
                )
                payloads.append(snap)
            }
        }
        guard !payloads.isEmpty else { return }
        do {
            let encoded = try JSONEncoder().encode(payloads)
            _ = try await authedRawBodyRequest(
                path: "/rest/v1/social_daily_snapshots?on_conflict=user_id,date_iso",
                method: "POST",
                bodyData: encoded,
                extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
            )
            lastAutoBioUploadAt = Date()
            var myMap = snapshotsByUser[uid] ?? [:]
            for p in payloads { myMap[p.dateIso] = p }
            snapshotsByUser[uid] = myMap
        } catch {
            // Silent background failure when offline; explicit pull-to-refresh surfaces errors cleanly
            if force { errorMessage = error.localizedDescription }
        }
    }

    func refreshAll(store: ImprovingStore, forceBioUpload: Bool = false) async {
        guard isSignedIn, let uid = currentUserId else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            // Check 2FA status on cold launch / refresh before hitting RLS-protected social tables
            await fetchMfaFactors()
            if let verifiedFactor = verifiedTotpFactors.first, currentAal != "aal2" {
                requiresMfaVerification = true
                mfaChallengeFactorId = verifiedFactor.id
                return
            }
            requiresMfaVerification = false

            if myProfile == nil {
                let profileName = store.userProfile.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
                let fallbackName = profileName.isEmpty ? "Atleta" : profileName
                try await ensureProfileExists(displayName: fallbackName, wearableBadge: activeWearableBadge(from: store))
            }
            if forceBioUpload {
                await syncMyBiometrics(from: store, force: true)
            }

            let cal = Calendar.current
            let today = cal.startOfDay(for: Date())
            let since30 = cal.date(byAdding: .day, value: -30, to: today).map { store.isoFormatter.string(from: $0) } ?? "2020-01-01"
            let since2 = cal.date(byAdding: .day, value: -1, to: today).map { store.isoFormatter.string(from: $0) } ?? since30

            async let profilesData = authedRequest(path: "/rest/v1/social_profiles?select=*", method: "GET")
            async let friendsData = authedRequest(path: "/rest/v1/friendships?select=*&order=created_at.desc", method: "GET")
            async let circlesData = authedRequest(path: "/rest/v1/social_circles?select=*&order=created_at.asc", method: "GET")
            async let membersData = authedRequest(path: "/rest/v1/social_circle_members?select=*", method: "GET")
            async let goalsData = authedRequest(path: "/rest/v1/social_circle_goals?select=*&order=end_date_iso.desc", method: "GET")
            async let snapsData = authedRequest(path: "/rest/v1/social_daily_snapshots?date_iso=gte.\(since30)&select=*", method: "GET")
            async let reactsData = authedRequest(path: "/rest/v1/social_reactions?date_iso=gte.\(since2)&select=*", method: "GET")
            async let challData = authedRequest(path: "/rest/v1/social_challenges?select=*&order=created_at.desc", method: "GET")
            async let blocksData = try? authedRequest(path: "/rest/v1/social_blocks?select=blocked_id,created_at", method: "GET")

            let (pD, fD, cD, mD, gD, sD, rD, chD, bD) = try await (
                profilesData, friendsData, circlesData, membersData, goalsData, snapsData, reactsData, challData, blocksData
            )

            let dec = JSONDecoder()
            let profs = try dec.decode([SocialProfile].self, from: pD)
            let frs = try dec.decode([SocialFriendship].self, from: fD)
            let circs = try dec.decode([SocialCircle].self, from: cD)
            let mems = try dec.decode([SocialCircleMember].self, from: mD)
            let goals = (try? dec.decode([SocialCircleGoal].self, from: gD)) ?? []
            let snaps = try dec.decode([SocialDailySnapshot].self, from: sD)
            let reacts = try dec.decode([SocialReaction].self, from: rD)
            let challs = try dec.decode([SocialChallenge].self, from: chD)
            let blocks = bD.flatMap { try? dec.decode([SocialBlockRecord].self, from: $0) } ?? []

            var pMap: [String: SocialProfile] = [:]
            for p in profs { pMap[p.userId] = p }
            profilesById = pMap
            if let mine = pMap[uid] { myProfile = mine }

            friendships = frs
            circles = circs
            circleMembers = mems
            circleGoals = goals
            reactionsToday = reacts
            challenges = challs
            blockedUserIds = Set(blocks.map(\.blockedId))

            var sMap: [String: [String: SocialDailySnapshot]] = [:]
            for s in snaps {
                var u = sMap[s.userId] ?? [:]
                u[s.dateIso] = s
                sMap[s.userId] = u
            }
            snapshotsByUser = sMap
            lastSyncedAt = Date()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - Friendships, Circles, Reactions & 1v1 Challenges

    func sendFriendRequest(code: String, store: ImprovingStore) async -> Bool {
        let norm = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !norm.isEmpty else {
            errorMessage = "Introduce el código de tu amigo (ej. IMPR-7K4Q)."
            return false
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let data = try await authedRequest(
                path: "/rest/v1/rpc/send_friend_request_by_code",
                method: "POST",
                jsonBody: ["p_friend_code": norm]
            )
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let st = (obj["status"] as? String) ?? "pending"
                let name = (obj["display_name"] as? String) ?? "tu amigo"
                switch st {
                case "accepted": statusBanner = "¡Ya eres amigo de \(name)!"
                case "already_friends": statusBanner = "Ya estás conectado con \(name)."
                case "already_pending": statusBanner = "Ya tenías una solicitud pendiente con \(name)."
                default: statusBanner = "Solicitud enviada a \(name)."
                }
            }
            await refreshAll(store: store)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func respondToFriendRequest(friendshipId: String, accept: Bool, store: ImprovingStore) async {
        guard AppSecurityGuard.isValidUUID(friendshipId) else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let newStatus = accept ? "accepted" : "declined"
            _ = try await authedRequest(
                path: "/rest/v1/friendships?id=eq.\(friendshipId)",
                method: "PATCH",
                jsonBody: ["status": newStatus, "updated_at": AppFormatters.iso8601UTCString(from: Date())]
            )
            statusBanner = accept ? "Solicitud aceptada." : "Solicitud rechazada."
            await refreshAll(store: store, forceBioUpload: accept)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func removeFriendship(friendshipId: String, store: ImprovingStore) async {
        guard AppSecurityGuard.isValidUUID(friendshipId) else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await authedRequest(path: "/rest/v1/friendships?id=eq.\(friendshipId)", method: "DELETE")
            await refreshAll(store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createCircle(name: String, iconEmoji: String, focusMetric: SocialRankingMetric, store: ImprovingStore) async -> SocialCircle? {
        guard let uid = currentUserId else { return nil }
        let cleanName = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(36))
        guard !cleanName.isEmpty else {
            errorMessage = "Pon un nombre al grupo."
            return nil
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let inviteCode = Self.generateShortCode(prefix: "TEAM", length: 5)
            let body: [String: Any] = [
                "owner_id": uid,
                "name": cleanName,
                "icon_emoji": iconEmoji,
                "invite_code": inviteCode,
                "focus_metric": focusMetric.rawValue
            ]
            let data = try await authedRequest(
                path: "/rest/v1/social_circles",
                method: "POST",
                jsonBody: body,
                extraHeaders: ["Prefer": "return=representation"]
            )
            let createdList = try JSONDecoder().decode([SocialCircle].self, from: data)
            guard let created = createdList.first else { return nil }
            // Add owner as member
            _ = try await authedRequest(
                path: "/rest/v1/social_circle_members",
                method: "POST",
                jsonBody: ["circle_id": created.id, "user_id": uid, "role": "owner"]
            )
            statusBanner = "Grupo «\(created.name)» creado · Código \(created.inviteCode)"
            await refreshAll(store: store)
            return created
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    func joinCircle(code: String, store: ImprovingStore) async -> Bool {
        let norm = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !norm.isEmpty else {
            errorMessage = "Introduce el código del grupo (ej. TEAM-9P2X)."
            return false
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let data = try await authedRequest(
                path: "/rest/v1/rpc/join_circle_by_code",
                method: "POST",
                jsonBody: ["p_invite_code": norm]
            )
            if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let cname = obj["name"] as? String {
                statusBanner = "Te has unido al grupo «\(cname)»."
            }
            await refreshAll(store: store, forceBioUpload: true)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func leaveOrDeleteCircle(_ circle: SocialCircle, store: ImprovingStore) async {
        guard let uid = currentUserId else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            if circle.ownerId == uid {
                _ = try await authedRequest(path: "/rest/v1/social_circles?id=eq.\(circle.id)", method: "DELETE")
            } else {
                _ = try await authedRequest(
                    path: "/rest/v1/social_circle_members?circle_id=eq.\(circle.id)&user_id=eq.\(uid)",
                    method: "DELETE"
                )
            }
            await refreshAll(store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func sendReaction(toUserId: String, dateIso: String, emoji: String) async {
        guard let me = currentUserId, me != toUserId else { return }
        // Optimistic UI update!
        if let idx = reactionsToday.firstIndex(where: { $0.senderId == me && $0.targetUserId == toUserId && $0.dateIso == dateIso }) {
            reactionsToday[idx].emoji = emoji
        } else {
            reactionsToday.append(
                SocialReaction(id: UUID().uuidString, senderId: me, targetUserId: toUserId, dateIso: dateIso, emoji: emoji, createdAt: nil)
            )
        }
        do {
            let body: [String: Any] = [
                "sender_id": me,
                "target_user_id": toUserId,
                "date_iso": dateIso,
                "emoji": emoji
            ]
            _ = try await authedRequest(
                path: "/rest/v1/social_reactions?on_conflict=sender_id,target_user_id,date_iso",
                method: "POST",
                jsonBody: body,
                extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
            )
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func createChallenge(
        opponentId: String,
        metric: SocialRankingMetric,
        scoringMode: SocialChallengeScoringMode = .total,
        store: ImprovingStore
    ) async -> Bool {
        guard let me = currentUserId, me != opponentId else { return false }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let startIso = store.isoFormatter.string(from: today)
        let endIso = cal.date(byAdding: .day, value: 6, to: today).map { store.isoFormatter.string(from: $0) } ?? startIso
        do {
            let body: [String: Any] = [
                "challenger_id": me,
                "opponent_id": opponentId,
                "metric": metric.rawValue,
                "scoring_mode": scoringMode.rawValue,
                "start_date_iso": startIso,
                "end_date_iso": endIso,
                "status": "pending"
            ]
            _ = try await authedRequest(path: "/rest/v1/social_challenges", method: "POST", jsonBody: body)
            statusBanner = "Reto de 7 días (\(scoringMode.shortBadge)) enviado."
            await refreshAll(store: store)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Saves or clears today's short Moment note (<= 90 chars) and mood tag on the user's daily snapshot.
    func saveDailyMoment(
        dateIso: String,
        note: String,
        moodTag: SocialMoodTag?,
        store: ImprovingStore
    ) async -> Bool {
        guard let uid = currentUserId else { return false }
        let trimmed = String(note.trimmingCharacters(in: .whitespacesAndNewlines).prefix(90))
        let cleanNote: String? = trimmed.isEmpty ? nil : trimmed
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        let existing = snapshotsByUser[uid]?[dateIso]
        let nowIso = AppFormatters.iso8601UTCString(from: Date())
        let baseSnap: SocialDailySnapshot
        if var cur = existing {
            cur.dailyNote = cleanNote
            cur.moodTag = moodTag?.rawValue
            baseSnap = SocialDailySnapshot(
                userId: uid,
                dateIso: dateIso,
                recoveryPct: cur.recoveryPct,
                sleepPct: cur.sleepPct,
                sleepMinutes: cur.sleepMinutes,
                strainPct: cur.strainPct,
                strain21: cur.strain21,
                energyPct: cur.energyPct,
                steps: cur.steps,
                hrvMs: cur.hrvMs,
                rhrBpm: cur.rhrBpm,
                workoutsSummary: cur.workoutsSummary,
                wearableLabel: cur.wearableLabel ?? activeWearableBadge(from: store),
                dailyNote: cleanNote,
                moodTag: moodTag?.rawValue,
                updatedAt: nowIso
            )
        } else {
            baseSnap = SocialDailySnapshot(
                userId: uid,
                dateIso: dateIso,
                wearableLabel: activeWearableBadge(from: store),
                dailyNote: cleanNote,
                moodTag: moodTag?.rawValue,
                updatedAt: nowIso
            )
        }

        do {
            let encoded = try JSONEncoder().encode([baseSnap])
            _ = try await authedRawBodyRequest(
                path: "/rest/v1/social_daily_snapshots?on_conflict=user_id,date_iso",
                method: "POST",
                bodyData: encoded,
                extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
            )
            var myMap = snapshotsByUser[uid] ?? [:]
            myMap[dateIso] = baseSnap
            snapshotsByUser[uid] = myMap
            statusBanner = (cleanNote == nil && moodTag == nil) ? "Momento del día borrado." : "Momento del día publicado."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    /// Creates a shared cooperative goal inside a circle (e.g., 600 active minutes together in 7 days).
    func createCircleGoal(
        circleId: String,
        title: String,
        metric: SocialCircleGoalMetric,
        targetValue: Double,
        durationDays: Int = 7,
        store: ImprovingStore
    ) async -> Bool {
        guard let uid = currentUserId else { return false }
        let cleanTitle = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))
        guard !cleanTitle.isEmpty, targetValue > 0 else {
            errorMessage = "Indica un título y objetivo válido para el reto grupal."
            return false
        }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let clampedDays = max(3, min(durationDays, 30))
        let startIso = store.isoFormatter.string(from: today)
        let endIso = cal.date(byAdding: .day, value: clampedDays - 1, to: today).map { store.isoFormatter.string(from: $0) } ?? startIso
        do {
            let body: [String: Any] = [
                "circle_id": circleId,
                "created_by": uid,
                "title": cleanTitle,
                "metric": metric.rawValue,
                "target_value": targetValue,
                "start_date_iso": startIso,
                "end_date_iso": endIso
            ]
            _ = try await authedRequest(path: "/rest/v1/social_circle_goals", method: "POST", jsonBody: body)
            statusBanner = "Reto cooperativo «\(cleanTitle)» activado."
            await refreshAll(store: store)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func deleteCircleGoal(goalId: String, store: ImprovingStore) async {
        guard AppSecurityGuard.isValidUUID(goalId) else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await authedRequest(path: "/rest/v1/social_circle_goals?id=eq.\(goalId)", method: "DELETE")
            await refreshAll(store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func respondToChallenge(challengeId: String, accept: Bool, store: ImprovingStore) async {
        guard AppSecurityGuard.isValidUUID(challengeId) else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await authedRequest(
                path: "/rest/v1/social_challenges?id=eq.\(challengeId)",
                method: "PATCH",
                jsonBody: ["status": accept ? "active" : "declined"]
            )
            statusBanner = accept ? "¡Reto de 7 días aceptado!" : "Reto rechazado."
            await refreshAll(store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func deleteChallenge(challengeId: String, store: ImprovingStore) async {
        guard AppSecurityGuard.isValidUUID(challengeId) else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await authedRequest(path: "/rest/v1/social_challenges?id=eq.\(challengeId)", method: "DELETE")
            await refreshAll(store: store)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: - UGC Moderation: Block, Unblock & Report (App Store Review Guideline 1.2)

    /// Immediately blocks a user, hides all their content locally and persists the block in Supabase `social_blocks`.
    func blockUser(targetUserId: String, store: ImprovingStore) async -> Bool {
        guard let me = currentUserId, me != targetUserId, AppSecurityGuard.isValidUUID(targetUserId) else { return false }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        blockedUserIds.insert(targetUserId)
        do {
            _ = try await authedRequest(
                path: "/rest/v1/social_blocks?on_conflict=blocker_id,blocked_id",
                method: "POST",
                jsonBody: ["blocker_id": me, "blocked_id": targetUserId],
                extraHeaders: ["Prefer": "resolution=merge-duplicates,return=minimal"]
            )
            if let fid = friendshipId(with: targetUserId) {
                _ = try? await authedRequest(path: "/rest/v1/friendships?id=eq.\(fid)", method: "DELETE")
            }
            statusBanner = "Usuario bloqueado. Su contenido se ha ocultado de inmediato."
            await refreshAll(store: store)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func unblockUser(targetUserId: String, store: ImprovingStore) async -> Bool {
        guard let me = currentUserId, AppSecurityGuard.isValidUUID(targetUserId) else { return false }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            _ = try await authedRequest(
                path: "/rest/v1/social_blocks?blocker_id=eq.\(me)&blocked_id=eq.\(targetUserId)",
                method: "DELETE"
            )
            blockedUserIds.remove(targetUserId)
            statusBanner = "Usuario desbloqueado."
            await refreshAll(store: store)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func reportContent(
        targetUserId: String,
        contentType: String = "profile",
        contentId: String? = nil,
        reason: SocialReportReason,
        details: String
    ) async -> Bool {
        guard let me = currentUserId, me != targetUserId, AppSecurityGuard.isValidUUID(targetUserId) else { return false }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        let safeDetails = String(details.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
        var body: [String: Any] = [
            "reporter_id": me,
            "target_user_id": targetUserId,
            "content_type": contentType,
            "reason": reason.rawValue
        ]
        if let contentId, !contentId.isEmpty { body["content_id"] = contentId }
        if !safeDetails.isEmpty { body["details"] = safeDetails }
        do {
            _ = try await authedRequest(
                path: "/rest/v1/social_reports",
                method: "POST",
                jsonBody: body,
                extraHeaders: ["Prefer": "return=minimal"]
            )
            statusBanner = "Reporte enviado correctamente. Revisaremos este contenido."
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    // MARK: - HTTP Transport with Automatic JWT Refresh

    private func validAccessToken() async throws -> String {
        guard let cur = session else {
            throw NSError(domain: "ImprovingFriends", code: 401, userInfo: [NSLocalizedDescriptionKey: "Sesión no iniciada."])
        }
        if !cur.isExpiredOrNearExpiry {
            return cur.accessToken
        }
        return try await refreshAccessToken(using: cur)
    }

    private func refreshAccessToken(using current: SocialAuthSession) async throws -> String {
        let data = try await rawRequest(
            path: "/auth/v1/token?grant_type=refresh_token",
            method: "POST",
            jsonBody: ["refresh_token": current.refreshToken],
            bearerToken: nil
        )
        let res = try JSONDecoder().decode(AuthResponse.self, from: data)
        guard let at = res.accessToken, let rt = res.refreshToken else {
            clearLocalSocialState()
            throw NSError(domain: "ImprovingFriends", code: 401, userInfo: [NSLocalizedDescriptionKey: "Tu sesión ha caducado. Inicia sesión de nuevo."])
        }
        let refreshed = SocialAuthSession(
            accessToken: at,
            refreshToken: rt,
            userId: res.user?.id ?? current.userId,
            email: res.user?.email ?? current.email,
            expiresAtEpoch: Date().timeIntervalSince1970 + (res.expiresIn ?? 3600)
        )
        persistSession(refreshed)
        return refreshed.accessToken
    }

    private func authedRequest(
        path: String,
        method: String,
        jsonBody: [String: Any]? = nil,
        extraHeaders: [String: String] = [:]
    ) async throws -> Data {
        let bodyData = try jsonBody.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await authedRawBodyRequest(path: path, method: method, bodyData: bodyData, extraHeaders: extraHeaders)
    }

    private func authedRawBodyRequest(
        path: String,
        method: String,
        bodyData: Data?,
        extraHeaders: [String: String] = [:]
    ) async throws -> Data {
        let token = try await validAccessToken()
        do {
            return try await rawBodyRequest(path: path, method: method, bodyData: bodyData, bearerToken: token, extraHeaders: extraHeaders)
        } catch let err as NSError where err.code == 401 {
            guard let cur = session else { throw err }
            let fresh = try await refreshAccessToken(using: cur)
            return try await rawBodyRequest(path: path, method: method, bodyData: bodyData, bearerToken: fresh, extraHeaders: extraHeaders)
        }
    }

    private func rawRequest(
        path: String,
        method: String,
        jsonBody: [String: Any]?,
        bearerToken: String?,
        extraHeaders: [String: String] = [:]
    ) async throws -> Data {
        let bodyData = try jsonBody.map { try JSONSerialization.data(withJSONObject: $0) }
        return try await rawBodyRequest(path: path, method: method, bodyData: bodyData, bearerToken: bearerToken, extraHeaders: extraHeaders)
    }

    private func rawBodyRequest(
        path: String,
        method: String,
        bodyData: Data?,
        bearerToken: String?,
        extraHeaders: [String: String] = [:]
    ) async throws -> Data {
        guard let url = URL(string: path, relativeTo: Self.supabaseBaseURL),
              url.scheme?.lowercased() == "https",
              url.host?.lowercased() == Self.supabaseBaseURL.host?.lowercased() else {
            throw NSError(domain: "ImprovingFriends", code: -1, userInfo: [NSLocalizedDescriptionKey: "URL inválida."])
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.setValue(Self.supabasePublishableKey, forHTTPHeaderField: "apikey")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let bearerToken {
            req.setValue("Bearer \(bearerToken)", forHTTPHeaderField: "Authorization")
        }
        if let bodyData {
            req.httpBody = bodyData
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        for (k, v) in extraHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (data, http) = try await AppSecurityGuard.fetchBoundedData(
            request: req,
            session: urlSession,
            maxBytes: 4 * 1024 * 1024
        )
        if (200...299).contains(http.statusCode) {
            return data
        }
        let parsedErr = (try? JSONDecoder().decode(SupabaseErrorBody.self, from: data))?.friendlyText
            ?? "Error del servidor (\(http.statusCode))."
        throw NSError(domain: "ImprovingFriends", code: http.statusCode, userInfo: [NSLocalizedDescriptionKey: parsedErr])
    }
}
