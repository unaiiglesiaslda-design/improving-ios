import SwiftUI

private struct AutoDiarioRow: Identifiable {
    let id: String
    let emoji: String
    let title: String
    let state: JournalCheckState
}

private struct DiarioTimeEditTarget: Identifiable {
    let id: String
    let emoji: String
    let title: String
}

private enum DiarioHabitFilter: String, CaseIterable, Identifiable {
    case all = "Todos"
    case pending = "Pendientes"
    case auto = "AUTO"

    var id: String { rawValue }
}

// MARK: - 1. Diario Main Screen (v1.19.0 Light & OLED Dark Redesign)

struct DiarioScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onNavigate: (OverlayRoute) -> Void

    @State private var showMoodSheet: Bool = false
    @State private var showCustomizeSheet: Bool = false
    @State private var editingTimeTarget: DiarioTimeEditTarget? = nil
    @State private var calendarDayToken: Int = 0
    @State private var collapsedSections: Set<String> = []
    @State private var selectedHabitFilter: DiarioHabitFilter = .all

    private func dismissKeyboardIfActive() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    private func computeHabitStates(
        activeItems: [JournalCatalogItem],
        visibleCustomHabits: [CustomJournalHabit],
        selectedIso: String
    ) -> [String: (state: JournalCheckState, isAuto: Bool)] {
        var map: [String: (state: JournalCheckState, isAuto: Bool)] = [:]
        map.reserveCapacity(activeItems.count + visibleCustomHabits.count)
        for item in activeItems where !item.isMoodSpecial && !item.isHydrationSpecial {
            map[item.id] = store.effectiveJournalHabitState(id: item.id, for: selectedIso)
        }
        for custom in visibleCustomHabits {
            map[custom.id] = store.effectiveJournalHabitState(id: custom.id, for: selectedIso)
        }
        return map
    }

    var body: some View {
        let _ = colorScheme
        let selectedIso = store.selectedDateIso
        let moodOpt = store.journalMoodByDate[selectedIso]
        let moodLabels = ["Agotado", "Bajo", "Normal", "Bien", "Excelente"]
        let moodText = moodOpt.map { moodLabels[max(0, min(4, $0 - 1))] } ?? "Sin seleccionar"
        let waterMl = store.totalHydrationTodayMl
        let curSummary = store.currentDaySummary

        let activeItems = store.activeJournalCatalogItems
        let activeBySection: [(section: JournalSectionKind, items: [JournalCatalogItem])] = JournalSectionKind.displaySections.compactMap { sec in
            let list = activeItems.filter { $0.section == sec }
            return list.isEmpty ? nil : (sec, list)
        }
        let visibleCustomHabits = store.customJournalHabits.filter { !store.isHabitHidden($0.id) }

        let habitStatesById = computeHabitStates(
            activeItems: activeItems,
            visibleCustomHabits: visibleCustomHabits,
            selectedIso: selectedIso
        )

        let _ = calendarDayToken
        let cal = Calendar.current
        let earliestPastDays = store.earliestAvailablePastDays
        let requiredCompletionCount = store.requiredManualCountForCompletion
        let shortDayFmt = AppFormatters.dMMM
        let prevNightDate = cal.date(byAdding: .day, value: -1, to: store.selectedDate) ?? store.selectedDate
        let nightRangeLabel = "\(shortDayFmt.string(from: prevNightDate).replacingOccurrences(of: ".", with: "")) – \(shortDayFmt.string(from: store.selectedDate).replacingOccurrences(of: ".", with: ""))"

        let todayManualDone = store.manualCompletedCount(for: selectedIso)
        let todayCompleted = todayManualDone >= requiredCompletionCount

        let isItemCompleted: (JournalCatalogItem) -> Bool = { item in
            if item.isMoodSpecial { return moodOpt != nil }
            if item.isHydrationSpecial { return waterMl > 0 }
            return (habitStatesById[item.id]?.state ?? .unset) != .unset
        }
        let pendingCatalogCount = activeItems.filter { !isItemCompleted($0) }.count
        let pendingCustomCount = visibleCustomHabits.filter {
            (habitStatesById[$0.id]?.state ?? .unset) == .unset
        }.count
        let totalPendingCount = pendingCatalogCount + pendingCustomCount
        let autoCatalogCount = activeItems.filter { $0.supportsAutoTrack }.count

        let filteredBySection: [(section: JournalSectionKind, items: [JournalCatalogItem])] = activeBySection.compactMap { group in
            let filteredItems: [JournalCatalogItem]
            switch selectedHabitFilter {
            case .all:
                filteredItems = group.items
            case .pending:
                filteredItems = group.items.filter { !isItemCompleted($0) }
            case .auto:
                filteredItems = group.items.filter { $0.supportsAutoTrack }
            }
            return filteredItems.isEmpty ? nil : (group.section, filteredItems)
        }
        let filteredCustomHabits: [CustomJournalHabit] = {
            switch selectedHabitFilter {
            case .all:
                return visibleCustomHabits
            case .pending:
                return visibleCustomHabits.filter {
                    (habitStatesById[$0.id]?.state ?? .unset) == .unset
                }
            case .auto:
                return []
            }
        }()

        let autoRows: [AutoDiarioRow] = [
            AutoDiarioRow(id: "a_steps", emoji: "👟", title: "10.000+ pasos", state: store.automaticHabitState(id: "a_steps", day: curSummary)),
            AutoDiarioRow(id: "a_cardio", emoji: "🏃", title: "20+ minutos de cardio", state: store.automaticHabitState(id: "a_cardio", day: curSummary)),
            AutoDiarioRow(id: "a_strength", emoji: "🏋️", title: "20+ minutos de fuerza", state: store.automaticHabitState(id: "a_strength", day: curSummary)),
            AutoDiarioRow(id: "a_daylight", emoji: "☀️", title: "20+ minutos de luz natural", state: store.automaticHabitState(id: "a_daylight", day: curSummary)),
            AutoDiarioRow(id: "a_z2", emoji: "🟠", title: "30+ minutos en la zona 2", state: store.automaticHabitState(id: "a_z2", day: curSummary)),
            AutoDiarioRow(id: "a_stress", emoji: "💢", title: "50+ puntuación del Estrés", state: store.automaticHabitState(id: "a_stress", day: curSummary)),
            AutoDiarioRow(id: "a_strain", emoji: "😮‍💨", title: "Objetivo de Esfuerzo superado", state: store.automaticHabitState(id: "a_strain", day: curSummary)),
            AutoDiarioRow(id: "a_noise", emoji: "🔊", title: "Ruido al dormir 50+ dB", state: store.automaticHabitState(id: "a_noise", day: curSummary))
        ]

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                // 1. Clean Top Header & 7-Day Strip (isolated to keep swiping 120 FPS)
                DiarioDayHeaderStrip(
                    store: store,
                    earliestPastDays: earliestPastDays,
                    requiredCompletionCount: requiredCompletionCount,
                    onOpenInsights: { onNavigate(.journalInsights) },
                    onShowCustomize: { showCustomizeSheet = true }
                )

                // 2. Section Title + Manual Completion Pill
                HStack(alignment: .center) {
                    Text(store.dayOffset == 0 ? "Entradas de hoy" : "Entradas · \(store.dateLabel)")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: todayCompleted ? "checkmark.circle.fill" : "circle.dashed")
                            .font(.system(size: 11.5, weight: .bold))
                        Text("\(todayManualDone)/\(requiredCompletionCount) manuales")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                    }
                    .foregroundColor(todayCompleted ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5.5)
                    .background(AiLiquidGlassCapsule(tint: todayCompleted ? AiRedesignPalette.emeraldPillFg : nil))
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)

                // Transparent `Group` inside `LazyVStack` preserves 100% lazy virtualization across all ~15 sections & rows!
                Group {
                    // 3. Inline AI Coaching Card (matches redesign Light & Dark)
                    DetailInlineAiCoachingCard(
                        section: .diario,
                        store: store,
                        accentTint: AiRedesignPalette.primaryAccent,
                        accentSoftBg: AiRedesignPalette.bluePillBg
                    )

                    // 4. Isolated Daily Note Card
                    DiarioDailyNoteCard(store: store)

                    // 5. Redesigned Caffeine Window Card
                    CaffeineWindowCard(store: store, onAskCoach: store.isAIEnabled ? { onNavigate(.askBevel) } : nil)

                    // 6. Active Habits Count + Personalizar Pill
                    HStack {
                        Text("\(activeItems.count + visibleCustomHabits.count) hábitos activos · \(activeBySection.count) apartados")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        Button {
                            AppHaptics.selection()
                            showCustomizeSheet = true
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Personalizar")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                            }
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .background(AiLiquidGlassCapsule(tint: AiRedesignPalette.primaryAccent))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)

                    // 7. 3-Mode Segmented Capsule Track (Todos | Pendientes | ⚡ AUTO)
                    filterSegmentedTrack(
                        allCount: activeItems.count + visibleCustomHabits.count,
                        pendingCount: totalPendingCount,
                        autoCount: autoCatalogCount
                    )

                    if filteredBySection.isEmpty && filteredCustomHabits.isEmpty {
                        AiSurfaceCard(cornerRadius: 20) {
                            HStack(spacing: 12) {
                                Image(systemName: selectedHabitFilter == .pending ? "checkmark.seal.fill" : "bolt.slash.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(selectedHabitFilter == .pending ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.bluePillFg)
                                    .frame(width: 36, height: 36)
                                    .background(Circle().fill(selectedHabitFilter == .pending ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.bluePillBg))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(selectedHabitFilter == .pending ? "¡Todo registrado por hoy!" : "Sin hábitos AUTO activos")
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text(selectedHabitFilter == .pending
                                         ? "No te queda ningún hábito pendiente en este día."
                                         : "Pulsa «Personalizar» → «Solo AUTO» para activar hábitos que se rellenan solos con tus sensores.")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                        }
                    }

                    // 8. Grouped Section Cards (Suplementos, Alimentación, Hábitos de sueño, etc.)
                    ForEach(filteredBySection, id: \.section.id) { group in
                        sectionGroupCard(
                            section: group.section,
                            items: group.items,
                            nightRangeLabel: nightRangeLabel,
                            moodOpt: moodOpt,
                            moodText: moodText,
                            waterMl: waterMl,
                            habitStatesById: habitStatesById
                        )
                    }

                    // 9. Custom User Habits Card
                    if !filteredCustomHabits.isEmpty {
                        customHabitsCard(
                            habits: filteredCustomHabits,
                            habitStatesById: habitStatesById
                        )
                    }

                    // 10. Automáticos (Salud y Reloj) Grouped Card
                    automaticHealthCard(rows: autoRows)
                }
                .padding(.horizontal, 16)
            }
            .padding(.bottom, 155)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            calendarDayToken += 1
        }
        .sheet(isPresented: $showMoodSheet) {
            VStack(spacing: 16) {
                Capsule()
                    .fill(AiRedesignPalette.divider)
                    .frame(width: 40, height: 4)
                    .padding(.top, 10)
                Text("Estado de ánimo diario")
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                HStack(spacing: 8) {
                    let emojis = ["😫", "😕", "😐", "🙂", "🤩"]
                    ForEach(1...5, id: \.self) { m in
                        let isSel = moodOpt == m
                        Button {
                            AppHaptics.selection()
                            store.setJournalMood(m)
                            showMoodSheet = false
                        } label: {
                            VStack(spacing: 6) {
                                Text(emojis[m - 1]).font(.system(size: 26))
                                Text(moodLabels[m - 1])
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(isSel ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isSel ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.card)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(isSel ? AiRedesignPalette.emeraldPillFg.opacity(0.45) : AiRedesignPalette.cardBorder, lineWidth: 0.9)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .presentationDetents([.height(225)])
        }
        .sheet(isPresented: $showCustomizeSheet) {
            JournalCustomizeSheet(store: store, onClose: { showCustomizeSheet = false })
        }
        .sheet(item: $editingTimeTarget) { target in
            JournalHabitTimePickerSheet(
                emoji: target.emoji,
                title: target.title,
                initialTimeLabel: store.journalEventTime(habitId: target.id),
                onSave: { newTime in
                    store.setJournalEventTime(habitId: target.id, timeLabel: newTime)
                    editingTimeTarget = nil
                },
                onClose: { editingTimeTarget = nil }
            )
        }
    }

    @ViewBuilder
    private func filterSegmentedTrack(allCount: Int, pendingCount: Int, autoCount: Int) -> some View {
        HStack(spacing: 3) {
            ForEach(DiarioHabitFilter.allCases) { mode in
                let active = selectedHabitFilter == mode
                let count: Int = {
                    switch mode {
                    case .all: return allCount
                    case .pending: return pendingCount
                    case .auto: return autoCount
                    }
                }()
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                        selectedHabitFilter = mode
                    }
                } label: {
                    HStack(spacing: 4) {
                        if mode == .auto {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10, weight: .bold))
                        }
                        Text("\(mode.rawValue) \(count)")
                            .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .rounded))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                    }
                    .foregroundColor(active ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textSecondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        Group {
                            if active {
                                AiLiquidGlassCapsule(tint: AiRedesignPalette.primaryAccent)
                            }
                        }
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Capsule().fill(AiRedesignPalette.trackFill))
        .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
    }

    @ViewBuilder
    private func sectionGroupCard(
        section: JournalSectionKind,
        items: [JournalCatalogItem],
        nightRangeLabel: String,
        moodOpt: Int?,
        moodText: String,
        waterMl: Double,
        habitStatesById: [String: (state: JournalCheckState, isAuto: Bool)]
    ) -> some View {
        let secKey = section.rawValue
        let isCollapsed = collapsedSections.contains(secKey)
        let completedInSec = items.reduce(0) { acc, item in
            if item.isMoodSpecial { return acc + (moodOpt != nil ? 1 : 0) }
            if item.isHydrationSpecial { return acc + (waterMl > 0 ? 1 : 0) }
            return acc + ((habitStatesById[item.id]?.state ?? .unset) != .unset ? 1 : 0)
        }
        let ratioColor: Color = completedInSec > 0
            ? (completedInSec == items.count ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.activeGreen)
            : AiRedesignPalette.textMuted

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: isCollapsed ? 0 : 10) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                        if isCollapsed {
                            collapsedSections.remove(secKey)
                        } else {
                            collapsedSections.insert(secKey)
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: section.systemIcon)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .frame(width: 22)
                        Text(section.rawValue)
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        if section == .sleepHabits {
                            Text("· \(nightRangeLabel)")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textMuted)
                                .lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Text("\(completedInSec)/\(items.count)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(ratioColor)
                        Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !isCollapsed {
                    VStack(spacing: 8) {
                        ForEach(items) { item in
                            if item.isMoodSpecial {
                                specialActionRow(
                                    emoji: item.emoji,
                                    title: item.title,
                                    valueText: moodText,
                                    valueColor: moodOpt != nil ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted,
                                    action: { showMoodSheet = true }
                                )
                            } else if item.isHydrationSpecial {
                                specialActionRow(
                                    emoji: item.emoji,
                                    title: item.title,
                                    valueText: waterMl > 0 ? String(format: "%.0f ml", waterMl) : "Sin registrar",
                                    valueColor: waterMl >= 2000 ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary,
                                    action: {
                                        store.selectedNutrientKey = "Hidratación"
                                        onNavigate(.nutrientDetail)
                                    }
                                )
                            } else {
                                let eff = habitStatesById[item.id] ?? (state: .unset, isAuto: false)
                                nestedTriStateRow(
                                    habitId: item.id,
                                    emoji: item.emoji,
                                    title: item.title,
                                    state: eff.state,
                                    isAutoDetected: eff.isAuto,
                                    eventTime: store.journalEventTime(habitId: item.id),
                                    onSelect: { next in
                                        dismissKeyboardIfActive()
                                        var tx = Transaction()
                                        tx.disablesAnimations = true
                                        withTransaction(tx) {
                                            store.setJournalCheck(habitId: item.id, state: next)
                                        }
                                    },
                                    onTapTime: {
                                        editingTimeTarget = DiarioTimeEditTarget(id: item.id, emoji: item.emoji, title: item.title)
                                    }
                                )
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func customHabitsCard(
        habits: [CustomJournalHabit],
        habitStatesById: [String: (state: JournalCheckState, isAuto: Bool)]
    ) -> some View {
        let isCustomCollapsed = collapsedSections.contains("custom_user")
        let doneCount = habits.filter { (habitStatesById[$0.id]?.state ?? .unset) != .unset }.count

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: isCustomCollapsed ? 0 : 10) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                        if isCustomCollapsed { collapsedSections.remove("custom_user") } else { collapsedSections.insert("custom_user") }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.activeGreen)
                            .frame(width: 22)
                        Text("Tus hábitos propios")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        Text("\(doneCount)/\(habits.count)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(doneCount > 0 ? AiRedesignPalette.activeGreen : AiRedesignPalette.textMuted)
                        Image(systemName: isCustomCollapsed ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !isCustomCollapsed {
                    VStack(spacing: 8) {
                        ForEach(habits) { custom in
                            let eff = habitStatesById[custom.id] ?? (state: .unset, isAuto: false)
                            nestedTriStateRow(
                                habitId: custom.id,
                                emoji: custom.emoji,
                                title: custom.title,
                                state: eff.state,
                                isAutoDetected: false,
                                eventTime: store.journalEventTime(habitId: custom.id),
                                onSelect: { next in
                                    dismissKeyboardIfActive()
                                    var tx = Transaction()
                                    tx.disablesAnimations = true
                                    withTransaction(tx) {
                                        store.setJournalCheck(habitId: custom.id, state: next)
                                    }
                                },
                                onTapTime: {
                                    editingTimeTarget = DiarioTimeEditTarget(id: custom.id, emoji: custom.emoji, title: custom.title)
                                }
                            )
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func automaticHealthCard(rows: [AutoDiarioRow]) -> some View {
        let autoCollapsed = collapsedSections.contains("auto_legacy")
        let yesAutoCount = rows.filter { $0.state == .yes }.count

        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: autoCollapsed ? 0 : 10) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                        if autoCollapsed { collapsedSections.remove("auto_legacy") } else { collapsedSections.insert("auto_legacy") }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "applewatch")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .frame(width: 22)
                        Text("Automáticos (Salud y Reloj)")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        Text("\(yesAutoCount)/\(rows.count)")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        Image(systemName: autoCollapsed ? "chevron.down" : "chevron.up")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if !autoCollapsed {
                    VStack(spacing: 8) {
                        ForEach(rows) { row in
                            HStack(spacing: 10) {
                                Text(row.emoji).font(.system(size: 17))
                                Text(row.title)
                                    .font(.system(size: 14, weight: .medium, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                autoStatusBadge(state: row.state)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(AiRedesignPalette.nestedTile)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75)
                            )
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    @ViewBuilder
    private func autoStatusBadge(state: JournalCheckState) -> some View {
        switch state {
        case .yes:
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AiRedesignPalette.activeGreen))
        case .no:
            Image(systemName: "xmark")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(AiRedesignPalette.coralPillFg)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AiRedesignPalette.coralPillBg))
        case .unset:
            Image(systemName: "minus")
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(AiRedesignPalette.textMuted)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(AiRedesignPalette.neutralPillBg))
        }
    }

    private func specialActionRow(
        emoji: String,
        title: String,
        valueText: String,
        valueColor: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            HStack(spacing: 10) {
                Text(emoji).font(.system(size: 17))
                Text(title)
                    .font(.system(size: 14, weight: .medium, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(valueText)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(valueColor)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(AiRedesignPalette.textMuted)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    private func nestedTriStateRow(
        habitId: String,
        emoji: String,
        title: String,
        state: JournalCheckState,
        isAutoDetected: Bool = false,
        eventTime: String?,
        onSelect: @escaping (JournalCheckState) -> Void,
        onTapTime: @escaping () -> Void
    ) -> some View {
        let dosageSpec = JournalHabitDosageSpec.spec(for: habitId)
        let currentQuantity = store.journalQuantity(habitId: habitId) ?? dosageSpec?.defaultYesValue

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 9) {
                Text(emoji).font(.system(size: 17))
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(title)
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)
                        if isAutoDetected {
                            Text("AUTO")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(AiRedesignPalette.bluePillBg))
                        }
                        if state == .yes, let spec = dosageSpec, let q = currentQuantity {
                            Text(spec.formatValue(q))
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(q >= spec.highThreshold ? AiRedesignPalette.amberPillFg : AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(q >= spec.highThreshold ? AiRedesignPalette.amberPillBg : AiRedesignPalette.bluePillBg))
                        }
                    }

                    if state == .yes {
                        Button {
                            AppHaptics.selection()
                            onTapTime()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "clock")
                                    .font(.system(size: 9.5, weight: .semibold))
                                if let t = eventTime {
                                    Text(t)
                                        .font(.system(size: 11, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                } else {
                                    Text("+ Hora (opcional)")
                                        .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                }
                            }
                            .foregroundColor(eventTime != nil ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textMuted)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(eventTime != nil ? AiRedesignPalette.bluePillBg : AiRedesignPalette.card)
                            )
                            .overlay(
                                Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 4)

                HStack(spacing: 5) {
                    triSquareBtn(
                        icon: "xmark",
                        active: state == .no,
                        activeBg: AiRedesignPalette.coralPillBg,
                        activeFg: AiRedesignPalette.coralPillFg
                    ) {
                        AppHaptics.selection()
                        onSelect(state == .no ? .unset : .no)
                    }

                    if !(isAutoDetected && state != .unset) {
                        triSquareBtn(
                            icon: "minus",
                            active: state == .unset,
                            activeBg: AiRedesignPalette.neutralPillBg,
                            activeFg: AiRedesignPalette.textPrimary
                        ) {
                            AppHaptics.selection()
                            onSelect(.unset)
                        }
                    }

                    triSquareBtn(
                        icon: "checkmark",
                        active: state == .yes,
                        activeBg: AiRedesignPalette.activeGreen,
                        activeFg: AiRedesignPalette.activeGreenOnSolid
                    ) {
                        AppHaptics.selection()
                        onSelect(state == .yes ? .unset : .yes)
                    }
                }
            }

            if state == .yes, let spec = dosageSpec {
                let activeVal = currentQuantity ?? spec.defaultYesValue
                HStack(spacing: 6) {
                    Text("Dosis:")
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(AiRedesignPalette.textMuted)
                    ForEach(spec.presets, id: \.self) { preset in
                        let sel = abs(activeVal - preset) < 0.05
                        Button {
                            AppHaptics.selection()
                            store.setJournalQuantity(habitId: habitId, quantity: preset)
                        } label: {
                            Text(spec.formatValue(preset))
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(sel ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textSecondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(sel ? AiRedesignPalette.primaryAccent : AiRedesignPalette.card))
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        store.setJournalQuantity(habitId: habitId, quantity: max(spec.minVal, activeVal - spec.step))
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .buttonStyle(.plain)
                    Button {
                        AppHaptics.selection()
                        store.setJournalQuantity(habitId: habitId, quantity: min(spec.maxVal, activeVal + spec.step))
                    } label: {
                        Image(systemName: "plus.circle.fill")
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9.5)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
    }

    private func triSquareBtn(
        icon: String,
        active: Bool,
        activeBg: Color,
        activeFg: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundColor(active ? activeFg : AiRedesignPalette.textMuted)
                .frame(width: 29, height: 29)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(active ? activeBg : AiRedesignPalette.card)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(active ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.75)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 2. Diario ✨ Información Screen (v1.19.0 Light & OLED Dark Redesign)

struct JournalInsightsScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var target: JournalImpactTarget = .sleep
    @State private var trendWindow: JournalTrendWindow = .days90

    private var targetIcon: String {
        switch target {
        case .sleep: return "moon"
        case .recovery: return "leaf"
        case .hrv: return "waveform.path.ecg"
        case .stress: return "flame"
        }
    }

    private func shortTabLabel(_ tab: JournalImpactTarget) -> String {
        switch tab {
        case .recovery: return "Recup."
        case .sleep: return "Sueño"
        case .hrv: return "VFC"
        case .stress: return "Estrés"
        }
    }

    var body: some View {
        let _ = colorScheme
        let allItems = store.computeJournalImpacts(for: target, windowDays: trendWindow.rawValue)
        let highItems = allItems.filter { $0.reliability == .high }
        let lowItems = allItems.filter { $0.reliability == .low }
        let lockedItems = allItems.filter { $0.reliability == .locked }
        let headerTitle: String = {
            switch target {
            case .sleep: return "Puntuación del Sueño"
            case .recovery: return "Recuperación"
            case .hrv: return "VFC Basal Nocturna"
            case .stress: return "Estrés Fisiológico"
            }
        }()
        let headerSubtitle: String = {
            switch target {
            case .sleep:
                return "Impacto ajustado de tus hábitos sobre el sueño en \(trendWindow.label.lowercased()) (hábitos diurnos D → D+1 y nocturnos de su propia noche)."
            case .recovery:
                return "Impacto ajustado de tus hábitos sobre tu recuperación en \(trendWindow.label.lowercased()), controlando fatiga previa y base personal."
            case .hrv:
                return "Efecto real en milisegundos sobre tu VFC basal nocturna durante \(trendWindow.label.lowercased()), filtrando noches atípicas."
            case .stress:
                return "Qué hábitos suben o reducen tu estrés diario medio en \(trendWindow.label.lowercased()), usando solo días cerrados."
            }
        }()

        let hasUserFilledForm = store.totalManualDiarioDaysLogged > 0
        let manualSpan = store.manualDiarioSpanDays
        let daysLogged = store.totalManualDiarioDaysLogged
        let closedCutoffLabel = store.journalInsightsAnchorDateLabel(for: target)

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. Top Navigation Row (<  |  ✨ Información)
                HStack {
                    AiCircleIconButton(
                        systemName: "chevron.left",
                        size: 38,
                        iconSize: 14,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onBack
                    )
                    Spacer()
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        Text("Información")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    .padding(.horizontal, 14)
                    .frame(height: 36)
                    .background(AiLiquidGlassCapsule(tint: AiRedesignPalette.primaryAccent))
                }
                .padding(.top, 6)

                // 2. Title + Right Icon Badge + Subtitle
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(headerTitle)
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(headerSubtitle)
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    AiSurfaceCard(cornerRadius: 15) {
                        Image(systemName: targetIcon)
                            .font(.system(size: 19, weight: .medium))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .frame(width: 46, height: 46)
                    }
                }

                // 3. 4-Metric Capsule Track (Recup. | Sueño | VFC | Estrés)
                HStack(spacing: 3) {
                    ForEach(JournalImpactTarget.allCases) { tab in
                        let active = target == tab
                        Button {
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                target = tab
                            }
                        } label: {
                            Text(shortTabLabel(tab))
                                .font(.system(size: 12.5, weight: active ? .bold : .medium, design: .rounded))
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                                .foregroundColor(active ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 9)
                                .background(
                                    Group {
                                        if active {
                                            AiLiquidGlassCapsule(tint: AiRedesignPalette.primaryAccent)
                                        }
                                    }
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(4)
                .background(Capsule().fill(AiRedesignPalette.trackFill))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

                // 4. Window Filter Pills (30 días | 90 días | 6 meses | Todo)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(JournalTrendWindow.allCases) { win in
                            let sel = trendWindow == win
                            Button {
                                AppHaptics.selection()
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    trendWindow = win
                                }
                            } label: {
                                Text(win.label)
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .foregroundColor(sel ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.textSecondary)
                                    .padding(.horizontal, 13)
                                    .padding(.vertical, 7)
                                    .background(
                                        Capsule().fill(sel ? AiRedesignPalette.primaryAccent : AiRedesignPalette.card)
                                    )
                                    .overlay(
                                        Capsule().strokeBorder(sel ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.85)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // 4b. Closed-Data Precision Banner (explains stability at 00:30 & confounder adjustment)
                if hasUserFilledForm {
                    HStack(spacing: 7) {
                        Image(systemName: "checkmark.shield")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                        Text("Datos cerrados hasta \(closedCutoffLabel) · excluye días incompletos y filtra atípicos")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(2)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(AiRedesignPalette.nestedTile)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.7)
                    )
                }

                // 5. Empty or Collecting Data State
                if !hasUserFilledForm {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Image(systemName: "checklist")
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.bluePillFg)
                                    .frame(width: 38, height: 38)
                                    .background(Circle().fill(AiRedesignPalette.bluePillBg))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Sin hábitos registrados todavía")
                                        .font(.system(size: 15, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("0 / 30 días de seguimiento real")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                            }
                            Text("Marca ✓ o ✕ en tus hábitos cada día; al completar 30 días reales calcularemos el impacto exacto de cada hábito sobre tu \(target.rawValue.lowercased()).")
                                .font(ImprovingFont.body(13))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16)
                    }
                } else if highItems.isEmpty && lowItems.isEmpty {
                    let progressDays = min(max(manualSpan, daysLogged), ImprovingStore.diarioRequiredTrackingDays)
                    let frac = Double(progressDays) / Double(ImprovingStore.diarioRequiredTrackingDays)
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text("Recopilando tus datos reales")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                Text("\(progressDays)/30 días")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                            }
                            AiLiquidProgressBar(
                                fraction: frac,
                                tint: AiRedesignPalette.primaryAccent,
                                height: 7.5
                            )
                            Text("Llevas \(daysLogged) día(s) registrado(s). Los porcentajes de impacto se desbloquean al cumplir 30 días de seguimiento real con positivos (✓) y negativos (✕).")
                                .font(ImprovingFont.body(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16)
                    }
                }

                // 6. High Reliability Impacts
                if !highItems.isEmpty {
                    impactAxisHeader
                    ForEach(highItems) { item in
                        impactBarCard(item: item, isHighReliability: true)
                    }
                }

                // 7. Low Reliability Section
                if !lowItems.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Fiabilidad baja")
                            .font(.system(size: 17.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Sigue registrando datos para mejorar la puntuación de fiabilidad.")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    .padding(.top, highItems.isEmpty ? 4 : 10)

                    if highItems.isEmpty {
                        impactAxisHeader
                    }
                    ForEach(lowItems) { item in
                        impactBarCard(item: item, isHighReliability: false)
                    }
                }

                // 8. Locked Labels Section (Unified Card with Nested Rows)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Etiquetas bloqueadas")
                        .font(.system(size: 17.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text("Completa al menos 30 días y registra positivos y negativos para desbloquear cada etiqueta.")
                        .font(ImprovingFont.caption(12.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.top, 10)

                if lockedItems.isEmpty {
                    AiSurfaceCard(cornerRadius: 20) {
                        HStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                            Text("Todas tus etiquetas ya cuentan con suficiente historial para calcular su impacto.")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        .padding(14)
                    }
                } else {
                    AiSurfaceCard(cornerRadius: 22) {
                        VStack(spacing: 8) {
                            ForEach(lockedItems) { item in
                                HStack(spacing: 11) {
                                    Text(item.emoji).font(.system(size: 17))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .lineLimit(1)
                                        let progressText = item.daysRemainingFor30d > 0
                                            ? "Faltan \(item.daysRemainingFor30d) d (regla 30 d) · ✓ \(item.yesCount) · ✕ \(item.noCount)"
                                            : "\(item.yesCount)/5 positivos · \(item.noCount)/5 negativos"
                                        Text(progressText)
                                            .font(ImprovingFont.caption(11.5))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "lock")
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundColor(AiRedesignPalette.textMuted)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                            }
                        }
                        .padding(12)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
    }

    private var impactAxisHeader: some View {
        HStack {
            Text("Negativo")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundColor(AiRedesignPalette.coralPillFg)
                .padding(.horizontal, 11)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(AiRedesignPalette.coralPillBg))
            Spacer()
            Text("Impacto (\(target.unitSuffix.trimmingCharacters(in: .whitespaces))) · \(trendWindow.label)")
                .font(ImprovingFont.caption(11.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
            Spacer()
            Text("Positivo")
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .foregroundColor(AiRedesignPalette.bluePillFg)
                .padding(.horizontal, 11)
                .padding(.vertical, 4.5)
                .background(Capsule().fill(AiRedesignPalette.bluePillBg))
        }
        .padding(.vertical, 2)
    }

    private func impactBarCard(item: JournalHabitImpactItem, isHighReliability: Bool) -> some View {
        let pct = item.impactPct
        let isPositive = item.isBeneficialImpact && pct != 0
        let signText = pct == 0 ? "0\(item.unitSuffix)" : item.formattedImpactText
        let hasMeaningfulSignal = isHighReliability && (item.isStatisticallySignificant || (item.pValue ?? 1.0) < 0.15)
        let barColor: Color = {
            if !hasMeaningfulSignal || pct == 0 { return AiRedesignPalette.textSecondary.opacity(0.65) }
            return isPositive ? AiRedesignPalette.primaryAccent : DetailSemanticColors.strainWarm
        }()
        let dotColor: Color = {
            if !hasMeaningfulSignal || pct == 0 { return AiRedesignPalette.textSecondary }
            return isPositive ? AiRedesignPalette.primaryAccent : DetailSemanticColors.hrCoral
        }()
        let textColor: Color = {
            if !hasMeaningfulSignal || pct == 0 { return AiRedesignPalette.textSecondary }
            return isPositive ? AiRedesignPalette.primaryAccent : DetailSemanticColors.hrCoral
        }()
        let frac = min(max(Double(abs(pct)) / 15.0, pct == 0 ? 0.0 : 0.10), 1.0)
        let moeSegment = item.marginOfError.map { " · ±\($0)\(item.unitSuffix)" } ?? ""
        let badgeLabel = item.statisticalBadge ?? (isHighReliability ? "Alta confianza" : "Preliminar")

        return AiSurfaceCard(cornerRadius: 20) {
            VStack(spacing: 12) {
                HStack(spacing: 11) {
                    Text(item.emoji)
                        .font(.system(size: 17))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(AiRedesignPalette.nestedTile))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(1)
                        Text("\(item.yesCount) sí · \(item.noCount) no\(moeSegment) · \(badgeLabel)")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(item.isStatisticallySignificant ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Spacer(minLength: 4)

                    Text(signText)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(textColor)
                }

                // Bidirectional Centered Bar
                GeometryReader { geo in
                    let w = max(geo.size.width, 1)
                    let midX = w * 0.5
                    let halfW = max(midX - 6, 10)
                    let fillW = halfW * CGFloat(frac)

                    ZStack {
                        Capsule()
                            .fill(AiRedesignPalette.trackFill)
                            .frame(height: 7)

                        if fillW > 2 {
                            if isPositive {
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: fillW, height: 7)
                                    .position(x: midX + fillW * 0.5, y: geo.size.height * 0.5)
                            } else {
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: fillW, height: 7)
                                    .position(x: midX - fillW * 0.5, y: geo.size.height * 0.5)
                            }
                        }

                        Circle()
                            .fill(dotColor)
                            .frame(width: 10, height: 10)
                            .overlay(Circle().strokeBorder(AiRedesignPalette.card, lineWidth: 1.6))
                            .position(x: midX, y: geo.size.height * 0.5)
                    }
                }
                .frame(height: 14)
            }
            .padding(14)
        }
    }
}

// MARK: - 3. Registro Diario Sectioned Catalog Picker (v1.19.0 Light & OLED Dark Redesign)

private struct JournalCustomizeSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var searchText: String = ""
    @State private var filterAutoOnly: Bool = false
    @State private var expandedSections: Set<String> = ["selected"]
    @State private var showSettingsAndCustom: Bool = false
    @State private var newEmoji: String = "⚡"
    @State private var newTitle: String = ""
    @State private var isNightSection: Bool = false
    @State private var pendingDeleteCustomHabit: CustomJournalHabit? = nil

    private let suggestedEmojis = ["💊", "😴", "📚", "🏋️", "⚽", "🧘", "☕", "🍵", "❄️", "🧠", "🩹", "⚡"]
    private let quickIdeas = ["Estudio intenso", "Exámenes", "Sauna post-gym", "Estiramientos", "Magnesio noche"]

    private var reminderTimeBinding: Binding<Date> {
        Binding(
            get: {
                var comps = DateComponents()
                comps.hour = store.notificationSettings.journalReminderHour
                comps.minute = store.notificationSettings.journalReminderMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: { newDate in
                let c = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                var cfg = store.notificationSettings
                cfg.journalReminderHour = c.hour ?? 22
                cfg.journalReminderMinute = c.minute ?? 0
                store.updateNotificationSettings(cfg, promptPermission: cfg.journalReminderEnabled)
            }
        )
    }

    private func toggleSection(_ key: String) {
        AppHaptics.selection()
        withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
            if expandedSections.contains(key) {
                expandedSections.remove(key)
            } else {
                expandedSections.insert(key)
            }
        }
    }

    private func catalogCheckboxRow(_ item: JournalCatalogItem, showSectionSub: Bool = false) -> some View {
        let active = store.isJournalCatalogItemActive(item)
        return Button {
            AppHaptics.selection()
            withAnimation(.easeInOut(duration: 0.16)) {
                store.toggleJournalCatalogItemActive(item)
            }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 6) {
                        Text(item.title)
                            .font(.system(size: 14.5, weight: active ? .semibold : .regular, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .multilineTextAlignment(.leading)
                        if item.supportsAutoTrack {
                            Text("AUTO")
                                .font(.system(size: 8.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(AiRedesignPalette.bluePillBg))
                        }
                    }
                    if showSectionSub {
                        Text(item.autoTrackHint ?? item.section.rawValue)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    } else if let hint = item.autoTrackHint {
                        Text(hint)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? AiRedesignPalette.primaryAccent : AiRedesignPalette.card)
                        .frame(width: 24, height: 24)
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(active ? Color.clear : AiRedesignPalette.textMuted.opacity(0.45), lineWidth: 1.4)
                        .frame(width: 24, height: 24)
                    if active {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                    }
                }
            }
            .padding(.horizontal, 13)
            .padding(.vertical, 11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        let _ = colorScheme
        let activeItems = store.activeJournalCatalogItems
        let totalSelected = activeItems.count + store.customJournalHabits.filter { !store.isHabitHidden($0.id) }.count
        let cleanQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        let basePool: [JournalCatalogItem] = filterAutoOnly ? JournalCatalog.autoTrackableItems : JournalCatalog.allItems
        let searchMatches: [JournalCatalogItem] = cleanQuery.isEmpty ? [] : basePool.filter { item in
            let t = "\(item.title) \(item.section.rawValue) \(item.autoTrackHint ?? "")".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            return t.contains(cleanQuery)
        }
        let autoTotalCount = JournalCatalog.autoTrackableItems.count
        let autoActiveCount = JournalCatalog.autoTrackableItems.filter { store.isJournalCatalogItemActive($0) }.count

        ZStack(alignment: .bottom) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 13) {
                    // 1. Custom Modal Header
                    HStack {
                        Color.clear.frame(width: 38, height: 38)
                        Spacer()
                        Text("Registro diario")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        AiCircleIconButton(
                            systemName: "chevron.down",
                            size: 38,
                            iconSize: 13,
                            foreground: AiRedesignPalette.textPrimary,
                            action: onClose
                        )
                    }
                    .padding(.top, 8)

                    // 2. Prompt Title + Subtitle
                    VStack(alignment: .leading, spacing: 5) {
                        Text("¿Qué quieres registrar?")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Elige lo que haces algunos días y otros no. Los marcados con AUTO se registran solos salvo que lo cambies tú o la IA.")
                            .font(ImprovingFont.body(13))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    // 3. Search Field
                    HStack(spacing: 9) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textMuted)
                        TextField("Buscar entre \(JournalCatalog.allItems.count) opciones", text: $searchText)
                            .font(ImprovingFont.body(14))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        if !searchText.isEmpty {
                            Button { searchText = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 15))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11.5)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.9))

                    // 4. Filter Pills (Todos | ✨ Solo AUTO)
                    HStack(spacing: 8) {
                        Button {
                            AppHaptics.selection()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                filterAutoOnly = false
                            }
                        } label: {
                            let isDark = AiRedesignPalette.isDark
                            Text("Todos (\(JournalCatalog.allItems.count))")
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(!filterAutoOnly ? (isDark ? Color(hex: 0x050607) : Color.white) : AiRedesignPalette.textSecondary)
                                .padding(.horizontal, 13)
                                .padding(.vertical, 7.5)
                                .background(Capsule().fill(!filterAutoOnly ? (isDark ? Color.white : AiRedesignPalette.textPrimary) : AiRedesignPalette.card))
                                .overlay(Capsule().strokeBorder(!filterAutoOnly ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.85))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                filterAutoOnly = true
                            }
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10.5, weight: .semibold))
                                Text("Solo AUTO (\(autoTotalCount))")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                            }
                            .foregroundColor(filterAutoOnly ? AiRedesignPalette.primaryAccentOnSolid : AiRedesignPalette.primaryAccent)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7.5)
                            .background(Capsule().fill(filterAutoOnly ? AiRedesignPalette.primaryAccent : AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(filterAutoOnly ? Color.clear : AiRedesignPalette.cardBorder, lineWidth: 0.85))
                        }
                        .buttonStyle(.plain)

                        Spacer(minLength: 4)

                        if filterAutoOnly {
                            let allAutoOn = autoActiveCount == autoTotalCount
                            Button {
                                AppHaptics.selection()
                                withAnimation(.easeInOut(duration: 0.18)) {
                                    store.setAllAutoTrackableJournalHabitsActive(!allAutoOn)
                                }
                            } label: {
                                Text(allAutoOn ? "Quitar extras" : "Activar todos")
                                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                    .foregroundColor(allAutoOn ? AiRedesignPalette.textSecondary : AiRedesignPalette.emeraldPillFg)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(allAutoOn ? AiRedesignPalette.nestedTile : AiRedesignPalette.emeraldPillBg))
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if !cleanQuery.isEmpty {
                        if searchMatches.isEmpty {
                            AiSurfaceCard(cornerRadius: 20) {
                                VStack(spacing: 6) {
                                    Text("No hay coincidencias para «\(searchText)»")
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textPrimary)
                                    Text("Puedes añadirlo como hábito personalizado más abajo.")
                                        .font(ImprovingFont.caption(12))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(18)
                            }
                        } else {
                            AiSurfaceCard(cornerRadius: 22) {
                                VStack(spacing: 8) {
                                    ForEach(searchMatches) { item in
                                        catalogCheckboxRow(item, showSectionSub: true)
                                    }
                                }
                                .padding(12)
                            }
                        }
                    } else {
                        // 5. Seleccionados Collapsible Card
                        let selExpanded = expandedSections.contains("selected")
                        AiSurfaceCard(cornerRadius: 22) {
                            VStack(spacing: selExpanded ? 10 : 0) {
                                Button { toggleSection("selected") } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "checkmark.circle")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                                        Text("Seleccionados")
                                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                        Spacer()
                                        Text("\(activeItems.count)")
                                            .font(.system(size: 11.5, weight: .bold, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 3.5)
                                            .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                        Image(systemName: selExpanded ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 11.5, weight: .semibold))
                                            .foregroundColor(AiRedesignPalette.textMuted)
                                    }
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if selExpanded {
                                    if activeItems.isEmpty {
                                        Text("Ningún hábito seleccionado todavía.")
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(AiRedesignPalette.textMuted)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .padding(.top, 4)
                                    } else {
                                        VStack(spacing: 8) {
                                            ForEach(activeItems) { item in
                                                catalogCheckboxRow(item)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(14)
                        }

                        // 6. All 15 Collapsible Catalog Sections
                        ForEach(JournalSectionKind.allCases) { sec in
                            let rawSecItems = JournalCatalog.items(in: sec)
                            let secItems = filterAutoOnly ? rawSecItems.filter(\.supportsAutoTrack) : rawSecItems
                            if !secItems.isEmpty {
                                let isOpen = filterAutoOnly || expandedSections.contains(sec.rawValue)
                                let selectedInSec = secItems.filter { store.isJournalCatalogItemActive($0) }.count

                                AiSurfaceCard(cornerRadius: 20) {
                                    VStack(spacing: isOpen ? 10 : 0) {
                                        Button { toggleSection(sec.rawValue) } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: sec.systemIcon)
                                                    .font(.system(size: 15, weight: .semibold))
                                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                                    .frame(width: 22)
                                                Text(sec.rawValue)
                                                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                                Spacer()
                                                Text("\(selectedInSec > 0 ? selectedInSec : secItems.count)")
                                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                                    .monospacedDigit()
                                                    .foregroundColor(selectedInSec > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                                                    .padding(.horizontal, 9)
                                                    .padding(.vertical, 3.5)
                                                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                                    .font(.system(size: 11.5, weight: .semibold))
                                                    .foregroundColor(AiRedesignPalette.textMuted)
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        if isOpen {
                                            VStack(spacing: 8) {
                                                ForEach(secItems) { item in
                                                    catalogCheckboxRow(item)
                                                }
                                            }
                                        }
                                    }
                                    .padding(14)
                                }
                            }
                        }
                    }

                    // 7. Custom Habits & Nightly Reminder Card
                    customAndReminderCard
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 104)
            }
            .scrollDismissesKeyboard(.interactively)

            // Sticky Primary Accent Bottom CTA ("Continuar con 39 →")
            Button {
                AppHaptics.success()
                onClose()
            } label: {
                HStack(spacing: 8) {
                    Text("Continuar con \(totalSelected)")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 14, weight: .bold))
                }
                .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 15.5)
                .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                .shadow(color: AiRedesignPalette.primaryAccent.opacity(0.28), radius: 12, y: 4)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .confirmationDialog(
            "¿Eliminar hábito personalizado?",
            isPresented: Binding(
                get: { pendingDeleteCustomHabit != nil },
                set: { if !$0 { pendingDeleteCustomHabit = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("Eliminar hábito", role: .destructive) {
                if let h = pendingDeleteCustomHabit {
                    store.deleteCustomJournalHabit(id: h.id)
                }
                pendingDeleteCustomHabit = nil
            }
            Button("Cancelar", role: .cancel) { pendingDeleteCustomHabit = nil }
        } message: {
            Text("Se eliminará «\(pendingDeleteCustomHabit?.title ?? "")» de tu Diario.")
        }
    }

    private var customAndReminderCard: some View {
        AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: showSettingsAndCustom ? 12 : 0) {
                Button {
                    AppHaptics.selection()
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                        showSettingsAndCustom.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "plus.circle")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                            .frame(width: 22)
                        Text("Hábitos propios y recordatorio")
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        Image(systemName: showSettingsAndCustom ? "chevron.up" : "chevron.down")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if showSettingsAndCustom {
                    Divider().background(AiRedesignPalette.divider)

                    Toggle(isOn: Binding(
                        get: { store.notificationSettings.journalReminderEnabled },
                        set: { val in
                            var cfg = store.notificationSettings
                            cfg.journalReminderEnabled = val
                            store.updateNotificationSettings(cfg, promptPermission: val)
                        }
                    )) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Recordatorio nocturno del Diario")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("Solo te avisa si aún no has rellenado el día")
                                .font(ImprovingFont.caption(11.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    .tint(AiRedesignPalette.activeGreen)

                    if store.notificationSettings.journalReminderEnabled {
                        HStack {
                            Text("Hora del aviso")
                                .font(ImprovingFont.body(13))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer()
                            DatePicker("", selection: reminderTimeBinding, displayedComponents: .hourAndMinute)
                                .labelsHidden()
                        }
                    }

                    Divider().background(AiRedesignPalette.divider)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(suggestedEmojis, id: \.self) { em in
                                Button {
                                    AppHaptics.selection()
                                    newEmoji = em
                                } label: {
                                    Text(em)
                                        .font(.system(size: 17))
                                        .frame(width: 34, height: 34)
                                        .background(RoundedRectangle(cornerRadius: 10).fill(newEmoji == em ? AiRedesignPalette.bluePillBg : AiRedesignPalette.nestedTile))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(quickIdeas, id: \.self) { idea in
                                Button {
                                    AppHaptics.selection()
                                    newTitle = idea
                                } label: {
                                    Text("+ \(idea)")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        TextField("✨", text: $newEmoji)
                            .font(.system(size: 17))
                            .multilineTextAlignment(.center)
                            .frame(width: 42)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 10).fill(AiRedesignPalette.nestedTile))
                        TextField("Nombre del hábito propio…", text: $newTitle)
                            .font(ImprovingFont.body(14))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(9)
                            .background(RoundedRectangle(cornerRadius: 10).fill(AiRedesignPalette.nestedTile))
                    }

                    HStack {
                        Spacer()
                        Button {
                            let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            AppHaptics.success()
                            store.addCustomJournalHabit(emoji: newEmoji, title: trimmed, isNightHabit: isNightSection)
                            newTitle = ""
                        } label: {
                            Text("Añadir al Diario")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 8.5)
                                .background(Capsule().fill(AiRedesignPalette.activeGreen))
                        }
                        .buttonStyle(.plain)
                    }

                    if !store.customJournalHabits.isEmpty {
                        Divider().background(AiRedesignPalette.divider)
                        ForEach(store.customJournalHabits) { custom in
                            HStack(spacing: 10) {
                                Text(custom.emoji).font(.system(size: 17))
                                Text(custom.title)
                                    .font(ImprovingFont.body(14))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                Button {
                                    pendingDeleteCustomHabit = custom
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(DetailSemanticColors.hrCoral)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }
}

// MARK: - Optional Event Time Picker Sheet for Diario Habits

private struct JournalHabitTimePickerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    let emoji: String
    let title: String
    let initialTimeLabel: String?
    let onSave: (String?) -> Void
    let onClose: () -> Void

    @State private var includeTime: Bool
    @State private var pickedDate: Date

    init(
        emoji: String,
        title: String,
        initialTimeLabel: String?,
        onSave: @escaping (String?) -> Void,
        onClose: @escaping () -> Void
    ) {
        self.emoji = emoji
        self.title = title
        self.initialTimeLabel = initialTimeLabel
        self.onSave = onSave
        self.onClose = onClose

        let cal = Calendar.current
        var base = Date()
        if let raw = initialTimeLabel?.trimmingCharacters(in: .whitespacesAndNewlines),
           raw.contains(":") {
            let comps = raw.split(separator: ":")
            if comps.count >= 2, let h = Int(comps[0]), let m = Int(comps[1]),
               (0...23).contains(h), (0...59).contains(m),
               let d = cal.date(bySettingHour: h, minute: m, second: 0, of: base) {
                base = d
            }
        }
        _includeTime = State(initialValue: true)
        _pickedDate = State(initialValue: base)
    }

    private func formattedHHmm(_ date: Date) -> String {
        AppFormatters.hhmm.string(from: date)
    }

    var body: some View {
        let _ = colorScheme
        VStack(spacing: 14) {
            Capsule()
                .fill(AiRedesignPalette.divider)
                .frame(width: 40, height: 4)
                .padding(.top, 10)

            HStack(spacing: 10) {
                Text(emoji).font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                    Text("Hora del evento (opcional)")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                Spacer()
                AiCircleIconButton(systemName: "xmark", size: 32, iconSize: 12, action: onClose)
            }

            Toggle("Registrar hora del evento", isOn: $includeTime)
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .tint(AiRedesignPalette.activeGreen)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14).fill(AiRedesignPalette.card))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))

            if includeTime {
                HStack(spacing: 8) {
                    quickTimeChip("Ahora") { pickedDate = Date() }
                    quickTimeChip("-1 h") { pickedDate = Date().addingTimeInterval(-3600) }
                    quickTimeChip("-2 h") { pickedDate = Date().addingTimeInterval(-7200) }
                    Spacer()
                }

                DatePicker("", selection: $pickedDate, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel)
                    .labelsHidden()
                    .frame(height: 125)
                    .clipped()
            } else {
                Text("El hábito quedará marcado en tu Diario sin hora concreta.")
                    .font(ImprovingFont.caption(12.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            }

            HStack(spacing: 10) {
                if initialTimeLabel != nil {
                    Button {
                        AppHaptics.selection()
                        onSave(nil)
                    } label: {
                        Text("Quitar hora")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.coralPillFg)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Capsule().fill(AiRedesignPalette.coralPillBg))
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    AppHaptics.lightImpact()
                    onSave(includeTime ? formattedHHmm(pickedDate) : nil)
                } label: {
                    Text(includeTime ? "Guardar \(formattedHHmm(pickedDate))" : "Guardar sin hora")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .presentationDetents([.height(includeTime ? 385 : 240)])
    }

    private func quickTimeChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            Text(label)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(AiRedesignPalette.card))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Caffeine 5h Half-Life Curve, Meal-to-Bedtime Window & Auto-Sync Card (Preserved Helper)

struct CaffeineHalfLifeAndAutoSyncCard: View {
    var store: ImprovingStore

    var body: some View {
        let timing = store.caffeineAndMealTimingToday
        let caffColor: Color = timing.caffeineClearForSleep ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.strainWarm

        AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(caffColor)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(caffColor.opacity(0.15)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("CURVA DE CAFEÍNA (T½ 5H) Y VENTANA CENA → SUEÑO")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text(timing.statusSummary)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if !store.mealsToday.isEmpty {
                        Button {
                            AppHaptics.selection()
                            store.syncAutoJournalHabits(for: store.selectedDateIso)
                            store.persistState()
                        } label: {
                            HStack(spacing: 3) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 10, weight: .bold))
                                Text("Auto")
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.bold)
                            }
                            .foregroundColor(AiRedesignPalette.bluePillFg)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                        }
                        .buttonStyle(.plain)
                    }
                }

                HStack(spacing: 12) {
                    Label("Ingerida: \(Int(timing.totalCaffeineTodayMg)) mg", systemImage: "bolt.fill")
                    Label("Al dormir: ~\(Int(timing.estimatedCaffeineAtBedtimeMg)) mg", systemImage: "moon.zzz.fill")
                        .foregroundColor(caffColor)
                    if let gap = timing.hoursFromLastMealToBedtime {
                        Label("Digestión: \(String(format: "%.1f", locale: AppFormatters.esLocale, gap)) h", systemImage: "fork.knife")
                            .foregroundColor(gap >= 2.8 ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral)
                    }
                }
                .font(ImprovingFont.caption(11.5))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textSecondary)
            }
            .padding(13)
        }
    }
}

/// Isolated header + scrollable day carousel for `DiarioScreen`.
private struct DiarioDayHeaderStrip: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let earliestPastDays: Int
    let requiredCompletionCount: Int
    let onOpenInsights: () -> Void
    let onShowCustomize: () -> Void

    @State private var carouselVisibleOffset: Int? = nil
    @State private var scrollToTodayTrigger: Int = 0

    var body: some View {
        let _ = colorScheme
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let headerMonthLabel: String = {
            if let visOff = carouselVisibleOffset,
               let visDt = cal.date(byAdding: .day, value: visOff, to: todayStart) {
                return AppFormatters.monthYearEs.string(from: visDt).capitalized
            }
            return store.monthYearLabel
        }()
        let isScrolledAwayFromToday = store.dayOffset > 0 || (carouselVisibleOffset ?? 0) < -5
        let wdFmt = AppFormatters.weekdayShortEs

        VStack(alignment: .leading, spacing: 10) {
            // Top Utility Row (Calendar | ✨ Información + Sliders)
            HStack {
                CalendarAnchorButton(store: store) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(
                            Circle()
                                .fill(AiRedesignPalette.card)
                                .shadow(color: AiRedesignPalette.cardShadow, radius: 5, y: 2)
                        )
                        .overlay(Circle().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                }

                Spacer()

                HStack(spacing: 8) {
                    Button {
                        AppHaptics.selection()
                        onOpenInsights()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: store.isAIEnabled ? "sparkles" : "chart.xyaxis.line")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.primaryAccent)
                            Text("Información")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(
                            Capsule()
                                .fill(AiRedesignPalette.card)
                                .shadow(color: AiRedesignPalette.cardShadow, radius: 5, y: 2)
                        )
                        .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)

                    AiCircleIconButton(
                        systemName: "slider.horizontal.3",
                        size: 38,
                        iconSize: 13.5,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onShowCustomize
                    )
                }
            }
            .padding(.horizontal, 16)

            // Title + Month + Day Shift Controls
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Diario")
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text(headerMonthLabel)
                        .font(ImprovingFont.caption(13.5))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    if isScrolledAwayFromToday {
                        Button {
                            AppHaptics.selection()
                            store.selectDayOffset(0)
                            carouselVisibleOffset = 0
                            scrollToTodayTrigger += 1
                        } label: {
                            Text("Hoy")
                                .font(.system(size: 12, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 11)
                                .frame(height: 34)
                                .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                        }
                        .buttonStyle(.plain)
                    }
                    AiCircleIconButton(
                        systemName: "chevron.left",
                        size: 34,
                        iconSize: 11.5,
                        foreground: AiRedesignPalette.textPrimary,
                        action: {
                            AppHaptics.selection()
                            store.shiftDay(1)
                        }
                    )
                    AiCircleIconButton(
                        systemName: "chevron.right",
                        size: 34,
                        iconSize: 11.5,
                        foreground: store.dayOffset > 0 ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted.opacity(0.35),
                        action: {
                            if store.dayOffset > 0 {
                                AppHaptics.selection()
                                store.shiftDay(-1)
                            }
                        }
                    )
                    .disabled(store.dayOffset == 0)
                }
            }
            .padding(.horizontal, 16)

            // 7-Day Interactive Strip
            ScrollableDayCarousel(
                selectedDayOffset: store.dayOffset,
                futureDaysCount: 1,
                minPastDays: earliestPastDays,
                scrollToTodayTrigger: scrollToTodayTrigger,
                spacing: 4,
                horizontalPadding: 16,
                stripHeight: 88,
                onVisibleDayChanged: { vis in
                    carouselVisibleOffset = vis
                }
            ) { offset in
                let dt = cal.date(byAdding: .day, value: offset, to: todayStart) ?? todayStart
                let pastOffset = max(0, -offset)
                let isFuture = offset > 0
                let isSelected = !isFuture && (pastOffset == store.dayOffset)
                let dayNum = cal.component(.day, from: dt)
                let monthTag = CarouselMonthBadge.monthLabelIfFirstDay(dt, calendar: cal)
                let dayName = monthTag ?? String(wdFmt.string(from: dt).replacingOccurrences(of: ".", with: "").prefix(3))
                let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
                let manualDone = store.manualCompletedCount(for: iso)
                let isCompleted = manualDone >= requiredCompletionCount

                Button {
                    if !isFuture {
                        AppHaptics.selection()
                        store.selectDayOffset(pastOffset)
                    }
                } label: {
                    VStack(spacing: 5) {
                        Text(dayName)
                            .font(.system(size: monthTag != nil ? 10 : 11, weight: isSelected ? .bold : .medium, design: .rounded))
                            .foregroundColor(isSelected ? AiRedesignPalette.primaryAccent : (monthTag != nil ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textMuted))
                            .lineLimit(1)

                        Text("\(dayNum)")
                            .font(.system(size: 14, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(isSelected ? AiRedesignPalette.textPrimary : (isFuture ? AiRedesignPalette.textMuted : AiRedesignPalette.textPrimary))

                        ZStack {
                            if isFuture {
                                Circle()
                                    .strokeBorder(AiRedesignPalette.divider, lineWidth: 1.2)
                                    .frame(width: 24, height: 24)
                            } else if isCompleted {
                                Circle()
                                    .fill(isSelected ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.amberPillBg)
                                    .frame(width: 24, height: 24)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 10.5, weight: .bold))
                                    .foregroundColor(isSelected ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.amberPillFg)
                            } else if manualDone > 0 {
                                Circle()
                                    .fill(AiRedesignPalette.emeraldPillBg)
                                    .frame(width: 24, height: 24)
                                Text("\(manualDone)")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.emeraldPillFg)
                            } else {
                                Circle()
                                    .strokeBorder(isSelected ? AiRedesignPalette.primaryAccent : AiRedesignPalette.divider, lineWidth: 1.4)
                                    .frame(width: 24, height: 24)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(isSelected ? AiRedesignPalette.card : Color.clear)
                            .shadow(color: isSelected ? AiRedesignPalette.cardShadow : .clear, radius: 5, y: 2)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .strokeBorder(isSelected ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.9)
                    )
                    .opacity(isFuture ? 0.42 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(isFuture)
            }
        }
        .padding(.top, 6)
    }
}

/// Isolated daily note editor card for `DiarioScreen`.
private struct DiarioDailyNoteCard: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore

    @State private var noteDraft: String = ""
    @State private var noteSavedFeedback: Bool = false
    @FocusState private var isNoteFocused: Bool

    var body: some View {
        let _ = colorScheme
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: "square.and.pencil")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    Text("Nota del día")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    if noteSavedFeedback {
                        Text("✓ Guardada")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                    } else if noteDraft.trimmingCharacters(in: .whitespacesAndNewlines) != store.journalNote() {
                        Button("Guardar") {
                            isNoteFocused = false
                            store.setJournalNote(noteDraft)
                            noteSavedFeedback = true
                        }
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .buttonStyle(.plain)
                    } else if store.isAIEnabled {
                        Text("Coach IA")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3.5)
                            .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                    }
                }

                TextField(
                    "Añade contexto para hoy (ej. exámenes, mal descanso, agujetas, viaje)…",
                    text: $noteDraft,
                    axis: .vertical
                )
                .focused($isNoteFocused)
                .lineLimit(2...4)
                .font(ImprovingFont.body(13.5))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                .onSubmit {
                    store.setJournalNote(noteDraft)
                    noteSavedFeedback = true
                }
            }
            .padding(14)
        }
        .onAppear {
            noteDraft = store.journalNote()
            noteSavedFeedback = false
        }
        .onChange(of: store.selectedDateIso) { oldIso, newIso in
            let trimmed = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != store.journalNote(for: oldIso) {
                store.setJournalNote(noteDraft, for: oldIso)
            }
            noteDraft = store.journalNote(for: newIso)
            noteSavedFeedback = false
        }
        .onDisappear {
            let trimmed = noteDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed != store.journalNote() {
                store.setJournalNote(noteDraft)
            }
        }
        .onChange(of: isNoteFocused) { _, focused in
            if !focused {
                let currentSaved = store.journalNote()
                if noteDraft.trimmingCharacters(in: .whitespacesAndNewlines) != currentSaved {
                    store.setJournalNote(noteDraft)
                    noteSavedFeedback = true
                }
            } else {
                noteSavedFeedback = false
            }
        }
    }
}
