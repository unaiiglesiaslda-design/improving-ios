import SwiftUI
import PhotosUI
import PDFKit
import UniformTypeIdentifiers
import UIKit

// MARK: - P2. Dedicated Body Composition & Blood Pressure History Detail Screen

struct BodyCompositionDetailScreen: View {
    var store: ImprovingStore
    let kind: BodyCompositionMetricKind
    let onBack: () -> Void

    @State private var selectedRange: String = "30 d"
    @State private var windowOffset: Int = 0
    @State private var showManualScaleSheet: Bool = false

    private let ranges = ["30 d", "3 M", "6 M", "1 A"]

    private func spanDays(for range: String) -> Int {
        switch range {
        case "30 d": return 30
        case "3 M": return 90
        case "6 M": return 180
        default: return 365
        }
    }

    var body: some View {
        let span = spanDays(for: selectedRange)
        let series = store.bodyMetricSeries(for: kind, spanDays: span, windowPageOffset: windowOffset)
        let entries = store.bodyMetricHistoryEntries(for: kind, limit: 30)
        let realVals = series.realPoints
        let avgVal: Double? = realVals.isEmpty ? nil : (realVals.reduce(0, +) / Double(realVals.count))
        let minVal: Double? = realVals.min()
        let maxVal: Double? = realVals.max()
        let deltaVal: Double? = {
            guard realVals.count >= 2, let first = realVals.first, let last = realVals.last else { return nil }
            return last - first
        }()

        let latestText: String = {
            switch kind {
            case .weight:
                return store.latestBodyWeightKg.map { String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), $0) } ?? "--"
            case .bodyFat:
                return store.latestBodyFatPct.map { String(format: "%.1f %%", locale: Locale(identifier: "es_ES"), $0) } ?? "--"
            case .leanMass:
                return store.latestLeanMassKg.map { String(format: "%.1f kg", locale: Locale(identifier: "es_ES"), $0) } ?? "--"
            case .bloodPressure:
                return store.latestBloodPressure.map { "\($0.sys)/\($0.dia) mmHg" } ?? "--"
            }
        }()

        VStack(spacing: 0) {
            DetailSheetHeader(
                title: kind.rawValue,
                onBack: onBack,
                rightSystemIcon: "plus",
                onRightAction: { showManualScaleSheet = true }
            )

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Range selector pills
                    HStack(spacing: 8) {
                        ForEach(ranges, id: \.self) { r in
                            Button {
                                UISelectionFeedbackGenerator().selectionChanged()
                                selectedRange = r
                                windowOffset = 0
                            } label: {
                                Text(r)
                                    .font(ImprovingFont.caption(12.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(selectedRange == r ? .white : BevelColors.textSecondary)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 8)
                                    .background(Capsule().fill(selectedRange == r ? kind.accentColor : BevelColors.card))
                            }
                        }
                    }

                    // Hero Value & Paginated Chart Card
                    BevelCard(cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("ÚLTIMA LECTURA")
                                        .font(ImprovingFont.microLabel(10.5))
                                        .foregroundColor(BevelColors.textMuted)
                                    Text(latestText)
                                        .font(ImprovingFont.displayLarge(30))
                                        .monospacedDigit()
                                        .foregroundColor(BevelColors.textPrimary)
                                }
                                Spacer()
                                if let delta = deltaVal {
                                    let fmt = String(format: "%+.1f %@", locale: Locale(identifier: "es_ES"), delta, kind.unit)
                                    Text(fmt)
                                        .font(ImprovingFont.caption(12.5))
                                        .fontWeight(.bold)
                                        .foregroundColor(kind.accentColor)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(kind.accentColor.opacity(0.16)))
                                }
                            }

                            HStack {
                                Button {
                                    if series.canStepBackward { windowOffset += 1 }
                                } label: {
                                    Image(systemName: "chevron.left")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(series.canStepBackward ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.3))
                                }
                                .disabled(!series.canStepBackward)
                                Spacer()
                                Text(series.windowRangeLabel)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Button {
                                    if series.canStepForward { windowOffset = max(0, windowOffset - 1) }
                                } label: {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .bold))
                                        .foregroundColor(series.canStepForward ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.3))
                                }
                                .disabled(!series.canStepForward)
                            }

                            if realVals.count >= 2 {
                                TrendSparklineWithBand(
                                    optionalPoints: series.values,
                                    lineColor: kind.accentColor,
                                    fillUnder: true,
                                    showGlowDot: true
                                )
                                .frame(height: 150)
                            } else {
                                Text("Registra al menos 2 mediciones en esta ventana para dibujar la curva de tendencia.")
                                    .font(ImprovingFont.body(13))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 90, alignment: .center)
                            }

                            HStack(spacing: 10) {
                                statChip("Media", val: avgVal.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                                statChip("Mínimo", val: minVal.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                                statChip("Máximo", val: maxVal.map { String(format: "%.1f", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                            }
                        }
                        .padding(16)
                    }

                    // Explanation Card
                    BevelCard(cornerRadius: 18) {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: kind.systemIcon)
                                .font(.system(size: 16))
                                .foregroundColor(kind.accentColor)
                            Text(kind.explanation)
                                .font(ImprovingFont.body(13))
                                .foregroundColor(BevelColors.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(14)
                    }

                    // Quick Log CTA
                    Button { showManualScaleSheet = true } label: {
                        Label("Añadir medición manual", systemImage: "plus.circle.fill")
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                    }

                    // Recorded History List
                    Text("Mediciones registradas")
                        .font(ImprovingFont.sectionTitle(17))
                        .foregroundColor(BevelColors.textPrimary)

                    if entries.isEmpty {
                        BevelCard(cornerRadius: 18) {
                            Text("Todavía no hay registros para \(kind.rawValue.lowercased()). Pulsa «Añadir medición manual» o sincroniza tu báscula en Apple Salud.")
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textSecondary)
                                .padding(16)
                        }
                    } else {
                        BevelCard(cornerRadius: 20) {
                            VStack(spacing: 0) {
                                ForEach(Array(entries.enumerated()), id: \.offset) { idx, item in
                                    HStack {
                                        Text(item.dateIso)
                                            .font(ImprovingFont.caption(13))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textSecondary)
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 1) {
                                            Text(item.primary)
                                                .font(ImprovingFont.cardTitle(14.5))
                                                .monospacedDigit()
                                                .foregroundColor(BevelColors.textPrimary)
                                            if let sec = item.secondary {
                                                Text(sec)
                                                    .font(ImprovingFont.caption(11))
                                                    .foregroundColor(BevelColors.textMuted)
                                            }
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.vertical, 12)
                                    if idx < entries.count - 1 {
                                        Divider().background(BevelColors.divider).padding(.horizontal, 16)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 140)
            }
        }
        .background(BevelColors.canvas.ignoresSafeArea())
        .sheet(isPresented: $showManualScaleSheet) {
            ManualScaleLoggerSheet(store: store, onClose: { showManualScaleSheet = false })
        }
    }

    private func statChip(_ label: String, val: String) -> some View {
        VStack(spacing: 2) {
            Text(label).font(ImprovingFont.caption(11)).foregroundColor(BevelColors.textMuted)
            Text(val).font(ImprovingFont.cardTitle(15)).monospacedDigit().foregroundColor(BevelColors.textPrimary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
    }
}

// MARK: - N6A. Manual Scale & Blood Pressure Logger Sheet

struct ManualScaleLoggerSheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var date: Date = Date()
    @State private var weightText: String = ""
    @State private var fatText: String = ""
    @State private var leanText: String = ""
    @State private var sysText: String = ""
    @State private var diaText: String = ""

    private func parseDbl(_ s: String) -> Double? {
        Double(s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: "."))
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("BÁSCULA Y COMPOSICIÓN CORPORAL")
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(BevelColors.skyBlue)

                            DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: [.date])
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textPrimary)
                                .tint(BevelColors.emeraldEnd)
                                .environment(\.locale, Locale(identifier: "es_ES"))

                            rowField("Peso corporal (kg)", placeholder: "Ej: 71,4", text: $weightText, decimal: true)
                            rowField("Grasa corporal (%)", placeholder: "Opcional · Ej: 14,5", text: $fatText, decimal: true)
                            rowField("Masa magra (kg)", placeholder: "Auto si pones peso + grasa", text: $leanText, decimal: true)
                        }
                        .padding(16)
                    }

                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("TENSIÓN ARTERIAL (OPCIONAL)")
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(BevelColors.coralHigh)

                            HStack(spacing: 10) {
                                rowField("Sistólica", placeholder: "118", text: $sysText, decimal: false)
                                rowField("Diastólica", placeholder: "76", text: $diaText, decimal: false)
                            }
                        }
                        .padding(16)
                    }

                    Button {
                        let w = parseDbl(weightText)
                        let f = parseDbl(fatText)
                        let l = parseDbl(leanText)
                        let s = Int(sysText.trimmingCharacters(in: .whitespaces))
                        let d = Int(diaText.trimmingCharacters(in: .whitespaces))
                        guard w != nil || f != nil || l != nil || (s != nil && d != nil) else { return }
                        store.logManualScaleReading(
                            date: date,
                            weightKg: w,
                            bodyFatPct: f,
                            leanMassKg: l,
                            systolicBp: s,
                            diastolicBp: d
                        )
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        onClose()
                    } label: {
                        Text("Guardar medición")
                            .font(ImprovingFont.cardTitle(15))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Registrar báscula")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Cerrar", action: onClose) }
            }
            .onAppear {
                if let w = store.latestBodyWeightKg {
                    weightText = String(format: "%.1f", w)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func rowField(_ label: String, placeholder: String, text: Binding<String>, decimal: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(ImprovingFont.caption(12)).foregroundColor(BevelColors.textSecondary)
            TextField(placeholder, text: text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .keyboardDoneToolbar()
                .font(ImprovingFont.cardTitle(15))
                .monospacedDigit()
                .foregroundColor(BevelColors.textPrimary)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
        }
    }
}

// MARK: - N6B. Blood Test / Lab Report AI Scanner Sheet (Photo or PDF via PDFKit + Gemini Vision!)

struct LabReportScannerSheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var selectedPhotoItem: PhotosPickerItem? = nil
    @State private var showPdfImporter: Bool = false
    @State private var pageImages: [UIImage] = []
    @State private var pageJpegs: [Data] = []
    @State private var extractedPdfText: String = ""
    @State private var selectedSourceName: String = ""

    @State private var isAnalyzing: Bool = false
    @State private var errorMsg: String? = nil
    @State private var draftReport: LabReportRecord? = nil

    // Quick manual biomarker fields
    @State private var manualName: String = ""
    @State private var manualValue: String = ""
    @State private var manualUnit: String = "ng/mL"
    @State private var manualStatus: LabBiomarkerStatus = .normal

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 1. Upload Photo or PDF Card
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 7) {
                                Image(systemName: "doc.text.viewfinder")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(BevelColors.bioTeal)
                                Text(store.isAIEnabled ? "LECTOR DE ANALÍTICAS IA" : "IMPORTAR PDF DE ANALÍTICA (LOCAL)")
                                    .font(ImprovingFont.microLabel(11))
                                    .foregroundColor(BevelColors.bioTeal)
                            }

                            Text(
                                store.isAIEnabled
                                    ? "Sube una foto o el PDF de tu analítica de sangre para extraer Vitamina D, Ferritina, Glucosa, HbA1c, Colesterol, TSH, Testosterona y rangos óptimos."
                                    : "Importa un PDF con texto seleccionable de tu analítica para extraer valores en local, o añádelos manualmente abajo."
                            )
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(BevelColors.textSecondary)

                            HStack(spacing: 10) {
                                if store.isAIEnabled {
                                    PhotosPicker(selection: $selectedPhotoItem, matching: .images, photoLibrary: .shared()) {
                                        Label("Foto analítica", systemImage: "photo.on.rectangle")
                                            .font(ImprovingFont.caption(13))
                                            .fontWeight(.semibold)
                                            .foregroundColor(BevelColors.textPrimary)
                                            .frame(maxWidth: .infinity)
                                            .padding(.vertical, 11)
                                            .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                                    }
                                }

                                Button { showPdfImporter = true } label: {
                                    Label("Importar PDF", systemImage: "doc.richtext.fill")
                                        .font(ImprovingFont.caption(13))
                                        .fontWeight(.semibold)
                                        .foregroundColor(BevelColors.textPrimary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 11)
                                        .background(RoundedRectangle(cornerRadius: 12).fill(BevelColors.cardSubtle))
                                }
                            }

                            if !selectedSourceName.isEmpty {
                                HStack(spacing: 8) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundColor(BevelColors.greenPrimary)
                                    Text(selectedSourceName)
                                        .font(ImprovingFont.caption(12.5))
                                        .foregroundColor(BevelColors.textPrimary)
                                        .lineLimit(1)
                                    Spacer()
                                }
                            }

                            if let firstImg = pageImages.first {
                                Image(uiImage: firstImg)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 140)
                                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }

                            let canRunExtraction = store.isAIEnabled
                                ? (!pageJpegs.isEmpty || !extractedPdfText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                                : !extractedPdfText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            Button { runLabExtraction() } label: {
                                HStack(spacing: 8) {
                                    if isAnalyzing {
                                        ProgressView().tint(.white)
                                        Text(store.isAIEnabled ? "Extrayendo biomarcadores…" : "Leyendo PDF en local…")
                                    } else {
                                        Image(systemName: store.isAIEnabled ? "sparkles" : "doc.text.magnifyingglass")
                                        Text(store.isAIEnabled ? "Analizar analítica con IA" : "Extraer biomarcadores del PDF")
                                    }
                                }
                                .font(ImprovingFont.cardTitle(14))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(canRunExtraction ? BevelColors.indigoEnd : Color.gray.opacity(0.45)))
                            }
                            .disabled(isAnalyzing || !canRunExtraction)

                            if let err = errorMsg {
                                Text(err)
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.amberStart)
                            }
                        }
                        .padding(16)
                    }

                    // 2. Extracted Draft Review & Save
                    if let rep = draftReport {
                        BevelCard(cornerRadius: 20) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rep.title)
                                            .font(ImprovingFont.sectionTitle(16.5))
                                            .foregroundColor(BevelColors.textPrimary)
                                        Text("\(rep.dateIso) · \(rep.biomarkers.count) biomarcadores · \(rep.sourceLabel)")
                                            .font(ImprovingFont.caption(12))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    Spacer()
                                }

                                if !rep.summary.isEmpty {
                                    Text(rep.summary)
                                        .font(ImprovingFont.body(13))
                                        .foregroundColor(BevelColors.textSecondary)
                                }

                                ForEach(rep.biomarkers) { item in
                                    LabBiomarkerBarRow(item: item)
                                }

                                Button {
                                    store.saveLabReport(rep)
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    onClose()
                                } label: {
                                    Text("Guardar analítica en Biología (\(rep.biomarkers.count) marcadores)")
                                        .font(ImprovingFont.cardTitle(14.5))
                                        .foregroundColor(.white)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 13)
                                        .background(Capsule().fill(BevelColors.emeraldEnd))
                                }
                            }
                            .padding(16)
                        }
                    }

                    // 3. Quick Manual Biomarker Entry
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("AÑADIR BIOMARCADOR MANUAL")
                                .font(ImprovingFont.microLabel(10.5))
                                .foregroundColor(BevelColors.textMuted)

                            TextField("Ej: Vitamina D, Ferritina, Glucosa, TSH…", text: $manualName)
                                .font(ImprovingFont.body(14))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(10)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                            HStack(spacing: 8) {
                                TextField("Valor", text: $manualValue)
                                    .keyboardType(.decimalPad)
                                    .keyboardDoneToolbar()
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                                TextField("Unidad", text: $manualUnit)
                                    .font(ImprovingFont.body(14))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .frame(width: 96)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                                Picker("Estado", selection: $manualStatus) {
                                    ForEach(LabBiomarkerStatus.allCases, id: \.self) { st in
                                        Text(st.rawValue).tag(st)
                                    }
                                }
                                .pickerStyle(.menu)
                                .tint(manualStatus.color)
                            }

                            Button {
                                let cleanName = manualName.trimmingCharacters(in: .whitespacesAndNewlines)
                                guard !cleanName.isEmpty,
                                      let val = Double(manualValue.replacingOccurrences(of: ",", with: ".")) else { return }
                                let item = LabBiomarkerItem(
                                    id: UUID().uuidString,
                                    name: cleanName,
                                    value: val,
                                    unit: manualUnit.trimmingCharacters(in: .whitespacesAndNewlines),
                                    refMin: nil,
                                    refMax: nil,
                                    optimalMin: nil,
                                    optimalMax: nil,
                                    status: manualStatus,
                                    category: "Manual"
                                )
                                store.addManualBiomarker(item)
                                manualName = ""
                                manualValue = ""
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                onClose()
                            } label: {
                                Text("Guardar biomarcador manual")
                                    .font(ImprovingFont.cardTitle(14))
                                    .foregroundColor(.white)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 11)
                                    .background(Capsule().fill(BevelColors.floatingDarkButton))
                            }
                        }
                        .padding(16)
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle(store.isAIEnabled ? "Analítica de sangre IA" : "Analítica de sangre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Cerrar", action: onClose) }
            }
            .onChange(of: selectedPhotoItem) { _, item in
                guard let item else { return }
                Task {
                    guard let raw = try? await item.loadTransferable(type: Data.self) else { return }
                    let prepared: (UIImage, Data)? = await Task.detached(priority: .userInitiated) {
                        guard let img = UIImage(data: raw),
                              let jpg = MealPhotoStorage.prepareJpegData(from: img, maxDimension: 1500, quality: 0.82) else {
                            return nil
                        }
                        let preview = UIImage(data: jpg)?.preparingForDisplay() ?? img
                        return (preview, jpg)
                    }.value
                    if let (preview, jpg) = prepared {
                        pageImages = [preview]
                        pageJpegs = [jpg]
                        extractedPdfText = ""
                        selectedSourceName = "Foto cargada (1 página)"
                        errorMsg = nil
                    }
                }
            }
            .fileImporter(isPresented: $showPdfImporter, allowedContentTypes: [.pdf], allowsMultipleSelection: false) { result in
                switch result {
                case .success(let urls):
                    guard let url = urls.first else { return }
                    loadPdfDocument(url: url)
                case .failure(let err):
                    errorMsg = err.localizedDescription
                }
            }
        }
    }

    private func loadPdfDocument(url: URL) {
        selectedSourceName = "Cargando PDF…"
        errorMsg = nil
        Task.detached(priority: .userInitiated) {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let doc = PDFDocument(url: url) else {
                await MainActor.run {
                    selectedSourceName = ""
                    errorMsg = "No se pudo abrir el PDF seleccionado."
                }
                return
            }
            var imgs: [UIImage] = []
            var jpegs: [Data] = []
            var fullText = ""
            let pageCount = doc.pageCount
            let maxTextPages = min(pageCount, 30)
            let maxImagePages = min(pageCount, 6)
            for idx in 0..<maxTextPages {
                guard let page = doc.page(at: idx) else { continue }
                if let t = page.string, !t.isEmpty {
                    fullText += t + "\n"
                }
                if idx < maxImagePages {
                    let thumb = page.thumbnail(of: CGSize(width: 1100, height: 1500), for: .mediaBox)
                    imgs.append(thumb)
                    if let jpg = MealPhotoStorage.prepareJpegData(from: thumb, maxDimension: 1400, quality: 0.80) {
                        jpegs.append(jpg)
                    }
                }
            }
            let fileName = url.lastPathComponent
            let finalImgs = imgs
            let finalJpegs = jpegs
            let finalText = fullText
            await MainActor.run {
                pageImages = finalImgs
                pageJpegs = finalJpegs
                extractedPdfText = finalText
                selectedSourceName = "\(fileName) (\(pageCount) pág.)"
                errorMsg = nil
            }
        }
    }

    private func runLabExtraction() {
        isAnalyzing = true
        errorMsg = nil
        let jpegs = pageJpegs
        let pdfTxt = extractedPdfText
        let key = store.effectiveCloudAIAllowed ? store.geminiApiKey : ""
        let model = store.selectedGeminiModel
        let allowCloud = store.effectiveCloudAIAllowed
        let allowKeyless = store.coachAIEngine.allowsCloudGemini && store.allowKeylessAIFallback

        Task {
            let res = await GeminiCoachService.shared.analyzeLabReportWithAI(
                pageImagesData: jpegs,
                extractedPdfText: pdfTxt,
                apiKey: key,
                selectedModel: model,
                allowCloudAI: allowCloud,
                allowKeylessFallback: allowKeyless
            )
            await MainActor.run {
                isAnalyzing = false
                if let rep = res.report {
                    draftReport = rep
                } else {
                    errorMsg = res.errorMessage ?? "No se detectaron biomarcadores."
                }
            }
        }
    }
}

// MARK: - Biomarker Visual Range Bar Row (Shared between BiologiaScreen & Scanner)

struct LabBiomarkerBarRow: View {
    let item: LabBiomarkerItem
    var ageDeltaYears: Double? = nil
    var onTap: (() -> Void)? = nil

    private var pointerFraction: Double {
        // Align piecewise to exact visual 3-segment track: Low [0.00..0.20], Green [0.20..0.76], High [0.76..1.00]
        if let lo = item.refMin, let hi = item.refMax, hi > lo {
            let span = hi - lo
            let margin = max(span * 0.35, 1e-6)
            if item.value < lo {
                let frac = max(0.0, 1.0 - (lo - item.value) / margin)
                return max(0.03, frac * 0.19)
            } else if item.value > hi {
                let frac = min(1.0, (item.value - hi) / margin)
                return min(0.97, 0.77 + frac * 0.20)
            } else {
                let norm = (item.value - lo) / span
                return 0.21 + norm * 0.54
            }
        }
        switch item.status {
        case .low: return 0.12
        case .normal: return 0.48
        case .optimal: return 0.58
        case .high: return 0.88
        }
    }

    private func formattedDelta(_ d: Double) -> String {
        if abs(d) < 0.05 { return "0,0 años" }
        return String(format: "%+.1f años", locale: Locale(identifier: "es_ES"), d)
    }

    private func deltaTint(_ d: Double) -> Color {
        if d <= -0.05 { return BevelColors.bioTeal }
        if d >= 0.05 { return BevelColors.coralHigh }
        return BevelColors.textMuted
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name)
                        .font(ImprovingFont.cardTitle(14))
                        .foregroundColor(BevelColors.textPrimary)
                    if let lo = item.refMin, let hi = item.refMax {
                        Text(String(format: "Ref: %.1f – %.1f %@", locale: Locale(identifier: "es_ES"), lo, hi, item.unit))
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    } else {
                        Text(item.category)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.textMuted)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(String(format: "%.1f %@", locale: Locale(identifier: "es_ES"), item.value, item.unit))
                            .font(ImprovingFont.cardTitle(14.5))
                            .fontWeight(.bold)
                            .monospacedDigit()
                            .foregroundColor(BevelColors.textPrimary)
                        if onTap != nil {
                            Image(systemName: "arrow.right")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundColor(item.status.color)
                                .frame(width: 21, height: 21)
                                .background(Circle().fill(item.status.color.opacity(0.14)))
                        }
                    }
                    HStack(spacing: 6) {
                        Text(item.status.rawValue)
                            .font(ImprovingFont.caption(10.5))
                            .fontWeight(.bold)
                            .foregroundColor(item.status.color)
                        if let delta = ageDeltaYears {
                            Text(formattedDelta(delta))
                                .font(ImprovingFont.caption(10.5))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundColor(deltaTint(delta))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(deltaTint(delta).opacity(0.14)))
                        }
                    }
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    HStack(spacing: 2) {
                        Capsule().fill(BevelColors.amberStart.opacity(0.28)).frame(width: geo.size.width * 0.20, height: 6)
                        Capsule().fill(BevelColors.greenPrimary.opacity(0.35)).frame(width: geo.size.width * 0.56, height: 6)
                        Capsule().fill(BevelColors.coralHigh.opacity(0.28)).frame(maxWidth: .infinity, maxHeight: 6)
                    }
                    Circle()
                        .fill(item.status.color)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().strokeBorder(Color.white, lineWidth: 1.5))
                        .offset(x: max(0, min(geo.size.width - 11, geo.size.width * CGFloat(pointerFraction) - 5.5)))
                }
            }
            .frame(height: 12)
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
        .onTapGesture {
            if let action = onTap {
                AppHaptics.selection()
                action()
            }
        }
    }
}

// MARK: - 4. Dedicated Longevity Biomarker Detail Screen (Steps & Circadian Sleep Consistency)

enum BioLongevityMetricKind: String, CaseIterable, Identifiable, Hashable {
    case dailySteps = "Número de pasos"
    case sleepConsistency = "Consistencia circadiana del sueño"

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .dailySteps: return "Pasos diarios"
        case .sleepConsistency: return "Consistencia del sueño"
        }
    }

    var accentColor: Color {
        switch self {
        case .dailySteps: return BevelColors.bioTeal
        case .sleepConsistency: return BevelColors.periwinkleStart
        }
    }

    var systemIcon: String {
        switch self {
        case .dailySteps: return "figure.walk"
        case .sleepConsistency: return "calendar.badge.clock"
        }
    }

    var educationalParagraphs: [String] {
        switch self {
        case .dailySteps:
            return [
                "El volumen diario de pasos refleja tu actividad física no estructurada (NEAT), clave para la sensibilidad a la insulina, la salud endotelial y la longevidad.",
                "Los grandes estudios poblacionales muestran la mayor reducción de mortalidad por todas las causas entre 8.000 y 12.000 pasos diarios sostenidos."
            ]
        case .sleepConsistency:
            return [
                "La consistencia circadiana mide cuán regulares son tus horas reales de acostarte y despertarte noche tras noche.",
                "Mantener una regularidad igual o superior al 80% alinea tu reloj biológico, potencia el sueño profundo y REM, y reduce el riesgo cardiometabólico incluso más que la duración aislada."
            ]
        }
    }
}

struct BioLongevityMetricDetailScreen: View {
    var store: ImprovingStore
    let kind: BioLongevityMetricKind
    let onBack: () -> Void
    var onOpenSleepDetail: (() -> Void)? = nil

    @State private var selectedRange: String = "30 d"
    @State private var windowPageOffset: Int = 0
    @State private var inspectedFloat: Double? = nil
    @State private var inspectedDate: String? = nil

    private var spanDays: Int {
        switch selectedRange {
        case "7 d": return 7
        case "30 d": return 30
        case "3 M": return 90
        case "6 M": return 180
        case "1 A": return 365
        default: return 30
        }
    }

    private func formatValue(_ val: Double) -> String {
        switch kind {
        case .dailySteps:
            let n = Int(val.rounded())
            return "\(AppFormatters.decimalEs.string(from: NSNumber(value: n)) ?? "\(n)") pasos"
        case .sleepConsistency:
            return "\(Int(val.rounded()))%"
        }
    }

    /// Single-pass O(N) sliding-window computation of circadian sleep consistency across all recorded dates
    /// (eliminates repeated per-day calendar scans in 6 M / 1 A charts & multi-period trend tables).
    private func buildSleepConsistencyByIso() -> [String: Double] {
        let method = store.hrvCalculationMethod
        let cal = Calendar.current
        let windowDays = max(method.sleepConsistencyWindowDays + 2, 6)
        let parseMin: (String) -> Int? = { txt in
            let parts = txt.split(separator: ":")
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) else { return nil }
            return h * 60 + m
        }

        var entries: [(dayIdx: Int, iso: String, pair: (Int, Int))] = []
        entries.reserveCapacity(store.activeHistory.count)
        let epochRef = Date(timeIntervalSince1970: 0)
        for (iso, summary) in store.activeHistory {
            guard let sess = summary.sleepSession,
                  let s = sess.startTimeLabel.flatMap(parseMin),
                  let e = sess.endTimeLabel.flatMap(parseMin),
                  let dt = AppFormatters.parseIsoDay(iso, calendar: cal) else { continue }
            let dayIdx = cal.dateComponents([.day], from: epochRef, to: dt).day ?? 0
            entries.append((dayIdx, iso, (s, e)))
        }
        guard !entries.isEmpty else { return [:] }
        entries.sort { $0.dayIdx < $1.dayIdx }

        var result: [String: Double] = [:]
        result.reserveCapacity(entries.count)
        var left = 0
        for right in 0..<entries.count {
            let minDayIdx = entries[right].dayIdx - (windowDays - 1)
            while left < right && entries[left].dayIdx < minDayIdx {
                left += 1
            }
            let slicePairs = entries[left...right].map(\.pair)
            if let pct = WhoopPhysiologyEngine.computeSleepConsistencyPercent(sessions: slicePairs, method: method) {
                result[entries[right].iso] = Double(pct)
            }
        }
        return result
    }

    var body: some View {
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: store.userProfile)
        let bioSnap = store.biologicalAgeSnapshot()
        let bioEval = bioSnap.eval
        let consistencyByIso: [String: Double] = (kind == .sleepConsistency) ? buildSleepConsistencyByIso() : [:]

        let extractor: (RealBiometricDaySummary) -> Double? = { summary in
            switch kind {
            case .dailySteps:
                guard let st = summary.stepsCount, st > 0 else { return nil }
                return Double(st)
            case .sleepConsistency:
                return consistencyByIso[summary.dateIso]
            }
        }

        let window = store.customWindowSeries(spanDays: spanDays, windowPageOffset: windowPageOffset, extractor: extractor)
        let realPoints = window.realPoints
        let avgVal: Double? = realPoints.isEmpty ? nil : (realPoints.reduce(0, +) / Double(realPoints.count))
        let maxVal: Double? = realPoints.max()
        let minVal: Double? = realPoints.min()
        let currentNumeric: Double? = {
            switch kind {
            case .dailySteps:
                return store.currentDaySummary?.stepsCount.flatMap { $0 > 0 ? Double($0) : nil }
            case .sleepConsistency:
                return store.sleepConsistencyPct.map { Double($0) }
            }
        }()
        let displayVal: Double? = inspectedFloat ?? (windowPageOffset == 0 ? currentNumeric : nil) ?? realPoints.last
        let bandLow: Double = kind == .dailySteps ? Double(norms.dailyStepsGoal) : 78.0
        let bandHigh: Double = kind == .dailySteps ? Double(max(norms.dailyStepsGoal + 4000, 12000)) : 98.0
        let accent = kind.accentColor
        let multiTrends = WhoopPhysiologyEngine.computeMultiPeriodTrendRows(
            history: store.activeHistory,
            anchorDate: store.selectedDate,
            extractor: extractor
        )
        let ageDelta = kind == .dailySteps ? bioEval.activityDelta : bioEval.sleepConsistencyDelta
        let ageDeltaColor: Color = ageDelta <= -0.05 ? BevelColors.bioTeal : (ageDelta >= 0.05 ? BevelColors.coralHigh : BevelColors.textSecondary)

        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    DetailSheetHeader(title: kind.shortTitle, onBack: onBack)

                    HStack(alignment: .bottom) {
                        VStack(alignment: .leading, spacing: 2) {
                            if let val = displayVal {
                                Text(formatValue(val))
                                    .font(ImprovingFont.displayLarge(31))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                            } else {
                                Text("Sin datos")
                                    .font(ImprovingFont.displayLarge(28))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                            Text(inspectedDate ?? window.windowRangeLabel)
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(BevelColors.textSecondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 3) {
                            Text("Objetivo longevidad")
                                .font(ImprovingFont.cardTitle(12.5))
                                .foregroundColor(accent)
                            Text("\(formatValue(bandLow)) – \(formatValue(bandHigh))")
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textPrimary)
                        }
                    }
                    .padding(.horizontal, 16)

                    let bioRollingBand = RollingTrendBandEngine.compute(
                        priorValues: window.priorValues,
                        windowValues: window.values,
                        anchorLow: bandLow,
                        anchorHigh: bandHigh,
                        upperBound: kind == .sleepConsistency ? 100.0 : nil
                    )

                    HealthMetricBaselineChart(
                        optionalPoints: window.values,
                        dates: window.dates,
                        bandLow: bandLow,
                        bandHigh: bandHigh,
                        priorPoints: window.priorValues,
                        rollingBandLow: bioRollingBand.lows,
                        rollingBandHigh: bioRollingBand.highs,
                        averageText: avgVal.map { "Prom. \(formatValue($0))" } ?? "",
                        accentColor: accent,
                        valueFormatter: { formatValue($0) },
                        onPointSelected: { _, v, d in
                            withAnimation(.easeOut(duration: 0.18)) {
                                inspectedFloat = v
                                inspectedDate = d
                            }
                        }
                    )
                    .padding(.horizontal, 14)

                    HStack(spacing: 6) {
                        Button {
                            if window.canStepBackward {
                                AppHaptics.selection()
                                inspectedFloat = nil
                                inspectedDate = nil
                                windowPageOffset += 1
                            }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(window.canStepBackward ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(window.canStepBackward ? BevelColors.cardSubtle : BevelColors.cardSubtle.opacity(0.45)))
                        }
                        .disabled(!window.canStepBackward)

                        HStack(spacing: 2) {
                            ForEach(["7 d", "30 d", "3 M", "6 M", "1 A"], id: \.self) { r in
                                let active = selectedRange == r
                                Button {
                                    AppHaptics.selection()
                                    inspectedFloat = nil
                                    inspectedDate = nil
                                    windowPageOffset = 0
                                    selectedRange = r
                                } label: {
                                    Text(r)
                                        .font(ImprovingFont.caption(11.5))
                                        .fontWeight(.semibold)
                                        .foregroundColor(active ? .white : BevelColors.textSecondary)
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(active ? Color(hex: 0x6A6E7A) : .clear))
                                }
                            }
                        }
                        .padding(3)
                        .background(Capsule().fill(BevelColors.cardSubtle))

                        Button {
                            if window.canStepForward {
                                AppHaptics.selection()
                                inspectedFloat = nil
                                inspectedDate = nil
                                windowPageOffset = max(0, windowPageOffset - 1)
                            }
                        } label: {
                            Image(systemName: "chevron.right")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundColor(window.canStepForward ? BevelColors.textPrimary : BevelColors.textMuted.opacity(0.35))
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(window.canStepForward ? BevelColors.cardSubtle : BevelColors.cardSubtle.opacity(0.45)))
                        }
                        .disabled(!window.canStepForward)
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 16)
                }
                .background(BevelColors.sheetHeaderBg)

                VStack(alignment: .leading, spacing: 16) {
                    // Biological Age Impact Callout
                    BevelCard(cornerRadius: 18) {
                        HStack(spacing: 12) {
                            Image(systemName: kind.systemIcon)
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundColor(accent)
                                .frame(width: 38, height: 38)
                                .background(Circle().fill(accent.opacity(0.15)))
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Impacto en tu Edad Biológica")
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(ageDelta <= -0.05 ? "Este biomarcador te rejuvenece actualmente" : (ageDelta >= 0.05 ? "Hay margen de mejora para restar años biológicos" : "Impacto neutro respecto a tu edad cronológica"))
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                            Spacer()
                            Text(abs(ageDelta) < 0.05 ? "0,0 años" : String(format: "%+.1f años", locale: Locale(identifier: "es_ES"), ageDelta))
                                .font(ImprovingFont.cardTitle(14))
                                .fontWeight(.bold)
                                .monospacedDigit()
                                .foregroundColor(ageDeltaColor)
                                .padding(.horizontal, 9)
                                .padding(.vertical, 5)
                                .background(Capsule().fill(ageDeltaColor.opacity(0.14)))
                        }
                        .padding(14)
                    }

                    // Average / Max / Min summary pills
                    HStack(spacing: 10) {
                        longevityStatPill(label: "Promedio", value: avgVal.map(formatValue) ?? "--", color: accent)
                        longevityStatPill(label: "Máximo", value: maxVal.map(formatValue) ?? "--", color: BevelColors.textPrimary)
                        longevityStatPill(label: "Mínimo", value: minVal.map(formatValue) ?? "--", color: BevelColors.textSecondary)
                    }

                    if kind == .sleepConsistency, let openSleep = onOpenSleepDetail {
                        Button(action: openSleep) {
                            BevelCard(cornerRadius: 18) {
                                HStack(spacing: 10) {
                                    Image(systemName: "moon.stars.fill")
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(BevelColors.periwinkleStart)
                                    Text("Abrir análisis completo de Sueño y horario")
                                        .font(ImprovingFont.cardTitle(14))
                                        .foregroundColor(BevelColors.textPrimary)
                                    Spacer()
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(BevelColors.textMuted)
                                }
                                .padding(15)
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Tendencias por período")
                            .font(ImprovingFont.sectionTitle(17.5))
                            .foregroundColor(BevelColors.textPrimary)

                        BevelCard(cornerRadius: 18) {
                            VStack(spacing: 0) {
                                ForEach(Array(multiTrends.enumerated()), id: \.element.id) { idx, row in
                                    let latestVal = row.sparklinePoints.last
                                    HStack {
                                        Text(row.label)
                                            .font(ImprovingFont.body(13.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                        Spacer()
                                        Text(latestVal.map(formatValue) ?? "--")
                                            .font(ImprovingFont.cardTitle(13.5))
                                            .monospacedDigit()
                                            .foregroundColor(BevelColors.textPrimary)
                                        if let delta = row.delta {
                                            let dTxt = kind == .dailySteps
                                                ? String(format: "%+d", Int(delta.rounded()))
                                                : String(format: "%+.0f%%", delta)
                                            let col: Color = abs(delta) < 0.5 ? BevelColors.textMuted : (delta > 0 ? BevelColors.greenPrimary : BevelColors.coralHigh)
                                            Text(dTxt)
                                                .font(ImprovingFont.caption(12))
                                                .fontWeight(.semibold)
                                                .monospacedDigit()
                                                .foregroundColor(col)
                                                .frame(width: 64, alignment: .trailing)
                                        } else {
                                            Text("--")
                                                .font(ImprovingFont.caption(12))
                                                .foregroundColor(BevelColors.textMuted)
                                                .frame(width: 64, alignment: .trailing)
                                        }
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    if idx < multiTrends.count - 1 {
                                        Divider().background(BevelColors.divider).padding(.horizontal, 14)
                                    }
                                }
                            }
                        }
                    }

                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Image(systemName: "info.circle")
                                    .font(.system(size: 13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                Text(kind.rawValue)
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                            }
                            ForEach(kind.educationalParagraphs, id: \.self) { para in
                                Text(para)
                                    .font(ImprovingFont.body(13.5))
                                    .foregroundColor(BevelColors.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 16)
            }
            .padding(.bottom, 140)
        }
        .background(BevelColors.canvas)
    }

    private func longevityStatPill(label: String, value: String, color: Color) -> some View {
        BevelCard(cornerRadius: 14) {
            VStack(spacing: 4) {
                Text(label)
                    .font(ImprovingFont.caption(11))
                    .foregroundColor(BevelColors.textMuted)
                Text(value)
                    .font(ImprovingFont.cardTitle(13))
                    .monospacedDigit()
                    .foregroundColor(color)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .padding(.horizontal, 6)
        }
    }
}

// MARK: - 5. Blood Lab Biomarker Detail Sheet (Tapping any Lab Biomarker Row)

struct LabBiomarkerDetailSheet: View {
    var store: ImprovingStore
    let biomarker: LabBiomarkerItem
    let ageDeltaYears: Double?
    let onAddNew: () -> Void
    let onClose: () -> Void

    var body: some View {
        let historyRows: [(dateIso: String, reportTitle: String, item: LabBiomarkerItem)] = store.labReports.compactMap { rep in
            guard let found = rep.biomarkers.first(where: { $0.name.localizedCaseInsensitiveCompare(biomarker.name) == .orderedSame }) else { return nil }
            return (rep.dateIso, rep.title, found)
        }.sorted { $0.dateIso > $1.dateIso }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    BevelCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .firstTextBaseline) {
                                Text(String(format: "%.1f", locale: Locale(identifier: "es_ES"), biomarker.value))
                                    .font(ImprovingFont.displayLarge(34))
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(biomarker.unit)
                                    .font(ImprovingFont.sectionTitle(18))
                                    .foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Text(biomarker.status.rawValue)
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                                    .foregroundColor(biomarker.status.color)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(biomarker.status.color.opacity(0.15)))
                            }

                            LabBiomarkerBarRow(item: biomarker, ageDeltaYears: ageDeltaYears)

                            if let lo = biomarker.refMin, let hi = biomarker.refMax {
                                Text(String(format: "Rango clínico de referencia: %.1f – %.1f %@ · Categoría: %@", locale: Locale(identifier: "es_ES"), lo, hi, biomarker.unit, biomarker.category))
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                            }
                        }
                        .padding(16)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Historial en tus analíticas (\(historyRows.count))")
                            .font(ImprovingFont.sectionTitle(17))
                            .foregroundColor(BevelColors.textPrimary)

                        BevelCard(cornerRadius: 18) {
                            VStack(spacing: 0) {
                                ForEach(Array(historyRows.enumerated()), id: \.offset) { idx, row in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(row.reportTitle)
                                                .font(ImprovingFont.cardTitle(14))
                                                .foregroundColor(BevelColors.textPrimary)
                                            Text(row.dateIso)
                                                .font(ImprovingFont.caption(11.5))
                                                .foregroundColor(BevelColors.textMuted)
                                        }
                                        Spacer()
                                        Text(String(format: "%.1f %@", locale: Locale(identifier: "es_ES"), row.item.value, row.item.unit))
                                            .font(ImprovingFont.cardTitle(14.5))
                                            .monospacedDigit()
                                            .foregroundColor(row.item.status.color)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    if idx < historyRows.count - 1 {
                                        Divider().background(BevelColors.divider).padding(.horizontal, 14)
                                    }
                                }
                            }
                        }
                    }

                    Button {
                        AppHaptics.selection()
                        onClose()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                            onAddNew()
                        }
                    } label: {
                        Label("Añadir nueva analítica o medición", systemImage: "plus.circle.fill")
                            .font(ImprovingFont.cardTitle(14.5))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(BevelColors.bioTeal))
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle(biomarker.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Listo", action: onClose).fontWeight(.semibold)
                }
            }
        }
    }
}
