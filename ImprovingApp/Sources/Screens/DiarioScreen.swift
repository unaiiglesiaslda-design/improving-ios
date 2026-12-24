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

struct DiarioScreen: View {
    var store: ImprovingStore
    let onNavigate: (OverlayRoute) -> Void

    @State private var showMoodSheet: Bool = false
    @State private var showCustomizeSheet: Bool = false
    @State private var editingTimeTarget: DiarioTimeEditTarget? = nil
    @State private var calendarDayToken: Int = 0
    @State private var collapsedSections: Set<String> = ["auto_legacy"]
    @State private var selectedHabitFilter: DiarioHabitFilter = .all

    private func dismissKeyboardIfActive() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    var body: some View {
        // STRICT RULE: Every manual checkbox starts UNSET (center —) unless auto-tracked from real sensor data or actively chosen!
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

        // Compute effective habit states ONCE per active item (reused by filter counts, section headers, and rows!)
        let habitStatesById: [String: (state: JournalCheckState, isAuto: Bool)] = {
            var map: [String: (state: JournalCheckState, isAuto: Bool)] = [:]
            map.reserveCapacity(activeItems.count + visibleCustomHabits.count)
            for item in activeItems where !item.isMoodSpecial && !item.isHydrationSpecial {
                map[item.id] = store.effectiveJournalHabitState(id: item.id, for: selectedIso)
            }
            for custom in visibleCustomHabits {
                map[custom.id] = store.effectiveJournalHabitState(id: custom.id, for: selectedIso)
            }
            return map
        }()

        let _ = calendarDayToken
        let cal = Calendar.current
        let earliestPastDays = store.earliestAvailablePastDays
        let requiredCompletionCount = store.requiredManualCountForCompletion
        let shortDayFmt = AppFormatters.dMMM
        let prevNightDate = cal.date(byAdding: .day, value: -1, to: store.selectedDate) ?? store.selectedDate
        let nightRangeLabel = "\(shortDayFmt.string(from: prevNightDate).replacingOccurrences(of: ".", with: "")) - \(shortDayFmt.string(from: store.selectedDate).replacingOccurrences(of: ".", with: ""))"

        VStack(spacing: 0) {
            DiarioDayHeaderStrip(
                store: store,
                earliestPastDays: earliestPastDays,
                requiredCompletionCount: requiredCompletionCount,
                onOpenInsights: { onNavigate(.journalInsights) },
                onShowCustomize: { showCustomizeSheet = true }
            )

            Divider().background(BevelColors.divider)

            let todayManualDone = store.manualCompletedCount(for: selectedIso)
            let todayCompleted = todayManualDone >= requiredCompletionCount

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .center) {
                        Text(store.dayOffset == 0 ? "Entradas de hoy" : "Entradas · \(store.dateLabel)")
                            .font(ImprovingFont.sectionTitle(18))
                            .foregroundColor(BevelColors.textPrimary)
                        Spacer()
                        HStack(spacing: 5) {
                            Image(systemName: todayCompleted ? "checkmark.circle.fill" : "circle.dashed")
                                .font(.system(size: 12, weight: .bold))
                            Text("\(todayManualDone)/\(store.requiredManualCountForCompletion) manuales")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                        }
                        .foregroundColor(todayCompleted ? BevelColors.greenPrimary : BevelColors.textSecondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Capsule().fill(todayCompleted ? BevelColors.greenSoftBg : BevelColors.card))
                        .overlay(Capsule().strokeBorder(todayCompleted ? BevelColors.greenSoftBorder : BevelColors.cardBorder, lineWidth: 0.8))
                    }
                    .padding(.top, 12)

                    // Valoración IA del Diario con contexto total (Diario + Nutrición + Analíticas + Biometría + Clima)
                    LiveAiCoachingCard(section: .diario, store: store)

                    // Nota del día aislada (escribir aquí nunca redibuja la lista completa de hábitos!)
                    DiarioDailyNoteCard(store: store)

                    // Ventana de cafeína (curva farmacocinética T½ 5,5 h, umbral de sueño 20 mg y registro rápido)
                    CaffeineWindowCard(store: store, onAskCoach: store.isAIEnabled ? { onNavigate(.askBevel) } : nil)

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

                    HStack {
                        Text("\(activeItems.count + visibleCustomHabits.count) hábitos activos en \(activeBySection.count) apartados")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(BevelColors.textSecondary)
                        Spacer()
                        Button {
                            AppHaptics.selection()
                            showCustomizeSheet = true
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.system(size: 11, weight: .bold))
                                Text("Personalizar")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                            }
                            .foregroundColor(BevelColors.skyBlue)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)

                    // Quick 3-mode filter strip (Todos · Pendientes · AUTO)
                    HStack(spacing: 7) {
                        ForEach(DiarioHabitFilter.allCases) { mode in
                            let active = selectedHabitFilter == mode
                            let count: Int = {
                                switch mode {
                                case .all: return activeItems.count + visibleCustomHabits.count
                                case .pending: return totalPendingCount
                                case .auto: return autoCatalogCount
                                }
                            }()
                            Button {
                                AppHaptics.selection()
                                withAnimation(.spring(response: 0.24, dampingFraction: 0.88)) {
                                    selectedHabitFilter = mode
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    if mode == .auto {
                                        Image(systemName: "bolt.fill")
                                            .font(.system(size: 9.5, weight: .bold))
                                    }
                                    Text(mode.rawValue)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.bold)
                                    Text("\(count)")
                                        .font(ImprovingFont.microLabel(9.5))
                                        .monospacedDigit()
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 1.5)
                                        .background(Capsule().fill(active ? Color.white.opacity(0.22) : BevelColors.cardSubtle))
                                }
                                .foregroundColor(active ? .white : BevelColors.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7.5)
                                .background(
                                    Capsule(style: .continuous)
                                        .fill(active ? (mode == .auto ? BevelColors.skyBlue : BevelColors.indigoEnd) : BevelColors.card)
                                )
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(active ? .clear : BevelColors.cardBorder, lineWidth: 0.7)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if filteredBySection.isEmpty && filteredCustomHabits.isEmpty {
                        BevelCard(cornerRadius: 18) {
                            HStack(spacing: 10) {
                                Image(systemName: selectedHabitFilter == .pending ? "checkmark.seal.fill" : "bolt.slash.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundColor(selectedHabitFilter == .pending ? BevelColors.greenPrimary : BevelColors.skyBlue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(selectedHabitFilter == .pending ? "¡Todo registrado por hoy!" : "Sin hábitos AUTO activos")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text(selectedHabitFilter == .pending
                                         ? "No te queda ningún hábito pendiente en este día."
                                         : "Pulsa «Personalizar» → «Solo AUTO» para activar hábitos que se rellenan solos con tus sensores.")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .padding(14)
                        }
                    }

                    // Sectioned Active Diario Habits (grouped cleanly by category!)
                    ForEach(filteredBySection, id: \.section.id) { group in
                        let sec = group.section
                        let secKey = sec.rawValue
                        let isCollapsed = collapsedSections.contains(secKey)
                        let completedInSec = group.items.reduce(0) { acc, item in
                            if item.isMoodSpecial { return acc + (moodOpt != nil ? 1 : 0) }
                            if item.isHydrationSpecial { return acc + (waterMl > 0 ? 1 : 0) }
                            return acc + ((habitStatesById[item.id]?.state ?? .unset) != .unset ? 1 : 0)
                        }

                        VStack(alignment: .leading, spacing: 8) {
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
                                    Image(systemName: sec.systemIcon)
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(BevelColors.periwinkleStart)
                                        .frame(width: 24, height: 24)
                                        .background(Circle().fill(BevelColors.periwinkleStart.opacity(0.14)))
                                    Text(sec.rawValue)
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(BevelColors.textPrimary)
                                    if sec == .sleepHabits {
                                        Text("· \(nightRangeLabel)")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.textMuted)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text("\(completedInSec)/\(group.items.count)")
                                        .font(ImprovingFont.caption(11))
                                        .fontWeight(.bold)
                                        .monospacedDigit()
                                        .foregroundColor(completedInSec == group.items.count && completedInSec > 0 ? BevelColors.greenPrimary : BevelColors.textSecondary)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(completedInSec == group.items.count && completedInSec > 0 ? BevelColors.greenSoftBg : BevelColors.cardSubtle))
                                    Image(systemName: isCollapsed ? "chevron.down" : "chevron.up")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)

                            if !isCollapsed {
                                ForEach(group.items) { item in
                                    if item.isMoodSpecial {
                                        Button { showMoodSheet = true } label: {
                                            BevelCard(cornerRadius: 16) {
                                                HStack(spacing: 12) {
                                                    Text(item.emoji).font(.system(size: 18))
                                                    Text(item.title)
                                                        .font(ImprovingFont.cardTitle(14.5))
                                                        .foregroundColor(BevelColors.textPrimary)
                                                    Spacer()
                                                    Text(moodText)
                                                        .font(ImprovingFont.body(13.5))
                                                        .foregroundColor(moodOpt != nil ? BevelColors.textPrimary : BevelColors.textMuted)
                                                    Image(systemName: "arrow.right")
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundColor(BevelColors.textSecondary)
                                                        .frame(width: 34, height: 34)
                                                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                                                }
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 10)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    } else if item.isHydrationSpecial {
                                        Button {
                                            store.selectedNutrientKey = "Hidratación"
                                            onNavigate(.nutrientDetail)
                                        } label: {
                                            BevelCard(cornerRadius: 16) {
                                                HStack(spacing: 10) {
                                                    Text(item.emoji).font(.system(size: 18))
                                                    Text(item.title)
                                                        .font(ImprovingFont.cardTitle(14.5))
                                                        .foregroundColor(BevelColors.textPrimary)
                                                    Spacer()
                                                    Text(waterMl > 0 ? String(format: "%.0f ml", waterMl) : "Sin registrar")
                                                        .font(ImprovingFont.cardTitle(13.5))
                                                        .monospacedDigit()
                                                        .foregroundColor(waterMl >= 2000 ? BevelColors.greenPrimary : BevelColors.textSecondary)
                                                    Image(systemName: "arrow.right")
                                                        .font(.system(size: 13, weight: .semibold))
                                                        .foregroundColor(BevelColors.textSecondary)
                                                        .frame(width: 34, height: 34)
                                                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                                        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                                                }
                                                .padding(.horizontal, 14)
                                                .padding(.vertical, 9)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                    } else {
                                        let eff = habitStatesById[item.id] ?? (state: .unset, isAuto: false)
                                        triStateRow(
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

                    // Custom User Habits Section (if any)
                    if !filteredCustomHabits.isEmpty {
                        let isCustomCollapsed = collapsedSections.contains("custom_user")
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                AppHaptics.selection()
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                    if isCustomCollapsed { collapsedSections.remove("custom_user") } else { collapsedSections.insert("custom_user") }
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "sparkles")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundColor(BevelColors.greenPrimary)
                                        .frame(width: 24, height: 24)
                                        .background(Circle().fill(BevelColors.greenSoftBg))
                                    Text("Tus hábitos propios")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    Image(systemName: isCustomCollapsed ? "chevron.down" : "chevron.up")
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                                .padding(.top, 8)
                            }
                            .buttonStyle(.plain)

                            if !isCustomCollapsed {
                                ForEach(filteredCustomHabits) { custom in
                                    let eff = habitStatesById[custom.id] ?? (state: .unset, isAuto: false)
                                    triStateRow(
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

                    // Automático Section (collapsible summary of Health / Watch auto-metrics)
                    let autoCollapsed = collapsedSections.contains("auto_legacy")
                    let autoRows: [AutoDiarioRow] = [
                        AutoDiarioRow(id: "a_steps", emoji: "👟", title: "10.000+ pasos", state: store.automaticHabitState(id: "a_steps", day: curSummary)),
                        AutoDiarioRow(id: "a_cardio", emoji: "🏃", title: "20+ minutos de cardio", state: store.automaticHabitState(id: "a_cardio", day: curSummary)),
                        AutoDiarioRow(id: "a_strength", emoji: "🏋️", title: "20+ minutos de fuerza", state: store.automaticHabitState(id: "a_strength", day: curSummary)),
                        AutoDiarioRow(id: "a_daylight", emoji: "☀️", title: "20+ minutos de luz natural", state: store.automaticHabitState(id: "a_daylight", day: curSummary)),
                        AutoDiarioRow(id: "a_z2", emoji: "🟠", title: "30+ minutos en la zona 2", state: store.automaticHabitState(id: "a_z2", day: curSummary)),
                        AutoDiarioRow(id: "a_stress", emoji: "💢", title: "50+ puntuación del Estrés", state: store.automaticHabitState(id: "a_stress", day: curSummary)),
                        AutoDiarioRow(id: "a_strain", emoji: "😮‍💨", title: "Objetivo de Esfuerzo superado", state: store.automaticHabitState(id: "a_strain", day: curSummary)),
                        AutoDiarioRow(id: "a_noise", emoji: "🔊", title: "Ruido al dormir de 50+ dB", state: store.automaticHabitState(id: "a_noise", day: curSummary)),
                    ]
                    Button {
                        AppHaptics.selection()
                        withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                            if autoCollapsed { collapsedSections.remove("auto_legacy") } else { collapsedSections.insert("auto_legacy") }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "applewatch.radiowaves.left.and.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(BevelColors.skyBlue)
                                .frame(width: 24, height: 24)
                                .background(Circle().fill(BevelColors.skySoftBg))
                            Text("Automáticos (Salud y Reloj)")
                                .font(ImprovingFont.cardTitle(15))
                                .foregroundColor(BevelColors.textPrimary)
                            Spacer()
                            let yesAutoCount = autoRows.filter { $0.state == .yes }.count
                            Text("\(yesAutoCount)/\(autoRows.count)")
                                .font(ImprovingFont.caption(11))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.skyBlue)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(BevelColors.skySoftBg))
                            Image(systemName: autoCollapsed ? "chevron.down" : "chevron.up")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundColor(BevelColors.textMuted)
                        }
                        .padding(.top, 10)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if !autoCollapsed {
                        ForEach(autoRows) { row in
                            BevelCard(cornerRadius: 16) {
                                HStack(spacing: 12) {
                                    Text(row.emoji).font(.system(size: 18))
                                    Text(row.title)
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    if row.state == .unset {
                                        Image(systemName: "minus.circle")
                                            .font(.system(size: 20))
                                            .foregroundColor(BevelColors.textMuted)
                                    } else {
                                        HStack(spacing: 6) {
                                            Image(systemName: "sparkles")
                                                .font(.system(size: 14))
                                                .foregroundColor(row.state == .yes ? BevelColors.greenPrimary : BevelColors.coralHigh)
                                            Image(systemName: row.state == .yes ? "checkmark.circle.fill" : "xmark.circle.fill")
                                                .font(.system(size: 22))
                                                .foregroundColor(row.state == .yes ? BevelColors.greenPrimary : BevelColors.coralHigh)
                                        }
                                    }
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 13)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 155)
            }
            .background(BevelColors.canvas)
            .scrollDismissesKeyboard(.interactively)
        }
        .background(BevelColors.canvas)
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
            calendarDayToken += 1
        }
        .sheet(isPresented: $showMoodSheet) {
            VStack(spacing: 16) {
                Capsule().fill(BevelColors.trackGroove).frame(width: 40, height: 4).padding(.top, 10)
                Text("Estado de ánimo diario")
                    .font(ImprovingFont.sectionTitle(18))
                    .foregroundColor(BevelColors.textPrimary)
                HStack(spacing: 10) {
                    let emojis = ["😫", "😕", "😐", "🙂", "🤩"]
                    ForEach(1...5, id: \.self) { m in
                        Button {
                            store.setJournalMood(m)
                            showMoodSheet = false
                        } label: {
                            VStack(spacing: 6) {
                                Text(emojis[m - 1]).font(.system(size: 28))
                                Text(moodLabels[m - 1]).font(ImprovingFont.caption(11)).foregroundColor(BevelColors.textSecondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 14).fill(moodOpt == m ? BevelColors.greenSoftBg : BevelColors.card))
                        }
                    }
                }
            }
            .padding(20)
            .background(BevelColors.sheetHeaderBg.ignoresSafeArea())
            .presentationDetents([.height(220)])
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

    private func triStateRow(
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
        return BevelCard(cornerRadius: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text(emoji).font(.system(size: 18))
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(title)
                                .font(ImprovingFont.cardTitle(14.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .lineLimit(1)
                            if isAutoDetected {
                                Text("AUTO")
                                    .font(ImprovingFont.microLabel(8.5))
                                    .foregroundColor(BevelColors.skyBlue)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(BevelColors.skySoftBg))
                            }
                            if state == .yes, let spec = dosageSpec, let q = currentQuantity {
                                Text(spec.formatValue(q))
                                    .font(ImprovingFont.caption(10.5))
                                    .fontWeight(.bold)
                                    .monospacedDigit()
                                    .foregroundColor(q >= spec.highThreshold ? BevelColors.amberStart : BevelColors.skyBlue)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(BevelColors.cardSubtle))
                            }
                        }

                        if state == .yes {
                            Button {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                onTapTime()
                            } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "clock")
                                        .font(.system(size: 10, weight: .semibold))
                                    if let t = eventTime {
                                        Text(t)
                                            .font(ImprovingFont.caption(11))
                                            .fontWeight(.bold)
                                            .monospacedDigit()
                                    } else {
                                        Text("+ Hora (opcional)")
                                            .font(ImprovingFont.caption(10.5))
                                            .fontWeight(.medium)
                                    }
                                }
                                .foregroundColor(eventTime != nil ? BevelColors.bioTeal : BevelColors.textMuted)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(
                                    Capsule().fill(eventTime != nil ? BevelColors.bioTeal.opacity(0.14) : BevelColors.cardSubtle)
                                )
                                .overlay(
                                    Capsule().strokeBorder(eventTime != nil ? BevelColors.bioTeal.opacity(0.35) : BevelColors.cardBorder, lineWidth: 0.7)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer()
                    HStack(spacing: 2) {
                        triBtn(icon: "xmark", active: state == .no, activeFill: Color(hex: 0x7A3229), activeBorder: BevelColors.coralHigh) {
                            UISelectionFeedbackGenerator().selectionChanged()
                            onSelect(state == .no ? .unset : .no)
                        }
                        triBtn(icon: "minus", active: state == .unset, activeFill: BevelColors.floatingDarkButton, activeBorder: Color.white.opacity(0.22)) {
                            UISelectionFeedbackGenerator().selectionChanged()
                            onSelect(.unset)
                        }
                        triBtn(icon: "checkmark", active: state == .yes, activeFill: Color(hex: 0x1E6B45), activeBorder: BevelColors.greenPrimary) {
                            UISelectionFeedbackGenerator().selectionChanged()
                            onSelect(state == .yes ? .unset : .yes)
                        }
                    }
                    .padding(2)
                    .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                }

                // Quantified Dosage Selector when marked Yes (WHOOP / Bevel style!)
                if state == .yes, let spec = dosageSpec {
                    let activeVal = currentQuantity ?? spec.defaultYesValue
                    HStack(spacing: 6) {
                        Text("Dosis:")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                        ForEach(spec.presets, id: \.self) { preset in
                            let sel = abs(activeVal - preset) < 0.05
                            Button {
                                AppHaptics.selection()
                                store.setJournalQuantity(habitId: habitId, quantity: preset)
                            } label: {
                                Text(spec.formatValue(preset))
                                    .font(ImprovingFont.caption(11))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundColor(sel ? .white : BevelColors.textSecondary)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(sel ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer()
                        Button {
                            store.setJournalQuantity(habitId: habitId, quantity: max(spec.minVal, activeVal - spec.step))
                        } label: {
                            Image(systemName: "minus.circle.fill").foregroundColor(BevelColors.textMuted)
                        }
                        .buttonStyle(.plain)
                        Button {
                            store.setJournalQuantity(habitId: habitId, quantity: min(spec.maxVal, activeVal + spec.step))
                        } label: {
                            Image(systemName: "plus.circle.fill").foregroundColor(BevelColors.skyBlue)
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
        }
    }

    private func triBtn(icon: String, active: Bool, activeFill: Color, activeBorder: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .bold))
                .foregroundColor(active ? .white : BevelColors.textMuted.opacity(0.6))
                .frame(width: 34, height: 32)
                .background(RoundedRectangle(cornerRadius: 9).fill(active ? activeFill : .clear))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(active ? activeBorder : .clear, lineWidth: 1.2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Diario ✨ Información Screen (Literal Match to Screenshots 1 & 2: Puntuación del Sueño & Recuperación)

struct JournalInsightsScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var target: JournalImpactTarget = .sleep
    @State private var trendWindow: JournalTrendWindow = .days30

    var body: some View {
        let allItems = store.computeJournalImpacts(for: target, windowDays: trendWindow.rawValue)
        let highItems = allItems.filter { $0.reliability == .high }
        let lowItems = allItems.filter { $0.reliability == .low }
        let lockedItems = allItems.filter { $0.reliability == .locked }
        let headerTitle: String = {
            switch target {
            case .sleep: return "Puntuación del Sueño"
            case .recovery: return "Puntuación de Recuperación"
            case .hrv: return "VFC Basal Nocturna"
            case .stress: return "Estrés Fisiológico"
            }
        }()
        let headerSubtitle: String = {
            switch target {
            case .sleep:
                return "Cómo tus hábitos impactan tu sueño en la ventana de \(trendWindow.label.lowercased()) (efecto causal D → D+1)."
            case .recovery:
                return "Cómo tus hábitos mueven tu recuperación en la ventana de \(trendWindow.label.lowercased()) (efecto causal D → D+1)."
            case .hrv:
                return "Cómo tus hábitos elevan o reducen tu VFC basal en milisegundos durante \(trendWindow.label.lowercased())."
            case .stress:
                return "Qué hábitos disparan o calman tu estrés medio diario en la ventana de \(trendWindow.label.lowercased())."
            }
        }()

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                // Atmospheric Header (Starry Night for Sueño, Misty Dusk Hills for Recuperación)
                ZStack(alignment: .topLeading) {
                    if target == .sleep {
                        LinearGradient(
                            colors: BevelColors.isDarkMode
                                ? [Color(hex: 0x26386B), Color(hex: 0x1A2241), BevelColors.canvas]
                                : [Color(hex: 0x26386B), Color(hex: 0x2E437D), Color(hex: 0x3D528E)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                        // Subtle starry night sky + crescent moon (Screenshot 1)
                        Canvas { ctx, sz in
                            let stars: [(CGFloat, CGFloat, CGFloat)] = [
                                (0.12, 0.16, 1.5), (0.28, 0.24, 1.2), (0.45, 0.14, 1.8),
                                (0.62, 0.20, 1.4), (0.82, 0.18, 1.6), (0.91, 0.30, 1.2),
                                (0.18, 0.36, 1.2), (0.54, 0.34, 1.5), (0.76, 0.40, 1.3)
                            ]
                            for (fx, fy, r) in stars {
                                ctx.fill(Path(ellipseIn: CGRect(x: sz.width * fx, y: sz.height * fy, width: r * 2, height: r * 2)), with: .color(Color.white.opacity(0.45)))
                            }
                        }
                        HStack {
                            Spacer()
                            Image(systemName: "moon.fill")
                                .font(.system(size: 32))
                                .foregroundColor(Color.white.opacity(0.82))
                                .shadow(color: Color.white.opacity(0.45), radius: 10)
                                .padding(.top, 52)
                                .padding(.trailing, 76)
                        }
                    } else {
                        // Misty dusk hills atmosphere (Screenshot 2)
                        LinearGradient(
                            colors: BevelColors.isDarkMode
                                ? [Color(hex: 0x676B78), Color(hex: 0x3D4150), BevelColors.canvas]
                                : [Color(hex: 0x4A5368), Color(hex: 0x384154), Color(hex: 0x2D3546)],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.black.opacity(0.32)))
                                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8))
                        }
                        .padding(.top, 8)

                        Spacer(minLength: 26)

                        HStack(spacing: 6) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(.white.opacity(0.92))
                            Text("Información")
                                .font(ImprovingFont.cardTitle(16))
                                .foregroundColor(.white.opacity(0.92))
                        }

                        Text(headerTitle)
                            .font(ImprovingFont.displayLarge(27))
                            .foregroundColor(.white)

                        Text(headerSubtitle)
                            .font(ImprovingFont.body(14))
                            .foregroundColor(.white.opacity(0.84))
                            .fixedSize(horizontal: false, vertical: true)

                        // 4-Metric Pill Selector: [ Recuperación ] [ Sueño ] [ VFC ] [ Estrés ]
                        HStack(spacing: 6) {
                            ForEach(JournalImpactTarget.allCases) { tab in
                                let active = target == tab
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        target = tab
                                    }
                                } label: {
                                    Text(tab.rawValue)
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.bold)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                        .foregroundColor(active ? .white : Color.white.opacity(0.74))
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 10)
                                        .background(Capsule().fill(active ? Color.white.opacity(0.24) : Color.black.opacity(0.24)))
                                }
                            }
                        }
                        .padding(.top, 8)

                        // Long-Term Window Selector: [ 30 días ] [ 6 meses ] [ Todo ]
                        HStack(spacing: 6) {
                            ForEach(JournalTrendWindow.allCases) { win in
                                let sel = trendWindow == win
                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        trendWindow = win
                                    }
                                } label: {
                                    Text(win.label)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(sel ? .white : Color.white.opacity(0.70))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(sel ? BevelColors.indigoEnd.opacity(0.85) : Color.black.opacity(0.22)))
                                }
                            }
                            Spacer()
                        }
                        .padding(.top, 2)
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)
                }

                let hasUserFilledForm = store.totalManualDiarioDaysLogged > 0
                let manualSpan = store.manualDiarioSpanDays
                let daysLogged = store.totalManualDiarioDaysLogged

                LazyVStack(alignment: .leading, spacing: 14) {
                    if !hasUserFilledForm {
                        // Strict zero-metric empty state when user hasn't filled out the Diario form yet!
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack(spacing: 10) {
                                    Image(systemName: "checklist")
                                        .font(.system(size: 18, weight: .semibold))
                                        .foregroundColor(BevelColors.skyBlue)
                                        .frame(width: 40, height: 40)
                                        .background(Circle().fill(BevelColors.skySoftBg))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Sin hábitos registrados todavía")
                                            .font(ImprovingFont.cardTitle(15.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("0 / 30 días de seguimiento real")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                }
                                Text("No aparece ninguna métrica calculada porque todavía no has rellenado el formulario de tu Diario. Marca ✓ en verde o ✕ en rojo en tus hábitos cada día; al completar 30 días reales calcularemos el impacto exacto de cada hábito sobre tu \(target.rawValue.lowercased()).")
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(16)
                        }
                        .padding(.top, 6)
                    } else if highItems.isEmpty && lowItems.isEmpty {
                        // User has started logging but hasn't reached the 30-day threshold yet!
                        let progressDays = min(max(manualSpan, daysLogged), ImprovingStore.diarioRequiredTrackingDays)
                        let frac = Double(progressDays) / Double(ImprovingStore.diarioRequiredTrackingDays)
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text("Recopilando tus datos reales")
                                        .font(ImprovingFont.cardTitle(15.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    Text("\(progressDays)/30 días")
                                        .font(ImprovingFont.cardTitle(13.5))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.skyBlue)
                                }
                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(BevelColors.chartTrackSubtle).frame(height: 8)
                                        Capsule().fill(BevelColors.skyBlue).frame(width: max(8, geo.size.width * CGFloat(frac)), height: 8)
                                    }
                                }
                                .frame(height: 8)
                                Text("Llevas \(daysLogged) día(s) registrado(s). Para evitar correlaciones falsas, los porcentajes de impacto se desbloquean al cumplir 30 días de seguimiento real con positivos (✓) y negativos (✕).")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(16)
                        }
                        .padding(.top, 6)
                    }

                    // 1. High Reliability Section (when >=30d tracked AND >=5 ✓ and >=5 ✕)
                    if !highItems.isEmpty {
                        impactAxisHeader
                        ForEach(highItems) { item in
                            impactBarCard(item: item, isHighReliability: true)
                        }
                    }

                    // 2. Fiabilidad baja Section (when >=30d tracked AND >=1 ✓ and >=1 ✕, but < 5 on either side)
                    if !lowItems.isEmpty {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Fiabilidad baja")
                                .font(ImprovingFont.sectionTitle(18))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Sigue registrando datos para mejorar la puntuación de fiabilidad.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        .padding(.top, highItems.isEmpty ? 6 : 16)

                        impactAxisHeader
                        ForEach(lowItems) { item in
                            impactBarCard(item: item, isHighReliability: false)
                        }
                    }

                    // 3. Etiquetas bloqueadas Section
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Etiquetas bloqueadas")
                            .font(ImprovingFont.sectionTitle(18))
                            .foregroundColor(BevelColors.textPrimary)
                        Text("Completa al menos 30 días de seguimiento en tu Diario y registra positivos (✓) y negativos (✕) para desbloquear cada etiqueta con datos reales.")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(BevelColors.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.top, 16)

                    if lockedItems.isEmpty {
                        BevelCard(cornerRadius: 16) {
                            HStack(spacing: 10) {
                                Image(systemName: "checkmark.seal.fill").foregroundColor(BevelColors.greenPrimary)
                                Text("Todas tus etiquetas ya cuentan con suficiente historial para calcular su impacto.")
                                    .font(ImprovingFont.caption(13))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            .padding(14)
                        }
                    } else {
                        ForEach(lockedItems) { item in
                            BevelCard(cornerRadius: 16) {
                                HStack(spacing: 12) {
                                    Text(item.emoji).font(.system(size: 18))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(ImprovingFont.cardTitle(14))
                                            .foregroundColor(BevelColors.textPrimary)
                                            .lineLimit(1)
                                        let progressText = item.daysRemainingFor30d > 0
                                            ? "Faltan \(item.daysRemainingFor30d) d (regla 30 d)  ·  ✓ \(item.yesCount)  ·  ✕ \(item.noCount)"
                                            : "✓ \(item.yesCount)/5 positivos  ·  ✕ \(item.noCount)/5 negativos"
                                        Text(progressText)
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "lock.fill")
                                        .font(.system(size: 13))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                                .padding(.horizontal, 14)
                                .padding(.vertical, 12)
                            }
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 150)
            }
        }
        .background(BevelColors.canvas)
    }

    private var impactAxisHeader: some View {
        HStack {
            Text("Negativo")
                .font(ImprovingFont.caption(12))
                .fontWeight(.semibold)
                .foregroundColor(Color(hex: 0xE67E5A))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x3F261F)))
            Spacer()
            Text("Impacto (\(target.unitSuffix.trimmingCharacters(in: .whitespaces))) · \(trendWindow.label)")
                .font(ImprovingFont.caption(12))
                .foregroundColor(BevelColors.textSecondary)
            Spacer()
            Text("Positivo")
                .font(ImprovingFont.caption(12))
                .fontWeight(.semibold)
                .foregroundColor(Color(hex: 0x6EA4FF))
                .padding(.horizontal, 12)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(hex: 0x1F2D46)))
        }
        .padding(.vertical, 4)
    }

    private func impactBarCard(item: JournalHabitImpactItem, isHighReliability: Bool) -> some View {
        let pct = item.impactPct
        let isPositive = item.isBeneficialImpact && pct != 0
        let signText = pct == 0 ? "0\(item.unitSuffix)" : item.formattedImpactText
        let barColor: Color = {
            if !isHighReliability { return Color(hex: 0x6B7080) }
            return isPositive ? Color(hex: 0x6095FF) : Color(hex: 0xE67E5A)
        }()
        let textColor: Color = {
            if !isHighReliability { return BevelColors.textMuted }
            return isPositive ? Color(hex: 0x6095FF) : Color(hex: 0xE67E5A)
        }()
        // Scale: ±15 units fills full half-bar
        let frac = min(max(Double(abs(pct)) / 15.0, pct == 0 ? 0.0 : 0.08), 1.0)

        return BevelCard(cornerRadius: 18) {
            VStack(spacing: 11) {
                HStack(spacing: 10) {
                    Text(item.emoji).font(.system(size: 18))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title)
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(BevelColors.textPrimary)
                            .lineLimit(1)
                        Text("✓ \(item.yesCount) días · ✕ \(item.noCount) días · \(item.statisticalBadge ?? (isHighReliability ? "Alta confianza (D → D+1)" : "Preliminar"))")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(item.isStatisticallySignificant ? BevelColors.greenPrimary : BevelColors.textMuted)
                    }
                    Spacer()
                    Text(signText)
                        .font(ImprovingFont.metricTile(18))
                        .monospacedDigit()
                        .foregroundColor(textColor)
                }

                // Centered Bidirectional Impact Bar (Literal match to Screenshots 1 & 2!)
                GeometryReader { geo in
                    let midX = geo.size.width / 2
                    let halfW = max(midX - 12, 10)
                    let fillW = halfW * CGFloat(frac)

                    ZStack {
                        // Left track
                        Capsule()
                            .fill(Color.white.opacity(0.06))
                            .frame(width: halfW, height: 6)
                            .position(x: midX - 10 - halfW / 2, y: geo.size.height / 2)

                        // Right track
                        Capsule()
                            .fill(Color.white.opacity(0.06))
                            .frame(width: halfW, height: 6)
                            .position(x: midX + 10 + halfW / 2, y: geo.size.height / 2)

                        // Filled half-bar
                        if fillW > 2 {
                            if isPositive {
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: fillW, height: 6)
                                    .position(x: midX + 10 + fillW / 2, y: geo.size.height / 2)
                            } else {
                                Capsule()
                                    .fill(barColor)
                                    .frame(width: fillW, height: 6)
                                    .position(x: midX - 10 - fillW / 2, y: geo.size.height / 2)
                            }
                        }

                        // Glowing center dot
                        Circle()
                            .fill(barColor.opacity(0.24))
                            .frame(width: 18, height: 18)
                            .position(x: midX, y: geo.size.height / 2)
                        Circle()
                            .fill(barColor)
                            .frame(width: 9, height: 9)
                            .position(x: midX, y: geo.size.height / 2)
                    }
                }
                .frame(height: 18)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
    }
}

// MARK: - Registro Diario Sectioned Catalog Picker (15 Sections, Search, AUTO Badges, Custom Habits & Reminder)

private struct JournalCustomizeSheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var searchText: String = ""
    @State private var filterAutoOnly: Bool = false
    @State private var expandedSections: Set<String> = ["selected", JournalSectionKind.howYouFeel.rawValue, JournalSectionKind.popular.rawValue]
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
                            .font(ImprovingFont.body(15))
                            .fontWeight(active ? .semibold : .regular)
                            .foregroundColor(BevelColors.textPrimary)
                            .multilineTextAlignment(.leading)
                        if item.supportsAutoTrack {
                            Text("AUTO")
                                .font(ImprovingFont.microLabel(8.5))
                                .foregroundColor(BevelColors.skyBlue)
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 2)
                                .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                    }
                    if showSectionSub {
                        Text(item.autoTrackHint ?? item.section.rawValue)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                            .lineLimit(1)
                    } else if let hint = item.autoTrackHint {
                        Text(hint)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 8)
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(active ? (BevelColors.isDarkMode ? Color.white : BevelColors.textPrimary) : Color.clear)
                        .frame(width: 24, height: 24)
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(active ? Color.clear : BevelColors.textMuted.opacity(0.45), lineWidth: 1.5)
                        .frame(width: 24, height: 24)
                    if active {
                        Image(systemName: "checkmark")
                            .font(.system(size: 12.5, weight: .bold))
                            .foregroundColor(BevelColors.isDarkMode ? Color.black : Color.white)
                    }
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        let activeItems = store.activeJournalCatalogItems
        let totalSelected = activeItems.count + store.customJournalHabits.filter { !store.isHabitHidden($0.id) }.count
        let cleanQuery = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        let basePool: [JournalCatalogItem] = filterAutoOnly ? JournalCatalog.autoTrackableItems : JournalCatalog.allItems
        let searchMatches: [JournalCatalogItem] = cleanQuery.isEmpty ? [] : basePool.filter { item in
            let t = "\(item.title) \(item.section.rawValue) \(item.autoTrackHint ?? "")".folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            return t.contains(cleanQuery)
        }
        let autoTotalCount = JournalCatalog.autoTrackableItems.count
        let autoActiveCount = JournalCatalog.autoTrackableItems.filter { store.isJournalCatalogItemActive($0) }.count

        NavigationStack {
            ZStack(alignment: .bottom) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        // Header Title + Subtitle (faithful to Registro diario UX)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("¿Qué quieres registrar?")
                                .font(ImprovingFont.displayLarge(25))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Elige lo que haces algunos días y otros no. Los marcados con AUTO se registran solos salvo que lo cambies tú o la IA.")
                                .font(ImprovingFont.body(13))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        // Live Search Bar
                        HStack(spacing: 9) {
                            Image(systemName: "magnifyingglass")
                                .font(.system(size: 14.5, weight: .medium))
                                .foregroundColor(BevelColors.textMuted)
                            TextField("Buscar entre \(JournalCatalog.allItems.count) opciones", text: $searchText)
                                .font(ImprovingFont.body(14.5))
                                .foregroundColor(BevelColors.textPrimary)
                            if !searchText.isEmpty {
                                Button { searchText = "" } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .font(.system(size: 15))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                            }
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(BevelColors.card))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(BevelColors.cardBorder, lineWidth: 0.9))

                        // Quick Filter Pills: [ Todos ] [ Solo AUTO (N) ] + 1-tap Activate All AUTO
                        HStack(spacing: 8) {
                            Button {
                                AppHaptics.selection()
                                withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                    filterAutoOnly = false
                                }
                            } label: {
                                Text("Todos (\(JournalCatalog.allItems.count))")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(!filterAutoOnly ? (BevelColors.isDarkMode ? .black : .white) : BevelColors.textSecondary)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(!filterAutoOnly ? (BevelColors.isDarkMode ? Color.white : BevelColors.textPrimary) : BevelColors.card))
                                    .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.7))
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
                                        .font(.system(size: 10.5, weight: .bold))
                                    Text("Solo AUTO (\(autoTotalCount))")
                                        .font(ImprovingFont.caption(12))
                                        .fontWeight(.semibold)
                                }
                                .foregroundColor(filterAutoOnly ? .white : BevelColors.skyBlue)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(Capsule().fill(filterAutoOnly ? BevelColors.skyBlue : BevelColors.skySoftBg))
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
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(allAutoOn ? BevelColors.textSecondary : BevelColors.greenPrimary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(allAutoOn ? BevelColors.cardSubtle : BevelColors.greenSoftBg))
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if !cleanQuery.isEmpty {
                            // Live Filtered Results
                            if searchMatches.isEmpty {
                                BevelCard(cornerRadius: 18) {
                                    VStack(spacing: 6) {
                                        Text("No hay coincidencias para «\(searchText)»")
                                            .font(ImprovingFont.cardTitle(14.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("Puedes añadirlo como hábito personalizado más abajo.")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(18)
                                }
                            } else {
                                BevelCard(cornerRadius: 18) {
                                    VStack(spacing: 0) {
                                        ForEach(Array(searchMatches.enumerated()), id: \.element.id) { idx, item in
                                            catalogCheckboxRow(item, showSectionSub: true)
                                            if idx < searchMatches.count - 1 {
                                                Divider().background(BevelColors.divider).padding(.horizontal, 15)
                                            }
                                        }
                                    }
                                }
                            }
                        } else {
                            // 1. Seleccionados Collapsible Card
                            let selExpanded = expandedSections.contains("selected")
                            BevelCard(cornerRadius: 18) {
                                VStack(spacing: 0) {
                                    Button { toggleSection("selected") } label: {
                                        HStack(spacing: 10) {
                                            Image(systemName: "checkmark.circle")
                                                .font(.system(size: 16, weight: .semibold))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text("Seleccionados")
                                                .font(ImprovingFont.cardTitle(15.5))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Spacer()
                                            Text("\(activeItems.count)")
                                                .font(ImprovingFont.caption(12))
                                                .fontWeight(.bold)
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.isDarkMode ? .black : .white)
                                                .padding(.horizontal, 10)
                                                .padding(.vertical, 3.5)
                                                .background(Capsule().fill(BevelColors.isDarkMode ? Color.white : BevelColors.textPrimary))
                                            Image(systemName: selExpanded ? "chevron.up" : "chevron.down")
                                                .font(.system(size: 12, weight: .semibold))
                                                .foregroundColor(BevelColors.textMuted)
                                        }
                                        .padding(.horizontal, 15)
                                        .padding(.vertical, 14)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)

                                    if selExpanded {
                                        if activeItems.isEmpty {
                                            Divider().background(BevelColors.divider).padding(.horizontal, 15)
                                            Text("Ningún hábito seleccionado todavía.")
                                                .font(ImprovingFont.caption(12.5))
                                                .foregroundColor(BevelColors.textMuted)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(15)
                                        } else {
                                            ForEach(activeItems) { item in
                                                Divider().background(BevelColors.divider).padding(.horizontal, 15)
                                                catalogCheckboxRow(item)
                                            }
                                        }
                                    }
                                }
                            }

                            // 2. All 15 Collapsible Catalog Sections (Cómo te sientes, Populares, Suplementos, Alimentación, Bebidas, ...)
                            ForEach(JournalSectionKind.allCases) { sec in
                                let rawSecItems = JournalCatalog.items(in: sec)
                                let secItems = filterAutoOnly ? rawSecItems.filter(\.supportsAutoTrack) : rawSecItems
                                if !secItems.isEmpty {
                                    let isOpen = filterAutoOnly || expandedSections.contains(sec.rawValue)
                                    let selectedInSec = secItems.filter { store.isJournalCatalogItemActive($0) }.count

                                    BevelCard(cornerRadius: 18) {
                                        VStack(spacing: 0) {
                                            Button { toggleSection(sec.rawValue) } label: {
                                                HStack(spacing: 10) {
                                                    Image(systemName: sec.systemIcon)
                                                        .font(.system(size: 15.5, weight: .semibold))
                                                        .foregroundColor(BevelColors.textSecondary)
                                                        .frame(width: 22)
                                                    Text(sec.rawValue)
                                                        .font(ImprovingFont.cardTitle(15.5))
                                                        .foregroundColor(BevelColors.textPrimary)
                                                    Spacer()
                                                    if selectedInSec > 0 {
                                                        Text("\(selectedInSec)")
                                                            .font(ImprovingFont.caption(12))
                                                            .fontWeight(.bold)
                                                            .monospacedDigit()
                                                            .foregroundColor(BevelColors.isDarkMode ? .black : .white)
                                                            .padding(.horizontal, 10)
                                                            .padding(.vertical, 3.5)
                                                            .background(Capsule().fill(BevelColors.isDarkMode ? Color.white : BevelColors.textPrimary))
                                                    } else {
                                                        Text("\(secItems.count)")
                                                            .font(ImprovingFont.caption(11.5))
                                                            .monospacedDigit()
                                                            .foregroundColor(BevelColors.textMuted)
                                                    }
                                                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                                        .font(.system(size: 12, weight: .semibold))
                                                        .foregroundColor(BevelColors.textMuted)
                                                }
                                                .padding(.horizontal, 15)
                                                .padding(.vertical, 14)
                                                .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)

                                            if isOpen {
                                                ForEach(secItems) { item in
                                                    Divider().background(BevelColors.divider).padding(.horizontal, 15)
                                                    catalogCheckboxRow(item)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }

                        // 3. Nightly Reminder + Custom Habits Creator (Collapsible footer section)
                        BevelCard(cornerRadius: 18) {
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    AppHaptics.selection()
                                    withAnimation(.spring(response: 0.25, dampingFraction: 0.86)) {
                                        showSettingsAndCustom.toggle()
                                    }
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: "plus.circle")
                                            .font(.system(size: 15.5, weight: .semibold))
                                            .foregroundColor(BevelColors.greenPrimary)
                                            .frame(width: 22)
                                        Text("Hábitos propios y recordatorio")
                                            .font(ImprovingFont.cardTitle(15))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Spacer()
                                        Image(systemName: showSettingsAndCustom ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundColor(BevelColors.textMuted)
                                    }
                                    .padding(.horizontal, 15)
                                    .padding(.vertical, 14)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                if showSettingsAndCustom {
                                    Divider().background(BevelColors.divider).padding(.horizontal, 15)
                                    VStack(alignment: .leading, spacing: 12) {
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
                                                    .font(ImprovingFont.cardTitle(14))
                                                    .foregroundColor(BevelColors.textPrimary)
                                                Text("Solo te avisa si aún no has rellenado el día")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .foregroundColor(BevelColors.textSecondary)
                                            }
                                        }

                                        if store.notificationSettings.journalReminderEnabled {
                                            HStack {
                                                Text("Hora del aviso")
                                                    .font(ImprovingFont.body(13))
                                                    .foregroundColor(BevelColors.textSecondary)
                                                Spacer()
                                                DatePicker("", selection: reminderTimeBinding, displayedComponents: .hourAndMinute)
                                                    .labelsHidden()
                                            }
                                        }

                                        Divider().background(BevelColors.divider)

                                        Text("CREAR HÁBITO PERSONALIZADO")
                                            .font(ImprovingFont.microLabel(10.5))
                                            .foregroundColor(BevelColors.greenPrimary)

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            HStack(spacing: 8) {
                                                ForEach(suggestedEmojis, id: \.self) { em in
                                                    Button { newEmoji = em } label: {
                                                        Text(em)
                                                            .font(.system(size: 17))
                                                            .frame(width: 34, height: 34)
                                                            .background(Circle().fill(newEmoji == em ? BevelColors.greenSoftBg : BevelColors.cardSubtle))
                                                            .overlay(Circle().strokeBorder(newEmoji == em ? BevelColors.greenPrimary : .clear, lineWidth: 1.3))
                                                    }
                                                }
                                            }
                                        }

                                        HStack(spacing: 8) {
                                            TextField("✨", text: $newEmoji)
                                                .font(.system(size: 17))
                                                .multilineTextAlignment(.center)
                                                .frame(width: 42)
                                                .padding(.vertical, 8)
                                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                            TextField("Nombre del hábito propio…", text: $newTitle)
                                                .font(ImprovingFont.body(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                                .padding(9)
                                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                        }

                                        HStack {
                                            Spacer()
                                            Button {
                                                let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                                                guard !trimmed.isEmpty else { return }
                                                store.addCustomJournalHabit(emoji: newEmoji, title: trimmed, isNightHabit: isNightSection)
                                                newTitle = ""
                                            } label: {
                                                Text("Añadir al Diario")
                                                    .font(ImprovingFont.caption(12.5))
                                                    .fontWeight(.bold)
                                                    .foregroundColor(.white)
                                                    .padding(.horizontal, 14)
                                                    .padding(.vertical, 9)
                                                    .background(Capsule().fill(BevelColors.emeraldEnd))
                                            }
                                        }

                                        if !store.customJournalHabits.isEmpty {
                                            Divider().background(BevelColors.divider)
                                            ForEach(store.customJournalHabits) { custom in
                                                HStack(spacing: 10) {
                                                    Text(custom.emoji).font(.system(size: 17))
                                                    Text(custom.title)
                                                        .font(ImprovingFont.body(14))
                                                        .foregroundColor(BevelColors.textPrimary)
                                                    Spacer()
                                                    Button {
                                                        pendingDeleteCustomHabit = custom
                                                    } label: {
                                                        Image(systemName: "trash")
                                                            .font(.system(size: 13, weight: .semibold))
                                                            .foregroundColor(BevelColors.coralHigh)
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    .padding(15)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 100)
                }
                .scrollDismissesKeyboard(.interactively)

                // Sticky bottom confirmation pill matching the screenshot
                Button {
                    AppHaptics.success()
                    onClose()
                } label: {
                    Text("Continuar con \(totalSelected)")
                        .font(ImprovingFont.cardTitle(16))
                        .fontWeight(.bold)
                        .foregroundColor(BevelColors.isDarkMode ? .black : .white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                        .background(Capsule().fill(BevelColors.isDarkMode ? Color.white : BevelColors.textPrimary))
                        .shadow(color: .black.opacity(0.28), radius: 12, y: 4)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.bottom, 12)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Registro diario")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { onClose() } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }
            }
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
    }
}

// MARK: - Optional Event Time Picker Sheet for Diario Habits

private struct JournalHabitTimePickerSheet: View {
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
        VStack(spacing: 14) {
            Capsule()
                .fill(BevelColors.trackGroove)
                .frame(width: 40, height: 4)
                .padding(.top, 10)

            HStack(spacing: 10) {
                Text(emoji).font(.system(size: 22))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(ImprovingFont.sectionTitle(16.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                    Text("Hora del evento (opcional)")
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(BevelColors.textSecondary)
                }
                Spacer()
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(BevelColors.textSecondary)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(BevelColors.card))
                }
            }

            Toggle("Registrar hora del evento", isOn: $includeTime)
                .font(ImprovingFont.cardTitle(14))
                .foregroundColor(BevelColors.textPrimary)
                .tint(BevelColors.bioTeal)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.card))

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
                    .foregroundColor(BevelColors.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 6)
            }

            HStack(spacing: 10) {
                if initialTimeLabel != nil {
                    Button {
                        UISelectionFeedbackGenerator().selectionChanged()
                        onSave(nil)
                    } label: {
                        Text("Quitar hora")
                            .font(ImprovingFont.cardTitle(13.5))
                            .foregroundColor(BevelColors.coralHigh)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.coralHigh.opacity(0.14)))
                    }
                }

                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    onSave(includeTime ? formattedHHmm(pickedDate) : nil)
                } label: {
                    Text(includeTime ? "Guardar \(formattedHHmm(pickedDate))" : "Guardar sin hora")
                        .font(ImprovingFont.cardTitle(14))
                        .foregroundColor(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.indigoEnd))
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.bottom, 18)
        .background(BevelColors.sheetHeaderBg.ignoresSafeArea())
        .presentationDetents([.height(includeTime ? 385 : 240)])
    }

    private func quickTimeChip(_ label: String, action: @escaping () -> Void) -> some View {
        Button {
            UISelectionFeedbackGenerator().selectionChanged()
            action()
        } label: {
            Text(label)
                .font(ImprovingFont.caption(12))
                .fontWeight(.semibold)
                .foregroundColor(BevelColors.textPrimary)
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(Capsule().fill(BevelColors.card))
                .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
        }
    }
}

// MARK: - Caffeine 5h Half-Life Curve, Meal-to-Bedtime Window & Auto-Sync Card (Apartado 1.2)

struct CaffeineHalfLifeAndAutoSyncCard: View {
    var store: ImprovingStore

    var body: some View {
        let timing = store.caffeineAndMealTimingToday
        let caffColor: Color = timing.caffeineClearForSleep ? BevelColors.greenPrimary : BevelColors.amberStart

        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 8) {
                    Image(systemName: "cup.and.saucer.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(caffColor)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(caffColor.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text("CURVA DE CAFEÍNA (T½ 5H) Y VENTANA CENA → SUEÑO")
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(BevelColors.textMuted)
                        Text(timing.statusSummary)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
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
                            .foregroundColor(BevelColors.skyBlue)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(BevelColors.skySoftBg))
                        }
                    }
                }

                HStack(spacing: 12) {
                    Label("Ingerida: \(Int(timing.totalCaffeineTodayMg)) mg", systemImage: "bolt.fill")
                    Label("Al dormir: ~\(Int(timing.estimatedCaffeineAtBedtimeMg)) mg", systemImage: "moon.zzz.fill")
                        .foregroundColor(caffColor)
                    if let gap = timing.hoursFromLastMealToBedtime {
                        Label("Digestión: \(String(format: "%.1f", locale: Locale(identifier: "es_ES"), gap)) h", systemImage: "fork.knife")
                            .foregroundColor(gap >= 2.8 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                    }
                }
                .font(ImprovingFont.caption(11.5))
                .monospacedDigit()
                .foregroundColor(BevelColors.textSecondary)
            }
            .padding(13)
        }
    }
}

/// Isolated header + scrollable day carousel for `DiarioScreen`.
/// Owning `@State carouselVisibleOffset` here ensures swiping across days NEVER re-evaluates the habit list!
private struct DiarioDayHeaderStrip: View {
    var store: ImprovingStore
    let earliestPastDays: Int
    let requiredCompletionCount: Int
    let onOpenInsights: () -> Void
    let onShowCustomize: () -> Void

    @State private var carouselVisibleOffset: Int? = nil
    @State private var scrollToTodayTrigger: Int = 0

    var body: some View {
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
            HStack {
                CalendarAnchorButton(store: store) {
                    Image(systemName: "calendar")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(BevelColors.textPrimary)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(BevelColors.glassChromeFill))
                        .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                }

                Spacer()

                HStack(spacing: 8) {
                    Button(action: onOpenInsights) {
                        HStack(spacing: 6) {
                            Image(systemName: store.isAIEnabled ? "sparkles" : "chart.xyaxis.line")
                                .font(.system(size: 13))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("Información")
                                .font(ImprovingFont.cardTitle(13.5))
                                .foregroundColor(BevelColors.textPrimary)
                        }
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .background(Capsule().fill(BevelColors.glassChromeFill))
                        .overlay(Capsule().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                    }

                    Button(action: onShowCustomize) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 38, height: 38)
                            .background(Circle().fill(BevelColors.glassChromeFill))
                            .overlay(Circle().strokeBorder(BevelColors.glassChromeBorder, lineWidth: 0.8))
                    }
                }
            }
            .padding(.horizontal, 16)

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Diario")
                        .font(ImprovingFont.displayLarge(28))
                        .foregroundColor(BevelColors.textPrimary)
                    Text(headerMonthLabel)
                        .font(ImprovingFont.body(14))
                        .foregroundColor(BevelColors.textSecondary)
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
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.skyBlue)
                                .padding(.horizontal, 11)
                                .frame(height: 34)
                                .background(Capsule().fill(BevelColors.skySoftBg))
                                .overlay(Capsule().strokeBorder(BevelColors.skyBlue.opacity(0.32), lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }
                    Button {
                        AppHaptics.selection()
                        store.shiftDay(1)
                    } label: {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(BevelColors.card))
                            .contentShape(Circle())
                    }
                    Button {
                        if store.dayOffset > 0 {
                            AppHaptics.selection()
                            store.shiftDay(-1)
                        }
                    } label: {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundColor(store.dayOffset > 0 ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(BevelColors.card.opacity(store.dayOffset > 0 ? 1 : 0.45)))
                            .contentShape(Circle())
                    }
                    .disabled(store.dayOffset == 0)
                }
            }
            .padding(.horizontal, 16)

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
                let progressFrac = min(Double(manualDone) / Double(max(requiredCompletionCount, 1)), 1.0)

                Button {
                    if !isFuture {
                        AppHaptics.selection()
                        store.selectDayOffset(pastOffset)
                    }
                } label: {
                    VStack(spacing: 6) {
                        Text(dayName)
                            .font(ImprovingFont.caption(monthTag != nil ? 10.5 : 11.5))
                            .fontWeight(monthTag != nil ? .bold : .medium)
                            .foregroundColor(monthTag != nil ? BevelColors.skyBlue : BevelColors.textMuted)
                            .lineLimit(1)
                        Text("\(dayNum)")
                            .font(ImprovingFont.cardTitle(14))
                            .foregroundColor(isSelected ? BevelColors.textPrimary : (offset == 0 ? BevelColors.skyBlue : (isFuture ? BevelColors.textMuted : BevelColors.textPrimary)))

                        ZStack {
                            if isFuture {
                                Circle()
                                    .strokeBorder(BevelColors.trackGroove, lineWidth: 1.2)
                                    .frame(width: 24, height: 24)
                            } else if isCompleted {
                                Circle()
                                    .fill(isSelected ? BevelColors.greenPrimary : Color(hex: 0xBA923A))
                                    .frame(width: 24, height: 24)
                                Image(systemName: "checkmark")
                                    .font(.system(size: 11, weight: .bold))
                                    .foregroundColor(.white)
                            } else if manualDone > 0 {
                                Circle()
                                    .stroke(BevelColors.trackGroove, lineWidth: 2.0)
                                    .frame(width: 24, height: 24)
                                Circle()
                                    .trim(from: 0, to: CGFloat(progressFrac))
                                    .stroke(isSelected ? BevelColors.greenPrimary : BevelColors.amberStart, style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                    .rotationEffect(.degrees(-90))
                                    .frame(width: 24, height: 24)
                                Text("\(manualDone)")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textSecondary)
                            } else {
                                Circle()
                                    .strokeBorder(isSelected ? BevelColors.greenPrimary : BevelColors.trackGroove, lineWidth: 1.5)
                                    .frame(width: 24, height: 24)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .background(
                        Capsule(style: .continuous)
                            .fill(isSelected ? BevelColors.card : .clear)
                    )
                    .opacity(isFuture ? 0.42 : 1.0)
                }
                .buttonStyle(.plain)
                .disabled(isFuture)
            }
        }
        .padding(.top, 6)
        .padding(.bottom, 10)
        .background(BevelColors.sheetHeaderBg)
    }
}

/// Isolated daily note editor card for `DiarioScreen`.
/// Owning `@State noteDraft` & `@FocusState isNoteFocused` here keeps typing locked at 120 FPS (zero full-screen re-renders per keystroke!).
private struct DiarioDailyNoteCard: View {
    var store: ImprovingStore

    @State private var noteDraft: String = ""
    @State private var noteSavedFeedback: Bool = false
    @FocusState private var isNoteFocused: Bool

    var body: some View {
        BevelCard(cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 7) {
                    Text("📝").font(.system(size: 15))
                    Text("Nota del día")
                        .font(ImprovingFont.cardTitle(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                    if store.isAIEnabled {
                        Text("Coach IA")
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.greenPrimary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(BevelColors.greenSoftBg))
                    }
                    Spacer()
                    if noteSavedFeedback {
                        Text("✓ Guardada")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.greenPrimary)
                    } else if noteDraft.trimmingCharacters(in: .whitespacesAndNewlines) != store.journalNote() {
                        Button("Guardar") {
                            isNoteFocused = false
                            store.setJournalNote(noteDraft)
                            noteSavedFeedback = true
                        }
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.bold)
                        .foregroundColor(BevelColors.skyBlue)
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
                .foregroundColor(BevelColors.textPrimary)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                .onSubmit {
                    store.setJournalNote(noteDraft)
                    noteSavedFeedback = true
                }
            }
            .padding(13)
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
