import Foundation
import ImageIO
import UIKit
import Vision

// MARK: - On-Device Apple Vision Preprocessor (Barcode + Nutrition Label OCR + Package Text Hints)

struct MealVisionPreprocessResult: Equatable {
    var detectedBarcodes: [String] = []
    var recognizedText: String = ""
    var isNutritionLabel: Bool = false
    var packageTextHint: String? = nil
    var offlineLabelEstimate: AnalyzedMealEstimate? = nil

    var summaryBadge: String? {
        if let code = detectedBarcodes.first {
            return "EAN detectado: \(code)"
        }
        if isNutritionLabel {
            return "Tabla nutricional OCR"
        }
        if let hint = packageTextHint, !hint.isEmpty {
            return "Texto envase leído"
        }
        return nil
    }
}

enum MealVisionPreprocessor {
    /// Runs fast on-device Vision barcode detection + Spanish/English text OCR (~120–200 ms on iPhone, 100% free & offline).
    static func analyze(images: [UIImage]) async -> MealVisionPreprocessResult {
        guard !images.isEmpty else { return MealVisionPreprocessResult() }

        return await Task.detached(priority: .userInitiated) {
            var barcodes: [String] = []
            var textLines: [String] = []

            for image in images.prefix(2) {
                guard let cgImage = image.cgImage ?? renderCGImage(from: image) else { continue }
                let orientation = cgImageOrientation(from: image.imageOrientation)

                let barcodeReq = VNDetectBarcodesRequest()
                barcodeReq.symbologies = [.ean13, .ean8, .upce, .code128, .code39]

                let textReq = VNRecognizeTextRequest()
                textReq.recognitionLevel = .accurate
                textReq.usesLanguageCorrection = true
                textReq.recognitionLanguages = ["es-ES", "en-US"]
                textReq.minimumTextHeight = 0.015

                let handler = VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:])
                do {
                    try handler.perform([barcodeReq, textReq])
                } catch {
                    continue
                }

                if let results = barcodeReq.results {
                    for obs in results {
                        if let payload = obs.payloadStringValue {
                            let digits = OpenFoodFactsService.sanitizeBarcode(payload)
                            if digits.count >= 6, digits.count <= 14, !barcodes.contains(digits) {
                                barcodes.append(digits)
                            }
                        }
                    }
                }

                if let observations = textReq.results {
                    // Sort top-to-bottom (Vision Y origin is bottom-left), then left-to-right for table readability
                    let sorted = observations.sorted { a, b in
                        let dy = abs(a.boundingBox.midY - b.boundingBox.midY)
                        if dy > 0.018 { return a.boundingBox.midY > b.boundingBox.midY }
                        return a.boundingBox.minX < b.boundingBox.minX
                    }
                    // Group items on the same horizontal row so label columns stay aligned ("Proteínas 12 g")
                    var rows: [[(x: CGFloat, y: CGFloat, text: String)]] = []
                    for obs in sorted {
                        guard let cand = obs.topCandidates(1).first else { continue }
                        let t = cand.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { continue }
                        let midY = obs.boundingBox.midY
                        if let lastIdx = rows.indices.last,
                           let firstInRow = rows[lastIdx].first,
                           abs(firstInRow.y - midY) <= 0.018 {
                            rows[lastIdx].append((obs.boundingBox.minX, midY, t))
                        } else {
                            rows.append([(obs.boundingBox.minX, midY, t)])
                        }
                    }
                    for row in rows {
                        let line = row.sorted { $0.x < $1.x }.map(\.text).joined(separator: " ")
                        if !line.isEmpty { textLines.append(line) }
                    }
                }
            }

            let joinedText = textLines.joined(separator: "\n")
            let isLabel = detectNutritionLabel(in: joinedText)
            let offlineLabel = isLabel ? parseNutritionLabelOffline(from: joinedText) : nil

            let packageHint: String? = {
                guard !isLabel, !joinedText.isEmpty else { return nil }
                let useful = textLines.filter { $0.count >= 3 && $0.count <= 60 }.prefix(6).joined(separator: " · ")
                return useful.count >= 5 ? String(useful.prefix(240)) : nil
            }()

            return MealVisionPreprocessResult(
                detectedBarcodes: barcodes,
                recognizedText: String(joinedText.prefix(3500)),
                isNutritionLabel: isLabel,
                packageTextHint: packageHint,
                offlineLabelEstimate: offlineLabel
            )
        }.value
    }

    // MARK: - Deterministic EU / Spanish Nutrition Label Detector & Offline Parser

    static func detectNutritionLabel(in text: String) -> Bool {
        let low = SpanishNutritionDatabase.normalize(text)
        guard low.count >= 25 else { return false }

        let strongHeaders = [
            "informacion nutricional", "valores nutricionales", "valor energetico",
            "nutrition facts", "nutritional information", "valores medios por 100"
        ]
        if strongHeaders.contains(where: { low.contains($0) }) { return true }

        let nutrientKeywords = [
            "kcal", "grasas", "hidratos", "carbohidratos", "proteinas", "azucares",
            "sal", "fibra", "por 100", "100 g", "100g", "100 ml", "100ml",
            "calories", "total fat", "carbohydrate", "protein", "sodium"
        ]
        let hits = nutrientKeywords.filter { low.contains($0) }.count
        return hits >= 4
    }

    /// Deterministically parses Spanish/EU/English Nutrition Facts OCR text (works 100% offline!).
    static func parseNutritionLabelOffline(from rawText: String, assumedGrams: Double? = nil) -> AnalyzedMealEstimate? {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !lines.isEmpty else { return nil }

        let normFull = SpanishNutritionDatabase.normalize(rawText)

        func firstNumberMatching(_ pattern: String, in text: String) -> Double? {
            guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
                  let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
                  m.numberOfRanges >= 2,
                  let r = Range(m.range(at: 1), in: text) else {
                return nil
            }
            return Double(text[r].replacingOccurrences(of: ",", with: "."))
        }

        // Extract kcal (prefer explicit kcal over kJ)
        var kcal100 = firstNumberMatching("(?:valor\\s+energetico|energia|energy|calorias|calories)[^\\n]{0,40}?(\\d+(?:[\\.,]\\d+)?)\\s*kcal", in: normFull)
            ?? firstNumberMatching("(\\d+(?:[\\.,]\\d+)?)\\s*kcal", in: normFull)
            ?? 0
        if kcal100 <= 0, let kj = firstNumberMatching("(\\d+(?:[\\.,]\\d+)?)\\s*kj", in: normFull), kj > 20 {
            kcal100 = kj / 4.184
        }

        let fat100 = firstNumberMatching("(?:grasas|lipidos|total\\s+fat|fat)(?!\\s*saturad)[^\\n]{0,24}?(\\d+(?:[\\.,]\\d+)?)\\s*g", in: normFull) ?? 0
        let carbs100 = firstNumberMatching("(?:hidratos\\s+de\\s+carbono|carbohidratos|total\\s+carbohydrate|carbohydrate)[^\\n]{0,24}?(\\d+(?:[\\.,]\\d+)?)\\s*g", in: normFull) ?? 0
        let sugars100 = firstNumberMatching("(?:azucares|sugars?)[^\\n]{0,20}?(\\d+(?:[\\.,]\\d+)?)\\s*g", in: normFull) ?? 0
        let fiber100 = firstNumberMatching("(?:fibra(?:\\s+alimentaria)?|dietary\\s+fiber|fiber)[^\\n]{0,20}?(\\d+(?:[\\.,]\\d+)?)\\s*g", in: normFull) ?? 0
        let protein100 = firstNumberMatching("(?:proteinas?|protein)[^\\n]{0,20}?(\\d+(?:[\\.,]\\d+)?)\\s*g", in: normFull) ?? 0
        let salt100 = firstNumberMatching("(?:\\bsal\\b|salt)[^\\n]{0,18}?(\\d+(?:[\\.,]\\d+)?)\\s*g", in: normFull) ?? 0
        var sodiumMg100 = firstNumberMatching("(?:sodio|sodium)[^\\n]{0,18}?(\\d+(?:[\\.,]\\d+)?)\\s*mg", in: normFull) ?? 0
        if sodiumMg100 <= 0 && salt100 > 0 {
            sodiumMg100 = salt100 * 400.0
        }
        let calcium100 = firstNumberMatching("(?:calcio|calcium)[^\\n]{0,18}?(\\d+(?:[\\.,]\\d+)?)\\s*mg", in: normFull) ?? 0

        guard kcal100 > 0 || (protein100 + carbs100 + fat100) > 0 else { return nil }
        let atw = SpanishNutritionDatabase.reconcileAtwater(
            kcal: Int(kcal100.rounded()),
            proteinG: protein100,
            carbsG: carbs100,
            fatG: fat100,
            fiberG: fiber100,
            tolerance: 0.16
        )

        // Detect serving size if present (e.g. "por porción (30 g)" or "peso neto 125 g")
        let servingGrams: Double = assumedGrams
            ?? firstNumberMatching("(?:porcion|racion|envase|unidad|serving|peso\\s+neto)[^\\n]{0,24}?(\\d+(?:[\\.,]\\d+)?)\\s*(?:g|ml)\\b", in: normFull)
            ?? 100.0
        let safeGrams = min(max(servingGrams, 10.0), 1000.0)

        let titleGuess: String = {
            let skipWords = ["informacion", "nutricional", "valores", "medios", "energia", "grasas", "hidratos", "proteinas", "sal", "ingredientes", "nutrition", "facts"]
            if let header = lines.first(where: { l in
                let nl = SpanishNutritionDatabase.normalize(l)
                return nl.count >= 4 && nl.count <= 48 && !skipWords.contains(where: { nl.contains($0) }) && nl.range(of: "^\\d", options: .regularExpression) == nil
            }) {
                return String(header.prefix(54))
            }
            return "Producto (etiqueta nutricional)"
        }()

        let item = MealIngredientItem(
            id: UUID().uuidString,
            name: titleGuess,
            grams: safeGrams,
            preparation: "etiqueta por 100g",
            isHiddenCalorie: false,
            dbSource: "Etiqueta OCR",
            kcalPer100g: Double(atw.kcal),
            proteinPer100g: protein100,
            carbsPer100g: carbs100,
            fatPer100g: fat100,
            fiberPer100g: fiber100,
            sugarPer100g: sugars100,
            sodiumMgPer100g: sodiumMg100,
            calciumMgPer100g: calcium100
        )

        return SpanishNutritionDatabase.aggregateIngredients(
            [item],
            baseTitle: titleGuess,
            summary: "Leído directamente de la tabla nutricional por 100 g (\(Int(safeGrams.rounded())) g aplicados). Ajusta los gramos abajo si comiste otra cantidad.",
            usedLiveAI: false,
            modelUsed: "Vision OCR",
            confidence: .high,
            scaleReference: "Etiqueta nutricional por 100 g",
            detectedMode: "label_ocr",
            groundedCount: 1
        )
    }

    private static func renderCGImage(from image: UIImage) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }.cgImage
    }

    private static func cgImageOrientation(from orientation: UIImage.Orientation) -> CGImagePropertyOrientation {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        case .upMirrored: return .upMirrored
        case .downMirrored: return .downMirrored
        case .leftMirrored: return .leftMirrored
        case .rightMirrored: return .rightMirrored
        @unknown default: return .up
        }
    }
}
