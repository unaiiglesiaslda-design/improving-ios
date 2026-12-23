import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - On-Device Apple Intelligence Coach Service (iOS 26+ FoundationModels, 4K-Token-Safe, Dual-CI Compatible)

/// Thread-safe collector for actions invoked by Apple Intelligence `Tool` calls during a chat turn.
final class AppleToolActionCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [CoachAppliedAction] = []

    func append(_ action: CoachAppliedAction) {
        lock.lock()
        items.append(action)
        lock.unlock()
    }

    func snapshot() -> [CoachAppliedAction] {
        lock.lock()
        defer { lock.unlock() }
        return items
    }
}

actor AppleIntelligenceCoachService {
    static let shared = AppleIntelligenceCoachService()

    // MARK: - 1. Live Hardware & OS Availability Check

    nonisolated static func availabilityStatus() -> AppleIntelligenceAvailabilityStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible:
                    return .deviceNotEligible
                case .appleIntelligenceNotEnabled:
                    return .appleIntelligenceNotEnabled
                case .modelNotReady:
                    return .modelNotReady
                @unknown default:
                    return .unavailableOther("Apple Intelligence no disponible en este momento.")
                }
            }
        }
        return .requiresIOS26OrSDK
        #else
        return .requiresIOS26OrSDK
        #endif
    }

    nonisolated static var isAvailableNow: Bool {
        availabilityStatus().isAvailable
    }

    // MARK: - 2. Compact 4K-Token Context Builder (Fits Comfortably Within SystemLanguageModel's 4,096-Token Window)

    /// Compresses a full biometric JSON payload + recent chat turns into a high-signal Spanish digest
    /// strictly bounded to `maxChars` (~2,200 chars ≈ 600–750 tokens) so `LanguageModelSession` never overflows 4,096 tokens.
    nonisolated static func buildCompactBiometricSummary(
        from fullContextJson: String,
        userName: String,
        memoryNotes: [String] = [],
        maxChars: Int = 2200
    ) -> String {
        guard let data = fullContextJson.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return String(fullContextJson.prefix(maxChars))
        }

        var lines: [String] = []
        let displayName = userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "el usuario" : userName
        lines.append("Atleta: \(displayName)")

        if let today = (root["metricas_hoy"] as? [String: Any]) ?? (root["hoy"] as? [String: Any]) {
            var kpis: [String] = []
            func addMetric(_ keys: [String], label: String, suffix: String = "") {
                for k in keys {
                    if let n = today[k] as? NSNumber {
                        let d = n.doubleValue
                        let formatted = abs(d.rounded() - d) < 0.05 ? "\(Int(d.rounded()))" : String(format: "%.1f", d)
                        kpis.append("\(label) \(formatted)\(suffix)")
                        return
                    } else if let s = today[k] as? String, !s.isEmpty, s != "NO_DISPONIBLE", s != "PENDIENTE_REGISTRO_SUENO" {
                        kpis.append("\(label) \(s)\(suffix)")
                        return
                    }
                }
            }
            addMetric(["recuperacion_pct", "recovery_pct"], label: "Rec", suffix: "%")
            addMetric(["esfuerzo_pct", "strain_pct"], label: "Esf", suffix: "%")
            addMetric(["sueno_pct", "sleep_pct"], label: "Sueño", suffix: "%")
            addMetric(["sueno_duracion", "sueno_min", "sleep_minutes"], label: "Dormido")
            addMetric(["vfc_ms", "hrv_ms"], label: "VFC", suffix: " ms")
            addMetric(["fc_reposo_ppm", "fcr_ppm", "rhr_bpm"], label: "FCR", suffix: " ppm")
            addMetric(["energia_pct", "energy_pct"], label: "Energía", suffix: "%")
            addMetric(["estres_actual", "estres_medio", "estres_score", "stress_score"], label: "Estrés", suffix: "/100")
            addMetric(["pasos", "steps"], label: "Pasos")
            if !kpis.isEmpty {
                lines.append("Hoy: " + kpis.joined(separator: " · "))
            }
        }

        if let nut = root["nutricion_hoy"] as? [String: Any],
           let kcal = (nut["kcal_ingeridas"] as? NSNumber)?.intValue, kcal > 0 {
            let prot = (nut["proteina_g"] as? NSNumber)?.intValue ?? 0
            lines.append("Nutrición hoy: \(kcal) kcal · \(prot)g P")
        }

        if let base = (root["lineas_base_7d_30d"] as? [String: Any]) ?? (root["medias_7d"] as? [String: Any]) ?? (root["tendencias_7d"] as? [String: Any]) {
            let priorityKeys = [
                "vfc_media_7d", "vfc_media_30d",
                "fcr_media_7d", "fcr_media_30d",
                "recuperacion_media_7d", "recuperacion_media_30d",
                "sueno_medio_7d_min", "strain_medio_7d_pct", "pasos_medios_7d"
            ]
            var bParts: [String] = []
            var usedKeys: Set<String> = []
            for key in priorityKeys where bParts.count < 6 {
                guard let v = base[key] else { continue }
                let s = "\(v)"
                if !s.isEmpty && s != "NO_DISPONIBLE" && s != "SIN_DATOS" && s != "PENDIENTE_REGISTRO_SUENO" {
                    bParts.append("\(key)=\(s)")
                    usedKeys.insert(key)
                }
            }
            if bParts.count < 6 {
                for (k, v) in base.sorted(by: { $0.key < $1.key }) where !usedKeys.contains(k) && bParts.count < 6 {
                    let s = "\(v)"
                    if !s.isEmpty && s != "NO_DISPONIBLE" && s != "SIN_DATOS" && s != "PENDIENTE_REGISTRO_SUENO" {
                        bParts.append("\(k)=\(s)")
                    }
                }
            }
            if !bParts.isEmpty {
                lines.append("Base 7d: " + bParts.joined(separator: ", "))
            }
        }

        if let workouts = (root["entrenamientos_ultimos_7d"] as? [[String: Any]]) ?? (root["entrenos_recientes"] as? [[String: Any]]), !workouts.isEmpty {
            let wStr = workouts.suffix(3).reversed().compactMap { w -> String? in
                guard let t = w["titulo"] as? String ?? w["title"] as? String else { return nil }
                let min = (w["duracion_min"] as? NSNumber)?.intValue ?? (w["minutos"] as? NSNumber)?.intValue ?? 0
                return min > 0 ? "\(t) (\(min)m)" : t
            }.joined(separator: ", ")
            if !wStr.isEmpty { lines.append("Entrenos: \(wStr)") }
        }

        if let diario = root["diario_hoy"] as? [String: Any], let yesH = diario["marcados_si"] as? [String], !yesH.isEmpty {
            lines.append("Hábitos hoy: " + yesH.prefix(6).joined(separator: ", "))
        } else if let habits = root["habitos_hoy"] as? [String], !habits.isEmpty {
            lines.append("Hábitos hoy: " + habits.prefix(6).joined(separator: ", "))
        }

        if !memoryNotes.isEmpty {
            // M4: Ranked memories & episodic continuity (top 8 prioritized for current prompt/section)
            lines.append("Conciencia del usuario: " + memoryNotes.prefix(8).joined(separator: " | "))
        }

        if let agenda = root["agenda_y_calendario"] as? [String: Any] {
            var aParts: [String] = []
            if let load = (agenda["carga_cognitiva_hoy_0_100"] as? NSNumber)?.intValue {
                aParts.append("carga hoy \(load)/100")
            }
            if let slot = agenda["mejor_hueco_entreno_hoy"] as? String, !slot.isEmpty {
                aParts.append("hueco \(slot)")
            }
            if let early = agenda["madrugon_manana"] as? String, !early.isEmpty {
                aParts.append("mañana madrugón \(early)")
            }
            if let evs = agenda["eventos_hoy"] as? [[String: Any]], !evs.isEmpty {
                let firstTitles = evs.prefix(3).compactMap { ev -> String? in
                    let st = ev["inicio"] as? String ?? ""
                    let t = (ev["titulo"] as? String)?.isEmpty == false ? (ev["titulo"] as? String ?? "") : (ev["categoria"] as? String ?? "")
                    return t.isEmpty ? nil : "\(st) \(t)"
                }
                if !firstTitles.isEmpty { aParts.append(firstTitles.joined(separator: ", ")) }
            }
            if !aParts.isEmpty {
                lines.append("Agenda: " + aParts.joined(separator: " · "))
            }
        }

        if let noc = root["curva_fc_nocturna_sueno_restaurador"] as? [String: Any] {
            var nParts: [String] = []
            if let pat = noc["patron_curva"] as? String { nParts.append(pat) }
            if let dip = (noc["dip_nocturno_pct"] as? NSNumber)?.doubleValue {
                nParts.append(String(format: "Dip %.1f%%", dip))
            }
            if let rest = noc["sueno_restaurador_texto"] as? String,
               let pct = (noc["sueno_restaurador_pct"] as? NSNumber)?.intValue {
                nParts.append("restaurador \(rest) (\(pct)%)")
            }
            if let nadir = (noc["fc_nadir_ppm"] as? NSNumber)?.intValue,
               let hora = noc["hora_nadir"] as? String {
                nParts.append("nadir \(nadir) ppm \(hora)")
            }
            if let ar = (noc["micro_despertares_autonomicos_ocultos"] as? NSNumber)?.intValue {
                nParts.append("\(ar) micro-arousals")
            }
            if !nParts.isEmpty { lines.append("FC nocturna: " + nParts.joined(separator: " · ")) }
        }

        if let mp = root["estres_mental_vs_fisico_hoy"] as? [String: Any] {
            let mMin = (mp["estres_mental_min"] as? NSNumber)?.intValue ?? 0
            let pMin = (mp["carga_fisica_movimiento_min"] as? NSNumber)?.intValue ?? 0
            let pCnt = (mp["picos_estres_mental_en_reposo_count"] as? NSNumber)?.intValue ?? 0
            lines.append("Estrés separado: mental \(mMin)m (\(pCnt) picos quieto) vs físico \(pMin)m")
        }

        if let hrvS = root["estabilidad_vfc_y_pico"] as? [String: Any],
           (hrvS["datos_suficientes_cv"] as? Bool) == true {
            var hArr: [String] = []
            if let cv = (hrvS["ln_vfc_cv_7d_pct"] as? NSNumber)?.doubleValue {
                hArr.append(String(format: "CV 7d %.1f%%", cv))
            }
            if let st = hrvS["estado_preparacion"] as? String { hArr.append(st) }
            if (hrvS["posible_falso_verde_saturacion_parasimpatica"] as? Bool) == true {
                hArr.append("ALERTA FALSO VERDE")
            } else if (hrvS["ventana_pico_supercompensacion"] as? Bool) == true {
                hArr.append("VENTANA DE PICO")
            }
            if !hArr.isEmpty { lines.append("Estabilidad VFC: " + hArr.joined(separator: " · ")) }
        }

        if let bioAge = root["edad_biologica"] as? [String: Any],
           let bAge = (bioAge["edad_biologica_anos"] as? NSNumber)?.doubleValue,
           let cAge = (bioAge["edad_cronologica_anos"] as? NSNumber)?.doubleValue {
            var baLine = String(format: "Edad biológica: %.1f años (crono %.1f)", bAge, cAge)
            if let pace = root["ritmo_envejecimiento_pace_of_aging"] as? [String: Any],
               let mult = (pace["multiplicador_x"] as? NSNumber)?.doubleValue {
                baLine += String(format: " · Pace %.2fx", mult)
            }
            lines.append(baLine)
        }

        if let clin = root["biologia_y_salud_clinica"] as? [String: Any] {
            var cParts: [String] = []
            if let vo2 = (clin["vo2_max_ml_kg_min"] as? NSNumber)?.doubleValue {
                cParts.append(String(format: "VO2 %.1f", vo2))
            }
            if let hrr = (clin["hrr_ultima_1m_ppm"] as? NSNumber)?.doubleValue {
                cParts.append("HRR pico \(Int(hrr.rounded())) ppm")
            }
            if let wt = (clin["peso_kg"] as? NSNumber)?.doubleValue {
                cParts.append(String(format: "Peso %.1f kg", wt))
            }
            if let bf = (clin["grasa_corporal_pct"] as? NSNumber)?.doubleValue {
                cParts.append(String(format: "Grasa %.1f%%", bf))
            }
            if let sys = (clin["tension_arterial_sistolica_mmhg"] as? NSNumber)?.intValue,
               let dia = (clin["tension_arterial_diastolica_mmhg"] as? NSNumber)?.intValue {
                cParts.append("TA \(sys)/\(dia)")
            }
            if !cParts.isEmpty { lines.append("Biología: " + cParts.joined(separator: " · ")) }
        }

        if let fit = root["fitness_y_cargas_completo"] as? [String: Any] {
            var fParts: [String] = []
            if let cl = fit["carga_cardio"] as? [String: Any],
               let cur = (cl["actual"] as? NSNumber)?.intValue,
               let st = cl["estado"] as? String {
                fParts.append("Cardio \(cur) (\(st))")
            }
            if let ml = fit["carga_muscular"] as? [String: Any],
               let cur = (ml["actual"] as? NSNumber)?.intValue,
               let st = ml["estado"] as? String {
                fParts.append("Muscular \(cur) (\(st))")
            }
            if let lg = fit["longevidad_semanal"] as? [String: Any],
               let z13 = (lg["z1_a_z3_min"] as? NSNumber)?.intValue,
               let z45 = (lg["z4_a_z5_min"] as? NSNumber)?.intValue,
               let stS = (lg["sesiones_fuerza"] as? NSNumber)?.intValue {
                fParts.append("Sem: Z1-3 \(z13)m, Z4-5 \(z45)m, Fuerza \(stS)")
            }
            if !fParts.isEmpty { lines.append("Fitness: " + fParts.joined(separator: " · ")) }
        }

        if let slp = root["sueno_detallado_hoy"] as? [String: Any],
           let caff = slp["ventana_cafeina_y_comidas"] as? [String: Any],
           let mg = (caff["cafeina_total_mg"] as? NSNumber)?.intValue, mg > 0 {
            let resMg = (caff["cafeina_residual_al_acostarse_mg"] as? NSNumber)?.intValue ?? 0
            lines.append("Cafeína: \(mg) mg hoy (residual al acostarse \(resMg) mg)")
        }

        if let dev = root["dispositivos_sensores_y_seguridad"] as? [String: Any],
           let wear = dev["deteccion_uso_sensores"] as? [String: Any] {
            let aw = wear["apple_watch"] as? String ?? "?"
            let wh = wear["whoop"] as? String ?? "?"
            lines.append("Sensores: Watch \(aw) · WHOOP \(wh)")
        }

        let built = lines.joined(separator: "\n")
        if built.count < 45 {
            // Fallback compact slice if JSON structure differed
            return String(fullContextJson.prefix(maxChars))
        }
        return String(built.prefix(maxChars))
    }

    nonisolated static func buildCompactHistoryTranscript(from history: [CoachChatMessage], maxTurns: Int = 4, maxCharsPerTurn: Int = 260) -> String {
        let recent = history.suffix(maxTurns)
        guard !recent.isEmpty else { return "" }
        let lines = recent.map { msg in
            let role = msg.isUser ? "Usuario" : "Coach"
            let clean = msg.text.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
            return "\(role): \(String(clean.prefix(maxCharsPerTurn)))"
        }
        return "CONVERSACIÓN RECIENTE:\n" + lines.joined(separator: "\n")
    }

    // MARK: - 3. On-Device Chat Coach with Native FoundationModels Tool Calling

    func askOnDeviceCoach(
        prompt: String,
        fullContextJson: String,
        history: [CoachChatMessage],
        userName: String,
        tone: CoachPersonalityTone,
        detailLevel: CoachDetailLevel,
        memoryNotes: [String],
        goalMode: GlobalGoalMode,
        dateIso: String,
        actionExecutor: (@Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?))? = nil
    ) async -> GeminiCoachResult? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), Self.isAvailableNow else { return nil }

        let compactBio = Self.buildCompactBiometricSummary(
            from: fullContextJson,
            userName: userName,
            memoryNotes: memoryNotes,
            maxChars: 1900
        )
        let compactHist = Self.buildCompactHistoryTranscript(from: history, maxTurns: 4, maxCharsPerTurn: 240)
        let instructions = """
        Eres el Coach fisiológico y deportivo de Improving ejecutándose en local con Apple Intelligence.
        PERSONALIDAD: \(tone.systemDirective)
        DETALLE: \(detailLevel.systemDirective)
        OBJETIVO: \(goalMode.coachSystemDirective)
        REGLAS ESTRICTAS:
        - Responde en español natural de tú a tú, SIN asteriscos **, SIN paréntesis (), SIN inventar métricas que no estén en el contexto.
        - Si el usuario pide registrar una comida, un hábito, vasos de agua, una nota diaria o recordar algo, usa la herramienta correspondiente.
        - Sé concreto, directo y basado en los números reales proporcionados.

        DATOS BIOMÉTRICOS REALES:
        \(compactBio)
        """

        let fullPrompt = compactHist.isEmpty
            ? prompt
            : "\(compactHist)\n\nPREGUNTA ACTUAL DEL USUARIO:\n\(prompt)"

        let collector = AppleToolActionCollector()
        let tools: [any Tool] = Self.makeEverydayTools(dateIso: dateIso, executor: actionExecutor, collector: collector)

        do {
            let session = LanguageModelSession(model: SystemLanguageModel.default, tools: tools) {
                instructions
            }
            let response = try await session.respond(to: fullPrompt)
            let cleaned = GeminiCoachService.sanitizeDirectHumanText(response.content)
            guard !cleaned.isEmpty else { return nil }
            return GeminiCoachResult(
                verdictTitle: "Apple Intelligence",
                text: cleaned,
                bullets: [],
                actionLabel: nil,
                interactionId: nil,
                usedLiveCloud: false,
                modelUsed: "Apple Intelligence",
                appliedActions: collector.snapshot(),
                followUpChips: Self.defaultFollowUpChips(for: prompt)
            )
        } catch LanguageModelSession.GenerationError.exceededContextWindowSize {
            // Automatic 4K recovery: retry once with minimal today-only context + top 3 critical memories
            let tinyBio = Self.buildCompactBiometricSummary(from: fullContextJson, userName: userName, memoryNotes: Array(memoryNotes.prefix(3)), maxChars: 950)
            let minInstructions = "Eres el Coach deportivo de Improving en español, directo y sin asteriscos ni paréntesis. Datos de hoy:\n\(tinyBio)"
            let retrySession = LanguageModelSession(model: SystemLanguageModel.default) {
                minInstructions
            }
            if let retryResp = try? await retrySession.respond(to: String(prompt.prefix(500))) {
                let cleaned = GeminiCoachService.sanitizeDirectHumanText(retryResp.content)
                if !cleaned.isEmpty {
                    return GeminiCoachResult(
                        verdictTitle: "Apple Intelligence",
                        text: cleaned,
                        bullets: [],
                        actionLabel: nil,
                        interactionId: nil,
                        usedLiveCloud: false,
                        modelUsed: "Apple Intelligence",
                        appliedActions: [],
                        followUpChips: Self.defaultFollowUpChips(for: prompt)
                    )
                }
            }
            return nil
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: - 4. On-Device Section Coaching Card (@Generable Structured Output)

    func generateSectionCoaching(
        section: CoachingSection,
        fullContextJson: String,
        userName: String,
        tone: CoachPersonalityTone,
        detailLevel: CoachDetailLevel,
        memoryNotes: [String],
        goalMode: GlobalGoalMode,
        slotKey: String,
        generatedAtLabel: String,
        nextUpdateLabel: String,
        now: Date = Date()
    ) async -> SectionCoachingCard? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), Self.isAvailableNow else { return nil }

        let compactBio = Self.buildCompactBiometricSummary(
            from: fullContextJson,
            userName: userName,
            memoryNotes: memoryNotes,
            maxChars: 1400
        )
        let hhmm = generatedAtLabel

        let instructions = """
        Eres el fisiólogo deportivo de Improving en español.
        Genera una cápsula breve y accionable para la pestaña «\(section.rawValue)» a las \(hhmm).
        Tono: \(tone.systemDirective)
        Detalle: \(detailLevel.systemDirective)
        Objetivo: \(goalMode.coachSystemDirective)
        Prohibido usar asteriscos **, paréntesis () o inventar datos que no aparezcan en el resumen.
        """
        let prompt = "Resumen real del usuario:\n\(compactBio)\n\nRedacta titular corto y consejo práctico para la pestaña \(section.rawValue)."

        do {
            let session = LanguageModelSession(model: SystemLanguageModel.default) {
                instructions
            }
            let response = try await session.respond(to: prompt, generating: AppleSectionCoachingOutput.self)
            let out = response.content
            let headline = GeminiCoachService.sanitizeDirectHumanText(out.headline)
            let body = GeminiCoachService.sanitizeDirectHumanText(out.body)
            guard !headline.isEmpty, !body.isEmpty else { return nil }
            return SectionCoachingCard(
                section: section,
                emoji: Self.emoji(for: section),
                headline: String(headline.prefix(72)),
                body: body,
                slotKey: slotKey,
                generatedAtLabel: "\(hhmm) · Apple Int.",
                nextUpdateLabel: nextUpdateLabel,
                isLiveAI: true
            )
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: - 5. On-Device Weekly Review (@Generable Structured Output)

    func generateWeeklyReview(
        report: WeeklyReviewReport,
        userName: String,
        tone: CoachPersonalityTone,
        detailLevel: CoachDetailLevel,
        memoryNotes: [String],
        goalMode: GlobalGoalMode
    ) async -> WeeklyAiReviewInsight? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), Self.isAvailableNow else { return nil }

        let nowFmt = DateFormatter()
        nowFmt.dateFormat = "HH:mm"
        let generatedLabel = nowFmt.string(from: Date())

        var facts: [String] = ["Periodo: \(report.dateRangeLabel), días con datos: \(report.daysWithData)"]
        if let r = report.avgRecovery { facts.append("Recuperación media: \(r)% (delta \(report.recoveryDelta ?? 0)%)") }
        if let h = report.avgHrv { facts.append(String(format: "VFC media: %.1f ms", h)) }
        if let hr = report.avgRhr { facts.append(String(format: "FCR media: %.1f ppm", hr)) }
        if let slp = report.avgSleepMinutes { facts.append("Sueño medio: \(slp / 60)h \(slp % 60)m, deuda \(report.sleepDebtMinutes)m") }
        if let st = report.avgStrainPct { facts.append("Esfuerzo medio: \(st)%, entrenos: \(report.workoutsCount) (\(report.totalWorkoutMinutes)m)") }
        facts.append("Carga cardio: \(report.cardioLoadCurrent) (\(report.cardioLoadState.rawValue))")
        if let ns = report.avgNutritionScore { facts.append("Nutrición media: \(ns)/100") }
        if !memoryNotes.isEmpty { facts.append("Memoria: " + memoryNotes.prefix(3).joined(separator: " | ")) }

        let instructions = """
        Eres el fisiólogo deportivo de \(userName.isEmpty ? "el atleta" : userName) en Improving.
        Tono: \(tone.systemDirective) · Detalle: \(detailLevel.systemDirective) · \(goalMode.coachSystemDirective)
        Redacta un titular de máximo 9 palabras y 3 conclusiones prácticas en español, sin asteriscos ni paréntesis ni inventar datos.
        """

        do {
            let session = LanguageModelSession(model: SystemLanguageModel.default) {
                instructions
            }
            let response = try await session.respond(to: facts.joined(separator: "\n"), generating: AppleWeeklyReviewOutput.self)
            let out = response.content
            let headline = GeminiCoachService.sanitizeDirectHumanText(out.headline)
            let items = [out.takeaway1, out.takeaway2, out.takeaway3]
                .map { GeminiCoachService.sanitizeDirectHumanText($0) }
                .filter { !$0.isEmpty }
            guard !headline.isEmpty, !items.isEmpty else { return nil }
            return WeeklyAiReviewInsight(
                weekKey: report.weekKey,
                headline: headline,
                takeaways: items,
                generatedAtLabel: generatedLabel,
                modelUsed: "Apple Intelligence",
                isLiveAI: true
            )
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    // MARK: - 6. On-Device Metric Floating Insight

    func buildMetricInsight(
        metricName: String,
        latestValueText: String,
        baselineText: String,
        trendNote: String
    ) async -> String? {
        #if canImport(FoundationModels)
        guard #available(iOS 26.0, *), Self.isAvailableNow else { return nil }

        let instructions = "Eres fisiólogo deportivo en español. Responde en 2 frases cortas, claras y prácticas sin asteriscos ni paréntesis."
        let prompt = "Métrica: \(metricName). Valor reciente: \(latestValueText). Base habitual: \(baselineText). Contexto: \(trendNote)."
        do {
            let session = LanguageModelSession(model: SystemLanguageModel.default) {
                instructions
            }
            let response = try await session.respond(to: prompt, generating: AppleMetricInsightOutput.self)
            let clean = GeminiCoachService.sanitizeDirectHumanText(response.content.insight)
            return clean.isEmpty ? nil : clean
        } catch {
            return nil
        }
        #else
        return nil
        #endif
    }

    private nonisolated static func emoji(for section: CoachingSection) -> String {
        switch section {
        case .hoy: return "⚡"
        case .esfuerzo: return "🔥"
        case .recuperacion: return "🌿"
        case .sueno: return "🌙"
        case .estres: return "🫧"
        case .energia: return "🔋"
        case .diario: return "📋"
        case .fitness: return "🏋️"
        }
    }

    private nonisolated static func defaultFollowUpChips(for prompt: String) -> [String] {
        let low = prompt.lowercased()
        if low.contains("sueño") || low.contains("dorm") {
            return ["¿A qué hora debería acostarme hoy?", "¿Cómo mejorar mi sueño profundo?"]
        }
        if low.contains("entren") || low.contains("esfuerz") || low.contains("fuerza") {
            return ["¿Qué intensidad encaja con mi recuperación?", "Sugiéreme la sesión de hoy"]
        }
        return ["¿Cuál es mi prioridad hoy?", "Analiza mi recuperación de esta semana"]
    }
}

// MARK: - iOS 26 FoundationModels @Generable Schemas & Everyday Tools (Compiled Only When SDK Present)

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct AppleSectionCoachingOutput {
    @Guide(description: "Titular corto de máximo 8 palabras en español sin asteriscos ni paréntesis.")
    var headline: String

    @Guide(description: "Consejo fisiológico claro y accionable en 2 frases en español basándose solo en los datos reales.")
    var body: String
}

@available(iOS 26.0, *)
@Generable
struct AppleWeeklyReviewOutput {
    @Guide(description: "Titular de máximo 9 palabras resumiendo la semana en español.")
    var headline: String

    @Guide(description: "Conclusión 1 concreta sobre recuperación o VFC y acción práctica.")
    var takeaway1: String

    @Guide(description: "Conclusión 2 concreta sobre sueño, carga de entrenamiento o nutrición.")
    var takeaway2: String

    @Guide(description: "Conclusión 3 con la prioridad práctica para los próximos 7 días.")
    var takeaway3: String
}

@available(iOS 26.0, *)
@Generable
struct AppleMetricInsightOutput {
    @Guide(description: "Interpretación fisiológica breve y útil en 2 frases en español sin paréntesis ni asteriscos.")
    var insight: String
}

@available(iOS 26.0, *)
struct AppleLogMealTool: Tool {
    let name = "log_meal"
    let description = "Registra una comida en el diario nutricional del usuario con calorías y macros."
    let defaultDateIso: String
    let executor: (@Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?))?
    let collector: AppleToolActionCollector

    @Generable
    struct Arguments {
        @Guide(description: "Nombre corto de la comida en español")
        var title: String
        @Guide(description: "Calorías estimadas (kcal)")
        var kcal: Int
        @Guide(description: "Proteína en gramos")
        var proteinG: Int
        @Guide(description: "Carbohidratos en gramos")
        var carbsG: Int
        @Guide(description: "Grasas en gramos")
        var fatG: Int
    }

    func call(arguments: Arguments) async throws -> String {
        guard let executor else { return "Herramienta no disponible." }
        let dict: [String: Any] = [
            "date_iso": defaultDateIso,
            "title": arguments.title,
            "kcal": max(0, arguments.kcal),
            "protein_g": max(0, arguments.proteinG),
            "carbs_g": max(0, arguments.carbsG),
            "fat_g": max(0, arguments.fatG)
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else {
            return "Error serializando comida."
        }
        let outcome = await executor("log_meal", json)
        if let act = outcome.appliedAction { collector.append(act) }
        let ok = outcome.appliedAction != nil || outcome.responseJson.contains("\"ok\":true")
        return ok ? "Comida «\(arguments.title)» (\(arguments.kcal) kcal) registrada correctamente." : "No se pudo registrar la comida."
    }
}

@available(iOS 26.0, *)
struct AppleAddHydrationTool: Tool {
    let name = "add_quick_nutrient"
    let description = "Añade agua (en ml, 1 vaso = 250 ml) o cafeína (mg) al registro nutricional de hoy."
    let defaultDateIso: String
    let executor: (@Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?))?
    let collector: AppleToolActionCollector

    @Generable
    struct Arguments {
        @Guide(description: "Nutriente a registrar: 'hidratacion' (agua en ml) o 'cafeina' (en mg)")
        var nutrient: String
        @Guide(description: "Cantidad numérica (ml para agua, ej. 250 o 500; mg para cafeína, ej. 80 o 120)")
        var amount: Int
    }

    func call(arguments: Arguments) async throws -> String {
        guard let executor else { return "Herramienta no disponible." }
        let norm = arguments.nutrient
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let isCaffeine = norm.contains("cafe") || norm.contains("caff") || norm.contains("espres")
        let key = isCaffeine ? "cafeina" : "hidratacion"
        let clamped = isCaffeine ? min(max(arguments.amount, 10), 600) : min(max(arguments.amount, 50), 3000)
        let dict: [String: Any] = ["date_iso": defaultDateIso, "nutrient": key, "amount": Double(clamped)]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return "Error." }
        let outcome = await executor("add_quick_nutrient", json)
        if let act = outcome.appliedAction { collector.append(act) }
        let ok = outcome.appliedAction != nil || outcome.responseJson.contains("\"ok\":true")
        if !ok { return "No se pudo actualizar." }
        return isCaffeine ? "Cafeína añadida: +\(clamped) mg." : "Hidratación añadida: +\(clamped) ml."
    }
}

@available(iOS 26.0, *)
struct AppleToggleHabitTool: Tool {
    let name = "set_journal_habit"
    let description = "Marca un hábito del Diario de hoy como sí o no (ej. cafeina, alcohol, creatina, magnesio, entreno_tarde, pantallas)."
    let defaultDateIso: String
    let executor: (@Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?))?
    let collector: AppleToolActionCollector

    @Generable
    struct Arguments {
        @Guide(description: "Nombre o identificador del hábito en español")
        var habitId: String
        @Guide(description: "true si se realizó hoy, false si no")
        var completed: Bool
    }

    func call(arguments: Arguments) async throws -> String {
        guard let executor else { return "Herramienta no disponible." }
        let dict: [String: Any] = [
            "date_iso": defaultDateIso,
            "habit_id": arguments.habitId,
            "state": arguments.completed ? "yes" : "no"
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return "Error." }
        let outcome = await executor("set_journal_habit", json)
        if let act = outcome.appliedAction { collector.append(act) }
        let ok = outcome.appliedAction != nil || outcome.responseJson.contains("\"ok\":true")
        return ok ? "Hábito «\(arguments.habitId)» actualizado." : "No se encontró ese hábito."
    }
}

@available(iOS 26.0, *)
struct AppleSaveMemoryTool: Tool {
    let name = "save_coach_memory"
    let description = "Guarda un dato permanente importante sobre el usuario (lesión, objetivo, preferencia o alergia)."
    let executor: (@Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?))?
    let collector: AppleToolActionCollector

    @Generable
    struct Arguments {
        @Guide(description: "Nota breve permanente a recordar en futuras conversaciones")
        var note: String
    }

    func call(arguments: Arguments) async throws -> String {
        guard let executor else { return "Herramienta no disponible." }
        let dict: [String: Any] = ["note": arguments.note]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return "Error." }
        let outcome = await executor("save_coach_memory", json)
        if let act = outcome.appliedAction { collector.append(act) }
        let ok = outcome.appliedAction != nil || outcome.responseJson.contains("\"ok\":true")
        return ok ? "Guardado en memoria permanente." : "No se pudo guardar."
    }
}

@available(iOS 26.0, *)
struct AppleLogJournalNoteTool: Tool {
    let name = "set_journal_note_and_mood"
    let description = "Guarda una nota de texto libre en el Diario de hoy sobre cómo se siente el usuario."
    let defaultDateIso: String
    let executor: (@Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?))?
    let collector: AppleToolActionCollector

    @Generable
    struct Arguments {
        @Guide(description: "Texto breve de la nota para el Diario")
        var note: String
    }

    func call(arguments: Arguments) async throws -> String {
        guard let executor else { return "Herramienta no disponible." }
        let dict: [String: Any] = ["date_iso": defaultDateIso, "note": arguments.note, "append_note": true]
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return "Error." }
        let outcome = await executor("set_journal_note_and_mood", json)
        if let act = outcome.appliedAction { collector.append(act) }
        let ok = outcome.appliedAction != nil || outcome.responseJson.contains("\"ok\":true")
        return ok ? "Nota guardada en el Diario." : "No se pudo guardar la nota."
    }
}

@available(iOS 26.0, *)
extension AppleIntelligenceCoachService {
    private nonisolated static func makeEverydayTools(
        dateIso: String,
        executor: (@Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?))?,
        collector: AppleToolActionCollector
    ) -> [any Tool] {
        guard let executor else { return [] }
        return [
            AppleLogMealTool(defaultDateIso: dateIso, executor: executor, collector: collector),
            AppleAddHydrationTool(defaultDateIso: dateIso, executor: executor, collector: collector),
            AppleToggleHabitTool(defaultDateIso: dateIso, executor: executor, collector: collector),
            AppleSaveMemoryTool(executor: executor, collector: collector),
            AppleLogJournalNoteTool(defaultDateIso: dateIso, executor: executor, collector: collector)
        ]
    }
}
#endif
