import SwiftUI
import UIKit
import PhotosUI

// MARK: - Native Camera Capture Wrapper (Fallback-Safe on Simulator)

struct CameraCaptureSheet: UIViewControllerRepresentable {
    let onCapture: (UIImage) -> Void
    let onCancel: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : .photoLibrary
        picker.allowsEditing = false
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let parent: CameraCaptureSheet
        init(parent: CameraCaptureSheet) { self.parent = parent }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let img = info[.originalImage] as? UIImage {
                parent.onCapture(img)
            } else {
                parent.onCancel()
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.onCancel()
        }
    }
}

// MARK: - Supporting Sheets (Mis Alimentos, Objetivos, Factor Breakdown, Full Timeline, Info)

struct MisAlimentosSheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var selectedKind: SavedFoodLibraryItem.Kind = .favorite
    @State private var newTitle: String = ""
    @State private var newKcal: String = ""
    @State private var newFat: String = ""
    @State private var newCarbs: String = ""
    @State private var pendingDeleteFood: SavedFoodLibraryItem? = nil
    @State private var newProtein: String = ""

    var body: some View {
        let filtered = store.savedFoodsLibrary.filter { $0.kind == selectedKind }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Picker("Tipo", selection: $selectedKind) {
                        ForEach(SavedFoodLibraryItem.Kind.allCases) { k in
                            Text(k.rawValue).tag(k)
                        }
                    }
                    .pickerStyle(.segmented)

                    // Quick Add to Library Card
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("GUARDAR EN \(selectedKind.rawValue.uppercased())")
                                .font(ImprovingFont.microLabel(11))
                                .foregroundColor(BevelColors.greenPrimary)

                            TextField("Ej: Bowl avena + proteína, Tortilla 3 huevos…", text: $newTitle)
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                            HStack(spacing: 8) {
                                miniField("kcal", text: $newKcal)
                                miniField("Grasas", text: $newFat)
                                miniField("Carbos", text: $newCarbs)
                                miniField("Prot", text: $newProtein)
                            }

                            let cleanNewTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            let previewF = max(0, Int(newFat) ?? 0)
                            let previewC = max(0, Int(newCarbs) ?? 0)
                            let previewP = max(0, Int(newProtein) ?? 0)
                            let previewK = max(0, Int(newKcal) ?? (previewP * 4 + previewC * 4 + previewF * 9))
                            let canSaveNewFood = !cleanNewTitle.isEmpty && (previewK > 0 || previewP > 0 || previewC > 0 || previewF > 0)

                            Button {
                                guard canSaveNewFood else { return }
                                let computedQuality = SpanishNutritionDatabase.computeQualityScore(
                                    items: [],
                                    proteinG: Double(previewP),
                                    fiberG: 0,
                                    sugarG: 0,
                                    sodiumMg: 0,
                                    alcoholDrinks: 0
                                )
                                let item = SavedFoodLibraryItem(
                                    id: UUID().uuidString,
                                    kind: selectedKind,
                                    emoji: GeminiCoachService.inferEmoji(forTitle: cleanNewTitle),
                                    title: cleanNewTitle,
                                    kcal: previewK,
                                    proteinG: previewP,
                                    carbsG: previewC,
                                    fatG: previewF,
                                    qualityScore: computedQuality,
                                    qualityFactors: GeminiCoachService.inferQualityFactors(title: cleanNewTitle, qualityScore: computedQuality)
                                )
                                store.saveFoodToLibrary(item)
                                newTitle = ""; newKcal = ""; newFat = ""; newCarbs = ""; newProtein = ""
                                AppHaptics.success()
                            } label: {
                                Text("Guardar en Mis alimentos")
                                    .font(ImprovingFont.cardTitle(13.5))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(canSaveNewFood ? BevelColors.emeraldEnd : BevelColors.textMuted.opacity(0.35)))
                            }
                            .disabled(!canSaveNewFood)
                        }
                        .padding(14)
                    }

                    if filtered.isEmpty {
                        BevelCard(cornerRadius: 18) {
                            Text("Todavía no tienes elementos en \(selectedKind.rawValue.lowercased()). Marca cualquier comida como favorita o créala arriba para registrarla en 1 toque.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(16)
                        }
                    } else {
                        ForEach(filtered) { item in
                            BevelCard(cornerRadius: 18) {
                                HStack(spacing: 12) {
                                    Text(item.emoji)
                                        .font(.system(size: 22))
                                        .frame(width: 40, height: 40)
                                        .background(Circle().fill(BevelColors.cardSubtle))

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.title)
                                            .font(ImprovingFont.cardTitle(14.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                            .lineLimit(1)
                                        Text("\(item.kcal) kcal · G \(item.fatG)g · C \(item.carbsG)g · P \(item.proteinG)g")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    Spacer()

                                    Button {
                                        UISelectionFeedbackGenerator().selectionChanged()
                                        store.logLibraryFoodToday(item)
                                        onClose()
                                    } label: {
                                        Text(store.dayOffset == 0 ? "+ Hoy" : "+ \(store.dateLabel)")
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.bold)
                                            .foregroundColor(.white)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(BevelColors.indigoEnd))
                                    }

                                    Button {
                                        pendingDeleteFood = item
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13.5))
                                            .foregroundColor(BevelColors.textMuted)
                                            .frame(width: 44, height: 44)
                                    }
                                    .accessibilityLabel("Eliminar alimento guardado")
                                }
                                .padding(13)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Mis alimentos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
            .confirmationDialog(
                "¿Eliminar de Mis alimentos?",
                isPresented: Binding(
                    get: { pendingDeleteFood != nil },
                    set: { if !$0 { pendingDeleteFood = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Eliminar alimento", role: .destructive) {
                    if let f = pendingDeleteFood {
                        store.removeFoodFromLibrary(id: f.id)
                    }
                    pendingDeleteFood = nil
                }
                Button("Cancelar", role: .cancel) { pendingDeleteFood = nil }
            } message: {
                Text("Se quitará «\(pendingDeleteFood?.title ?? "")» de tu biblioteca.")
            }
        }
    }

    private func miniField(_ placeholder: String, text: Binding<String>) -> some View {
        TextField(placeholder, text: text)
            .keyboardType(.numberPad)
            .keyboardDoneToolbar()
            .font(ImprovingFont.caption(13))
            .monospacedDigit()
            .foregroundColor(BevelColors.textPrimary)
            .padding(9)
            .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
    }
}

struct NutritionGoalsSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var kcalText: String = ""
    @State private var fatText: String = ""
    @State private var carbsText: String = ""
    @State private var protText: String = ""
    @State private var initialKcal: Int = 0
    @State private var initialFat: Int = 0
    @State private var initialCarbs: Int = 0
    @State private var initialProt: Int = 0

    private func formatThousands(_ value: Int) -> String {
        AppFormatters.decimalEs.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private func adjustValue(_ binding: Binding<String>, delta: Int, minVal: Int, maxVal: Int) {
        AppHaptics.selection()
        let cur = Int(binding.wrappedValue) ?? minVal
        let next = min(max(cur + delta, minVal), maxVal)
        binding.wrappedValue = "\(next)"
    }

    var body: some View {
        let _ = colorScheme
        let autoNorms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile)
        let currentF = max(0, Int(fatText) ?? 0)
        let currentC = max(0, Int(carbsText) ?? 0)
        let currentP = max(0, Int(protText) ?? 0)

        let fatKcal = currentF * 9
        let carbsKcal = currentC * 4
        let protKcal = currentP * 4
        let macroSumKcal = max(fatKcal + carbsKcal + protKcal, 1)
        let fatPct = Int((Double(fatKcal) / Double(macroSumKcal) * 100.0).rounded())
        let carbsPct = Int((Double(carbsKcal) / Double(macroSumKcal) * 100.0).rounded())
        let protPct = max(0, 100 - fatPct - carbsPct)

        let effectiveGoals = store.effectiveNutritionGoals
        let strainDelta = effectiveGoals.kcal - autoNorms.maintenanceCaloriesKcal

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Custom Top Modal Header
                HStack {
                    AiCircleIconButton(
                        systemName: "xmark",
                        size: 38,
                        iconSize: 13.5,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onClose
                    )
                    Spacer()
                    VStack(spacing: 1) {
                        Text("Objetivos diarios")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text("Nutrición personalizada")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        onClose()
                    } label: {
                        Text("Cerrar")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 13)
                            .frame(height: 36)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 8)

                // 2. BASE FISIOLÓGICA Card with Live 3-Segment Macro Distribution Bar
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .center) {
                            Text("BASE FISIOLÓGICA")
                                .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                .tracking(0.6)
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Spacer()
                            HStack(spacing: 5) {
                                Image(systemName: "checkmark.seal")
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundColor(DetailSemanticColors.recoveryGreen)
                                Text("Perfil activo")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(AiRedesignPalette.nestedTile))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(formatThousands(autoNorms.maintenanceCaloriesKcal))
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("kcal / día")
                                .font(ImprovingFont.body(14))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }

                        Text("Calculado a partir de tu metabolismo basal, actividad reciente y objetivo de composición.")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)

                        // Proportional 3-Segment Macro Bar
                        GeometryReader { geo in
                            let w = max(geo.size.width - 4, 1)
                            let fW = w * CGFloat(Double(fatPct) / 100.0)
                            let cW = w * CGFloat(Double(carbsPct) / 100.0)
                            let pW = max(w - fW - cW, 0)
                            HStack(spacing: 2) {
                                Capsule().fill(DetailSemanticColors.strainWarm).frame(width: max(fW, 4), height: 9)
                                Capsule().fill(DetailSemanticColors.sleepBlue).frame(width: max(cW, 4), height: 9)
                                Capsule().fill(DetailSemanticColors.recoveryGreen).frame(width: max(pW, 4), height: 9)
                            }
                        }
                        .frame(height: 9)

                        HStack {
                            macroLegendDot(color: DetailSemanticColors.strainWarm, text: "Grasas \(fatPct)%")
                            Spacer()
                            macroLegendDot(color: DetailSemanticColors.sleepBlue, text: "Carbos \(carbsPct)%")
                            Spacer()
                            macroLegendDot(color: DetailSemanticColors.recoveryGreen, text: "Proteína \(protPct)%")
                        }
                    }
                    .padding(16)
                }

                // 3. Metas de consumo Card (Interactive Stepper + Editable Fields)
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack {
                            Text("Metas de consumo")
                                .font(.system(size: 16.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Spacer()
                            if store.dynamicStrainNutritionEnabled && strainDelta != 0 {
                                Text("\(strainDelta > 0 ? "+" : "")\(strainDelta) kcal por Strain")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                            }
                        }

                        // Calorías objetivo Row
                        HStack(spacing: 10) {
                            Image(systemName: "flame")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .frame(width: 34, height: 34)
                                .background(Circle().fill(AiRedesignPalette.bluePillBg))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Calorías objetivo")
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .lineLimit(2)
                                Text("Total diario ajustado")
                                    .font(ImprovingFont.caption(11))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }

                            Spacer(minLength: 4)

                            stepperControl(
                                text: $kcalText,
                                unit: "kcal",
                                step: 50,
                                minVal: 800,
                                maxVal: 12000
                            )
                        }
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

                        // Grasas Row
                        macroStepperRow(
                            dotColor: DetailSemanticColors.strainWarm,
                            title: "Grasas",
                            subtitle: "\(fatPct)% · \(formatThousands(fatKcal)) kcal",
                            text: $fatText,
                            step: 5,
                            minVal: 20,
                            maxVal: 400
                        )

                        // Carbohidratos Row
                        macroStepperRow(
                            dotColor: DetailSemanticColors.sleepBlue,
                            title: "Carbohidratos",
                            subtitle: "\(carbsPct)% · \(formatThousands(carbsKcal)) kcal",
                            text: $carbsText,
                            step: 5,
                            minVal: 20,
                            maxVal: 1200
                        )

                        // Proteína Row
                        macroStepperRow(
                            dotColor: DetailSemanticColors.recoveryGreen,
                            title: "Proteína",
                            subtitle: "\(protPct)% · \(formatThousands(protKcal)) kcal",
                            text: $protText,
                            step: 5,
                            minVal: 30,
                            maxVal: 450
                        )
                    }
                    .padding(16)
                }

                // 4. Carb Cycling por Strain Card
                AiSurfaceCard(cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 11) {
                            Image(systemName: "bolt")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(AiRedesignPalette.emeraldPillBg))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Carb Cycling por Strain")
                                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text(store.dynamicStrainNutritionEnabled ? "Ajuste dinámico activo" : "Ajuste dinámico desactivado")
                                    .font(ImprovingFont.caption(11.5))
                                    .foregroundColor(store.dynamicStrainNutritionEnabled ? DetailSemanticColors.recoveryGreen : AiRedesignPalette.textMuted)
                            }

                            Spacer(minLength: 4)

                            Toggle("", isOn: Binding(
                                get: { store.dynamicStrainNutritionEnabled },
                                set: { enabled in
                                    store.setDynamicStrainNutrition(enabled: enabled)
                                    if enabled {
                                        let g = store.effectiveNutritionGoals
                                        kcalText = "\(g.kcal)"
                                        fatText = "\(g.fatG)"
                                        carbsText = "\(g.carbsG)"
                                        protText = "\(g.proteinG)"
                                        initialKcal = g.kcal
                                        initialFat = g.fatG
                                        initialCarbs = g.carbsG
                                        initialProt = g.proteinG
                                    }
                                }
                            ))
                            .labelsHidden()
                            .tint(AiRedesignPalette.activeGreen)
                        }

                        Text("Adapta tus carbohidratos y calorías en tiempo real según el esfuerzo cardiovascular acumulado del día.")
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(15)
                }

                // 5. Primary Save CTA + Restore Automatic Calculation
                Button {
                    AppHaptics.success()
                    let parsedK = Int(kcalText)
                    let parsedF = Int(fatText)
                    let parsedC = Int(carbsText)
                    let parsedP = Int(protText)
                    let userEditedValues = (parsedK != initialKcal)
                        || (parsedF != initialFat)
                        || (parsedC != initialCarbs)
                        || (parsedP != initialProt)
                    if !userEditedValues && !store.hasCustomNutritionGoalOverrides {
                        store.updateNutritionGoals(CustomNutritionGoals())
                    } else if userEditedValues {
                        let clampedK = parsedK.map { max(800, min($0, 12000)) }
                        let clampedF = parsedF.map { max(20, min($0, 400)) }
                        let clampedC = parsedC.map { max(20, min($0, 1200)) }
                        let clampedP = parsedP.map { max(30, min($0, 450)) }
                        let g = CustomNutritionGoals(
                            caloriesKcal: clampedK,
                            fatG: clampedF,
                            carbsG: clampedC,
                            proteinG: clampedP
                        )
                        store.updateNutritionGoals(g)
                    }
                    onClose()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 15, weight: .semibold))
                        Text("Guardar objetivos")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)

                Button {
                    AppHaptics.selection()
                    store.updateNutritionGoals(CustomNutritionGoals())
                    onClose()
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("Restaurar cálculo automático por perfil")
                            .font(.system(size: 13.5, weight: .medium, design: .rounded))
                    }
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(AiLiquidGlassCapsule())
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            let g = store.effectiveNutritionGoals
            kcalText = "\(g.kcal)"
            fatText = "\(g.fatG)"
            carbsText = "\(g.carbsG)"
            protText = "\(g.proteinG)"
            initialKcal = g.kcal
            initialFat = g.fatG
            initialCarbs = g.carbsG
            initialProt = g.proteinG
        }
    }

    private func macroLegendDot(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7.5, height: 7.5)
            Text(text)
                .font(ImprovingFont.caption(11.5))
                .monospacedDigit()
                .foregroundColor(AiRedesignPalette.textSecondary)
        }
    }

    private func macroStepperRow(
        dotColor: Color,
        title: String,
        subtitle: String,
        text: Binding<String>,
        step: Int,
        minVal: Int,
        maxVal: Int
    ) -> some View {
        HStack(spacing: 10) {
            Circle().fill(dotColor).frame(width: 8, height: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                Text(subtitle)
                    .font(ImprovingFont.caption(11))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textSecondary)
            }
            Spacer(minLength: 4)
            stepperControl(text: text, unit: "g", step: step, minVal: minVal, maxVal: maxVal)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
    }

    private func stepperControl(
        text: Binding<String>,
        unit: String,
        step: Int,
        minVal: Int,
        maxVal: Int
    ) -> some View {
        HStack(spacing: 8) {
            Button {
                adjustValue(text, delta: -step, minVal: minVal, maxVal: maxVal)
            } label: {
                Image(systemName: "minus")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(AiRedesignPalette.card))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)

            HStack(alignment: .firstTextBaseline, spacing: 3) {
                TextField("0", text: text)
                    .keyboardType(.numberPad)
                    .keyboardDoneToolbar()
                    .multilineTextAlignment(.trailing)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(minWidth: 36, maxWidth: 52)
                Text(unit)
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(AiRedesignPalette.textMuted)
            }

            Button {
                adjustValue(text, delta: step, minVal: minVal, maxVal: maxVal)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(AiRedesignPalette.card))
                    .overlay(Circle().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.8))
            }
            .buttonStyle(.plain)
        }
    }
}

struct FactorBreakdownSheet: View {
    var store: ImprovingStore
    let factor: FoodQualityFactorKind
    let dailyValue: Double
    let onClose: () -> Void

    var body: some View {
        let contributingMeals = store.mealsToday.filter { m in
            let f = m.qualityFactors ?? GeminiCoachService.inferQualityFactors(title: m.title, qualityScore: m.qualityScore, alcoholDrinks: m.alcoholDrinks ?? 0)
            return abs(f.value(for: factor)) > 0.05
        }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                Text(factor.emoji).font(.system(size: 30))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(factor.title)
                                        .font(ImprovingFont.sectionTitle(18))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Text(factor.isPositive ? "Factor positivo de calidad" : "Factor límite · Umbral seguro")
                                        .font(ImprovingFont.caption(12.5))
                                        .foregroundColor(factor.isPositive ? NutritionPalette.positiveMint : NutritionPalette.negativeOrange)
                                }
                                Spacer()
                                Text(String(format: "%+.1f", locale: Locale(identifier: "es_ES"), dailyValue))
                                    .font(ImprovingFont.metricHero(22))
                                    .monospacedDigit()
                                    .foregroundColor(abs(dailyValue) < 0.05 ? BevelColors.textMuted : (factor.isPositive ? NutritionPalette.positiveMint : NutritionPalette.negativeOrange))
                            }
                            Text(factor.explanation)
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16)
                    }

                    Text("Alimentos de hoy que contribuyeron")
                        .font(ImprovingFont.sectionTitle(16.5))
                        .foregroundColor(BevelColors.textPrimary)

                    if contributingMeals.isEmpty {
                        BevelCard(cornerRadius: 16) {
                            Text("Ninguna comida registrada hoy tuvo impacto relevante en \(factor.title.lowercased()).")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(14)
                        }
                    } else {
                        ForEach(contributingMeals) { m in
                            let f = m.qualityFactors ?? GeminiCoachService.inferQualityFactors(title: m.title, qualityScore: m.qualityScore, alcoholDrinks: m.alcoholDrinks ?? 0)
                            let v = f.value(for: factor)
                            BevelCard(cornerRadius: 16) {
                                HStack {
                                    Text(m.emoji ?? GeminiCoachService.inferEmoji(forTitle: m.title)).font(.system(size: 20))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(m.title).font(ImprovingFont.cardTitle(14.5)).foregroundColor(BevelColors.textPrimary)
                                        Text("\(m.timeLabel) · \(m.kcal) kcal").font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textMuted)
                                    }
                                    Spacer()
                                    Text(String(format: "%+.1f", locale: Locale(identifier: "es_ES"), v))
                                        .font(ImprovingFont.cardTitle(15))
                                        .monospacedDigit()
                                        .foregroundColor(factor.isPositive ? NutritionPalette.positiveMint : NutritionPalette.negativeOrange)
                                }
                                .padding(14)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle(factor.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar", action: onClose) } }
        }
        .presentationDetents([.medium, .large])
    }
}

struct FullNutritionTimelineSheet: View {
    var store: ImprovingStore
    let onEditMeal: (NutritionMealItem) -> Void
    let onAddMeal: () -> Void
    let onClose: () -> Void

    var body: some View {
        let sortedDates = store.mealsByDate.keys.sorted(by: >)

        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    if sortedDates.isEmpty {
                        BevelCard(cornerRadius: 18) {
                            Text("Todavía no tienes comidas registradas en tu historial.")
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(16)
                        }
                    } else {
                        ForEach(sortedDates, id: \.self) { iso in
                            let dayMeals = store.mealsByDate[iso] ?? []
                            if !dayMeals.isEmpty {
                                let totals = store.nutritionDayTotals(for: iso)
                                let prettyDate: String = {
                                    if let dt = store.isoFormatter.date(from: iso) {
                                        return AppFormatters.dMMMyyyy.string(from: dt)
                                    }
                                    return iso
                                }()
                                HStack {
                                    Text(prettyDate)
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    Text(totals.score.map { "\(totals.kcal) kcal · Calidad \($0)" } ?? "\(totals.kcal) kcal")
                                        .font(ImprovingFont.caption(12.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                .padding(.top, 4)

                                ForEach(dayMeals) { meal in
                                    Button {
                                        if let dt = store.isoFormatter.date(from: iso) {
                                            store.selectDate(dt)
                                        }
                                        onEditMeal(meal)
                                    } label: {
                                        BevelCard(cornerRadius: 16) {
                                            HStack(spacing: 12) {
                                                Text(meal.emoji ?? GeminiCoachService.inferEmoji(forTitle: meal.title)).font(.system(size: 20))
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text("\(meal.timeLabel) · \(meal.title)")
                                                        .font(ImprovingFont.cardTitle(14.5))
                                                        .foregroundColor(BevelColors.textPrimary)
                                                        .lineLimit(1)
                                                    Text("\(meal.kcal) kcal · G \(meal.fatG)g · C \(meal.carbsG)g · P \(meal.proteinG)g")
                                                        .font(ImprovingFont.caption(12))
                                                        .foregroundColor(BevelColors.textSecondary)
                                                }
                                                Spacer()
                                                Image(systemName: "chevron.right").font(.system(size: 12)).foregroundColor(BevelColors.textMuted)
                                            }
                                            .padding(13)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Cronología nutricional")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: onAddMeal) {
                        Image(systemName: "plus")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
        }
    }
}

struct NutritionInfoSheet: View {
    let onClose: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Cómo funciona tu Puntuación de nutrición")
                                .font(ImprovingFont.sectionTitle(18))
                                .foregroundColor(BevelColors.textPrimary)
                            Text("La puntuación del 1 al 100 resume la calidad global de los alimentos que registras cada día mediante foto, código de barras o texto, ponderando cada plato según su energía y los 11 factores de calidad alimentaria.")
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textSecondary)
                            Text("Las matrices de puntos muestran el llenado de tus metas diarias de Grasas, Carbohidratos y Proteína, y Energía neta compara lo ingerido frente a tu gasto total real (metabolismo basal + calorías activas de Apple Salud).")
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        .padding(16)
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Guía de Nutrición")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Cerrar", action: onClose) } }
        }
        .presentationDetents([.medium])
    }
}

// MARK: - Multimodal AI & Barcode Meal Composer Sheet (Camera + Gallery + OpenFoodFacts Barcode + Natural Text!)

struct MealComposerSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let existingMeal: NutritionMealItem?
    var initialMode: NutritionComposerInitialMode = .standard
    let onClose: () -> Void

    @State private var naturalDescription: String = ""
    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showCameraSheet: Bool = false
    @State private var showBarcodeScannerSheet: Bool = false
    @State private var didApplyInitialMode: Bool = false
    @State private var capturedImages: [UIImage] = []
    @State private var capturedJpegs: [Data] = []
    @State private var capturedDepths: [MealDepthMetrics?] = []
    @State private var addingSecondaryPhoto: Bool = false
    @State private var visionPreprocess: MealVisionPreprocessResult? = nil
    @State private var matchedDishware: SavedDishwareProfile? = nil
    @State private var isPreprocessingVision: Bool = false
    @State private var maxPrecisionPro: Bool = true
    @State private var consensusAgreementDraft: Int? = nil
    @State private var showSaveDishwareSheet: Bool = false
    @State private var dishwareLabelDraft: String = ""
    @State private var dishwareDiameterDraft: Double = 25.0
    @State private var dishwareContainerDraft: String = "plato_llano"
    @State private var removedExistingPhoto: Bool = false
    @State private var showDeleteMealConfirm: Bool = false
    @State private var expandedIngredientId: String? = nil

    @State private var isAnalyzingAI: Bool = false
    @State private var aiFeedbackText: String? = nil
    @State private var aiModelBadge: String? = nil

    @State private var lastEstimate: AnalyzedMealEstimate? = nil
    @State private var ingredientsDraft: [MealIngredientItem] = []
    @State private var baselineIngredients: [MealIngredientItem] = []
    @State private var activePortionScale: Double = 1.0
    @State private var clarificationsDraft: [MealClarificationPrompt] = []
    @State private var confidenceDraft: MealConfidenceLevel? = nil
    @State private var scaleReferenceDraft: String? = nil
    @State private var groundedCountDraft: Int = 0
    @State private var atwaterAdjustedDraft: Bool = false
    @State private var refinementText: String = ""
    @State private var showQuickAddIngredient: Bool = false
    @State private var quickAddIngredientText: String = ""
    @State private var quickAddFeedback: String? = nil
    @State private var saveValidationError: String? = nil

    @State private var titleDraft: String = ""
    @State private var emojiDraft: String = "🍽️"
    @State private var timeDraft: String = ""
    @State private var kcalDraft: String = ""
    @State private var proteinDraft: String = ""
    @State private var carbsDraft: String = ""
    @State private var fatDraft: String = ""
    @State private var qualityDraft: Double = 85
    @State private var caffeineDraft: String = "0"
    @State private var alcoholDraft: String = "0"
    @State private var calciumDraft: String = "0"
    @State private var isFavoriteDraft: Bool = false
    @State private var computedFactors: NutritionQualityFactors? = nil
    @State private var fiberDraft: Double? = nil
    @State private var sugarDraft: Double? = nil
    @State private var sodiumDraft: Double? = nil
    @State private var potassiumDraft: Double? = nil
    @State private var magnesiumDraft: Double? = nil
    @State private var ironDraft: Double? = nil
    @State private var vitaminDDraft: Double? = nil
    @State private var omega3Draft: Double? = nil

    private var inferredMealSlotLabel: String {
        let hour = Int(timeDraft.split(separator: ":").first ?? "") ?? Calendar.current.component(.hour, from: Date())
        let slot: String
        if hour < 12 { slot = "Desayuno" }
        else if hour < 16 { slot = "Comida" }
        else if hour < 20 { slot = "Merienda" }
        else { slot = "Cena" }
        return timeDraft.isEmpty ? slot : "\(slot) · \(timeDraft)"
    }

    private var qualitySemanticColor: Color {
        if qualityDraft >= 75 { return DetailSemanticColors.recoveryGreen }
        if qualityDraft >= 50 { return DetailSemanticColors.strainWarm }
        return DetailSemanticColors.hrCoral
    }

    var body: some View {
        let _ = colorScheme
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // 1. Clean Top Modal Header (X | Editar comida + Cena · 21:26 | Cerrar)
                HStack {
                    AiCircleIconButton(
                        systemName: "xmark",
                        size: 38,
                        iconSize: 13.5,
                        foreground: AiRedesignPalette.textPrimary,
                        action: onClose
                    )
                    Spacer()
                    VStack(spacing: 1) {
                        Text(existingMeal == nil ? "Registrar comida" : "Editar comida")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Text(inferredMealSlotLabel)
                            .font(ImprovingFont.caption(11.5))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        onClose()
                    } label: {
                        Text("Cerrar")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 13)
                            .frame(height: 36)
                            .background(Capsule().fill(AiRedesignPalette.card))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 8)

                // 2. Escáner Nutricional IA Card
                aiScannerCard

                // 3. 1-Tap Clarification Chips (when AI spots hidden oil, milk type, sauce or portion ambiguity)
                if store.isAIEnabled && !clarificationsDraft.isEmpty {
                    clarificationsCard
                }

                // 4. Desglose por ingredientes Card
                if !ingredientsDraft.isEmpty {
                    ingredientsBreakdownCard
                }

                // 5. Detalles y macros editables Card
                editableMacrosCard

                // 6. Save & Delete Buttons
                if let errMsg = saveValidationError {
                    Text(errMsg)
                        .font(ImprovingFont.caption(12))
                        .fontWeight(.semibold)
                        .foregroundColor(DetailSemanticColors.hrCoral)
                }

                Button {
                    AppHaptics.success()
                    saveCurrentMeal()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle")
                            .font(.system(size: 15, weight: .semibold))
                        Text(existingMeal == nil ? "Guardar comida" : "Guardar cambios")
                            .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    }
                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
                    .background(AiLiquidPrimaryPill(tint: AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)

                if existingMeal != nil {
                    Button {
                        AppHaptics.selection()
                        showDeleteMealConfirm = true
                    } label: {
                        HStack(spacing: 7) {
                            Image(systemName: "trash")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Eliminar esta comida")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.coralPillFg)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(AiLiquidGlassCapsule(tint: AiRedesignPalette.coralAccent))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .confirmationDialog(
            "¿Eliminar esta comida?",
            isPresented: $showDeleteMealConfirm,
            titleVisibility: .visible
        ) {
            Button("Eliminar comida permanentemente", role: .destructive) {
                if let existing = existingMeal {
                    store.deleteMeal(id: existing.id)
                }
                onClose()
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Se borrarán «\(existingMeal?.title ?? "esta comida")» y su foto asociada.")
        }
        .onAppear {
            populateInitialFields()
            if !didApplyInitialMode && existingMeal == nil {
                didApplyInitialMode = true
                if initialMode == .barcode {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        showBarcodeScannerSheet = true
                    }
                } else if initialMode == .camera && UIImagePickerController.isSourceTypeAvailable(.camera) {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        showCameraSheet = true
                    }
                }
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let rawData = try? await newItem.loadTransferable(type: Data.self),
                   let uiImg = UIImage(data: rawData) {
                    let extractedDepth = MealDepthExtractor.extractFromPhotoData(rawData)
                    await MainActor.run {
                        selectedPhotoItem = nil
                        attachCapturedImage(uiImg, depth: extractedDepth, asSecondary: !capturedImages.isEmpty && capturedImages.count < 2)
                    }
                }
            }
        }
        .fullScreenCover(isPresented: $showCameraSheet) {
            MealDepthCameraSheet(
                startInDualAngleMode: false,
                onFinish: { shots in
                    if shots.count >= 2 {
                        capturedImages = shots.prefix(2).map(\.image)
                        capturedDepths = shots.prefix(2).map(\.depth)
                        capturedJpegs = shots.prefix(2).compactMap { MealPhotoStorage.prepareJpegData(from: $0.image, maxDimension: 1280, quality: 0.82) }
                        removedExistingPhoto = false
                        runVisionPreprocess()
                    } else if let first = shots.first {
                        attachCapturedImage(first.image, depth: first.depth, asSecondary: addingSecondaryPhoto)
                    }
                    addingSecondaryPhoto = false
                    showCameraSheet = false
                },
                onCancel: {
                    addingSecondaryPhoto = false
                    showCameraSheet = false
                }
            )
            .ignoresSafeArea()
        }
        .sheet(isPresented: $showSaveDishwareSheet) {
            saveDishwareCalibrationSheet
        }
        .sheet(isPresented: $showBarcodeScannerSheet) {
            BarcodeScannerSheet(
                onApplyEstimate: { est in
                    applyAnalyzedEstimate(est)
                    showBarcodeScannerSheet = false
                },
                onSwitchToLabelCamera: {
                    showBarcodeScannerSheet = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        addingSecondaryPhoto = false
                        if UIImagePickerController.isSourceTypeAvailable(.camera) {
                            showCameraSheet = true
                        }
                    }
                },
                onClose: { showBarcodeScannerSheet = false }
            )
        }
    }

    // MARK: - Modular Redesigned Cards for MealComposerSheet

    private var aiScannerCard: some View {
        let canAnalyze = !naturalDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !capturedJpegs.isEmpty
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: store.isAIEnabled ? "sparkles" : "fork.knife")
                        .font(.system(size: 14.5, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    Text(store.isAIEnabled ? "Escáner Nutricional IA" : "Registro rápido")
                        .font(.system(size: 15.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    if store.isAIEnabled {
                        Button {
                            AppHaptics.selection()
                            maxPrecisionPro.toggle()
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: maxPrecisionPro ? "checkmark.seal" : "bolt")
                                    .font(.system(size: 11, weight: .semibold))
                                Text(maxPrecisionPro ? "Pro Consenso" : "Rápido")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            }
                            .foregroundColor(maxPrecisionPro ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.textSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(maxPrecisionPro ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.nestedTile))
                            .overlay(Capsule().strokeBorder(maxPrecisionPro ? AiRedesignPalette.emeraldPillFg.opacity(0.28) : AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)
                    }
                }

                // 3 Action Buttons: Cámara / 2ª foto | Galería | Código
                HStack(spacing: 8) {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button {
                            AppHaptics.selection()
                            addingSecondaryPhoto = !capturedImages.isEmpty && capturedImages.count < 2
                            showCameraSheet = true
                        } label: {
                            Label(capturedImages.isEmpty ? "Cámara" : (capturedImages.count < 2 ? "2ª foto" : "Cámara"), systemImage: "camera")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(AiRedesignPalette.nestedTile))
                                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    }

                    PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                        Label("Galería", systemImage: "photo.on.rectangle")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(AiRedesignPalette.nestedTile))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                    }

                    Button {
                        AppHaptics.selection()
                        showBarcodeScannerSheet = true
                    } label: {
                        Label("Código", systemImage: "barcode.viewfinder")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(AiRedesignPalette.nestedTile))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))
                    }
                    .buttonStyle(.plain)
                }

                // Photo Frame Preview (1 or 2 angles)
                if !capturedImages.isEmpty {
                    HStack(spacing: 8) {
                        ForEach(Array(capturedImages.enumerated()), id: \.offset) { idx, img in
                            ZStack(alignment: .topLeading) {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: capturedImages.count == 1 ? 174 : 136)
                                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                                HStack {
                                    HStack(spacing: 5) {
                                        Image(systemName: "camera")
                                            .font(.system(size: 10, weight: .semibold))
                                        Text(idx == 0 ? "Foto 1 · Cenital" : "Foto 2 · 45°")
                                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                                    }
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(AiRedesignPalette.card.opacity(0.90)))

                                    Spacer()

                                    Button {
                                        AppHaptics.selection()
                                        removePhoto(at: idx)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(AiRedesignPalette.textPrimary)
                                            .frame(width: 28, height: 28)
                                            .background(Circle().fill(AiRedesignPalette.card.opacity(0.90)))
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(10)
                            }
                        }
                    }

                    if isPreprocessingVision {
                        HStack(spacing: 6) {
                            ProgressView().scaleEffect(0.75)
                            Text("Analizando profundidad, etiqueta y vajilla en el iPhone…")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    } else {
                        let bestDepth = resolvedBestDepthMetrics
                        if bestDepth != nil || visionPreprocess?.summaryBadge != nil || matchedDishware != nil {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    if let d = bestDepth {
                                        Label(d.summaryBadge, systemImage: d.hasTrueDepth ? "cube.transparent" : "camera.metering.spot")
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(d.hasTrueDepth ? AiRedesignPalette.bluePillFg : AiRedesignPalette.textSecondary)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(d.hasTrueDepth ? AiRedesignPalette.bluePillBg : AiRedesignPalette.nestedTile))
                                    }
                                    if let dw = matchedDishware {
                                        Label("Vajilla: \(dw.label) (\(Int(dw.diameterCm.rounded())) cm)", systemImage: "circle.dashed")
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                                    } else if capturedImages.first != nil && visionPreprocess?.isNutritionLabel != true {
                                        Button {
                                            dishwareDiameterDraft = bestDepth?.plateDiameterCm ?? 25.0
                                            dishwareLabelDraft = ""
                                            showSaveDishwareSheet = true
                                        } label: {
                                            Label("Recordar plato", systemImage: "plus.circle")
                                                .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                                .foregroundColor(AiRedesignPalette.textSecondary)
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 5)
                                                .background(Capsule().fill(AiRedesignPalette.nestedTile))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    if let vBadge = visionPreprocess?.summaryBadge {
                                        Label(vBadge, systemImage: visionPreprocess?.isNutritionLabel == true ? "doc.text.viewfinder" : "barcode.viewfinder")
                                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                            .padding(.horizontal, 9)
                                            .padding(.vertical, 5)
                                            .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                                    }
                                }
                            }
                        }
                    }
                }

                // Extra Details Input Field
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "text.badge.plus")
                        .font(.system(size: 13.5, weight: .medium))
                        .foregroundColor(AiRedesignPalette.textMuted)
                        .padding(.top, 3)
                    TextField(
                        "Añade detalles (ej. aceite, cocción, marca)…",
                        text: $naturalDescription,
                        axis: .vertical
                    )
                    .lineLimit(1...4)
                    .font(ImprovingFont.body(13.5))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.8))

                // Primary Analyze CTA
                Button {
                    AppHaptics.selection()
                    runMultimodalAnalysis()
                } label: {
                    HStack(spacing: 8) {
                        if isAnalyzingAI {
                            ProgressView().tint(AiRedesignPalette.primaryAccentOnSolid)
                            Text(store.isAIEnabled ? "Analizando ingredientes…" : "Calculando en BD local…")
                        } else {
                            Image(systemName: store.isAIEnabled ? "sparkles" : "magnifyingglass")
                            Text(store.isAIEnabled ? "Analizar plato con alta precisión IA" : "Calcular macros en local")
                        }
                    }
                    .font(.system(size: 14, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(Capsule().fill(canAnalyze ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textMuted.opacity(0.35)))
                }
                .buttonStyle(.plain)
                .disabled(isAnalyzingAI || !canAnalyze)

                // Confidence + Grounding Badges
                if let conf = confidenceDraft {
                    VStack(alignment: .leading, spacing: 5) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                let confBg = conf == .high ? AiRedesignPalette.emeraldPillBg : (conf == .medium ? AiRedesignPalette.amberPillBg : AiRedesignPalette.coralPillBg)
                                let confFg = conf == .high ? AiRedesignPalette.emeraldPillFg : (conf == .medium ? AiRedesignPalette.amberPillFg : AiRedesignPalette.coralPillFg)
                                Label("Fiabilidad \(conf.label) (\(conf.marginText))", systemImage: conf == .high ? "checkmark.seal.fill" : "dial.medium")
                                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                                    .foregroundColor(confFg)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(confBg))

                                if !ingredientsDraft.isEmpty && groundedCountDraft > 0 {
                                    Text("\(min(groundedCountDraft, ingredientsDraft.count))/\(ingredientsDraft.count) BD oficial")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.bluePillFg)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                                }

                                if store.isAIEnabled, let agree = consensusAgreementDraft {
                                    Text("Consenso \(agree)%")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.emeraldPillFg)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(AiRedesignPalette.emeraldPillBg))
                                }

                                if atwaterAdjustedDraft {
                                    Text("✓ Atwater")
                                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                                        .foregroundColor(AiRedesignPalette.textSecondary)
                                }
                            }
                        }
                        if let scale = scaleReferenceDraft, !scale.isEmpty {
                            Text("Referencia visual: \(scale)")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                    }
                }

                if let note = aiFeedbackText, !note.isEmpty {
                    Text(note)
                        .font(ImprovingFont.caption(12))
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(15)
        }
    }

    private var clarificationsCard: some View {
        AiSurfaceCard(cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "questionmark.circle.fill")
                        .font(.system(size: 13))
                        .foregroundColor(AiRedesignPalette.amberPillFg)
                    Text("CONFIRMACIÓN RÁPIDA (1 TOQUE)")
                        .font(.system(size: 10.5, weight: .bold, design: .rounded))
                        .tracking(0.5)
                        .foregroundColor(AiRedesignPalette.amberPillFg)
                }

                ForEach(clarificationsDraft) { prompt in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(prompt.question)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(prompt.options) { opt in
                                    Button {
                                        applyClarification(prompt: prompt, option: opt)
                                    } label: {
                                        Text(opt.label)
                                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                                            .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                                    }
                                    .buttonStyle(.plain)
                                    .disabled(isAnalyzingAI)
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    private var ingredientsBreakdownCard: some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Desglose por ingredientes")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Text("\(ingredientsDraft.count)")
                        .font(.system(size: 11.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textSecondary)
                        .padding(.horizontal, 8.5)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(AiRedesignPalette.nestedTile))

                    Button {
                        AppHaptics.selection()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            showQuickAddIngredient.toggle()
                        }
                    } label: {
                        Image(systemName: showQuickAddIngredient ? "minus.circle.fill" : "plus.circle.fill")
                            .font(.system(size: 18))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .buttonStyle(.plain)
                }

                // Portion Multiplier Segmented Track (0,5x | 0,75x | 1x | 1,25x | 1,5x)
                HStack(spacing: 3) {
                    ForEach([0.5, 0.75, 1.0, 1.25, 1.5], id: \.self) { mult in
                        let isSelected = abs(activePortionScale - mult) < 0.02
                        Button {
                            applyPortionMultiplier(mult)
                        } label: {
                            Text(mult == 1.0 ? "1x" : String(format: "%.2gx", mult).replacingOccurrences(of: ".", with: ","))
                                .font(.system(size: 11.5, weight: isSelected ? .bold : .medium, design: .rounded))
                                .foregroundColor(isSelected ? AiRedesignPalette.primaryAccent : AiRedesignPalette.textSecondary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .background(
                                    Capsule()
                                        .fill(isSelected ? AiRedesignPalette.card : Color.clear)
                                        .shadow(color: isSelected ? AiRedesignPalette.cardShadow : .clear, radius: 3, y: 1)
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(isSelected ? AiRedesignPalette.cardBorder : Color.clear, lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3.5)
                .background(Capsule().fill(AiRedesignPalette.trackFill))
                .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))

                VStack(spacing: 8) {
                    ForEach(ingredientsDraft) { item in
                        ingredientRowView(item)
                    }
                }

                if showQuickAddIngredient {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            TextField("Ej: 10g aceite de oliva, 1 huevo…", text: $quickAddIngredientText)
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))

                            Button {
                                addQuickIngredientFromSpanishDB()
                            } label: {
                                Text("Sumar")
                                    .font(.system(size: 12, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.activeGreenOnSolid)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 10)
                                    .background(Capsule().fill(AiRedesignPalette.activeGreen))
                            }
                            .buttonStyle(.plain)
                            .disabled(quickAddIngredientText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        if let fb = quickAddFeedback {
                            Text(fb)
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.amberPillFg)
                        }
                    }
                }

                // Conversational AI Refinement Bar
                if store.isAIEnabled {
                    HStack(spacing: 8) {
                        TextField("Corrige o añade un ingrediente…", text: $refinementText)
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(AiRedesignPalette.nestedTile))
                            .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))

                        Button {
                            let corr = refinementText.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !corr.isEmpty else { return }
                            refinementText = ""
                            runRefinement(instruction: corr)
                        } label: {
                            if isAnalyzingAI {
                                ProgressView().scaleEffect(0.75)
                                    .frame(width: 82, height: 36)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.bluePillBg))
                            } else {
                                HStack(spacing: 5) {
                                    Image(systemName: "slider.horizontal.3")
                                        .font(.system(size: 11, weight: .semibold))
                                    Text("Refinar")
                                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                                }
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 12)
                                .frame(height: 36)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.bluePillBg))
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(isAnalyzingAI || refinementText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            .padding(15)
        }
    }

    private var editableMacrosCard: some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text("Detalles y macros editables")
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        isFavoriteDraft.toggle()
                    } label: {
                        Label(isFavoriteDraft ? "Favorito" : "Fav.", systemImage: isFavoriteDraft ? "star.fill" : "star")
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .foregroundColor(isFavoriteDraft ? AiRedesignPalette.amberPillFg : AiRedesignPalette.textSecondary)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(isFavoriteDraft ? AiRedesignPalette.amberPillBg : AiRedesignPalette.nestedTile))
                    }
                    .buttonStyle(.plain)
                }

                // Nombre del plato + Hora
                HStack(spacing: 9) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Nombre del plato")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        HStack(spacing: 6) {
                            TextField("🍽️", text: $emojiDraft)
                                .font(.system(size: 16))
                                .frame(width: 24)
                            TextField("Nombre del plato", text: $titleDraft)
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                    }
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Hora")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        TextField("21:26", text: $timeDraft)
                            .font(.system(size: 15, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    .padding(11)
                    .frame(width: 84, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                }

                // 2x2 Primary Macros Grid
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    editableMetricTile(label: "Calorías", unit: "kcal", text: $kcalDraft, dotColor: nil, trailingIcon: "flame")
                    editableMetricTile(label: "Grasas", unit: "g", text: $fatDraft, dotColor: DetailSemanticColors.strainWarm, trailingIcon: nil)
                    editableMetricTile(label: "Carbos", unit: "g", text: $carbsDraft, dotColor: DetailSemanticColors.sleepBlue, trailingIcon: nil)
                    editableMetricTile(label: "Proteína", unit: "g", text: $proteinDraft, dotColor: DetailSemanticColors.recoveryGreen, trailingIcon: nil)
                }

                // 3-Column Secondary Micros Row (Cafeína | Alcohol | Calcio)
                HStack(spacing: 9) {
                    compactMicroTile(label: "Cafeína", unit: "mg", text: $caffeineDraft, decimal: false)
                    compactMicroTile(label: "Alcohol", unit: "beb.", text: $alcoholDraft, decimal: true)
                    compactMicroTile(label: "Calcio", unit: "mg", text: $calciumDraft, decimal: false)
                }

                // Calidad nutricional Bar & Slider
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Calidad nutricional")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(Int(qualityDraft.rounded()))")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(qualitySemanticColor)
                            Text("/ 100")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                    }
                    Slider(value: $qualityDraft, in: 10...100, step: 1)
                        .tint(qualitySemanticColor)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
            }
            .padding(15)
        }
    }

    private func editableMetricTile(
        label: String,
        unit: String,
        text: Binding<String>,
        dotColor: Color?,
        trailingIcon: String?
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                if let col = dotColor {
                    Circle().fill(col).frame(width: 7, height: 7)
                }
                Text(label)
                    .font(ImprovingFont.caption(11.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                Spacer()
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                TextField("0", text: text)
                    .keyboardType(.numberPad)
                    .keyboardDoneToolbar()
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                Text(unit)
                    .font(ImprovingFont.caption(12))
                    .foregroundColor(AiRedesignPalette.textSecondary)
                Spacer(minLength: 2)
                if let icon = trailingIcon {
                    Image(systemName: icon)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                }
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
    }

    private func compactMicroTile(label: String, unit: String, text: Binding<String>, decimal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(ImprovingFont.caption(11))
                .foregroundColor(AiRedesignPalette.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                TextField("0", text: text)
                    .keyboardType(decimal ? .decimalPad : .numberPad)
                    .keyboardDoneToolbar()
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .frame(minWidth: 20)
                Text(unit)
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(AiRedesignPalette.textMuted)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
    }

    private var saveDishwareCalibrationSheet: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 14) {
                Text("Guarda este plato o bol una sola vez para que Apple Vision lo reconozca automáticamente en futuras fotos y conozca su tamaño real.")
                    .font(ImprovingFont.body(13.5))
                    .foregroundColor(AiRedesignPalette.textSecondary)

                TextField("Ej: Plato blanco grande, Bol azul desayuno…", text: $dishwareLabelDraft)
                    .font(ImprovingFont.body(14))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .padding(11)
                    .background(RoundedRectangle(cornerRadius: 12).fill(AiRedesignPalette.nestedTile))

                Picker("Tipo", selection: $dishwareContainerDraft) {
                    Text("Plato llano").tag("plato_llano")
                    Text("Plato hondo").tag("plato_hondo")
                    Text("Bol / Cuenco").tag("bol")
                    Text("Taza").tag("taza")
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Diámetro real")
                            .font(ImprovingFont.caption(12.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        Text("\(Int(dishwareDiameterDraft.rounded())) cm")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                    }
                    Slider(value: $dishwareDiameterDraft, in: 8...34, step: 1)
                        .tint(DetailSemanticColors.recoveryGreen)
                }

                Button {
                    guard let img = capturedImages.first else {
                        showSaveDishwareSheet = false
                        return
                    }
                    let lbl = dishwareLabelDraft
                    let diam = dishwareDiameterDraft
                    let kind = dishwareContainerDraft
                    Task {
                        let saved = await DishwareCalibrationStore.registerDishware(
                            from: img,
                            label: lbl,
                            diameterCm: diam,
                            volumeMl: kind == "bol" ? (diam * diam * 2.0) : nil,
                            containerType: kind
                        )
                        await MainActor.run {
                            if let saved {
                                matchedDishware = saved
                                AppHaptics.success()
                            }
                            showSaveDishwareSheet = false
                        }
                    }
                } label: {
                    Text("Guardar en Mi vajilla")
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                }
                .buttonStyle(.plain)
                Spacer()
            }
            .padding(18)
            .background(AiRedesignPalette.canvas.ignoresSafeArea())
            .navigationTitle("Calibrar vajilla")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar") { showSaveDishwareSheet = false }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private var resolvedBestDepthMetrics: MealDepthMetrics? {
        let nonNil = capturedDepths.compactMap { $0 }
        return nonNil.first(where: { $0.hasTrueDepth }) ?? nonNil.first
    }

    private func attachCapturedImage(_ image: UIImage, depth: MealDepthMetrics? = nil, asSecondary: Bool) {
        let initialJpg = MealPhotoStorage.prepareJpegData(from: image, maxDimension: 1280, quality: 0.82) ?? Data()
        if asSecondary && capturedImages.count == 1 {
            capturedImages.append(image)
            capturedJpegs.append(initialJpg)
            capturedDepths.append(depth)
        } else if capturedImages.count >= 2 {
            capturedImages[1] = image
            capturedJpegs[1] = initialJpg
            if capturedDepths.count >= 2 { capturedDepths[1] = depth } else { capturedDepths.append(depth) }
        } else {
            capturedImages = [image]
            capturedJpegs = [initialJpg]
            capturedDepths = [depth]
        }
        removedExistingPhoto = false
        runVisionPreprocess()
    }

    private func removePhoto(at index: Int) {
        guard capturedImages.indices.contains(index) else { return }
        capturedImages.remove(at: index)
        if capturedJpegs.indices.contains(index) {
            capturedJpegs.remove(at: index)
        }
        if capturedDepths.indices.contains(index) {
            capturedDepths.remove(at: index)
        }
        if capturedImages.isEmpty {
            visionPreprocess = nil
            matchedDishware = nil
            removedExistingPhoto = true
        } else {
            runVisionPreprocess()
        }
    }

    private func runVisionPreprocess() {
        let imgs = capturedImages
        guard !imgs.isEmpty else {
            visionPreprocess = nil
            matchedDishware = nil
            return
        }
        isPreprocessingVision = true
        Task {
            async let visionTask = MealVisionPreprocessor.analyze(images: imgs)
            async let dishwareTask = DishwareCalibrationStore.matchDishware(in: imgs)
            let (res, dishMatch) = await (visionTask, dishwareTask)
            // Use sharper 1536px JPEG when Vision detects a nutrition label table so small digits stay crystal clear!
            let maxDim: CGFloat = res.isNutritionLabel ? 1536 : 1280
            let quality: CGFloat = res.isNutritionLabel ? 0.86 : 0.82
            let sharpJpegs = imgs.compactMap { MealPhotoStorage.prepareJpegData(from: $0, maxDimension: maxDim, quality: quality) }
            await MainActor.run {
                visionPreprocess = res
                matchedDishware = dishMatch?.profile
                if sharpJpegs.count == imgs.count {
                    capturedJpegs = sharpJpegs
                }
                isPreprocessingVision = false
            }
        }
    }

    private func ingredientRowView(_ item: MealIngredientItem) -> some View {
        let step: Double = item.grams < 40 ? 5 : (item.grams < 150 ? 15 : 25)
        let isExpanded = expandedIngredientId == item.id

        return VStack(spacing: isExpanded ? 10 : 0) {
            Button {
                AppHaptics.selection()
                withAnimation(.easeInOut(duration: 0.18)) {
                    expandedIngredientId = isExpanded ? nil : item.id
                }
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(item.name)
                                .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            Text("\(Int(item.grams.rounded())) g")
                                .font(ImprovingFont.caption(12))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            if item.isHiddenCalorie {
                                Text("Oculto")
                                    .font(.system(size: 9, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.amberPillFg)
                                    .padding(.horizontal, 5.5)
                                    .padding(.vertical, 1.5)
                                    .background(Capsule().fill(AiRedesignPalette.amberPillBg))
                            }
                        }
                        Text("Carbos \(Int(item.carbsG.rounded())) g · Proteína \(Int(item.proteinG.rounded())) g · Grasas \(Int(item.fatG.rounded())) g")
                            .font(ImprovingFont.caption(11))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textSecondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text("\(item.kcal) kcal")
                        .font(.system(size: 14, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundColor(AiRedesignPalette.textMuted)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isExpanded {
                HStack(spacing: 8) {
                    if let src = item.dbSource, !src.isEmpty {
                        let shownSrc = (!store.isAIEnabled && src == "IA") ? "Local" : src
                        Text(shownSrc)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundColor(src == "IA" ? AiRedesignPalette.textMuted : AiRedesignPalette.emeraldPillFg)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(src == "IA" ? AiRedesignPalette.card : AiRedesignPalette.emeraldPillBg))
                    }
                    Spacer()
                    Button {
                        adjustIngredientGrams(id: item.id, delta: -step)
                    } label: {
                        Image(systemName: "minus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(AiRedesignPalette.card))
                            .overlay(Circle().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)

                    Text("\(Int(item.grams.rounded())) g")
                        .font(.system(size: 12.5, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .frame(minWidth: 44)

                    Button {
                        adjustIngredientGrams(id: item.id, delta: step)
                    } label: {
                        Image(systemName: "plus")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(AiRedesignPalette.card))
                            .overlay(Circle().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)

                    Button {
                        removeIngredient(id: item.id)
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.coralPillFg)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(AiRedesignPalette.coralPillBg))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
    }

    private func adjustIngredientGrams(id: String, delta: Double) {
        guard let idx = ingredientsDraft.firstIndex(where: { $0.id == id }) else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        ingredientsDraft[idx].grams = max(5, min(2000, ingredientsDraft[idx].grams + delta))
        baselineIngredients = ingredientsDraft
        activePortionScale = 1.0
        recalculateFieldsFromIngredients()
    }

    private func removeIngredient(id: String) {
        UISelectionFeedbackGenerator().selectionChanged()
        ingredientsDraft.removeAll { $0.id == id }
        baselineIngredients = ingredientsDraft
        activePortionScale = 1.0
        if !ingredientsDraft.isEmpty {
            recalculateFieldsFromIngredients()
        } else {
            // Reset numeric totals cleanly when the last ingredient is removed so stale macros don't linger
            kcalDraft = "0"
            proteinDraft = "0"
            carbsDraft = "0"
            fatDraft = "0"
            caffeineDraft = "0"
            alcoholDraft = "0"
            calciumDraft = "0"
            fiberDraft = nil
            sugarDraft = nil
            sodiumDraft = nil
            potassiumDraft = nil
            magnesiumDraft = nil
            ironDraft = nil
            vitaminDDraft = nil
            omega3Draft = nil
        }
    }

    private func applyPortionMultiplier(_ mult: Double) {
        guard !baselineIngredients.isEmpty else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        activePortionScale = mult
        ingredientsDraft = baselineIngredients.map { item in
            var copy = item
            copy.grams = max(1.0, (item.grams * mult).rounded())
            return copy
        }
        recalculateFieldsFromIngredients()
    }

    private func addQuickIngredientFromSpanishDB() {
        let q = quickAddIngredientText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let parsed = SpanishNutritionDatabase.estimateMealFromText(q, hasPhoto: false, savedFoods: store.savedFoodsLibrary)
        if !parsed.ingredients.isEmpty {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            ingredientsDraft.append(contentsOf: parsed.ingredients)
            baselineIngredients = ingredientsDraft
            activePortionScale = 1.0
            quickAddIngredientText = ""
            quickAddFeedback = nil
            showQuickAddIngredient = false
            recalculateFieldsFromIngredients()
        } else {
            quickAddFeedback = "No se encontró «\(q)» en la base rápida. Prueba con un nombre más simple (ej. «1 huevo» o «10g aceite»)."
        }
    }

    private func applyClarification(prompt: MealClarificationPrompt, option: MealClarificationOption) {
        clarificationsDraft.removeAll { $0.id == prompt.id }
        if let addItem = option.addIngredient {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            ingredientsDraft.append(addItem)
            baselineIngredients = ingredientsDraft
            activePortionScale = 1.0
            recalculateFieldsFromIngredients()
            return
        }
        if let mult = option.portionMultiplier {
            applyPortionMultiplier(mult)
            return
        }
        let lowLabel = SpanishNutritionDatabase.normalize(option.label)
        if lowLabel == "sin aceite" || lowLabel == "ninguno" || lowLabel == "sin salsa" {
            UISelectionFeedbackGenerator().selectionChanged()
            return
        }
        runRefinement(instruction: "\(prompt.question) -> \(option.instruction)")
    }

    private func recalculateFieldsFromIngredients() {
        guard !ingredientsDraft.isEmpty else { return }
        let grounded = ingredientsDraft.filter { ($0.dbSource ?? "IA") != "IA" && ($0.dbSource ?? "") != "Estimación" }.count
        let est = SpanishNutritionDatabase.aggregateIngredients(
            ingredientsDraft,
            baseTitle: titleDraft,
            baseEmoji: emojiDraft,
            aiQualityScore: nil,
            aiFactors: nil,
            summary: aiFeedbackText ?? "Totales recalculados desde los ingredientes editados.",
            usedLiveAI: lastEstimate?.usedLiveAI ?? false,
            modelUsed: lastEstimate?.modelUsed ?? "BD ES",
            confidence: grounded >= max(ingredientsDraft.count / 2, 1) ? .high : (confidenceDraft ?? .medium),
            scaleReference: scaleReferenceDraft,
            clarifications: clarificationsDraft,
            detectedMode: lastEstimate?.detectedMode ?? "plate",
            groundedCount: grounded
        )
        applyAnalyzedEstimate(est, preserveClarifications: true, resetBaseline: false)
    }

    private func applyAnalyzedEstimate(_ est: AnalyzedMealEstimate, preserveClarifications: Bool = false, resetBaseline: Bool = true) {
        lastEstimate = est
        titleDraft = est.title
        emojiDraft = est.emoji
        kcalDraft = "\(est.kcal)"
        proteinDraft = "\(est.proteinG)"
        carbsDraft = "\(est.carbsG)"
        fatDraft = "\(est.fatG)"
        qualityDraft = Double(est.qualityScore)
        caffeineDraft = "\(Int(est.caffeineMg.rounded()))"
        alcoholDraft = est.alcoholDrinks > 0 ? String(format: "%.1f", est.alcoholDrinks) : "0"
        calciumDraft = "\(Int(est.calciumMg.rounded()))"
        fiberDraft = est.fiberG > 0 ? est.fiberG : nil
        sugarDraft = est.sugarG > 0 ? est.sugarG : nil
        sodiumDraft = est.sodiumMg > 0 ? est.sodiumMg : nil
        potassiumDraft = est.potassiumMg > 0 ? est.potassiumMg : nil
        magnesiumDraft = est.magnesiumMg > 0 ? est.magnesiumMg : nil
        ironDraft = est.ironMg > 0 ? est.ironMg : nil
        vitaminDDraft = est.vitaminDMcg > 0 ? est.vitaminDMcg : nil
        omega3Draft = est.omega3G > 0 ? est.omega3G : nil
        computedFactors = est.qualityFactors
        aiFeedbackText = est.aiSummary
        aiModelBadge = est.usedLiveAI ? "✓ \(est.modelUsed)" : est.modelUsed
        ingredientsDraft = est.ingredients
        if resetBaseline {
            baselineIngredients = est.ingredients
            activePortionScale = 1.0
        }
        if !preserveClarifications {
            clarificationsDraft = est.clarifications
        }
        confidenceDraft = est.confidence
        scaleReferenceDraft = est.scaleReference
        groundedCountDraft = est.groundedCount
        atwaterAdjustedDraft = est.atwaterAdjusted
        consensusAgreementDraft = est.consensusAgreementPct
    }

    private func numericField(_ label: String, text: Binding<String>, accent: Color, decimal: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(ImprovingFont.caption(11)).foregroundColor(accent)
            TextField("0", text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .keyboardDoneToolbar()
                .font(ImprovingFont.cardTitle(15))
                .monospacedDigit()
                .foregroundColor(BevelColors.textPrimary)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
        }
    }

    private func populateInitialFields() {
        let nowFmt = AppFormatters.hhmm
        if let m = existingMeal {
            titleDraft = m.title
            emojiDraft = m.emoji ?? GeminiCoachService.inferEmoji(forTitle: m.title)
            timeDraft = m.timeLabel
            kcalDraft = "\(m.kcal)"
            proteinDraft = "\(m.proteinG)"
            carbsDraft = "\(m.carbsG)"
            fatDraft = "\(m.fatG)"
            qualityDraft = Double(m.qualityScore)
            caffeineDraft = m.caffeineMg.map { "\(Int($0.rounded()))" } ?? "0"
            alcoholDraft = m.alcoholDrinks.map { String(format: "%.1f", $0) } ?? "0"
            calciumDraft = m.calciumMg.map { "\(Int($0.rounded()))" } ?? "0"
            fiberDraft = m.fiberG
            sugarDraft = m.sugarG
            sodiumDraft = m.sodiumMg
            potassiumDraft = m.potassiumMg
            magnesiumDraft = m.magnesiumMg
            ironDraft = m.ironMg
            vitaminDDraft = m.vitaminDMcg
            omega3Draft = m.omega3G
            aiFeedbackText = m.aiNotes
            isFavoriteDraft = m.isFavorite
            computedFactors = m.qualityFactors
            if let savedItems = m.ingredients, !savedItems.isEmpty {
                ingredientsDraft = savedItems
                baselineIngredients = savedItems
            }
            if let photoName = m.photoFilename, !photoName.isEmpty {
                Task {
                    let loaded: (UIImage, Data)? = await Task.detached(priority: .userInitiated) {
                        guard let rawData = MealPhotoStorage.loadPhotoData(filename: photoName),
                              let img = UIImage(data: rawData) else { return nil }
                        let ready = img.preparingForDisplay() ?? img
                        return (ready, rawData)
                    }.value
                    if let (img, rawData) = loaded, capturedImages.isEmpty {
                        capturedImages = [img]
                        capturedJpegs = [rawData]
                        capturedDepths = [nil]
                    }
                }
            }
        } else {
            timeDraft = nowFmt.string(from: Date())
        }
    }

    private func runMultimodalAnalysis() {
        isAnalyzingAI = true
        let desc = naturalDescription
        let imgs = capturedImages
        let existingVision = visionPreprocess
        let existingDishware = matchedDishware
        let existingJpegs = capturedJpegs
        let bestDepth = resolvedBestDepthMetrics
        let useProConsensus = store.isAIEnabled && maxPrecisionPro
        let savedFoods = store.savedFoodsLibrary
        let implicitCtx = ImplicitMealContextBuilder.buildContext(mealsByDate: store.mealsByDate)
        let key = store.effectiveCloudAIAllowed ? store.geminiApiKey : ""
        let model = store.selectedGeminiModel
        let allowCloud = store.effectiveCloudAIAllowed
        let allowKeyless = store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback

        Task {
            // Guarantee on-device Vision preprocess + personal dishware match finished before hitting Gemini
            let vision: MealVisionPreprocessResult?
            let dishware: SavedDishwareProfile?
            let finalJpegs: [Data]
            if !imgs.isEmpty && existingVision == nil {
                async let vTask = MealVisionPreprocessor.analyze(images: imgs)
                async let dwTask = DishwareCalibrationStore.matchDishware(in: imgs)
                let (v, dw) = await (vTask, dwTask)
                vision = v
                dishware = existingDishware ?? dw?.profile
                let maxDim: CGFloat = v.isNutritionLabel ? 1536 : 1280
                let quality: CGFloat = v.isNutritionLabel ? 0.86 : 0.82
                finalJpegs = imgs.compactMap { MealPhotoStorage.prepareJpegData(from: $0, maxDimension: maxDim, quality: quality) }
            } else {
                vision = existingVision
                dishware = existingDishware
                finalJpegs = existingJpegs
            }

            let est: AnalyzedMealEstimate
            if !allowCloud || !AppDistributionChannel.supportsCloudGemini || store.coachAIEngine == .appleIntelligence {
                est = await AppleIntelligenceCoachService.shared.analyzeMealOnDevice(
                    descriptionText: desc,
                    visionPreprocess: vision,
                    savedFoodsContext: savedFoods,
                    refinementPrevious: nil,
                    refinementInstruction: nil
                )
            } else {
                est = await GeminiCoachService.shared.analyzeMealWithAI(
                    descriptionText: desc,
                    jpegImagesData: finalJpegs,
                    visionPreprocess: vision,
                    savedFoodsContext: savedFoods,
                    refinementPrevious: nil,
                    refinementInstruction: nil,
                    depthMetrics: bestDepth,
                    matchedDishware: dishware,
                    implicitContext: implicitCtx,
                    maxPrecisionPro: useProConsensus,
                    apiKey: key,
                    selectedModel: model,
                    allowCloudAI: allowCloud,
                    allowKeylessFallback: allowKeyless
                )
            }
            await MainActor.run {
                if let v = vision { visionPreprocess = v }
                if let dw = dishware { matchedDishware = dw }
                isAnalyzingAI = false
                applyAnalyzedEstimate(est)
            }
        }
    }

    private func runRefinement(instruction: String) {
        let baseEstimate: AnalyzedMealEstimate = lastEstimate ?? AnalyzedMealEstimate(
            title: titleDraft.isEmpty ? "Plato" : titleDraft,
            emoji: emojiDraft,
            kcal: Int(kcalDraft) ?? 0,
            proteinG: Int(proteinDraft) ?? 0,
            carbsG: Int(carbsDraft) ?? 0,
            fatG: Int(fatDraft) ?? 0,
            caffeineMg: Double(caffeineDraft) ?? 0,
            alcoholDrinks: Double(alcoholDraft) ?? 0,
            calciumMg: Double(calciumDraft) ?? 0,
            qualityScore: Int(qualityDraft.rounded()),
            aiSummary: aiFeedbackText ?? "",
            usedLiveAI: false,
            modelUsed: aiModelBadge ?? "IA",
            ingredients: ingredientsDraft
        )
        var snapshot = baseEstimate
        snapshot.ingredients = ingredientsDraft
        snapshot.kcal = Int(kcalDraft) ?? baseEstimate.kcal
        snapshot.proteinG = Int(proteinDraft) ?? baseEstimate.proteinG
        snapshot.carbsG = Int(carbsDraft) ?? baseEstimate.carbsG
        snapshot.fatG = Int(fatDraft) ?? baseEstimate.fatG

        isAnalyzingAI = true
        let jpegs = capturedJpegs
        let vision = visionPreprocess
        let bestDepth = resolvedBestDepthMetrics
        let dishware = matchedDishware
        let savedFoods = store.savedFoodsLibrary
        let implicitCtx = ImplicitMealContextBuilder.buildContext(mealsByDate: store.mealsByDate)
        let key = store.effectiveCloudAIAllowed ? store.geminiApiKey : ""
        let model = store.selectedGeminiModel
        let allowCloud = store.effectiveCloudAIAllowed
        let allowKeyless = store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback

        Task {
            let est: AnalyzedMealEstimate
            if !allowCloud || !AppDistributionChannel.supportsCloudGemini || store.coachAIEngine == .appleIntelligence {
                est = await AppleIntelligenceCoachService.shared.analyzeMealOnDevice(
                    descriptionText: naturalDescription,
                    visionPreprocess: vision,
                    savedFoodsContext: savedFoods,
                    refinementPrevious: snapshot,
                    refinementInstruction: instruction
                )
            } else {
                est = await GeminiCoachService.shared.analyzeMealWithAI(
                    descriptionText: naturalDescription,
                    jpegImagesData: jpegs,
                    visionPreprocess: vision,
                    savedFoodsContext: savedFoods,
                    refinementPrevious: snapshot,
                    refinementInstruction: instruction,
                    depthMetrics: bestDepth,
                    matchedDishware: dishware,
                    implicitContext: implicitCtx,
                    maxPrecisionPro: false,
                    apiKey: key,
                    selectedModel: model,
                    allowCloudAI: allowCloud,
                    allowKeylessFallback: allowKeyless
                )
            }
            await MainActor.run {
                isAnalyzingAI = false
                applyAnalyzedEstimate(est)
            }
        }
    }

    private func saveCurrentMeal() {
        let cleanTitle: String = {
            let t = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty { return t }
            let d = naturalDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            return d.isEmpty ? "Comida registrada" : String(d.prefix(54))
        }()
        let cleanTime = timeDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Hoy" : timeDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = max(0, Int(proteinDraft) ?? 0)
        let c = max(0, Int(carbsDraft) ?? 0)
        let f = max(0, Int(fatDraft) ?? 0)
        var kcal = max(0, Int(kcalDraft) ?? 0)
        if kcal == 0 && (p + c + f) > 0 {
            kcal = p * 4 + c * 4 + f * 9
        }
        let caff = max(0, Double(caffeineDraft.replacingOccurrences(of: ",", with: ".")) ?? 0)
        let alc = max(0, Double(alcoholDraft.replacingOccurrences(of: ",", with: ".")) ?? 0)
        let calc = max(0, Double(calciumDraft.replacingOccurrences(of: ",", with: ".")) ?? 0)
        let hasAnyName = !titleDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !naturalDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if kcal == 0 && p == 0 && c == 0 && f == 0 && caff == 0 && alc == 0 && calc == 0 && !hasAnyName {
            saveValidationError = "Introduce el nombre o algún dato nutricional antes de guardar."
            return
        }
        saveValidationError = nil
        let qScore = Int(qualityDraft.rounded())

        var savedFilename: String? = existingMeal?.photoFilename
        if removedExistingPhoto {
            MealPhotoStorage.deletePhoto(filename: existingMeal?.photoFilename)
            savedFilename = nil
        } else if let jpg = capturedJpegs.first, !jpg.isEmpty {
            savedFilename = MealPhotoStorage.savePhotoData(jpg, existingFilename: existingMeal?.photoFilename)
        }

        let finalEmoji = emojiDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? GeminiCoachService.inferEmoji(forTitle: cleanTitle)
            : String(emojiDraft.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2))

        let finalFactors = computedFactors ?? GeminiCoachService.inferQualityFactors(
            title: cleanTitle,
            qualityScore: qScore,
            alcoholDrinks: alc
        )

        let item = NutritionMealItem(
            id: existingMeal?.id ?? UUID().uuidString,
            title: cleanTitle,
            timeLabel: cleanTime,
            kcal: kcal,
            proteinG: p,
            carbsG: c,
            fatG: f,
            qualityScore: qScore,
            caffeineMg: caff > 0 ? caff : nil,
            alcoholDrinks: alc > 0 ? alc : nil,
            calciumMg: calc > 0 ? calc : nil,
            fiberG: fiberDraft,
            sugarG: sugarDraft,
            sodiumMg: sodiumDraft,
            potassiumMg: potassiumDraft,
            magnesiumMg: magnesiumDraft,
            ironMg: ironDraft,
            vitaminDMcg: vitaminDDraft,
            omega3G: omega3Draft,
            aiNotes: aiFeedbackText,
            photoFilename: savedFilename,
            emoji: finalEmoji,
            qualityFactors: finalFactors,
            isFavorite: isFavoriteDraft,
            ingredients: ingredientsDraft.isEmpty ? nil : ingredientsDraft
        )
        store.saveMeal(item)
        if isFavoriteDraft {
            store.saveFoodToLibrary(SavedFoodLibraryItem(
                id: "fav_\(item.id)",
                kind: .favorite,
                emoji: finalEmoji,
                title: cleanTitle,
                kcal: kcal,
                proteinG: p,
                carbsG: c,
                fatG: f,
                qualityScore: qScore,
                caffeineMg: item.caffeineMg,
                alcoholDrinks: item.alcoholDrinks,
                calciumMg: item.calciumMg,
                qualityFactors: finalFactors
            ))
        } else if existingMeal?.isFavorite == true {
            let normTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let matchingIds = store.savedFoodsLibrary.filter { lib in
                lib.id == "fav_\(item.id)"
                    || (lib.kind == .favorite
                        && lib.title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == normTitle
                        && lib.kcal == item.kcal)
            }.map(\.id)
            for mid in matchingIds {
                store.removeFoodFromLibrary(id: mid)
            }
        }
        onClose()
    }
}

// MARK: - N3. OpenFoodFacts Barcode Scanner Sheet (Native AVFoundation + Gram Scaler + Zero API Key!)

struct BarcodeScannerSheet: View {
    let onApplyEstimate: (AnalyzedMealEstimate) -> Void
    var onSwitchToLabelCamera: (() -> Void)? = nil
    let onClose: () -> Void

    @State private var isTorchOn: Bool = false
    @State private var manualCode: String = ""
    @State private var isLookingUp: Bool = false
    @State private var cameraNotice: String? = nil
    @State private var errorText: String? = nil
    @State private var foundProduct: BarcodeProductResult? = nil
    @State private var gramsAmount: Double = 100.0

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Live Camera Viewfinder with Laser Guide
                    ZStack(alignment: .bottomTrailing) {
                        BarcodeScannerCameraView(
                            isTorchOn: isTorchOn,
                            isPaused: foundProduct != nil || isLookingUp,
                            onCodeDetected: { code in
                                manualCode = code
                                lookupBarcode(code)
                            },
                            onCameraUnavailable: { notice in
                                cameraNotice = notice
                            }
                        )
                        .frame(height: 240)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .strokeBorder(BevelColors.cardBorder, lineWidth: 1)
                        )
                        .overlay {
                            if let notice = cameraNotice {
                                VStack(spacing: 8) {
                                    Image(systemName: "barcode.viewfinder")
                                        .font(.system(size: 32))
                                        .foregroundColor(BevelColors.textSecondary)
                                    Text(notice)
                                        .font(ImprovingFont.caption(12.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                        .multilineTextAlignment(.center)
                                        .padding(.horizontal, 24)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                                .background(BevelColors.card)
                                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            } else {
                                RoundedRectangle(cornerRadius: 12)
                                    .stroke(BevelColors.greenPrimary.opacity(0.9), lineWidth: 2)
                                    .frame(width: 220, height: 100)
                                    .overlay(
                                        Rectangle()
                                            .fill(BevelColors.greenPrimary.opacity(0.65))
                                            .frame(height: 1.5)
                                    )
                            }
                        }

                        if cameraNotice == nil {
                            Button {
                                isTorchOn.toggle()
                            } label: {
                                Image(systemName: isTorchOn ? "flashlight.on.fill" : "flashlight.off.fill")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(isTorchOn ? .black : .white)
                                    .frame(width: 38, height: 38)
                                    .background(Circle().fill(isTorchOn ? BevelColors.amberStart : Color.black.opacity(0.65)))
                            }
                            .padding(12)
                        }
                    }

                    // Manual EAN Input Fallback
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("CÓDIGO DE BARRAS (OPENFOODFACTS GRATIS)")
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(BevelColors.textMuted)
                            HStack(spacing: 8) {
                TextField("Ej: 8410076472106", text: $manualCode)
                    .keyboardType(.numberPad)
                    .keyboardDoneToolbar()
                                    .font(ImprovingFont.cardTitle(15))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                                Button {
                                    lookupBarcode(manualCode)
                                } label: {
                                    if isLookingUp {
                                        ProgressView().tint(.white)
                                            .frame(width: 78, height: 40)
                                            .background(Capsule().fill(BevelColors.indigoEnd))
                                    } else {
                                        Text("Buscar")
                                            .font(ImprovingFont.cardTitle(13.5))
                                            .foregroundColor(.white)
                                            .frame(width: 78, height: 40)
                                            .background(Capsule().fill(BevelColors.indigoEnd))
                                    }
                                }
                                .disabled(isLookingUp || manualCode.trimmingCharacters(in: .whitespaces).isEmpty)
                            }

                            if let err = errorText {
                                Text(err)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.amberStart)
                                if let onSwitch = onSwitchToLabelCamera {
                                    Button {
                                        onSwitch()
                                    } label: {
                                        Label("Fotografiar tabla nutricional (OCR)", systemImage: "doc.text.viewfinder")
                                            .font(ImprovingFont.caption(12.5))
                                            .fontWeight(.bold)
                                            .foregroundColor(.white)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 10)
                                            .background(Capsule().fill(BevelColors.emeraldEnd))
                                    }
                                    .padding(.top, 4)
                                }
                            }
                        }
                        .padding(14)
                    }

                    // Found Product Preview & Portion Adjuster
                    if let prod = foundProduct {
                        let est = prod.toMealEstimate(grams: gramsAmount)
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack(alignment: .top, spacing: 10) {
                                    Text(est.emoji)
                                        .font(.system(size: 28))
                                        .frame(width: 44, height: 44)
                                        .background(Circle().fill(BevelColors.cardSubtle))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(prod.displayTitle)
                                            .font(ImprovingFont.cardTitle(15.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                        HStack(spacing: 8) {
                                            Text("Calidad \(est.qualityScore)/100")
                                                .font(ImprovingFont.caption(12))
                                                .fontWeight(.bold)
                                                .foregroundColor(est.qualityScore >= 70 ? BevelColors.greenPrimary : BevelColors.amberStart)
                                            if let ns = prod.nutriscoreGrade?.uppercased(), !ns.isEmpty {
                                                Text("Nutri-Score \(ns)")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .fontWeight(.semibold)
                                                    .foregroundColor(BevelColors.skyBlue)
                                            }
                                            if let sz = prod.servingSizeLabel, !sz.isEmpty {
                                                Text("Porción: \(sz)")
                                                    .font(ImprovingFont.caption(11.5))
                                                    .foregroundColor(BevelColors.textMuted)
                                            }
                                        }
                                    }
                                    Spacer()
                                }

                                // Portion Gram Control
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text("Cantidad consumida")
                                            .font(ImprovingFont.caption(12.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                        Spacer()
                                        Text("\(Int(gramsAmount.rounded())) g")
                                            .font(ImprovingFont.cardTitle(16))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textPrimary)
                                    }
                                    HStack(spacing: 8) {
                                        ForEach([30.0, 50.0, 100.0, 150.0, 200.0], id: \.self) { preset in
                                            Button("\(Int(preset))g") {
                                                UISelectionFeedbackGenerator().selectionChanged()
                                                gramsAmount = preset
                                            }
                                            .font(ImprovingFont.caption(12))
                                            .fontWeight(.bold)
                                            .foregroundColor(abs(gramsAmount - preset) < 1 ? .white : BevelColors.textSecondary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 7)
                                            .background(Capsule().fill(abs(gramsAmount - preset) < 1 ? BevelColors.indigoEnd : BevelColors.cardSubtle))
                                        }
                                    }
                                    let minSliderG = min(10.0, max(5.0, prod.defaultGrams))
                                    let maxSliderG = max(500.0, ceil(max(gramsAmount, prod.defaultGrams) / 50.0) * 50.0)
                                    Slider(value: $gramsAmount, in: minSliderG...maxSliderG, step: 5)
                                        .tint(BevelColors.greenPrimary)
                                }

                                // Scaled Macros Grid
                                HStack(spacing: 8) {
                                    macroPill("kcal", val: "\(est.kcal)", color: BevelColors.textPrimary)
                                    macroPill("Grasa", val: "\(est.fatG)g", color: NutritionPalette.fatBlue)
                                    macroPill("Carbos", val: "\(est.carbsG)g", color: NutritionPalette.carbsAmber)
                                    macroPill("Prot", val: "\(est.proteinG)g", color: NutritionPalette.proteinPink)
                                }

                                Button {
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    onApplyEstimate(est)
                                } label: {
                                    Text("Usar este producto (\(est.kcal) kcal)")
                                        .font(ImprovingFont.cardTitle(15))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Capsule().fill(BevelColors.emeraldEnd))
                                }

                                Button {
                                    UISelectionFeedbackGenerator().selectionChanged()
                                    foundProduct = nil
                                    manualCode = ""
                                    errorText = nil
                                } label: {
                                    Label("Escanear otro producto", systemImage: "barcode.viewfinder")
                                        .font(ImprovingFont.caption(13))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.skyBlue)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                }
                            }
                            .padding(16)
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Escanear código de barras")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cerrar", action: onClose)
                }
            }
        }
    }

    private func lookupBarcode(_ raw: String) {
        guard !isLookingUp else { return }
        isLookingUp = true
        errorText = nil
        Task {
            let res = await OpenFoodFactsService.lookupProduct(barcode: raw)
            await MainActor.run {
                isLookingUp = false
                if let p = res.product {
                    foundProduct = p
                    gramsAmount = min(max(p.defaultGrams, 5.0), 1000.0)
                    errorText = nil
                } else {
                    foundProduct = nil
                    errorText = res.errorMessage
                }
            }
        }
    }

    private func macroPill(_ label: String, val: String, color: Color) -> some View {
        VStack(spacing: 2) {
            Text(val).font(ImprovingFont.cardTitle(15)).monospacedDigit().foregroundColor(color)
            Text(label).font(ImprovingFont.caption(10.5)).foregroundColor(BevelColors.textMuted)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
    }
}
