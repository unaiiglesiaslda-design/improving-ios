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
        Eres un especialista en biomecánica deportiva y entrenamiento de fuerza dentro de Improving.
        Tu tarea es interpretar el texto del usuario con uno o varios ejercicios de fuerza, calistenia, isométricos o gimnasio y devolver:
        1. El nombre limpio y estándar de cada ejercicio en español.
        2. TODOS los músculos involucrados con su porcentaje exacto de activación (`share_pct`, enteros que sumen exactamente 100 por ejercicio) y si son primarios (`is_primary: true`) o secundarios (`is_primary: false`).
        3. Las series indicadas por el usuario en modo repeticiones (`tracking_mode: "reps"`, con `weight_kg` y `reps`) O en modo tiempo (`tracking_mode: "time"`, con `weight_kg` y `duration_sec` en segundos, por ejemplo planchas, isométricos, paseo del granjero, cuelgue pasivo, L-sit, sentadilla isométrica, 45s, 1 min 30s).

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
            parsedExercises.append(
                WorkoutExerciseEntry(
                    name: name,
                    trackingMode: mode,
                    sets: parsedSets,
                    muscleBreakdown: shares,
                    aiExplanation: (note?.isEmpty == false) ? note : nil,
                    detectedByAI: usedLiveAI,
                    rawInputNote: rawInput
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
            entries.append(
                WorkoutExerciseEntry(
                    name: parsed.cleanName,
                    trackingMode: finalMode,
                    sets: finalSets,
                    muscleBreakdown: muscles,
                    aiExplanation: "Análisis biomecánico local · Puedes ajustar músculos o series antes de guardar.",
                    detectedByAI: false,
                    rawInputNote: seg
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
        let lower = raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))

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

        // Strip numeric set/weight expressions to obtain clean exercise name
        var clean = raw
        let stripPatterns = [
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
            .replacingOccurrences(of: "  ", with: " ")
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

    nonisolated static func resolveMuscleKind(_ raw: String) -> MuscleGroupKind? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let exact = MuscleGroupKind(rawValue: trimmed) { return exact }
        let low = trimmed.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
        if let exactFold = MuscleGroupKind.allCases.first(where: {
            $0.rawValue.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES")) == low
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
        let low = exerciseName.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))

        // Check built-in catalog first
        if let cat = StrengthCatalogExercise.all.first(where: {
            let cLow = $0.name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            return cLow == low || low.contains(cLow) || cLow.contains(low)
        }) {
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

        // Comprehensive Spanish + English biomechanical rules
        if low.contains("press banca") || low.contains("bench press") || low.contains("pecho") || low.contains("apertura") || low.contains("cruce") || low.contains("pec deck") || low.contains("flexion") || low.contains("push up") || low.contains("pushup") || low.contains("chest") {
            if low.contains("inclinad") {
                return [
                    MuscleShareEntry(muscle: .pectorales, sharePct: 55, isPrimary: true),
                    MuscleShareEntry(muscle: .hombros, sharePct: 25, isPrimary: true),
                    MuscleShareEntry(muscle: .triceps, sharePct: 20, isPrimary: false)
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
        if low.contains("press militar") || low.contains("press hombro") || low.contains("overhead") || low.contains("arnold") || low.contains("hombro") || low.contains("elevacion lateral") || low.contains("elevaciones laterales") || low.contains("pajaro") || low.contains("deltoid") {
            if low.contains("lateral") {
                return [
                    MuscleShareEntry(muscle: .hombros, sharePct: 80, isPrimary: true),
                    MuscleShareEntry(muscle: .trapecio, sharePct: 20, isPrimary: false)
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
            return [
                MuscleShareEntry(muscle: .dorsales, sharePct: 50, isPrimary: true),
                MuscleShareEntry(muscle: .espaldaAlta, sharePct: 22, isPrimary: false),
                MuscleShareEntry(muscle: .biceps, sharePct: 18, isPrimary: false),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("remo") || low.contains("row") || low.contains("espalda") {
            return [
                MuscleShareEntry(muscle: .espaldaAlta, sharePct: 38, isPrimary: true),
                MuscleShareEntry(muscle: .dorsales, sharePct: 32, isPrimary: true),
                MuscleShareEntry(muscle: .biceps, sharePct: 15, isPrimary: false),
                MuscleShareEntry(muscle: .lumbares, sharePct: 15, isPrimary: false)
            ]
        }
        if low.contains("tricep") || low.contains("frances") || low.contains("rompecraneo") || low.contains("patada") || low.contains("pushdown") {
            return [
                MuscleShareEntry(muscle: .triceps, sharePct: 85, isPrimary: true),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 15, isPrimary: false)
            ]
        }
        if low.contains("curl femoral") || low.contains("femoral") || low.contains("isquio") || low.contains("nordic") {
            return [
                MuscleShareEntry(muscle: .isquiotibiales, sharePct: 75, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 15, isPrimary: false),
                MuscleShareEntry(muscle: .pantorrillas, sharePct: 10, isPrimary: false)
            ]
        }
        if low.contains("bicep") || low.contains("curl") || low.contains("martillo") || low.contains("predicador") {
            return [
                MuscleShareEntry(muscle: .biceps, sharePct: 75, isPrimary: true),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 25, isPrimary: false)
            ]
        }
        if low.contains("peso muerto") || low.contains("deadlift") || low.contains("rumano") || low.contains("rdl") || low.contains("buenos dias") || low.contains("good morning") {
            return [
                MuscleShareEntry(muscle: .isquiotibiales, sharePct: 35, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 30, isPrimary: true),
                MuscleShareEntry(muscle: .lumbares, sharePct: 20, isPrimary: false),
                MuscleShareEntry(muscle: .trapecio, sharePct: 10, isPrimary: false),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 5, isPrimary: false)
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
        if low.contains("sentadilla") || low.contains("squat") || low.contains("prensa") || low.contains("leg press") || low.contains("zancada") || low.contains("lunge") || low.contains("bulgara") || low.contains("hack") || low.contains("wall sit") || low.contains("step up") {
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

        // Neutral compound fallback when exercise name is completely unknown offline
        return [
            MuscleShareEntry(muscle: .abdominales, sharePct: 40, isPrimary: true),
            MuscleShareEntry(muscle: .cuadriceps, sharePct: 30, isPrimary: false),
            MuscleShareEntry(muscle: .hombros, sharePct: 30, isPrimary: false)
        ]
    }

    nonisolated static func normalizeMuscleShares(_ raw: [MuscleShareEntry]) -> [MuscleShareEntry] {
        guard !raw.isEmpty else { return [] }
        let sorted = raw.sorted { $0.sharePct > $1.sharePct }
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
}
