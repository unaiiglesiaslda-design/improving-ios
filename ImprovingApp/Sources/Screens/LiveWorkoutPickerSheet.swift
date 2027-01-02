import SwiftUI

/// Clean WHOOP-inspired activity launcher covering all ~87 Apple HealthKit workout types
/// with instant search, recents, categories, contextual GPS/Pool options, and automatic Apple Watch launch.
struct LiveWorkoutPickerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onStartActivity: (AppleWorkoutActivityDefinition, Bool, Double, LiveWorkoutSensorMode) -> Void
    let onOpenExerciseLoggerStandalone: () -> Void
    let onClose: () -> Void

    @State private var searchText: String = ""
    @State private var selectedActivity: AppleWorkoutActivityDefinition = AppleWorkoutActivityCatalog.defaultStrength
    @State private var gpsEnabled: Bool = false
    @State private var poolLengthMeters: Double = 25.0
    @State private var selectedSensorMode: LiveWorkoutSensorMode = .iphoneOnly
    @State private var expandedCategories: Set<WorkoutActivityCategory> = []

    private var live: LiveWorkoutCoordinator { store.liveWorkout }

    var body: some View {
        let _ = colorScheme
        let dark = (colorScheme == .dark)
        let isSearching = !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let searchResults = isSearching ? AppleWorkoutActivityCatalog.search(searchText) : []

        VStack(spacing: 0) {
            topHeader(dark: dark)
            searchBar

            ScrollView(showsIndicators: false) {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if isSearching {
                        searchResultsSection(results: searchResults)
                    } else {
                        recentsSection
                        popularGridSection
                        allCategoriesSection
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }

            bottomLaunchDock(dark: dark)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .onAppear {
            poolLengthMeters = live.poolLengthMeters
            let watchReady = WatchConnectivityBridge.shared.canDeliverToWatch
            let watchRecentlyWorn = store.lastWatchWornSignalEpoch.map { Date().timeIntervalSince1970 - $0 < 20 * 60 } ?? false
            let whoopWorn = store.whoopConnected && (store.whoopSkinContactDetected != false)
            let helioWorn = store.helioConnected && !store.helioTelemetry.skinContactLost
            selectedSensorMode = LiveWorkoutCoordinator.recommendedSensorMode(
                watchReady: watchReady,
                whoopConnected: store.whoopConnected,
                helioConnected: store.helioConnected,
                fusionMode: store.dualSensorFusionMode,
                whoopActivelyWorn: whoopWorn,
                helioActivelyWorn: helioWorn,
                watchRecentlyWorn: watchRecentlyWorn
            )
            if let firstRecent = live.recentActivityIds.first,
               let def = AppleWorkoutActivityCatalog.definition(forId: firstRecent) {
                selectActivity(def)
            } else {
                selectActivity(AppleWorkoutActivityCatalog.defaultStrength)
            }
        }
    }

    // MARK: - Top Header & Search

    private func topHeader(dark: Bool) -> some View {
        HStack(spacing: 10) {
            Button(action: onClose) {
                Text("Cerrar")
                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Capsule().fill(AiRedesignPalette.card))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)

            Spacer()

            Text("Iniciar actividad")
                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)

            Spacer()

            Button {
                AppHaptics.selection()
                onOpenExerciseLoggerStandalone()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 11, weight: .bold))
                    Text("Ejercicios")
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                }
                .foregroundColor(dark ? DetailSemanticColors.strainWarm : AiRedesignPalette.primaryAccent)
                .padding(.horizontal, 11)
                .padding(.vertical, 8)
                .background(Capsule().fill(AiRedesignPalette.card))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 10)
    }

    private var searchBar: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(AiRedesignPalette.textMuted)
            TextField("Buscar fútbol, natación, bici, fuerza…", text: $searchText)
                .font(.system(size: 14.5, weight: .medium, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .autocorrectionDisabled()
            if !searchText.isEmpty {
                Button {
                    searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 13)
        .padding(.vertical, 10.5)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.card))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.7))
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }

    // MARK: - Sections

    @ViewBuilder
    private var recentsSection: some View {
        let recents = live.recentActivityIds.compactMap { AppleWorkoutActivityCatalog.definition(forId: $0) }
        if !recents.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("RECIENTES")
                    .font(ImprovingFont.microLabel(10.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .padding(.horizontal, 2)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(recents) { act in
                            let isSel = (act.id == selectedActivity.id)
                            Button {
                                AppHaptics.selection()
                                selectActivity(act)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: act.sfSymbol)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundColor(isSel ? .white : accentFor(act))
                                    Text(act.shortWatchName)
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(isSel ? .white : AiRedesignPalette.textPrimary)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8.5)
                                .background(
                                    Capsule().fill(isSel ? accentFor(act) : AiRedesignPalette.card)
                                )
                                .overlay(
                                    Capsule().strokeBorder(isSel ? accentFor(act) : AiRedesignPalette.cardBorder, lineWidth: 0.8)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var popularGridSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("POPULARES")
                .font(ImprovingFont.microLabel(10.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .padding(.horizontal, 2)

            let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
            LazyVGrid(columns: cols, spacing: 10) {
                ForEach(AppleWorkoutActivityCatalog.popular) { act in
                    popularActivityCard(act)
                }
            }
        }
    }

    private func popularActivityCard(_ act: AppleWorkoutActivityDefinition) -> some View {
        let isSel = (act.id == selectedActivity.id)
        let tint = accentFor(act)
        return Button {
            AppHaptics.selection()
            selectActivity(act)
        } label: {
            AiGlassInsetTile(cornerRadius: 17) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        ZStack {
                            Circle()
                                .fill(tint.opacity(isSel ? 0.28 : 0.14))
                                .frame(width: 34, height: 34)
                            Image(systemName: act.sfSymbol)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundColor(tint)
                        }
                        Spacer()
                        if act.gpsMode == .requiredOutdoor {
                            Text("GPS")
                                .font(.system(size: 9.5, weight: .bold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.recoveryGreen)
                                .padding(.horizontal, 6.5)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(DetailSemanticColors.recoveryGreen.opacity(0.14)))
                        } else if act.isPoolSwim {
                            Text("PISCINA")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.sleepBlue)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(DetailSemanticColors.sleepBlue.opacity(0.14)))
                        } else if act.isStrengthCategory {
                            Text("FUERZA")
                                .font(.system(size: 9, weight: .bold, design: .rounded))
                                .foregroundColor(DetailSemanticColors.strainWarm)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.14)))
                        }
                    }

                    Text(act.name)
                        .font(.system(size: 13.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)

                    Text(activityMicroSummary(act))
                        .font(.system(size: 11, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .lineLimit(1)
                }
                .padding(12)
            }
            .overlay(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .strokeBorder(isSel ? tint : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
    }

    private var allCategoriesSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("TODAS LAS ACTIVIDADES APPLE (\(AppleWorkoutActivityCatalog.all.count))")
                .font(ImprovingFont.microLabel(10.5))
                .foregroundColor(AiRedesignPalette.textSecondary)
                .padding(.horizontal, 2)
                .padding(.top, 4)

            ForEach(WorkoutActivityCategory.allCases) { cat in
                let items = AppleWorkoutActivityCatalog.activities(in: cat)
                let isOpen = expandedCategories.contains(cat)
                AiSurfaceCard(cornerRadius: 18) {
                    VStack(spacing: 0) {
                        Button {
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                if isOpen {
                                    expandedCategories.remove(cat)
                                } else {
                                    expandedCategories.insert(cat)
                                }
                            }
                        } label: {
                            HStack(spacing: 11) {
                                Image(systemName: cat.sfSymbol)
                                    .font(.system(size: 14.5, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                    .frame(width: 24)
                                Text(cat.rawValue)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                Text("\(items.count)")
                                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.textMuted)
                                Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                                    .font(.system(size: 11.5, weight: .bold))
                                    .foregroundColor(AiRedesignPalette.textMuted)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if isOpen {
                            Divider().background(AiRedesignPalette.divider)
                            VStack(spacing: 0) {
                                ForEach(items) { act in
                                    activityListRow(act)
                                    if act.id != items.last?.id {
                                        Divider()
                                            .background(AiRedesignPalette.divider)
                                            .padding(.leading, 46)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func searchResultsSection(results: [AppleWorkoutActivityDefinition]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if results.isEmpty {
                AiSurfaceCard(cornerRadius: 18) {
                    VStack(spacing: 6) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 20))
                            .foregroundColor(AiRedesignPalette.textMuted)
                        Text("Sin resultados para «\(searchText)»")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Prueba con «fútbol», «natación», «bici», «fuerza» o «pádel».")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(20)
                }
            } else {
                AiSurfaceCard(cornerRadius: 18) {
                    VStack(spacing: 0) {
                        ForEach(results) { act in
                            activityListRow(act)
                            if act.id != results.last?.id {
                                Divider()
                                    .background(AiRedesignPalette.divider)
                                    .padding(.leading, 46)
                            }
                        }
                    }
                }
            }
        }
    }

    private func activityListRow(_ act: AppleWorkoutActivityDefinition) -> some View {
        let isSel = (act.id == selectedActivity.id)
        let tint = accentFor(act)
        return Button {
            AppHaptics.selection()
            selectActivity(act)
        } label: {
            HStack(spacing: 11) {
                Image(systemName: act.sfSymbol)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(tint)
                    .frame(width: 26)
                VStack(alignment: .leading, spacing: 2) {
                    Text(act.name)
                        .font(.system(size: 14, weight: isSel ? .bold : .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Text(activityMicroSummary(act))
                        .font(.system(size: 11.5, weight: .medium, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                }
                Spacer()
                if isSel {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundColor(tint)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(isSel ? tint.opacity(0.09) : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Bottom Contextual Config & Start Dock

    private func bottomLaunchDock(dark: Bool) -> some View {
        let watchReady = WatchConnectivityBridge.shared.canDeliverToWatch
        let availableModes = LiveWorkoutCoordinator.availableSensorModes(
            watchReady: watchReady,
            whoopConnected: store.whoopConnected,
            helioConnected: store.helioConnected
        )
        let effectiveMode = availableModes.contains(selectedSensorMode)
            ? selectedSensorMode
            : (availableModes.first ?? .iphoneOnly)
        let multipleStraps = AppDistributionChannel.supportsProprietaryWearableProtocols
            && store.whoopConnected
            && store.helioConnected
        let targetRange = LiveWorkoutCoordinator.optimalStrainTarget(
            forRecoveryPct: store.validRecoveryPct(for: store.currentDaySummary) ?? 65
        )
        let liveBpmForMode: Int? = {
            switch effectiveMode {
            case .fusionWatchWhoop, .whoopOnly:
                return AppDistributionChannel.supportsProprietaryWearableProtocols ? store.whoopLiveHrBpm : nil
            case .fusionWatchHelio, .helioOnly, .fusionWatchBle, .bleSensorOnly:
                return store.helioTelemetry.liveHrBpm
            case .appleWatchOnly, .iphoneOnly:
                return nil
            }
        }()
        let sensorText: String = {
            switch effectiveMode {
            case .fusionWatchWhoop, .fusionWatchHelio, .fusionWatchBle:
                let strap = effectiveMode.shortStrapName ?? "BLE"
                if let bpm = liveBpmForMode {
                    return "Fusión · Watch + \(strap) (\(bpm) ppm en directo)"
                }
                return "Fusión · Watch (reloj/GPS) + \(strap) (FC continua)"
            case .appleWatchOnly:
                return "Solo Apple Watch · Se abrirá en tu reloj"
            case .whoopOnly, .helioOnly, .bleSensorOnly:
                let label = effectiveMode.displaySourceLabel
                if let bpm = liveBpmForMode {
                    return "\(label) · \(bpm) ppm en directo (sin Watch)"
                }
                return "\(label) · FC en directo (sin Watch)"
            case .iphoneOnly:
                return gpsEnabled ? "iPhone · GPS en directo" : "iPhone · Cronómetro y esfuerzo"
            }
        }()

        return VStack(alignment: .leading, spacing: 10) {
            // Selected activity + Watch / Sensor pill + Optimal Strain target
            HStack(spacing: 8) {
                Image(systemName: selectedActivity.sfSymbol)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(accentFor(selectedActivity))
                Text(selectedActivity.name)
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(String(format: "Obj. %.0f–%.0f", targetRange.low, targetRange.high))
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(DetailSemanticColors.strainWarm)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(DetailSemanticColors.strainWarm.opacity(0.14)))
            }

            HStack(spacing: 6) {
                Circle()
                    .fill(effectiveMode != .iphoneOnly ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.primaryAccent)
                    .frame(width: 7, height: 7)
                Text(sensorText)
                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 4)
                if selectedActivity.supportsExerciseLogger {
                    Text("Ejercicios aparte")
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
            }

            // Dynamic sensor mode selector: shows Fusión (Watch + WHOOP/Helio/BLE) alongside single-sensor modes!
            if availableModes.count >= 2 {
                if availableModes.count <= 3 {
                    HStack(spacing: 6) {
                        ForEach(availableModes) { mode in
                            sourceChoiceChip(
                                title: mode.chipTitle(multipleStraps: multipleStraps),
                                icon: mode.chipIcon,
                                selected: effectiveMode == mode,
                                isFusion: mode.isFusion,
                                dark: dark,
                                expand: true
                            ) {
                                selectedSensorMode = mode
                            }
                        }
                    }
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(availableModes) { mode in
                                sourceChoiceChip(
                                    title: mode.chipTitle(multipleStraps: multipleStraps),
                                    icon: mode.chipIcon,
                                    selected: effectiveMode == mode,
                                    isFusion: mode.isFusion,
                                    dark: dark,
                                    expand: false
                                ) {
                                    selectedSensorMode = mode
                                }
                            }
                        }
                    }
                }
            }

            // Contextual Sport Controls (ONLY shown when relevant to chosen sport!)
            if selectedActivity.supportsGpsToggle {
                HStack {
                    Label("GPS y mapa de ruta", systemImage: "location.fill")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Toggle("", isOn: $gpsEnabled)
                        .labelsHidden()
                        .tint(DetailSemanticColors.recoveryGreen)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
            } else if selectedActivity.isPoolSwim {
                HStack(spacing: 8) {
                    Label("Piscina", systemImage: "ruler")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    ForEach([20.0, 25.0, 33.3, 50.0], id: \.self) { len in
                        let active = abs(poolLengthMeters - len) < 0.2
                        Button(len == 33.3 ? "33m" : "\(Int(len))m") {
                            AppHaptics.selection()
                            poolLengthMeters = len
                        }
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(active ? .black : AiRedesignPalette.textPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5.5)
                        .background(Capsule().fill(active ? DetailSemanticColors.sleepBlue : AiRedesignPalette.card))
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.nestedTile))
            }

            Button {
                AppHaptics.mediumImpact()
                onStartActivity(selectedActivity, gpsEnabled, poolLengthMeters, effectiveMode)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.fill")
                        .font(.system(size: 13.5, weight: .bold))
                    Text("Iniciar \(selectedActivity.shortWatchName)")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                }
                .foregroundColor(dark ? Color(hex: 0x05140A) : .white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14.5)
                .background(
                    AiLiquidPrimaryPill(tint: dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x2F6B43))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 16)
        .background(
            Rectangle()
                .fill(AiRedesignPalette.card)
                .overlay(alignment: .top) {
                    Divider().background(AiRedesignPalette.cardBorder)
                }
                .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: - Helpers

    private func sourceChoiceChip(
        title: String,
        icon: String,
        selected: Bool,
        isFusion: Bool,
        dark: Bool,
        expand: Bool,
        action: @escaping () -> Void
    ) -> some View {
        let activeFill: Color = isFusion
            ? (dark ? DetailSemanticColors.recoveryGreen : Color(hex: 0x2F6B43))
            : AiRedesignPalette.primaryAccent
        let activeFg: Color = (isFusion && dark) ? Color(hex: 0x05140A) : .white
        return Button {
            AppHaptics.selection()
            action()
        } label: {
            HStack(spacing: 4.5) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .bold))
                Text(title)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            .foregroundColor(selected ? activeFg : AiRedesignPalette.textSecondary)
            .padding(.horizontal, expand ? 6 : 12)
            .padding(.vertical, 7.5)
            .frame(maxWidth: expand ? .infinity : nil)
            .background(Capsule().fill(selected ? activeFill : AiRedesignPalette.nestedTile))
            .overlay(
                Capsule().strokeBorder(selected ? Color.clear : AiRedesignPalette.nestedBorder, lineWidth: 0.6)
            )
        }
        .buttonStyle(.plain)
    }

    private func selectActivity(_ act: AppleWorkoutActivityDefinition) {
        selectedActivity = act
        gpsEnabled = act.defaultGpsEnabled
    }

    private func accentFor(_ act: AppleWorkoutActivityDefinition) -> Color {
        switch act.layoutFamily {
        case .strength: return DetailSemanticColors.strainWarm
        case .gpsPace, .gpsSpeed: return DetailSemanticColors.recoveryGreen
        case .swimmingPool, .swimmingOpenWater: return DetailSemanticColors.sleepBlue
        case .cardioIntervals: return DetailSemanticColors.hrCoral
        case .teamSport: return AiRedesignPalette.primaryAccent
        case .mindBody: return BevelColors.bioTeal
        }
    }

    private func activityMicroSummary(_ act: AppleWorkoutActivityDefinition) -> String {
        switch act.layoutFamily {
        case .gpsPace: return "GPS · Ritmo /km · Distancia · Mapa"
        case .gpsSpeed: return "GPS · Velocidad km/h · Desnivel · Mapa"
        case .swimmingPool: return "Largos · Ritmo /100m · Bloqueo agua"
        case .swimmingOpenWater: return "GPS · Aguas abiertas · Ritmo /100m"
        case .strength: return "FC · Zonas · Ejercicios aparte (Normal/Pro)"
        case .cardioIntervals: return "FC · Zonas Z1–Z5 · Intervalos"
        case .teamSport: return act.supportsGpsToggle ? "FC · Zonas · GPS opcional · Partes" : "FC · Zonas · Esfuerzo · Sets"
        case .mindBody: return "FC · Calma Z1–Z2 · Recuperación"
        }
    }
}
