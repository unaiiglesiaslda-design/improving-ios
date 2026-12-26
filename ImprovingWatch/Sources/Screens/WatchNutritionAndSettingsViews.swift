import SwiftUI
import WatchKit

// MARK: - 1. 5-Page Nutrition Detail View (Photos 042..048)

struct WatchNutritionDetailView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var liveHr: WatchLiveHRMonitor
    @State private var pageIndex: Int = 0

    var body: some View {
        let snap = (store.snapshot?.isStale() == true) ? nil : store.snapshot
        let hasSyncedNutrition = (snap?.nutrition != nil) || ((snap?.caloriesToday ?? 0) > 0)
        let nut = resolvedNutrition(from: snap)

        TabView(selection: $pageIndex) {
            // Page 0: Score Gauge / Lock + Consumed kcal + 7d bar strip + Macros (Photos 042..044)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    let isLocked = hasSyncedNutrition && (nut.score == nil)
                    VStack(spacing: 6) {
                        WatchSegmentedArcGauge(
                            valuePct: nut.score,
                            tickCount: 30,
                            diameter: 120,
                            isStressSpectrum: false,
                            isLocked: isLocked,
                            subtitle: isLocked ? nil : (hasSyncedNutrition ? "Nutrición" : "Sin sincronizar")
                        )

                        if isLocked {
                            let needed = max(nut.unlockKcalThreshold - nut.consumedKcal, 1)
                            (Text("Registra ")
                                .foregroundColor(WatchPalette.textSecondary)
                             + Text("\(needed) kcal")
                                .foregroundColor(.white)
                                .bold()
                             + Text(" para ver la puntuación de Nutrición de hoy.")
                                .foregroundColor(WatchPalette.textSecondary))
                            .font(.system(size: 12.5, design: .rounded))
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                        } else if !hasSyncedNutrition {
                            Text("Sincroniza con iPhone para ver tus calorías y objetivos de hoy.")
                                .font(.system(size: 12, design: .rounded))
                                .foregroundColor(WatchPalette.textSecondary)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 2)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(nut.goalKcal > 0 ? "\(nut.consumedKcal)/\(nut.goalKcal) kcal" : "— kcal")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text("Consumidas")
                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    .padding(.top, 4)

                    // 7-day kcal mini bar strip with dashed goal line (Photo 043)
                    if nut.goalKcal > 0 {
                        weeklyKcalBars(values: nut.weeklyKcal7d, goal: max(nut.goalKcal, 500))
                    }

                    Divider().opacity(0.25)

                    // 3 Macros: Grasas, Carbos, Proteína (Photo 044)
                    VStack(spacing: 11) {
                        macroRow(
                            symbol: "drop.fill",
                            color: WatchPalette.fatBlue,
                            label: "Grasas",
                            valueText: nut.fatGoalG > 0 ? "\(nut.fatG)/\(nut.fatGoalG)g" : "—"
                        )
                        Divider().opacity(0.18)
                        macroRow(
                            symbol: "leaf.fill",
                            color: WatchPalette.carbsGold,
                            label: "Carbos",
                            valueText: nut.carbsGoalG > 0 ? "\(nut.carbsG)/\(nut.carbsGoalG)g" : "—"
                        )
                        Divider().opacity(0.18)
                        macroRow(
                            symbol: "fork.knife",
                            color: WatchPalette.proteinPink,
                            label: "Proteína",
                            valueText: nut.proteinGoalG > 0 ? "\(nut.proteinG)/\(nut.proteinGoalG)g" : "—"
                        )
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
            .tag(0)

            // Page 1: Net Energy Spectrum Bar (Photo 045)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    let netKcal = nut.consumedKcal - nut.burnedKcal
                    let axisMax = max(max(nut.burnedKcal, nut.consumedKcal), 1600)
                    let axisK = String(format: "%.1fK", locale: Locale(identifier: "es_ES"), Double(axisMax) / 1000.0)
                    let normPos = min(max(0.5 + (Double(netKcal) / Double(max(axisMax, 1))) * 0.5, 0.04), 0.96)

                    HStack(spacing: 12) {
                        HStack(spacing: 4) {
                            Image(systemName: "flame.fill")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(WatchPalette.strainCoral)
                            Text("\(nut.burnedKcal)")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WatchPalette.strainCoral)
                        }
                        HStack(spacing: 4) {
                            WatchWholeAppleIcon(color: WatchPalette.sleepIndigo, size: 13)
                            Text("\(nut.consumedKcal)")
                                .font(.system(size: 17, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(WatchPalette.sleepIndigo)
                        }
                    }
                    .padding(.top, 10)

                    // Gradient spectrum bar (-1,6K .. 0 .. +1,6K)
                    VStack(spacing: 6) {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                WatchPalette.strainCoral,
                                                WatchPalette.recoveryAmber,
                                                Color.white.opacity(0.92),
                                                WatchPalette.sleepPeriwinkle,
                                                WatchPalette.sleepDeepPurple
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(height: 18)

                                Capsule()
                                    .stroke(Color(red: 0.16, green: 0.17, blue: 0.20), lineWidth: 3.5)
                                    .frame(width: 12, height: 22)
                                    .offset(x: max(geo.size.width * CGFloat(normPos) - 6, 2))
                            }
                        }
                        .frame(height: 22)

                        // Tick ruler
                        HStack(spacing: 0) {
                            ForEach(0..<9, id: \.self) { idx in
                                Rectangle()
                                    .fill(Color.white.opacity(idx == 4 ? 0.45 : 0.20))
                                    .frame(width: 1, height: idx == 4 ? 7 : 4)
                                if idx < 8 { Spacer() }
                            }
                        }
                        .padding(.horizontal, 6)

                        HStack {
                            Text("-\(axisK)")
                            Spacer()
                            Text("0")
                            Spacer()
                            Text(axisK)
                        }
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WatchPalette.textMuted)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(netKcal >= 0 ? "+" : "")\(netKcal) kcal")
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(.white)
                        Text("Energía neta")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }
                    .padding(.top, 4)
                }
                .padding(.horizontal, 6)
            }
            .tag(1)

            // Page 2: Logged Foods / Empty State (Photo 046)
            Group {
                if nut.meals.isEmpty {
                    VStack(spacing: 6) {
                        Spacer()
                        Text("Aún no hay alimentos")
                            .font(.system(size: 14.5, weight: .bold, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                            .multilineTextAlignment(.center)
                        Text("Cuando añadas un alimento, aparecerá aquí.")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                            .foregroundColor(WatchPalette.textMuted)
                            .multilineTextAlignment(.center)
                        Spacer()
                    }
                    .padding(.horizontal, 10)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Alimentos de hoy")
                                .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                .foregroundColor(WatchPalette.textSecondary)

                            ForEach(nut.meals) { meal in
                                HStack(spacing: 8) {
                                    Text(meal.emoji)
                                        .font(.system(size: 17))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(meal.title)
                                            .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                            .foregroundColor(.white)
                                            .lineLimit(2)
                                        Text("\(meal.timeLabel) · \(meal.kcal) kcal")
                                            .font(.system(size: 11.5, design: .rounded))
                                            .monospacedDigit()
                                            .foregroundColor(WatchPalette.textSecondary)
                                    }
                                    Spacer()
                                    Text("\(meal.qualityScore)")
                                        .font(.system(size: 13, weight: .bold, design: .rounded))
                                        .monospacedDigit()
                                        .foregroundColor(WatchPalette.nutritionLavender)
                                }
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(WatchPalette.cardSurface))
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 14)
                    }
                }
            }
            .tag(2)

            // Page 3: Food Quality Contributors (Photo 047)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Factores que contribuyen a los alimentos")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    ForEach(nut.factors) { fac in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(alignment: .top, spacing: 7) {
                                Text(fac.emoji)
                                    .font(.system(size: 16))
                                Text(fac.title)
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                    .fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 4)
                                Text(fac.score > 0 ? "+\(fac.score)" : (fac.score < 0 ? "\(fac.score)" : "+0"))
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(fac.score > 0 ? WatchPalette.recoveryGreen : (fac.score < 0 ? WatchPalette.strainCoral : WatchPalette.textSecondary))
                            }

                            GeometryReader { geo in
                                let w = geo.size.width
                                let xPos = max(min(w * CGFloat(fac.progress), w - 6), 6)
                                ZStack(alignment: .leading) {
                                    Capsule()
                                        .fill(Color.white.opacity(0.14))
                                        .frame(height: 5)
                                    Capsule()
                                        .fill(fac.isNegative ? WatchPalette.strainCoral : WatchPalette.recoveryGreen)
                                        .frame(width: xPos, height: 5)
                                    Circle()
                                        .fill(Color.white)
                                        .frame(width: 11, height: 11)
                                        .overlay(Circle().stroke(Color.gray.opacity(0.55), lineWidth: 2))
                                        .offset(x: max(xPos - 5.5, 0))
                                }
                            }
                            .frame(height: 12)
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
            .tag(3)

            // Page 4: Nutrient Goals (Photo 048)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Objetivo de nutrientes")
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundColor(WatchPalette.textSecondary)

                    ForEach(nut.nutrientGoals) { row in
                        let goalSafe = max(row.goal, 1)
                        let pct = min(max(Int((Double(row.consumed) / Double(goalSafe) * 100.0).rounded()), 0), 100)
                        let remaining = max(row.goal - row.consumed, 0)
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text(row.title)
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundColor(.white)
                                Spacer()
                                if row.id == "water" {
                                    Button {
                                        store.adjustWaterGlasses(delta: 1)
                                    } label: {
                                        Text("+250 ml")
                                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 7)
                                            .padding(.vertical, 3)
                                            .background(Capsule().fill(WatchPalette.hydrationBlue))
                                            .contentShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.14))
                                    Capsule()
                                        .fill(pct >= 100 ? WatchPalette.recoveryGreen : WatchPalette.nutritionLavender)
                                        .frame(width: geo.size.width * CGFloat(Double(pct) / 100.0))
                                }
                            }
                            .frame(height: 6)

                            HStack {
                                Text(remaining > 0 ? "Faltan \(remaining) \(row.unit)" : "Objetivo cumplido")
                                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(WatchPalette.textSecondary)
                                Spacer()
                                Text("\(pct)%")
                                    .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(WatchPalette.textSecondary)
                            }
                        }
                        .padding(11)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(WatchPalette.cardBorder, lineWidth: 0.6))
                    }
                }
                .padding(.horizontal, 6)
                .padding(.bottom, 14)
            }
            .tag(4)
        }
        .tabViewStyle(.verticalPage)
        .navigationTitle("Nutrición")
        .containerBackground(
            LinearGradient(
                colors: [WatchPalette.nutritionBgTop, Color(red: 0.06, green: 0.06, blue: 0.11)],
                startPoint: .top,
                endPoint: .bottom
            ),
            for: .navigation
        )
    }

    private func weeklyKcalBars(values: [Int], goal: Int) -> some View {
        let vals: [Int] = values.count == 7
            ? values
            : (Array(repeating: 0, count: max(7 - values.count, 0)) + Array(values.suffix(7)))
        let maxV = max(max(vals.max() ?? goal, goal), 500)
        let goalFrac = min(max(Double(goal) / Double(maxV), 0.15), 1.0)
        let goalLabel = String(format: "%.1fk", locale: Locale(identifier: "es_ES"), Double(goal) / 1000.0)
        let chartH: CGFloat = 44.0
        let barMaxH: CGFloat = 34.0
        let goalY = max(min(chartH - barMaxH * CGFloat(goalFrac), chartH - 7.0), 7.0)

        return ZStack(alignment: .bottomLeading) {
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0..<7, id: \.self) { i in
                    let v = vals[i]
                    let frac = min(max(Double(v) / Double(maxV), 0.0), 1.0)
                    let isToday = (i == 6)
                    Capsule()
                        .fill(isToday ? WatchPalette.nutritionLavender : Color.white.opacity(v > 0 ? 0.36 : 0.16))
                        .frame(maxWidth: .infinity)
                        .frame(height: max(CGFloat(frac) * barMaxH, 4))
                }
            }
            .padding(.trailing, 28)

            GeometryReader { geo in
                HStack(spacing: 4) {
                    WatchDashedHorizontalLine()
                        .stroke(WatchPalette.nutritionLavender.opacity(0.55), style: StrokeStyle(lineWidth: 1.2, dash: [2.2, 3.2]))
                        .frame(height: 1.5)
                    Text(goalLabel)
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(WatchPalette.nutritionLavender)
                }
                .position(x: geo.size.width / 2.0, y: goalY)
            }
        }
        .frame(height: chartH)
    }

    private func macroRow(symbol: String, color: Color, label: String, valueText: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .foregroundColor(color)
                .frame(width: 16)
            Text(label)
                .font(.system(size: 15, weight: .semibold, design: .rounded))
                .foregroundColor(WatchPalette.textSecondary)
            Spacer()
            Text(valueText)
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.white)
        }
    }

    private func resolvedNutrition(from snap: ImprovingWatchSnapshot?) -> WatchNutritionDetail {
        let waterMl = store.effectiveWaterGlasses * 250
        let waterGoalMl = store.effectiveWaterGoal * 250
        if var n = snap?.nutrition {
            if n.burnedKcal <= 0, let hkKcal = liveHr.todayActiveKcal, hkKcal > 0 {
                n.burnedKcal = hkKcal
            }
            if let waterIdx = n.nutrientGoals.firstIndex(where: { $0.id == "water" }) {
                n.nutrientGoals[waterIdx].consumed = max(n.nutrientGoals[waterIdx].consumed, waterMl)
                if n.nutrientGoals[waterIdx].goal <= 0 {
                    n.nutrientGoals[waterIdx].goal = waterGoalMl
                }
            } else {
                n.nutrientGoals.insert(
                    WatchNutrientGoalRow(id: "water", title: "Hidratación", consumed: waterMl, goal: waterGoalMl, unit: "ml"),
                    at: 0
                )
            }
            return n
        }
        let goal = snap?.caloriesGoal ?? 0
        let consumed = snap?.caloriesToday ?? 0
        return WatchNutritionDetail(
            score: nil,
            unlockKcalThreshold: goal > 0 ? max(Int((Double(goal) * 0.30).rounded()), 300) : 0,
            consumedKcal: consumed,
            goalKcal: goal,
            burnedKcal: snap?.totalBurnedKcal ?? liveHr.todayActiveKcal ?? 0,
            weeklyKcal7d: [0, 0, 0, 0, 0, 0, consumed],
            fatG: 0,
            fatGoalG: 0,
            carbsG: 0,
            carbsGoalG: 0,
            proteinG: 0,
            proteinGoalG: 0,
            meals: [],
            factors: [],
            nutrientGoals: [
                WatchNutrientGoalRow(id: "water", title: "Hidratación", consumed: waterMl, goal: waterGoalMl, unit: "ml")
            ]
        )
    }
}

// MARK: - 2. Watch Settings View (Photo 006 -> Ajustes)

struct WatchSettingsView: View {
    @EnvironmentObject var store: WatchStore
    @EnvironmentObject var alarmManager: WatchSmartAlarmManager
    @EnvironmentObject var liveHr: WatchLiveHRMonitor
    @State private var showAlarmModal = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // Sync Status Card
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle()
                            .fill(store.isPhoneReachable ? WatchPalette.recoveryGreen : WatchPalette.recoveryAmber)
                            .frame(width: 7, height: 7)
                        Text(store.isPhoneReachable ? "iPhone conectado" : "Sincronización en 2.º plano")
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundColor(.white)
                    }

                    if let src = store.snapshot?.syncSourceLabel {
                        Text(src)
                            .font(.system(size: 11, design: .rounded))
                            .foregroundColor(WatchPalette.textSecondary)
                    }

                    if let updated = store.snapshot?.updatedAt {
                        Text("Actualizado \(updated, style: .time) · v\(store.snapshot?.schemaVersion ?? 1)")
                            .font(.system(size: 10.5, design: .rounded))
                            .foregroundColor(WatchPalette.textMuted)
                    } else {
                        Text("Sin snapshot de iPhone aún")
                            .font(.system(size: 10.5, design: .rounded))
                            .foregroundColor(WatchPalette.textMuted)
                    }

                    Text(liveHr.healthKitAuthorized ? "Apple Salud Watch: Activo" : "Apple Salud Watch: Pendiente")
                        .font(.system(size: 10.5, design: .rounded))
                        .foregroundColor(liveHr.healthKitAuthorized ? WatchPalette.recoveryGreen : WatchPalette.textMuted)

                    if let note = store.lastSyncNote, !note.isEmpty {
                        Text(note)
                            .font(.system(size: 10, design: .rounded))
                            .foregroundColor(WatchPalette.sleepPeriwinkle)
                    }

                    Button {
                        store.requestLatestFromPhone(userInitiated: true)
                        liveHr.start()
                        liveHr.refreshWristVitals()
                    } label: {
                        Label(store.isSyncing ? "Sincronizando..." : "Sincronizar ahora", systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(WatchPalette.sleepIndigo)
                    .disabled(store.isSyncing)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(WatchPalette.cardSurface))

                // Quick Links
                Button {
                    WKInterfaceDevice.current().play(.click)
                    showAlarmModal = true
                } label: {
                    let cfg = store.effectiveSmartAlarmConfig
                    settingsRow(icon: "alarm.fill", tint: WatchPalette.sleepPeriwinkle, title: "Alarma inteligente", detail: cfg.enabled ? cfg.windowRangeText : "Sin alarma")
                }
                .buttonStyle(.plain)

                NavigationLink {
                    WatchWorkoutLauncherView()
                } label: {
                    settingsRow(icon: "figure.run", tint: WatchPalette.strainAmber, title: "Entrenamientos", detail: "\(store.snapshot?.routines.count ?? 0) rutinas")
                }
                .buttonStyle(.plain)

                NavigationLink {
                    WatchQuickLogView()
                } label: {
                    settingsRow(icon: "list.clipboard.fill", tint: WatchPalette.recoveryGreen, title: "Diario y agua", detail: "\(store.effectiveWaterGlasses)/\(store.effectiveWaterGoal) vasos")
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 12)
        }
        .navigationTitle("Ajustes")
        .sheet(isPresented: $showAlarmModal) {
            WatchSmartAlarmView()
        }
    }

    private func settingsRow(icon: String, tint: Color, title: String, detail: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundColor(tint)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                Text(detail)
                    .font(.system(size: 10.5, design: .rounded))
                    .foregroundColor(WatchPalette.textSecondary)
            }
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 10, weight: .semibold))
                .foregroundColor(WatchPalette.textMuted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(WatchPalette.cardSurface))
        .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
    }
}

private struct WatchDashedHorizontalLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: 0, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.width, y: rect.midY))
        return p
    }
}
