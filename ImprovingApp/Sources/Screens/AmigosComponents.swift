import SwiftUI

// MARK: - Amigos 2.0 Semantic Helpers & Reusable Smoked Crystal Liquid Glass Components

enum AmigosSemantic {
    static func recoveryColor(for pct: Int?) -> Color {
        guard let pct else { return AiRedesignPalette.textMuted }
        if pct >= 67 { return DetailSemanticColors.recoveryGreen }
        if pct >= 34 { return DetailSemanticColors.strainWarm }
        return DetailSemanticColors.hrCoral
    }

    static func metricColor(for metric: SocialRankingMetric) -> Color {
        switch metric {
        case .strain: return DetailSemanticColors.strainWarm
        case .recovery: return DetailSemanticColors.recoveryGreen
        case .sleep: return DetailSemanticColors.sleepBlue
        case .steps: return AiRedesignPalette.primaryAccent
        }
    }
}

// MARK: - 1. Horizontal "Pulso de Hoy" Avatar Strip (Oura Circles + WHOOP Humans)

struct AmigosPulseAvatarStrip: View {
    let myProfile: SocialProfile?
    let mySnapshot: SocialDailySnapshot?
    let friends: [SocialProfile]
    let snapshotsByUser: [String: [String: SocialDailySnapshot]]
    let dateIso: String
    let onTapSelfMoment: () -> Void
    let onSelectFriend: (SocialProfile) -> Void

    private var sortedFriends: [SocialProfile] {
        friends.sorted { lhs, rhs in
            let ls = snapshotsByUser[lhs.userId]?[dateIso]
            let rs = snapshotsByUser[rhs.userId]?[dateIso]
            let lScore = (!lhs.stealthMode && ls != nil ? 100 : 0) + ((ls?.workoutsSummary.isEmpty == false) ? 20 : 0) + ((ls?.dailyNote != nil) ? 15 : 0)
            let rScore = (!rhs.stealthMode && rs != nil ? 100 : 0) + ((rs?.workoutsSummary.isEmpty == false) ? 20 : 0) + ((rs?.dailyNote != nil) ? 15 : 0)
            if lScore != rScore { return lScore > rScore }
            return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
        }
    }

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                if let me = myProfile {
                    pulseAvatarBubble(
                        name: "Tú",
                        emoji: me.avatarEmoji,
                        colorHex: me.avatarColorHex,
                        snapshot: mySnapshot,
                        isStealth: me.stealthMode,
                        isSelf: true,
                        action: onTapSelfMoment
                    )
                }

                ForEach(sortedFriends) { friend in
                    pulseAvatarBubble(
                        name: friend.displayName.split(separator: " ").first.map(String.init) ?? friend.displayName,
                        emoji: friend.avatarEmoji,
                        colorHex: friend.avatarColorHex,
                        snapshot: snapshotsByUser[friend.userId]?[dateIso],
                        isStealth: friend.stealthMode,
                        isSelf: false,
                        action: { onSelectFriend(friend) }
                    )
                }
            }
            .padding(.horizontal, 2)
            .padding(.vertical, 2)
        }
    }

    private func pulseAvatarBubble(
        name: String,
        emoji: String,
        colorHex: String,
        snapshot: SocialDailySnapshot?,
        isStealth: Bool,
        isSelf: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let rec = isStealth ? nil : snapshot?.recoveryPct
        let ringColor: Color = isStealth
            ? AiRedesignPalette.primaryAccent.opacity(0.65)
            : AmigosSemantic.recoveryColor(for: rec)
        let ringFrac: Double = isStealth ? 1.0 : Double(min(max(rec ?? 0, 0), 100)) / 100.0
        let mood = isStealth ? nil : snapshot?.moodTag.flatMap(SocialMoodTag.init(rawValue:))
        let hasWorkout = !isStealth && !(snapshot?.workoutsSummary.isEmpty ?? true)
        let isRedDay = !isStealth && (rec ?? 100) < 34

        return Button {
            AppHaptics.selection()
            action()
        } label: {
            VStack(spacing: 5) {
                ZStack(alignment: .bottomTrailing) {
                    ZStack {
                        Circle()
                            .stroke(AiRedesignPalette.trackFill, lineWidth: 2.6)
                            .frame(width: 56, height: 56)

                        if isStealth {
                            Circle()
                                .stroke(ringColor, style: StrokeStyle(lineWidth: 2.4, dash: [3.5, 3.0]))
                                .frame(width: 56, height: 56)
                        } else if rec != nil {
                            Circle()
                                .trim(from: 0, to: max(ringFrac, 0.05))
                                .stroke(ringColor, style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 56, height: 56)
                        }

                        AmigosAvatarCircle(emoji: emoji, colorHex: colorHex, size: 46)
                    }

                    // Contextual corner micro-badge
                    if isStealth {
                        miniCornerPill(systemIcon: "eye.slash.fill", tint: AiRedesignPalette.primaryAccent)
                    } else if let mood {
                        Text(mood.emoji)
                            .font(.system(size: 11))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(AiRedesignPalette.card))
                            .overlay(Circle().strokeBorder(mood.tintColor.opacity(0.6), lineWidth: 0.9))
                    } else if isRedDay {
                        Text("🫶")
                            .font(.system(size: 10.5))
                            .frame(width: 20, height: 20)
                            .background(Circle().fill(AiRedesignPalette.card))
                            .overlay(Circle().strokeBorder(DetailSemanticColors.hrCoral.opacity(0.6), lineWidth: 0.9))
                    } else if hasWorkout {
                        miniCornerPill(systemIcon: "flame.fill", tint: DetailSemanticColors.strainWarm)
                    } else if isSelf {
                        miniCornerPill(systemIcon: "plus", tint: AiRedesignPalette.activeGreen)
                    }
                }

                VStack(spacing: 1) {
                    Text(name)
                        .font(.system(size: 11, weight: isSelf ? .bold : .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                    Text(isStealth ? "Sigilo" : (rec.map { "\($0)%" } ?? "—"))
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(isStealth ? AiRedesignPalette.primaryAccent : (rec != nil ? ringColor : AiRedesignPalette.textMuted))
                }
                .frame(width: 60)
            }
        }
        .buttonStyle(.plain)
    }

    private func miniCornerPill(systemIcon: String, tint: Color) -> some View {
        Image(systemName: systemIcon)
            .font(.system(size: 9, weight: .bold))
            .foregroundColor(tint)
            .frame(width: 20, height: 20)
            .background(Circle().fill(AiRedesignPalette.card))
            .overlay(Circle().strokeBorder(tint.opacity(0.55), lineWidth: 0.9))
    }
}

// MARK: - 2. Triple Biometric Mini-Rings (Coherent with HoyScreen & Apple Fitness)

struct AmigosMiniRingsTrio: View {
    let snapshot: SocialDailySnapshot
    var compact: Bool = false

    var body: some View {
        let recCol = AmigosSemantic.recoveryColor(for: snapshot.recoveryPct)
        let strVal = snapshot.strainPct
        let recVal = snapshot.recoveryPct
        let slpVal = snapshot.sleepPct
        let ringSize: CGFloat = compact ? 38 : 44

        HStack(spacing: compact ? 8 : 10) {
            ringTile(
                title: "Esfuerzo",
                valueText: strVal.map { "\($0)%" } ?? "—",
                subText: snapshot.strain21.map { String(format: "%.1f", locale: AppFormatters.esLocale, $0) },
                fraction: strVal.map { min(Double($0) / 100.0, 1.0) } ?? 0,
                hasData: strVal != nil,
                tint: DetailSemanticColors.strainWarm,
                diameter: ringSize
            )
            ringTile(
                title: "Recup.",
                valueText: recVal.map { "\($0)%" } ?? "—",
                subText: recVal.map { $0 >= 67 ? "Óptima" : ($0 >= 34 ? "Media" : "Baja") },
                fraction: recVal.map { min(Double($0) / 100.0, 1.0) } ?? 0,
                hasData: recVal != nil,
                tint: recCol,
                diameter: ringSize
            )
            ringTile(
                title: "Sueño",
                valueText: slpVal.map { "\($0)%" } ?? "—",
                subText: snapshot.sleepMinutes.flatMap { $0 > 0 ? "\($0 / 60)h\(String(format: "%02d", $0 % 60))" : nil },
                fraction: slpVal.map { min(Double($0) / 100.0, 1.0) } ?? 0,
                hasData: slpVal != nil,
                tint: DetailSemanticColors.sleepBlue,
                diameter: ringSize
            )
        }
    }

    private func ringTile(
        title: String,
        valueText: String,
        subText: String?,
        fraction: Double,
        hasData: Bool,
        tint: Color,
        diameter: CGFloat
    ) -> some View {
        AiGlassInsetTile(cornerRadius: 14) {
            VStack(spacing: 5) {
                ZStack {
                    Circle()
                        .stroke(AiRedesignPalette.trackFill, lineWidth: compact ? 3.8 : 4.2)
                    if hasData {
                        Circle()
                            .trim(from: 0, to: max(fraction, 0.04))
                            .stroke(
                                LinearGradient(
                                    colors: [tint.opacity(0.85), tint],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                style: StrokeStyle(lineWidth: compact ? 3.8 : 4.2, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                    }
                    Text(valueText)
                        .font(.system(size: compact ? 10 : 11, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(hasData ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                .frame(width: diameter, height: diameter)

                VStack(spacing: 1) {
                    Text(title)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                    if let subText, !compact {
                        Text(subText)
                            .font(.system(size: 9.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(hasData ? tint : AiRedesignPalette.textMuted)
                            .lineLimit(1)
                    }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, compact ? 8 : 10)
            .padding(.horizontal, 6)
        }
    }
}

// MARK: - 3. Lightweight 120Hz Canvas 7-Day Sparkline

struct AmigosMiniSparkline: View {
    let values: [Double?]
    let tint: Color

    var body: some View {
        let validPairs: [(Int, Double)] = values.enumerated().compactMap { idx, v in
            guard let v else { return nil }
            return (idx, v)
        }
        Canvas { ctx, size in
            guard validPairs.count >= 2 else {
                if let only = validPairs.first {
                    let pt = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
                    ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3, y: pt.y - 3, width: 6, height: 6)), with: .color(tint))
                    _ = only
                }
                return
            }
            let minV = (validPairs.map(\.1).min() ?? 0)
            let maxV = max((validPairs.map(\.1).max() ?? 100), minV + 10)
            let padV = (maxV - minV) * 0.16
            let lo = minV - padV
            let span = max((maxV + padV) - lo, 1.0)
            let maxIdx = max(values.count - 1, 1)

            func point(idx: Int, val: Double) -> CGPoint {
                let x = (CGFloat(idx) / CGFloat(maxIdx)) * max(size.width - 8, 1) + 4
                let norm = (val - lo) / span
                let y = (1.0 - CGFloat(norm)) * max(size.height - 8, 1) + 4
                return CGPoint(x: x, y: y)
            }

            var line = Path()
            var area = Path()
            for (k, pair) in validPairs.enumerated() {
                let p = point(idx: pair.0, val: pair.1)
                if k == 0 {
                    line.move(to: p)
                    area.move(to: CGPoint(x: p.x, y: size.height))
                    area.addLine(to: p)
                } else {
                    line.addLine(to: p)
                    area.addLine(to: p)
                }
                if k == validPairs.count - 1 {
                    area.addLine(to: CGPoint(x: p.x, y: size.height))
                    area.closeSubpath()
                }
            }

            ctx.fill(
                area,
                with: .linearGradient(
                    Gradient(colors: [tint.opacity(0.24), tint.opacity(0.0)]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 0, y: size.height)
                )
            )
            ctx.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 2.0, lineCap: .round, lineJoin: .round))

            if let last = validPairs.last {
                let lp = point(idx: last.0, val: last.1)
                ctx.fill(Path(ellipseIn: CGRect(x: lp.x - 3.0, y: lp.y - 3.0, width: 6, height: 6)), with: .color(tint))
            }
        }
    }
}

// MARK: - 4. Contextual Animated Reaction Bar (Celebration + Empathetic Red-Day Support)

struct AmigosAnimatedReactionBar: View {
    let reactions: [SocialReaction]
    let myEmoji: String?
    let isLowRecoveryDay: Bool
    let onReact: (String) -> Void

    @State private var poppedEmoji: String? = nil
    @State private var burstEmoji: String? = nil
    @State private var burstOffsetY: CGFloat = 0
    @State private var burstOpacity: Double = 0

    private var orderedEmojis: [String] {
        if isLowRecoveryDay {
            return ["🫶", "😴", "💪", "🔥", "⚡", "👏"]
        }
        return ["🔥", "💪", "👑", "⚡", "🫶", "👏"]
    }

    var body: some View {
        ZStack(alignment: .leading) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(orderedEmojis, id: \.self) { emoji in
                        let count = reactions.filter { $0.emoji == emoji }.count
                        let active = (myEmoji == emoji)
                        let isEmpathyPrompt = isLowRecoveryDay && (emoji == "🫶" || emoji == "😴") && !active
                        let isPopped = (poppedEmoji == emoji)

                        Button {
                            triggerReaction(emoji)
                        } label: {
                            HStack(spacing: 3.5) {
                                Text(emoji)
                                    .font(.system(size: 13.5))
                                    .scaleEffect(isPopped ? 1.28 : 1.0)
                                if count > 0 {
                                    Text("\(count)")
                                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(active ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textSecondary)
                                } else if isEmpathyPrompt && emoji == "🫶" {
                                    Text("Ánimo")
                                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                                        .foregroundColor(DetailSemanticColors.hrCoral)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(
                                        active
                                            ? AiRedesignPalette.primaryAccent
                                            : (isEmpathyPrompt ? AiRedesignPalette.coralPillBg : AiRedesignPalette.nestedTile)
                                    )
                            )
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(
                                        active
                                            ? Color.white.opacity(0.28)
                                            : (isEmpathyPrompt ? DetailSemanticColors.hrCoral.opacity(0.35) : AiRedesignPalette.nestedBorder),
                                        lineWidth: 0.8
                                    )
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if let burst = burstEmoji {
                Text(burst)
                    .font(.system(size: 20))
                    .offset(x: 22, y: burstOffsetY)
                    .opacity(burstOpacity)
                    .allowsHitTesting(false)
            }
        }
    }

    private func triggerReaction(_ emoji: String) {
        AppHaptics.lightImpact()
        withAnimation(.spring(response: 0.22, dampingFraction: 0.50)) {
            poppedEmoji = emoji
        }
        burstEmoji = emoji
        burstOffsetY = 0
        burstOpacity = 1.0
        withAnimation(.easeOut(duration: 0.55)) {
            burstOffsetY = -28
            burstOpacity = 0.0
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 240_000_000)
            withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                if poppedEmoji == emoji { poppedEmoji = nil }
            }
            try? await Task.sleep(nanoseconds: 350_000_000)
            if burstEmoji == emoji { burstEmoji = nil }
        }
        onReact(emoji)
    }
}

// MARK: - 5. Activity & Moments Highlights Strip

struct AmigosActivityHighlightCard: View {
    let highlight: SocialActivityHighlight
    let onTapProfile: () -> Void
    let onQuickReact: (String) -> Void

    var body: some View {
        let (icon, badgeText, headline, detail, accent, quickEmoji): (String, String, String, String, Color, String) = {
            switch highlight.kind {
            case .workout(let wk):
                return (
                    "flame.fill",
                    "Entreno",
                    "\(highlight.profile.displayName) · \(wk.title)",
                    "\(wk.durationMin) min · Esfuerzo \(wk.strainPct)% · \(wk.kcal) kcal",
                    DetailSemanticColors.strainWarm,
                    "🔥"
                )
            case .peakRecovery(let pct):
                return (
                    "bolt.heart.fill",
                    "Pico \(pct)%",
                    "\(highlight.profile.displayName) está al \(pct)%",
                    "Recuperación en zona verde óptima hoy.",
                    DetailSemanticColors.recoveryGreen,
                    "👑"
                )
            case .lowRecoveryEmpathy(let pct):
                return (
                    "heart.circle.fill",
                    "Día bajo · \(pct)%",
                    "\(highlight.profile.displayName) hoy va justo",
                    "Envíale un toque rápido de ánimo o recuperación.",
                    DetailSemanticColors.hrCoral,
                    "🫶"
                )
            case .dailyMoment(let note, let mood):
                return (
                    "quote.bubble.fill",
                    mood.map { "\($0.emoji) \($0.label)" } ?? "Momento",
                    highlight.profile.displayName,
                    "«\(note)»",
                    mood?.tintColor ?? AiRedesignPalette.primaryAccent,
                    "👏"
                )
            }
        }()

        AiSurfaceCard(cornerRadius: 18, borderColor: accent.opacity(0.35), ambientTint: accent) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    AmigosAvatarCircle(
                        emoji: highlight.profile.avatarEmoji,
                        colorHex: highlight.profile.avatarColorHex,
                        size: 30
                    )
                    HStack(spacing: 4) {
                        Image(systemName: icon)
                            .font(.system(size: 10, weight: .bold))
                        Text(badgeText)
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(Capsule().fill(accent.opacity(0.14)))

                    Spacer(minLength: 4)

                    Button {
                        AppHaptics.lightImpact()
                        onQuickReact(quickEmoji)
                    } label: {
                        Text(quickEmoji)
                            .font(.system(size: 13.5))
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(AiRedesignPalette.nestedTile))
                            .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                    }
                    .buttonStyle(.plain)
                }

                Button(action: onTapProfile) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(headline)
                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Text(detail)
                            .font(.system(size: 11.5, weight: .regular, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
            }
            .padding(13)
        }
        .frame(width: 244)
    }
}

// MARK: - 6. 3D Visual Podium for Circles (2nd - 1st - 3rd)

struct AmigosCirclePodiumView: View {
    let entries: [SocialLeaderboardEntry]
    let metric: SocialRankingMetric

    var body: some View {
        let validTop = entries.filter { !$0.isStealthHidden && $0.daysWithData > 0 }
        let first = validTop.count > 0 ? validTop[0] : nil
        let second = validTop.count > 1 ? validTop[1] : nil
        let third = validTop.count > 2 ? validTop[2] : nil
        let accent = AmigosSemantic.metricColor(for: metric)

        if validTop.count >= 2 {
            HStack(alignment: .bottom, spacing: 10) {
                if let s = second {
                    podiumColumn(entry: s, medal: "🥈", pillarHeight: 54, pillarTint: Color(hex: 0x94A3B8), accent: accent)
                } else {
                    Spacer().frame(maxWidth: .infinity)
                }

                if let f = first {
                    podiumColumn(entry: f, medal: "🥇", pillarHeight: 74, pillarTint: Color(hex: 0xF5B942), accent: accent, isWinner: true)
                }

                if let t = third {
                    podiumColumn(entry: t, medal: "🥉", pillarHeight: 42, pillarTint: Color(hex: 0xCD7F4B), accent: accent)
                } else {
                    Spacer().frame(maxWidth: .infinity)
                }
            }
            .padding(.top, 8)
            .padding(.horizontal, 4)
        }
    }

    private func podiumColumn(
        entry: SocialLeaderboardEntry,
        medal: String,
        pillarHeight: CGFloat,
        pillarTint: Color,
        accent: Color,
        isWinner: Bool = false
    ) -> some View {
        VStack(spacing: 6) {
            ZStack(alignment: .topTrailing) {
                AmigosAvatarCircle(
                    emoji: entry.profile.avatarEmoji,
                    colorHex: entry.profile.avatarColorHex,
                    size: isWinner ? 48 : 40
                )
                .overlay(
                    Circle()
                        .strokeBorder(pillarTint.opacity(0.9), lineWidth: isWinner ? 2.2 : 1.5)
                )
                Text(medal)
                    .font(.system(size: isWinner ? 15 : 13))
                    .offset(x: 5, y: -5)
            }

            Text(entry.profile.displayName.split(separator: " ").first.map(String.init) ?? entry.profile.displayName)
                .font(.system(size: 11.5, weight: isWinner ? .bold : .semibold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .lineLimit(1)

            ZStack(alignment: .top) {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                pillarTint.opacity(AiRedesignPalette.isDark ? 0.30 : 0.24),
                                pillarTint.opacity(AiRedesignPalette.isDark ? 0.08 : 0.08)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [pillarTint.opacity(0.75), pillarTint.opacity(0.12)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                ),
                                lineWidth: 1.0
                            )
                    )

                VStack(spacing: 2) {
                    Text(metric.formattedValue(entry.scoreValue))
                        .font(.system(size: isWinner ? 14.5 : 13, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(isWinner ? accent : AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                    Text("#\(entry.rank)")
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
                .padding(.top, 9)
                .padding(.horizontal, 4)
            }
            .frame(maxWidth: .infinity)
            .frame(height: pillarHeight)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - 7. Cooperative Circle Goal Card (Phase 2)

struct AmigosCircleGoalCard: View {
    let goal: SocialCircleGoal
    let progress: SocialCircleGoalProgress
    let canDelete: Bool
    let onDelete: () -> Void

    var body: some View {
        let metric = goal.resolvedMetric
        let accent = progress.isCompleted ? DetailSemanticColors.recoveryGreen : metric.accentColor
        let pctInt = Int((progress.fraction * 100.0).rounded())

        AiGlassInsetTile(cornerRadius: 16, borderAccent: accent.opacity(0.45)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 9) {
                    AiGlassIconBadge(systemName: progress.isCompleted ? "trophy.fill" : metric.icon, tint: accent, size: 34, iconSize: 14)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(goal.title)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            if progress.isCompleted {
                                Text("Logrado")
                                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                            }
                        }
                        Text("\(metric.formatted(progress.currentValue)) / \(metric.formatted(progress.targetValue)) \(metric.unitSuffix) · \(progress.daysRemaining == 0 ? "Último día" : "\(progress.daysRemaining)d restantes")")
                            .font(.system(size: 11.5, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }

                    Spacer(minLength: 4)

                    Text("\(pctInt)%")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(accent)

                    if canDelete {
                        Button(action: onDelete) {
                            Image(systemName: "trash")
                                .font(.system(size: 11.5))
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .frame(width: 26, height: 26)
                        }
                        .buttonStyle(.plain)
                    }
                }

                AiLiquidProgressBar(fraction: progress.fraction, tint: accent, height: 8)

                if !progress.contributions.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(progress.contributions.prefix(4)) { c in
                            HStack(spacing: 4) {
                                Text(c.profile.avatarEmoji)
                                    .font(.system(size: 11))
                                Text(c.isCurrentUser ? "Tú" : (c.profile.displayName.split(separator: " ").first.map(String.init) ?? c.profile.displayName))
                                    .font(.system(size: 10.5, weight: c.isCurrentUser ? .bold : .medium, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .lineLimit(1)
                                Text(metric.formatted(c.value))
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(accent)
                            }
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.6))
                        }
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(12)
        }
    }
}

// MARK: - 8. Day-by-Day Challenge Breakdown Strip (L M X J V S D)

struct AmigosChallengeDayDotsStrip: View {
    let breakdown: [SocialChallengeDayOutcome]
    let accent: Color

    var body: some View {
        HStack(spacing: 5) {
            ForEach(breakdown) { day in
                VStack(spacing: 4) {
                    Text(day.weekdayInitial)
                        .font(.system(size: 9.5, weight: .bold, design: .rounded))
                        .foregroundColor(day.winner == .future ? AiRedesignPalette.textMuted.opacity(0.6) : AiRedesignPalette.textSecondary)

                    ZStack {
                        switch day.winner {
                        case .me:
                            Circle()
                                .fill(accent)
                                .frame(width: 18, height: 18)
                            Image(systemName: "checkmark")
                                .font(.system(size: 8.5, weight: .heavy))
                                .foregroundColor(.white)
                        case .opponent:
                            Circle()
                                .fill(DetailSemanticColors.hrCoral.opacity(0.85))
                                .frame(width: 18, height: 18)
                            Image(systemName: "xmark")
                                .font(.system(size: 8.5, weight: .heavy))
                                .foregroundColor(.white)
                        case .tie:
                            Circle()
                                .fill(AiRedesignPalette.amberPillBg)
                                .frame(width: 18, height: 18)
                                .overlay(Circle().strokeBorder(AiRedesignPalette.amberPillFg.opacity(0.6), lineWidth: 0.9))
                            Text("=")
                                .font(.system(size: 9, weight: .heavy, design: .rounded))
                                .foregroundColor(AiRedesignPalette.amberPillFg)
                        case .noData:
                            Circle()
                                .fill(AiRedesignPalette.trackFill)
                                .frame(width: 18, height: 18)
                        case .future:
                            Circle()
                                .strokeBorder(AiRedesignPalette.nestedBorder, style: StrokeStyle(lineWidth: 1.0, dash: [2, 2]))
                                .frame(width: 18, height: 18)
                        }
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.6))
    }
}

// MARK: - 9. Interactive 14-Day Dual Comparison Chart (Tú vs Amigo)

struct AmigosDualComparisonChart: View {
    let mySeries: [Double?]
    let friendSeries: [Double?]
    let myLabel: String
    let friendLabel: String
    let metric: SocialRankingMetric

    var body: some View {
        let accent = AmigosSemantic.metricColor(for: metric)
        let friendTint = AiRedesignPalette.primaryAccent
        let allVals = (mySeries.compactMap { $0 } + friendSeries.compactMap { $0 })
        let minV = allVals.min() ?? 0
        let maxV = max(allVals.max() ?? 100, minV + 10)
        let lo = max(0, minV - (maxV - minV) * 0.12)
        let hi = maxV + (maxV - minV) * 0.14
        let span = max(hi - lo, 1.0)
        let count = max(mySeries.count, friendSeries.count, 2)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                legendDot(color: accent, dashed: false, label: myLabel)
                legendDot(color: friendTint, dashed: true, label: friendLabel)
                Spacer()
                Text("14 días")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textMuted)
            }

            if allVals.count < 2 {
                Text("Necesitáis al menos 2 días compartidos en esta métrica para trazar la comparativa.")
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textMuted)
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .center)
            } else {
                Canvas { ctx, size in
                    let h = max(size.height - 12, 1)
                    let w = max(size.width - 10, 1)

                    // Subtle horizontal dashed guides
                    for frac in [0.1, 0.5, 0.9] as [CGFloat] {
                        let y = 6 + h * frac
                        var gp = Path()
                        gp.move(to: CGPoint(x: 4, y: y))
                        gp.addLine(to: CGPoint(x: size.width - 4, y: y))
                        ctx.stroke(gp, with: .color(AiRedesignPalette.divider), style: StrokeStyle(lineWidth: 0.8, dash: [3, 4]))
                    }

                    func drawSeries(_ series: [Double?], color: Color, dashed: Bool) {
                        let pts: [(Int, Double)] = series.enumerated().compactMap { i, v in v.map { (i, $0) } }
                        guard !pts.isEmpty else { return }
                        var path = Path()
                        for (k, pair) in pts.enumerated() {
                            let x = 5 + (CGFloat(pair.0) / CGFloat(count - 1)) * w
                            let norm = min(max((pair.1 - lo) / span, 0), 1)
                            let y = 6 + (1.0 - CGFloat(norm)) * h
                            let pt = CGPoint(x: x, y: y)
                            if k == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
                            ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 2.6, y: pt.y - 2.6, width: 5.2, height: 5.2)), with: .color(color))
                        }
                        if pts.count >= 2 {
                            ctx.stroke(
                                path,
                                with: .color(color),
                                style: StrokeStyle(lineWidth: dashed ? 2.0 : 2.4, lineCap: .round, lineJoin: .round, dash: dashed ? [5, 4] : [])
                            )
                        }
                    }

                    drawSeries(friendSeries, color: friendTint, dashed: true)
                    drawSeries(mySeries, color: accent, dashed: false)
                }
                .frame(height: 112)
            }
        }
    }

    private func legendDot(color: Color, dashed: Bool, label: String) -> some View {
        HStack(spacing: 5) {
            if dashed {
                HStack(spacing: 2) {
                    Capsule().fill(color).frame(width: 5, height: 2.5)
                    Capsule().fill(color).frame(width: 5, height: 2.5)
                }
            } else {
                Capsule().fill(color).frame(width: 12, height: 3)
            }
            Text(label)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .lineLimit(1)
        }
    }
}
