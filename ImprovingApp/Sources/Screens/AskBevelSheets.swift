import SwiftUI
import UIKit
import Speech
import AVFoundation

// MARK: - Redesigned Slide-Over Coach Drawer (Matches Light & Dark Mockups 1:1)

struct CoachNavigationDrawerView: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onSelectThread: (String) -> Void
    let onNewChat: () -> Void
    let onOpenConsciousness: () -> Void
    let onOpenStyle: () -> Void
    let onOpenArchive: () -> Void
    let onOpenSettings: () -> Void
    let onClose: () -> Void

    @State private var searchQuery: String = ""
    @State private var pendingDeleteThread: CoachChatThread? = nil

    private var filteredThreads: [CoachChatThread] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return store.coachThreads }
        let needle = q.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        return store.coachThreads.filter { thread in
            let titleMatch = thread.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale).contains(needle)
            if titleMatch { return true }
            return thread.messages.contains {
                $0.text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale).contains(needle)
            }
        }
    }

    private func formattedThreadDate(_ iso: String) -> String {
        if let dt = AppFormatters.parseIsoDay(iso) {
            return AppFormatters.spanishShortDayMonth(from: dt)
        }
        return iso
    }

    var body: some View {
        let _ = colorScheme
        let userName = store.userProfile.displayFirstName.isEmpty ? "Perfil" : store.userProfile.displayFirstName
        let initialLetter = String(userName.prefix(1)).uppercased()
        let hasKey = !store.geminiApiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        let engineStatusText: String = {
            if !AppDistributionChannel.supportsCloudGemini {
                if store.coachAIEngine == .disabled { return "IA desactivada" }
                return AppleIntelligenceCoachService.isAvailableNow ? "Apple Int. activo" : "Motor local activo"
            }
            switch store.coachAIEngine {
            case .gemini: return hasKey ? "Gemini activo" : "Configurar IA"
            case .hybrid: return "Híbrido activo"
            case .appleIntelligence: return AppleIntelligenceCoachService.isAvailableNow ? "Apple Int. activo" : "Apple Int."
            case .disabled: return "IA desactivada"
            }
        }()

        ZStack {
            AiRedesignPalette.canvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Search Capsule + Close Circle
                HStack(spacing: 10) {
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        TextField(
                            "",
                            text: $searchQuery,
                            prompt: Text("Buscar en conversaciones...").foregroundColor(AiRedesignPalette.textSecondary)
                        )
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .tint(AiRedesignPalette.primaryAccent)
                        if !searchQuery.isEmpty {
                            Button { searchQuery = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 14))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 44)
                    .background(
                        Capsule()
                            .fill(AiRedesignPalette.card)
                            .shadow(color: AiRedesignPalette.cardShadow, radius: 6, x: 0, y: 2)
                    )
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))

                    AiCircleIconButton(
                        systemName: "xmark",
                        size: 44,
                        iconSize: 15,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onClose
                    )
                    .accessibilityLabel("Cerrar menú")
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 14)

                ScrollView(showsIndicators: false) {
                    LazyVStack(alignment: .leading, spacing: 18) {
                        // Full-Width New Conversation Pill
                        Button(action: onNewChat) {
                            HStack(spacing: 11) {
                                Image(systemName: "square.and.pencil")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                Text("Nueva conversación")
                                    .font(.system(size: 15.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .padding(.horizontal, 16)
                            .frame(height: 52)
                            .background(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .fill(AiRedesignPalette.card)
                                    .shadow(color: AiRedesignPalette.cardShadow, radius: 8, x: 0, y: 2)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)

                        // Coach IA Hub Card (Conciencia, Estilo, Archivo)
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Coach IA")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .padding(.leading, 4)

                            AiSurfaceCard(cornerRadius: 22) {
                                VStack(spacing: 0) {
                                    drawerFeatureRow(
                                        icon: "brain.head.profile",
                                        iconBg: AiRedesignPalette.bluePillBg,
                                        iconFg: AiRedesignPalette.bluePillFg,
                                        title: "Conciencia del Coach",
                                        subtitle: "\(store.coachAutoMemoryMode.displayName) · Recuerdos activos",
                                        trailingPill: "\(store.activeCoachMemoryCount)/\(CoachConsciousnessEngine.maxActiveMemories)",
                                        showChevron: false,
                                        action: onOpenConsciousness
                                    )

                                    Divider().overlay(AiRedesignPalette.divider).padding(.leading, 66)

                                    drawerFeatureRow(
                                        icon: "slider.horizontal.3",
                                        iconBg: AiRedesignPalette.emeraldPillBg,
                                        iconFg: AiRedesignPalette.emeraldPillFg,
                                        title: "Estilo del Coach",
                                        subtitle: "\(store.coachPersonalityTone.rawValue) · Nivel \(store.coachDetailLevel.rawValue.lowercased())",
                                        trailingPill: nil,
                                        showChevron: true,
                                        action: onOpenStyle
                                    )

                                    Divider().overlay(AiRedesignPalette.divider).padding(.leading, 66)

                                    drawerFeatureRow(
                                        icon: "archivebox",
                                        iconBg: AiRedesignPalette.neutralPillBg,
                                        iconFg: AiRedesignPalette.textSecondary,
                                        title: "Archivo de Insights",
                                        subtitle: "Valoraciones y resúmenes",
                                        trailingPill: "\(store.archivedAiInsights.count)",
                                        showChevron: false,
                                        action: onOpenArchive
                                    )
                                }
                            }
                        }

                        // Recent Conversations Card
                        VStack(alignment: .leading, spacing: 9) {
                            HStack {
                                Text("Recientes")
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                Spacer()
                                Text("\(filteredThreads.count) \(filteredThreads.count == 1 ? "chat" : "chats")")
                                    .font(ImprovingFont.caption(12))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .padding(.horizontal, 4)

                            AiSurfaceCard(cornerRadius: 22) {
                                if filteredThreads.isEmpty {
                                    Text(store.coachThreads.isEmpty
                                         ? "Tus conversaciones con el Coach IA se guardarán automáticamente aquí para retomarlas cuando quieras."
                                         : "No se encontraron chats para «\(searchQuery)».")
                                        .font(ImprovingFont.caption(13))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .padding(16)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    VStack(spacing: 2) {
                                        ForEach(filteredThreads) { thread in
                                            let isActive = store.activeCoachThreadId == thread.id
                                            let msgCount = thread.messages.count
                                            HStack(spacing: 10) {
                                                Button {
                                                    AppHaptics.selection()
                                                    onSelectThread(thread.id)
                                                } label: {
                                                    VStack(alignment: .leading, spacing: 3) {
                                                        Text(thread.title)
                                                            .font(.system(size: 14.5, weight: isActive ? .semibold : .medium, design: .rounded))
                                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                                            .lineLimit(1)
                                                        Text("\(formattedThreadDate(thread.dateIso)) · \(msgCount) \(msgCount == 1 ? "mensaje" : "mensajes")")
                                                            .font(ImprovingFont.caption(11.5))
                                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                                    }
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                                    .contentShape(Rectangle())
                                                }
                                                .buttonStyle(.plain)

                                                Button {
                                                    AppHaptics.selection()
                                                    pendingDeleteThread = thread
                                                } label: {
                                                    Image(systemName: "trash")
                                                        .font(.system(size: 13.5))
                                                        .foregroundColor(AiRedesignPalette.textMuted)
                                                        .frame(width: 34, height: 34)
                                                }
                                                .buttonStyle(.plain)
                                                .accessibilityLabel("Eliminar conversación")
                                            }
                                            .padding(.horizontal, 14)
                                            .padding(.vertical, 11)
                                            .background(
                                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                                    .fill(isActive ? AiRedesignPalette.nestedTile : Color.clear)
                                            )
                                        }
                                    }
                                    .padding(8)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)
                }

                // Pinned Bottom User Profile & Active Engine Bar
                Button(action: onOpenSettings) {
                    HStack(spacing: 12) {
                        Text(initialLetter)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(AiRedesignPalette.primaryAccent))

                        Text(userName)
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)

                        Spacer()

                        HStack(spacing: 5) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text(engineStatusText)
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(hasKey || store.coachAIEngine == .appleIntelligence ? AiRedesignPalette.activeGreen : AiRedesignPalette.textSecondary)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .background(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(AiRedesignPalette.card)
                            .shadow(color: AiRedesignPalette.cardShadow, radius: 10, x: 0, y: 3)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9)
                    )
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 12)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 36, coordinateSpace: .local)
                .onEnded { value in
                    if value.translation.width < -70 && abs(value.translation.height) < 60 {
                        onClose()
                    }
                }
        )
        .confirmationDialog(
            "¿Eliminar esta conversación?",
            isPresented: Binding(
                get: { pendingDeleteThread != nil },
                set: { if !$0 { pendingDeleteThread = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Eliminar conversación", role: .destructive) {
                if let t = pendingDeleteThread {
                    store.deleteCoachThread(t.id)
                }
                pendingDeleteThread = nil
            }
            Button("Cancelar", role: .cancel) { pendingDeleteThread = nil }
        } message: {
            Text("Se eliminará permanentemente «\(pendingDeleteThread?.title ?? "")».")
        }
    }

    private func drawerFeatureRow(
        icon: String,
        iconBg: Color,
        iconFg: Color,
        title: String,
        subtitle: String,
        trailingPill: String?,
        showChevron: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            HStack(spacing: 13) {
                Image(systemName: icon)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(iconFg)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(iconBg))

                VStack(alignment: .leading, spacing: 2.5) {
                    Text(title)
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text(subtitle)
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }

                Spacer(minLength: 6)

                if let pill = trailingPill {
                    Text(pill)
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 11)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(AiRedesignPalette.nestedTile))
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7))
                } else if showChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Redesigned Long-Term Coach Consciousness Sheet (Matches Light & Dark Mockups 1:1)

struct CoachLongTermMemorySheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var draftNote: String = ""
    @State private var draftCategory: CoachMemoryCategory = .goals
    @State private var draftIsTemporal: Bool = false
    @State private var draftTtlDays: Int = 7
    @State private var selectedFilter: CoachMemoryCategory? = nil
    @State private var searchQuery: String = ""
    @State private var showArchived: Bool = false
    @State private var editingMemory: CoachMemoryRecord? = nil
    @State private var editContent: String = ""
    @State private var editCategory: CoachMemoryCategory = .lifestyle
    @State private var editImportance: CoachMemoryImportance = .normal

    private let quickTemplates: [(String, CoachMemoryCategory)] = [
        ("Entreno fuerza 4 días/semana por la mañana", .training),
        ("Objetivo: bajar grasa manteniendo masa muscular", .goals),
        ("Molestia ocasional en hombro derecho al hacer press", .healthInjury),
        ("Evito lactosa y cenas después de las 21:00", .nutrition),
        ("Priorizo ≥150 min/semana de Zona 2 y longevidad", .goals)
    ]

    private var filteredActiveMemories: [CoachMemoryRecord] {
        let base = store.activeCoachMemories
        let byCat = selectedFilter == nil ? base : base.filter { $0.category == selectedFilter }
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return byCat }
        return byCat.filter {
            $0.content.lowercased().contains(q) || $0.category.displayName.lowercased().contains(q)
        }
    }

    private func categorySoftColors(_ cat: CoachMemoryCategory) -> (bg: Color, fg: Color) {
        switch cat {
        case .healthInjury: return (AiRedesignPalette.coralPillBg, AiRedesignPalette.coralPillFg)
        case .goals: return (AiRedesignPalette.emeraldPillBg, AiRedesignPalette.emeraldPillFg)
        case .nutrition: return (AiRedesignPalette.amberPillBg, AiRedesignPalette.amberPillFg)
        case .training: return (AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        case .lifestyle: return (AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        case .temporaryContext: return (AiRedesignPalette.amberPillBg, AiRedesignPalette.amberPillFg)
        case .coachPreferences: return (AiRedesignPalette.bluePillBg, AiRedesignPalette.bluePillFg)
        }
    }

    var body: some View {
        let _ = colorScheme
        let activeAll = store.activeCoachMemories
        let archivedAll = store.archivedCoachMemories
        let recentEpisodes = CoachConsciousnessEngine.recentValidEpisodes(store.coachEpisodes, maxCount: 6)

        ZStack {
            AiRedesignPalette.canvas.ignoresSafeArea()

            VStack(spacing: 0) {
                // Custom Header (`<` | Conciencia del Coach | `Cerrar`)
                HStack {
                    AiCircleIconButton(
                        systemName: "chevron.left",
                        size: 40,
                        iconSize: 14,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onClose
                    )
                    Spacer()
                    Text("Conciencia del Coach")
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button(action: onClose) {
                        Text("Cerrar")
                            .font(ImprovingFont.caption(13.5))
                            .fontWeight(.semibold)
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 16)
                            .frame(height: 36)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        // 1. Automatic Consciousness Mode Selector Card
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(spacing: 8) {
                                    Image(systemName: "brain.head.profile")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                    Text("Conciencia automática")
                                        .font(.system(size: 14.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Spacer()
                                    Text("\(activeAll.count)/\(CoachConsciousnessEngine.maxActiveMemories)")
                                        .font(ImprovingFont.caption(12.5))
                                        .monospacedDigit()
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }

                                // Custom sleek 3-segment mode pill
                                HStack(spacing: 4) {
                                    ForEach(CoachAutoMemoryMode.allCases) { mode in
                                        let isSel = store.coachAutoMemoryMode == mode
                                        Button {
                                            AppHaptics.selection()
                                            withAnimation(.spring(response: 0.28, dampingFraction: 0.85)) {
                                                store.setCoachAutoMemoryMode(mode)
                                            }
                                        } label: {
                                            Text(mode.displayName)
                                                .font(ImprovingFont.caption(12.5))
                                                .fontWeight(isSel ? .semibold : .medium)
                                                .foregroundColor(isSel ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                                .frame(maxWidth: .infinity)
                                                .padding(.vertical, 9)
                                                .background(
                                                    Capsule()
                                                        .fill(isSel ? AiRedesignPalette.card : Color.clear)
                                                        .shadow(color: isSel ? AiRedesignPalette.cardShadow : Color.clear, radius: 4, x: 0, y: 1)
                                                )
                                                .overlay(
                                                    Capsule()
                                                        .strokeBorder(isSel ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.8)
                                                )
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(4)
                                .background(Capsule().fill(AiRedesignPalette.trackFill))

                                Text(store.coachAutoMemoryMode.subtitle)
                                    .font(ImprovingFont.caption(12.5))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .lineSpacing(2)
                            }
                            .padding(16)
                        }

                        // 2. Manual Add Card with Category Chips & Optional Expiration
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Añadir recuerdo manualmente")
                                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textSecondary)

                                HStack(spacing: 9) {
                                    TextField(
                                        "",
                                        text: $draftNote,
                                        prompt: Text("Ej. Preparo media maratón en nov...").foregroundColor(AiRedesignPalette.textMuted)
                                    )
                                    .font(ImprovingFont.body(14))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .tint(AiRedesignPalette.primaryAccent)
                                    .padding(.horizontal, 14)
                                    .frame(height: 44)
                                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

                                    Button {
                                        let cat: CoachMemoryCategory = draftIsTemporal ? .temporaryContext : draftCategory
                                        _ = store.addStructuredCoachMemory(
                                            content: draftNote,
                                            category: cat,
                                            importance: (cat == .healthInjury || cat == .goals) ? .high : .normal,
                                            origin: .userManual,
                                            ttlDays: draftIsTemporal ? draftTtlDays : nil
                                        )
                                        draftNote = ""
                                        AppHaptics.selection()
                                    } label: {
                                        Text("Añadir")
                                            .font(ImprovingFont.caption(13.5))
                                            .fontWeight(.semibold)
                                            .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                            .padding(.horizontal, 18)
                                            .frame(height: 44)
                                            .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(draftNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                    .opacity(draftNote.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0.55 : 1.0)
                                }

                                // Clean Category Pills (2 neat scrollable/wrapped rows)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 7) {
                                        ForEach(CoachMemoryCategory.allCases.filter { $0 != .temporaryContext }) { cat in
                                            let isSel = !draftIsTemporal && draftCategory == cat
                                            let colors = categorySoftColors(cat)
                                            Button {
                                                draftIsTemporal = false
                                                draftCategory = cat
                                                AppHaptics.selection()
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Image(systemName: cat.icon).font(.system(size: 10.5, weight: .semibold))
                                                    Text(cat.shortName).font(ImprovingFont.caption(11.5)).fontWeight(.semibold)
                                                }
                                                .foregroundColor(isSel ? colors.fg : AiRedesignPalette.textSecondary)
                                                .padding(.horizontal, 11)
                                                .padding(.vertical, 7)
                                                .background(Capsule().fill(isSel ? colors.bg : AiRedesignPalette.nestedTile))
                                                .overlay(Capsule().strokeBorder(isSel ? colors.fg.opacity(0.32) : AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        Button {
                                            draftIsTemporal.toggle()
                                            AppHaptics.selection()
                                        } label: {
                                            HStack(spacing: 5) {
                                                Image(systemName: "hourglass").font(.system(size: 10.5, weight: .semibold))
                                                Text(draftIsTemporal ? "Temporal (\(draftTtlDays)d)" : "Temporal")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .fontWeight(.semibold)
                                            }
                                            .foregroundColor(draftIsTemporal ? AiRedesignPalette.amberPillFg : AiRedesignPalette.textSecondary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(draftIsTemporal ? AiRedesignPalette.amberPillBg : AiRedesignPalette.nestedTile))
                                            .overlay(Capsule().strokeBorder(draftIsTemporal ? AiRedesignPalette.amberPillFg.opacity(0.35) : AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }

                                if draftIsTemporal {
                                    HStack(spacing: 8) {
                                        Text("Caduca automáticamente en:")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(AiRedesignPalette.textSecondary)
                                        Spacer()
                                        ForEach([3, 7, 14, 30], id: \.self) { d in
                                            Button {
                                                draftTtlDays = d
                                            } label: {
                                                Text("\(d)d")
                                                    .font(ImprovingFont.caption(11))
                                                    .fontWeight(.bold)
                                                    .foregroundColor(draftTtlDays == d ? AiRedesignPalette.amberPillFg : AiRedesignPalette.textPrimary)
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 5)
                                                    .background(Capsule().fill(draftTtlDays == d ? AiRedesignPalette.amberPillBg : AiRedesignPalette.nestedTile))
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(16)
                        }

                        // 3. Search Capsule & Category Filter Chips
                        if !activeAll.isEmpty {
                            HStack(spacing: 9) {
                                Image(systemName: "magnifyingglass")
                                    .font(.system(size: 14, weight: .medium))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                TextField(
                                    "",
                                    text: $searchQuery,
                                    prompt: Text("Buscar en la conciencia...").foregroundColor(AiRedesignPalette.textSecondary)
                                )
                                .font(ImprovingFont.body(14))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                if !searchQuery.isEmpty {
                                    Button { searchQuery = "" } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 14))
                                            .foregroundColor(AiRedesignPalette.textMuted)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 14)
                            .frame(height: 44)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    filterChip(title: "Todos (\(activeAll.count))", isSelected: selectedFilter == nil) {
                                        selectedFilter = nil
                                    }
                                    ForEach(CoachMemoryCategory.allCases) { cat in
                                        let cnt = activeAll.filter { $0.category == cat }.count
                                        if cnt > 0 {
                                            filterChip(
                                                title: "\(cat.shortName) (\(cnt))",
                                                isSelected: selectedFilter == cat
                                            ) {
                                                selectedFilter = (selectedFilter == cat) ? nil : cat
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 4. Active Memories List
                        Text("Recuerdos activos (\(filteredActiveMemories.count))")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.top, 2)

                        if filteredActiveMemories.isEmpty {
                            AiSurfaceCard(cornerRadius: 20) {
                                Text(activeAll.isEmpty
                                     ? "Aún no hay recuerdos guardados. Habla con el Coach con normalidad: guardará automáticamente lesiones, objetivos, alergias o situaciones temporales relevantes."
                                     : "Ningún recuerdo coincide con este filtro.")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                                    .padding(16)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else {
                            ForEach(filteredActiveMemories) { mem in
                                memoryRecordCard(mem)
                            }
                        }

                        // 5. Quick Templates (only when few memories exist)
                        if activeAll.count < 5 {
                            Text("Sugerencias rápidas")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.semibold)
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .padding(.top, 4)

                            ForEach(quickTemplates, id: \.0) { tpl, cat in
                                if !activeAll.contains(where: { CoachConsciousnessEngine.normalizeText($0.content) == CoachConsciousnessEngine.normalizeText(tpl) }) {
                                    let colors = categorySoftColors(cat)
                                    Button {
                                        _ = store.addStructuredCoachMemory(content: tpl, category: cat, importance: .high, origin: .userManual)
                                        AppHaptics.selection()
                                    } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "plus.circle.fill")
                                                .foregroundColor(colors.fg)
                                            Text(tpl)
                                                .font(ImprovingFont.caption(13))
                                                .foregroundColor(AiRedesignPalette.textPrimary)
                                                .multilineTextAlignment(.leading)
                                            Spacer()
                                        }
                                        .padding(13)
                                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.card))
                                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        // 6. Recent Episodic Continuity
                        if !recentEpisodes.isEmpty {
                            Text("Continuidad reciente (\(recentEpisodes.count))")
                                .font(.system(size: 16, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(.top, 6)

                            ForEach(recentEpisodes) { ep in
                                AiSurfaceCard(cornerRadius: 18) {
                                    HStack(alignment: .top, spacing: 10) {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .foregroundColor(AiRedesignPalette.primaryAccent)
                                            .padding(.top, 2)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(ep.dateIso)
                                                .font(ImprovingFont.caption(11))
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                            Text(ep.summary)
                                                .font(ImprovingFont.caption(13))
                                                .foregroundColor(AiRedesignPalette.textPrimary)
                                        }
                                        Spacer(minLength: 4)
                                        Button {
                                            store.deleteCoachEpisode(id: ep.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 11, weight: .bold))
                                                .foregroundColor(AiRedesignPalette.textMuted)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    .padding(13)
                                }
                            }
                        }

                        // 7. Archived & Expired History (Collapsible)
                        if !archivedAll.isEmpty {
                            DisclosureGroup(isExpanded: $showArchived) {
                                VStack(spacing: 8) {
                                    ForEach(archivedAll) { mem in
                                        AiSurfaceCard(cornerRadius: 18) {
                                            HStack(alignment: .top, spacing: 10) {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(mem.content)
                                                        .font(ImprovingFont.caption(13))
                                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                                    Text(mem.archivedReason ?? (mem.isExpired() ? "Caducado automáticamente" : "Archivado"))
                                                        .font(ImprovingFont.caption(11))
                                                        .foregroundColor(AiRedesignPalette.textMuted)
                                                }
                                                Spacer(minLength: 6)
                                                Button {
                                                    store.restoreCoachMemory(id: mem.id)
                                                    AppHaptics.selection()
                                                } label: {
                                                    Text("Restaurar")
                                                        .font(ImprovingFont.caption(11.5))
                                                        .fontWeight(.semibold)
                                                        .foregroundColor(AiRedesignPalette.primaryAccent)
                                                }
                                                .buttonStyle(.plain)
                                                Button {
                                                    store.deleteCoachMemoryPermanently(id: mem.id)
                                                } label: {
                                                    Image(systemName: "trash")
                                                        .font(.system(size: 12.5))
                                                        .foregroundColor(AiRedesignPalette.coralAccent)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            .padding(13)
                                        }
                                    }
                                }
                                .padding(.top, 8)
                            } label: {
                                Text("Archivados y caducados (\(archivedAll.count))")
                                    .font(ImprovingFont.caption(13))
                                    .fontWeight(.semibold)
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            .tint(AiRedesignPalette.textSecondary)
                            .padding(.top, 4)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 28)
                }
            }
        }
        .sheet(item: $editingMemory) { target in
            NavigationStack {
                Form {
                    Section("Recuerdo") {
                        TextField("Contenido", text: $editContent, axis: .vertical)
                            .lineLimit(2...5)
                    }
                    Section("Categoría e importancia") {
                        Picker("Categoría", selection: $editCategory) {
                            ForEach(CoachMemoryCategory.allCases) { cat in
                                Label(cat.displayName, systemImage: cat.icon).tag(cat)
                            }
                        }
                        Picker("Importancia", selection: $editImportance) {
                            Text("Crítica").tag(CoachMemoryImportance.critical)
                            Text("Alta").tag(CoachMemoryImportance.high)
                            Text("Normal").tag(CoachMemoryImportance.normal)
                        }
                    }
                }
                .navigationTitle("Editar recuerdo")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancelar") { editingMemory = nil }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Guardar") {
                            store.updateCoachMemory(
                                id: target.id,
                                content: editContent,
                                category: editCategory,
                                importance: editImportance,
                                makePermanent: editCategory != .temporaryContext
                            )
                            editingMemory = nil
                        }
                        .fontWeight(.bold)
                        .disabled(editContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .presentationDetents([.large])
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(title)
                .font(ImprovingFont.caption(12.5))
                .fontWeight(.semibold)
                .foregroundColor(isSelected ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textSecondary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(isSelected ? AiRedesignPalette.primaryAccent : AiRedesignPalette.card))
                .overlay(Capsule().strokeBorder(isSelected ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }

    private func memoryRecordCard(_ mem: CoachMemoryRecord) -> some View {
        let colors = categorySoftColors(mem.category)
        let daysLeft = mem.daysRemaining()
        return AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 7) {
                    HStack(spacing: 4) {
                        Image(systemName: mem.category.icon)
                            .font(.system(size: 10.5, weight: .semibold))
                        Text(mem.category.shortName)
                            .font(ImprovingFont.caption(11))
                            .fontWeight(.semibold)
                    }
                    .foregroundColor(colors.fg)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(colors.bg))

                    if let days = daysLeft {
                        Text("Caduca en \(days)d")
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.medium)
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    } else {
                        Text(mem.origin.badgeText)
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.medium)
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    }

                    Spacer()

                    Button {
                        AppHaptics.selection()
                        store.togglePinCoachMemory(id: mem.id)
                    } label: {
                        Image(systemName: mem.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 13))
                            .foregroundColor(mem.isPinned ? AiRedesignPalette.amberPillFg : AiRedesignPalette.textSecondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(mem.isPinned ? "Desfijar recuerdo" : "Fijar recuerdo")

                    Button {
                        editContent = mem.content
                        editCategory = mem.category
                        editImportance = mem.importance
                        editingMemory = mem
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Editar recuerdo")

                    Button {
                        AppHaptics.selection()
                        store.archiveCoachMemory(id: mem.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 13))
                            .foregroundColor(AiRedesignPalette.coralAccent)
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Archivar recuerdo")
                }

                Text(mem.content)
                    .font(ImprovingFont.body(14.5))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineSpacing(2)

                if daysLeft != nil {
                    Button {
                        AppHaptics.selection()
                        store.makeCoachMemoryPermanent(id: mem.id)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "infinity")
                                .font(.system(size: 11, weight: .semibold))
                            Text("Hacer permanente")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(16)
        }
    }
}

final class SpeechDictationController: ObservableObject {
    @Published var isRecording: Bool = false
    @Published var errorMessage: String? = nil
    private lazy var audioEngine = AVAudioEngine()
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private lazy var speechRecognizer = SFSpeechRecognizer(locale: Locale(identifier: "es-ES"))

    func toggleRecording(onTranscript: @escaping (String) -> Void) {
        if isRecording {
            stopRecording()
            return
        }
        errorMessage = nil
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            DispatchQueue.main.async {
                guard let self else { return }
                switch status {
                case .authorized:
                    Task {
                        let granted = await AVAudioApplication.requestRecordPermission()
                        await MainActor.run {
                            if granted {
                                self.startSession(onTranscript: onTranscript)
                            } else {
                                self.errorMessage = "Permiso de micrófono desactivado. Actívalo en Ajustes."
                            }
                        }
                    }
                case .denied, .restricted:
                    self.errorMessage = "Reconocimiento de voz denegado. Actívalo en Ajustes."
                case .notDetermined:
                    self.errorMessage = "No se pudo verificar el permiso de dictado."
                @unknown default:
                    self.errorMessage = "Dictado por voz no disponible."
                }
            }
        }
    }

    private func startSession(onTranscript: @escaping (String) -> Void) {
        stopRecording()
        guard let recognizer = speechRecognizer, recognizer.isAvailable else {
            errorMessage = "El reconocimiento de voz en español no está disponible ahora mismo."
            return
        }
        let session = AVAudioSession.sharedInstance()
        guard (try? session.setCategory(.record, mode: .measurement, options: .duckOthers)) != nil,
              (try? session.setActive(true, options: .notifyOthersOnDeactivation)) != nil else {
            errorMessage = "No se pudo iniciar el micrófono."
            return
        }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        self.recognitionRequest = req

        let inputNode = audioEngine.inputNode
        let hwFormat = inputNode.outputFormat(forBus: 0)
        let tapFormat: AVAudioFormat? = (hwFormat.sampleRate > 0 && hwFormat.channelCount > 0) ? hwFormat : nil
        inputNode.removeTap(onBus: 0)
        inputNode.installTap(onBus: 0, bufferSize: 1024, format: tapFormat) { buffer, _ in
            req.append(buffer)
        }
        audioEngine.prepare()
        guard (try? audioEngine.start()) != nil else {
            inputNode.removeTap(onBus: 0)
            errorMessage = "No se pudo capturar audio del micrófono."
            return
        }
        isRecording = true
        recognitionTask = recognizer.recognitionTask(with: req) { [weak self] result, error in
            if let r = result {
                let text = r.bestTranscription.formattedString
                DispatchQueue.main.async {
                    onTranscript(text)
                }
            }
            if error != nil || (result?.isFinal == true) {
                DispatchQueue.main.async {
                    self?.stopRecording()
                }
            }
        }
    }

    func stopRecording() {
        if audioEngine.isRunning {
            audioEngine.stop()
            audioEngine.inputNode.removeTap(onBus: 0)
        }
        recognitionRequest?.endAudio()
        recognitionRequest = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        isRecording = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
