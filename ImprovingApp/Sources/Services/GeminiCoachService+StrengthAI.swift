import Foundation

extension GeminiCoachService {
    // MARK: - AI Strength Exercise Muscle & Sets Interpreter (Reps or Time + Weight)

    func analyzeStrengthExercisesWithAI(
        inputText: String,
        explicitTrackingMode: ExerciseTrackingMode? = nil,
        explicitSets: [WorkoutExerciseSetEntry]? = nil,
        apiKey: String,
        selectedModel: String,
        allowCloudAI: Bool = true,
        allowKeylessFallback: Bool = false
    ) async -> AIAnalyzedExercisesResponse {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return AIAnalyzedExercisesResponse(
                exercises: [],
                usedLiveAI: false,
                modelUsed: "local",
                summaryNote: "Escribe el nombre de un ejercicio o describe tus series."
            )
        }

        let cleanKey = Self.sanitizeApiKey(apiKey)
        let model = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "auto" : selectedModel
        let validMuscleList = MuscleGroupKind.allCases.map(\.rawValue).joined(separator: ", ")

        let sysPrompt = """
        Eres un especialista en biomecánica deportiva, anatomía funcional (evidencia EMG) y entrenamiento de fuerza dentro de Improving.
        Tu tarea es escanear y desglosar con máxima precisión uno o varios ejercicios de fuerza, hipertrofia, calistenia, isométricos o gimnasio y devolver:
        1. El nombre limpio y estándar de cada ejercicio en español (conservando ángulo, agarre, postura y equipamiento si el usuario los indicó, ej. "Press banca inclinado con mancuernas", "Remo con mancuerna a una mano").
        2. TODOS los músculos involucrados con su porcentaje exacto de activación (`share_pct`, enteros que sumen exactamente 100 por ejercicio) y si son primarios (`is_primary: true`) o secundarios (`is_primary: false`). Diferencia con rigor el reparto EMG según variantes:
           - Press plano vs inclinado (más hombros) vs declinado vs agarre cerrado (más tríceps).
           - Dominada prona (más dorsal) vs supina/chin-up (más bíceps) vs jalón agarre neutro.
           - Remo con barra/Pendlay (más espalda alta + lumbares) vs remo mancuerna unilateral (más dorsal + oblicuos) vs polea baja.
           - Sentadilla trasera vs frontal/hack/sissy (más cuádriceps) vs búlgara/zancadas (cuádriceps + glúteos + estabilizadores).
           - Peso muerto convencional vs rumano/RDL (isquios + glúteos) vs sumo (aductores + glúteos + cuádriceps).
           - Aislamientos (ej. extensión cuádriceps, curl predicador, gemelo): otorga 85–100% al agonista real sin inflar estabilizadores ficticios.
        3. Si el ejercicio se realiza de forma unilateral (`is_unilateral: true` cuando trabaja 1 brazo o 1 pierna a la vez: remo a una mano, búlgara, zancadas, curl alterno, jalón unilateral, prensa a 1 pierna; `false` si ambos lados trabajan simultáneamente).
        4. Las series indicadas por el usuario en modo repeticiones (`tracking_mode: "reps"`, con `weight_kg` y `reps`) O en modo tiempo (`tracking_mode: "time"`, con `weight_kg` y `duration_sec` en segundos, por ejemplo planchas, isométricos, paseo del granjero, cuelgue pasivo, L-sit, sentadilla isométrica, 45s, 1 min 30s).

        REGLAS ESTRICTAS (CERO INVENCIÓN):
        - Usa ÚNICAMENTE nombres de músculos de esta lista exacta: [\(validMuscleList)].
        - Si el usuario indica peso en libras (lb), conviértelo a kg redondeado a 0.5 kg. Si es peso corporal o no lleva carga externa, pon `weight_kg: 0`.
        - Si el usuario especifica series con tiempo (ej. "3x45s", "4 series de 1 min con 20 kg", "2x90 segundos"), usa `"tracking_mode": "time"` y convierte el tiempo exacto a `duration_sec`.
        - Si el usuario especifica series con repeticiones (ej. "4x10 80kg", "3 series de 12 con mancuernas de 16kg"), usa `"tracking_mode": "reps"` y pon el número exacto de `reps`.
        - Si el usuario SOLO escribió el nombre del ejercicio SIN indicar series, repeticiones ni tiempo, devuelve `"sets": []` (NO inventes series ni pesos) e indica el `"tracking_mode"` natural de ese ejercicio ("time" para isométricos/planchas/carries o "reps" para levantamientos dinámicos).
        - Devuelve ÚNICAMENTE un objeto JSON válido sin markdown con esta estructura exacta:
        {
          "exercises": [
            {
              "name": "Press banca inclinado con mancuernas",
              "tracking_mode": "reps",
              "is_unilateral": false,
              "muscles": [
                {"muscle": "Pectorales", "share_pct": 55, "is_primary": true},
                {"muscle": "Hombros", "share_pct": 25, "is_primary": false},
                {"muscle": "Tríceps", "share_pct": 20, "is_primary": false}
              ],
              "sets": [
                {"weight_kg": 28, "reps": 10, "duration_sec": null}
              ],
              "note": "Breve nota biomecánica en 1 frase corta en español."
            }
          ],
          "summary": "Resumen breve en español de los ejercicios y grupos musculares detectados."
        }
        """

        var userPrompt = "Analiza este registro de fuerza del usuario y detecta los músculos involucrados y sus series exactas (sin inventar datos): «\(trimmed)»."
        if let mode = explicitTrackingMode {
            userPrompt += " Modo preferido por el usuario: \(mode.rawValue)."
        }

        // Tier 1: Live Gemini API (JSON mode)
        if allowCloudAI && !cleanKey.isEmpty {
            let candidates = await resolveCandidateModels(apiKey: cleanKey, selectedModel: model, forceDiscovery: model == "auto")
            for m in candidates.prefix(3) {
                let res = await callGeminiMultimodalJson(
                    prompt: userPrompt,
                    sysPrompt: sysPrompt,
                    jpegImageData: nil,
                    apiKey: cleanKey,
                    model: m
                )
                if let raw = res.text,
                   var parsed = Self.parseStrengthExercisesJson(raw, rawInput: trimmed, usedLiveAI: true, modelUsed: m) {
                    if let overrideSets = explicitSets, !overrideSets.isEmpty, parsed.exercises.count == 1 {
                        var ex = parsed.exercises[0]
                        ex.sets = overrideSets
                        if let mode = explicitTrackingMode { ex.trackingMode = mode }
                        parsed = AIAnalyzedExercisesResponse(
                            exercises: [ex],
                            usedLiveAI: parsed.usedLiveAI,
                            modelUsed: parsed.modelUsed,
                            summaryNote: parsed.summaryNote
                        )
                    }
                    return parsed
                }
                if res.statusCode == 401 || res.statusCode == 403 { break }
            }
        }

        // Tier 2: Optional Keyless Cloud Fallback (only if explicitly enabled by user)
        if allowCloudAI && allowKeylessFallback {
            if let raw = await callKeylessCloudOneShot(prompt: userPrompt, sysPrompt: sysPrompt, seed: nextSeed()),
               var parsed = Self.parseStrengthExercisesJson(raw, rawInput: trimmed, usedLiveAI: true, modelUsed: "improving-cloud") {
                if let overrideSets = explicitSets, !overrideSets.isEmpty, parsed.exercises.count == 1 {
                    var ex = parsed.exercises[0]
                    ex.sets = overrideSets
                    if let mode = explicitTrackingMode { ex.trackingMode = mode }
                    parsed = AIAnalyzedExercisesResponse(
                        exercises: [ex],
                        usedLiveAI: parsed.usedLiveAI,
                        modelUsed: parsed.modelUsed,
                        summaryNote: parsed.summaryNote
                    )
                }
                return parsed
            }
        }

        // Tier 3: Deterministic Spanish/English Biomechanical Parser Fallback (strictly zero invented sets!)
        return Self.analyzeStrengthLocally(
            inputText: trimmed,
            explicitTrackingMode: explicitTrackingMode,
            explicitSets: explicitSets
        )
    }

    // MARK: - Strict JSON Parser

    nonisolated static func parseStrengthExercisesJson(
        _ raw: String,
        rawInput: String,
        usedLiveAI: Bool,
        modelUsed: String
    ) -> AIAnalyzedExercisesResponse? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["```json", "```JSON", "```"] {
            if cleaned.hasPrefix(prefix) { cleaned = String(cleaned.dropFirst(prefix.count)) }
        }
        if cleaned.hasSuffix("```") { cleaned = String(cleaned.dropLast(3)) }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let s = cleaned.firstIndex(of: "{"), let e = cleaned.lastIndex(of: "}"), e > s,
              let data = String(cleaned[s...e]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let exArray = root["exercises"] as? [[String: Any]], !exArray.isEmpty else {
            return nil
        }

        var parsedExercises: [WorkoutExerciseEntry] = []
        for obj in exArray {
            let name = ((obj["name"] as? String) ?? (obj["nombre"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }

            let modeRaw = ((obj["tracking_mode"] as? String) ?? (obj["mode"] as? String) ?? "reps").lowercased()
            var mode: ExerciseTrackingMode = (modeRaw == "time" || modeRaw == "tiempo" || modeRaw == "seconds") ? .time : .reps

            // Parse muscles
            var shares: [MuscleShareEntry] = []
            if let mArr = obj["muscles"] as? [[String: Any]] {
                for mObj in mArr {
                    guard let rawMuscle = (mObj["muscle"] as? String) ?? (mObj["name"] as? String),
                          let resolved = resolveMuscleKind(rawMuscle) else { continue }
                    let pct: Int = {
                        if let n = mObj["share_pct"] as? NSNumber { return max(1, Int(n.doubleValue.rounded())) }
                        if let n = mObj["pct"] as? NSNumber { return max(1, Int(n.doubleValue.rounded())) }
                        return 20
                    }()
                    let isPrim = (mObj["is_primary"] as? Bool) ?? (pct >= 30)
                    if let dupIdx = shares.firstIndex(where: { $0.muscle == resolved }) {
                        shares[dupIdx].sharePct += pct
                        shares[dupIdx].isPrimary = shares[dupIdx].isPrimary || isPrim
                    } else {
                        shares.append(MuscleShareEntry(muscle: resolved, sharePct: pct, isPrimary: isPrim))
                    }
                }
            }
            if shares.isEmpty {
                shares = inferBiomechanicalMuscles(for: name)
            }
            shares = normalizeMuscleShares(shares)

            // Parse sets (strictly ONLY sets returned from user input!)
            var parsedSets: [WorkoutExerciseSetEntry] = []
            if let sArr = obj["sets"] as? [[String: Any]] {
                for sObj in sArr {
                    let w: Double = {
                        if let n = sObj["weight_kg"] as? NSNumber { return max(0, (n.doubleValue * 2.0).rounded() / 2.0) }
                        if let str = sObj["weight_kg"] as? String, let d = Double(str.replacingOccurrences(of: ",", with: ".")) {
                            return max(0, (d * 2.0).rounded() / 2.0)
                        }
                        return 0
                    }()
                    let durSec: Int? = {
                        if let n = sObj["duration_sec"] as? NSNumber, n.intValue > 0 { return n.intValue }
                        if let str = sObj["duration_sec"] as? String, let v = Int(str), v > 0 { return v }
                        return nil
                    }()
                    let reps: Int? = {
                        if let n = sObj["reps"] as? NSNumber, n.intValue > 0 { return n.intValue }
                        if let str = sObj["reps"] as? String, let v = Int(str), v > 0 { return v }
                        return nil
                    }()
                    if let sec = durSec, sec > 0 {
                        mode = .time
                        parsedSets.append(WorkoutExerciseSetEntry(weightKg: w, reps: nil, durationSeconds: sec))
                    } else if let r = reps, r > 0 {
                        parsedSets.append(WorkoutExerciseSetEntry(weightKg: w, reps: r, durationSeconds: nil))
                    }
                }
            }

            let note = (obj["note"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let isUni: Bool = (obj["is_unilateral"] as? Bool) ?? Self.isLikelyUnilateralExercise(name)
            parsedExercises.append(
                WorkoutExerciseEntry(
                    name: name,
                    trackingMode: mode,
                    sets: parsedSets,
                    muscleBreakdown: shares,
                    aiExplanation: (note?.isEmpty == false) ? note : nil,
                    detectedByAI: usedLiveAI,
                    rawInputNote: rawInput,
                    isUnilateral: isUni
                )
            )
        }

        guard !parsedExercises.isEmpty else { return nil }
        let summary = ((root["summary"] as? String) ?? "Músculos y series interpretados con IA.").trimmingCharacters(in: .whitespacesAndNewlines)
        return AIAnalyzedExercisesResponse(
            exercises: parsedExercises,
            usedLiveAI: usedLiveAI,
            modelUsed: modelUsed,
            summaryNote: summary
        )
    }

    // MARK: - Local Biomechanical Muscle & Free-Text Sets Parser (Offline / No-Key Resilience)

    nonisolated static func analyzeStrengthLocally(
        inputText: String,
        explicitTrackingMode: ExerciseTrackingMode? = nil,
        explicitSets: [WorkoutExerciseSetEntry]? = nil
    ) -> AIAnalyzedExercisesResponse {
        // Split multi-exercise input by newline, semicolon, or comma when multiple exercises are listed
        let rawSegments = inputText
            .replacingOccurrences(of: ";", with: "\n")
            .components(separatedBy: CharacterSet(charactersIn: "\n,"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let segments = rawSegments.isEmpty ? [inputText.trimmingCharacters(in: .whitespacesAndNewlines)] : rawSegments
        var entries: [WorkoutExerciseEntry] = []

        for seg in segments {
            let parsed = parseSingleLocalSegment(seg, overrideMode: explicitTrackingMode)
            var finalSets = parsed.sets
            var finalMode = parsed.mode
            if let overrideSets = explicitSets, !overrideSets.isEmpty, segments.count == 1 {
                finalSets = overrideSets
                if let m = explicitTrackingMode { finalMode = m }
            }
            let muscles = normalizeMuscleShares(inferBiomechanicalMuscles(for: parsed.cleanName))
            let isUni = Self.isLikelyUnilateralExercise(parsed.cleanName)
            entries.append(
                WorkoutExerciseEntry(
                    name: parsed.cleanName,
                    trackingMode: finalMode,
                    sets: finalSets,
                    muscleBreakdown: muscles,
                    aiExplanation: "Análisis biomecánico local · Puedes ajustar músculos o series antes de guardar.",
                    detectedByAI: false,
                    rawInputNote: seg,
                    isUnilateral: isUni
                )
            )
        }

        return AIAnalyzedExercisesResponse(
            exercises: entries,
            usedLiveAI: false,
            modelUsed: "biomecánico-local",
            summaryNote: entries.count == 1
                ? "Músculos detectados para \(entries[0].name)."
                : "\(entries.count) ejercicios interpretados."
        )
    }

    nonisolated private static func parseSingleLocalSegment(
        _ raw: String,
        overrideMode: ExerciseTrackingMode?
    ) -> (cleanName: String, mode: ExerciseTrackingMode, sets: [WorkoutExerciseSetEntry]) {
        let lower = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)

        // Detect weight in kg or lb (e.g., "80kg", "22.5 kg", "135 lb", "@ 60kg")
        var weightKg: Double = 0
        if let wRegex = try? NSRegularExpression(pattern: "(\\d+(?:[\\.,]\\d+)?)\\s*(kg|kilos?|lb|libras?)\\b", options: [.caseInsensitive]),
           let m = wRegex.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let numRange = Range(m.range(at: 1), in: lower),
           let unitRange = Range(m.range(at: 2), in: lower),
           let val = Double(lower[numRange].replacingOccurrences(of: ",", with: ".")) {
            let unit = String(lower[unitRange])
            let converted = unit.hasPrefix("lb") || unit.hasPrefix("lib") ? (val * 0.453592) : val
            weightKg = max(0, (converted * 2.0).rounded() / 2.0)
        }

        // Detect time-based sets: "3x60s", "4x1min", "3x1m30s", "3 series de 45 segundos", "2x90 seg"
        var sets: [WorkoutExerciseSetEntry] = []
        var detectedMode: ExerciseTrackingMode = overrideMode ?? (isNaturallyTimeBasedExercise(lower) ? .time : .reps)

        let timePatterns = [
            "(\\d+)\\s*(?:x|×|series?\\s+de)\\s*(\\d+)\\s*(?:m|min|minuto|minutos)\\s*(\\d+)?\\s*(?:s|seg|segundo|segundos)?",
            "(\\d+)\\s*(?:x|×|series?\\s+de)\\s*(\\d+)\\s*(?:s|seg|segundo|segundos)\\b"
        ]
        var matchedTime = false
        if let r1 = try? NSRegularExpression(pattern: timePatterns[0], options: [.caseInsensitive]),
           let m = r1.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
           let sRange = Range(m.range(at: 1), in: lower),
           let minRange = Range(m.range(at: 2), in: lower),
           let sCount = Int(lower[sRange]), let mins = Int(lower[minRange]) {
            var extraSec = 0
            if m.range(at: 3).location != NSNotFound, let secRange = Range(m.range(at: 3), in: lower) {
                extraSec = Int(lower[secRange]) ?? 0
            }
            let totalSec = max(mins * 60 + extraSec, 5)
            detectedMode = .time
            matchedTime = true
            for _ in 0..<min(max(sCount, 1), 20) {
                sets.append(WorkoutExerciseSetEntry(weightKg: weightKg, reps: nil, durationSeconds: totalSec))
            }
        } else if let r2 = try? NSRegularExpression(pattern: timePatterns[1], options: [.caseInsensitive]),
                  let m = r2.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
                  let sRange = Range(m.range(at: 1), in: lower),
                  let secRange = Range(m.range(at: 2), in: lower),
                  let sCount = Int(lower[sRange]), let secs = Int(lower[secRange]) {
            detectedMode = .time
            matchedTime = true
            for _ in 0..<min(max(sCount, 1), 20) {
                sets.append(WorkoutExerciseSetEntry(weightKg: weightKg, reps: nil, durationSeconds: max(secs, 5)))
            }
        }

        // Detect reps-based sets: "4x10", "3 series de 12", "5x5"
        if !matchedTime {
            if let rRep = try? NSRegularExpression(pattern: "(\\d+)\\s*(?:x|×|series?\\s+de)\\s*(\\d+)(?!\\s*(?:s|seg|m|min))", options: [.caseInsensitive]),
               let m = rRep.firstMatch(in: lower, range: NSRange(lower.startIndex..., in: lower)),
               let sRange = Range(m.range(at: 1), in: lower),
               let repRange = Range(m.range(at: 2), in: lower),
               let sCount = Int(lower[sRange]), let repCount = Int(lower[repRange]) {
                detectedMode = .reps
                for _ in 0..<min(max(sCount, 1), 20) {
                    sets.append(WorkoutExerciseSetEntry(weightKg: weightKg, reps: max(repCount, 1), durationSeconds: nil))
                }
            }
        }

        // Strip leading list markers ("1.", "2)", "-", "•", "*") and numeric set/weight expressions
        var clean = raw
        let stripPatterns = [
            "^\\s*(?:\\d+[\\.\\)\\-:]|[•\\-\\*])\\s*",
            "\\b\\d+\\s*(?:x|×|series?\\s+de)\\s*\\d+(?:\\s*(?:m|min|minutos?|s|seg|segundos?|reps?|repeticiones?)(?:\\s*\\d+\\s*(?:s|seg)?)?)?",
            "(?:con|a|@)?\\s*\\d+(?:[\\.,]\\d+)?\\s*(?:kg|kilos?|lb|libras?)\\b",
            "\\b(?:peso corporal|bodyweight|sin peso)\\b"
        ]
        for pat in stripPatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                clean = rx.stringByReplacingMatches(in: clean, range: NSRange(clean.startIndex..., in: clean), withTemplate: " ")
            }
        }
        clean = clean
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",-:@·")))
        if clean.isEmpty { clean = raw.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let first = clean.first, first.isLowercase {
            clean = first.uppercased() + String(clean.dropFirst())
        }
        return (clean, detectedMode, sets)
    }

    nonisolated static func isNaturallyTimeBasedExercise(_ normalizedLower: String) -> Bool {
        let timeKeywords = [
            "plancha", "plank", "isometric", "wall sit", "silla", "farmer", "granjero",
            "dead hang", "colgad", "cuelgue", "l-sit", "hollow", "puente isometrico",
            "paseo", "carry", "hold", "aguante", "estatico", "superman"
        ]
        return timeKeywords.contains(where: { normalizedLower.contains($0) })
    }

    nonisolated static func isNaturallyBodyweightExercise(_ normalizedLower: String) -> Bool {
        if normalizedLower.contains("peso corporal") || normalizedLower.contains("sin peso") || normalizedLower.contains("bodyweight") {
            return true
        }
        let externalLoadHints = [
            "barra", "mancuerna", "polea", "maquina", "disco", "kettlebell", "pesa rusa",
            "lastrad", "con peso", "smith", "multipower", "cable"
        ]
        if externalLoadHints.contains(where: { normalizedLower.contains($0) }) {
            return false
        }
        let bwKeywords = [
            "dominada", "pull up", "pullup", "chin up", "chinup", "flexion", "push up", "pushup",
            "fondo", "dip", "plancha", "plank", "dead hang", "cuelgue", "colgad", "l-sit",
            "hollow", "wall sit", "superman", "burpee", "mountain climber", "abdominal",
            "crunch", "elevacion de piernas", "puente de gluteo", "pistol"
        ]
        return bwKeywords.contains(where: { normalizedLower.contains($0) })
    }

    nonisolated static func resolveMuscleKind(_ raw: String) -> MuscleGroupKind? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = MuscleGroupKind(rawValue: trimmed) { return exact }
        let low = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        if let exactFold = MuscleGroupKind.allCases.first(where: {
            $0.rawValue.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale) == low
        }) {
            return exactFold
        }
        if low.contains("pecho") || low.contains("pectoral") || low.contains("chest") { return .pectorales }
        if low.contains("dorsal") || low.contains("lat") { return .dorsales }
        if low.contains("espalda alta") || low.contains("romboid") || low.contains("upper back") || low.contains("espalda") { return .espaldaAlta }
        if low.contains("trapecio") || low.contains("trap") { return .trapecio }
        if low.contains("lumbar") || low.contains("erector") || low.contains("espalda baja") || low.contains("lower back") { return .lumbares }
        if low.contains("manguito") || low.contains("rotador") || low.contains("rotator") { return .manguitoRotador }
        if low.contains("hombro") || low.contains("deltoid") || low.contains("shoulder") { return .hombros }
        if low.contains("tricep") { return .triceps }
        if low.contains("bicep") || low.contains("braquial") { return .biceps }
        if low.contains("antebrazo") || low.contains("forearm") || low.contains("agarre") { return .antebrazo }
        if low.contains("cuello") || low.contains("neck") { return .cuello }
        if low.contains("oblicuo") || low.contains("oblique") { return .oblicuos }
        if low.contains("abdom") || low.contains("core") || low.contains("abs") { return .abdominales }
        if low.contains("cuadricep") || low.contains("quad") { return .cuadriceps }
        if low.contains("isquio") || low.contains("femoral") || low.contains("hamstring") { return .isquiotibiales }
        if low.contains("glute") { return .gluteos }
        if low.contains("pantorrilla") || low.contains("gemelo") || low.contains("soleo") || low.contains("calf") || low.contains("calves") { return .pantorrillas }
        if low.contains("flexor") || low.contains("psoas") || low.contains("cadera") || low.contains("hip") { return .flexoresCadera }
        if low.contains("abductor") { return .abductores }
        if low.contains("aductor") || low.contains("adductor") { return .aductores }
        return nil
    }

    nonisolated static func inferBiomechanicalMuscles(for exerciseName: String) -> [MuscleShareEntry] {
        let low = exerciseName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        func buildCatalogShares(_ cat: StrengthCatalogExercise) -> [MuscleShareEntry] {
            var list: [MuscleShareEntry] = []
            let primShare = cat.secondaryMuscles.isEmpty ? 100 : 70
            let secShare = cat.secondaryMuscles.isEmpty ? 0 : 30
            let perPrim = max(1, primShare / max(cat.primaryMuscles.count, 1))
            for m in cat.primaryMuscles { list.append(MuscleShareEntry(muscle: m, sharePct: perPrim, isPrimary: true)) }
            if !cat.secondaryMuscles.isEmpty {
                let perSec = max(1, secShare / cat.secondaryMuscles.count)
                for m in cat.secondaryMuscles { list.append(MuscleShareEntry(muscle: m, sharePct: perSec, isPrimary: false)) }
            }
            return normalizeMuscleShares(list)
        }

        // 1. Exact built-in catalog match first (never shadows specialized variants like "Dominadas supinas" or "Peso muerto sumo")
        if let exactCat = StrengthCatalogExercise.all.first(where: {
            $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale) == low
        }) {
            return buildCatalogShares(exactCat)
        }

        // Comprehensive Spanish + English biomechanical rules (differentiating angle, grip, stance & laterality)
        if low.contains("press cerrado") || low.contains("close grip") || low.contains("agarre cerrado") {
            return [
                MuscleShareEntry(muscle: .triceps, sharePct: 50, isPrimary: true),
                MuscleShareEntry(muscle: .pectorales, sharePct: 35, isPrimary: true),
                MuscleShareEntry(muscle: .hombros, sharePct: 15, isPrimary: false)
            ]
        }
        if low.contains("press banca") || low.contains("bench press") || low.contains("pecho") || low.contains("apertura") || low.contains("cruce") || low.contains("pec deck") || low.contains("flexion") || low.contains("push up") || low.contains("pushup") || low.contains("chest") {
            if low.contains("apertura") || low.contains("cruce") || low.contains("pec deck") || low.contains("fly") {
                return [
                    MuscleShareEntry(muscle: .pectorales, sharePct: 82, isPrimary: true),
                    MuscleShareEntry(muscle: .hombros, sharePct: 18, isPrimary: false)
                ]
            }
            if low.contains("inclinad") {
                return [
                    MuscleShareEntry(muscle: .pectorales, sharePct: 52, isPrimary: true),
                    MuscleShareEntry(muscle: .hombros, sharePct: 28, isPrimary: true),
                    MuscleShareEntry(muscle: .triceps, sharePct: 20, isPrimary: false)
                ]
            }
            if low.contains("declinad") {
                return [
                    MuscleShareEntry(muscle: .pectorales, sharePct: 65, isPrimary: true),
                    MuscleShareEntry(muscle: .triceps, sharePct: 23, isPrimary: false),
                    MuscleShareEntry(muscle: .hombros, sharePct: 12, isPrimary: false)
                ]
            }
            return [
                MuscleShareEntry(muscle: .pectorales, sharePct: 60, isPrimary: true),
                MuscleShareEntry(muscle: .triceps, sharePct: 22, isPrimary: false),
                MuscleShareEntry(muscle: .hombros, sharePct: 18, isPrimary: false)
            ]
        }
        if low.contains("fondo") || low.contains("dip") {
            return [
                MuscleShareEntry(muscle: .triceps, sharePct: 45, isPrimary: true),
                MuscleShareEntry(muscle: .pectorales, sharePct: 35, isPrimary: true),
                MuscleShareEntry(muscle: .hombros, sharePct: 20, isPrimary: false)
            ]
        }
        if low.contains("pajaro") || low.contains("deltoide posterior") || low.contains("rear delt") || low.contains("reverse fly") || low.contains("apertura inversa") {
            return [
                MuscleShareEntry(muscle: .hombros, sharePct: 55, isPrimary: true),
                MuscleShareEntry(muscle: .espaldaAlta, sharePct: 28, isPrimary: false),
                MuscleShareEntry(muscle: .trapecio, sharePct: 17, isPrimary: false)
            ]
        }
        if low.contains("press militar") || low.contains("press hombro") || low.contains("overhead") || low.contains("arnold") || low.contains("hombro") || low.contains("elevacion lateral") || low.contains("elevaciones laterales") || low.contains("deltoid") {
            if low.contains("lateral") {
                return [
                    MuscleShareEntry(muscle: .hombros, sharePct: 82, isPrimary: true),
                    MuscleShareEntry(muscle: .trapecio, sharePct: 18, isPrimary: false)
                ]
            }
            return [
                MuscleShareEntry(muscle: .hombros, sharePct: 60, isPrimary: true),
                MuscleShareEntry(muscle: .triceps, sharePct: 25, isPrimary: false),
                MuscleShareEntry(muscle: .trapecio, sharePct: 15, isPrimary: false)
            ]
        }
        if low.contains("face pull") || low.contains("rotacion externa") || low.contains("manguito") {
            return [
                MuscleShareEntry(muscle: .manguitoRotador, sharePct: 45, isPrimary: true),
                MuscleShareEntry(muscle: .espaldaAlta, sharePct: 30, isPrimary: true),
                MuscleShareEntry(muscle: .hombros, sharePct: 15, isPrimary: false),
                MuscleShareEntry(muscle: .trapecio, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("dominada") || low.contains("pull up") || low.contains("pullup") || low.contains("chin up") || low.contains("jalon") || low.contains("lat pulldown") || low.contains("pullover") {
            if low.contains("supin") || low.contains("chin up") || low.contains("chinup") {
                return [
                    MuscleShareEntry(muscle: .dorsales, sharePct: 45, isPrimary: true),
                    MuscleShareEntry(muscle: .biceps, sharePct: 30, isPrimary: true),
                    MuscleShareEntry(muscle: .espaldaAlta, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .antebrazo, sharePct: 10, isPrimary: false)
                ]
            }
            if low.contains("pullover") {
                return [
                    MuscleShareEntry(muscle: .dorsales, sharePct: 65, isPrimary: true),
                    MuscleShareEntry(muscle: .pectorales, sharePct: 20, isPrimary: false),
                    MuscleShareEntry(muscle: .triceps, sharePct: 15, isPrimary: false)
                ]
            }
            return [
                MuscleShareEntry(muscle: .dorsales, sharePct: 50, isPrimary: true),
                MuscleShareEntry(muscle: .espaldaAlta, sharePct: 22, isPrimary: false),
                MuscleShareEntry(muscle: .biceps, sharePct: 18, isPrimary: false),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("remo") || low.contains("row") || low.contains("espalda") {
            if Self.isLikelyUnilateralExercise(low) {
                return [
                    MuscleShareEntry(muscle: .dorsales, sharePct: 44, isPrimary: true),
                    MuscleShareEntry(muscle: .espaldaAlta, sharePct: 26, isPrimary: true),
                    MuscleShareEntry(muscle: .biceps, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .oblicuos, sharePct: 8, isPrimary: false),
                    MuscleShareEntry(muscle: .antebrazo, sharePct: 7, isPrimary: false)
                ]
            }
            return [
                MuscleShareEntry(muscle: .espaldaAlta, sharePct: 38, isPrimary: true),
                MuscleShareEntry(muscle: .dorsales, sharePct: 32, isPrimary: true),
                MuscleShareEntry(muscle: .biceps, sharePct: 15, isPrimary: false),
                MuscleShareEntry(muscle: .lumbares, sharePct: 15, isPrimary: false)
            ]
        }
        if low.contains("tricep") || low.contains("frances") || low.contains("rompecraneo") || low.contains("patada") || low.contains("pushdown") || low.contains("katana") || low.contains("tras nuca") {
            return [
                MuscleShareEntry(muscle: .triceps, sharePct: 88, isPrimary: true),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 12, isPrimary: false)
            ]
        }
        if low.contains("curl femoral") || low.contains("femoral") || low.contains("isquio") || low.contains("nordic") {
            return [
                MuscleShareEntry(muscle: .isquiotibiales, sharePct: 78, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 12, isPrimary: false),
                MuscleShareEntry(muscle: .pantorrillas, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("martillo") || low.contains("hammer") {
            return [
                MuscleShareEntry(muscle: .biceps, sharePct: 60, isPrimary: true),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 40, isPrimary: true)
            ]
        }
        if low.contains("bicep") || low.contains("curl") || low.contains("predicador") {
            return [
                MuscleShareEntry(muscle: .biceps, sharePct: 78, isPrimary: true),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 22, isPrimary: false)
            ]
        }
        if low.contains("peso muerto") || low.contains("deadlift") || low.contains("rumano") || low.contains("rdl") || low.contains("buenos dias") || low.contains("good morning") {
            if low.contains("sumo") {
                return [
                    MuscleShareEntry(muscle: .gluteos, sharePct: 30, isPrimary: true),
                    MuscleShareEntry(muscle: .aductores, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .cuadriceps, sharePct: 20, isPrimary: false),
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .lumbares, sharePct: 10, isPrimary: false)
                ]
            }
            if low.contains("rumano") || low.contains("rdl") || low.contains("rigidas") {
                return [
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 48, isPrimary: true),
                    MuscleShareEntry(muscle: .gluteos, sharePct: 32, isPrimary: true),
                    MuscleShareEntry(muscle: .lumbares, sharePct: 15, isPrimary: false),
                    MuscleShareEntry(muscle: .antebrazo, sharePct: 5, isPrimary: false)
                ]
            }
            return [
                MuscleShareEntry(muscle: .isquiotibiales, sharePct: 32, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 30, isPrimary: true),
                MuscleShareEntry(muscle: .lumbares, sharePct: 22, isPrimary: false),
                MuscleShareEntry(muscle: .trapecio, sharePct: 10, isPrimary: false),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 6, isPrimary: false)
            ]
        }
        if low.contains("hip thrust") || low.contains("puente de gluteo") || low.contains("glute") || low.contains("patada de gluteo") {
            return [
                MuscleShareEntry(muscle: .gluteos, sharePct: 65, isPrimary: true),
                MuscleShareEntry(muscle: .isquiotibiales, sharePct: 20, isPrimary: false),
                MuscleShareEntry(muscle: .cuadriceps, sharePct: 10, isPrimary: false),
                MuscleShareEntry(muscle: .lumbares, sharePct: 5, isPrimary: false)
            ]
        }
        if low.contains("extension de cuadriceps") || low.contains("extension cuadriceps") || low.contains("leg extension") {
            return [MuscleShareEntry(muscle: .cuadriceps, sharePct: 100, isPrimary: true)]
        }
        if low.contains("sentadilla") || low.contains("squat") || low.contains("prensa") || low.contains("leg press") || low.contains("zancada") || low.contains("lunge") || low.contains("bulgara") || low.contains("hack") || low.contains("sissy") || low.contains("wall sit") || low.contains("step up") {
            if low.contains("frontal") || low.contains("hack") || low.contains("sissy") {
                return [
                    MuscleShareEntry(muscle: .cuadriceps, sharePct: 62, isPrimary: true),
                    MuscleShareEntry(muscle: .gluteos, sharePct: 22, isPrimary: false),
                    MuscleShareEntry(muscle: .abdominales, sharePct: 10, isPrimary: false),
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 6, isPrimary: false)
                ]
            }
            if low.contains("bulgara") || low.contains("zancada") || low.contains("lunge") || low.contains("step up") {
                return [
                    MuscleShareEntry(muscle: .cuadriceps, sharePct: 45, isPrimary: true),
                    MuscleShareEntry(muscle: .gluteos, sharePct: 35, isPrimary: true),
                    MuscleShareEntry(muscle: .isquiotibiales, sharePct: 12, isPrimary: false),
                    MuscleShareEntry(muscle: .abductores, sharePct: 8, isPrimary: false)
                ]
            }
            return [
                MuscleShareEntry(muscle: .cuadriceps, sharePct: 48, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 30, isPrimary: true),
                MuscleShareEntry(muscle: .isquiotibiales, sharePct: 12, isPrimary: false),
                MuscleShareEntry(muscle: .abdominales, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("gemelo") || low.contains("pantorrilla") || low.contains("talon") || low.contains("soleo") || low.contains("calf") {
            return [MuscleShareEntry(muscle: .pantorrillas, sharePct: 100, isPrimary: true)]
        }
        if low.contains("abductor") {
            return [
                MuscleShareEntry(muscle: .abductores, sharePct: 70, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 30, isPrimary: false)
            ]
        }
        if low.contains("aductor") {
            return [MuscleShareEntry(muscle: .aductores, sharePct: 100, isPrimary: true)]
        }
        if low.contains("farmer") || low.contains("granjero") || low.contains("dead hang") || low.contains("cuelgue") || low.contains("colgad") || low.contains("antebrazo") || low.contains("muneca") {
            return [
                MuscleShareEntry(muscle: .antebrazo, sharePct: 45, isPrimary: true),
                MuscleShareEntry(muscle: .trapecio, sharePct: 30, isPrimary: true),
                MuscleShareEntry(muscle: .abdominales, sharePct: 15, isPrimary: false),
                MuscleShareEntry(muscle: .hombros, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("encogimiento") || low.contains("shrug") || low.contains("trapecio") {
            return [
                MuscleShareEntry(muscle: .trapecio, sharePct: 75, isPrimary: true),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 15, isPrimary: false),
                MuscleShareEntry(muscle: .cuello, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("plancha lateral") || low.contains("side plank") || low.contains("oblicuo") || low.contains("pallof") || low.contains("russian twist") || low.contains("giro ruso") || low.contains("woodchop") {
            return [
                MuscleShareEntry(muscle: .oblicuos, sharePct: 55, isPrimary: true),
                MuscleShareEntry(muscle: .abdominales, sharePct: 30, isPrimary: true),
                MuscleShareEntry(muscle: .lumbares, sharePct: 15, isPrimary: false)
            ]
        }
        if low.contains("plancha") || low.contains("plank") || low.contains("abdom") || low.contains("crunch") || low.contains("rueda") || low.contains("ab wheel") || low.contains("hollow") || low.contains("dead bug") || low.contains("elevacion de piernas") || low.contains("l-sit") || low.contains("core") || low.contains("dragon") {
            return [
                MuscleShareEntry(muscle: .abdominales, sharePct: 60, isPrimary: true),
                MuscleShareEntry(muscle: .oblicuos, sharePct: 20, isPrimary: false),
                MuscleShareEntry(muscle: .flexoresCadera, sharePct: 10, isPrimary: false),
                MuscleShareEntry(muscle: .lumbares, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("hiperextension") || low.contains("lumbar") || low.contains("superman") {
            return [
                MuscleShareEntry(muscle: .lumbares, sharePct: 65, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 25, isPrimary: false),
                MuscleShareEntry(muscle: .isquiotibiales, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("cuello") || low.contains("neck") {
            return [MuscleShareEntry(muscle: .cuello, sharePct: 100, isPrimary: true)]
        }

        // 2. Partial built-in catalog fallback after specialized angle/grip/stance rules
        if let partialCat = StrengthCatalogExercise.all.first(where: {
            let cLow = $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            return low.contains(cLow) || cLow.contains(low)
        }) {
            return buildCatalogShares(partialCat)
        }

        // 3. Neutral compound fallback when exercise name is completely unknown offline
        return [
            MuscleShareEntry(muscle: .abdominales, sharePct: 40, isPrimary: true),
            MuscleShareEntry(muscle: .cuadriceps, sharePct: 30, isPrimary: false),
            MuscleShareEntry(muscle: .hombros, sharePct: 30, isPrimary: false)
        ]
    }

    nonisolated static func normalizeMuscleShares(_ raw: [MuscleShareEntry]) -> [MuscleShareEntry] {
        guard !raw.isEmpty else { return [] }
        // Deduplicate by `MuscleGroupKind` first so SwiftUI `ForEach` IDs never collide and loads never double-count
        var merged: [MuscleShareEntry] = []
        merged.reserveCapacity(raw.count)
        for item in raw {
            let clamped = max(item.sharePct, 1)
            if let idx = merged.firstIndex(where: { $0.muscle == item.muscle }) {
                merged[idx].sharePct += clamped
                merged[idx].isPrimary = merged[idx].isPrimary || item.isPrimary
            } else {
                merged.append(MuscleShareEntry(muscle: item.muscle, sharePct: clamped, isPrimary: item.isPrimary))
            }
        }
        let sorted = merged.sorted {
            if $0.sharePct != $1.sharePct { return $0.sharePct > $1.sharePct }
            if $0.isPrimary != $1.isPrimary { return $0.isPrimary && !$1.isPrimary }
            return $0.muscle.rawValue < $1.muscle.rawValue
        }
        let total = max(sorted.reduce(0) { $0 + max($1.sharePct, 1) }, 1)
        var out: [MuscleShareEntry] = []
        var used = 0
        for (idx, item) in sorted.enumerated() {
            if idx == sorted.count - 1 {
                out.append(MuscleShareEntry(muscle: item.muscle, sharePct: max(1, 100 - used), isPrimary: item.isPrimary))
            } else {
                let p = max(1, Int((Double(max(item.sharePct, 1)) / Double(total) * 100.0).rounded()))
                out.append(MuscleShareEntry(muscle: item.muscle, sharePct: p, isPrimary: item.isPrimary))
                used += p
            }
        }
        let sum = out.reduce(0) { $0 + $1.sharePct }
        if sum != 100, !out.isEmpty {
            out[0].sharePct = max(1, out[0].sharePct + (100 - sum))
        }
        return out
    }

    // MARK: - Live 200 Hz VBT Free-Text AI Exercise Interpreter (Zero Hardcoded Catalog!)

    /// Interprets ANY free-text exercise name or conversational strength instruction
    /// (e.g. "Press inclinado en máquina convergente 70kg hipertrofia", "Remo Pendlay", "Dominadas supinas 15kg")
    /// into a full VBT biomechanical profile (`mvtMs`, `pattern`, `dominantAxis`, `isBilateral`,
    /// `bodyweightFactor`, `muscleBreakdown`, `suggestedGoal`, `extractedWeightKg`, and coaching cue).
    func interpretLiveVbtExerciseWithAI(
        exerciseQuery: String,
        apiKey: String,
        selectedModel: String,
        allowCloudAI: Bool = true,
        allowKeylessFallback: Bool = false
    ) async -> VbtAiExerciseProfile {
        let trimmed = exerciseQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return Self.interpretLiveVbtExerciseLocally("Ejercicio libre")
        }

        let cleanKey = Self.sanitizeApiKey(apiKey)
        let model = selectedModel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "auto" : selectedModel
        let validMuscleList = MuscleGroupKind.allCases.map(\.rawValue).joined(separator: ", ")

        let sysPrompt = """
        Eres un científico del deporte especialista en entrenamiento basado en velocidad (VBT, González-Badillo / Banyard / Weakley) y biomecánica dentro de Improving.
        El usuario escribirá el nombre LIBRE de cualquier ejercicio de fuerza (en español o inglés, máquina, barra, mancuerna, polea, calistenia o variante específica) y opcionalmente el peso o el objetivo (potencia, fuerza, hipertrofia, fallo).
        Debes devolver ÚNICAMENTE un objeto JSON válido sin markdown ni texto extra con esta estructura exacta:
        {
          "canonical_name": "Nombre limpio y preciso del ejercicio en español (sin peso ni objetivo)",
          "motion_pattern": "push_from_top" | "pull_from_bottom",
          "dominant_axis": "vertical" | "horizontal" | "auto",
          "is_bilateral": true | false,
          "mvt_ms": 0.18,
          "typical_slope_per_pct_1rm": -0.012,
          "bodyweight_factor": 0.0,
          "suggested_goal": "power" | "strength" | "hypertrophy" | "failure",
          "extracted_weight_kg": null,
          "muscles": [
            {"muscle": "Pectorales", "share_pct": 55, "is_primary": true},
            {"muscle": "Hombros", "share_pct": 25, "is_primary": false},
            {"muscle": "Tríceps", "share_pct": 20, "is_primary": false}
          ],
          "biomechanical_cue": "Consejo técnico corto en español (máx 110 caracteres) para maximizar simetría y velocidad."
        }

        REGLAS CIENTÍFICAS ESTRICTAS:
        - `muscles`: usa ÚNICAMENTE nombres exactos de [\(validMuscleList)] cuya suma de `share_pct` sea 100.
        - `motion_pattern`: "push_from_top" si primero bajas controlando (excéntrica) y luego empujas/subes (press banca, press militar, sentadilla, fondos, flexiones, press francés); "pull_from_bottom" si primero tiras/subes (concéntrica) desde reposo (remo, jalón, dominadas, peso muerto, curl bíceps, elevaciones laterales, hip thrust, encogimientos).
        - `dominant_axis`: "horizontal" para remos en polea baja/máquina sentado, aperturas en máquina o face pull; "vertical" para presses, sentadillas, dominadas, jalones, peso muerto, remo con barra/Pendlay, curls; "auto" si es híbrido o diagonal.
        - `is_bilateral`: true si ambos brazos trabajan simultáneamente (permite análisis de asimetría Izq vs Der a 200 Hz); false si es unilateral ("a una mano", "un brazo", "alterno", "unilateral", "single arm").
        - `mvt_ms` (Velocidad Mínima en 1RM, rango 0.14–0.48 m/s): press banca/pecho ~0.17–0.19, press militar/hombro ~0.19–0.21, peso muerto ~0.15–0.17, sentadilla/prensa ~0.30–0.32, dominadas ~0.23, remos ~0.38–0.44, aislamientos/curls ~0.24–0.28.
        - `typical_slope_per_pct_1rm`: pendiente negativa típica m/s por cada +1 % de 1RM (entre -0.010 y -0.017; ej. -0.012 banca/militar, -0.013 sentadilla, -0.015 remos).
        - `bodyweight_factor`: 0.0 si el peso se introduce externo; 0.88 dominadas, 0.85 fondos, 0.65 flexiones (para que la potencia y el 1RM incluyan peso corporal + lastre).
        - `extracted_weight_kg`: solo si el usuario escribió explícitamente un peso (convierte lb a kg redondeado a 0.5 kg); si no escribió peso, devuelve null.
        - `suggested_goal`: si el usuario mencionó potencia/explosivo -> "power"; fuerza/pesado -> "strength"; hipertrofia/volumen -> "hypertrophy"; fallo -> "failure". Si no lo mencionó, elige "strength" para básicos compuestos pesados y "hypertrophy" para máquinas/mancuernas/aislamiento.
        """

        let userPrompt = "Interpreta este ejercicio para el Laboratorio Bilateral VBT 200 Hz: «\(trimmed)»."

        // Tier 1: Live Gemini API (JSON mode)
        if allowCloudAI && !cleanKey.isEmpty {
            let candidates = await resolveCandidateModels(apiKey: cleanKey, selectedModel: model, forceDiscovery: model == "auto")
            for m in candidates.prefix(3) {
                let res = await callGeminiMultimodalJson(
                    prompt: userPrompt,
                    sysPrompt: sysPrompt,
                    jpegImageData: nil,
                    apiKey: cleanKey,
                    model: m
                )
                if let raw = res.text,
                   let parsed = Self.parseLiveVbtExerciseProfileJson(raw, fallbackQuery: trimmed, usedLiveAI: true, modelUsed: m) {
                    return parsed
                }
                if res.statusCode == 401 || res.statusCode == 403 { break }
            }
        }

        // Tier 2: Optional Keyless Cloud Fallback
        if allowCloudAI && allowKeylessFallback {
            if let raw = await callKeylessCloudOneShot(prompt: userPrompt, sysPrompt: sysPrompt, seed: nextSeed()),
               let parsed = Self.parseLiveVbtExerciseProfileJson(raw, fallbackQuery: trimmed, usedLiveAI: true, modelUsed: "improving-cloud") {
                return parsed
            }
        }

        // Tier 3: Deterministic Offline VBT Biomechanical Interpreter
        return Self.interpretLiveVbtExerciseLocally(trimmed)
    }

    nonisolated static func parseLiveVbtExerciseProfileJson(
        _ raw: String,
        fallbackQuery: String,
        usedLiveAI: Bool,
        modelUsed: String
    ) -> VbtAiExerciseProfile? {
        var cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["```json", "```JSON", "```"] {
            if cleaned.hasPrefix(prefix) { cleaned = String(cleaned.dropFirst(prefix.count)) }
        }
        if cleaned.hasSuffix("```") { cleaned = String(cleaned.dropLast(3)) }
        cleaned = cleaned.trimmingCharacters(in: .whitespacesAndNewlines)

        guard let s = cleaned.firstIndex(of: "{"), let e = cleaned.lastIndex(of: "}"), e > s,
              let data = String(cleaned[s...e]).data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        let localBaseline = interpretLiveVbtExerciseLocally(fallbackQuery)
        let rawName = ((root["canonical_name"] as? String) ?? (root["name"] as? String) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let canonicalName = rawName.isEmpty ? localBaseline.canonicalName : rawName

        let patStr = ((root["motion_pattern"] as? String) ?? "").lowercased()
        let pattern: VbtExercisePattern = {
            if patStr.contains("pull") { return .pullFromBottom }
            if patStr.contains("push") { return .pushFromTop }
            return localBaseline.pattern
        }()

        let axisStr = ((root["dominant_axis"] as? String) ?? "").lowercased()
        let dominantAxis: VbtDominantAxis = {
            if axisStr.contains("horiz") { return .horizontal }
            if axisStr.contains("vert") { return .vertical }
            if axisStr.contains("auto") { return .auto }
            return localBaseline.dominantAxis
        }()

        let isBilateral = (root["is_bilateral"] as? Bool) ?? localBaseline.isBilateral

        let mvtMs: Double = {
            if let n = root["mvt_ms"] as? NSNumber {
                return min(max(n.doubleValue, 0.14), 0.50)
            }
            return localBaseline.mvtMs
        }()

        let slopePerPct: Double = {
            if let n = root["typical_slope_per_pct_1rm"] as? NSNumber {
                let rawS = n.doubleValue > 0 ? -n.doubleValue : n.doubleValue
                return min(max(rawS, -0.020), -0.008)
            }
            return localBaseline.typicalSlopePerPct1Rm
        }()

        let bwFactor: Double = {
            if let n = root["bodyweight_factor"] as? NSNumber {
                return min(max(n.doubleValue, 0.0), 1.0)
            }
            return localBaseline.bodyweightFactor
        }()

        let goalStr = ((root["suggested_goal"] as? String) ?? "").lowercased()
        let suggestedGoal: VbtTrainingGoal = {
            if goalStr.contains("power") || goalStr.contains("potenc") { return .power }
            if goalStr.contains("strength") || goalStr.contains("fuerza") { return .strength }
            if goalStr.contains("hyper") || goalStr.contains("hiper") { return .hypertrophy }
            if goalStr.contains("fail") || goalStr.contains("fallo") { return .technicalFailure }
            return localBaseline.suggestedGoal
        }()

        let extractedWeightKg: Double? = {
            if let n = root["extracted_weight_kg"] as? NSNumber, n.doubleValue > 0 {
                return (n.doubleValue * 2.0).rounded() / 2.0
            }
            return localBaseline.extractedWeightKg
        }()

        var shares: [MuscleShareEntry] = []
        if let mArr = root["muscles"] as? [[String: Any]] {
            for mObj in mArr {
                guard let rawMuscle = (mObj["muscle"] as? String) ?? (mObj["name"] as? String),
                      let resolved = resolveMuscleKind(rawMuscle) else { continue }
                let pct = max(1, Int(((mObj["share_pct"] as? NSNumber)?.doubleValue ?? 20.0).rounded()))
                let isPrim = (mObj["is_primary"] as? Bool) ?? (pct >= 30)
                if let dupIdx = shares.firstIndex(where: { $0.muscle == resolved }) {
                    shares[dupIdx].sharePct += pct
                    shares[dupIdx].isPrimary = shares[dupIdx].isPrimary || isPrim
                } else {
                    shares.append(MuscleShareEntry(muscle: resolved, sharePct: pct, isPrimary: isPrim))
                }
            }
        }
        let finalMuscles = shares.isEmpty ? localBaseline.muscleBreakdown : normalizeMuscleShares(shares)
        let cueRaw = ((root["biomechanical_cue"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let cue = cueRaw.isEmpty ? localBaseline.biomechanicalCue : cueRaw

        return VbtAiExerciseProfile(
            canonicalName: canonicalName,
            muscleBreakdown: finalMuscles,
            pattern: pattern,
            dominantAxis: dominantAxis,
            isBilateral: isBilateral,
            mvtMs: (mvtMs * 100.0).rounded() / 100.0,
            typicalSlopePerPct1Rm: (slopePerPct * 1000.0).rounded() / 1000.0,
            bodyweightFactor: (bwFactor * 100.0).rounded() / 100.0,
            suggestedGoal: suggestedGoal,
            extractedWeightKg: extractedWeightKg,
            biomechanicalCue: cue,
            usedLiveAI: usedLiveAI,
            modelUsed: modelUsed
        )
    }

    /// Rich deterministic offline VBT biomechanical profile resolver for any free-text exercise name.
    nonisolated static func interpretLiveVbtExerciseLocally(_ rawQuery: String) -> VbtAiExerciseProfile {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let low = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)

        // 1. Extract optional weight (kg / lb)
        var extractedWeight: Double? = nil
        if let wRegex = try? NSRegularExpression(pattern: "(\\d+(?:[\\.,]\\d+)?)\\s*(kg|kilos?|lb|libras?)\\b", options: [.caseInsensitive]),
           let m = wRegex.firstMatch(in: low, range: NSRange(low.startIndex..., in: low)),
           let numRange = Range(m.range(at: 1), in: low),
           let unitRange = Range(m.range(at: 2), in: low),
           let val = Double(low[numRange].replacingOccurrences(of: ",", with: ".")) {
            let unit = String(low[unitRange])
            let converted = unit.hasPrefix("lb") || unit.hasPrefix("lib") ? (val * 0.453592) : val
            let rounded = (converted * 2.0).rounded() / 2.0
            if rounded > 0 { extractedWeight = rounded }
        }

        // 2. Detect explicit training goal keyword in prompt
        let explicitGoal: VbtTrainingGoal? = {
            if low.contains("potencia") || low.contains("explosiv") || low.contains("velocidad") || low.contains("power") { return .power }
            if low.contains("hipertrofia") || low.contains("volumen") || low.contains("hypertrophy") { return .hypertrophy }
            if low.contains("fallo") || low.contains("al limite") || low.contains("failure") { return .technicalFailure }
            if low.contains("fuerza") || low.contains("pesado") || low.contains("1rm") || low.contains("strength") { return .strength }
            return nil
        }()

        // 3. Clean exercise name by stripping weight & goal modifiers
        var clean = trimmed
        let stripPatterns = [
            "(?:con|a|@|de)?\\s*\\d+(?:[\\.,]\\d+)?\\s*(?:kg|kilos?|lb|libras?)\\b",
            "\\b(?:para|modo|objetivo)?\\s*(?:potencia|hipertrofia|fuerza|fallo\\s*tecnico|fallo|explosivo)\\b",
            "\\b\\d+\\s*(?:x|×)\\s*\\d+\\b"
        ]
        for pat in stripPatterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                clean = rx.stringByReplacingMatches(in: clean, range: NSRange(clean.startIndex..., in: clean), withTemplate: " ")
            }
        }
        clean = clean
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",-:@·")))
        if clean.isEmpty { clean = trimmed.isEmpty ? "Ejercicio libre" : trimmed }
        if let first = clean.first, first.isLowercase {
            clean = first.uppercased() + String(clean.dropFirst())
        }

        let cleanLow = clean.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
        let muscles = normalizeMuscleShares(inferBiomechanicalMuscles(for: clean))
        let pattern = VbtExercisePattern.infer(from: clean)

        // 4. Unilateral vs Bilateral detection
        let isBilateral = !Self.isLikelyUnilateralExercise(cleanLow)

        // 5. Dominant axis detection (horizontal cable/machine rows & chest flys vs vertical lifts)
        let horizontalKeywords = [
            "polea baja", "gironda", "sentado", "seated", "en maquina", "maquina", "cable",
            "face pull", "apertura", "pec deck", "cruce", "horizontal", "chest supported", "seal row"
        ]
        let isHorizontalPullOrFly = (cleanLow.contains("remo") || cleanLow.contains("row") || cleanLow.contains("face pull") || cleanLow.contains("apertura") || cleanLow.contains("cruce"))
            && horizontalKeywords.contains(where: { cleanLow.contains($0) })
        let dominantAxis: VbtDominantAxis = isHorizontalPullOrFly ? .horizontal : .vertical

        // 6. Exercise-specific MVT (Minimal Velocity Threshold at 1RM, González-Badillo / Banyard / Weakley),
        //    slope per %1RM, bodyweight factor, default goal, and coaching cue
        var mvtMs = 0.22
        var slopePerPct = -0.012
        var bwFactor = 0.0
        var defaultGoal: VbtTrainingGoal = .hypertrophy
        var cue = "Acelera la fase concéntrica con máxima intención y controla la bajada."

        if cleanLow.contains("press banca") || cleanLow.contains("bench") || cleanLow.contains("press pecho") || cleanLow.contains("press inclinado") || cleanLow.contains("press declinado") || cleanLow.contains("convergente") {
            mvtMs = cleanLow.contains("inclinad") ? 0.19 : 0.17
            slopePerPct = -0.012
            defaultGoal = .strength
            cue = "Mantén ambos codos simétricos y empuja explosivo sin rebotar en el pecho."
        } else if cleanLow.contains("press militar") || cleanLow.contains("press hombro") || cleanLow.contains("overhead") || cleanLow.contains("arnold") || cleanLow.contains("push press") {
            mvtMs = 0.19
            slopePerPct = -0.012
            defaultGoal = .strength
            cue = "Bloquea arriba con simetría bilateral y evita arquear la zona lumbar."
        } else if cleanLow.contains("peso muerto") || cleanLow.contains("deadlift") || cleanLow.contains("rumano") || cleanLow.contains("rdl") {
            mvtMs = cleanLow.contains("rumano") || cleanLow.contains("rdl") ? 0.22 : 0.16
            slopePerPct = -0.011
            defaultGoal = .strength
            cue = "Tensa dorsales antes de despegar y acelera la cadera de forma uniforme."
        } else if cleanLow.contains("sentadilla") || cleanLow.contains("squat") || cleanLow.contains("hack") || cleanLow.contains("prensa") || cleanLow.contains("zancada") || cleanLow.contains("bulgara") {
            mvtMs = 0.30
            slopePerPct = -0.013
            defaultGoal = .strength
            cue = "Controla la profundidad constante en cada rep y sube explosivo desde el fondo."
        } else if cleanLow.contains("dominada") || cleanLow.contains("pull up") || cleanLow.contains("pullup") || cleanLow.contains("chin up") {
            mvtMs = 0.23
            slopePerPct = -0.014
            bwFactor = 0.88
            defaultGoal = .strength
            cue = "Tracciona simétrico con ambos dorsales evitando balanceo de piernas."
        } else if cleanLow.contains("fondo") || cleanLow.contains("dip") {
            mvtMs = 0.20
            slopePerPct = -0.012
            bwFactor = 0.85
            defaultGoal = .strength
            cue = "Baja controlado hasta paralelo y empuja sin colapsar hombros."
        } else if cleanLow.contains("flexion") || cleanLow.contains("push up") || cleanLow.contains("pushup") {
            mvtMs = 0.18
            slopePerPct = -0.012
            bwFactor = 0.65
            defaultGoal = .hypertrophy
            cue = "Core firme y empuje uniforme en ambas manos durante toda la serie."
        } else if cleanLow.contains("remo") || cleanLow.contains("row") || cleanLow.contains("jalon") || cleanLow.contains("pulldown") {
            mvtMs = cleanLow.contains("jalon") || cleanLow.contains("pulldown") ? 0.32 : 0.40
            slopePerPct = -0.015
            defaultGoal = .hypertrophy
            cue = "Tracciona hacia la cadera/pecho sin tirones lumbares y controla el retorno."
        } else if cleanLow.contains("hip thrust") || cleanLow.contains("puente") {
            mvtMs = 0.25
            slopePerPct = -0.013
            defaultGoal = .strength
            cue = "Extiende la cadera con máxima velocidad y pausa 0,5 s arriba."
        } else if cleanLow.contains("curl") || cleanLow.contains("tricep") || cleanLow.contains("frances") || cleanLow.contains("elevacion") || cleanLow.contains("lateral") || cleanLow.contains("pajaro") {
            mvtMs = 0.25
            slopePerPct = -0.013
            defaultGoal = .hypertrophy
            cue = "Codos estables, recorrido completo y busca −30 % de pérdida para hipertrofia."
        }

        return VbtAiExerciseProfile(
            canonicalName: clean,
            muscleBreakdown: muscles,
            pattern: pattern,
            dominantAxis: dominantAxis,
            isBilateral: isBilateral,
            mvtMs: mvtMs,
            typicalSlopePerPct1Rm: slopePerPct,
            bodyweightFactor: bwFactor,
            suggestedGoal: explicitGoal ?? defaultGoal,
            extractedWeightKg: extractedWeight,
            biomechanicalCue: cue,
            usedLiveAI: false,
            modelUsed: "biomecánico-vbt-local"
        )
    }

    /// Deterministic unilateral vs bilateral exercise detector used across Normal & Pro exercise modes.
    nonisolated static func isLikelyUnilateralExercise(_ raw: String) -> Bool {
        let low = raw
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !low.isEmpty else { return false }
        let unilateralKeywords = [
            "unilateral", "una mano", "1 mano", "un brazo", "1 brazo", "single arm", "one arm",
            "alterno", "alternado", "alternas", "serrucho", "concentrado", "bulgara", "bulgaro",
            "una pierna", "1 pierna", "single leg", "kroc", "zancada", "lunge", "split squat",
            "step up", "pistol", "a un lado", "cada brazo", "cada pierna", "individual"
        ]
        return unilateralKeywords.contains(where: { low.contains($0) })
    }
}
