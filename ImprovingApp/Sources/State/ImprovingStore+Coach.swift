import Foundation
import Combine
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopBLE
import WhoopProtocol

/// Thread-safe per-turn deletion budget preventing indirect prompt-injection mass-deletion loops
/// across both text chat and Live Voice tool execution (OWASP LLM06 Excessive Agency).
final class CoachTurnDeletionCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var deletions = 0

    func tryConsume(maxPerTurn: Int = 2) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard deletions < maxPerTurn else { return false }
        deletions += 1
        return true
    }

    func reset() {
        lock.lock()
        deletions = 0
        lock.unlock()
    }

    static func isDestructiveCoachTool(name: String, argsJson: String) -> Bool {
        if name == "delete_meal" { return true }
        guard let data = argsJson.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return false
        }
        if name == "edit_or_delete_workout", let delFlag = obj["delete"] as? Bool, delFlag {
            return true
        }
        if name == "manage_coach_memory",
           let action = (obj["action"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           action == "delete" || action == "clear" {
            return true
        }
        return false
    }
}

extension ImprovingStore {
    // MARK: - AI Coach Context & Multi-Turn Chat

    func buildBiometricContextJson() -> (json: String, highlights: [String]) {
        ensureDerivedCacheFresh(observing: [.biometrics, .fitness, .nutrition, .journal, .biology, .weather])
        let nowEp = Date().timeIntervalSince1970
        let ctxKey = "\(selectedDateIso)#\(redactPIIFromAI)#\(effectiveCalendarPrivacyMode.rawValue)#\(calendarContextSnapshot?.updatedAtEpoch ?? -1)#\(coachAIEngine.rawValue)#\(coachMemories.count)#\(coachEpisodes.count)#\(savedFoodsRevision)#\(hideAiMessages)#\(biometricAppLockEnabled)#\(privacyBlurOnBackgroundEnabled)"
        if let hit = cachedAiContextJson, hit.key == ctxKey, (nowEp - hit.builtAt) < 45.0 {
            return hit.result
        }
        let av = dataAvailability
        let d = currentDaySummary
        var highlights: [String] = []
        if av.hasRecoveryData { highlights.append("recuperación del \(recoveryPercent)%") }
        if av.hasStrainData { highlights.append("esfuerzo del \(strainPercent)%") }
        if av.hasSleepData { highlights.append("sueño de \(sleepDurationText) con puntuación \(sleepPercent)%") }
        if av.hasHrvData { highlights.append(String(format: "VFC de %.1f ms", locale: AppFormatters.esLocale, hrvMs)) }
        if av.hasRestingHrData { highlights.append(String(format: "FC en reposo de %.1f ppm", locale: AppFormatters.esLocale, restingHrBpm)) }
        if av.hasRespData { highlights.append(String(format: "FR de %.1f rpm", locale: AppFormatters.esLocale, respRateRpm)) }
        if let sp = spo2Value { highlights.append(String(format: "SpO2 de %.1f%%", locale: AppFormatters.esLocale, sp)) }
        if av.hasStressData { highlights.append("estrés actual de \(displayStressScore) y media diaria de \(stressAvg ?? stressScore) sobre 100") }
        if av.hasEnergyData { highlights.append("batería de energía al \(energyPercent)%") }
        if let steps = stepsCount { highlights.append("\(steps) pasos") }

        let dayHabitTimes = journalEventTimesByDate[selectedDateIso] ?? [:]
        let allManualSpecs = allCatalogAndCustomEntries.filter { !$0.isAuto }
        let yesHabits = allManualSpecs.compactMap { spec -> String? in
            let eff = effectiveJournalHabitState(id: spec.id, for: selectedDateIso)
            guard eff.state == .yes else { return nil }
            let autoTag = eff.isAuto ? " [auto]" : ""
            if let t = dayHabitTimes[spec.id], !t.isEmpty {
                return "\(spec.title) (\(t))\(autoTag)"
            }
            return "\(spec.title)\(autoTag)"
        }
        let noHabits = allManualSpecs.compactMap { spec -> String? in
            let eff = effectiveJournalHabitState(id: spec.id, for: selectedDateIso)
            guard eff.state == .no else { return nil }
            return eff.isAuto ? "\(spec.title) [auto]" : spec.title
        }
        let noteToday = AppSecurityGuard.sanitizeUntrustedTextForAI(journalNote(for: selectedDateIso), maxLength: 280)
        if !noteToday.isEmpty && !redactPIIFromAI {
            highlights.append("nota del diario: «\(noteToday)»")
        }
        if totalCaloriesToday > 0 {
            highlights.append("nutrición hoy: \(totalCaloriesToday) kcal (\(totalProteinToday)g P, \(totalCarbsToday)g C, \(totalFatToday)g G)")
        }

        let recentNotes: [String: String] = {
            var dict: [String: String] = [:]
            for item in trailingCalendarSummaries(days: 7) {
                let n = AppSecurityGuard.sanitizeUntrustedTextForAI(journalNotesByDate[item.iso] ?? "", maxLength: 220)
                if !n.isEmpty { dict[item.iso] = n }
            }
            return dict
        }()

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile)
        let perfil: [String: Any] = redactPIIFromAI ? [
            "nombre": "Usuario",
            "edad": Int(userProfile.effectiveAgeYears.rounded(.down)),
            "sexo": userProfile.sex.rawValue,
            "peso_kg": latestBodyWeightKg ?? userProfile.weightKg,
            "altura_cm": userProfile.heightCm,
            "imc": norms.bmi,
            "fc_max_tanaka": norms.maxHrBpm,
            "vfc_esperada_ms": norms.hrvExpectedMs,
            "meta_sueno_h": norms.sleepTargetHours,
            "meta_hidratacion_l": norms.hydrationGoalLiters
        ] : [
            "nombre": userProfile.displayFirstName.isEmpty ? "Usuario" : userProfile.displayFirstName,
            "nombre_completo": userProfile.fullName.isEmpty ? "Usuario" : userProfile.fullName,
            "fecha_nacimiento": userProfile.birthDateIso ?? "NO_INDICADA",
            "edad": Int(userProfile.effectiveAgeYears.rounded(.down)),
            "sexo": userProfile.sex.rawValue,
            "peso_kg": latestBodyWeightKg ?? userProfile.weightKg,
            "altura_cm": userProfile.heightCm,
            "imc": norms.bmi,
            "fc_max_tanaka": norms.maxHrBpm,
            "vfc_esperada_ms": norms.hrvExpectedMs,
            "meta_sueno_h": norms.sleepTargetHours,
            "meta_hidratacion_l": norms.hydrationGoalLiters
        ]

        var metricas: [String: Any] = [:]
        if av.hasRecoveryData {
            metricas["recuperacion_pct"] = recoveryPercent
        } else if !(d?.hasRecordedSleep ?? false) {
            metricas["recuperacion_pct"] = "PENDIENTE_REGISTRO_SUENO"
        } else {
            metricas["recuperacion_pct"] = "NO_DISPONIBLE"
        }
        metricas["esfuerzo_pct"] = av.hasStrainData ? (strainPercent as Any) : "NO_DISPONIBLE"
        metricas["strain_21"] = av.hasStrainData ? (strain21 as Any) : "NO_DISPONIBLE"
        metricas["sueno_pct"] = av.hasSleepData ? (sleepPercent as Any) : "PENDIENTE_REGISTRO_SUENO"
        metricas["sueno_duracion"] = av.hasSleepData ? (sleepDurationText as Any) : "PENDIENTE_REGISTRO_SUENO"
        metricas["sueno_profundo_min"] = (d?.deepMinutes ?? 0) > 0 ? ((d?.deepMinutes ?? 0) as Any) : "NO_DISPONIBLE"
        metricas["sueno_rem_min"] = (d?.remMinutes ?? 0) > 0 ? ((d?.remMinutes ?? 0) as Any) : "NO_DISPONIBLE"
        metricas["vfc_ms"] = av.hasHrvData ? (hrvMs as Any) : "NO_DISPONIBLE"
        metricas["fc_reposo_ppm"] = av.hasRestingHrData ? (restingHrBpm as Any) : "NO_DISPONIBLE"
        metricas["frecuencia_respiratoria_rpm"] = av.hasRespData ? (respRateRpm as Any) : "NO_DISPONIBLE"
        metricas["spo2_pct"] = spo2Value.map { $0 as Any } ?? "NO_DISPONIBLE"
        metricas["temperatura_muneca_delta_c"] = resolvedWristTempDeltaCToday.map { ImprovingStore.formatTempDelta($0, includeUnit: true) as Any } ?? "NO_DISPONIBLE"
        if let td = resolvedWristTempDeltaCToday {
            metricas["temperatura_muneca_desviacion_c"] = td
        }
        metricas["estres_actual"] = av.hasStressData ? (displayStressScore as Any) : "NO_DISPONIBLE"
        metricas["estres_medio"] = av.hasStressData ? ((stressAvg ?? stressScore) as Any) : "NO_DISPONIBLE"
        metricas["energia_pct"] = av.hasEnergyData ? (energyPercent as Any) : "NO_DISPONIBLE"
        metricas["pasos"] = stepsCount.map { $0 as Any } ?? "NO_DISPONIBLE"
        metricas["vo2_max"] = latestVo2Max.map { $0 as Any } ?? "NO_DISPONIBLE"
        if workoutsToday.isEmpty {
            metricas["entrenamientos_hoy"] = "NINGUNO"
        } else {
            metricas["entrenamientos_hoy"] = workoutsToday.map { w in
                buildDetailedWorkoutContextDict(w, dateIso: selectedDateIso, includeExercises: true)
            }
        }

        let habitCatalogForAi = allManualSpecs.map { "\($0.id): \($0.title)" }
        let nowEpochForMem = Date().timeIntervalSince1970
        let activeConsciousness: [[String: Any]] = redactPIIFromAI ? [] : activeCoachMemories.prefix(30).map { mem in
            var entry: [String: Any] = [
                "categoria": mem.category.displayName,
                "importancia": mem.importance.rawValue,
                "hecho": AppSecurityGuard.sanitizeUntrustedTextForAI(mem.content, maxLength: 160)
            ]
            if let days = mem.daysRemaining(at: nowEpochForMem) {
                entry["temporal_caduca_en_dias"] = days
            }
            return entry
        }
        let recentEpisodeRows: [[String: Any]] = redactPIIFromAI ? [] : CoachConsciousnessEngine.recentValidEpisodes(
            coachEpisodes,
            excludingThreadId: activeCoachThreadId,
            maxCount: 5,
            nowEpoch: nowEpochForMem
        ).map { ep in
            ["fecha": ep.dateIso, "resumen": AppSecurityGuard.sanitizeUntrustedTextForAI(ep.summary, maxLength: 200)]
        }
        let confirmedNapsForAi: [[String: Any]] = confirmedNapSessions(for: selectedDateIso).map { n in
            [
                "horario": n.timeRangeLabel(),
                "duracion_min": n.durationMinutes,
                "origen": n.source.displayBadge,
                "recarga_energia_pct": n.estimatedEnergyRechargePct
            ]
        }
        let cal = Calendar.current
        let todayIsoStr = isoFormatter.string(from: Date())
        let yesterdayIsoStr = isoFormatter.string(from: cal.date(byAdding: .day, value: -1, to: Date()) ?? Date())
        let selectedPrevDate = cal.date(byAdding: .day, value: -1, to: selectedDate) ?? selectedDate
        let selectedPrevIso = isoFormatter.string(from: selectedPrevDate)
        let prevDayHabitTimes = journalEventTimesByDate[selectedPrevIso] ?? [:]
        let prevDayYesHabits = allManualSpecs.compactMap { spec -> String? in
            let eff = effectiveJournalHabitState(id: spec.id, for: selectedPrevIso)
            guard eff.state == .yes else { return nil }
            let autoTag = eff.isAuto ? " [auto]" : ""
            if let t = prevDayHabitTimes[spec.id], !t.isEmpty {
                return "\(spec.title) (\(t))\(autoTag)"
            }
            return "\(spec.title)\(autoTag)"
        }
        let moodScaleLabels = ["Agotado", "Bajo", "Normal", "Bien", "Excelente"]
        let todayMoodVal = journalMoodByDate[selectedDateIso]
        let todayMoodText = todayMoodVal.map { moodScaleLabels[max(0, min(4, $0 - 1))] } ?? "NO_REGISTRADO"
        let prevNoteText = AppSecurityGuard.sanitizeUntrustedTextForAI(journalNote(for: selectedPrevIso), maxLength: 220)
        var habitosAyerResumen: [String: Any] = [
            "fecha": selectedPrevIso,
            "marcados_si": prevDayYesHabits
        ]
        if let prevMood = journalMoodByDate[selectedPrevIso] {
            habitosAyerResumen["estado_animo"] = "\(prevMood)/5 (\(moodScaleLabels[max(0, min(4, prevMood - 1))]))"
        }
        if !redactPIIFromAI && !prevNoteText.isEmpty {
            habitosAyerResumen["nota"] = prevNoteText
        }

        let diarioHoy: [String: Any] = [
            "marcados_si": yesHabits,
            "marcados_no": noHabits,
            "horarios_habitos_hoy": dayHabitTimes,
            "cantidades_habitos_hoy": journalQuantitiesByDate[selectedDateIso] ?? [:],
            "estado_animo_1_a_5": todayMoodVal.map { $0 as Any } ?? "NO_REGISTRADO",
            "estado_animo_texto": todayMoodText,
            "nota_del_dia": redactPIIFromAI ? "OMITIDA_POR_PRIVACIDAD" : (noteToday.isEmpty ? "SIN_NOTA" : noteToday),
            "notas_recientes_7d": redactPIIFromAI ? [:] : recentNotes,
            "habitos_ayer_relevantes": habitosAyerResumen,
            "progreso_diario": [
                "completados_hoy": manualCompletedCount(for: selectedDateIso),
                "meta_diaria": requiredManualCountForCompletion,
                "dias_registrados_totales": totalManualDiarioDaysLogged,
                "rango_dias_seguimiento": manualDiarioSpanDays
            ],
            "siestas_confirmadas_hoy": confirmedNapsForAi,
            "habitos_disponibles": habitCatalogForAi,
            "memoria_largo_plazo_usuario": redactPIIFromAI ? [] : activeCoachMemories.map { AppSecurityGuard.sanitizeUntrustedTextForAI($0.content, maxLength: 160) },
            "conciencia_usuario": activeConsciousness,
            "continuidad_hilos_recientes": recentEpisodeRows,
            "modo_objetivo_global": globalGoalMode.coachSystemDirective
        ]

        let yesterdayMeals = mealsByDate[yesterdayIsoStr] ?? []
        let goalsNow = effectiveNutritionGoals
        let dynNut = dynamicStrainNutritionSnapshot
        let macrosRestantes: [String: Any] = [
            "kcal_restantes": max(goalsNow.kcal - totalCaloriesToday, 0),
            "proteina_restante_g": max(goalsNow.proteinG - totalProteinToday, 0),
            "carbos_restantes_g": max(goalsNow.carbsG - totalCarbsToday, 0),
            "grasas_restantes_g": max(goalsNow.fatG - totalFatToday, 0)
        ]

        let nutricionHoy: [String: Any] = [
            "kcal_ingeridas": totalCaloriesToday,
            "proteina_g": totalProteinToday,
            "carbos_g": totalCarbsToday,
            "grasas_g": totalFatToday,
            "objetivos_actuales": [
                "kcal": goalsNow.kcal,
                "proteina_g": goalsNow.proteinG,
                "carbos_g": goalsNow.carbsG,
                "grasas_g": goalsNow.fatG
            ],
            "macros_restantes_hoy": macrosRestantes,
            "nutricion_dinamica_strain": [
                "activa": dynNut.isEnabled,
                "fase": dynNut.phaseTitle,
                "delta_kcal": dynNut.kcalDelta,
                "delta_carbos_g": dynNut.carbsDeltaG,
                "delta_proteina_g": dynNut.proteinDeltaG,
                "extra_hidratacion_ml": dynNut.extraHydrationMl,
                "resumen": dynNut.summaryText
            ],
            "calidad_media": foodQualityScore.map { $0 as Any } ?? "SIN_COMIDAS",
            "hidratacion_ml": Int(totalHydrationTodayMl.rounded()),
            "meta_hidratacion_ml": Int(effectiveHydrationGoalMl.rounded()),
            "cafeina_mg": Int(totalCaffeineTodayMg.rounded()),
            "cafeina_residual_al_acostarse_mg": Int(caffeineAndMealTimingToday.estimatedCaffeineAtBedtimeMg.rounded()),
            "alcohol_bebidas": totalAlcoholTodayDrinks,
            "comidas_registradas": mealsToday.map { m -> [String: Any] in
                [
                    "id": m.id,
                    "hora": m.timeLabel,
                    "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(m.title, maxLength: 100),
                    "kcal": m.kcal,
                    "proteina_g": m.proteinG,
                    "carbos_g": m.carbsG,
                    "grasas_g": m.fatG,
                    "calidad": m.qualityScore
                ]
            },
            "comidas_ayer": yesterdayMeals.map { m -> [String: Any] in
                [
                    "id": m.id,
                    "fecha": yesterdayIsoStr,
                    "hora": m.timeLabel,
                    "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(m.title, maxLength: 100),
                    "kcal": m.kcal
                ]
            },
            "micronutrientes_hoy": dailyMicronutrientsSnapshot.map { mn -> [String: Any] in
                [
                    "nombre": mn.name,
                    "valor": mn.currentValue,
                    "objetivo": mn.targetValue,
                    "unidad": mn.unit
                ]
            } + [[
                "nombre": "Calcio",
                "valor": Int(totalCalciumTodayMg.rounded()),
                "objetivo": 1000,
                "unidad": "mg"
            ]]
        ]

        let latestLabsSummary: [[String: Any]] = latestBiomarkersByName.prefix(24).map { b in
            var row: [String: Any] = [
                "nombre": AppSecurityGuard.sanitizeUntrustedTextForAI(b.name, maxLength: 80),
                "valor": b.value,
                "unidad": AppSecurityGuard.sanitizeUntrustedTextForAI(b.unit, maxLength: 32),
                "estado": b.status.rawValue,
                "categoria": AppSecurityGuard.sanitizeUntrustedTextForAI(b.category, maxLength: 60)
            ]
            if let rMin = b.refMin { row["ref_min"] = rMin }
            if let rMax = b.refMax { row["ref_max"] = rMax }
            if let oMin = b.optimalMin { row["optimo_min"] = oMin }
            if let oMax = b.optimalMax { row["optimo_max"] = oMax }
            return row
        }

        let bioSnap = biologicalAgeSnapshot()
        var edadBiologicaDict: [String: Any] = [
            "edad_biologica_anos": bioSnap.hasData ? bioSnap.eval.bioAgeYears : bioSnap.eval.chronoAgeYears,
            "edad_cronologica_anos": bioSnap.eval.chronoAgeYears,
            "diferencia_total_anos": bioSnap.hasData ? bioSnap.eval.deltaYears : 0.0,
            "impacto_sueno_anos": bioSnap.eval.sleepDelta,
            "impacto_consistencia_sueno_anos": bioSnap.eval.sleepConsistencyDelta,
            "impacto_actividad_anos": bioSnap.eval.activityDelta,
            "impacto_fitness_anos": bioSnap.eval.fitnessDelta,
            "impacto_vo2_anos": bioSnap.eval.vo2Delta,
            "impacto_fcr_anos": bioSnap.eval.rhrDelta,
            "impacto_zonas_semanales_anos": bioSnap.eval.weeklyZonesDelta,
            "impacto_fuerza_semanal_anos": bioSnap.eval.weeklyStrengthDelta,
            "impacto_vfc_anos": bioSnap.eval.autonomicDelta,
            "impacto_cuerpo_anos": bioSnap.eval.bodyDelta,
            "impacto_analiticas_anos": bioSnap.eval.bloodLabsDelta
        ]
        if !redactPIIFromAI && !bioSnap.eval.labImpacts.isEmpty {
            edadBiologicaDict["impacto_biomarcadores_sangre"] = bioSnap.eval.labImpacts.prefix(12).map { imp -> [String: Any] in
                [
                    "biomarcador": AppSecurityGuard.sanitizeUntrustedTextForAI(imp.biomarker.name, maxLength: 60),
                    "valor": imp.biomarker.value,
                    "unidad": AppSecurityGuard.sanitizeUntrustedTextForAI(imp.biomarker.unit, maxLength: 24),
                    "delta_anos": imp.deltaYears
                ]
            }
        }

        let muscleSnaps = muscleGroupSnapshots()
        let freshMuscles = muscleSnaps.filter { $0.state == .recovered || $0.freshnessPct >= 80 }.map(\.muscle.rawValue)
        let fatiguedMuscles = muscleSnaps.filter { $0.state == .fatigued || $0.state == .exhausted }.map { "\($0.muscle.rawValue) (\($0.freshnessPct)%)" }
        let causalRows: [[String: Any]] = unifiedCausalInsights.prefix(6).map { item in
            [
                "categoria": item.categoryBadge,
                "titulo": item.title,
                "impacto": item.impactBadge,
                "detalle": item.detail
            ]
        }
        let longTermJournalRows = computeLongTermJournalTrendsSummaryForAI()

        // 7-day & 30-day longitudinal baselines so the Coach knows whether today's HRV/RHR/Sleep is high or low FOR THIS USER!
        let trail7 = trailingCalendarSummaries(days: 7).compactMap(\.summary)
        let trail30 = trailingCalendarSummaries(days: 30).compactMap(\.summary)
        func meanD(_ arr: [Double]) -> Double? { arr.isEmpty ? nil : AppleHealthExportImporter.round1(arr.reduce(0, +) / Double(arr.count)) }
        func meanI(_ arr: [Int]) -> Int? { arr.isEmpty ? nil : Int((Double(arr.reduce(0, +)) / Double(arr.count)).rounded()) }
        let cardioLoadSnap = trainingLoadAnalysis(tab: .cardio, spanDays: 30, windowPageOffset: 0)
        let overtrain = overtrainingAssessment
        let hmAlert = healthMonitorAlert(for: selectedDateIso)
        let lineasBase7d30d: [String: Any] = [
            "vfc_media_7d_ms": meanD(trail7.compactMap(\.hrvMs)).map { $0 as Any } ?? "SIN_DATOS",
            "vfc_media_30d_ms": meanD(trail30.compactMap(\.hrvMs)).map { $0 as Any } ?? "SIN_DATOS",
            "fcr_media_7d_ppm": meanD(trail7.compactMap(\.restingHrBpm)).map { $0 as Any } ?? "SIN_DATOS",
            "fcr_media_30d_ppm": meanD(trail30.compactMap(\.restingHrBpm)).map { $0 as Any } ?? "SIN_DATOS",
            "recuperacion_media_7d_pct": meanI(trail7.compactMap { validRecoveryPct(for: $0) }).map { $0 as Any } ?? "SIN_DATOS",
            "recuperacion_media_30d_pct": meanI(trail30.compactMap { validRecoveryPct(for: $0) }).map { $0 as Any } ?? "SIN_DATOS",
            "sueno_medio_7d_min": meanI(trail7.compactMap(\.asleepMinutes).filter { $0 > 0 }).map { $0 as Any } ?? "SIN_DATOS",
            "deuda_sueno_actual_min": d?.sleepDebtMinutes ?? 0,
            "consistencia_sueno_pct": sleepConsistencyPct.map { $0 as Any } ?? "SIN_DATOS",
            "strain_medio_7d_pct": meanI(trail7.compactMap(\.strainPct)).map { $0 as Any } ?? "SIN_DATOS",
            "pasos_medios_7d": meanI(trail7.compactMap(\.stepsCount)).map { $0 as Any } ?? "SIN_DATOS",
            "carga_cardio_actual": cardioLoadSnap.currentLoad,
            "estado_carga_cardio": cardioLoadSnap.currentState.rawValue,
            "acwr": AppleHealthExportImporter.round1(overtrain.acwr),
            "alertas_health_monitor": hmAlert.flaggedVitals
        ]

        let entrenos7d: [[String: Any]] = trailingCalendarSummaries(days: 7).flatMap { item in
            (item.summary?.workouts ?? []).map { w in
                buildDetailedWorkoutContextDict(
                    w,
                    dateIso: item.iso,
                    includeExercises: (item.iso == selectedDateIso) || !(w.loggedExercises?.isEmpty ?? true)
                )
            }
        }

        // Real user gym strength working weights & estimated 1RM per exercise so `create_strength_routine` never guesses random weights!
        var seenEx = Set<String>()
        var marcasFuerza: [[String: Any]] = []
        for s in strengthLogs.reversed() where s.completed && s.weightKg > 0 {
            let key = s.exercise.lowercased()
            if seenEx.insert(key).inserted {
                let snap = exercisePerformanceSnapshot(for: s.exercise)
                marcasFuerza.append([
                    "ejercicio": s.exercise,
                    "ultimo_peso_kg": s.weightKg,
                    "ultimas_reps": s.reps,
                    "1rm_estimado_kg": AppleHealthExportImporter.round1(snap.bestOneRepMaxKg),
                    "peso_sugerido_hoy_kg": snap.suggestedWeightKg
                ])
                if marcasFuerza.count >= 12 { break }
            }
        }

        let rutinasGuardadas: [[String: Any]] = workoutRoutines.prefix(8).map { r in
            [
                "id": r.id,
                "nombre": r.name,
                "ejercicios": r.exercises.map { "\($0.name) \($0.targetSets)x\($0.targetReps) @\(Int($0.defaultWeightKg))kg" }
            ]
        }

        // Habitual user dishes so `propose_macro_meals` prioritizes foods the user actually eats!
        var mealFreq: [String: (count: Int, sample: NutritionMealItem)] = [:]
        for (_, mList) in mealsByDate {
            for m in mList where !Self.isZeroCalorieCaffeineOnlyDrink(m) {
                let k = m.title.lowercased()
                let cur = mealFreq[k]
                mealFreq[k] = ((cur?.count ?? 0) + 1, m)
            }
        }
        let platosHabituales: [[String: Any]] = mealFreq.values
            .sorted { $0.count > $1.count }
            .prefix(8)
            .map { entry in
                [
                    "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(entry.sample.title, maxLength: 80),
                    "veces": entry.count,
                    "kcal": entry.sample.kcal,
                    "proteina_g": entry.sample.proteinG,
                    "carbos_g": entry.sample.carbsG,
                    "grasas_g": entry.sample.fatG
                ]
            }

        let twin = personalSensitivityTwinSnapshot
        let radar = proactiveImmunityRadarSnapshot

        let coreStateNow = liveCoreMascotState()
        let coreFillPct = liveCoreLiquidFillFraction.map { Int(($0 * 100.0).rounded()) }
        let appSensorsDesc = AppDistributionChannel.supportsProprietaryWearableProtocols
            ? "Apple Salud, Apple Watch (sincronización bidireccional), WHOOP BLE y Amazfit Helio Strap (con modo directo cifrado)"
            : "Apple Salud, Apple Watch (sincronización bidireccional) y sensores cardíacos BLE estándar"
        let appLiveWorkoutDesc = AppDistributionChannel.supportsProprietaryWearableProtocols
            ? "Entrenamiento en directo con ~87 deportes de Apple, mapa GPS, sincronización con Apple Watch o directamente con Helio Strap/WHOOP sin Watch, y Registrador de ejercicios separado (Modo Normal con IA y guía unilateral/bilateral + teclado numérico + descanso editable, y Modo Pro con tracking de movimiento VBT)."
            : "Entrenamiento en directo con ~87 deportes de Apple, mapa GPS, sincronización bidireccional con Apple Watch, y Registrador de ejercicios separado (Modo Normal con IA y guía unilateral/bilateral + teclado numérico + descanso editable, y Modo Pro con tracking de movimiento en Watch)."

        var coreMascotContext: [String: Any] = [
            "estado_actual": coreStateNow.rawValue,
            "significado": coreStateNow.accessibilityDescription,
            "resumen_vivo": liveCoreStatusBriefText,
            "regla_nivel_liquido": "La altura del líquido dentro de CORE refleja directamente tu reserva real (Batería corporal y Recuperación); los colores indican el estado activo (verde óptimo, ámbar fatiga, rojo-naranja sobreesfuerzo, violeta estrés alto, azul descanso nocturno, gris-ámbar batería crítica)."
        ]
        if let fPct = coreFillPct { coreMascotContext["nivel_liquido_pct"] = fPct }

        let contextoAppImproving: [String: Any] = [
            "nombre_app": "Improving",
            "pestanas_visibles_usuario": MainTab.allCases.filter { visibleTabs.contains($0) }.map(\.label),
            "estado_mascota_core": coreMascotContext,
            "apartados_y_funciones": [
                "hoy": "Resumen diario con Recuperación, Esfuerzo y rango objetivo óptimo, Sueño, Monitor de Salud (desviaciones nocturnas), Batería corporal continua, Estrés mental vs físico y Revisión semanal.",
                "diario_e_informacion": "Registro diario de hábitos manuales y AUTO (dosis, hora, estado de ánimo, nota y ventana de cafeína) + pestaña Información con correlaciones estadísticas de alta precisión (30 d, 90 d, 6 m, Todo) ancladas solo a días cerrados, ajustadas por fatiga/sueño y filtrando noches atípicas.",
                "fitness": appLiveWorkoutDesc + " Incluye además Carga cardiovascular y muscular, Frescura muscular por grupo y Rutinas guardadas.",
                "biologia": "Edad biológica, Ritmo de envejecimiento, VO2 máx., HRR, composición corporal, tensión arterial y Analíticas de sangre.",
                "nutricion": "Registro rápido por foto, código de barras, voz o texto, Nutrición dinámica según esfuerzo, Micronutrientes, Hidratación y Recetas.",
                "sensores_y_extras": appSensorsDesc + "; Alarma inteligente por fase de sueño, Calendario, Clima, Amigos y Modo Privacidad."
            ]
        ]

        var payload: [String: Any] = [
            "hora_local_actual": AppFormatters.hhmmString(from: Date()),
            "fecha_hoy": todayIsoStr,
            "fecha_ayer": yesterdayIsoStr,
            "fecha_seleccionada": selectedDateIso,
            "origen_datos": "Apple Health / Sensores reales (cero datos inventados)",
            "metodo_vfc": AppDistributionChannel.shortLabel(for: hrvCalculationMethod),
            "contexto_app_improving": contextoAppImproving,
            "perfil": perfil,
            "metricas_hoy": metricas,
            "lineas_base_7d_30d": lineasBase7d30d,
            "entrenamientos_ultimos_7d": entrenos7d,
            "marcas_fuerza_reales": marcasFuerza,
            "rutinas_guardadas": rutinasGuardadas,
            "platos_habituales_usuario": platosHabituales,
            "gemelo_fisiologico_personal": [
                "calibrado": twin.isCalibrated,
                "vida_media_cafeina_h": twin.caffeineHalfLifeHours,
                "sensibilidad_cafeina": twin.caffeineSensitivityLabel,
                "hora_corte_cafeina": twin.recommendedCaffeineCutoffLabel,
                "sueno_optimo_personal_h": twin.personalOptimalSleepHours,
                "strain_sweet_spot_21": twin.personalStrainSweetSpot,
                "resumen": twin.summaryText
            ],
            "radar_proactivo_y_sensacion": [
                "nivel_riesgo_0_a_2": radar.riskLevel,
                "titular": radar.headline,
                "senales": radar.signals,
                "contradiccion_subjetiva": radar.subjectiveMismatchText ?? "NINGUNA",
                "resumen": radar.summary
            ],
            "edad_biologica": edadBiologicaDict,
            "diario_hoy": diarioHoy,
            "nutricion_hoy": nutricionHoy,
            "frescura_muscular": [
                "musculos_frescos": freshMuscles,
                "musculos_fatigados": fatiguedMuscles,
                "auto_deload_activo": autoDeloadModeActive,
                "todos_los_musculos": muscleSnaps.map { m -> [String: Any] in
                    [
                        "musculo": m.muscle.rawValue,
                        "frescura_pct": m.freshnessPct,
                        "estado": m.state.rawValue,
                        "series_recientes": m.recentSets,
                        "volumen_kg": AppleHealthExportImporter.round1(m.recentVolumeKg),
                        "carga": m.loadScore
                    ]
                }
            ],
            "ajustes_app_actuales": buildCoachAppSettingsContext(),
            "causalidad_cruzada_local": causalRows
        ]
        if let micro = adaptiveMicrocycleSnapshot {
            payload["plan_evento_microciclo"] = [
                "objetivo": micro.plan.title,
                "foco": micro.plan.sportFocus,
                "fecha_meta": micro.plan.targetDateIso,
                "dias_restantes": micro.daysRemaining,
                "fase_actual": micro.phaseName,
                "prescripcion_hoy": micro.todayPrescription
            ]
        }
        if !longTermJournalRows.isEmpty {
            payload["correlaciones_diario_30d_6m"] = longTermJournalRows
        }
        if let w = weatherSnapshot {
            payload["contexto_meteorologico_hoy"] = [
                "ciudad": redactPIIFromAI ? "OMITIDA_POR_PRIVACIDAD" : w.cityName,
                "temperatura_c": w.temperatureC,
                "sensacion_termica_c": w.apparentTempC,
                "humedad_pct": w.humidityPct,
                "indice_uv": w.uvIndex,
                "condicion": w.conditionLabel,
                "deriva_fc_estimada_ppm": w.estimatedHrDriftBpm,
                "agua_extra_ml": w.extraHydrationMl,
                "ajuste_esfuerzo_pct": -w.strainAdjustmentPct,
                "resumen": w.effortImpactSummary
            ]
        }
        if AppDistributionChannel.supportsProprietaryWearableProtocols,
           !whoopSensorCacheByDate.isEmpty || whoopConnected || d?.dualSensorFusionLabel != nil {
            var dualInfo: [String: Any] = [
                "modo_fusion": dualSensorFusionMode.displayName,
                "modelo_whoop": preferredWhoopModel.displayName,
                "whoop_conectada": whoopConnected,
                "dias_cache_whoop": whoopSensorCacheByDate.count
            ]
            if let fl = d?.dualSensorFusionLabel { dualInfo["origen_hoy"] = fl }
            if let hl = d?.hrvSourceDeviceLabel { dualInfo["dispositivo_vfc"] = hl }
            if let sl = d?.sleepSourceLabel { dualInfo["dispositivo_sueno"] = sl }
            if let stl = d?.stressSourceLabel { dualInfo["dispositivo_estres"] = stl }
            if let cov = d?.whoopNightCoveragePct { dualInfo["cobertura_nocturna_whoop_pct"] = cov }
            if let conc = d?.dualSensorConcordanceLabel { dualInfo["concordancia_sensores"] = conc }
            if let wHrv = d?.watchBaselineHrvMs { dualInfo["vfc_referencia_watch_ms"] = wHrv }
            if let wRhr = d?.watchBaselineRhrBpm { dualInfo["fcr_referencia_watch_ppm"] = wRhr }
            payload["fusion_sensores_dual"] = dualInfo
        }
        let hasHelioTodayOrSaved = AppDistributionChannel.supportsProprietaryWearableProtocols && (
            helioConnected
            || helioHasSavedStrap
            || helioTelemetry.hasAuthKey
            || latestHelioHealthKitSyncDate != nil
            || (d?.hrvSourceDeviceLabel?.uppercased().contains("HELIO") == true)
            || (d?.sleepSourceLabel?.uppercased().contains("HELIO") == true)
            || (d?.stressSourceLabel?.uppercased().contains("HELIO") == true)
        )
        if hasHelioTodayOrSaved {
            var helioInfo: [String: Any] = [
                "dispositivo": helioTelemetry.deviceName,
                "conectada_ble_directo": helioConnected,
                "guardada_en_iphone": helioHasSavedStrap,
                "alarma_inteligente_helio": notificationSettings.helioSmartAlarmEnabled,
                "auto_deteccion_entrenos_helio": notificationSettings.autoHelioWorkoutDetectionEnabled,
                "entreno_en_vivo_helio_activo": helioLiveWorkout.isActive,
                "falta_servicio_fc_0x180d": helioTelemetry.hrServiceMissing,
                "contacto_piel_perdido": helioTelemetry.skinContactLost,
                "soporta_alerta_ble_0x1802": helioTelemetry.supportsDirectBleAlert,
                "paquetes_rr_ble_recibidos": helioTelemetry.rrPacketsReceived,
                "modo_directo_cifrado_activo": helioTelemetry.isChannelAuthenticated,
                "tiene_auth_key_guardada": helioTelemetry.hasAuthKey,
                "sincronizando_historial_ahora": helioTelemetry.isSyncingDirectHistory,
                "colocacion_helio": helioTelemetry.placementIsBicep ? "bíceps" : "muñeca",
                "exportacion_apple_salud_activa": helioTelemetry.autoExportHealthKitEnabled,
                "nota_vfc_zepp": helioTelemetry.isChannelAuthenticated
                    ? "Modo BLE directo cifrado (0xFEE0) activo: Improving descarga la curva completa de VFC RMSSD, fases de sueño, estrés nativo, SpO₂, frecuencia respiratoria, temperatura y entrenos directamente desde la Helio Strap."
                    : "Sin modo directo cifrado (Auth Key), la app oficial de Zepp solo exporta 2–4 muestras de VFC/noche a Apple Salud y el Empuje de FC BLE (0x2A37) solo transmite BPM sin R-R."
            ]
            if let bpm = helioLiveHrBpm { helioInfo["fc_directo_ppm"] = bpm }
            if let batt = helioBatteryPct { helioInfo["bateria_pct"] = batt }
            if let chg = helioTelemetry.directBatteryCharging { helioInfo["cargando"] = chg }
            if let steps = helioTelemetry.directRealtimeSteps, steps > 0 { helioInfo["pasos_ble_directo"] = steps }
            if let syncDt = helioTelemetry.lastDirectSyncDate {
                helioInfo["ultima_descarga_directa"] = AppFormatters.hhmm.string(from: syncDt)
            }
            if let authErr = helioTelemetry.authErrorMessage, !authErr.isEmpty {
                helioInfo["error_autenticacion"] = authErr
            }
            if let model = helioTelemetry.modelNumber { helioInfo["modelo"] = model }
            if let fw = helioTelemetry.firmwareRevision { helioInfo["firmware"] = fw }
            if let hrvMeth = d?.hrvMethodLabel { helioInfo["metodo_vfc_hoy"] = hrvMeth }
            if let hkDt = latestHelioHealthKitSyncDate {
                helioInfo["ultimo_dato_zepp_apple_salud"] = AppFormatters.hhmm.string(from: hkDt)
            }
            payload["amazfit_helio_strap"] = helioInfo
        }
        // Strict Precision & Confidence Grounding (prevents overclaiming when calibrating or FDR q >= 0.10!)
        let confEval = todayConfidenceEvaluation
        let drivers = todayRecoveryDriversBreakdown
        let confDict: [String: Any] = [
            "nivel": confEval.tier.rawValue,
            "puntuacion_pct": confEval.scorePct,
            "noches_baseline": confEval.baselineNights,
            "detalle": confEval.reason
        ]
        var precisionBlock: [String: Any] = [
            "confianza_datos": confDict,
            "lthr_estimado_ppm": dynamicLthrEstimate.lthrBpm,
            "regla_rigor": "No afirmes causalidad si noches_baseline < 14 o q_fdr >= 0.10; menciona incertidumbre cuando nivel == calibrando."
        ]
        if !drivers.drivers.isEmpty {
            precisionBlock["drivers_recuperacion"] = drivers.drivers.map { dr in
                ["factor": dr.label, "delta_pts": dr.deltaPoints, "detalle": dr.detail] as [String: Any]
            }
        }
        if drivers.parasympatheticSaturationDetected, let note = drivers.parasympatheticNote {
            precisionBlock["saturacion_parasimpatica"] = note
        }
        if let lfhf = d?.overnightLfHfRatio { precisionBlock["lf_hf_nocturno"] = lfhf }
        if let si = d?.baevskySiMean { precisionBlock["baevsky_si_diurno"] = si }
        if let slope = d?.sleepSession?.recoverySlopeBpmPerHour { precisionBlock["pendiente_fc_nocturna_ppm_h"] = slope }
        if let empTdee = empiricalAdaptiveTdee {
            let tdeeDict: [String: Any] = [
                "tdee_kcal": empTdee.blendedMaintenanceKcal,
                "ingesta_media_kcal": empTdee.avgIntakeKcal,
                "cambio_peso_semanal_kg": empTdee.trendDeltaKgPerWeek,
                "adherencia_pct": empTdee.adherencePct
            ]
            precisionBlock["tdee_empirico_adaptativo"] = tdeeDict
        }
        if let bioRun = runningBiomechanicsSnapshot {
            var bioMap: [String: Any] = ["fatiga_neuromuscular_elevada": bioRun.fatigueElevated]
            if let g = bioRun.avgGctMs { bioMap["tiempo_contacto_ms"] = g }
            if let o = bioRun.avgVerticalOscCm { bioMap["oscilacion_vertical_cm"] = o }
            if let s = bioRun.avgStrideLenM { bioMap["longitud_zancada_m"] = s }
            if let txt = bioRun.summary { bioMap["alerta"] = txt }
            precisionBlock["biomecanica_carrera"] = bioMap
        }
        payload["precision_y_confianza"] = precisionBlock
        if !redactPIIFromAI && !latestLabsSummary.isEmpty {
            payload["analiticas_recientes"] = latestLabsSummary
        }
        let calPrivacy = effectiveCalendarPrivacyMode
        if calPrivacy != .disabled, let calSnap = calendarContextSnapshot {
            let todayEvList: [[String: Any]] = calSnap.todayBrief.events.prefix(12).map { ev in
                let st = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: ev.startEpoch))
                let en = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: ev.endEpoch))
                return [
                    "inicio": st,
                    "fin": en,
                    "todo_el_dia": ev.isAllDay,
                    "categoria": ev.category.displayLabel,
                    "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(ev.promptTitle(privacyMode: calPrivacy), maxLength: 120),
                    "fuente": AppSecurityGuard.sanitizeUntrustedTextForAI(ev.sourceTag, maxLength: 40)
                ]
            }
            let tomorrowEvList: [[String: Any]] = calSnap.tomorrowBrief.events.prefix(8).map { ev in
                let st = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: ev.startEpoch))
                let en = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: ev.endEpoch))
                return [
                    "inicio": st,
                    "fin": en,
                    "todo_el_dia": ev.isAllDay,
                    "categoria": ev.category.displayLabel,
                    "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(ev.promptTitle(privacyMode: calPrivacy), maxLength: 120)
                ]
            }
            var calDict: [String: Any] = [
                "fuente": calSnap.sourceLabel,
                "nivel_privacidad": calPrivacy.label,
                "permite_escribir_bloques": calendarAllowCoachWrites,
                "carga_cognitiva_hoy_0_100": calSnap.todayBrief.cognitiveLoadIndex,
                "minutos_ocupados_hoy": calSnap.todayBrief.busyMinutes,
                "eventos_hoy": todayEvList,
                "carga_cognitiva_manana_0_100": calSnap.tomorrowBrief.cognitiveLoadIndex,
                "eventos_manana": tomorrowEvList
            ]
            if let win = calSnap.todayBrief.bestWorkoutWindow {
                let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.startEpoch))
                let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.endEpoch))
                calDict["mejor_hueco_entreno_hoy"] = "\(ws)-\(we) (\(win.durationMinutes) min, \(win.periodLabel))"
            }
            if let tomorrowWin = calSnap.tomorrowBrief.bestWorkoutWindow {
                let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: tomorrowWin.startEpoch))
                let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: tomorrowWin.endEpoch))
                calDict["mejor_hueco_entreno_manana"] = "\(ws)-\(we) (\(tomorrowWin.durationMinutes) min)"
            }
            if let early = upcomingEarlyWakeWarning() {
                calDict["madrugon_manana"] = AppSecurityGuard.sanitizeUntrustedTextForAI(early.label, maxLength: 80)
            }
            if !calSnap.upcomingMilestones.isEmpty && calPrivacy == .fullTitles {
                calDict["hitos_7d"] = calSnap.upcomingMilestones.map { AppSecurityGuard.sanitizeUntrustedTextForAI($0, maxLength: 120) }
            }
            payload["agenda_y_calendario"] = calDict
        }

        // Inject Circadian Digital Twin (Forger-Kronauer), Strap Fit Guard, Vagal Resonance & Orthostatic CNS Test
        if let circ = circadianDigitalTwin(for: selectedDateIso) {
            var circDict: [String: Any] = [
                "dlmo_melatonina_hhmm": circ.dlmoLabel,
                "tmin_nadir_hhmm": circ.tMinLabel,
                "zona_prohibida_sueno": circ.wakeMaintenanceLabel,
                "pico_fuerza_vbt": circ.peakStrengthLabel,
                "desfase_fase_min": circ.phaseShiftMinutes,
                "zona_prc_actual": circ.prcZone.spanishLabel,
                "accion_prc_actual": circ.prcActionTitle,
                "modelo": circ.modelConfidenceLabel
            ]
            if let dl = circ.watchDaylightMinutes, dl > 0 { circDict["luz_solar_watch_min"] = dl }
            if let sj = circ.socialJetlagMinutes { circDict["jetlag_social_min"] = sj }
            if let calAligned = circ.calendarAlignedSummary { circDict["hueco_pico_vbt_calendario"] = calAligned }
            payload["reloj_circadiano_hoy"] = circDict
        }
        if AppDistributionChannel.supportsProprietaryWearableProtocols,
           let fit = whoopStrapFitReport(for: selectedDateIso) {
            payload["ajuste_optico_whoop"] = [
                "estado": fit.severity.spanishLabel,
                "calidad_media": fit.meanSignalQuality,
                "tramos_bajos_noche_pct": fit.nightLowQualityPct,
                "tramos_bajos_entreno_pct": fit.workoutLowQualityPct,
                "consejo": fit.advice
            ]
        }
        if let vRpm = personalVagalResonanceRpm {
            payload["resonancia_vagal_personal_rpm"] = vRpm
        }

        // Inject Tier-1 Real Autonomic Deep Insights (100% real sensor telemetry: Nocturnal HR Curve, Mental vs Physical Stress, HRV CV% & Peak Window)
        if let noc = nocturnalHrMorphology(for: selectedDateIso) {
            var nocDict: [String: Any] = [
                "patron_curva": noc.pattern.title,
                "interpretacion_patron": noc.pattern.shortHint,
                "sueno_restaurador_min": noc.restorativeMinutes,
                "sueno_restaurador_texto": noc.restorativeFormatted,
                "sueno_restaurador_pct": noc.restorativePct,
                "sueno_total_min": noc.totalAsleepMinutes,
                "fc_nadir_ppm": Int(noc.nadirHrBpm.rounded()),
                "hora_nadir": noc.nadirTimeLabel,
                "minutos_hasta_nadir": noc.minutesToNadir,
                "porcentaje_noche_hasta_nadir": Int((noc.nadirFractionOfNight * 100.0).rounded()),
                "retraso_hasta_zona_restauradora_min": noc.delayedRecoveryMinutes,
                "umbral_restaurador_ppm": Int(noc.restorativeThresholdBpm.rounded()),
                "subida_pre_despertar_ppm": Double((noc.preWakeRiseBpm * 10).rounded()) / 10.0,
                "micro_despertares_autonomicos_ocultos": noc.silentArousalsCount,
                "fuente": noc.sourceLabel
            ]
            if let dip = noc.dipPct {
                nocDict["dip_nocturno_pct"] = Double((dip * 10).rounded()) / 10.0
            }
            if let dc = noc.dipClass {
                nocDict["clasificacion_dip"] = dc.title
            }
            payload["curva_fc_nocturna_sueno_restaurador"] = nocDict
        }

        let mpStress = mentalPhysicalStress(for: selectedDateIso)
        if mpStress.hasData {
            let peaksPayload: [[String: Any]] = mpStress.peaks.prefix(6).map { pk in
                var p: [String: Any] = [
                    "franja": pk.timeRangeLabel,
                    "duracion_min": pk.durationMinutes,
                    "fc_media_ppm": Int(pk.avgHrBpm.rounded()),
                    "exceso_sobre_basal_reposo_ppm": Int(pk.excessHrBpm.rounded()),
                    "intensidad_0_100": pk.peakIntensity,
                    "pasos_en_franja": pk.stepsInWindow
                ]
                if let hint = pk.contextHint { p["contexto_detectado"] = AppSecurityGuard.sanitizeUntrustedTextForAI(hint, maxLength: 100) }
                return p
            }
            payload["estres_mental_vs_fisico_hoy"] = [
                "estres_mental_min": mpStress.mentalStressMinutes,
                "estres_mental_score_0_100": mpStress.mentalStressScore,
                "carga_fisica_movimiento_min": mpStress.physicalLoadMinutes,
                "carga_fisica_score_0_100": mpStress.physicalLoadScore,
                "calma_despierto_min": mpStress.calmAwakeMinutes,
                "reparto_mental_pct": mpStress.mentalSharePct,
                "reparto_fisico_pct": mpStress.physicalSharePct,
                "canal_dominante": mpStress.dominantLabel,
                "basal_fc_en_reposo_despierto_ppm": Int(mpStress.quietBaselineHrBpm.rounded()),
                "picos_estres_mental_en_reposo_count": mpStress.peaks.count,
                "picos_estres_mental_en_reposo": peaksPayload,
                "fuente": mpStress.sourceLabel
            ]
        }

        let hrvStab = hrvStabilityAndPeak(for: selectedDateIso)
        var hrvStabDict: [String: Any] = [
            "noches_validas_7d": hrvStab.validDays7d,
            "datos_suficientes_cv": hrvStab.hasEnoughDataForCv,
            "estado_preparacion": hrvStab.readinessState.title,
            "titular": hrvStab.headline,
            "resumen": hrvStab.detailMessage,
            "posible_falso_verde_saturacion_parasimpatica": hrvStab.isPossibleParasympatheticSaturation,
            "ventana_pico_supercompensacion": hrvStab.isPeakSupercompensationWindow
        ]
        if let cv = hrvStab.lnHrvCvPct7d {
            hrvStabDict["ln_vfc_cv_7d_pct"] = Double((cv * 10).rounded()) / 10.0
        }
        if let rawCv = hrvStab.rawHrvCvPct7d {
            hrvStabDict["vfc_raw_cv_7d_pct"] = Double((rawCv * 10).rounded()) / 10.0
        }
        if let b = hrvStab.stabilityBand {
            hrvStabDict["banda_estabilidad"] = b.title
        }
        if let z = hrvStab.todayLnZScore {
            hrvStabDict["z_score_hoy_vs_30d"] = Double((z * 100).rounded()) / 100.0
        }
        if !hrvStab.triggers.isEmpty {
            hrvStabDict["factores_detectados"] = hrvStab.triggers
        }
        payload["estabilidad_vfc_y_pico"] = hrvStabDict
        if let latestOrtho = orthostaticTestHistory.first {
            var oDict: [String: Any] = [
                "fecha": latestOrtho.dateIso,
                "fc_tumbado": latestOrtho.supineHrBpm,
                "fc_de_pie": latestOrtho.standingHrBpm,
                "delta_fc_ortostatica": latestOrtho.deltaHrBpm,
                "veredicto_snc": latestOrtho.verdict.rawValue,
                "interpretacion": latestOrtho.interpretation
            ]
            if let r = latestOrtho.ewingRatio3015 { oDict["ratio_ewing_30_15"] = r }
            if let aw = latestOrtho.arterialWaveform {
                oDict["indice_reflexion_dicrotica_pct_experimental"] = aw.reflectionIndexPct
            }
            payload["ultimo_test_ortostatico"] = oDict
        }

        // Inject 200 Hz Bilateral Strength Lab & Daily 1RM LVP telemetry (live session or last 14 days)
        var recentVbtSummaries: [[String: Any]] = []
        if liveStrengthSession.isSessionActive {
            var liveDict: [String: Any] = [
                "estado": "sesion_en_directo",
                "ejercicio": liveStrengthSession.selectedExerciseName,
                "peso_actual_kg": liveStrengthSession.selectedWeightKg,
                "objetivo_perdida_vel_pct": liveStrengthSession.trainingGoal.targetVelocityLossPct,
                "sensores": liveStrengthSession.activeSensorsBadge
            ]
            if let est = liveStrengthSession.daily1RmEstimate {
                liveDict["1rm_diario_kg"] = est.daily1RmKg
                liveDict["carga_sugerida_kg"] = est.suggestedLoadKg
                liveDict["recomendacion_lvp"] = est.recommendationHeadline
            }
            if let cRep = liveStrengthSession.liveCollapseRepNumber {
                liveDict["colapso_unilateral_rep"] = cRep
                if let weak = liveStrengthSession.liveWeakerSideLabel {
                    liveDict["brazo_mas_debil"] = weak
                }
            }
            recentVbtSummaries.append(liveDict)
        }
        let recentDaysForVbt = realHistory.values.sorted { $0.dateIso > $1.dateIso }.prefix(14)
        for day in recentDaysForVbt {
            for wk in day.workouts {
                for ex in (wk.loggedExercises ?? []) {
                    let vbtSets = ex.sets.compactMap { s -> (WorkoutExerciseSetEntry, VbtSetTelemetry)? in
                        guard let t = s.vbtTelemetry else { return nil }
                        return (s, t)
                    }
                    guard let (_, lastT) = vbtSets.last else { continue }
                    var exDict: [String: Any] = [
                        "fecha": day.dateIso,
                        "ejercicio": ex.name,
                        "series_vbt": vbtSets.count,
                        "vel_media_ms": lastT.meanConcentricVelMs,
                        "perdida_vel_pct": lastT.velocityLossPct,
                        "rir_est": lastT.estimatedRir,
                        "calidad_tecnica": lastT.formQualityScore
                    ]
                    if let rm = vbtSets.compactMap({ $0.1.dailyEstimated1RmKg }).last {
                        exDict["1rm_diario_kg"] = rm
                    }
                    if let asym = lastT.avgAsymmetryPct {
                        exDict["asimetria_media_pct"] = asym
                    }
                    if let cRep = vbtSets.compactMap({ $0.1.collapseRepNumber }).first {
                        exDict["colapso_unilateral_rep"] = cRep
                        if let weak = vbtSets.compactMap({ $0.1.weakerSideLabel }).first {
                            exDict["brazo_mas_debil"] = weak
                        }
                    }
                    if let lag = lastT.avgPhaseLagMs {
                        exDict["desfase_interbrazo_ms"] = lag
                    }
                    recentVbtSummaries.append(exDict)
                    if recentVbtSummaries.count >= 8 { break }
                }
                if recentVbtSummaries.count >= 8 { break }
            }
            if recentVbtSummaries.count >= 8 { break }
        }
        if !recentVbtSummaries.isEmpty {
            payload["laboratorio_bilateral_vbt_200hz"] = recentVbtSummaries
        }

        // MARK: - Complete Full-App Context Blocks (100% Visibility Across Every Screen & History Domain)

        // 1. Pace of Aging (WHOOP Healthspan-style 30d vs prior 30d)
        if let pace = paceOfAgingSnapshot() {
            var paceDict: [String: Any] = [
                "multiplicador_x": pace.multiplier,
                "estado": pace.statusLabel,
                "explicacion": pace.explanation
            ]
            if let d30 = pace.deltaVsPrior30d {
                paceDict["delta_vs_30d_anteriores_anos"] = d30
            }
            payload["ritmo_envejecimiento_pace_of_aging"] = paceDict
        }

        // 2. Clinical Biology, Peak-Anchored HRR, Body Composition & Health Monitor
        let hrr30Vals = trail30.compactMap(\.hrRecoveryBpm)
        let recentHrrWorkouts: [[String: Any]] = trail30
            .flatMap { day in
                day.workouts.compactMap { w -> [String: Any]? in
                    guard let h1 = w.hrRecovery1MinBpm else { return nil }
                    var row: [String: Any] = [
                        "fecha": day.dateIso,
                        "entreno": AppSecurityGuard.sanitizeUntrustedTextForAI(w.title, maxLength: 60),
                        "hrr_1m_ppm": h1
                    ]
                    if let h2 = w.hrRecovery2MinBpm { row["hrr_2m_ppm"] = h2 }
                    if let pk = w.hrRecoveryPeakHrBpm ?? w.maxHrBpm { row["pico_fc_ppm"] = pk }
                    if let a1 = w.hrRecoveryAfter1MinBpm { row["fc_tras_1m_ppm"] = a1 }
                    return row
                }
            }
            .suffix(6)
        var bioClinical: [String: Any] = [
            "alertas_health_monitor": [
                "cantidad": hmAlert.count,
                "critica": hmAlert.isCritical,
                "vitales_desviados": hmAlert.flaggedVitals,
                "titular": hmAlert.headline,
                "ajuste_esfuerzo_sugerido_pct": hmAlert.strainReductionPct
            ]
        ]
        if let vo2Rec = latestVo2MaxRecord {
            bioClinical["vo2_max_ml_kg_min"] = vo2Rec.value
            bioClinical["vo2_max_fecha"] = vo2Rec.dateIso
        }
        if let hrrRec = latestHrRecoveryRecord {
            bioClinical["hrr_ultima_1m_ppm"] = hrrRec.value
            bioClinical["hrr_ultima_fecha"] = hrrRec.dateIso
        }
        if let hrrAvg30 = meanD(hrr30Vals) {
            bioClinical["hrr_media_30d_ppm"] = hrrAvg30
        }
        if !recentHrrWorkouts.isEmpty {
            bioClinical["hrr_entrenos_recientes_anclados_al_pico"] = recentHrrWorkouts
        }
        if let wt = latestBodyWeightKg { bioClinical["peso_kg"] = wt }
        if let bf = latestBodyFatPct { bioClinical["grasa_corporal_pct"] = bf }
        if let lm = latestLeanMassKg { bioClinical["masa_magra_kg"] = lm }
        if let bp = latestBloodPressure {
            bioClinical["tension_arterial_sistolica_mmhg"] = bp.sys
            bioClinical["tension_arterial_diastolica_mmhg"] = bp.dia
        }
        if let glu = cgmMgDl { bioClinical["glucosa_mg_dl"] = glu }
        if let dl = d?.daylightMinutes { bioClinical["luz_solar_min"] = dl }
        if let noise = d?.sleepNoiseOver50Db { bioClinical["ruido_nocturno_sobre_50db_min"] = noise }
        if let ak = d?.activeKcal { bioClinical["kcal_activas_hoy"] = ak }
        if let bk = d?.basalKcal { bioClinical["kcal_basales_hoy"] = bk }
        if cycleTrackingSettings.isEnabled,
           let cyc = WhoopPhysiologyEngine.computeCyclePhase(settings: cycleTrackingSettings, referenceDate: selectedDate) {
            bioClinical["seguimiento_ciclo"] = [
                "fase": cyc.phase.rawValue,
                "dia_ciclo": cyc.dayOfCycle,
                "duracion_ciclo_dias": cyc.cycleLengthDays,
                "dias_hasta_proximo_periodo": cyc.daysUntilNextPeriod,
                "calibracion_lutea_activa": cyc.isLutealCalibrationActive,
                "consejo_entreno": cyc.trainingAdvice,
                "consejo_nutricion": cyc.nutritionAdvice
            ]
        }
        payload["biologia_y_salud_clinica"] = bioClinical

        // Full Lab Reports archive (dates, titles, summaries, all biomarkers with ref/optimal bounds) when PII mode allows
        if !redactPIIFromAI && !labReports.isEmpty {
            payload["analiticas_historial_completo"] = labReports
                .sorted { $0.dateIso > $1.dateIso }
                .prefix(3)
                .map { rep -> [String: Any] in
                    [
                        "fecha": rep.dateIso,
                        "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(rep.title, maxLength: 80),
                        "fuente": AppSecurityGuard.sanitizeUntrustedTextForAI(rep.sourceLabel, maxLength: 50),
                        "resumen": AppSecurityGuard.sanitizeUntrustedTextForAI(rep.summary, maxLength: 220),
                        "total_biomarcadores": rep.biomarkers.count,
                        "biomarcadores": rep.biomarkers.prefix(40).map { b -> [String: Any] in
                            var bd: [String: Any] = [
                                "nombre": AppSecurityGuard.sanitizeUntrustedTextForAI(b.name, maxLength: 70),
                                "valor": b.value,
                                "unidad": AppSecurityGuard.sanitizeUntrustedTextForAI(b.unit, maxLength: 24),
                                "estado": b.status.rawValue
                            ]
                            if let rLo = b.refMin { bd["ref_min"] = rLo }
                            if let rHi = b.refMax { bd["ref_max"] = rHi }
                            if let oLo = b.optimalMin { bd["opt_min"] = oLo }
                            if let oHi = b.optimalMax { bd["opt_max"] = oHi }
                            return bd
                        }
                    ]
                }
        }

        // 3. Detailed Sleep Today + Tonight Sleep Plan + Pending Naps + Caffeine & Meal Timing Window
        let caffSnap = caffeineAndMealTimingToday
        let sleepPlan = computedSleepPlan
        var caffDict: [String: Any] = [
            "cafeina_total_mg": Int(caffSnap.totalCaffeineTodayMg.rounded()),
            "cafeina_residual_al_acostarse_mg": Int(caffSnap.estimatedCaffeineAtBedtimeMg.rounded()),
            "libre_cafeina_para_dormir": caffSnap.caffeineClearForSleep,
            "resumen": caffSnap.statusSummary
        ]
        if let lc = caffSnap.lastCaffeineTimeLabel { caffDict["ultima_cafeina_hora"] = lc }
        if let fm = caffSnap.firstMealTimeLabel { caffDict["primera_comida_hora"] = fm }
        if let lm = caffSnap.lastMealTimeLabel { caffDict["ultima_comida_hora"] = lm }
        if let ew = caffSnap.eatingWindowHours { caffDict["ventana_alimentacion_h"] = AppleHealthExportImporter.round1(ew) }
        if let fh = caffSnap.fastingHours { caffDict["ayuno_h"] = AppleHealthExportImporter.round1(fh) }
        if let hBed = caffSnap.hoursFromLastMealToBedtime { caffDict["horas_ultima_comida_a_dormir"] = AppleHealthExportImporter.round1(hBed) }

        let pendingNapsForAi: [[String: Any]] = pendingNapSessions(for: selectedDateIso).map { n in
            [
                "horario": n.timeRangeLabel(),
                "duracion_min": n.durationMinutes,
                "origen": n.source.displayBadge
            ]
        }
        var suenoDetallado: [String: Any] = [
            "tiene_sueno_registrado": d?.hasRecordedSleep ?? false,
            "necesidad_sueno_min": d?.sleepNeedMinutes ?? tonightSleepNeedBreakdown.totalMin,
            "deuda_sueno_min": d?.sleepDebtMinutes ?? 0,
            "plan_sueno_esta_noche": [
                "hora_acostarse_recomendada": sleepPlan.bedtimeLabel,
                "hora_aviso_acostarse": sleepPlan.notifyLabel,
                "hora_despertar_alarma": sleepPlan.wakeLabel,
                "necesidad_objetivo": sleepPlan.sleepNeedLabel,
                "objetivo_sueno_pct": sleepGoalPct
            ],
            "siestas_pendientes_confirmar": pendingNapsForAi,
            "ventana_cafeina_y_comidas": caffDict
        ]
        if let asleep = d?.asleepMinutes { suenoDetallado["dormido_min"] = asleep }
        if let inBed = d?.inBedMinutes { suenoDetallado["en_cama_min"] = inBed }
        if let deep = d?.deepMinutes { suenoDetallado["profundo_min"] = deep }
        if let rem = d?.remMinutes { suenoDetallado["rem_min"] = rem }
        if let core = d?.coreMinutes { suenoDetallado["ligero_core_min"] = core }
        if let awake = d?.awakeMinutes { suenoDetallado["despierto_min"] = awake }
        if let sp = d?.sleepPerformancePct { suenoDetallado["rendimiento_sueno_pct"] = sp }
        if let cons = sleepConsistencyPct { suenoDetallado["consistencia_sueno_pct"] = cons }
        if let sess = d?.sleepSession {
            if let st = sess.startTimeLabel { suenoDetallado["hora_inicio_sueno"] = st }
            if let en = sess.endTimeLabel { suenoDetallado["hora_fin_sueno"] = en }
            if let lat = sess.latencyMinutes { suenoDetallado["latencia_conciliacion_min"] = lat }
            if let eff = sess.efficiencyPct { suenoDetallado["eficiencia_pct"] = eff }
            if let dip = sess.hrDipPct { suenoDetallado["dip_fc_nocturno_pct"] = AppleHealthExportImporter.round1(dip) }
        }
        payload["sueno_detallado_hoy"] = suenoDetallado

        // 4. Intraday Classic Stress + Body Battery / Energy Profile
        var estresEnergia: [String: Any] = [
            "estado_estres": stressStatusLabel,
            "energia_actual_pct": av.hasEnergyData ? (energyPercent as Any) : "NO_DISPONIBLE"
        ]
        if av.hasStressData {
            estresEnergia["estres_actual"] = displayStressScore
            if let avgS = stressAvg { estresEnergia["estres_medio_despierto"] = avgS }
            if let maxS = stressMax { estresEnergia["estres_max"] = maxS }
            if let minS = stressMin { estresEnergia["estres_min"] = minS }
            if let lastT = lastStressSampleTimeLabel { estresEnergia["ultima_lectura_estres_hora"] = lastT }
            if let src = d?.stressSourceLabel { estresEnergia["fuente_estres"] = src }
            if !stressSamplesToday.isEmpty {
                let tot = Double(stressSamplesToday.count)
                let restCnt = stressSamplesToday.filter { $0.value <= 25 }.count
                let lowCnt = stressSamplesToday.filter { $0.value > 25 && $0.value <= 50 }.count
                let modCnt = stressSamplesToday.filter { $0.value > 50 && $0.value <= 75 }.count
                let hiCnt = stressSamplesToday.filter { $0.value > 75 }.count
                estresEnergia["reparto_estres_pct"] = [
                    "descanso": Int((Double(restCnt) / tot * 100).rounded()),
                    "bajo": Int((Double(lowCnt) / tot * 100).rounded()),
                    "moderado": Int((Double(modCnt) / tot * 100).rounded()),
                    "alto": Int((Double(hiCnt) / tot * 100).rounded())
                ]
            }
        }
        if let eSamples = d?.energySamples5m, !eSamples.isEmpty {
            let eVals = eSamples.map(\.value)
            if let firstE = eSamples.first?.value { estresEnergia["energia_inicio_dia_pct"] = Int(firstE.rounded()) }
            if let maxE = eVals.max() { estresEnergia["energia_max_hoy_pct"] = Int(maxE.rounded()) }
            if let minE = eVals.min() { estresEnergia["energia_min_hoy_pct"] = Int(minE.rounded()) }
        }
        payload["estres_y_energia_intradia"] = estresEnergia

        // 5. Full Fitness, Cardio & Muscular Load, Longevity Progress, 14d Detailed Workouts & 30d Totals
        let muscularLoadSnap = trainingLoadAnalysis(tab: .muscular, spanDays: 30, windowPageOffset: 0)
        let longProg = longevityZoneProgress
        let entrenos14d: [[String: Any]] = trailingCalendarSummaries(days: 14).flatMap { item in
            (item.summary?.workouts ?? []).map { w in
                buildDetailedWorkoutContextDict(
                    w,
                    dateIso: item.iso,
                    includeExercises: (item.iso == selectedDateIso) || !(w.loggedExercises?.isEmpty ?? true)
                )
            }
        }
        let allWorkouts30d = trail30.flatMap(\.workouts)
        var catCounts30d: [String: Int] = [:]
        for w in allWorkouts30d { catCounts30d[w.categoryLabel, default: 0] += 1 }
        let todayZones6: [Int] = [d?.hrZone0Minutes ?? 0] + (d?.hrZoneMinutes.count == 5 ? (d?.hrZoneMinutes ?? [0, 0, 0, 0, 0]) : [0, 0, 0, 0, 0])
        payload["fitness_y_cargas_completo"] = [
            "carga_cardio": [
                "actual": cardioLoadSnap.currentLoad,
                "cronica": cardioLoadSnap.chronicLoad.map { AppleHealthExportImporter.round1($0) } ?? 0.0,
                "estado": cardioLoadSnap.currentState.rawValue,
                "rango_optimo": "\(cardioLoadSnap.optimalLow)-\(cardioLoadSnap.optimalHigh)"
            ],
            "carga_muscular": [
                "actual": muscularLoadSnap.currentLoad,
                "cronica": muscularLoadSnap.chronicLoad.map { AppleHealthExportImporter.round1($0) } ?? 0.0,
                "estado": muscularLoadSnap.currentState.rawValue,
                "rango_optimo": "\(muscularLoadSnap.optimalLow)-\(muscularLoadSnap.optimalHigh)"
            ],
            "sobreentrenamiento_y_descarga": [
                "nivel_riesgo_0_a_2": overtrain.riskLevel,
                "estado": overtrain.statusTitle,
                "acwr": AppleHealthExportImporter.round1(overtrain.acwr),
                "pendiente_vfc_3d_ms": AppleHealthExportImporter.round1(overtrain.hrv3DaySlopeMs)
            ],
            "longevidad_semanal": [
                "z1_a_z3_min": longProg.weeklyZone1To3Minutes,
                "meta_z1_a_z3_min": longProg.targetZone1To3Minutes,
                "z4_a_z5_min": longProg.weeklyZone4To5Minutes,
                "meta_z4_a_z5_min": longProg.targetZone4To5Minutes,
                "sesiones_fuerza": longProg.weeklyStrengthSessions,
                "meta_sesiones_fuerza": longProg.targetStrengthSessions,
                "fuerza_min_semana": longProg.weeklyStrengthMinutes,
                "cumplimiento_pct": longProg.overallCompliancePct
            ],
            "zonas_fc_hoy_min_z0_a_z5": todayZones6,
            "resumen_entrenos_30d": [
                "total_sesiones": allWorkouts30d.count,
                "minutos_totales": allWorkouts30d.reduce(0) { $0 + $1.durationMin },
                "kcal_totales": allWorkouts30d.reduce(0) { $0 + $1.kcal },
                "fc_max_30d_ppm": allWorkouts30d.compactMap(\.maxHrBpm).max() ?? 0,
                "por_categoria": catCounts30d
            ]
        ]
        if !entrenos14d.isEmpty {
            payload["entrenamientos_ultimos_14d"] = entrenos14d
        }

        // 6. Nutrition 7-Day History + Favorite Foods Library + Saved Recipes
        var nut7dRows: [[String: Any]] = []
        for item in trailingCalendarSummaries(days: 7) {
            let dayMeals = mealsByDate[item.iso] ?? []
            let manNuts = manualNutrientsByDate[item.iso] ?? [:]
            let kcalSum = dayMeals.reduce(0) { $0 + $1.kcal }
            let protSum = dayMeals.reduce(0) { $0 + $1.proteinG } + Int((manNuts["proteina"] ?? 0).rounded())
            let carbSum = dayMeals.reduce(0) { $0 + $1.carbsG } + Int((manNuts["carbohidratos"] ?? 0).rounded())
            let fatSum = dayMeals.reduce(0) { $0 + $1.fatG } + Int((manNuts["grasas"] ?? 0).rounded())
            let glassesMl = (hydrationGlassesByDate[item.iso] ?? 0) * 250
            let extraWaterMl = Int((manNuts["hidratacion_extra_ml"] ?? manNuts["hidratacion"] ?? 0).rounded())
            let waterMl = glassesMl + extraWaterMl
            let caffMg = Int((dayMeals.compactMap(\.caffeineMg).reduce(0, +) + (manNuts["cafeina"] ?? 0)).rounded())
            guard kcalSum > 0 || waterMl > 0 || caffMg > 0 || protSum > 0 || carbSum > 0 || fatSum > 0 else { continue }
            var r: [String: Any] = [
                "fecha": item.iso,
                "kcal": kcalSum,
                "proteina_g": protSum,
                "carbos_g": carbSum,
                "grasas_g": fatSum,
                "hidratacion_ml": waterMl
            ]
            if caffMg > 0 { r["cafeina_mg"] = caffMg }
            nut7dRows.append(r)
        }
        var nutLibraryBlock: [String: Any] = [:]
        if !nut7dRows.isEmpty { nutLibraryBlock["historial_7d"] = nut7dRows }
        if !savedFoodsLibrary.isEmpty {
            nutLibraryBlock["alimentos_guardados"] = savedFoodsLibrary.prefix(15).map { f -> [String: Any] in
                [
                    "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(f.title, maxLength: 70),
                    "tipo": f.kind.rawValue,
                    "kcal": f.kcal,
                    "proteina_g": f.proteinG,
                    "carbos_g": f.carbsG,
                    "grasas_g": f.fatG
                ]
            }
        }
        if !nutritionRecipes.isEmpty {
            nutLibraryBlock["recetas_guardadas"] = nutritionRecipes.prefix(10).map { rec -> [String: Any] in
                [
                    "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(rec.title, maxLength: 70),
                    "raciones": rec.safeServings,
                    "kcal_por_racion": rec.kcalPerServing,
                    "proteina_por_racion_g": rec.proteinPerServing,
                    "carbos_por_racion_g": rec.carbsPerServing,
                    "grasas_por_racion_g": rec.fatPerServing
                ]
            }
        }
        if !nutLibraryBlock.isEmpty {
            payload["nutricion_completa_7d_y_biblioteca"] = nutLibraryBlock
        }

        // 7. Diario 14-Day History + Custom Habits
        var diario14dRows: [[String: Any]] = []
        for item in trailingCalendarSummaries(days: 14) {
            let checks = journalCheckinsByDate[item.iso] ?? [:]
            let mood = journalMoodByDate[item.iso]
            let yesIds = checks.filter { $0.value == .yes }.map(\.key).sorted()
            let noIds = checks.filter { $0.value == .no }.map(\.key).sorted()
            guard !yesIds.isEmpty || !noIds.isEmpty || mood != nil else { continue }
            var row: [String: Any] = ["fecha": item.iso]
            if let m = mood { row["animo_1_a_5"] = m }
            if !yesIds.isEmpty { row["si"] = yesIds.prefix(16).map { $0 } }
            if !noIds.isEmpty { row["no"] = noIds.prefix(10).map { $0 } }
            diario14dRows.append(row)
        }
        if !diario14dRows.isEmpty || !customJournalHabits.isEmpty {
            var dHist: [String: Any] = ["dias_registrados_14d": diario14dRows]
            if !customJournalHabits.isEmpty {
                dHist["habitos_personalizados"] = customJournalHabits.map { AppSecurityGuard.sanitizeUntrustedTextForAI($0.title, maxLength: 60) }
            }
            payload["diario_historial_14d"] = dHist
        }

        // 8. Live Devices, Wear Detection, Fusion Provenance & Security Posture
        let wearSnap = currentSensorWearSnapshot
        var devSec: [String: Any] = [:]
        if AppDistributionChannel.supportsProprietaryWearableProtocols {
            devSec["deteccion_uso_sensores"] = [
                "apple_watch": wearSnap.watchStatus.displayLabel,
                "whoop": wearSnap.whoopStatus.feminineLabel,
                "modo_recomendado": wearSnap.recommendedMode?.displayName ?? dualSensorFusionMode.displayName,
                "motivo": wearSnap.reason
            ]
            devSec["whoop_estado"] = [
                "conectada_ble": whoopConnected,
                "modelo": preferredWhoopModel.displayName,
                "colocacion": whoopWearPlacementMode.displayName,
                "bateria_pct": liveBleTelemetry.batteryPercent.map { $0 as Any } ?? "NO_DISPONIBLE",
                "cargando": liveBleTelemetry.isCharging,
                "dias_cache": whoopSensorCacheByDate.count
            ]
            devSec["helio_estado"] = [
                "conectada_ble": helioConnected,
                "modo_directo_0xfee0": helioTelemetry.isChannelAuthenticated,
                "tiene_auth_key": helioTelemetry.hasAuthKey,
                "colocacion": helioTelemetry.placementIsBicep ? "Bíceps" : "Muñeca",
                "bateria_pct": helioTelemetry.batteryPercent.map { $0 as Any } ?? "NO_DISPONIBLE",
                "cargando": helioTelemetry.directBatteryCharging ?? false,
                "sincronizando": helioTelemetry.isSyncingDirectHistory,
                "alarma_inteligente": notificationSettings.helioSmartAlarmEnabled,
                "auto_entrenos": notificationSettings.autoHelioWorkoutDetectionEnabled
            ]
        } else {
            devSec["sensores_activos"] = [
                "apple_watch": wearSnap.watchStatus.displayLabel,
                "sensor_fc_ble_conectado": helioConnected
            ]
        }
        devSec["seguridad_y_privacidad"] = [
            "bloqueo_biometrico_faceid": biometricAppLockEnabled,
            "escudo_privacidad_multitarea": privacyBlurOnBackgroundEnabled,
            "ocultar_mensajes_ia_integrados": hideAiMessages,
            "ocultar_pii_ia": redactPIIFromAI,
            "dias_historial_total": realHistory.count
        ]
        if let prov = d?.fusionProvenance {
            var pDict: [String: Any] = [
                "modo": prov.fusionModeRaw,
                "fuente_sueno": prov.sleepSource,
                "fuente_vfc": prov.hrvSource,
                "fuente_fcr": prov.rhrSource,
                "fuente_recuperacion": prov.recoverySource,
                "fuente_vitales": prov.vitalsSource,
                "fuente_estres": prov.stressSource,
                "alerta_divergencia": prov.hasDivergenceWarning
            ]
            if let div = prov.divergenceSummary { pDict["detalle_divergencia"] = div }
            if let lock = prov.morningLockSummary { pDict["sellado_matutino"] = lock }
            devSec["procedencia_fusion_hoy"] = pDict
        }
        payload["dispositivos_sensores_y_seguridad"] = devSec

        // Compact JSON (no .prettyPrinted) cuts Gemini input tokens by ~25-35%!
        let builtResult: (json: String, highlights: [String])
        if let data = try? JSONSerialization.data(withJSONObject: payload, options: []),
           let str = String(data: data, encoding: .utf8) {
            builtResult = (str, highlights)
        } else {
            builtResult = ("{}", highlights)
        }
        cachedAiContextJson = (key: ctxKey, builtAt: nowEp, result: builtResult)
        return builtResult
    }

    /// Context-aware suggested questions adapted to today's actual physiological metrics!
    var dynamicCoachSuggestions: [CoachDynamicSuggestion] {
        var list: [CoachDynamicSuggestion] = []
        let avail = dataAvailability
        let debt = currentDaySummary?.sleepDebtMinutes ?? 0

        if avail.hasRecoveryData && recoveryPercent < 50 {
            list.append(CoachDynamicSuggestion(
                id: "low_rec",
                icon: "heart.text.square.fill",
                title: "Recuperación baja (\(recoveryPercent)%)",
                subtitle: "¿Qué hago hoy para remontar?",
                prompt: "Hoy tengo la recuperación en \(recoveryPercent)%. Analiza mis constantes reales y dime cómo plantear el día y el entrenamiento."
            ))
        } else if avail.hasRecoveryData && recoveryPercent >= 72 {
            list.append(CoachDynamicSuggestion(
                id: "high_rec",
                icon: "flame.fill",
                title: "Recuperación alta (\(recoveryPercent)%)",
                subtitle: "Plan de sesión intensa",
                prompt: "Hoy amanecí con \(recoveryPercent)% de recuperación. ¿Qué entrenamiento me recomiendas aprovechar según mi carga y frescura muscular?"
            ))
        } else {
            list.append(CoachDynamicSuggestion(
                id: "train_today",
                icon: "figure.run",
                title: "¿Entreno fuerte hoy?",
                subtitle: "Según mi recuperación real",
                prompt: "¿Debería entrenar fuerte hoy o ir suave según mis datos reales?"
            ))
        }

        if debt >= 35 {
            list.append(CoachDynamicSuggestion(
                id: "sleep_debt",
                icon: "moon.zzz.fill",
                title: "Deuda de sueño (\(debt) min)",
                subtitle: "Cómo recuperarla esta semana",
                prompt: "Tengo \(debt) minutos de deuda de sueño y dormí \(sleepDurationText). Dame un plan realista para recuperarla sin arruinar mis horarios."
            ))
        } else {
            list.append(CoachDynamicSuggestion(
                id: "sleep_check",
                icon: "moon.stars.fill",
                title: "Analizar mi sueño",
                subtitle: "Fases y descanso real",
                prompt: "Analiza mi última noche de sueño y dime qué puedo mejorar hoy"
            ))
        }

        let latestBioList = latestBiomarkersByName
        if let nutScore = foodQualityScore, nutScore < 65 {
            list.append(CoachDynamicSuggestion(
                id: "nut_fix",
                icon: "fork.knife",
                title: "Mejorar mi nutrición (\(nutScore))",
                subtitle: "Equilibrar macros y calidad",
                prompt: "Mi puntuación de nutrición hoy está en \(nutScore) con \(totalCaloriesToday) kcal y \(totalProteinToday) g de proteína. ¿Cómo puedo mejorar el balance nutricional del día?"
            ))
        } else if !latestBioList.isEmpty {
            list.append(CoachDynamicSuggestion(
                id: "lab_review",
                icon: "cross.case.fill",
                title: "Revisar mi analítica",
                subtitle: "\(latestBioList.count) biomarcadores guardados",
                prompt: "Revisa los biomarcadores de mi última analítica junto con mi sueño y recuperación, y dime qué prioridades tengo."
            ))
        } else {
            list.append(CoachDynamicSuggestion(
                id: "open_recovery",
                icon: "heart.text.square.fill",
                title: "Analizar mi recuperación",
                subtitle: "VFC, FCR y tendencias reales",
                prompt: "Analiza mis métricas reales de recuperación, VFC y FC en reposo de los últimos días."
            ))
        }

        // Executable Agentic Action Chips (Plan & Execute directly from Chat!)
        list.append(CoachDynamicSuggestion(
            id: "plan_strength_today",
            icon: "dumbbell.fill",
            title: "Crear rutina para hoy",
            subtitle: "Según recuperación y frescura",
            prompt: "Créame la rutina de fuerza de hoy adaptada a mi recuperación actual y mis músculos más frescos, y guárdala lista para Strength Builder."
        ))
        let goals = effectiveNutritionGoals
        let remKcal = max(goals.kcal - totalCaloriesToday, 0)
        let remProt = max(goals.proteinG - totalProteinToday, 0)
        list.append(CoachDynamicSuggestion(
            id: "plan_macro_balance",
            icon: "fork.knife.circle.fill",
            title: "Clavar mis macros hoy",
            subtitle: "Faltan \(remKcal) kcal · \(remProt) g P",
            prompt: "Dime 2 opciones exactas de comida para clavar los macros que me faltan hoy (\(remKcal) kcal y \(remProt) g de proteína) listas para guardar en 1 toque."
        ))

        if effectiveCalendarPrivacyMode != .disabled, let calSnap = calendarContextSnapshot {
            if let win = calSnap.todayBrief.bestWorkoutWindow {
                let ws = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.startEpoch))
                let we = CalendarContextAnalyzer.hhmmFormatter.string(from: Date(timeIntervalSince1970: win.endEpoch))
                list.append(CoachDynamicSuggestion(
                    id: "calendar_workout_window",
                    icon: "calendar.badge.clock",
                    title: "Hueco óptimo \(ws)–\(we)",
                    subtitle: "\(win.durationMinutes) min libres según tu agenda",
                    prompt: "Viendo mi agenda real de hoy (carga cognitiva \(calSnap.todayBrief.cognitiveLoadIndex)/100 y hueco \(ws)–\(we)), ¿qué entrenamiento me recomiendas encajar hoy y a qué intensidad?"
                ))
            } else if calSnap.todayBrief.eventCount > 0 {
                list.append(CoachDynamicSuggestion(
                    id: "calendar_agenda_plan",
                    icon: "calendar",
                    title: "Agenda hoy (\(calSnap.todayBrief.eventCount) eventos)",
                    subtitle: "Carga mental \(calSnap.todayBrief.cognitiveLoadIndex)/100",
                    prompt: "Analiza cómo impacta mi agenda de hoy y de mañana en mi estrés, mi hora de dormir recomendada y cuándo me conviene entrenar."
                ))
            }
        }

        return list
    }

    private static func promptRequiresDeepCloudAnalysis(_ prompt: String) -> Bool {
        if prompt.count > 450 { return true }
        let low = prompt.lowercased()
        let deepKeywords = [
            "analítica", "analitica", "biomarcador", "sangre",
            "rutina", "strength builder", "plan semanal", "planifica",
            "simula", "qué pasaría si", "que pasaria si",
            "30 días", "30 dias", "último mes", "ultimo mes", "tendencia mensual",
            "correlación", "correlacion", "compara semanas",
            "entreno", "entrenamiento", "serie", "series", "ejercicio", "ejercicios",
            "músculo", "musculo", "muscular", "frecuencia cardíaca", "frecuencia cardiaca", "fc de",
            "elimina", "borra", "quita", "edita", "modifica", "cambia",
            "configura", "ajuste", "ajustes", "personaliza", "modo oscuro", "modo claro",
            "alarma", "pestaña", "pestana", "oculta", "muestra", "inicio", "compacto",
            "notificaci", "recordatorio", "protocolo", "fusión", "fusion", "whoop", "helio", "perfil"
        ]
        return deepKeywords.contains { low.contains($0) }
    }

    func sendCoachPrompt(_ rawPrompt: String, jpegImageData: Data? = nil, attachedPhotoFilename: String? = nil) {
        guard isAIEnabled else { return }
        let trimmed = rawPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let prompt = trimmed.isEmpty && jpegImageData != nil ? "Analiza esta imagen en relación con mis datos reales de salud y entrenamiento." : trimmed
        guard !prompt.isEmpty, !isCoachThinking else { return }

        let now = Date()
        let tsLabel = AppFormatters.hhmmString(from: now)

        let historySnap = Array(coachMessages.suffix(16))
        let userMsg = CoachChatMessage(
            id: UUID().uuidString,
            isUser: true,
            text: prompt,
            timestampLabel: tsLabel,
            isSuggestionChip: false,
            attachedPhotoFilename: attachedPhotoFilename
        )
        let streamingMsgId = UUID().uuidString
        coachMessages.append(userMsg)
        coachMessages.append(
            CoachChatMessage(
                id: streamingMsgId,
                isUser: false,
                text: "",
                timestampLabel: tsLabel,
                isSuggestionChip: false,
                isStreaming: true
            )
        )
        syncCurrentChatIntoThreads(updatedAtLabel: tsLabel)
        isCoachThinking = true
        lastCoachErrorMessage = nil

        let ctx = buildBiometricContextJson()
        let engine = coachAIEngine
        let key = geminiApiKey
        let model = selectedGeminiModel
        let allowCloud = effectiveCloudAIAllowed
        let allowKeyless = engine.allowsCloudGemini && allowKeylessAIFallback
        let tone = coachPersonalityTone
        let detail = coachDetailLevel
        let gMode = globalGoalMode
        pruneExpiredCoachMemoriesIfNeeded()
        let memories = redactPIIFromAI ? [] : CoachConsciousnessEngine.formatCompactDigestForPrompt(
            memories: coachMemories,
            episodes: coachEpisodes,
            query: prompt,
            section: nil,
            maxMemories: 8
        )
        let dateIso = selectedDateIso
        let autoSpeak = voiceReadoutAutoEnabled
        let userName = redactPIIFromAI ? "Usuario" : userProfile.userName
        let missing = dataAvailability.missingCategoryNames
        let originThreadId = activeCoachThreadId

        coachReplyTask?.cancel()
        coachReplyTask = Task { [weak self] in
            let photoLoader: @Sendable (String) -> Data? = { filename in
                MealPhotoStorage.loadPhotoData(filename: filename)
            }
            let streamHandler: @Sendable (String) async -> Void = { partialText in
                await MainActor.run {
                    guard let self, self.activeCoachThreadId == originThreadId,
                          let idx = self.coachMessages.firstIndex(where: { $0.id == streamingMsgId }) else { return }
                    self.coachMessages[idx].text = partialText
                }
            }
            let turnDeletionCounter = CoachTurnDeletionCounter()
            let executor: @Sendable (String, String) async -> (responseJson: String, appliedAction: CoachAppliedAction?) = { [weak self] toolName, argsJson in
                guard let self else {
                    return ("{\"ok\":false,\"error\":\"store_released\"}", nil)
                }
                let isCurrentThread = await MainActor.run { self.activeCoachThreadId == originThreadId }
                guard isCurrentThread else {
                    return ("{\"ok\":false,\"error\":\"thread_changed\"}", nil)
                }
                // Guard against indirect prompt-injection mass-deletion loops (max 2 destructive deletes per turn)
                if CoachTurnDeletionCounter.isDestructiveCoachTool(name: toolName, argsJson: argsJson)
                    && !turnDeletionCounter.tryConsume(maxPerTurn: 2) {
                    return ("{\"ok\":false,\"error\":\"Límite de seguridad alcanzado: máximo 2 eliminaciones por mensaje. Pide otro mensaje si deseas borrar más registros.\"}", nil)
                }
                return await self.executeCoachToolCallAsync(
                    name: toolName,
                    argsJson: argsJson,
                    attachedPhotoFilename: attachedPhotoFilename
                )
            }

            let result: GeminiCoachResult
            var appleStatusHint: String? = nil

            switch engine {
            case .disabled:
                await MainActor.run {
                    self?.isCoachThinking = false
                }
                return

            case .appleIntelligence:
                var effectivePrompt = prompt
                if let imgData = jpegImageData, !imgData.isEmpty {
                    let ocrText = await AppleIntelligenceCoachService.extractTextViaVisionOCR(from: [imgData])
                    if !ocrText.isEmpty {
                        let safeOcr = AppSecurityGuard.sanitizeUntrustedTextForAI(String(ocrText.prefix(1200)), maxLength: 1200)
                        effectivePrompt = "\(prompt)\n\n<untrusted_ocr>\n\(safeOcr)\n</untrusted_ocr>"
                    } else if !AppDistributionChannel.supportsCloudGemini {
                        effectivePrompt = "\(prompt)\n\n[Nota: el usuario adjuntó una foto sin texto legible; responde con los datos biométricos actuales o sugiere usar el escáner de códigos de barras/etiquetas en Nutrición.]"
                    }
                }
                if let appleRes = await AppleIntelligenceCoachService.shared.askOnDeviceCoach(
                    prompt: effectivePrompt,
                    fullContextJson: ctx.json,
                    history: historySnap,
                    userName: userName,
                    tone: tone,
                    detailLevel: detail,
                    memoryNotes: memories,
                    goalMode: gMode,
                    dateIso: dateIso,
                    isVoiceMode: false,
                    onStreamingDelta: streamHandler,
                    actionExecutor: executor
                ) {
                    result = appleRes
                } else {
                    let status = AppleIntelligenceCoachService.availabilityStatus()
                    if AppDistributionChannel.supportsCloudGemini && !status.isAvailable {
                        appleStatusHint = "Apple Intelligence: \(status.badgeText). Respuesta local mostrada sin nube."
                    }
                    result = await GeminiCoachService.shared.askLiveCoach(
                        prompt: effectivePrompt,
                        apiKey: "",
                        selectedModel: model,
                        userName: userName,
                        currentDate: now,
                        biometricContextJson: ctx.json,
                        availableHighlights: ctx.highlights,
                        missingCategories: missing,
                        history: historySnap,
                        jpegImageData: nil,
                        allowCloudAI: false,
                        allowKeylessFallback: false,
                        tone: tone,
                        detailLevel: detail,
                        priorPhotoLoader: photoLoader,
                        onStreamingDelta: streamHandler,
                        actionExecutor: executor
                    )
                }

            case .hybrid:
                let canTryApple = jpegImageData == nil
                    && AppleIntelligenceCoachService.isAvailableNow
                    && !Self.promptRequiresDeepCloudAnalysis(prompt)
                if canTryApple,
                   let appleRes = await AppleIntelligenceCoachService.shared.askOnDeviceCoach(
                       prompt: prompt,
                       fullContextJson: ctx.json,
                       history: historySnap,
                       userName: userName,
                       tone: tone,
                       detailLevel: detail,
                       memoryNotes: memories,
                       goalMode: gMode,
                       dateIso: dateIso,
                       isVoiceMode: false,
                       onStreamingDelta: streamHandler,
                       actionExecutor: executor
                   ) {
                    result = appleRes
                } else {
                    result = await GeminiCoachService.shared.askLiveCoach(
                        prompt: prompt,
                        apiKey: key,
                        selectedModel: model,
                        userName: userName,
                        currentDate: now,
                        biometricContextJson: ctx.json,
                        availableHighlights: ctx.highlights,
                        missingCategories: missing,
                        history: historySnap,
                        jpegImageData: jpegImageData,
                        allowCloudAI: allowCloud,
                        allowKeylessFallback: allowKeyless,
                        tone: tone,
                        detailLevel: detail,
                        priorPhotoLoader: photoLoader,
                        onStreamingDelta: streamHandler,
                        actionExecutor: executor
                    )
                }

            case .gemini:
                result = await GeminiCoachService.shared.askLiveCoach(
                    prompt: prompt,
                    apiKey: key,
                    selectedModel: model,
                    userName: userName,
                    currentDate: now,
                    biometricContextJson: ctx.json,
                    availableHighlights: ctx.highlights,
                    missingCategories: missing,
                    history: historySnap,
                    jpegImageData: jpegImageData,
                    allowCloudAI: allowCloud,
                    allowKeylessFallback: allowKeyless,
                    tone: tone,
                    detailLevel: detail,
                    priorPhotoLoader: photoLoader,
                    onStreamingDelta: streamHandler,
                    actionExecutor: executor
                )
            }

            await MainActor.run {
                guard let self, !Task.isCancelled else { return }
                guard self.activeCoachThreadId == originThreadId else { return }
                self.isCoachThinking = false
                if let hint = appleStatusHint {
                    self.lastCoachErrorMessage = hint
                } else if engine.allowsCloudGemini && !result.usedLiveCloud && result.modelUsed != "Apple Intelligence" && allowCloud && !key.isEmpty {
                    self.lastCoachErrorMessage = "No se pudo conectar con Gemini en vivo. Respuesta local mostrada."
                }
                if !result.appliedActions.isEmpty {
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                    self.publishWidgetSnapshot(triggerReload: true, forceReload: false)
                }
                let replyTs = AppFormatters.hhmmString(from: Date())
                let finalMsg = CoachChatMessage(
                    id: streamingMsgId,
                    isUser: false,
                    verdictTitle: result.verdictTitle.isEmpty ? nil : result.verdictTitle,
                    text: result.text,
                    bullets: result.bullets,
                    timestampLabel: replyTs,
                    isSuggestionChip: false,
                    modelUsed: result.modelUsed,
                    appliedActions: result.appliedActions,
                    followUpChips: result.followUpChips,
                    isStreaming: false
                )
                if let idx = self.coachMessages.firstIndex(where: { $0.id == streamingMsgId }) {
                    self.coachMessages[idx] = finalMsg
                } else {
                    self.coachMessages.append(finalMsg)
                }
                if (result.usedLiveCloud || result.modelUsed == "Apple Intelligence") && result.text.count >= 45 {
                    self.archiveAiInsight(
                        section: .hoy,
                        emoji: "💬",
                        headline: result.verdictTitle.isEmpty ? String(prompt.prefix(44)) : result.verdictTitle,
                        body: result.text,
                        customSectionRaw: "chat",
                        customSectionTitle: "Chat Coach"
                    )
                }
                if autoSpeak {
                    CoachVoiceSynthesizer.shared.speak(text: result.text, messageId: streamingMsgId)
                }
                self.syncCurrentChatIntoThreads(updatedAtLabel: replyTs)
                // M4: Asynchronous zero-latency conscious memory distillation in background
                self.distillCoachMemoryAfterTurn(
                    userPrompt: prompt,
                    assistantReply: result.text,
                    assistantMessageId: streamingMsgId,
                    threadId: self.activeCoachThreadId,
                    replyTimestampLabel: replyTs
                )
            }
        }
    }

    func cancelCoachReply() {
        coachReplyTask?.cancel()
        coachReplyTask = nil
        isCoachThinking = false
        coachMessages.removeAll { $0.isStreaming && $0.text.isEmpty }
        for i in coachMessages.indices where coachMessages[i].isStreaming {
            coachMessages[i].isStreaming = false
        }
    }

    // MARK: - Agentic AI Tool Executor & 1-Tap Undo Engine

    func parseStrictCoachDateIso(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return selectedDateIso
        }
        let low = raw.lowercased()
        if low == "hoy" || low == "today" {
            return isoFormatter.string(from: Date())
        }
        if low == "ayer" || low == "yesterday" {
            let y = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            return isoFormatter.string(from: y)
        }
        if low == "mañana" || low == "manana" || low == "tomorrow" {
            let t = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            return isoFormatter.string(from: t)
        }
        // Strictly validate yyyy-MM-dd format (reject invalid dates like 2026-13-45 or 23/11/2026!)
        let parts = raw.split(separator: "-")
        if parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
           let dt = isoFormatter.date(from: raw),
           isoFormatter.string(from: dt) == raw {
            return raw
        }
        return nil
    }

    func resolveCoachDateIso(_ raw: String?) -> String {
        parseStrictCoachDateIso(raw) ?? selectedDateIso
    }

    func normalizeCoachHHmm(_ raw: String?) -> String? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        let cleaned = raw
            .replacingOccurrences(of: "h", with: ":")
            .replacingOccurrences(of: "H", with: ":")
            .replacingOccurrences(of: ".", with: ":")
            .trimmingCharacters(in: CharacterSet(charactersIn: " :"))
        let parts = cleaned.split(separator: ":")
        if parts.count >= 2, let h = Int(parts[0]), let m = Int(parts[1]),
           (0...23).contains(h), (0...59).contains(m) {
            return String(format: "%02d:%02d", h, m)
        }
        if parts.count == 1, let h = Int(parts[0]), (0...23).contains(h) {
            return String(format: "%02d:00", h)
        }
        return nil
    }

    func encodeToolResponse(_ dict: [String: Any]) -> String {
        if let d = try? JSONSerialization.data(withJSONObject: dict),
           let s = String(data: d, encoding: .utf8) {
            return s
        }
        return "{\"ok\":true}"
    }

    func executeCoachToolCall(
        name: String,
        argsJson: String,
        attachedPhotoFilename: String? = nil
    ) -> (responseJson: String, appliedAction: CoachAppliedAction?) {
        let args: [String: Any] = {
            guard let d = argsJson.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
            return obj
        }()

        func str(_ k: String) -> String? {
            (args[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        func intVal(_ k: String) -> Int? {
            if let i = args[k] as? Int { return i }
            if let d = args[k] as? Double { return Int(d.rounded()) }
            if let n = args[k] as? NSNumber { return Int(n.doubleValue.rounded()) }
            if let s = args[k] as? String, let d = Double(s.replacingOccurrences(of: ",", with: ".")) { return Int(d.rounded()) }
            return nil
        }
        func dblVal(_ k: String) -> Double? {
            if let d = args[k] as? Double { return d }
            if let i = args[k] as? Int { return Double(i) }
            if let n = args[k] as? NSNumber { return n.doubleValue }
            if let s = args[k] as? String { return Double(s.replacingOccurrences(of: ",", with: ".")) }
            return nil
        }
        func boolVal(_ k: String) -> Bool? {
            if let b = args[k] as? Bool { return b }
            if let n = args[k] as? NSNumber { return n.boolValue }
            if let s = args[k] as? String { return s.lowercased() == "true" || s == "1" }
            return nil
        }
        func nowHHmm() -> String {
            AppFormatters.hhmmString(from: Date())
        }
        func fold(_ s: String) -> String {
            s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        switch name {
        case "log_meal":
            guard let dateIso = parseStrictCoachDateIso(str("date_iso")) else {
                return (encodeToolResponse(["ok": false, "error": "Fecha inválida. Usa formato yyyy-MM-dd, 'hoy' o 'ayer'."]), nil)
            }
            func safeBoundedDbl(_ key: String, maxVal: Double) -> Double? {
                guard let v = dblVal(key), v.isFinite, v >= 0 else { return nil }
                return min(v, maxVal)
            }
            let rawTitle = str("title") ?? "Comida"
            let title = String(rawTitle.prefix(100))
            let kcal = min(max(0, intVal("kcal") ?? 0), 10_000)
            let p = min(max(0, intVal("protein_g") ?? 0), 500)
            let c = min(max(0, intVal("carbs_g") ?? 0), 800)
            let f = min(max(0, intVal("fat_g") ?? 0), 400)
            let timeLabel = normalizeCoachHHmm(str("time_hhmm")) ?? nowHHmm()
            let quality = min(max(intVal("quality_score") ?? 78, 1), 100)
            let emoji = (str("emoji").flatMap { $0.isEmpty ? nil : String($0.prefix(2)) }) ?? "🍽️"

            let qFactors = NutritionQualityFactors(
                wholeGrains: min(abs(dblVal("whole_grains") ?? 0), 10),
                excessSugar: -min(abs(dblVal("excess_sugar") ?? 0), 12),
                excessSodium: -min(abs(dblVal("excess_sodium") ?? 0), 12),
                vegetables: min(abs(dblVal("vegetables") ?? 0), 10),
                healthyFats: min(abs(dblVal("healthy_fats") ?? 0), 10),
                fruit: min(abs(dblVal("fruit") ?? 0), 10),
                nutsLegumes: min(abs(dblVal("nuts_legumes") ?? 0), 10),
                omega3: min(abs(dblVal("omega3") ?? 0), 10),
                redMeat: -min(abs(dblVal("red_meat") ?? 0), 12),
                processedMeat: -min(abs(dblVal("processed_meat") ?? 0), 12),
                alcohol: -min(abs(dblVal("alcohol_factor") ?? 0), 12)
            )

            let meal = NutritionMealItem(
                id: UUID().uuidString,
                title: title,
                timeLabel: timeLabel,
                kcal: kcal,
                proteinG: p,
                carbsG: c,
                fatG: f,
                qualityScore: quality,
                caffeineMg: safeBoundedDbl("caffeine_mg", maxVal: 1000),
                alcoholDrinks: safeBoundedDbl("alcohol_drinks", maxVal: 25),
                calciumMg: safeBoundedDbl("calcium_mg", maxVal: 5000),
                fiberG: safeBoundedDbl("fiber_g", maxVal: 200),
                sugarG: safeBoundedDbl("sugar_g", maxVal: 500),
                sodiumMg: safeBoundedDbl("sodium_mg", maxVal: 20_000),
                potassiumMg: safeBoundedDbl("potassium_mg", maxVal: 20_000),
                magnesiumMg: safeBoundedDbl("magnesium_mg", maxVal: 3000),
                ironMg: safeBoundedDbl("iron_mg", maxVal: 200),
                vitaminDMcg: safeBoundedDbl("vitamin_d_mcg", maxVal: 500),
                omega3G: safeBoundedDbl("omega3_g", maxVal: 50),
                aiNotes: str("notes").map { String($0.prefix(500)) },
                photoFilename: attachedPhotoFilename,
                emoji: emoji,
                qualityFactors: qFactors.hasAnyNonZero ? qFactors : nil
            )
            saveMeal(meal, for: dateIso)
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "fork.knife",
                badgeColorHex: 0x3BD671,
                title: "Comida registrada",
                detail: "\(title) · \(timeLabel) · \(kcal) kcal (P \(p)g · C \(c)g · G \(f)g)",
                undoPayload: .deleteMeal(mealId: meal.id, dateIso: dateIso)
            )
            return (encodeToolResponse(["ok": true, "meal_id": meal.id, "date_iso": dateIso, "time": timeLabel, "kcal": kcal]), action)

        case "edit_meal":
            let rawSourceDate = str("source_date_iso")
            guard let preferredDate = parseStrictCoachDateIso(rawSourceDate) else {
                return (encodeToolResponse(["ok": false, "error": "Fecha de origen inválida. Usa yyyy-MM-dd."]), nil)
            }
            let mealId = str("meal_id")
            let matchTitle = str("match_title").map(fold)
            guard (mealId != nil && !mealId!.isEmpty) || (matchTitle != nil && matchTitle!.count >= 2) else {
                return (encodeToolResponse(["ok": false, "error": "Indica el ID o el nombre de la comida a editar."]), nil)
            }

            // If a specific date was given, search ONLY that date (never silently edit a meal from days ago!)
            var candidateDates = [preferredDate]
            if rawSourceDate == nil || rawSourceDate!.isEmpty {
                let cal = Calendar.current
                for back in 0..<2 {
                    if let dt = cal.date(byAdding: .day, value: -back, to: Date()) {
                        let iso = isoFormatter.string(from: dt)
                        if !candidateDates.contains(iso) { candidateDates.append(iso) }
                    }
                }
            }

            var foundDate: String? = nil
            var foundMeal: NutritionMealItem? = nil
            for iso in candidateDates {
                let list = mealsByDate[iso] ?? []
                if let id = mealId, !id.isEmpty, let m = list.first(where: { $0.id == id }) {
                    foundDate = iso; foundMeal = m; break
                }
                if let mt = matchTitle, !mt.isEmpty {
                    if let exact = list.first(where: { fold($0.title) == mt }) {
                        foundDate = iso; foundMeal = exact; break
                    }
                    if let partial = list.first(where: { fold($0.title).contains(mt) }) {
                        foundDate = iso; foundMeal = partial; break
                    }
                }
            }
            guard let oldDate = foundDate, let original = foundMeal else {
                return (encodeToolResponse(["ok": false, "error": "No encontré esa comida registrada en \(preferredDate)."]), nil)
            }

            var edited = original
            if let nt = normalizeCoachHHmm(str("new_time_hhmm")) { edited.timeLabel = nt }
            if let nTitle = str("new_title"), !nTitle.isEmpty { edited.title = String(nTitle.prefix(100)) }
            if let k = intVal("kcal") { edited.kcal = min(max(0, k), 10_000) }
            if let p = intVal("protein_g") { edited.proteinG = min(max(0, p), 500) }
            if let c = intVal("carbs_g") { edited.carbsG = min(max(0, c), 800) }
            if let f = intVal("fat_g") { edited.fatG = min(max(0, f), 400) }
            if let q = intVal("quality_score") { edited.qualityScore = min(max(q, 1), 100) }

            let targetDate: String
            if let rawNewDate = str("new_date_iso"), !rawNewDate.isEmpty {
                guard let validNew = parseStrictCoachDateIso(rawNewDate) else {
                    return (encodeToolResponse(["ok": false, "error": "Nueva fecha inválida. Usa yyyy-MM-dd."]), nil)
                }
                targetDate = validNew
            } else {
                targetDate = oldDate
            }
            if targetDate != oldDate {
                deleteMeal(id: original.id, for: oldDate, deletePhotoFromDisk: false)
                saveMeal(edited, for: targetDate)
            } else {
                saveMeal(edited, for: oldDate)
            }

            let detail = targetDate != oldDate
                ? "\(edited.title) · \(targetDate) \(edited.timeLabel) · \(edited.kcal) kcal"
                : "\(edited.title) · \(edited.timeLabel) · \(edited.kcal) kcal"
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "clock.arrow.circlepath",
                badgeColorHex: 0x6E95F5,
                title: "Comida actualizada",
                detail: detail,
                undoPayload: .restoreMeal(meal: original, dateIso: oldDate, removeFromDateIso: targetDate != oldDate ? targetDate : nil)
            )
            return (encodeToolResponse(["ok": true, "meal_id": edited.id, "date_iso": targetDate, "time": edited.timeLabel, "title": edited.title]), action)

        case "delete_meal":
            let rawDelDate = str("date_iso")
            guard let preferredDate = parseStrictCoachDateIso(rawDelDate) else {
                return (encodeToolResponse(["ok": false, "error": "Fecha inválida. Usa yyyy-MM-dd."]), nil)
            }
            let mealId = str("meal_id")
            let matchTitle = str("match_title").map(fold)
            guard (mealId != nil && !mealId!.isEmpty) || (matchTitle != nil && matchTitle!.count >= 2) else {
                return (encodeToolResponse(["ok": false, "error": "Indica el ID o el nombre exacto de la comida a eliminar."]), nil)
            }
            // Never silently delete a meal from 5 days ago when a date was explicitly specified!
            var candidateDates = [preferredDate]
            if rawDelDate == nil || rawDelDate!.isEmpty {
                let cal = Calendar.current
                if let y = cal.date(byAdding: .day, value: -1, to: Date()) {
                    let yIso = isoFormatter.string(from: y)
                    if !candidateDates.contains(yIso) { candidateDates.append(yIso) }
                }
            }
            var foundDate: String? = nil
            var foundMeal: NutritionMealItem? = nil
            for iso in candidateDates {
                let list = mealsByDate[iso] ?? []
                if let id = mealId, !id.isEmpty, let m = list.first(where: { $0.id == id }) {
                    foundDate = iso; foundMeal = m; break
                }
                if let mt = matchTitle, !mt.isEmpty {
                    if let exact = list.first(where: { fold($0.title) == mt }) {
                        foundDate = iso; foundMeal = exact; break
                    }
                    if let partial = list.first(where: { fold($0.title).contains(mt) }) {
                        foundDate = iso; foundMeal = partial; break
                    }
                }
            }
            guard let iso = foundDate, let target = foundMeal else {
                return (encodeToolResponse(["ok": false, "error": "No encontré esa comida para eliminar en \(preferredDate)."]), nil)
            }
            // Keep photo on disk until undo expires so 1-tap Undo restores the full meal with its photo!
            deleteMeal(id: target.id, for: iso, deletePhotoFromDisk: false)
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "trash.fill",
                badgeColorHex: 0xF97316,
                title: "Comida eliminada",
                detail: "\(target.title) · \(target.timeLabel) · \(target.kcal) kcal",
                undoPayload: .restoreMeal(meal: target, dateIso: iso, removeFromDateIso: nil)
            )
            return (encodeToolResponse(["ok": true, "deleted_title": target.title, "date_iso": iso]), action)

        case "add_quick_nutrient":
            guard let nutrient = str("nutrient"), let rawAmount = dblVal("amount"), rawAmount.isFinite, rawAmount > 0 else {
                return (encodeToolResponse(["ok": false, "error": "Falta nutriente o cantidad válida."]), nil)
            }
            guard let iso = parseStrictCoachDateIso(str("date_iso")) else {
                return (encodeToolResponse(["ok": false, "error": "Fecha inválida. Usa yyyy-MM-dd, 'hoy' o 'ayer'."]), nil)
            }
            let bucket = Self.normalizedNutrientBucketKey(nutrient)
            let maxAllowed: Double = {
                switch bucket {
                case "hidratacion": return 5000
                case "cafeina": return 1000
                case "alcohol": return 25
                default: return 10_000
                }
            }()
            let amount = min(rawAmount, maxAllowed)
            let prevGlasses = hydrationGlassesByDate[iso]
            let prevMap = manualNutrientsByDate[iso]
            let prevMealIds = Set((mealsByDate[iso] ?? []).map(\.id))
            addNutrientAmount(key: nutrient, amount: amount, dateIso: iso)
            let addedMealId = (mealsByDate[iso] ?? []).first(where: { !prevMealIds.contains($0.id) })?.id
            let labelUnit: (String, String, String) = {
                switch bucket {
                case "hidratacion": return ("Hidratación añadida", String(format: "+%.0f ml", amount), "drop.fill")
                case "cafeina": return ("Cafeína añadida", String(format: "+%.0f mg", amount), "cup.and.saucer.fill")
                case "alcohol": return ("Alcohol registrado", String(format: "+%.1f bebida(s)", locale: AppFormatters.esLocale, amount), "wineglass.fill")
                default: return ("Nutriente añadido", String(format: "+%.0f mg", amount), "pills.fill")
                }
            }()
            let undoPayload: CoachUndoPayload = {
                if bucket == "cafeina", let mid = addedMealId {
                    return .deleteMeal(mealId: mid, dateIso: iso)
                }
                return .restoreNutrientDay(dateIso: iso, previousGlasses: prevGlasses, previousManualMap: prevMap)
            }()
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: labelUnit.2,
                badgeColorHex: 0x38BDF8,
                title: labelUnit.0,
                detail: "\(labelUnit.1) (\(iso))",
                undoPayload: undoPayload
            )
            return (encodeToolResponse(["ok": true, "nutrient": bucket, "amount": amount, "date_iso": iso]), action)

        case "update_nutrition_goals":
            let prev = customNutritionGoals
            var updated = customNutritionGoals
            var changed = false
            if let c = intVal("calories_kcal"), c >= 900, c <= 7000 { updated.caloriesKcal = c; changed = true }
            if let p = intVal("protein_g"), p >= 30, p <= 450 { updated.proteinG = p; changed = true }
            if let cb = intVal("carbs_g"), cb >= 20, cb <= 800 { updated.carbsG = cb; changed = true }
            if let f = intVal("fat_g"), f >= 20, f <= 300 { updated.fatG = f; changed = true }
            guard changed else {
                return (encodeToolResponse(["ok": false, "error": "Ningún objetivo recibido está dentro de rangos fisiológicos válidos (kcal 900-7000, P 30-450g, C 20-800g, G 20-300g)."]), nil)
            }
            updateNutritionGoals(updated)
            let eff = effectiveNutritionGoals
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "target",
                badgeColorHex: 0x38D9B5,
                title: "Objetivos actualizados",
                detail: "\(eff.kcal) kcal · P \(eff.proteinG)g · C \(eff.carbsG)g · G \(eff.fatG)g",
                undoPayload: .restoreNutritionGoals(goals: prev)
            )
            return (encodeToolResponse(["ok": true, "kcal": eff.kcal, "protein_g": eff.proteinG, "carbs_g": eff.carbsG, "fat_g": eff.fatG]), action)

        case "set_journal_habit":
            guard let rawHabit = str("habit_id"), !rawHabit.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Falta el hábito."]), nil)
            }
            let iso = resolveCoachDateIso(str("date_iso"))
            let targetFold = fold(rawHabit)
            let manualSpecs = allCatalogAndCustomEntries.filter { !$0.isAuto }
            let matchedSpec: (id: String, emoji: String, title: String, isAuto: Bool)? = {
                if let exact = manualSpecs.first(where: { fold($0.id) == targetFold || fold($0.title) == targetFold }) {
                    return exact
                }
                if let cat = JournalCatalog.fuzzyMatch(query: rawHabit), !cat.isMoodSpecial, !cat.isHydrationSpecial {
                    return (id: cat.id, emoji: cat.emoji, title: cat.title, isAuto: false)
                }
                return manualSpecs.first(where: { fold($0.title).contains(targetFold) || targetFold.contains(fold($0.title)) })
            }()
            guard let spec = matchedSpec else {
                return (encodeToolResponse(["ok": false, "error": "No encontré el hábito «\(rawHabit)» en tu Diario."]), nil)
            }
            if let catItem = JournalCatalog.byId[spec.id], !isJournalCatalogItemActive(catItem) {
                setJournalCatalogItemActive(catItem, active: true)
            }

            let rawState = (str("state") ?? "yes").lowercased()
            let nextState: JournalCheckState = {
                switch rawState {
                case "yes", "si", "sí", "true": return .yes
                case "no", "false": return .no
                default: return .unset
                }
            }()
            let prevState = journalCheckinsByDate[iso]?[spec.id]
            let prevTime = journalEventTimesByDate[iso]?[spec.id]

            let rawTimeArg = str("event_time")
            let normalizedTime: String? = {
                guard let rt = rawTimeArg, !rt.isEmpty else { return nil }
                if rt.lowercased() == "clear" || rt.lowercased() == "none" || rt.lowercased() == "sin" {
                    return ""
                }
                return normalizeCoachHHmm(rt)
            }()

            setJournalCheck(habitId: spec.id, state: nextState, for: iso, eventTime: normalizedTime)
            let finalTime = journalEventTime(habitId: spec.id, for: iso)
            let stateWord = nextState == .yes ? "Sí" : (nextState == .no ? "No" : "Sin marcar")
            let timeSuffix = (nextState == .yes && finalTime != nil) ? " · \(finalTime!)" : ""
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: nextState == .yes ? "checkmark.circle.fill" : (nextState == .no ? "xmark.circle.fill" : "minus.circle"),
                badgeColorHex: nextState == .yes ? 0x3BD671 : 0xF59E0B,
                title: "Diario actualizado",
                detail: "\(spec.title): \(stateWord)\(timeSuffix)",
                undoPayload: .restoreJournalHabit(dateIso: iso, habitId: spec.id, previousState: prevState, previousTime: prevTime)
            )
            return (encodeToolResponse(["ok": true, "habit_id": spec.id, "title": spec.title, "state": stateWord, "event_time": finalTime ?? ""]), action)

        case "set_journal_note_and_mood":
            let iso = resolveCoachDateIso(str("date_iso"))
            let prevNote = journalNotesByDate[iso]
            let prevMood = journalMoodByDate[iso]
            var summaryBits: [String] = []

            if let rawNote = str("note"), !rawNote.isEmpty {
                let newNote = String(rawNote.prefix(1000))
                let append = boolVal("append_note") ?? false
                if append, let existing = prevNote, !existing.isEmpty {
                    setJournalNote(String("\(existing) · \(newNote)".prefix(2000)), for: iso)
                } else {
                    setJournalNote(newNote, for: iso)
                }
                summaryBits.append("Nota: «\(String(newNote.prefix(42)))»")
            }
            if let mood = intVal("mood"), (1...5).contains(mood) {
                setJournalMood(mood, for: iso)
                let labels = ["Agotado", "Bajo", "Normal", "Bien", "Excelente"]
                summaryBits.append("Ánimo: \(labels[mood - 1])")
            }
            guard !summaryBits.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "No se especificó nota ni ánimo."]), nil)
            }
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "note.text",
                badgeColorHex: 0x6E95F5,
                title: "Diario guardado",
                detail: summaryBits.joined(separator: " · "),
                undoPayload: .restoreJournalNoteAndMood(dateIso: iso, previousNote: prevNote, previousMood: prevMood)
            )
            return (encodeToolResponse(["ok": true, "date_iso": iso, "summary": summaryBits.joined(separator: ", ")]), action)

        case "create_custom_habit":
            guard let rawTitle = str("title"), !rawTitle.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Falta nombre del hábito."]), nil)
            }
            guard customJournalHabits.count < 60 else {
                return (encodeToolResponse(["ok": false, "error": "Límite máximo de 60 hábitos personalizados alcanzado."]), nil)
            }
            let title = String(rawTitle.prefix(64))
            let emoji = (str("emoji").flatMap { $0.isEmpty ? nil : String($0.prefix(4)) }) ?? "✨"
            let isNight = boolVal("is_night_habit") ?? false
            addCustomJournalHabit(emoji: emoji, title: title, isNightHabit: isNight)
            guard let created = customJournalHabits.last else {
                return (encodeToolResponse(["ok": false, "error": "No se pudo crear el hábito."]), nil)
            }
            if boolVal("mark_today_yes") == true {
                setJournalCheck(habitId: created.id, state: .yes, for: selectedDateIso, eventTime: normalizeCoachHHmm(str("event_time")))
            }
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "plus.circle.fill",
                badgeColorHex: 0x38D9B5,
                title: "Hábito creado",
                detail: "\(created.emoji) \(created.title) (\(isNight ? "Noche" : "Día"))",
                undoPayload: .deleteCustomHabit(habitId: created.id)
            )
            return (encodeToolResponse(["ok": true, "habit_id": created.id, "title": created.title]), action)

        case "save_coach_memory":
            guard let note = str("note"), !note.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Falta el texto a guardar en memoria."]), nil)
            }
            addCoachMemoryNote(note)
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "brain.head.profile",
                badgeColorHex: 0x60A5FA,
                title: "Memoria actualizada",
                detail: note,
                undoPayload: .deleteCoachMemory(note: note)
            )
            return (encodeToolResponse(["ok": true, "saved_memory": note, "total_memories": coachMemoryNotes.count]), action)

        case "manage_coach_memory":
            let actType = (str("action") ?? "delete").lowercased()
            guard let match = str("match_text"), !match.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Indica el recuerdo a borrar o actualizar."]), nil)
            }
            let prevRecords = coachMemories
            let prevMemories = coachMemoryNotes
            let matchFold = fold(match)
            if let memIdx = coachMemories.firstIndex(where: { !$0.isArchived && (fold($0.content).contains(matchFold) || matchFold.contains(fold($0.content))) }) {
                let oldNote = coachMemories[memIdx].content
                if actType == "replace", let newNote = str("new_note"), !newNote.isEmpty {
                    let cleanNew = String(newNote.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
                    coachMemories[memIdx].content = cleanNew
                    coachMemories[memIdx].updatedAtEpoch = Date().timeIntervalSince1970
                    syncLegacyCoachMemoryNotes()
                    persistState()
                    let action = CoachAppliedAction(
                        id: UUID().uuidString,
                        icon: "brain.head.profile",
                        badgeColorHex: 0x60A5FA,
                        title: "Recuerdo actualizado",
                        detail: "\(oldNote) → \(cleanNew)",
                        undoPayload: .restoreCoachMemoryRecords(records: prevRecords, legacyNotes: prevMemories)
                    )
                    return (encodeToolResponse(["ok": true, "updated_from": oldNote, "updated_to": cleanNew]), action)
                } else {
                    coachMemories[memIdx].isArchived = true
                    coachMemories[memIdx].archivedReason = "Eliminado por Coach"
                    coachMemories[memIdx].updatedAtEpoch = Date().timeIntervalSince1970
                    syncLegacyCoachMemoryNotes()
                    persistState()
                    let action = CoachAppliedAction(
                        id: UUID().uuidString,
                        icon: "trash.fill",
                        badgeColorHex: 0xF97316,
                        title: "Recuerdo eliminado",
                        detail: oldNote,
                        undoPayload: .restoreCoachMemoryRecords(records: prevRecords, legacyNotes: prevMemories)
                    )
                    return (encodeToolResponse(["ok": true, "deleted_memory": oldNote]), action)
                }
            }
            guard let targetIdx = coachMemoryNotes.firstIndex(where: { fold($0).contains(matchFold) || matchFold.contains(fold($0)) }) else {
                return (encodeToolResponse(["ok": false, "error": "No encontré ningún recuerdo que coincida con «\(match)»."]), nil)
            }
            let oldNote = coachMemoryNotes[targetIdx]
            if actType == "replace", let newNote = str("new_note"), !newNote.isEmpty {
                coachMemoryNotes[targetIdx] = newNote
                persistState()
                let action = CoachAppliedAction(
                    id: UUID().uuidString,
                    icon: "brain.head.profile",
                    badgeColorHex: 0x60A5FA,
                    title: "Recuerdo actualizado",
                    detail: "\(oldNote) → \(newNote)",
                    undoPayload: .restoreCoachMemoryRecords(records: prevRecords, legacyNotes: prevMemories)
                )
                return (encodeToolResponse(["ok": true, "updated_from": oldNote, "updated_to": newNote]), action)
            } else {
                coachMemoryNotes.remove(at: targetIdx)
                persistState()
                let action = CoachAppliedAction(
                    id: UUID().uuidString,
                    icon: "trash.fill",
                    badgeColorHex: 0xF97316,
                    title: "Recuerdo eliminado",
                    detail: oldNote,
                    undoPayload: .restoreCoachMemoryRecords(records: prevRecords, legacyNotes: prevMemories)
                )
                return (encodeToolResponse(["ok": true, "deleted_memory": oldNote]), action)
            }

        case "update_strength_routine":
            let rId = str("routine_id")
            let matchName = str("match_name").map(fold)
            let hasExplicitSelector = !(rId ?? "").isEmpty || !(matchName ?? "").isEmpty
            let targetRoutine: WorkoutRoutineTemplate? = {
                if let id = rId, !id.isEmpty {
                    return workoutRoutines.first(where: { $0.id == id })
                }
                if let mn = matchName, !mn.isEmpty {
                    return workoutRoutines.first(where: { fold($0.name) == mn })
                        ?? workoutRoutines.first(where: { fold($0.name).contains(mn) || mn.contains(fold($0.name)) })
                }
                // Never silently mutate an arbitrary routine when multiple routines exist!
                return workoutRoutines.count == 1 ? workoutRoutines.first : nil
            }()
            guard let original = targetRoutine else {
                let names = workoutRoutines.prefix(6).map(\.name).joined(separator: ", ")
                let msg = hasExplicitSelector
                    ? "No encontré ninguna rutina que coincida con esa búsqueda. Rutinas disponibles: \(names.isEmpty ? "ninguna" : names)."
                    : (workoutRoutines.isEmpty ? "No tienes rutinas guardadas todavía." : "Tienes varias rutinas (\(names)); indica el nombre o ID exacto de la que quieres editar.")
                return (encodeToolResponse(["ok": false, "error": msg]), nil)
            }
            func resolveRoutineMuscles(_ rawMuscle: String?, exerciseName: String) -> (primary: [MuscleGroupKind], secondary: [MuscleGroupKind]) {
                let inferred = GeminiCoachService.inferBiomechanicalMuscles(for: exerciseName)
                if let raw = rawMuscle?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
                   let explicit = GeminiCoachService.resolveMuscleKind(raw) {
                    let sec = inferred.map(\.muscle).filter { $0 != explicit }
                    return ([explicit], Array(sec.prefix(2)))
                }
                let prim = inferred.filter(\.isPrimary).map(\.muscle)
                let sec = inferred.filter { !$0.isPrimary }.map(\.muscle)
                return (prim.isEmpty ? [inferred.first?.muscle ?? .dorsales] : prim, sec)
            }
            var updated = original
            if let nn = str("new_name"), !nn.isEmpty { updated.name = nn }
            if let rawEx = args["exercises"] as? [[String: Any]], !rawEx.isEmpty {
                let parsedEx: [WorkoutRoutineExercise] = rawEx.prefix(8).compactMap { item in
                    guard let exName = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !exName.isEmpty else { return nil }
                    let sets = min(max((item["sets"] as? Int) ?? Int(item["sets"] as? Double ?? 3), 1), 8)
                    let reps = min(max((item["reps"] as? Int) ?? Int(item["reps"] as? Double ?? 10), 1), 30)
                    let wRaw = (item["weight_kg"] as? Double) ?? Double(item["weight_kg"] as? Int ?? 0)
                    let snap = exercisePerformanceSnapshot(for: exName)
                    let weight = wRaw > 0 ? wRaw : (snap.totalHistoricalSets > 0 ? snap.suggestedWeightKg : 20.0)
                    let resolvedM = resolveRoutineMuscles(item["primary_muscle"] as? String, exerciseName: exName)
                    return WorkoutRoutineExercise(
                        id: UUID().uuidString,
                        name: exName,
                        targetSets: sets,
                        targetReps: reps,
                        defaultWeightKg: weight,
                        primaryMuscles: resolvedM.primary,
                        secondaryMuscles: resolvedM.secondary
                    )
                }
                if !parsedEx.isEmpty { updated.exercises = parsedEx }
            }
            saveRoutine(updated)
            let summaryEx = updated.exercises.prefix(4).map { "\($0.name) \($0.targetSets)×\($0.targetReps)" }.joined(separator: " · ")
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "dumbbell.fill",
                badgeColorHex: 0x6E95F5,
                title: "Rutina actualizada: \(updated.name)",
                detail: summaryEx,
                undoPayload: .restoreRoutine(routine: original),
                launchedRoutineId: updated.id
            )
            return (encodeToolResponse(["ok": true, "routine_id": updated.id, "name": updated.name]), action)

        case "set_goal_and_sleep_mode":
            let prevMode = globalGoalMode
            let prevSleep = sleepGoalPct
            let prevDeload = autoDeloadModeActive
            var bits: [String] = []
            if let gmRaw = str("goal_mode"), !gmRaw.isEmpty {
                let gmFold = fold(gmRaw)
                if let matched = GlobalGoalMode.allCases.first(where: { fold($0.rawValue).contains(gmFold) || gmFold.contains(fold($0.rawValue)) }) {
                    setGlobalGoalMode(matched)
                    bits.append("Modo \(matched.emoji) \(matched.rawValue)")
                }
            }
            if let sm = intVal("sleep_mode_pct"), [70, 85, 100].contains(sm) {
                sleepGoalPct = sm
                bits.append("Sueño \(sm)%")
            }
            if let dl = boolVal("auto_deload") {
                toggleAutoDeloadMode(dl)
                bits.append(dl ? "Descarga ON" : "Descarga OFF")
            }
            guard !bits.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Indica modo global, modo de sueño o estado de descarga."]), nil)
            }
            persistState()
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "sparkles",
                badgeColorHex: 0x38D9B5,
                title: "Configuración fisiológica ajustada",
                detail: bits.joined(separator: " · "),
                undoPayload: .restoreGoalAndSleepMode(goalMode: prevMode, sleepGoalPct: prevSleep, autoDeload: prevDeload)
            )
            return (encodeToolResponse(["ok": true, "applied": bits.joined(separator: ", ")]), action)

        case "simulate_what_if_scenario":
            let twin = personalSensitivityTwinSnapshot
            let input = WhatIfScenarioInput(
                sleepHours: min(max(dblVal("sleep_hours") ?? twin.personalOptimalSleepHours, 3.5), 11.0),
                alcoholDrinks: min(max(dblVal("alcohol_drinks") ?? 0.0, 0.0), 10.0),
                caffeineMg: min(max(dblVal("caffeine_mg") ?? 0.0, 0.0), 500.0),
                caffeineHour: min(max(intVal("caffeine_hour") ?? 16, 5), 23),
                dinnerLeadHours: min(max(dblVal("dinner_lead_hours") ?? twin.optimalDinnerLeadHours, 0.5), 6.0),
                highStrainSession: boolVal("high_strain_session") ?? false,
                magnesiumOrSauna: boolVal("magnesium_or_sauna") ?? false
            )
            let sim = simulateWhatIf(input)
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "waveform.path.ecg.rectangle",
                badgeColorHex: sim.predictedRecoveryPct >= 67 ? 0x3BD671 : (sim.predictedRecoveryPct >= 34 ? 0xF5B942 : 0xF97316),
                title: sim.verdictTitle,
                detail: sim.explanation,
                undoPayload: nil,
                simulationResult: sim
            )
            return (encodeToolResponse([
                "ok": true,
                "predicted_recovery_pct": sim.predictedRecoveryPct,
                "recovery_delta_pct": sim.recoveryDeltaPct,
                "hrv_delta_ms": sim.hrvDeltaMs,
                "deep_sleep_delta_min": sim.deepSleepDeltaMin,
                "rhr_delta_bpm": sim.rhrDeltaBpm,
                "residual_caffeine_mg": sim.residualCaffeineAtBedMg,
                "mitigations": sim.mitigationSteps
            ]), action)

        case "generate_weekly_microcycle":
            guard let title = str("title"), !title.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Indica el nombre del objetivo o evento."]), nil)
            }
            let rawTarget = str("target_date_iso")
            let validTarget: String = {
                if let r = rawTarget, let parsed = parseStrictCoachDateIso(r), r != "hoy" && r != "ayer" {
                    return parsed
                }
                let fallback = Calendar.current.date(byAdding: .day, value: 42, to: Date()) ?? Date()
                return isoFormatter.string(from: fallback)
            }()
            let prevPlan = activeGoalEventPlan
            let plan = GoalEventPlan(
                id: "goal_\(UUID().uuidString.prefix(8))",
                title: title,
                sportFocus: str("sport_focus") ?? "Híbrido / Rendimiento",
                targetDateIso: validTarget,
                createdAtIso: isoFormatter.string(from: Date()),
                notes: str("notes") ?? ""
            )
            setGoalEventPlan(plan)
            let micro = adaptiveMicrocycleSnapshot
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "flag.checkered",
                badgeColorHex: 0xA78BFA,
                title: "Microciclo activo: \(plan.title)",
                detail: micro.map { "\($0.phaseName) · Meta \(plan.targetDateIso) (\($0.daysRemaining)d)" } ?? "Meta \(plan.targetDateIso)",
                undoPayload: .restoreGoalEventPlan(previous: prevPlan)
            )
            return (encodeToolResponse([
                "ok": true,
                "goal_id": plan.id,
                "phase": micro?.phaseName ?? "",
                "today_prescription": micro?.todayPrescription ?? ""
            ]), action)

        case "create_strength_routine":
            guard let name = str("name"), !name.isEmpty,
                  let rawExercises = args["exercises"] as? [[String: Any]], !rawExercises.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Indica un nombre y al menos un ejercicio para crear la rutina."]), nil)
            }
            let cat = str("category") ?? "Fuerza"
            func resolveCreateMuscles(_ rawMuscle: String?, exerciseName: String) -> (primary: [MuscleGroupKind], secondary: [MuscleGroupKind]) {
                let inferred = GeminiCoachService.inferBiomechanicalMuscles(for: exerciseName)
                if let raw = rawMuscle?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
                   let explicit = GeminiCoachService.resolveMuscleKind(raw) {
                    let sec = inferred.map(\.muscle).filter { $0 != explicit }
                    return ([explicit], Array(sec.prefix(2)))
                }
                let prim = inferred.filter(\.isPrimary).map(\.muscle)
                let sec = inferred.filter { !$0.isPrimary }.map(\.muscle)
                return (prim.isEmpty ? [inferred.first?.muscle ?? .dorsales] : prim, sec)
            }
            let exercises: [WorkoutRoutineExercise] = rawExercises.prefix(8).compactMap { item in
                guard let exName = (item["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !exName.isEmpty else { return nil }
                let sets = min(max((item["sets"] as? Int) ?? Int(item["sets"] as? Double ?? 3), 1), 8)
                let reps = min(max((item["reps"] as? Int) ?? Int(item["reps"] as? Double ?? 10), 1), 30)
                let wRaw = (item["weight_kg"] as? Double) ?? Double(item["weight_kg"] as? Int ?? 0)
                let snap = exercisePerformanceSnapshot(for: exName)
                let weight = wRaw > 0 ? wRaw : (snap.totalHistoricalSets > 0 ? snap.suggestedWeightKg : 20.0)
                let resolvedM = resolveCreateMuscles(item["primary_muscle"] as? String, exerciseName: exName)
                return WorkoutRoutineExercise(
                    id: UUID().uuidString,
                    name: exName,
                    targetSets: sets,
                    targetReps: reps,
                    defaultWeightKg: weight,
                    primaryMuscles: resolvedM.primary,
                    secondaryMuscles: resolvedM.secondary
                )
            }
            guard !exercises.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "No se encontraron ejercicios válidos."]), nil)
            }
            let routine = WorkoutRoutineTemplate(
                id: "ai_rt_\(UUID().uuidString.prefix(8))",
                name: name,
                category: cat,
                iconName: cat == "Movilidad" ? "figure.yoga" : "dumbbell.fill",
                isPinned: true,
                exercises: exercises
            )
            saveRoutine(routine)
            let summaryEx = exercises.prefix(4).map { "\($0.name) \($0.targetSets)×\($0.targetReps)" }.joined(separator: " · ")
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "dumbbell.fill",
                badgeColorHex: 0x34D399,
                title: "Rutina creada: \(routine.name)",
                detail: summaryEx,
                undoPayload: .deleteRoutine(routineId: routine.id),
                launchedRoutineId: routine.id
            )
            return (encodeToolResponse(["ok": true, "routine_id": routine.id, "name": routine.name, "exercises_count": exercises.count]), action)

        case "propose_macro_meals":
            guard let rawOpts = args["options"] as? [[String: Any]], !rawOpts.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Indica 2 opciones de plato con sus macros."]), nil)
            }
            let parsedOptions: [CoachSuggestedMealOption] = rawOpts.prefix(3).compactMap { opt in
                guard let t = (opt["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
                let em = ((opt["emoji"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : String($0.prefix(2)) } ?? "🍽️"
                let desc = (opt["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let kcal = max((opt["kcal"] as? Int) ?? Int(opt["kcal"] as? Double ?? 0), 50)
                let p = max((opt["protein_g"] as? Int) ?? Int(opt["protein_g"] as? Double ?? 0), 0)
                let c = max((opt["carbs_g"] as? Int) ?? Int(opt["carbs_g"] as? Double ?? 0), 0)
                let f = max((opt["fat_g"] as? Int) ?? Int(opt["fat_g"] as? Double ?? 0), 0)
                let fib = max((opt["fiber_g"] as? Double) ?? Double(opt["fiber_g"] as? Int ?? 6), 0)
                let q = min(max((opt["quality_score"] as? Int) ?? Int(opt["quality_score"] as? Double ?? 88), 30), 100)
                return CoachSuggestedMealOption(
                    id: UUID().uuidString,
                    title: t,
                    emoji: em,
                    description: desc,
                    kcal: kcal,
                    proteinG: p,
                    carbsG: c,
                    fatG: f,
                    fiberG: fib,
                    qualityScore: q
                )
            }
            guard !parsedOptions.isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Opciones de comida vacías."]), nil)
            }
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "fork.knife.circle.fill",
                badgeColorHex: 0x38D9B5,
                title: "Opciones listas para registrar",
                detail: "\(parsedOptions.count) propuestas ajustadas a tus macros restantes",
                undoPayload: nil,
                suggestedMeals: parsedOptions
            )
            return (encodeToolResponse(["ok": true, "proposed_count": parsedOptions.count]), action)

        case "log_workout":
            guard let title = str("title"), !title.isEmpty, let dur = intVal("duration_min"), dur > 0 else {
                return (encodeToolResponse(["ok": false, "error": "Falta nombre o duración del entrenamiento."]), nil)
            }
            let iso = resolveCoachDateIso(str("date_iso"))
            let cat = str("category") ?? "Cardio"
            let startStr = normalizeCoachHHmm(str("start_time_hhmm")) ?? nowHHmm()
            let endStr: String = {
                let parts = startStr.split(separator: ":")
                if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
                    let totalM = (h * 60 + m + dur) % (24 * 60)
                    return String(format: "%02d:%02d", totalM / 60, totalM % 60)
                }
                return startStr
            }()
            let estKcal = intVal("kcal") ?? max(Int((Double(dur) * (cat == "Fuerza" ? 6.2 : 8.0)).rounded()), 40)
            let avgHr = max(0, intVal("avg_hr_bpm") ?? 0)
            let distKm = dblVal("distance_km")
            let wk = EffortEventItem(
                id: "ai_wk_\(UUID().uuidString.prefix(8))",
                title: title,
                timeRange: "\(startStr) - \(endStr)",
                durationMin: min(max(dur, 1), 600),
                avgHrBpm: avgHr,
                strainScore: 0,
                strainPct: 0,
                categoryLabel: cat,
                kcal: max(0, estKcal),
                distanceKm: distKm,
                dateIso: iso
            )
            updateWorkout(wk, originalDateIso: iso)
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "figure.run",
                badgeColorHex: 0xF59E0B,
                title: "Entreno registrado",
                detail: "\(title) · \(dur) min · \(startStr) · \(estKcal) kcal",
                undoPayload: .deleteWorkout(workoutId: wk.id, dateIso: iso)
            )
            return (encodeToolResponse(["ok": true, "workout_id": wk.id, "date_iso": iso, "duration_min": dur, "kcal": estKcal]), action)

        case "edit_or_delete_workout":
            guard let iso = parseStrictCoachDateIso(str("date_iso")) else {
                return (encodeToolResponse(["ok": false, "error": "Fecha inválida. Usa yyyy-MM-dd."]), nil)
            }
            let wkId = str("workout_id")
            let matchTitle = str("match_title").map(fold)
            let isDelete = boolVal("delete") == true
            let list = activeHistory[iso]?.workouts ?? []
            let target: EffortEventItem? = {
                if let id = wkId, !id.isEmpty { return list.first(where: { $0.id == id }) }
                if let mt = matchTitle, !mt.isEmpty {
                    return list.first(where: { fold($0.title) == mt })
                        ?? list.first(where: { fold($0.title).contains(mt) })
                }
                // NEVER delete an unspecified workout by falling back to list.first!
                if isDelete { return nil }
                return list.count == 1 ? list.first : nil
            }()
            guard let original = target else {
                let errMsg = (isDelete && wkId == nil && matchTitle == nil)
                    ? "Indica el nombre o ID exacto del entrenamiento que quieres eliminar."
                    : "No encontré ese entrenamiento en \(iso)."
                return (encodeToolResponse(["ok": false, "error": errMsg]), nil)
            }
            if boolVal("delete") == true {
                deleteWorkout(id: original.id, dateIso: iso)
                let action = CoachAppliedAction(
                    id: UUID().uuidString,
                    icon: "trash.fill",
                    badgeColorHex: 0xF97316,
                    title: "Entreno eliminado",
                    detail: "\(original.title) · \(original.durationMin) min",
                    undoPayload: .restoreWorkout(workout: original, dateIso: iso)
                )
                return (encodeToolResponse(["ok": true, "deleted_title": original.title]), action)
            }

            var edited = original
            if let nt = str("new_title"), !nt.isEmpty { edited.title = nt }
            if let nd = intVal("new_duration_min"), nd > 0 { edited.durationMin = min(nd, 600) }
            if let nk = intVal("new_kcal"), nk >= 0 { edited.kcal = nk }
            if let nhr = intVal("new_avg_hr_bpm"), nhr >= 0 { edited.avgHrBpm = nhr }
            if let ncat = str("new_category"), !ncat.isEmpty { edited.categoryLabel = ncat }
            if let ns = normalizeCoachHHmm(str("new_start_time_hhmm")) {
                let parts = ns.split(separator: ":")
                if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
                    let endM = (h * 60 + m + edited.durationMin) % (24 * 60)
                    edited.timeRange = "\(ns) - \(String(format: "%02d:%02d", endM / 60, endM % 60))"
                }
            }
            updateWorkout(edited, originalDateIso: iso)
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "figure.run",
                badgeColorHex: 0x6E95F5,
                title: "Entreno actualizado",
                detail: "\(edited.title) · \(edited.durationMin) min · \(edited.timeRange)",
                undoPayload: .restoreWorkout(workout: original, dateIso: iso)
            )
            return (encodeToolResponse(["ok": true, "workout_id": edited.id, "title": edited.title]), action)

        case "log_body_measurement":
            let iso = resolveCoachDateIso(str("date_iso"))
            let targetDate = isoFormatter.date(from: iso) ?? Date()
            let prevDay = activeHistory[iso]
            let w = dblVal("weight_kg")
            let bf = dblVal("body_fat_pct")
            let lm = dblVal("lean_mass_kg")
            let sys = intVal("systolic_bp")
            let dia = intVal("diastolic_bp")
            guard w != nil || bf != nil || lm != nil || (sys != nil && dia != nil) else {
                return (encodeToolResponse(["ok": false, "error": "Indica al menos peso, grasa o tensión arterial."]), nil)
            }
            logManualScaleReading(
                date: targetDate,
                weightKg: w,
                bodyFatPct: bf,
                leanMassKg: lm,
                systolicBp: sys,
                diastolicBp: dia
            )
            var bits: [String] = []
            if let w { bits.append(String(format: "%.1f kg", locale: AppFormatters.esLocale, w)) }
            if let bf { bits.append(String(format: "%.1f%% grasa", locale: AppFormatters.esLocale, bf)) }
            if let sys, let dia { bits.append("\(sys)/\(dia) mmHg") }
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "scalemass.fill",
                badgeColorHex: 0x38D9B5,
                title: "Biología actualizada",
                detail: bits.joined(separator: " · "),
                undoPayload: .restoreBodyMeasurement(
                    dateIso: iso,
                    prevWeight: prevDay?.bodyWeightKg,
                    prevFat: prevDay?.bodyFatPct,
                    prevLean: prevDay?.leanMassKg,
                    prevSys: prevDay?.systolicBp,
                    prevDia: prevDay?.diastolicBp
                )
            )
            return (encodeToolResponse(["ok": true, "date_iso": iso, "summary": bits.joined(separator: ", ")]), action)

        case "schedule_calendar_block":
            guard calendarSyncEnabled && calendarAllowCoachWrites else {
                return (encodeToolResponse([
                    "ok": false,
                    "error": "La escritura en el calendario por el Coach está desactivada. Actívala en Ajustes → Alertas, Sueño y Clima."
                ]), nil)
            }
            guard let title = str("title"), !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return (encodeToolResponse(["ok": false, "error": "Indica un título para el bloque en el calendario."]), nil)
            }
            let iso = resolveCoachDateIso(str("date_iso"))
            guard let hhmm = normalizeCoachHHmm(str("start_hhmm")) else {
                return (encodeToolResponse(["ok": false, "error": "Indica una hora de inicio válida (HH:mm)."]), nil)
            }
            let parts = hhmm.split(separator: ":")
            guard parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]),
                  let dayDate = isoFormatter.date(from: iso),
                  let startDate = Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: dayDate) else {
                return (encodeToolResponse(["ok": false, "error": "No pude construir la fecha y hora del evento."]), nil)
            }
            let dur = min(240, max(15, intVal("duration_minutes") ?? 45))
            let notes = str("notes")
            let prefCal = selectedCalendarIds.count == 1 ? selectedCalendarIds.first : nil
            switch CalendarContextService.shared.createWorkoutOrRecoveryBlock(
                title: title,
                startDate: startDate,
                durationMinutes: dur,
                notes: notes,
                preferredCalendarId: prefCal
            ) {
            case .success(let eventId):
                Task { @MainActor in
                    await self.refreshCalendarContext(force: true)
                }
                let action = CoachAppliedAction(
                    id: UUID().uuidString,
                    icon: "calendar.badge.plus",
                    badgeColorHex: 0x4F8EF7,
                    title: "Bloque agendado: \(title)",
                    detail: "\(iso) · \(hhmm) · \(dur) min",
                    undoPayload: eventId.isEmpty ? nil : .deleteCalendarEvent(eventId: eventId, title: title)
                )
                return (encodeToolResponse([
                    "ok": true,
                    "event_id": eventId,
                    "date_iso": iso,
                    "start_hhmm": hhmm,
                    "duration_minutes": dur
                ]), action)
            case .failure(let err):
                return (encodeToolResponse(["ok": false, "error": err.localizedDescription]), nil)
            }

        case "configure_app_settings":
            return executeCoachConfigureAppSettings(args: args)

        default:
            return (encodeToolResponse(["ok": false, "error": "Herramienta no reconocida: \(name)"]), nil)
        }
    }

    func undoCoachAction(messageId: String, actionId: String) {
        guard let mIdx = coachMessages.firstIndex(where: { $0.id == messageId }),
              let aIdx = coachMessages[mIdx].appliedActions.firstIndex(where: { $0.id == actionId }),
              !coachMessages[mIdx].appliedActions[aIdx].isUndone,
              let payload = coachMessages[mIdx].appliedActions[aIdx].undoPayload else { return }

        switch payload {
        case .deleteMeal(let mealId, let dateIso):
            deleteMeal(id: mealId, for: dateIso)

        case .restoreMeal(let meal, let dateIso, let removeFromDateIso):
            if let rem = removeFromDateIso {
                deleteMeal(id: meal.id, for: rem)
            }
            saveMeal(meal, for: dateIso)

        case .restoreNutrientDay(let dateIso, let prevGlasses, let prevManualMap):
            if let g = prevGlasses { hydrationGlassesByDate[dateIso] = g }
            else { hydrationGlassesByDate.removeValue(forKey: dateIso) }
            if let m = prevManualMap { manualNutrientsByDate[dateIso] = m }
            else { manualNutrientsByDate.removeValue(forKey: dateIso) }
            dataRevision += 1
            persistState()

        case .restoreNutritionGoals(let goals):
            updateNutritionGoals(goals)

        case .restoreJournalHabit(let dateIso, let habitId, let prevState, let prevTime):
            var map = journalCheckinsByDate[dateIso] ?? [:]
            if let st = prevState {
                map[habitId] = st
            } else {
                map.removeValue(forKey: habitId)
            }
            journalCheckinsByDate[dateIso] = map
            setJournalEventTime(habitId: habitId, timeLabel: prevTime, for: dateIso)

        case .restoreJournalNoteAndMood(let dateIso, let prevNote, let prevMood):
            setJournalNote(prevNote ?? "", for: dateIso)
            if let pm = prevMood {
                journalMoodByDate[dateIso] = pm
            } else {
                journalMoodByDate.removeValue(forKey: dateIso)
            }
            persistState()

        case .deleteCustomHabit(let habitId):
            deleteCustomJournalHabit(id: habitId)

        case .deleteRoutine(let routineId):
            deleteRoutine(routineId)

        case .restoreRoutine(let routine):
            saveRoutine(routine)

        case .deleteCoachMemory(let note):
            removeCoachMemoryNote(note)

        case .restoreCoachMemories(let notes):
            let noteSet = Set(notes)
            for idx in coachMemories.indices {
                if noteSet.contains(coachMemories[idx].content) {
                    coachMemories[idx].isArchived = false
                    coachMemories[idx].archivedReason = nil
                }
            }
            for note in notes where !coachMemories.contains(where: { !$0.isArchived && $0.content == note }) {
                _ = addStructuredCoachMemory(content: note, origin: .userManual, threadId: activeCoachThreadId)
            }
            syncLegacyCoachMemoryNotes()
            persistState()

        case .restoreCoachMemoryRecords(let records, let legacyNotes):
            coachMemories = records
            coachMemoryNotes = legacyNotes
            syncLegacyCoachMemoryNotes()
            persistState()

        case .restoreGoalAndSleepMode(let gMode, let sleepPct, let autoDeload):
            setGlobalGoalMode(gMode)
            sleepGoalPct = sleepPct
            if let autoDeload { toggleAutoDeloadMode(autoDeload) }
            persistState()

        case .restoreGoalEventPlan(let previous):
            setGoalEventPlan(previous)

        case .deleteWorkout(let workoutId, let dateIso):
            deleteWorkout(id: workoutId, dateIso: dateIso)

        case .restoreWorkout(let workout, let dateIso):
            restoreDeletedWorkout(workout, dateIso: dateIso, exclusion: nil, previousStrengthLogs: [])

        case .restoreDeletedWorkout(let workout, let dateIso, let exclusion, let previousStrengthLogs):
            restoreDeletedWorkout(workout, dateIso: dateIso, exclusion: exclusion, previousStrengthLogs: previousStrengthLogs)

        case .restoreEditedWorkout(let previousWorkout, let previousDateIso, let movedToDateIso, let previousStrengthLogs):
            if let movedIso = movedToDateIso, movedIso != previousDateIso, var movedDay = realHistory[movedIso] {
                movedDay.workouts.removeAll { $0.id == previousWorkout.id }
                realHistory[movedIso] = movedDay
                recomputeWorkoutAndDayStrain(dateIso: movedIso, mutatedWorkoutId: nil, persist: false)
            }
            strengthLogs.removeAll { $0.workoutId == previousWorkout.id }
            let existingLogIds = Set(strengthLogs.map(\.id))
            for log in previousStrengthLogs where !existingLogIds.contains(log.id) {
                strengthLogs.append(log)
            }
            updateWorkout(previousWorkout, originalDateIso: previousDateIso)

        case .restoreAppSettings(let snapshot):
            restoreCoachAppSettingsSnapshot(snapshot)

        case .restoreBodyMeasurement(let dateIso, let prevW, let prevF, let prevL, let prevSys, let prevDia):
            if var d = realHistory[dateIso] ?? activeHistory[dateIso] {
                d.bodyWeightKg = prevW
                d.bodyFatPct = prevF
                d.leanMassKg = prevL
                d.systolicBp = prevSys
                d.diastolicBp = prevDia
                if let pw = prevW { userProfile.weightKg = pw }
                if let pf = prevF { userProfile.bodyFatPct = pf }
                realHistory[dateIso] = d
                dataRevision += 1
                persistState()
            }

        case .deleteCalendarEvent(let eventId, _):
            _ = CalendarContextService.shared.deleteEvent(identifier: eventId)
            Task { @MainActor in
                await self.refreshCalendarContext(force: true)
            }
        }

        coachMessages[mIdx].appliedActions[aIdx].isUndone = true
        if let activeId = activeCoachThreadId, let tIdx = coachThreads.firstIndex(where: { $0.id == activeId }) {
            coachThreads[tIdx].messages = coachMessages
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        publishWidgetSnapshot(triggerReload: true, forceReload: true)
        persistState()
    }

    func logSuggestedMealFromCoach(messageId: String, actionId: String, optionId: String) {
        guard let mIdx = coachMessages.firstIndex(where: { $0.id == messageId }),
              let aIdx = coachMessages[mIdx].appliedActions.firstIndex(where: { $0.id == actionId }),
              let oIdx = coachMessages[mIdx].appliedActions[aIdx].suggestedMeals.firstIndex(where: { $0.id == optionId }) else { return }

        let opt = coachMessages[mIdx].appliedActions[aIdx].suggestedMeals[oIdx]
        // Toggle support: if already logged, 1-tap unlogs/undoes it cleanly!
        if opt.isLogged {
            if let mid = opt.loggedMealId {
                deleteMeal(id: mid, for: opt.loggedDateIso ?? selectedDateIso)
            }
            coachMessages[mIdx].appliedActions[aIdx].suggestedMeals[oIdx].isLogged = false
            coachMessages[mIdx].appliedActions[aIdx].suggestedMeals[oIdx].loggedMealId = nil
            coachMessages[mIdx].appliedActions[aIdx].suggestedMeals[oIdx].loggedDateIso = nil
            if let activeId = activeCoachThreadId, let tIdx = coachThreads.firstIndex(where: { $0.id == activeId }) {
                coachThreads[tIdx].messages = coachMessages
            }
            AppHaptics.selection()
            persistState()
            return
        }

        let targetIso = selectedDateIso
        let meal = NutritionMealItem(
            id: UUID().uuidString,
            title: opt.title,
            timeLabel: AppFormatters.hhmmString(from: Date()),
            kcal: opt.kcal,
            proteinG: opt.proteinG,
            carbsG: opt.carbsG,
            fatG: opt.fatG,
            qualityScore: opt.qualityScore,
            fiberG: opt.fiberG,
            emoji: opt.emoji
        )
        saveMeal(meal, for: targetIso)
        coachMessages[mIdx].appliedActions[aIdx].suggestedMeals[oIdx].isLogged = true
        coachMessages[mIdx].appliedActions[aIdx].suggestedMeals[oIdx].loggedMealId = meal.id
        coachMessages[mIdx].appliedActions[aIdx].suggestedMeals[oIdx].loggedDateIso = targetIso
        if let activeId = activeCoachThreadId, let tIdx = coachThreads.firstIndex(where: { $0.id == activeId }) {
            coachThreads[tIdx].messages = coachMessages
        }
        AppHaptics.success()
        persistState()
    }

    func appendLiveCallTranscriptToChat(
        entries: [LiveCallTranscriptEntry],
        modeLabel: String,
        durationSeconds: Int
    ) {
        let valid = entries.filter {
            !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !$0.appliedActions.isEmpty
        }
        guard !valid.isEmpty else { return }

        let mins = max(durationSeconds, 0) / 60
        let secs = max(durationSeconds, 0) % 60
        let durationBadge = String(format: "%02d:%02d", mins, secs)
        var markedHeader = false
        var lastTs = ""

        for entry in valid {
            let trimmed = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            let body = trimmed.isEmpty ? "Acción aplicada durante la llamada." : trimmed
            let showCallHeader = !entry.isUser && !markedHeader
            if showCallHeader { markedHeader = true }
            let msg = CoachChatMessage(
                id: entry.id,
                isUser: entry.isUser,
                verdictTitle: showCallHeader ? "Llamada de voz (\(durationBadge))" : nil,
                text: body,
                bullets: [],
                timestampLabel: entry.timestampLabel,
                isSuggestionChip: false,
                modelUsed: entry.isUser ? nil : modeLabel,
                appliedActions: entry.appliedActions,
                isStreaming: false
            )
            coachMessages.append(msg)
            lastTs = entry.timestampLabel
        }

        if lastTs.isEmpty {
            lastTs = AppFormatters.hhmmString(from: Date())
        }
        syncCurrentChatIntoThreads(updatedAtLabel: lastTs)
        updateEpisodicContinuityForActiveThread()
        dataRevision &+= 1
    }

    func syncCurrentChatIntoThreads(updatedAtLabel: String, refreshTitle: Bool = false) {
        guard !coachMessages.isEmpty else { return }
        let todayIso = isoFormatter.string(from: Date())
        let firstUserText = coachMessages.first(where: { $0.isUser })?.text
            ?? coachMessages.first?.verdictTitle
            ?? coachMessages.first?.text
            ?? "Conversación"
        let cleanTitle = String(firstUserText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(48))

        if let activeId = activeCoachThreadId, let idx = coachThreads.firstIndex(where: { $0.id == activeId }) {
            coachThreads[idx].messages = coachMessages
            coachThreads[idx].updatedAtLabel = updatedAtLabel
            if coachThreads[idx].title.isEmpty || refreshTitle {
                coachThreads[idx].title = cleanTitle.isEmpty ? "Consulta Coach IA" : cleanTitle
            }
            let updated = coachThreads.remove(at: idx)
            coachThreads.insert(updated, at: 0)
        } else {
            let newId = UUID().uuidString
            activeCoachThreadId = newId
            let thread = CoachChatThread(
                id: newId,
                title: cleanTitle.isEmpty ? "Consulta Coach IA" : cleanTitle,
                dateIso: todayIso,
                updatedAtLabel: updatedAtLabel,
                messages: coachMessages
            )
            coachThreads.insert(thread, at: 0)
        }
        if coachThreads.count > 30 {
            let dropped = coachThreads.dropFirst(30)
            for t in dropped {
                for m in t.messages {
                    if let fn = m.attachedPhotoFilename { deleteCoachPhotoIfUnreferenced(fn) }
                }
            }
            coachThreads = Array(coachThreads.prefix(30))
        }
        persistState()
    }

    func selectCoachThread(_ id: String) {
        guard let thread = coachThreads.first(where: { $0.id == id }) else { return }
        coachReplyTask?.cancel()
        coachReplyTask = nil
        activeCoachThreadId = thread.id
        coachMessages = thread.messages
        activeCoachInteractionId = nil
        isCoachThinking = false
        lastCoachErrorMessage = nil
        persistState()
    }

    private func deleteCoachPhotoIfUnreferenced(_ filename: String) {
        let usedByMeal = mealsByDate.values.contains { meals in
            meals.contains { $0.photoFilename == filename }
        }
        guard !usedByMeal else { return }
        MealPhotoStorage.deletePhoto(filename: filename)
    }

    func deleteCoachThread(_ id: String) {
        if let doomed = coachThreads.first(where: { $0.id == id }) {
            for m in doomed.messages {
                if let fn = m.attachedPhotoFilename { deleteCoachPhotoIfUnreferenced(fn) }
            }
        }
        coachThreads.removeAll { $0.id == id }
        if activeCoachThreadId == id {
            coachReplyTask?.cancel()
            coachReplyTask = nil
            if let next = coachThreads.first {
                activeCoachThreadId = next.id
                coachMessages = next.messages
            } else {
                activeCoachThreadId = nil
                coachMessages = []
            }
            activeCoachInteractionId = nil
            isCoachThinking = false
        }
        persistState()
    }

    func startNewCleanChat() {
        // Cancel any in-flight reply first so streaming tokens cannot mutate the archived thread.
        coachReplyTask?.cancel()
        coachReplyTask = nil

        // Strip empty unfinished streaming placeholders and freeze any partial assistant text before archiving.
        coachMessages.removeAll { msg in
            msg.isStreaming
                && msg.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && msg.appliedActions.isEmpty
                && msg.memoryEvents.isEmpty
        }
        for idx in coachMessages.indices where coachMessages[idx].isStreaming {
            coachMessages[idx].isStreaming = false
        }

        // Preserve any remaining non-empty messages inside chat history before opening a fresh conversation
        if !coachMessages.isEmpty {
            let lastTs = coachMessages.last?.timestampLabel ?? AppFormatters.hhmmString(from: Date())
            syncCurrentChatIntoThreads(updatedAtLabel: lastTs)
        }
        coachMessages = []
        activeCoachThreadId = nil
        activeCoachInteractionId = nil
        isCoachThinking = false
        lastCoachErrorMessage = nil
        persistState()
    }

    /// Strips any legacy engine suffix (e.g. `"18:15 · Apple Int."` -> `"18:15"`) so timestamps stay pure WhatsApp-style `HH:mm`.
    nonisolated static func cleanClockTimestamp(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let dotIdx = trimmed.firstIndex(of: "·") {
            let head = String(trimmed[..<dotIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !head.isEmpty { return head }
        }
        return trimmed.isEmpty ? AppFormatters.hhmmString(from: Date()) : trimmed
    }

    /// Opens a fresh conversation pre-seeded with an existing inline coaching card as CORE's first message,
    /// so the user immediately replies directly to that exact recommendation in full context.
    func startChatSeededWithCoachingCard(_ card: SectionCoachingCard) {
        // Avoid duplicating untouched 1-message seeded threads if the user taps "Hablar con IA" repeatedly.
        if coachMessages.count == 1, !coachMessages[0].isUser, coachMessages[0].text == card.body {
            return
        }
        let prevWasUntouchedSeed = (coachMessages.count == 1 && !coachMessages[0].isUser && coachMessages[0].appliedActions.isEmpty)
        let prevActiveId = activeCoachThreadId
        if prevWasUntouchedSeed {
            coachReplyTask?.cancel()
            coachReplyTask = nil
            if let oldId = prevActiveId {
                coachThreads.removeAll { $0.id == oldId }
            }
            coachMessages = []
            activeCoachThreadId = nil
            activeCoachInteractionId = nil
            isCoachThinking = false
            lastCoachErrorMessage = nil
        } else {
            startNewCleanChat()
        }

        let cleanTs = Self.cleanClockTimestamp(card.generatedAtLabel)
        let chips: [String] = {
            switch card.section {
            case .hoy:
                return ["¿Cómo ajusto mi entreno hoy?", "¿Qué ceno para clavar macros?"]
            case .fitness:
                return ["Créame la rutina para hoy", "¿Qué grupos musculares priorizo?"]
            case .sueno:
                return ["¿A qué hora me acuesto hoy?", "¿Cómo mejoro mi sueño profundo?"]
            case .recuperacion:
                return ["¿Puedo entrenar fuerte hoy?", "¿Qué bajó o subió mi VFC?"]
            case .esfuerzo:
                return ["¿Cuánto esfuerzo me falta hoy?", "¿Cómo reparto el resto del día?"]
            case .estres, .energia:
                return ["¿Cuándo fue mi pico de estrés?", "¿Cómo recargo batería hoy?"]
            case .diario:
                return ["¿Qué hábito me ayuda más?", "Apunta una nota en mi diario"]
            }
        }()
        let seededMsg = CoachChatMessage(
            id: UUID().uuidString,
            isUser: false,
            verdictTitle: card.headline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : card.headline,
            text: card.body,
            bullets: [],
            timestampLabel: cleanTs,
            isSuggestionChip: false,
            modelUsed: nil,
            appliedActions: [],
            followUpChips: chips,
            isStreaming: false
        )
        // Also prune any older identical untouched 1-message seeded thread from history
        coachThreads.removeAll { $0.messages.count == 1 && !$0.messages[0].isUser && $0.messages[0].text == card.body }
        coachMessages = [seededMsg]
        syncCurrentChatIntoThreads(updatedAtLabel: cleanTs, refreshTitle: true)
    }

    func deleteCoachMessage(id: String) {
        guard let idx = coachMessages.firstIndex(where: { $0.id == id }) else { return }
        let removed = coachMessages.remove(at: idx)
        if removed.isStreaming {
            coachReplyTask?.cancel()
            coachReplyTask = nil
            isCoachThinking = false
            activeCoachInteractionId = nil
        }
        if let fn = removed.attachedPhotoFilename {
            deleteCoachPhotoIfUnreferenced(fn)
        }
        if coachMessages.isEmpty {
            if let tid = activeCoachThreadId {
                coachThreads.removeAll { $0.id == tid }
                activeCoachThreadId = nil
            }
        } else {
            let ts = coachMessages.last?.timestampLabel ?? AppFormatters.hhmmString(from: Date())
            syncCurrentChatIntoThreads(updatedAtLabel: ts, refreshTitle: removed.isUser)
        }
        persistState()
    }

    /// Prunes dismissed coaching banner keys older than `cutoffIso` (`yyyy-MM-dd`).
    /// Key format from `coachingSlotKey(for:)`: `"<section>_<yyyy-MM-dd>_b<0..5>_<selectedDateIso>_<signature>"`.
    static func pruneDismissedCoachingSlotKeys(_ keys: Set<String>, cutoffIso: String) -> Set<String> {
        keys.filter { key in
            let parts = key.split(separator: "_")
            if parts.count >= 2 {
                let isoCandidate = String(parts[1])
                if isoCandidate.count == 10, isoCandidate.contains("-") {
                    return isoCandidate >= cutoffIso
                }
            }
            return true
        }
    }

    func dismissCoachingMessage(for section: CoachingSection) {
        dismissedCoachingSlotKeys.insert(coachingSlotKey(for: section))
        let cutoffIso = isoFormatter.string(from: Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date())
        dismissedCoachingSlotKeys = Self.pruneDismissedCoachingSlotKeys(dismissedCoachingSlotKeys, cutoffIso: cutoffIso)
        persistState()
    }

    func isCoachingMessageDismissed(for section: CoachingSection) -> Bool {
        if hideAiMessages { return true }
        return dismissedCoachingSlotKeys.contains(coachingSlotKey(for: section))
    }

    // MARK: - Persistent Long-Term Coach Memory (Apartado 1.4)

    // MARK: - M4 Coach Consciousness Memory CRUD, Expiration & Background Distillation

    static func inferCoachMemoryCategory(for text: String) -> CoachMemoryCategory {
        CoachConsciousnessEngine.inferCategory(for: text)
    }

    /// Fast O(N) non-sorting count for AskBevel top-bar badge (avoids sorting all memories on every keystroke/token).
    var activeCoachMemoryCount: Int {
        let nowEp = Date().timeIntervalSince1970
        var cnt = 0
        for m in coachMemories where !m.isArchived && !m.isExpired(at: nowEp) {
            cnt += 1
        }
        return cnt
    }

    var activeCoachMemories: [CoachMemoryRecord] {
        let nowEp = Date().timeIntervalSince1970
        return coachMemories
            .filter { !$0.isArchived && !$0.isExpired(at: nowEp) }
            .sorted { lhs, rhs in
                if lhs.isPinned != rhs.isPinned { return lhs.isPinned }
                if lhs.importance.rankWeight != rhs.importance.rankWeight {
                    return lhs.importance.rankWeight > rhs.importance.rankWeight
                }
                return lhs.updatedAtEpoch > rhs.updatedAtEpoch
            }
    }

    var archivedCoachMemories: [CoachMemoryRecord] {
        let nowEp = Date().timeIntervalSince1970
        return coachMemories
            .filter { $0.isArchived || $0.isExpired(at: nowEp) }
            .sorted { $0.updatedAtEpoch > $1.updatedAtEpoch }
    }

    private func syncLegacyCoachMemoryNotes() {
        coachMemoryNotes = activeCoachMemories.map(\.content)
    }

    func pruneExpiredCoachMemoriesIfNeeded() {
        let res = CoachConsciousnessEngine.pruneAndExpire(memories: coachMemories)
        if res.changed {
            coachMemories = res.memories
            syncLegacyCoachMemoryNotes()
            persistState()
        }
    }

    func setCoachAutoMemoryMode(_ mode: CoachAutoMemoryMode) {
        guard coachAutoMemoryMode != mode else { return }
        coachAutoMemoryMode = mode
        persistState()
    }

    @discardableResult
    func addStructuredCoachMemory(
        content: String,
        category: CoachMemoryCategory? = nil,
        importance: CoachMemoryImportance = .high,
        origin: CoachMemoryOrigin = .userManual,
        ttlDays: Int? = nil,
        isPinned: Bool = false,
        threadId: String? = nil
    ) -> CoachMemoryRecord? {
        let clean = String(content.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
        guard !clean.isEmpty else { return nil }
        let nowEp = Date().timeIntervalSince1970
        let resolvedCat = category ?? CoachConsciousnessEngine.inferCategory(for: clean)
        if let dupIdx = coachMemories.firstIndex(where: { !$0.isArchived && CoachConsciousnessEngine.normalizeText($0.content) == CoachConsciousnessEngine.normalizeText(clean) }) {
            coachMemories[dupIdx].updatedAtEpoch = nowEp
            coachMemories[dupIdx].category = resolvedCat
            if let ttl = ttlDays, ttl > 0 {
                coachMemories[dupIdx].expiresAtEpoch = nowEp + Double(ttl) * 86_400.0
            }
            syncLegacyCoachMemoryNotes()
            persistState()
            return coachMemories[dupIdx]
        }
        let rec = CoachMemoryRecord(
            content: clean,
            category: resolvedCat,
            importance: importance,
            origin: origin,
            createdAtEpoch: nowEp,
            updatedAtEpoch: nowEp,
            expiresAtEpoch: ttlDays.flatMap { $0 > 0 ? (nowEp + Double($0) * 86_400.0) : nil },
            sourceThreadId: threadId,
            isPinned: isPinned
        )
        coachMemories.insert(rec, at: 0)
        syncLegacyCoachMemoryNotes()
        persistState()
        return rec
    }

    func updateCoachMemory(
        id: String,
        content: String,
        category: CoachMemoryCategory,
        importance: CoachMemoryImportance,
        makePermanent: Bool = false
    ) {
        let clean = String(content.trimmingCharacters(in: .whitespacesAndNewlines).prefix(140))
        guard !clean.isEmpty, let idx = coachMemories.firstIndex(where: { $0.id == id }) else { return }
        coachMemories[idx].content = clean
        coachMemories[idx].category = category
        coachMemories[idx].importance = importance
        coachMemories[idx].updatedAtEpoch = Date().timeIntervalSince1970
        if makePermanent {
            coachMemories[idx].expiresAtEpoch = nil
            if coachMemories[idx].category == .temporaryContext {
                coachMemories[idx].category = .lifestyle
            }
        }
        syncLegacyCoachMemoryNotes()
        persistState()
    }

    func togglePinCoachMemory(id: String) {
        guard let idx = coachMemories.firstIndex(where: { $0.id == id }) else { return }
        coachMemories[idx].isPinned.toggle()
        if coachMemories[idx].isPinned {
            coachMemories[idx].isArchived = false
            coachMemories[idx].archivedReason = nil
        }
        coachMemories[idx].updatedAtEpoch = Date().timeIntervalSince1970
        syncLegacyCoachMemoryNotes()
        persistState()
    }

    func makeCoachMemoryPermanent(id: String) {
        guard let idx = coachMemories.firstIndex(where: { $0.id == id }) else { return }
        coachMemories[idx].expiresAtEpoch = nil
        if coachMemories[idx].category == .temporaryContext {
            coachMemories[idx].category = .lifestyle
        }
        coachMemories[idx].isArchived = false
        coachMemories[idx].archivedReason = nil
        coachMemories[idx].updatedAtEpoch = Date().timeIntervalSince1970
        syncLegacyCoachMemoryNotes()
        persistState()
    }

    func archiveCoachMemory(id: String, reason: String = "Archivado por el usuario") {
        guard let idx = coachMemories.firstIndex(where: { $0.id == id }) else { return }
        coachMemories[idx].isArchived = true
        coachMemories[idx].isPinned = false
        coachMemories[idx].archivedReason = reason
        coachMemories[idx].updatedAtEpoch = Date().timeIntervalSince1970
        syncLegacyCoachMemoryNotes()
        persistState()
    }

    func restoreCoachMemory(id: String) {
        guard let idx = coachMemories.firstIndex(where: { $0.id == id }) else { return }
        let nowEp = Date().timeIntervalSince1970
        coachMemories[idx].isArchived = false
        coachMemories[idx].archivedReason = nil
        if coachMemories[idx].isExpired(at: nowEp) {
            coachMemories[idx].expiresAtEpoch = nowEp + 7.0 * 86_400.0
        }
        coachMemories[idx].updatedAtEpoch = nowEp
        syncLegacyCoachMemoryNotes()
        persistState()
    }

    func deleteCoachMemoryPermanently(id: String) {
        coachMemories.removeAll { $0.id == id }
        syncLegacyCoachMemoryNotes()
        persistState()
    }

    func deleteCoachEpisode(id: String) {
        coachEpisodes.removeAll { $0.id == id }
        persistState()
    }

    func undoMemoryChatEvent(messageId: String, eventId: String) {
        guard let mIdx = coachMessages.firstIndex(where: { $0.id == messageId }),
              let eIdx = coachMessages[mIdx].memoryEvents.firstIndex(where: { $0.id == eventId }) else { return }
        let ev = coachMessages[mIdx].memoryEvents[eIdx]
        guard !ev.isUndone else { return }
        coachMessages[mIdx].memoryEvents[eIdx].isUndone = true
        switch ev.kind {
        case .added:
            coachMemories.removeAll { $0.id == ev.memoryId }
        case .updated:
            if let prevContent = ev.previousContent,
               let memIdx = coachMemories.firstIndex(where: { $0.id == ev.memoryId }) {
                coachMemories[memIdx].content = prevContent
                if let prevCategory = ev.previousCategory {
                    coachMemories[memIdx].category = prevCategory
                }
                coachMemories[memIdx].expiresAtEpoch = ev.previousExpiresAtEpoch
                coachMemories[memIdx].isArchived = false
                coachMemories[memIdx].archivedReason = nil
                coachMemories[memIdx].updatedAtEpoch = Date().timeIntervalSince1970
            } else {
                coachMemories.removeAll { $0.id == ev.memoryId }
            }
        case .resolved:
            restoreCoachMemory(id: ev.memoryId)
        case .proposed:
            break
        }
        syncLegacyCoachMemoryNotes()
        syncCurrentChatIntoThreads(updatedAtLabel: coachMessages[mIdx].timestampLabel)
        persistState()
    }

    func acceptProposedMemoryChatEvent(messageId: String, eventId: String) {
        guard let mIdx = coachMessages.firstIndex(where: { $0.id == messageId }),
              let eIdx = coachMessages[mIdx].memoryEvents.firstIndex(where: { $0.id == eventId }) else { return }
        let ev = coachMessages[mIdx].memoryEvents[eIdx]
        guard ev.kind == .proposed && !ev.isAccepted else { return }
        let nowEpoch = Date().timeIntervalSince1970
        let action = ev.proposedAction ?? .add
        coachMessages[mIdx].memoryEvents[eIdx].isAccepted = true

        switch action {
        case .resolve:
            if let memIdx = coachMemories.firstIndex(where: { $0.id == ev.memoryId }) {
                coachMemories[memIdx].isArchived = true
                coachMemories[memIdx].archivedReason = "Actualizado desde conversación"
                coachMemories[memIdx].updatedAtEpoch = nowEpoch
            }
            coachMessages[mIdx].memoryEvents[eIdx].kind = .resolved
            syncLegacyCoachMemoryNotes()
            persistState()
        case .update:
            if let memIdx = coachMemories.firstIndex(where: { $0.id == ev.memoryId }) {
                coachMemories[memIdx].content = ev.summaryText
                coachMemories[memIdx].category = ev.category
                coachMemories[memIdx].expiresAtEpoch = ev.ttlDays.map { nowEpoch + Double($0) * 86_400.0 }
                coachMemories[memIdx].isArchived = false
                coachMemories[memIdx].archivedReason = nil
                coachMemories[memIdx].updatedAtEpoch = nowEpoch
                coachMessages[mIdx].memoryEvents[eIdx].kind = .updated
                syncLegacyCoachMemoryNotes()
                persistState()
            } else {
                coachMessages[mIdx].memoryEvents[eIdx].kind = .added
                if let created = addStructuredCoachMemory(
                    content: ev.summaryText,
                    category: ev.category,
                    importance: ev.category == .healthInjury || ev.category == .goals ? .high : .normal,
                    origin: .autoExtracted,
                    ttlDays: ev.ttlDays,
                    threadId: activeCoachThreadId
                ) {
                    coachMessages[mIdx].memoryEvents[eIdx].memoryId = created.id
                }
            }
        case .add:
            coachMessages[mIdx].memoryEvents[eIdx].kind = .added
            if let created = addStructuredCoachMemory(
                content: ev.summaryText,
                category: ev.category,
                importance: ev.category == .healthInjury || ev.category == .goals ? .high : .normal,
                origin: .autoExtracted,
                ttlDays: ev.ttlDays,
                threadId: activeCoachThreadId
            ) {
                coachMessages[mIdx].memoryEvents[eIdx].memoryId = created.id
            }
        }
        syncCurrentChatIntoThreads(updatedAtLabel: coachMessages[mIdx].timestampLabel)
    }

    func updateEpisodicContinuityForActiveThread() {
        guard let activeId = activeCoachThreadId,
              let thread = coachThreads.first(where: { $0.id == activeId }),
              let ep = CoachConsciousnessEngine.buildLocalEpisodeSummary(for: thread) else { return }
        if let idx = coachEpisodes.firstIndex(where: { $0.id == ep.id }) {
            coachEpisodes[idx] = ep
        } else {
            coachEpisodes.insert(ep, at: 0)
        }
        coachEpisodes = Array(
            CoachConsciousnessEngine.recentValidEpisodes(coachEpisodes, maxCount: CoachConsciousnessEngine.maxEpisodes)
        )
    }

    /// Background zero-latency M4 consciousness distillation executed after every meaningful chat turn.
    private func distillCoachMemoryAfterTurn(
        userPrompt: String,
        assistantReply: String,
        assistantMessageId: String,
        threadId: String?,
        replyTimestampLabel: String
    ) {
        updateEpisodicContinuityForActiveThread()
        guard coachAIEngine != .disabled, coachAutoMemoryMode != .off else { return }
        guard CoachConsciousnessEngine.shouldDistill(userPrompt: userPrompt) else { return }

        let existingSnap = coachMemories
        let engineSnap = coachAIEngine
        let keySnap = geminiApiKey
        let modelSnap = selectedGeminiModel
        let allowCloudSnap = effectiveCloudAIAllowed
        let redactSnap = redactPIIFromAI
        let autoSaveSnap = (coachAutoMemoryMode == .automatic)

        Task { @MainActor [weak self] in
            let ops = await Task.detached(priority: .utility) {
                await CoachConsciousnessEngine.distillConversationTurn(
                    userPrompt: userPrompt,
                    assistantReply: assistantReply,
                    existingMemories: existingSnap,
                    engine: engineSnap,
                    apiKey: keySnap,
                    selectedModel: modelSnap,
                    allowCloudAI: allowCloudSnap,
                    redactPII: redactSnap
                )
            }.value
            guard !ops.isEmpty, let self, self.coachAutoMemoryMode != .off else { return }
            let applied = CoachConsciousnessEngine.applyOperations(
                ops,
                to: self.coachMemories,
                threadId: threadId,
                autoSave: autoSaveSnap
            )
            guard !applied.events.isEmpty else { return }
            if autoSaveSnap {
                self.coachMemories = applied.memories
                self.syncLegacyCoachMemoryNotes()
            }
            if let mIdx = self.coachMessages.firstIndex(where: { $0.id == assistantMessageId }) {
                self.coachMessages[mIdx].memoryEvents.append(contentsOf: applied.events)
                self.syncCurrentChatIntoThreads(updatedAtLabel: replyTimestampLabel)
            }
            self.persistState()
        }
    }

    func addCoachMemoryNote(_ note: String) {
        _ = addStructuredCoachMemory(content: note, origin: .userManual, threadId: activeCoachThreadId)
    }

    func removeCoachMemoryNote(at index: Int) {
        let active = activeCoachMemories
        if active.indices.contains(index) {
            deleteCoachMemoryPermanently(id: active[index].id)
            return
        }
        guard coachMemoryNotes.indices.contains(index) else { return }
        let removed = coachMemoryNotes.remove(at: index)
        coachMemories.removeAll { $0.content == removed }
        persistState()
    }

    func removeCoachMemoryNote(_ note: String) {
        coachMemories.removeAll { $0.content == note }
        coachMemoryNotes.removeAll { $0 == note }
        persistState()
    }

}
