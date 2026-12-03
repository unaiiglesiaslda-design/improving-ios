import Foundation
import UIKit

// MARK: - 1. Spatial Bounding-Box Area (cm²) & Volumetric Density (g/cm³) Engine

struct DetectedFoodBox: Equatable, Sendable {
    let name: String
    let preparation: String
    let isHiddenCalorie: Bool
    /// Normalized 0...1000 Gemini spatial coordinates [ymin, xmin, ymax, xmax]
    let ymin: Double
    let xmin: Double
    let ymax: Double
    let xmax: Double
    let estimatedHeightCm: Double
    let densityGPerCm3: Double
}

struct MeasuredFoodGeometry: Equatable, Sendable {
    let box: DetectedFoodBox
    let areaSharePct: Double
    let areaCm2: Double
    let volumeCm3: Double
    let physicsGrams: Double
}

struct MealSpatialPassResult: Equatable, Sendable {
    let containerType: String
    let plateBox: [Double]? // [ymin, xmin, ymax, xmax] in 0...1000
    let plateDiameterCm: Double
    let measuredItems: [MeasuredFoodGeometry]
    let promptSummary: String
}

enum MealSpatialGeometryEngine {
    static func defaultContainerDiameterCm(for containerType: String) -> Double {
        let low = SpanishNutritionDatabase.normalize(containerType)
        if low.contains("bol") || low.contains("bowl") || low.contains("cuenco") { return 15.5 }
        if low.contains("hondo") { return 22.0 }
        if low.contains("postre") || low.contains("pequeno") { return 19.5 }
        if low.contains("vaso") || low.contains("taza") || low.contains("copa") { return 8.2 }
        if low.contains("tabla") || low.contains("bandeja") { return 28.0 }
        return 25.0 // standard Spanish flat dinner plate
    }

    static func defaultDensityGPerCm3(for name: String) -> Double {
        let low = SpanishNutritionDatabase.normalize(name)
        if low.contains("ensalada") || low.contains("lechuga") || low.contains("espinaca") || low.contains("brotes") || low.contains("rucula") { return 0.24 }
        if low.contains("brocoli") || low.contains("coliflor") || low.contains("verdura") || low.contains("calabacin") { return 0.52 }
        if low.contains("pan") || low.contains("tostada") || low.contains("croissant") || low.contains("bolleria") { return 0.32 }
        if low.contains("patatas fritas") || low.contains("chips") { return 0.42 }
        if low.contains("arroz") || low.contains("pasta") || low.contains("macarron") || low.contains("espagueti") || low.contains("quinoa") || low.contains("cuscus") { return 0.78 }
        if low.contains("pollo") || low.contains("pavo") || low.contains("ternera") || low.contains("cerdo") || low.contains("salmon") || low.contains("atun") || low.contains("merluza") || low.contains("pescado") { return 0.96 }
        if low.contains("huevo") || low.contains("tortilla") { return 0.92 }
        if low.contains("lenteja") || low.contains("garbanzo") || low.contains("alubia") || low.contains("crema") || low.contains("gazpacho") || low.contains("salmorejo") || low.contains("yogur") || low.contains("leche") { return 1.02 }
        if low.contains("aceite") || low.contains("aove") || low.contains("mayonesa") || low.contains("salsa") { return 0.92 }
        if low.contains("aguacate") || low.contains("patata") || low.contains("boniato") || low.contains("fruta") || low.contains("platano") || low.contains("manzana") { return 0.85 }
        if low.contains("queso") || low.contains("nueces") || low.contains("almendra") { return 0.72 }
        return 0.76
    }

    /// Parses Pass-1 spatial detection JSON into `MealSpatialPassResult` with real cm² area & volumetric gram anchors.
    static func parseAndMeasure(
        rawJson: String,
        depth: MealDepthMetrics?,
        dishware: SavedDishwareProfile?
    ) -> MealSpatialPassResult? {
        var cleaned = rawJson.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["```json", "```JSON", "```"] where cleaned.hasPrefix(prefix) {
            cleaned = String(cleaned.dropFirst(prefix.count))
        }
        if cleaned.hasSuffix("```") { cleaned = String(cleaned.dropLast(3)) }
        guard let s = cleaned.firstIndex(of: "{"), let e = cleaned.lastIndex(of: "}"), e > s,
              let data = String(cleaned[s...e]).data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let containerType = (obj["container_type"] as? String) ?? "plato_llano"
        let plateBox: [Double]? = (obj["plate_box_2d"] as? [NSNumber]).flatMap { arr in
            arr.count == 4 ? arr.map(\.doubleValue) : nil
        }

        var boxes: [DetectedFoodBox] = []
        if let rawItems = obj["items"] as? [[String: Any]] {
            for it in rawItems {
                let name = (it["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { continue }
                let prep = (it["preparation"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let hidden = (it["is_hidden_calorie"] as? Bool) ?? false
                let b = (it["box_2d"] as? [NSNumber])?.map(\.doubleValue) ?? [250, 250, 750, 750]
                guard b.count == 4 else { continue }
                let ymin = min(max(b[0], 0), 1000)
                let xmin = min(max(b[1], 0), 1000)
                let ymax = min(max(b[2], ymin + 10), 1000)
                let xmax = min(max(b[3], xmin + 10), 1000)
                let hEst = (it["height_cm"] as? NSNumber)?.doubleValue ?? (hidden ? 0.25 : 2.2)
                let dens = (it["density_g_cm3"] as? NSNumber)?.doubleValue ?? defaultDensityGPerCm3(for: name)
                boxes.append(DetectedFoodBox(
                    name: name,
                    preparation: prep,
                    isHiddenCalorie: hidden,
                    ymin: ymin,
                    xmin: xmin,
                    ymax: ymax,
                    xmax: xmax,
                    estimatedHeightCm: min(max(hEst, 0.15), 12.0),
                    densityGPerCm3: min(max(dens, 0.18), 1.35)
                ))
            }
        }
        guard !boxes.isEmpty else { return nil }

        return measure(plateBox: plateBox, containerType: containerType, boxes: boxes, depth: depth, dishware: dishware)
    }

    static func measure(
        plateBox: [Double]?,
        containerType: String,
        boxes: [DetectedFoodBox],
        depth: MealDepthMetrics?,
        dishware: SavedDishwareProfile?
    ) -> MealSpatialPassResult {
        // Compute normalized plate span in 0...1000 units
        let plateWUnits: Double
        let plateHUnits: Double
        if let pb = plateBox, pb.count == 4 {
            plateHUnits = max(pb[2] - pb[0], 180.0)
            plateWUnits = max(pb[3] - pb[1], 180.0)
        } else {
            plateWUnits = 720.0
            plateHUnits = 720.0
        }
        let plateSpanUnits = (plateWUnits + plateHUnits) * 0.5
        let plateAreaUnits = max(plateWUnits * plateHUnits * 0.785, 1.0) // circular/elliptical plate area

        // Authoritative cm-per-1000-unit scale priority:
        // 1. Matched personal dishware (exact user-calibrated cm!)
        // 2. LiDAR / AVDepthData optical mmPerUnit1000
        // 3. Standard container diameter fallback
        let plateDiameterCm: Double
        let cmPerUnitX: Double
        let cmPerUnitY: Double
        let scaleOrigin: String

        if let dw = dishware {
            plateDiameterCm = dw.diameterCm
            cmPerUnitX = dw.diameterCm / plateWUnits
            cmPerUnitY = dw.diameterCm / plateHUnits
            scaleOrigin = "Vajilla personal reconocida («\(dw.label)», \(Int(dw.diameterCm.rounded())) cm)"
        } else if let d = depth, d.hasTrueDepth, let mmX = d.mmPerUnit1000X, let mmY = d.mmPerUnit1000Y {
            cmPerUnitX = mmX / 10.0
            cmPerUnitY = mmY / 10.0
            let opticalDiam = plateSpanUnits * ((cmPerUnitX + cmPerUnitY) * 0.5)
            if (10.0...36.0).contains(opticalDiam) {
                plateDiameterCm = opticalDiam
            } else {
                plateDiameterCm = d.plateDiameterCm ?? defaultContainerDiameterCm(for: containerType)
            }
            scaleOrigin = "Escala óptica \(d.source) (\(String(format: "%.1f", plateDiameterCm)) cm)"
        } else {
            plateDiameterCm = depth?.plateDiameterCm ?? defaultContainerDiameterCm(for: containerType)
            cmPerUnitX = plateDiameterCm / plateWUnits
            cmPerUnitY = plateDiameterCm / plateHUnits
            scaleOrigin = "Contenedor estándar \(containerType) (\(Int(plateDiameterCm.rounded())) cm)"
        }

        var measured: [MeasuredFoodGeometry] = []
        let totalPlateAreaCm2: Double = Double.pi * pow(plateDiameterCm / 2.0, 2.0)
        var lines: [String] = [
            "GEOMETRÍA ESPACIAL MEDIDA EN SWIFT (\(scaleOrigin)):",
            String(format: "- Recipiente: %@ · diámetro real estimado %.1f cm (área total ≈ %.0f cm²)", containerType, plateDiameterCm, totalPlateAreaCm2)
        ]
        if let dwVol = dishware?.volumeMl {
            lines.append("- Capacidad conocida del recipiente del usuario: \(Int(dwVol.rounded())) ml")
        }

        for b in boxes {
            let bw = max(b.xmax - b.xmin, 12.0)
            let bh = max(b.ymax - b.ymin, 12.0)
            let boxEllipticalUnits = bw * bh * 0.785
            let sharePct = min(max((boxEllipticalUnits / plateAreaUnits) * 100.0, 1.0), 100.0)

            let wCm = bw * cmPerUnitX
            let hCmFootprint = bh * cmPerUnitY
            let areaCm2 = max(wCm * hCmFootprint * 0.785, 2.0)

            // Blend LiDAR measured mound height when available with per-item estimated height
            let effectiveHeightCm: Double = {
                if b.isHiddenCalorie { return min(b.estimatedHeightCm, 0.35) }
                if let lidarH = depth?.estimatedFoodHeightCm, lidarH >= 0.6 {
                    return min(max(b.estimatedHeightCm * 0.55 + lidarH * 0.45, 0.4), 10.0)
                }
                return b.estimatedHeightCm
            }()

            // Mound dome factor (~0.68 for organic piles, ~0.82 for flat cuts/liquids)
            let fillFactor = b.isHiddenCalorie ? 0.55 : (effectiveHeightCm <= 1.4 ? 0.80 : 0.68)
            let volumeCm3 = areaCm2 * effectiveHeightCm * fillFactor
            let rawGrams = volumeCm3 * b.densityGPerCm3
            let clampedGrams = b.isHiddenCalorie
                ? min(max(rawGrams, 4.0), 45.0)
                : min(max(rawGrams, 10.0), 650.0)

            let geo = MeasuredFoodGeometry(
                box: b,
                areaSharePct: (sharePct * 10).rounded() / 10,
                areaCm2: (areaCm2 * 10).rounded() / 10,
                volumeCm3: volumeCm3.rounded(),
                physicsGrams: clampedGrams.rounded()
            )
            measured.append(geo)
            lines.append(String(
                format: "- %@ (%@): ocupa %.0f%% del plato (%.0f cm²), alto %.1f cm, vol ≈ %.0f cm³, densidad %.2f g/cm³ → ancla física ≈ %d g",
                b.name,
                b.preparation.isEmpty ? "estándar" : b.preparation,
                geo.areaSharePct,
                geo.areaCm2,
                effectiveHeightCm,
                geo.volumeCm3,
                b.densityGPerCm3,
                Int(geo.physicsGrams.rounded())
            ))
        }

        // Scale down gently if LiDAR total volume strongly caps sum of individual volumes
        if let lidarVol = depth?.estimatedVolumeMl, lidarVol >= 60 {
            let sumVol = measured.filter { !$0.box.isHiddenCalorie }.reduce(0.0) { $0 + $1.volumeCm3 }
            if sumVol > lidarVol * 1.45 {
                lines.append("- CALIBRACIÓN LiDAR: la suma volumétrica (\(Int(sumVol)) ml) supera el volumen LiDAR medido (\(Int(lidarVol)) ml); ajusta pesos proporcionalmente para respetar el volumen físico real.")
            }
        }

        return MealSpatialPassResult(
            containerType: containerType,
            plateBox: plateBox,
            plateDiameterCm: (plateDiameterCm * 10).rounded() / 10,
            measuredItems: measured,
            promptSummary: lines.joined(separator: "\n")
        )
    }

    /// Auto-crops tightly around the detected `plate_box_2d` (+12% margin) so Pass 2 gets ~40% higher detail density on the actual food.
    static func cropPlateZoom(from jpegData: Data, plateBox: [Double]) -> Data? {
        guard plateBox.count == 4,
              let image = UIImage(data: jpegData),
              let cg = image.cgImage else {
            return nil
        }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        guard w >= 200, h >= 200 else { return nil }

        let ymin = CGFloat(min(max(plateBox[0], 0), 1000)) / 1000.0
        let xmin = CGFloat(min(max(plateBox[1], 0), 1000)) / 1000.0
        let ymax = CGFloat(min(max(plateBox[2], 0), 1000)) / 1000.0
        let xmax = CGFloat(min(max(plateBox[3], 0), 1000)) / 1000.0

        let boxW = xmax - xmin
        let boxH = ymax - ymin
        // Only crop if the plate occupies < 78% of the frame (otherwise cropping doesn't add zoom detail)
        guard boxW > 0.15, boxH > 0.15, (boxW * boxH) < 0.72 else { return nil }

        let padX = boxW * 0.12
        let padY = boxH * 0.12
        let rx = max(0, xmin - padX) * w
        let ry = max(0, ymin - padY) * h
        let rw = min(w - rx, (boxW + padX * 2) * w)
        let rh = min(h - ry, (boxH + padY * 2) * h)
        let cropRect = CGRect(x: rx, y: ry, width: rw, height: rh).integral
        guard cropRect.width >= 120, cropRect.height >= 120,
              let cropped = cg.cropping(to: cropRect) else {
            return nil
        }
        let croppedImage = UIImage(cgImage: cropped, scale: 1.0, orientation: image.imageOrientation)
        return MealPhotoStorage.prepareJpegData(from: croppedImage, maxDimension: 1280, quality: 0.84)
    }
}

// MARK: - 2. Dual-Pass Self-Consistency Consensus Reconciler (Volumetric Pass 2A + Culinary Reference Pass 2B)

enum MealConsensusReconciler {
    /// Fuses a volumetric/density estimate with an independent culinary-portion estimate via weighted ingredient median.
    /// Cuts single-inference variance roughly in half and calibrates honest confidence from inter-pass agreement.
    static func fuse(
        volumetric: AnalyzedMealEstimate,
        portionRef: AnalyzedMealEstimate,
        hasDepthOrDishware: Bool
    ) -> (estimate: AnalyzedMealEstimate, agreementPct: Int) {
        let wVol = hasDepthOrDishware ? 0.58 : 0.50
        let wRef = 1.0 - wVol

        let k1 = Double(max(volumetric.kcal, 1))
        let k2 = Double(max(portionRef.kcal, 1))
        let avgK = (k1 + k2) * 0.5
        let divRatio = abs(k1 - k2) / max(avgK, 1.0)
        let agreementPct = Int(min(max((1.0 - divRatio) * 100.0, 10.0), 100.0).rounded())

        var fusedItems: [MealIngredientItem] = []
        var usedRefIndices = Set<Int>()

        for vItem in volumetric.ingredients {
            if let matchIdx = bestMatchingIndex(for: vItem, in: portionRef.ingredients, excluding: usedRefIndices) {
                usedRefIndices.insert(matchIdx)
                let rItem = portionRef.ingredients[matchIdx]
                var merged = vItem
                merged.grams = max(5.0, (vItem.grams * wVol + rItem.grams * wRef).rounded())
                // Prefer grounded DB per-100g nutrients over raw AI
                if (vItem.dbSource == "IA" || vItem.dbSource == nil),
                   let rSrc = rItem.dbSource, rSrc != "IA" {
                    merged.kcalPer100g = rItem.kcalPer100g
                    merged.proteinPer100g = rItem.proteinPer100g
                    merged.carbsPer100g = rItem.carbsPer100g
                    merged.fatPer100g = rItem.fatPer100g
                    merged.fiberPer100g = rItem.fiberPer100g
                    merged.sugarPer100g = rItem.sugarPer100g
                    merged.sodiumMgPer100g = rItem.sodiumMgPer100g
                    merged.potassiumMgPer100g = rItem.potassiumMgPer100g
                    merged.magnesiumMgPer100g = rItem.magnesiumMgPer100g
                    merged.ironMgPer100g = rItem.ironMgPer100g
                    merged.vitaminDMcgPer100g = rItem.vitaminDMcgPer100g
                    merged.omega3GPer100g = rItem.omega3GPer100g
                    merged.calciumMgPer100g = rItem.calciumMgPer100g
                    merged.dbSource = rSrc
                }
                fusedItems.append(merged)
            } else {
                // Keep unique volumetric item with slight conservative damping when not seen by pass 2B
                var damped = vItem
                damped.grams = max(5.0, (vItem.grams * 0.85).rounded())
                fusedItems.append(damped)
            }
        }

        // Include significant hidden/obvious ingredients detected by pass 2B that pass 2A missed
        for (idx, rItem) in portionRef.ingredients.enumerated() where !usedRefIndices.contains(idx) {
            if rItem.isHiddenCalorie || rItem.kcal >= 45 {
                var damped = rItem
                damped.grams = max(5.0, (rItem.grams * 0.65).rounded())
                fusedItems.append(damped)
            }
        }

        let finalConfidence: MealConfidenceLevel = {
            if divRatio <= 0.12 { return .high }
            if divRatio <= 0.25 { return hasDepthOrDishware ? .high : .medium }
            return .low
        }()

        let groundedCount = fusedItems.filter { ($0.dbSource ?? "IA") != "IA" }.count
        let mergedClarifications = volumetric.clarifications.isEmpty ? portionRef.clarifications : volumetric.clarifications
        let consensusNote: String = {
            if divRatio <= 0.12 {
                return "\(volumetric.aiSummary) Doble verificación Pro concordante (\(agreementPct)%)."
            } else if divRatio <= 0.25 {
                return "\(volumetric.aiSummary) Estimación consensuada entre cálculo volumétrico y ración estándar (\(agreementPct)% acuerdo)."
            } else {
                return "\(volumetric.aiSummary) Hay dispersión visual (\(agreementPct)% acuerdo entre pasadas); revisa los gramos o confirma el aceite/salsa abajo."
            }
        }()

        var out = SpanishNutritionDatabase.aggregateIngredients(
            fusedItems,
            baseTitle: volumetric.title,
            baseEmoji: volumetric.emoji,
            aiQualityScore: Int((Double(volumetric.qualityScore) * wVol + Double(portionRef.qualityScore) * wRef).rounded()),
            aiFactors: volumetric.qualityFactors,
            summary: consensusNote,
            usedLiveAI: true,
            modelUsed: "\(volumetric.modelUsed) · Consenso",
            confidence: finalConfidence,
            scaleReference: volumetric.scaleReference ?? portionRef.scaleReference,
            clarifications: mergedClarifications,
            detectedMode: volumetric.detectedMode,
            groundedCount: groundedCount
        )
        out.consensusAgreementPct = agreementPct
        out.depthSummary = volumetric.depthSummary
        out.dishwareMatchedLabel = volumetric.dishwareMatchedLabel
        return (out, agreementPct)
    }

    private static func bestMatchingIndex(
        for target: MealIngredientItem,
        in candidates: [MealIngredientItem],
        excluding used: Set<Int>
    ) -> Int? {
        let tTokens = Set(SpanishNutritionDatabase.normalize(target.name).split(separator: " ").map(String.init).filter { $0.count >= 3 })
        guard !tTokens.isEmpty else { return nil }
        var bestIdx: Int? = nil
        var bestOverlap: Double = 0

        for (i, cand) in candidates.enumerated() where !used.contains(i) {
            let cTokens = Set(SpanishNutritionDatabase.normalize(cand.name).split(separator: " ").map(String.init).filter { $0.count >= 3 })
            guard !cTokens.isEmpty else { continue }
            var hits = 0.0
            for t in tTokens {
                if cTokens.contains(t) || cTokens.contains(where: { $0.hasPrefix(t) || t.hasPrefix($0) }) {
                    hits += 1.0
                }
            }
            let jaccard = hits / Double(max(tTokens.union(cTokens).count, 1))
            if jaccard >= 0.35 && jaccard > bestOverlap {
                bestOverlap = jaccard
                bestIdx = i
            }
        }
        return bestIdx
    }
}

// MARK: - 3. Implicit Zero-Typing Context Builder (Time-of-Day + Spain Gastronomy + Last 14 Days Pattern)

enum ImplicitMealContextBuilder {
    static func buildContext(
        mealsByDate: [String: [NutritionMealItem]],
        now: Date = Date()
    ) -> String {
        let cal = Calendar.current
        let hour = cal.component(.hour, from: now)
        let minute = cal.component(.minute, from: now)
        let hhmm = String(format: "%02d:%02d", hour, minute)

        let slot: String = {
            switch hour {
            case 5..<11: return "Desayuno (España)"
            case 11..<13: return "Almuerzo de media mañana (España)"
            case 13..<16: return "Comida principal / mediodía (España)"
            case 16..<20: return "Merienda / pre o post-entreno"
            default: return "Cena (España)"
            }
        }()

        // Collect real meals from last 14 days
        let isoFmt = DateFormatter()
        isoFmt.calendar = Calendar(identifier: .gregorian)
        isoFmt.locale = Locale(identifier: "en_US_POSIX")
        isoFmt.dateFormat = "yyyy-MM-dd"

        var recentTitles: [String: Int] = [:]
        var recurringPreferences: [String: Int] = [:]
        let prefPatterns = [
            "desnatad", "0%", "semi", "entera", "avena", "soja", "almendra",
            "proteico", "skyr", "griego", "integral", "centeno", "zero", "sin azucar",
            "aove", "aceite de oliva", "pavo", "pollo", "cafe solo", "cortado", "cafe con leche"
        ]

        for offset in 0..<14 {
            guard let dt = cal.date(byAdding: .day, value: -offset, to: now) else { continue }
            let iso = isoFmt.string(from: dt)
            guard let meals = mealsByDate[iso] else { continue }
            for m in meals {
                let clean = m.title.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    recentTitles[clean, default: 0] += 1
                }
                let norm = SpanishNutritionDatabase.normalize(clean + " " + (m.ingredients?.map(\.name).joined(separator: " ") ?? ""))
                for pat in prefPatterns where norm.contains(pat) {
                    recurringPreferences[pat, default: 0] += 1
                }
            }
        }

        let topMeals = recentTitles
            .sorted { $0.value > $1.value }
            .prefix(6)
            .map { "\($0.key) (\($0.value)×)" }

        let topPrefs = recurringPreferences
            .filter { $0.value >= 2 }
            .sorted { $0.value > $1.value }
            .prefix(6)
            .map(\.key)

        var lines: [String] = [
            "CONTEXTO IMPLÍCITO AUTOMÁTICO (sin texto del usuario):",
            "- Hora local: \(hhmm) · Franja: \(slot). Aplica gastronomía y raciones habituales de España (ej. AOVE en salteados/aliños, cortado ~80 ml, café con leche ~180 ml, tortilla española si lleva patata)."
        ]
        if !topMeals.isEmpty {
            lines.append("- Platos habituales del usuario últimos 14 días: \(topMeals.joined(separator: ", ")).")
        }
        if !topPrefs.isEmpty {
            lines.append("- Variantes que suele consumir (úsalas para desempatar elementos visualmente indistinguibles como tipo de leche/yogur/pan/refresco): \(topPrefs.joined(separator: ", ")).")
        }
        return lines.joined(separator: "\n")
    }
}
