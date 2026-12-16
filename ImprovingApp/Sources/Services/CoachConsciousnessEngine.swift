import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - M4: Coach AI Conscious Memory Engine (Semantic + Temporal + Episodic + Multi-Backend Distiller)

enum CoachMemoryOpKind: String, Codable, Equatable, Hashable, Sendable {
    case add
    case update
    case resolve
}

struct CoachMemoryOperation: Codable, Equatable, Sendable {
    var action: CoachMemoryOpKind
    var content: String
    var category: CoachMemoryCategory
    var importance: CoachMemoryImportance
    var ttlDays: Int?
    var matchText: String?
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
struct AppleMemoryDistillOp {
    @Guide(description: "Acción: add (nuevo hecho), update (actualiza uno existente) o resolve (archiva algo ya superado/curado)")
    var action: String
    @Guide(description: "Hecho conciso y factual en español, máximo 120 caracteres")
    var content: String
    @Guide(description: "Categoría: healthInjury, goals, nutrition, training, lifestyle, temporaryContext o coachPreferences")
    var category: String
    @Guide(description: "Importancia: critical, high o normal")
    var importance: String
    @Guide(description: "Días de caducidad (1..30) SOLO si es temporal como resfriado, viaje o exámenes; 0 si es permanente")
    var ttlDays: Int
    @Guide(description: "Fragmento del recuerdo previo a actualizar o archivar (vacío si action es add)")
    var matchText: String
}

@available(iOS 26.0, *)
@Generable
struct AppleMemoryDistillOutput {
    @Guide(description: "Lista de 0 a 3 operaciones de memoria verdaderamente relevantes; vacía si la charla no aporta hechos nuevos duraderos ni contexto temporal útil")
    var operations: [AppleMemoryDistillOp]
}
#endif

enum CoachConsciousnessEngine {

    static let maxActiveMemories: Int = 45
    static let maxEpisodes: Int = 8
    static let episodeRetentionDays: Double = 14.0

    // MARK: - 1. Instant Zero-Token Pre-Filter

    /// Fast local gate (0 ms, 0 tokens) rejecting small talk and purely generic questions
    /// while admitting personal context, injuries, goals, preferences, schedules, and temporary life states.
    static func shouldDistill(userPrompt: String) -> Bool {
        let trimmed = userPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 8 else { return false }
        let folded = normalizeText(trimmed)

        // Reject trivial greetings/acks even if slightly padded
        let trivialExact: Set<String> = [
            "hola", "hola que tal", "buenos dias", "buenas tardes", "buenas noches", "gracias", "muchas gracias",
            "ok", "vale", "perfecto", "genial", "entendido", "de acuerdo", "si", "no", "como voy", "que tal"
        ]
        if trivialExact.contains(folded) { return false }

        // Positive personal / durable / temporal signal markers
        let signalTokens: [String] = [
            "tengo ", "llevo ", "sufro", "me duele", "molestia", "lesion", "tendinitis", "sobrecarga",
            "hernia", "menisco", "esguince", "rotura", "operado", "cirugia", "fisio", "asma", "diabet", "hipertens", "embaraz",
            "curado", "se me paso", "ya no me duele", "recuperado de",
            "alerg", "intoleran", "celiac", "lactosa", "gluten", "vegano", "vegetariano",
            "odio ", "no me gusta", "me encanta", "prefiero", "evito ", "no como", "suelo ",
            "objetivo", "meta ", "preparo ", "carrera", "maraton", "competicion", "definicion", "volumen", "perder grasa", "ganar musculo",
            "trabajo ", "turno", "horario", "entreno ", "gimnasio", "en casa", "mancuernas", "barra",
            "tomo ", "creatina", "magnesio", "suplemento", "medicacion", "cafeina", "ayuno",
            "resfriado", "catarro", "gripe", "fiebre", "enfermo", "examenes", "viaje", "vacaciones", "boda", "estresado", "esta semana", "estos dias", "hasta el ",
            "recuerda", "apunta", "guarda en memoria", "ten en cuenta", "soy ", "mi rutina", "me levanto", "me acuesto", "ceno ", "peso ", "mido "
        ]
        if signalTokens.contains(where: { folded.contains($0) }) {
            return true
        }
        // Longer personal narrative statements (not ending solely in a short pure-metric question)
        let pureMetricOnly = folded.hasPrefix("que ") || folded.hasPrefix("como esta mi ") || folded.hasPrefix("dame ") || folded.hasPrefix("cuanto ")
        if !pureMetricOnly && trimmed.count >= 45 && !trimmed.hasSuffix("?") {
            return true
        }
        return false
    }

    // MARK: - 2. Category Inference & Text Normalization

    static func normalizeText(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .replacingOccurrences(of: "[^a-z0-9 ]", with: " ", options: .regularExpression)
            .split(separator: " ")
            .joined(separator: " ")
    }

    static func inferCategory(for text: String) -> CoachMemoryCategory {
        let f = normalizeText(text)
        if ["resfriado", "catarro", "gripe", "fiebre", "viaje", "examenes", "esta semana", "estos dias", "vacaciones", "boda", "agujetas"].contains(where: { f.contains($0) }) {
            return .temporaryContext
        }
        if ["lesion", "dolor", "molestia", "hombro", "rodilla", "lumbar", "espalda", "tobillo", "tendinitis", "hernia", "menisco", "esguince", "rotura", "operado", "cirugia", "fisio", "diabet", "hipertens", "embaraz", "suplement", "creatina", "magnesio", "medicacion", "asma"].contains(where: { f.contains($0) }) {
            return .healthInjury
        }
        if ["lactosa", "gluten", "celiac", "alerg", "intoleran", "vegano", "vegetariano", "no como", "odio ", "ceno ", "desayuno", "proteina", "dieta", "salmon", "huevo", "cafe"].contains(where: { f.contains($0) }) {
            return .nutrition
        }
        if ["objetivo", "meta ", "maraton", "carrera", "definicion", "volumen", "bajar grasa", "ganar musculo", "longevidad", "competicion", "marca"].contains(where: { f.contains($0) }) {
            return .goals
        }
        if ["entreno", "fuerza", "gimnasio", "mancuerna", "zona 2", "correr", "bici", "natacion", "pesas", "rutina"].contains(where: { f.contains($0) }) {
            return .training
        }
        if ["hablame", "tono", "breve", "detallado", "exigente", "coach", "prefiero que me"].contains(where: { f.contains($0) }) {
            return .coachPreferences
        }
        return .lifestyle
    }

    static func tokenSet(_ text: String) -> Set<String> {
        let stop: Set<String> = ["el", "la", "los", "las", "un", "una", "de", "del", "en", "y", "o", "que", "con", "por", "para", "al", "es", "mi", "me", "se", "su", "a", "lo"]
        let words = normalizeText(text).split(separator: " ").map(String.init)
        return Set(words.filter { $0.count >= 3 && !stop.contains($0) })
    }

    static func jaccardSimilarity(_ a: String, _ b: String) -> Double {
        let sa = tokenSet(a)
        let sb = tokenSet(b)
        guard !sa.isEmpty && !sb.isEmpty else { return 0.0 }
        let inter = sa.intersection(sb).count
        let uni = sa.union(sb).count
        return uni > 0 ? Double(inter) / Double(uni) : 0.0
    }

    // MARK: - 3. Expiration Sweep & Active Cap Enforcement

    static func pruneAndExpire(
        memories: [CoachMemoryRecord],
        nowEpoch: Double = Date().timeIntervalSince1970
    ) -> (memories: [CoachMemoryRecord], changed: Bool) {
        var list = memories
        var changed = false

        for idx in list.indices {
            if !list[idx].isArchived && list[idx].isExpired(at: nowEpoch) {
                list[idx].isArchived = true
                list[idx].archivedReason = "Caducado automáticamente"
                list[idx].updatedAtEpoch = nowEpoch
                changed = true
            }
        }

        // Enforce active cap cleanly (never evict pinned or critical memories)
        let activeIndices = list.indices.filter { !list[$0].isArchived }
        if activeIndices.count > maxActiveMemories {
            let overflow = activeIndices.count - maxActiveMemories
            let evictable = activeIndices
                .filter { !list[$0].isPinned && list[$0].importance != .critical }
                .sorted { lhs, rhs in
                    let lRef = list[lhs].lastReferencedEpoch ?? list[lhs].updatedAtEpoch
                    let rRef = list[rhs].lastReferencedEpoch ?? list[rhs].updatedAtEpoch
                    if list[lhs].importance.rankWeight != list[rhs].importance.rankWeight {
                        return list[lhs].importance.rankWeight < list[rhs].importance.rankWeight
                    }
                    return lRef < rRef
                }
            for idx in evictable.prefix(overflow) {
                list[idx].isArchived = true
                list[idx].archivedReason = "Archivado por antigüedad"
                list[idx].updatedAtEpoch = nowEpoch
                changed = true
            }
        }
        return (list, changed)
    }

    // MARK: - 4. Deterministic Operation Application (Deduplication + Contradiction Resolution)

    static func applyOperations(
        _ ops: [CoachMemoryOperation],
        to existing: [CoachMemoryRecord],
        threadId: String?,
        autoSave: Bool,
        nowEpoch: Double = Date().timeIntervalSince1970
    ) -> (memories: [CoachMemoryRecord], events: [CoachMemoryChatEvent]) {
        var list = existing
        var events: [CoachMemoryChatEvent] = []

        for op in ops.prefix(3) {
            let cleanContent = op.content
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\n", with: " ")
            let clipped = String(cleanContent.prefix(140))

            func findBestActiveMatch(query: String) -> Int? {
                let qFold = normalizeText(query)
                guard !qFold.isEmpty else { return nil }
                var bestIdx: Int? = nil
                var bestScore: Double = 0.0
                for idx in list.indices where !list[idx].isArchived {
                    let cFold = normalizeText(list[idx].content)
                    if cFold == qFold || cFold.contains(qFold) || qFold.contains(cFold) {
                        return idx
                    }
                    let sim = jaccardSimilarity(query, list[idx].content)
                    if sim > bestScore {
                        bestScore = sim
                        bestIdx = idx
                    }
                }
                return bestScore >= 0.45 ? bestIdx : nil
            }

            switch op.action {
            case .resolve:
                let targetQuery = (op.matchText?.isEmpty == false ? op.matchText! : clipped)
                guard let idx = findBestActiveMatch(query: targetQuery) else { continue }
                let oldText = list[idx].content
                if autoSave {
                    list[idx].isArchived = true
                    list[idx].archivedReason = "Actualizado desde conversación"
                    list[idx].updatedAtEpoch = nowEpoch
                }
                events.append(CoachMemoryChatEvent(
                    id: UUID().uuidString,
                    memoryId: list[idx].id,
                    kind: autoSave ? .resolved : .proposed,
                    category: list[idx].category,
                    summaryText: oldText,
                    ttlDays: nil,
                    isUndone: false,
                    isAccepted: autoSave,
                    proposedAction: autoSave ? nil : .resolve
                ))

            case .update:
                guard !clipped.isEmpty else { continue }
                let targetQuery = (op.matchText?.isEmpty == false ? op.matchText! : clipped)
                if let idx = findBestActiveMatch(query: targetQuery) {
                    let prevContent = list[idx].content
                    let prevCategory = list[idx].category
                    let prevExpires = list[idx].expiresAtEpoch
                    let ttl = sanitizeTtlDays(op.ttlDays, category: op.category)
                    if autoSave {
                        list[idx].content = clipped
                        list[idx].category = op.category
                        list[idx].importance = op.importance
                        list[idx].updatedAtEpoch = nowEpoch
                        list[idx].expiresAtEpoch = ttl.map { nowEpoch + Double($0) * 86_400.0 }
                    }
                    events.append(CoachMemoryChatEvent(
                        id: UUID().uuidString,
                        memoryId: list[idx].id,
                        kind: autoSave ? .updated : .proposed,
                        category: op.category,
                        summaryText: clipped,
                        ttlDays: ttl,
                        isUndone: false,
                        isAccepted: autoSave,
                        proposedAction: autoSave ? nil : .update,
                        previousContent: prevContent,
                        previousCategory: prevCategory,
                        previousExpiresAtEpoch: prevExpires
                    ))
                    continue
                }
                // No prior match found -> fall through cleanly as `.add`
                fallthrough

            case .add:
                guard clipped.count >= 8 else { continue }
                // Deduplicate against active memories using Jaccard similarity
                if let dupIdx = list.indices.first(where: { !list[$0].isArchived && (normalizeText(list[$0].content) == normalizeText(clipped) || jaccardSimilarity(list[$0].content, clipped) >= 0.58) }) {
                    // Only emit update if new text adds meaningful specificity
                    if clipped.count > list[dupIdx].content.count + 8 {
                        let prevContent = list[dupIdx].content
                        let prevCategory = list[dupIdx].category
                        let prevExpires = list[dupIdx].expiresAtEpoch
                        let ttl = sanitizeTtlDays(op.ttlDays, category: op.category)
                        if autoSave {
                            list[dupIdx].content = clipped
                            list[dupIdx].updatedAtEpoch = nowEpoch
                            if let ttl { list[dupIdx].expiresAtEpoch = nowEpoch + Double(ttl) * 86_400.0 }
                        }
                        events.append(CoachMemoryChatEvent(
                            id: UUID().uuidString,
                            memoryId: list[dupIdx].id,
                            kind: autoSave ? .updated : .proposed,
                            category: list[dupIdx].category,
                            summaryText: clipped,
                            ttlDays: ttl,
                            isUndone: false,
                            isAccepted: autoSave,
                            proposedAction: autoSave ? nil : .update,
                            previousContent: prevContent,
                            previousCategory: prevCategory,
                            previousExpiresAtEpoch: prevExpires
                        ))
                    }
                    continue
                }
                let ttl = sanitizeTtlDays(op.ttlDays, category: op.category)
                let rec = CoachMemoryRecord(
                    id: UUID().uuidString,
                    content: clipped,
                    category: op.category,
                    importance: op.importance,
                    origin: .autoExtracted,
                    createdAtEpoch: nowEpoch,
                    updatedAtEpoch: nowEpoch,
                    expiresAtEpoch: ttl.map { nowEpoch + Double($0) * 86_400.0 },
                    sourceThreadId: threadId
                )
                if autoSave {
                    list.insert(rec, at: 0)
                }
                events.append(CoachMemoryChatEvent(
                    id: UUID().uuidString,
                    memoryId: rec.id,
                    kind: autoSave ? .added : .proposed,
                    category: rec.category,
                    summaryText: rec.content,
                    ttlDays: ttl,
                    isUndone: false,
                    isAccepted: autoSave,
                    proposedAction: autoSave ? nil : .add
                ))
            }
        }

        let pruned = pruneAndExpire(memories: list, nowEpoch: nowEpoch).memories
        return (pruned, events)
    }

    private static func sanitizeTtlDays(_ raw: Int?, category: CoachMemoryCategory) -> Int? {
        if let d = raw, d > 0 {
            return min(max(d, 1), 60)
        }
        if category == .temporaryContext {
            return 7
        }
        return nil
    }

    // MARK: - 5. Relevance-Ranked Context Selection (Gemini + Apple Intelligence 4K + Section Cards)

    static func rankForContext(
        memories: [CoachMemoryRecord],
        query: String = "",
        section: CoachingSection? = nil,
        maxCount: Int = 8,
        nowEpoch: Double = Date().timeIntervalSince1970
    ) -> [CoachMemoryRecord] {
        let active = memories.filter { !$0.isArchived && !$0.isExpired(at: nowEpoch) }
        guard !active.isEmpty else { return [] }
        let qTokens = tokenSet(query)

        let preferredCategories: Set<CoachMemoryCategory> = {
            guard let section else { return [] }
            switch section {
            case .hoy: return [.goals, .temporaryContext, .healthInjury, .lifestyle]
            case .recuperacion: return [.healthInjury, .temporaryContext, .lifestyle]
            case .sueno: return [.lifestyle, .temporaryContext, .healthInjury]
            case .esfuerzo, .fitness: return [.training, .healthInjury, .goals, .temporaryContext]
            case .estres, .energia: return [.lifestyle, .temporaryContext, .healthInjury]
            case .diario: return [.nutrition, .lifestyle, .temporaryContext, .goals]
            }
        }()

        let scored: [(CoachMemoryRecord, Double)] = active.map { mem in
            var score = mem.importance.rankWeight * 2.0
            if mem.isPinned { score += 6.0 }
            if mem.category == .temporaryContext { score += 2.5 }
            if preferredCategories.contains(mem.category) { score += 3.0 }
            let ageDays = max((nowEpoch - mem.updatedAtEpoch) / 86_400.0, 0.0)
            score += max(0.0, 2.0 - ageDays * 0.05)
            if !qTokens.isEmpty {
                let overlap = qTokens.intersection(tokenSet(mem.content)).count
                score += Double(overlap) * 2.8
            }
            return (mem, score)
        }

        return scored
            .sorted { lhs, rhs in
                if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
                return lhs.0.updatedAtEpoch > rhs.0.updatedAtEpoch
            }
            .prefix(maxCount)
            .map(\.0)
    }

    static func recentValidEpisodes(
        _ episodes: [CoachEpisodeSummary],
        excludingThreadId: String? = nil,
        maxCount: Int = 5,
        nowEpoch: Double = Date().timeIntervalSince1970
    ) -> [CoachEpisodeSummary] {
        let cutoff = nowEpoch - episodeRetentionDays * 86_400.0
        return episodes
            .filter { $0.id != excludingThreadId && $0.updatedAtEpoch >= cutoff && !$0.summary.isEmpty }
            .sorted { $0.updatedAtEpoch > $1.updatedAtEpoch }
            .prefix(maxCount)
            .map { $0 }
    }

    static func formatCompactDigestForPrompt(
        memories: [CoachMemoryRecord],
        episodes: [CoachEpisodeSummary] = [],
        query: String = "",
        section: CoachingSection? = nil,
        maxMemories: Int = 8,
        nowEpoch: Double = Date().timeIntervalSince1970
    ) -> [String] {
        let ranked = rankForContext(memories: memories, query: query, section: section, maxCount: maxMemories, nowEpoch: nowEpoch)
        var lines = ranked.map { m -> String in
            let ttlTag: String = {
                if let days = m.daysRemaining(at: nowEpoch), days > 0 {
                    return " [temporal · \(days)d]"
                }
                return ""
            }()
            return "[\(m.category.shortName)] \(m.content)\(ttlTag)"
        }
        let eps = recentValidEpisodes(episodes, maxCount: 3, nowEpoch: nowEpoch)
        for ep in eps {
            lines.append("[Hilo \(ep.dateIso)] \(ep.summary)")
        }
        return lines
    }

    // MARK: - 6. Episodic Continuity Summary Builder (Cross-Thread Memory)

    static func buildLocalEpisodeSummary(for thread: CoachChatThread, nowEpoch: Double = Date().timeIntervalSince1970) -> CoachEpisodeSummary? {
        let userMsgs = thread.messages.filter { $0.isUser && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let aiMsgs = thread.messages.filter { !$0.isUser && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard userMsgs.count >= 2 && aiMsgs.count >= 2 else { return nil }

        let combinedUser = userMsgs.map(\.text).joined(separator: " · ")
        let headline = thread.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let lastUser = userMsgs.last?.text.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let rawSummary: String = {
            if !headline.isEmpty && headline.lowercased() != "nueva conversación" && headline.count >= 10 {
                if lastUser.count >= 14 && !headline.lowercased().contains(lastUser.prefix(12).lowercased()) {
                    return "\(headline): \(lastUser)"
                }
                return headline
            }
            return combinedUser
        }()
        let compact = String(rawSummary.replacingOccurrences(of: "\n", with: " ").prefix(150))
        guard compact.count >= 12 else { return nil }
        let topic = inferCategory(for: combinedUser)
        return CoachEpisodeSummary(
            id: thread.id,
            dateIso: thread.dateIso,
            summary: compact,
            topics: [topic],
            updatedAtEpoch: nowEpoch
        )
    }

    // MARK: - 7. Multi-Backend Selective Distillation (Apple Intelligence On-Device / Gemini Flash-Lite / Local Fallback)

    static func distillConversationTurn(
        userPrompt: String,
        assistantReply: String,
        existingMemories: [CoachMemoryRecord],
        engine: CoachAIEngine,
        apiKey: String,
        selectedModel: String,
        allowCloudAI: Bool,
        redactPII: Bool
    ) async -> [CoachMemoryOperation] {
        guard engine != .disabled else { return [] }
        guard shouldDistill(userPrompt: userPrompt) else { return [] }

        let activeList = existingMemories
            .filter { !$0.isArchived && !$0.isExpired() }
            .prefix(25)
            .map { "- [\($0.category.rawValue)] \($0.content)" }
            .joined(separator: "\n")

        // 1. Prefer 100% private on-device Apple Intelligence when available (.appleIntelligence or .hybrid)
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), engine.usesAppleIntelligence && AppleIntelligenceCoachService.isAvailableNow {
            if let appleOps = await distillWithAppleIntelligence(
                userPrompt: userPrompt,
                assistantReply: assistantReply,
                activeList: activeList
            ) {
                return appleOps
            }
        }
        #endif

        // 2. Cloud Gemini JSON distiller (strictly skipped if PII redaction enabled or cloud disabled)
        if engine.allowsCloudGemini && allowCloudAI && !redactPII && !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if let cloudOps = await distillWithGeminiCloud(
                userPrompt: userPrompt,
                assistantReply: assistantReply,
                activeList: activeList,
                apiKey: apiKey,
                selectedModel: selectedModel
            ) {
                return cloudOps
            }
        }

        // 3. Deterministic offline local extractor (0 network, 0 tokens, high precision only!)
        return extractHighConfidenceLocalOperations(userPrompt: userPrompt, existingMemories: existingMemories)
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private static func distillWithAppleIntelligence(
        userPrompt: String,
        assistantReply: String,
        activeList: String
    ) async -> [CoachMemoryOperation]? {
        let prompt = """
        Analiza el mensaje del usuario y decide si contiene hechos personales IMPORTANTES a guardar en la conciencia del Coach de salud y deporte.
        REGLAS ESTRICTAS:
        - Guarda SOLO: lesiones/molestias, objetivos, alergias/gustos alimentarios, suplementos habituales, horarios/trabajo, preferencias de entreno o contexto temporal (resfriado, viaje, exámenes -> pon ttlDays entre 2 y 21).
        - NO guardes saludos, preguntas genéricas ni métricas puntuales de hoy que ya están en sensores.
        - Si algo previo ya se curó o cambió, usa action="resolve" o "update" con matchText del recuerdo previo.
        - Si no hay nada importante, devuelve operations vacío [].

        RECUERDOS ACTIVOS ACTUALES:
        \(activeList.isEmpty ? "(ninguno)" : activeList)

        MENSAJE DEL USUARIO:
        \(String(userPrompt.prefix(500)))
        """
        do {
            let session = LanguageModelSession(model: SystemLanguageModel.default) {
                "Eres un extractor selectivo de memoria a largo plazo en español. Devuelve solo hechos concretos y útiles."
            }
            let resp = try await session.respond(to: prompt, generating: AppleMemoryDistillOutput.self)
            return resp.content.operations.compactMap { raw in
                guard let act = CoachMemoryOpKind(rawValue: raw.action.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    return nil
                }
                let cat = CoachMemoryCategory(rawValue: raw.category.trimmingCharacters(in: .whitespacesAndNewlines))
                    ?? inferCategory(for: raw.content)
                let imp = CoachMemoryImportance(rawValue: raw.importance.lowercased().trimmingCharacters(in: .whitespacesAndNewlines))
                    ?? .normal
                return CoachMemoryOperation(
                    action: act,
                    content: raw.content,
                    category: cat,
                    importance: imp,
                    ttlDays: raw.ttlDays > 0 ? raw.ttlDays : nil,
                    matchText: raw.matchText.isEmpty ? nil : raw.matchText
                )
            }
        } catch {
            return nil
        }
    }
    #endif

    private static func distillWithGeminiCloud(
        userPrompt: String,
        assistantReply: String,
        activeList: String,
        apiKey: String,
        selectedModel: String
    ) async -> [CoachMemoryOperation]? {
        let prompt = """
        Eres el filtro de conciencia a largo plazo del Coach de salud y deporte Improving.
        Decide si el mensaje del usuario contiene algún hecho personal relevante que merezca recordarse en futuras conversaciones.

        REGLAS ESTRICTAS:
        1. SÍ guardar (permanente, ttl_days: null): lesiones o molestias físicas, alergias/intolerancias/gustos de comida, objetivos deportivos, suplementos/medicación habitual, horarios laborales/familiares, material de entreno, preferencias sobre cómo entrenar o hablar.
        2. SÍ guardar (temporal, ttl_days: 2..30): resfriado/enfermedad, agujetas fuertes, viaje, vacaciones, época de exámenes, evento próximo.
        3. NO guardar NUNCA: saludos, preguntas informativas genéricas, números biométricos de hoy (ya están en Apple Watch/WHOOP) ni repeticiones de recuerdos ya activos.
        4. Si el usuario indica que una lesión/situación previa ya se curó o cambió, devuelve action="resolve" o action="update" indicando "match" con el recuerdo anterior.
        5. Si no hay nada verdaderamente importante, responde {"operations":[]}.

        RECUERDOS ACTIVOS ACTUALES:
        \(activeList.isEmpty ? "(ninguno)" : activeList)

        MENSAJE DEL USUARIO:
        \(String(userPrompt.prefix(700)))

        RESPUESTA BREVE DEL COACH (solo referencia):
        \(String(assistantReply.prefix(240)))

        Responde ÚNICAMENTE un JSON válido con esta forma exacta:
        {"operations":[{"action":"add|update|resolve","content":"Hecho conciso <=120 chars","category":"healthInjury|goals|nutrition|training|lifestyle|temporaryContext|coachPreferences","importance":"critical|high|normal","ttl_days":null,"match":""}]}
        """
        guard let rawJson = await GeminiCoachService.shared.runLightweightJsonPrompt(
            apiKey: apiKey,
            selectedModel: selectedModel,
            prompt: prompt
        ) else {
            return nil
        }
        return parseOperationsJson(rawJson)
    }

    static func parseOperationsJson(_ rawJson: String) -> [CoachMemoryOperation]? {
        let cleaned = rawJson
            .replacingOccurrences(of: "```json", with: "")
            .replacingOccurrences(of: "```", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = cleaned.firstIndex(of: "{"),
              let end = cleaned.lastIndex(of: "}"),
              start <= end else { return nil }
        let slice = String(cleaned[start...end])
        guard let data = slice.data(using: .utf8),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let opsArr = root["operations"] as? [[String: Any]] else {
            return nil
        }
        return opsArr.compactMap { item -> CoachMemoryOperation? in
            let actRaw = (item["action"] as? String)?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard let act = CoachMemoryOpKind(rawValue: actRaw) else { return nil }
            let content = (item["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let catRaw = (item["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let cat = CoachMemoryCategory(rawValue: catRaw) ?? inferCategory(for: content)
            let impRaw = (item["importance"] as? String)?.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) ?? "normal"
            let imp = CoachMemoryImportance(rawValue: impRaw) ?? .normal
            let ttl: Int? = {
                if let i = item["ttl_days"] as? Int, i > 0 { return i }
                if let n = item["ttl_days"] as? NSNumber, n.intValue > 0 { return n.intValue }
                return nil
            }()
            let match = (item["match"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return CoachMemoryOperation(
                action: act,
                content: content,
                category: cat,
                importance: imp,
                ttlDays: ttl,
                matchText: (match?.isEmpty == false) ? match : nil
            )
        }
    }

    /// High-precision deterministic fallback when offline or cloud AI is unavailable:
    /// captures explicit memory requests, allergies, injuries, and clear temporary conditions.
    static func extractHighConfidenceLocalOperations(
        userPrompt: String,
        existingMemories: [CoachMemoryRecord]
    ) -> [CoachMemoryOperation] {
        let trimmed = userPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let folded = normalizeText(trimmed)
        var ops: [CoachMemoryOperation] = []

        // Check for resolution of existing active injury/temporary memories
        let resolveMarkers = ["ya no me duele", "ya se me paso", "ya estoy recuperado de", "se me curo", "ya se me quito"]
        if resolveMarkers.contains(where: { folded.contains($0) }) {
            for mem in existingMemories where !mem.isArchived {
                if jaccardSimilarity(trimmed, mem.content) >= 0.25 {
                    ops.append(CoachMemoryOperation(
                        action: .resolve,
                        content: mem.content,
                        category: mem.category,
                        importance: mem.importance,
                        ttlDays: nil,
                        matchText: mem.content
                    ))
                    return ops
                }
            }
        }

        // High-confidence explicit personal markers
        let highSignalPhrases: [(marker: String, cat: CoachMemoryCategory, imp: CoachMemoryImportance, ttl: Int?)] = [
            ("soy alergico", .nutrition, .critical, nil),
            ("soy alergica", .nutrition, .critical, nil),
            ("intolerancia a", .nutrition, .critical, nil),
            ("intolerante a", .nutrition, .critical, nil),
            ("me duele ", .healthInjury, .high, 10),
            ("tengo molestia", .healthInjury, .high, 10),
            ("tengo una lesion", .healthInjury, .critical, nil),
            ("estoy resfriado", .temporaryContext, .high, 7),
            ("estoy resfriada", .temporaryContext, .high, 7),
            ("tengo gripe", .temporaryContext, .high, 7),
            ("estoy de viaje", .temporaryContext, .high, 5),
            ("tengo examenes", .temporaryContext, .high, 10),
            ("mi objetivo es", .goals, .critical, nil),
            ("recuerda que", .lifestyle, .high, nil)
        ]
        for rule in highSignalPhrases where folded.contains(rule.marker) {
            let clean = String(trimmed.prefix(130))
            ops.append(CoachMemoryOperation(
                action: .add,
                content: clean,
                category: rule.cat,
                importance: rule.imp,
                ttlDays: rule.ttl,
                matchText: nil
            ))
            break
        }
        return ops
    }
}
