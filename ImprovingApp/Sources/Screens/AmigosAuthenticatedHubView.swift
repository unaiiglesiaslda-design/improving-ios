import SwiftUI
import UIKit

// MARK: - Authenticated Social Hub (Amigos 2.0 — Smoked Crystal Liquid Glass)

enum AmigosSubTab: String, CaseIterable, Identifiable {
    case amigos = "Amigos"
    case grupos = "Grupos"
    case retos = "Retos"
    var id: String { rawValue }

    var icon: String {
        switch self {
        case .amigos: return "person.2.fill"
        case .grupos: return "trophy.fill"
        case .retos: return "bolt.fill"
        }
    }
}

struct AmigosAuthenticatedHubView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Namespace private var subTabNamespace
    var store: ImprovingStore
    var friends: ImprovingFriendsService

    @State private var selectedSubTab: AmigosSubTab = .amigos
    @State private var feedDayBack: Int = 0 // 0 = Hoy, 1 = Ayer
    @State private var showAddFriendSheet: Bool = false
    @State private var showPrivacySheet: Bool = false
    @State private var showCircleSheet: Bool = false
    @State private var showChallengeSheet: Bool = false
    @State private var showMomentSheet: Bool = false
    @State private var circleForNewGoal: SocialCircle? = nil
    @State private var selectedFriendForDetail: SocialProfile? = nil
    @State private var selectedCircleId: String? = nil
    @State private var selectedMetric: SocialRankingMetric = .strain
    @State private var selectedTimeframe: SocialTimeframe = .today
    @State private var copiedCodeToast: Bool = false

    private var todayIso: String { store.isoFormatter.string(from: Date()) }

    private var activeFeedDateIso: String {
        if feedDayBack == 0 { return todayIso }
        let cal = Calendar.current
        let dt = cal.date(byAdding: .day, value: -feedDayBack, to: cal.startOfDay(for: Date())) ?? Date()
        return store.isoFormatter.string(from: dt)
    }

    var body: some View {
        let _ = colorScheme
        let mySnapToday = friends.currentUserId.flatMap { friends.snapshot(for: $0, dateIso: todayIso) }

        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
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

                // Horizontal "Pulso de Hoy" Avatar Strip (always 1-tap glance across your circle)
                if !friends.acceptedFriends.isEmpty || friends.myProfile != nil {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Text("PULSO DE HOY")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Spacer()
                            if let synced = friends.lastSyncedAt {
                                Text("Act. \(AppFormatters.hhmm.string(from: synced))")
                                    .font(.system(size: 10, weight: .medium, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                        }
                        AmigosPulseAvatarStrip(
                            myProfile: friends.myProfile,
                            mySnapshot: mySnapToday,
                            friends: friends.acceptedFriends,
                            snapshotsByUser: friends.snapshotsByUser,
                            dateIso: todayIso,
                            onTapSelfMoment: { showMomentSheet = true },
                            onSelectFriend: { selectedFriendForDetail = $0 }
                        )
                    }
                }

                subTabPicker

                switch selectedSubTab {
                case .amigos:
                    AmigosFeedSection(
                        store: store,
                        friends: friends,
                        todayIso: todayIso,
                        activeDateIso: activeFeedDateIso,
                        feedDayBack: $feedDayBack,
                        copiedCodeToast: $copiedCodeToast,
                        onOpenAddFriend: { showAddFriendSheet = true },
                        onOpenPrivacy: { showPrivacySheet = true },
                        onOpenMomentEditor: { showMomentSheet = true },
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
                        onOpenCircleSheet: { showCircleSheet = true },
                        onCreateGoal: { circleForNewGoal = $0 }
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
            .padding(.bottom, 128)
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
        .sheet(isPresented: $showMomentSheet) {
            DailyMomentEditorSheet(store: store, friends: friends, dateIso: todayIso)
        }
        .sheet(item: $circleForNewGoal) { circle in
            CreateCircleGoalSheet(store: store, friends: friends, circle: circle)
        }
        .sheet(item: $selectedFriendForDetail) { friend in
            FriendDetailSheet(store: store, friends: friends, friend: friend, todayIso: todayIso)
        }
    }

    private var headerBar: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Amigos")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                Button {
                    AppHaptics.selection()
                    showPrivacySheet = true
                } label: {
                    let stealth = friends.myProfile?.stealthMode == true
                    HStack(spacing: 5) {
                        Circle()
                            .fill(stealth ? AiRedesignPalette.primaryAccent : DetailSemanticColors.recoveryGreen)
                            .frame(width: 6.5, height: 6.5)
                        Text(stealth ? "Modo Sigilo activo" : "Compartiendo · \(friends.activeWearableBadge(from: store))")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(stealth ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                        if friends.isMfaEnabled {
                            Image(systemName: "checkmark.shield.fill")
                                .font(.system(size: 10.5, weight: .bold))
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4.5)
                    .background(AiLiquidGlassCapsule(tint: stealth ? AiRedesignPalette.primaryAccent : nil))
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if friends.isLoading {
                ProgressView()
                    .scaleEffect(0.8)
                    .tint(AiRedesignPalette.textSecondary)
            }

            AiCircleIconButton(
                systemName: "person.badge.plus",
                size: 40,
                iconSize: 15.5,
                foreground: AiRedesignPalette.textPrimary
            ) {
                AppHaptics.lightImpact()
                showAddFriendSheet = true
            }
            .accessibilityLabel("Añadir amigo")

            Button {
                AppHaptics.lightImpact()
                showPrivacySheet = true
            } label: {
                let emoji = friends.myProfile?.avatarEmoji ?? "🏃"
                let col = ImprovingFriendsService.avatarColor(fromHex: friends.myProfile?.avatarColorHex ?? "10B981")
                Text(emoji)
                    .font(.system(size: 17))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(col.opacity(AiRedesignPalette.isDark ? 0.24 : 0.18)))
                    .overlay(Circle().strokeBorder(col.opacity(0.55), lineWidth: 1.0))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Perfil y privacidad")
        }
    }

    private var subTabPicker: some View {
        HStack(spacing: 4) {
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
                    withAnimation(.spring(response: 0.30, dampingFraction: 0.80)) {
                        selectedSubTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 11.5, weight: .semibold))
                        Text(tab.rawValue)
                            .font(.system(size: 13, weight: isSelected ? .bold : .medium, design: .rounded))
                        if badgeCount > 0 {
                            Text("\(badgeCount)")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(Capsule().fill(DetailSemanticColors.hrCoral))
                        }
                    }
                    .foregroundColor(isSelected ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9.5)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(AiRedesignPalette.glassPillGradient)
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(AiRedesignPalette.glassRimGradient(), lineWidth: 0.9)
                                )
                                .matchedGeometryEffect(id: "amigosSubTabPill", in: subTabNamespace)
                        }
                    }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule(style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(Capsule(style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
    }

    private var pendingInboxSection: some View {
        VStack(spacing: 9) {
            ForEach(friends.incomingFriendRequests) { item in
                AiSurfaceCard(cornerRadius: 18, borderColor: AiRedesignPalette.primaryAccent.opacity(0.45), ambientTint: AiRedesignPalette.primaryAccent) {
                    HStack(spacing: 10) {
                        AmigosAvatarCircle(
                            emoji: item.otherProfile?.avatarEmoji ?? "🏃",
                            colorHex: item.otherProfile?.avatarColorHex ?? "3B82F6",
                            size: 40
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.otherProfile?.displayName ?? "Nuevo amigo")
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("Quiere conectar contigo en Improving")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            AppHaptics.lightImpact()
                            Task { await friends.respondToFriendRequest(friendshipId: item.friendship.id, accept: false, store: store) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(AiRedesignPalette.nestedTile))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.success()
                            Task { await friends.respondToFriendRequest(friendshipId: item.friendship.id, accept: true, store: store) }
                        } label: {
                            Text("Aceptar")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7.5)
                                .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(13)
                }
            }

            ForEach(friends.pendingIncomingChallenges) { challenge in
                let sender = friends.profilesById[challenge.challengerId]
                let metric = SocialRankingMetric(rawValue: challenge.metric) ?? .strain
                let accent = AmigosSemantic.metricColor(for: metric)
                AiSurfaceCard(cornerRadius: 18, borderColor: accent.opacity(0.45), ambientTint: accent) {
                    HStack(spacing: 10) {
                        AiGlassIconBadge(systemName: metric.icon, tint: accent, size: 38, iconSize: 16)

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Reto 7d de \(sender?.displayName ?? "tu amigo")")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("\(metric.label) · \(challenge.resolvedScoringMode.shortBadge)")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        Spacer(minLength: 4)
                        Button {
                            Task { await friends.respondToChallenge(challengeId: challenge.id, accept: false, store: store) }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(AiRedesignPalette.nestedTile))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.success()
                            Task { await friends.respondToChallenge(challengeId: challenge.id, accept: true, store: store) }
                        } label: {
                            Text("Aceptar")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7.5)
                                .background(AiLiquidPrimaryPill(tint: accent))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(13)
                }
            }
        }
    }
}

// MARK: - Sub-Tab 1: Amigos Feed & Moments

private struct AmigosFeedSection: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let todayIso: String
    let activeDateIso: String
    @Binding var feedDayBack: Int
    @Binding var copiedCodeToast: Bool
    let onOpenAddFriend: () -> Void
    let onOpenPrivacy: () -> Void
    let onOpenMomentEditor: () -> Void
    let onSelectFriend: (SocialProfile) -> Void

    var body: some View {
        let highlights = ImprovingFriendsService.computeActivityHighlights(
            friends: friends.acceptedFriends,
            snapshotsByUser: friends.snapshotsByUser,
            dateIso: activeDateIso
        )

        VStack(alignment: .leading, spacing: 14) {
            myStatusAndMomentCard

            if friends.acceptedFriends.isEmpty {
                AiSurfaceCard(cornerRadius: 22, ambientTint: DetailSemanticColors.recoveryGreen) {
                    VStack(spacing: 12) {
                        AiGlassIconBadge(systemName: "figure.run.circle.fill", tint: DetailSemanticColors.recoveryGreen, size: 54, iconSize: 26)
                        Text("Todavía no tienes amigos añadidos")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Comparte tu código privado o introduce el código de un amigo para ver su pulso diario, momentos, podios y retos 1v1.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .multilineTextAlignment(.center)
                        Button {
                            AppHaptics.lightImpact()
                            onOpenAddFriend()
                        } label: {
                            Label("Añadir amigo por código", systemImage: "person.badge.plus")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                                .padding(.horizontal, 20)
                                .padding(.vertical, 12)
                                .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else {
                // Quick Hoy / Ayer date filter bar
                HStack(spacing: 8) {
                    Text(feedDayBack == 0 ? "HOY · TUS AMIGOS (\(friends.acceptedFriends.count))" : "AYER · TUS AMIGOS (\(friends.acceptedFriends.count))")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.6)
                        .foregroundColor(AiRedesignPalette.textMuted)
                    Spacer()
                    HStack(spacing: 3) {
                        dayChip(title: "Hoy", selected: feedDayBack == 0) {
                            AppHaptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) { feedDayBack = 0 }
                        }
                        dayChip(title: "Ayer", selected: feedDayBack == 1) {
                            AppHaptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) { feedDayBack = 1 }
                        }
                    }
                    .padding(3)
                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                }

                // Live Activity, Workouts, Peak Recovery & Empathy Highlights Strip
                if !highlights.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("ACTIVIDAD Y MOMENTOS")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textMuted)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(highlights) { item in
                                    AmigosActivityHighlightCard(
                                        highlight: item,
                                        onTapProfile: { onSelectFriend(item.profile) },
                                        onQuickReact: { emoji in
                                            Task { await friends.sendReaction(toUserId: item.profile.userId, dateIso: activeDateIso, emoji: emoji) }
                                        }
                                    )
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                // Rich Liquid Glass Friend Cards with Mini-Rings, 7d Sparkline, Moments & Animated Reactions
                ForEach(friends.acceptedFriends) { friend in
                    let snap = friends.snapshot(for: friend.userId, dateIso: activeDateIso)
                    let streak = ImprovingFriendsService.computeActiveStreakDays(
                        userId: friend.userId,
                        todayIso: todayIso,
                        snapshotsByUser: friends.snapshotsByUser
                    )
                    let recSeries7 = ImprovingFriendsService.trailingMetricSeries(
                        for: friend.userId,
                        metric: .recovery,
                        days: 7,
                        todayIso: activeDateIso,
                        snapshotsByUser: friends.snapshotsByUser
                    )
                    FriendTodayCardView(
                        friend: friend,
                        snapshot: snap,
                        streakDays: streak,
                        recoverySeries7d: recSeries7,
                        reactions: friends.reactions(for: friend.userId, dateIso: activeDateIso),
                        myEmoji: friends.myReactionEmoji(to: friend.userId, dateIso: activeDateIso),
                        onTapCard: { onSelectFriend(friend) },
                        onReact: { emoji in
                            Task { await friends.sendReaction(toUserId: friend.userId, dateIso: activeDateIso, emoji: emoji) }
                        }
                    )
                }
            }
        }
    }

    private func dayChip(title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: selected ? .bold : .medium, design: .rounded))
                .foregroundColor(selected ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 4.5)
                .background(
                    Group {
                        if selected {
                            Capsule().fill(AiRedesignPalette.glassPillGradient)
                                .overlay(Capsule().strokeBorder(AiRedesignPalette.glassRimGradient(), lineWidth: 0.7))
                        } else {
                            Color.clear
                        }
                    }
                )
        }
        .buttonStyle(.plain)
    }

    private var myStatusAndMomentCard: some View {
        let profile = friends.myProfile
        let code = profile?.friendCode ?? "IMPR-..."
        let mySnap = friends.currentUserId.flatMap { friends.snapshot(for: $0, dateIso: activeDateIso) }
        let myMood = mySnap?.moodTag.flatMap(SocialMoodTag.init(rawValue:))
        let myNote = mySnap?.dailyNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        let myStreak = friends.currentUserId.map {
            ImprovingFriendsService.computeActiveStreakDays(userId: $0, todayIso: todayIso, snapshotsByUser: friends.snapshotsByUser)
        } ?? 0
        let shareMsg = "Añádeme en Improving para compartir recuperación, sueño y retos con cualquier reloj. Mi código: \(code)"

        return AiSurfaceCard(cornerRadius: 22, ambientTint: profile?.stealthMode == true ? AiRedesignPalette.primaryAccent : DetailSemanticColors.recoveryGreen) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    AmigosAvatarCircle(
                        emoji: profile?.avatarEmoji ?? "🏃",
                        colorHex: profile?.avatarColorHex ?? "10B981",
                        size: 42
                    )
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 6) {
                            Text(profile?.displayName ?? "Mi perfil")
                                .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("Tú")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                            if myStreak >= 2 {
                                Text("🔥 \(myStreak)d")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.amberPillFg)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(AiRedesignPalette.amberPillBg))
                            }
                        }
                        Text(profile?.stealthMode == true ? "Modo Sigilo · Nadie ve tus cifras" : "Código privado: \(code)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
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
                            .foregroundColor(copiedCodeToast ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.nestedTile))
                            .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)

                    ShareLink(item: shareMsg) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.nestedTile))
                            .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                    }
                }

                // Daily Moment CTA / Active Note Banner (Phase 2 — WHOOP Humans style)
                if profile?.stealthMode == true {
                    Button(action: onOpenPrivacy) {
                        HStack(spacing: 7) {
                            Image(systemName: "eye.slash.fill")
                                .font(.system(size: 12))
                            Text("Modo Sigilo activo · Toca aquí para volver a compartir")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                } else {
                    Button {
                        AppHaptics.selection()
                        onOpenMomentEditor()
                    } label: {
                        AiGlassInsetTile(cornerRadius: 13, borderAccent: myMood?.tintColor.opacity(0.45)) {
                            HStack(spacing: 8) {
                                if let mood = myMood {
                                    Text(mood.emoji)
                                        .font(.system(size: 15))
                                } else {
                                    Image(systemName: "quote.bubble")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                }

                                if let note = myNote, !note.isEmpty {
                                    VStack(alignment: .leading, spacing: 1) {
                                        if let mood = myMood {
                                            Text("Tu momento · \(mood.label)")
                                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                                .foregroundColor(mood.tintColor)
                                        }
                                        Text("«\(note)»")
                                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .lineLimit(2)
                                    }
                                } else if let mood = myMood {
                                    Text("Tu estado hoy: \(mood.label)")
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                } else {
                                    Text("Añadir momento o nota breve del día…")
                                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }

                                Spacer(minLength: 4)

                                Image(systemName: "pencil")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9.5)
                        }
                    }
                    .buttonStyle(.plain)

                    if let s = mySnap {
                        AmigosMiniRingsTrio(snapshot: s, compact: true)
                    }
                }
            }
            .padding(15)
        }
    }
}

private struct FriendTodayCardView: View {
    let friend: SocialProfile
    let snapshot: SocialDailySnapshot?
    let streakDays: Int
    let recoverySeries7d: [Double?]
    let reactions: [SocialReaction]
    let myEmoji: String?
    let onTapCard: () -> Void
    let onReact: (String) -> Void

    var body: some View {
        let isRedDay = !friend.stealthMode && ((snapshot?.recoveryPct ?? 100) < 34)
        let recTint = friend.stealthMode ? AiRedesignPalette.primaryAccent : AmigosSemantic.recoveryColor(for: snapshot?.recoveryPct)
        let mood = friend.stealthMode ? nil : snapshot?.moodTag.flatMap(SocialMoodTag.init(rawValue:))
        let note = friend.stealthMode ? nil : snapshot?.dailyNote?.trimmingCharacters(in: .whitespacesAndNewlines)

        AiSurfaceCard(cornerRadius: 22, borderColor: isRedDay ? DetailSemanticColors.hrCoral.opacity(0.35) : nil, ambientTint: snapshot != nil ? recTint : nil) {
            VStack(alignment: .leading, spacing: 12) {
                Button(action: onTapCard) {
                    HStack(spacing: 10) {
                        AmigosAvatarCircle(emoji: friend.avatarEmoji, colorHex: friend.avatarColorHex, size: 42)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(friend.displayName)
                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .lineLimit(1)
                                Text(snapshot?.wearableLabel ?? friend.wearableBadge)
                                    .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                if streakDays >= 3 && !friend.stealthMode {
                                    Text("🔥\(streakDays)d")
                                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.amberPillFg)
                                }
                            }
                            Text(statusSubtitle)
                                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                                .foregroundColor(isRedDay ? DetailSemanticColors.hrCoral : AiRedesignPalette.textMuted)
                        }

                        Spacer(minLength: 6)

                        if !friend.stealthMode && recoverySeries7d.compactMap({ $0 }).count >= 2 {
                            VStack(alignment: .trailing, spacing: 2) {
                                AmigosMiniSparkline(values: recoverySeries7d, tint: recTint)
                                    .frame(width: 56, height: 22)
                                Text("7d")
                                    .font(.system(size: 9, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                        }

                        Image(systemName: "chevron.right")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
                .buttonStyle(.plain)

                if friend.stealthMode {
                    HStack(spacing: 7) {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 12))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        Text("En Modo Sigilo hoy")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))
                } else if let snap = snapshot {
                    if let note, !note.isEmpty {
                        HStack(spacing: 7) {
                            if let mood {
                                Text("\(mood.emoji) \(mood.label)")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundColor(mood.tintColor)
                                    .padding(.horizontal, 7.5)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(mood.tintColor.opacity(0.14)))
                            }
                            Text("«\(note)»")
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 11).fill(AiRedesignPalette.nestedTile))
                    } else if let mood {
                        HStack(spacing: 6) {
                            Text("\(mood.emoji) \(mood.label)")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .foregroundColor(mood.tintColor)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3.5)
                                .background(Capsule().fill(mood.tintColor.opacity(0.14)))
                            Spacer(minLength: 0)
                        }
                    }

                    AmigosMiniRingsTrio(snapshot: snap, compact: false)

                    if let extraLine = extraVitalsLine(for: snap) {
                        Text(extraLine)
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    if !snap.workoutsSummary.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(snap.workoutsSummary.prefix(4)) { wk in
                                    HStack(spacing: 5) {
                                        Image(systemName: "flame.fill")
                                            .font(.system(size: 10))
                                            .foregroundColor(DetailSemanticColors.strainWarm)
                                        Text("\(wk.title) · \(wk.durationMin)m · \(wk.strainPct)%")
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5.5)
                                    .background(Capsule().fill(AiRedesignPalette.amberPillBg))
                                    .overlay(Capsule().strokeBorder(DetailSemanticColors.strainWarm.opacity(0.28), lineWidth: 0.7))
                                }
                            }
                        }
                    }
                } else {
                    Text("Aún no ha sincronizado datos en esta fecha.")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }

                // Animated Contextual Reaction Bar (Celebration + Empathetic Red-Day Support)
                AmigosAnimatedReactionBar(
                    reactions: reactions,
                    myEmoji: myEmoji,
                    isLowRecoveryDay: isRedDay,
                    onReact: onReact
                )
            }
            .padding(15)
        }
    }

    private var statusSubtitle: String {
        if friend.stealthMode { return "Privacidad activa" }
        guard let snap = snapshot else { return "Sin sincronización" }
        if let rec = snap.recoveryPct, rec < 34 {
            return "Recuperación baja (\(rec)%) · Mándale ánimo"
        }
        if !snap.workoutsSummary.isEmpty {
            return "\(snap.workoutsSummary.count) entreno\(snap.workoutsSummary.count == 1 ? "" : "s") registrado\(snap.workoutsSummary.count == 1 ? "" : "s")"
        }
        return "Sincronizado"
    }

    private func extraVitalsLine(for snap: SocialDailySnapshot) -> String? {
        var parts: [String] = []
        if let eng = snap.energyPct { parts.append("Energía \(eng)%") }
        if let stp = snap.steps {
            let fmt = AppFormatters.decimalEs.string(from: NSNumber(value: stp)) ?? "\(stp)"
            parts.append("\(fmt) pasos")
        }
        if let hrv = snap.hrvMs { parts.append("VFC \(Int(hrv.rounded())) ms") }
        if let rhr = snap.rhrBpm { parts.append("FCR \(Int(rhr.rounded())) ppm") }
        return parts.isEmpty ? nil : parts.joined(separator: "  ·  ")
    }
}

struct AmigosKpiPillRow: View {
    let snapshot: SocialDailySnapshot

    var body: some View {
        AmigosMiniRingsTrio(snapshot: snapshot, compact: true)
    }
}

// MARK: - Sub-Tab 2: Grupos / Círculos — Team Pulse, 3D Podium & Cooperative Goals

private struct AmigosCirclesSection: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let todayIso: String
    @Binding var selectedCircleId: String?
    @Binding var selectedMetric: SocialRankingMetric
    @Binding var selectedTimeframe: SocialTimeframe
    let onOpenCircleSheet: () -> Void
    let onCreateGoal: (SocialCircle) -> Void

    @State private var circlePendingLeave: SocialCircle? = nil
    @State private var copiedCircleCode: Bool = false

    private var activeCircle: SocialCircle? {
        if let id = selectedCircleId, let match = friends.circles.first(where: { $0.id == id }) {
            return match
        }
        return friends.circles.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                AppHaptics.lightImpact()
                onOpenCircleSheet()
            } label: {
                Label("Crear o unirme a un grupo", systemImage: "plus.circle.fill")
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.primaryAccent))
            }
            .buttonStyle(.plain)

            if friends.circles.isEmpty {
                AiSurfaceCard(cornerRadius: 22, ambientTint: DetailSemanticColors.strainWarm) {
                    VStack(spacing: 12) {
                        AiGlassIconBadge(systemName: "trophy.fill", tint: DetailSemanticColors.strainWarm, size: 52, iconSize: 24)
                        Text("Crea tu círculo de entrenamiento")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Arma un grupo con tu equipo, gimnasio o familia para ver el pulso colectivo, podio visual, MVPs del día y retos cooperativos.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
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
                                        .font(.system(size: 13, weight: selected ? .bold : .medium, design: .rounded))
                                        .lineLimit(1)
                                }
                                .foregroundColor(selected ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textSecondary)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8.5)
                                .background(
                                    Group {
                                        if selected {
                                            AiLiquidPrimaryPill(tint: AiRedesignPalette.primaryAccent)
                                        } else {
                                            AiLiquidGlassCapsule()
                                        }
                                    }
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if let circle = activeCircle {
                    let members = friends.members(in: circle.id)
                    let pulse = ImprovingFriendsService.computeCirclePulse(
                        members: members,
                        snapshotsByUser: friends.snapshotsByUser,
                        currentUserId: friends.currentUserId,
                        focusMetric: selectedMetric,
                        todayIso: todayIso
                    )

                    circleTeamPulseCard(circle: circle, pulse: pulse)
                    circleCooperativeGoalsCard(circle: circle, members: members)
                    circleLeaderboardCard(circle, members: members)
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

    private func circleTeamPulseCard(circle: SocialCircle, pulse: SocialCirclePulseSnapshot) -> some View {
        let accent = AmigosSemantic.metricColor(for: selectedMetric)
        return AiSurfaceCard(cornerRadius: 22, ambientTint: accent) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("PULSO DEL EQUIPO HOY")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(accent)
                        Text("\(pulse.trainedTodayCount) de \(pulse.totalMembersCount) entrenaron hoy · \(pulse.activeMembersCount) sincronizados")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer()
                    if pulse.sparkline7d.count >= 2 {
                        AmigosMiniSparkline(values: pulse.sparkline7d.map { Optional($0) }, tint: accent)
                            .frame(width: 68, height: 26)
                    }
                }

                HStack(spacing: 8) {
                    teamMetricTile(label: "Recup. media", value: pulse.avgRecoveryPct.map { "\($0)%" } ?? "—", tint: AmigosSemantic.recoveryColor(for: pulse.avgRecoveryPct))
                    teamMetricTile(label: "Sueño medio", value: pulse.avgSleepPct.map { "\($0)%" } ?? "—", tint: DetailSemanticColors.sleepBlue)
                    teamMetricTile(label: "Esfuerzo", value: pulse.avgStrainPct.map { "\($0)%" } ?? "—", tint: DetailSemanticColors.strainWarm)
                }

                if pulse.mvpRecovery != nil || pulse.mvpStrain != nil || pulse.mvpSleep != nil {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            if let m = pulse.mvpRecovery {
                                mvpChip(title: "MVP Rec.", profile: m.profile, value: "\(m.value)%", tint: DetailSemanticColors.recoveryGreen)
                            }
                            if let m = pulse.mvpStrain {
                                mvpChip(title: "MVP Esf.", profile: m.profile, value: "\(m.value)%", tint: DetailSemanticColors.strainWarm)
                            }
                            if let m = pulse.mvpSleep {
                                mvpChip(title: "MVP Sueño", profile: m.profile, value: "\(m.value)%", tint: DetailSemanticColors.sleepBlue)
                            }
                        }
                    }
                }
            }
            .padding(15)
        }
    }

    private func teamMetricTile(label: String, value: String, tint: Color) -> some View {
        AiGlassInsetTile(cornerRadius: 13) {
            VStack(alignment: .leading, spacing: 3) {
                Text(label)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineLimit(1)
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(value == "—" ? AiRedesignPalette.textMuted : tint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
        }
    }

    private func mvpChip(title: String, profile: SocialProfile, value: String, tint: Color) -> some View {
        HStack(spacing: 5) {
            Text(profile.avatarEmoji)
                .font(.system(size: 12))
            Text("\(title):")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textSecondary)
            Text(profile.displayName.split(separator: " ").first.map(String.init) ?? profile.displayName)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
            Text(value)
                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(tint)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Capsule().fill(tint.opacity(0.12)))
        .overlay(Capsule().strokeBorder(tint.opacity(0.28), lineWidth: 0.7))
    }

    private func circleCooperativeGoalsCard(circle: SocialCircle, members: [SocialProfile]) -> some View {
        let goals = friends.goals(in: circle.id)
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("RETOS COOPERATIVOS DEL EQUIPO")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.6)
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Text("Sumad entre todos un objetivo semanal compartido")
                            .font(.system(size: 11.5, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    Spacer()
                    Button {
                        AppHaptics.lightImpact()
                        onCreateGoal(circle)
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "plus")
                                .font(.system(size: 10.5, weight: .bold))
                            Text("Nuevo")
                                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.activeGreen))
                    }
                    .buttonStyle(.plain)
                }

                if goals.isEmpty {
                    AiGlassInsetTile(cornerRadius: 14) {
                        HStack(spacing: 10) {
                            Image(systemName: "hands.and.sparkles.fill")
                                .font(.system(size: 18))
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                            Text("Sin reto grupal activo. Crea una meta común (ej. 600 min activos o 15 entrenos entre todo el grupo).")
                                .font(.system(size: 12, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(12)
                    }
                } else {
                    ForEach(goals) { goal in
                        let prog = ImprovingFriendsService.computeCircleGoalProgress(
                            goal: goal,
                            members: members,
                            snapshotsByUser: friends.snapshotsByUser,
                            currentUserId: friends.currentUserId,
                            todayIso: todayIso
                        )
                        let canDel = (goal.createdBy == friends.currentUserId || circle.ownerId == friends.currentUserId)
                        AmigosCircleGoalCard(goal: goal, progress: prog, canDelete: canDel) {
                            Task { await friends.deleteCircleGoal(goalId: goal.id, store: store) }
                        }
                    }
                }
            }
            .padding(15)
        }
    }

    private func circleLeaderboardCard(_ circle: SocialCircle, members: [SocialProfile]) -> some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let isos: [String] = (0..<selectedTimeframe.daysCount).compactMap { back in
            cal.date(byAdding: .day, value: -back, to: today).map { store.isoFormatter.string(from: $0) }
        }
        let entries = ImprovingFriendsService.computeLeaderboard(
            profiles: members,
            snapshotsByUser: friends.snapshotsByUser,
            currentUserId: friends.currentUserId,
            metric: selectedMetric,
            timeframe: selectedTimeframe,
            dateIsos: isos
        )
        let topScore = max(entries.filter { !$0.isStealthHidden && $0.daysWithData > 0 }.map(\.scoreValue).max() ?? 1.0, 1.0)
        let inviteShare = "Únete a mi grupo «\(circle.name)» en Improving con el código: \(circle.inviteCode)"

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    Text(circle.iconEmoji)
                        .font(.system(size: 25))
                        .frame(width: 44, height: 44)
                        .background(Circle().fill(AiRedesignPalette.nestedTile))
                        .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(circle.name)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("\(members.count) miembro\(members.count == 1 ? "" : "s") · Código \(circle.inviteCode)")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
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
                            .foregroundColor(copiedCircleCode ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.nestedTile))
                    }
                    .buttonStyle(.plain)

                    ShareLink(item: inviteShare) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.nestedTile))
                    }
                }

                // Metric switcher
                HStack(spacing: 5) {
                    ForEach(SocialRankingMetric.allCases) { m in
                        let sel = (selectedMetric == m)
                        let accent = AmigosSemantic.metricColor(for: m)
                        Button {
                            AppHaptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) { selectedMetric = m }
                        } label: {
                            Text(m.label)
                                .font(.system(size: 10.5, weight: sel ? .bold : .medium, design: .rounded))
                                .foregroundColor(sel ? .white : AiRedesignPalette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(Capsule().fill(sel ? accent : AiRedesignPalette.nestedTile))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .buttonStyle(.plain)
                    }
                }

                // Timeframe switcher
                HStack(spacing: 4) {
                    ForEach(SocialTimeframe.allCases) { tf in
                        let sel = (selectedTimeframe == tf)
                        Button {
                            AppHaptics.selection()
                            withAnimation(.easeOut(duration: 0.18)) { selectedTimeframe = tf }
                        } label: {
                            Text(tf.rawValue)
                                .font(.system(size: 11, weight: sel ? .bold : .medium, design: .rounded))
                                .foregroundColor(sel ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6.5)
                                .background(Capsule().fill(sel ? AiRedesignPalette.card : .clear))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(Capsule().fill(AiRedesignPalette.nestedTile))

                // 3D Glossy Podium (2nd - 1st - 3rd)
                AmigosCirclePodiumView(entries: entries, metric: selectedMetric)

                // Full Ranked Table with Liquid Progress Accent
                VStack(spacing: 7) {
                    ForEach(entries) { entry in
                        leaderboardRow(entry, topScore: topScore)
                    }
                }

                Divider().background(AiRedesignPalette.divider)

                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        circlePendingLeave = circle
                    } label: {
                        Label(
                            circle.ownerId == friends.currentUserId ? "Eliminar grupo" : "Salir del grupo",
                            systemImage: "rectangle.portrait.and.arrow.right"
                        )
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(DetailSemanticColors.hrCoral)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(15)
        }
    }

    private func leaderboardRow(_ entry: SocialLeaderboardEntry, topScore: Double) -> some View {
        let accent = AmigosSemantic.metricColor(for: selectedMetric)
        let frac = (!entry.isStealthHidden && entry.daysWithData > 0) ? min(max(entry.scoreValue / topScore, 0.05), 1.0) : 0
        let medal: String = switch entry.rank {
        case 1: "🥇"
        case 2: "🥈"
        case 3: "🥉"
        default: "#\(entry.rank)"
        }
        return AiGlassInsetTile(cornerRadius: 14, borderAccent: entry.isCurrentUser ? accent.opacity(0.45) : nil) {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Text(medal)
                        .font(.system(size: entry.rank <= 3 ? 16 : 12.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textMuted)
                        .frame(width: 28)

                    AmigosAvatarCircle(emoji: entry.profile.avatarEmoji, colorHex: entry.profile.avatarColorHex, size: 34)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 5) {
                            Text(entry.profile.displayName)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            if entry.isCurrentUser {
                                Text("Tú")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                            }
                        }
                        Text(entry.profile.wearableBadge)
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }

                    Spacer()

                    if entry.isStealthHidden {
                        Image(systemName: "eye.slash.fill")
                            .font(.system(size: 13))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                    } else if entry.daysWithData == 0 {
                        Text("—")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    } else {
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(selectedMetric.formattedValue(entry.scoreValue))
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(accent)
                            if selectedTimeframe != .today {
                                Text("media \(entry.daysWithData)d")
                                    .font(.system(size: 9.5, weight: .medium, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                        }
                    }
                }

                if frac > 0 {
                    AiLiquidProgressBar(fraction: frac, tint: accent, height: 4.5)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 9)
        }
    }
}

// MARK: - Sub-Tab 3: Retos 1v1 — Day-by-Day Breakdown, Fair Scoring & H2H Trophy Showcase

private struct AmigosChallengesSection: View {
    var store: ImprovingStore
    var friends: ImprovingFriendsService
    let todayIso: String
    let onCreateChallenge: () -> Void

    var body: some View {
        let me = friends.currentUserId ?? ""
        let liveList = friends.liveChallenges(asOf: todayIso)
        let doneList = friends.completedChallenges(asOf: todayIso)
        let h2h = ImprovingFriendsService.computeHeadToHead(
            myUserId: me,
            challenges: friends.challenges,
            snapshotsByUser: friends.snapshotsByUser,
            todayIso: todayIso
        )

        VStack(alignment: .leading, spacing: 14) {
            if h2h.completedCount > 0 {
                AiSurfaceCard(cornerRadius: 20, ambientTint: DetailSemanticColors.strainWarm) {
                    HStack(spacing: 12) {
                        AiGlassIconBadge(systemName: "trophy.fill", tint: DetailSemanticColors.strainWarm, size: 42, iconSize: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("VITRINA DE DUELOS 1v1")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text("\(h2h.wins) victorias · \(h2h.draws) empates · \(h2h.losses) derrotas")
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        Spacer()
                    }
                    .padding(14)
                }
            }

            Button {
                AppHaptics.lightImpact()
                onCreateChallenge()
            } label: {
                Label("Lanzar reto 1v1 de 7 días", systemImage: "bolt.fill")
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12.5)
                    .background(
                        Group {
                            if friends.acceptedFriends.isEmpty {
                                Capsule().fill(AiRedesignPalette.trackFill)
                            } else {
                                AiLiquidPrimaryPill(tint: DetailSemanticColors.strainWarm)
                            }
                        }
                    )
            }
            .disabled(friends.acceptedFriends.isEmpty)
            .buttonStyle(.plain)

            if liveList.isEmpty {
                AiSurfaceCard(cornerRadius: 22, ambientTint: DetailSemanticColors.strainWarm) {
                    VStack(spacing: 12) {
                        AiGlassIconBadge(systemName: "flag.2.crossed.fill", tint: DetailSemanticColors.strainWarm, size: 52, iconSize: 22)
                        Text("Sin retos activos esta semana")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(friends.acceptedFriends.isEmpty
                             ? "Añade al menos un amigo en la pestaña «Amigos» para retarle durante 7 días."
                             : "Desafía a un amigo en Esfuerzo, Recuperación, Sueño o Pasos por acumulado, media justa o días ganados.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(22)
                }
            } else {
                ForEach(liveList) { ch in
                    challengeCard(ch, isFinished: false)
                }
            }

            if !doneList.isEmpty {
                Text("HISTORIAL DE DUELOS (\(doneList.count))")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .tracking(0.6)
                    .foregroundColor(AiRedesignPalette.textMuted)
                    .padding(.top, 4)

                ForEach(doneList.prefix(8)) { ch in
                    challengeCard(ch, isFinished: true)
                }
            }
        }
    }

    private func challengeCard(_ ch: SocialChallenge, isFinished: Bool) -> some View {
        let me = friends.currentUserId ?? ""
        let oppId = (ch.challengerId == me) ? ch.opponentId : ch.challengerId
        let opp = friends.profilesById[oppId]
        let metric = SocialRankingMetric(rawValue: ch.metric) ?? .strain
        let accent = AmigosSemantic.metricColor(for: metric)
        let prog = ImprovingFriendsService.computeChallengeProgress(
            challenge: ch,
            myUserId: me,
            snapshotsByUser: friends.snapshotsByUser,
            todayIso: todayIso
        )
        let totalSum = max(prog.myTotal + prog.opponentTotal, 1.0)
        let myFraction = min(max(prog.myTotal / totalSum, 0.08), 0.92)

        return AiSurfaceCard(cornerRadius: 22, borderColor: isFinished && prog.myWinning ? DetailSemanticColors.recoveryGreen.opacity(0.45) : nil, ambientTint: accent) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    AiGlassIconBadge(systemName: metric.icon, tint: accent, size: 36, iconSize: 15)

                    VStack(alignment: .leading, spacing: 2.5) {
                        Text("Reto \(metric.label) · vs \(opp?.displayName ?? "Amigo")")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        HStack(spacing: 6) {
                            Text(prog.scoringMode.shortBadge)
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(accent)
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(accent.opacity(0.14)))
                            Text(ch.status == "pending"
                                 ? "Esperando respuesta"
                                 : (isFinished ? "Finalizado · \(ch.startDateIso)" : "Día \(prog.daysElapsed) de \(prog.daysTotal)"))
                                .font(.system(size: 11, weight: .medium, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    Spacer()

                    Button {
                        Task { await friends.deleteChallenge(challengeId: ch.id, store: store) }
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12))
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .frame(width: 30, height: 30)
                            .background(Circle().fill(AiRedesignPalette.nestedTile))
                    }
                    .buttonStyle(.plain)
                }

                if ch.status != "pending" {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("TÚ")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(accent)
                            Text(formatChallengeScore(prog.myTotal, metric: metric, mode: prog.scoringMode))
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        Spacer()
                        let statusText: String = {
                            if isFinished {
                                if prog.isTied { return "Empate" }
                                return prog.myWinning ? "🏆 Victoria" : "Derrota"
                            }
                            if prog.isTied { return "Empate" }
                            return prog.myWinning ? "Vas delante" : "Remontando"
                        }()
                        let statusColor: Color = prog.isTied
                            ? AiRedesignPalette.amberPillFg
                            : (prog.myWinning ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral)
                        Text(statusText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundColor(statusColor)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(statusColor.opacity(0.14)))
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text((opp?.displayName.split(separator: " ").first.map(String.init) ?? "Rival").uppercased())
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .lineLimit(1)
                            Text(formatChallengeScore(prog.opponentTotal, metric: metric, mode: prog.scoringMode))
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }

                    AiLiquidProgressBar(fraction: myFraction, tint: accent, height: 8)

                    if !prog.dailyBreakdown.isEmpty {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("JORNADA A JORNADA")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .tracking(0.5)
                                    .foregroundColor(AiRedesignPalette.textMuted)
                                Spacer()
                                Text("Tú \(prog.myDaysWon)d · Rival \(prog.opponentDaysWon)d")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            AmigosChallengeDayDotsStrip(breakdown: prog.dailyBreakdown, accent: accent)
                        }
                    }
                }
            }
            .padding(15)
        }
    }

    private func formatChallengeScore(_ score: Double, metric: SocialRankingMetric, mode: SocialChallengeScoringMode) -> String {
        switch mode {
        case .consistency:
            let n = Int(score.rounded())
            return "\(n) \(n == 1 ? "día" : "días")"
        case .average:
            switch metric {
            case .steps: return metric.formattedValue(score)
            case .strain, .recovery, .sleep: return "\(Int(score.rounded()))%"
            }
        case .total:
            switch metric {
            case .steps: return metric.formattedValue(score)
            case .strain, .recovery, .sleep: return "\(Int(score.rounded())) pts"
            }
        }
    }
}
