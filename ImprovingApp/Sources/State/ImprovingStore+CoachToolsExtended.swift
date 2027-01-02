import Foundation
import SwiftUI
import UIKit
import AppleWatchReader
import WhoopProtocol

// MARK: - Extended Agentic Coach Tools: Full Workout & Exercise/Set Editor, Real Wearable HR Window Extractor & Master App Settings

struct WorkoutWindowHeartRateAttachment: Equatable {
    let hrSamples: [TimedBiometricPoint]
    let avgHrBpm: Int
    let minHrBpm: Int
    let maxHrBpm: Int
    let hrZoneSeconds6: [Int]
    let hrZoneMinutes6: [Int]
    let activeKcal: Int?
    let hrRecovery1MinBpm: Double?
    let hrRecovery2MinBpm: Double?
    let hrRecoveryPeakHrBpm: Int?
    let hrRecoveryAfter1MinBpm: Int?
    let hrRecoveryPeakEpochSec: Int64?
    let sourceLabel: String
}

extension ImprovingStore {

    // MARK: - 1. Rich Workout & App Settings Context Builders for AI Coach

    func buildDetailedWorkoutContextDict(_ w: EffortEventItem, dateIso: String, includeExercises: Bool) -> [String: Any] {
        var row: [String: Any] = [
            "id": w.id,
            "fecha": dateIso,
            "titulo": AppSecurityGuard.sanitizeUntrustedTextForAI(w.title, maxLength: 80),
            "horario": w.timeRange,
            "duracion_min": w.durationMin,
            "kcal": w.kcal,
            "categoria": AppSecurityGuard.sanitizeUntrustedTextForAI(w.categoryLabel, maxLength: 40),
            "strain_21": w.strainScore,
            "strain_pct": w.strainPct
        ]
        if w.avgHrBpm > 0 { row["fc_media_ppm"] = w.avgHrBpm }
        if let minHr = w.minHrBpm, minHr > 0 { row["fc_min_ppm"] = minHr }
        if let maxHr = w.maxHrBpm, maxHr > 0 { row["fc_max_ppm"] = maxHr }
        if let hrr1 = w.hrRecovery1MinBpm { row["hrr_1m_ppm"] = hrr1 }
        if let hrr2 = w.hrRecovery2MinBpm { row["hrr_2m_ppm"] = hrr2 }
        if let hrrPk = w.hrRecoveryPeakHrBpm { row["hrr_pico_ppm"] = hrrPk }
        if let hrrAfter = w.hrRecoveryAfter1MinBpm { row["hrr_tras_1m_ppm"] = hrrAfter }
        if let zm = w.hrZoneMinutes6, zm.count == 6, zm.reduce(0, +) > 0 {
            row["zonas_fc_min_z0_a_z5"] = zm
        }
        if let tss = w.powerTss, tss > 0 { row["potencia_tss"] = tss }
        if let dec = w.aerobicDecouplingPct { row["desacoplamiento_aerobico_pct"] = dec }
        if let samples = w.hrSamples, !samples.isEmpty { row["muestras_fc"] = samples.count }
        if let rpe = w.rpe { row["rpe"] = rpe }
        if !redactPIIFromAI, let note = w.reflectionNote, !note.isEmpty {
            row["nota"] = AppSecurityGuard.sanitizeUntrustedTextForAI(note, maxLength: 220)
        }
        if let dist = w.distanceKm, dist > 0 { row["distancia_km"] = dist }
        if let elev = w.elevationM, elev > 0 { row["elevacion_m"] = elev }
        if let muscles = w.targetMuscles, !muscles.isEmpty { row["musculos_objetivo"] = muscles }
        if let sets = w.totalSets, sets > 0 { row["total_series"] = sets }
        if let vol = w.totalVolumeKg, vol > 0 { row["volumen_kg"] = vol }
        if let src = w.sourceName, !src.isEmpty { row["fuente"] = AppSecurityGuard.sanitizeUntrustedTextForAI(src, maxLength: 48) }

        if includeExercises, let exs = w.loggedExercises, !exs.isEmpty {
            row["ejercicios"] = exs.prefix(12).map { ex -> [String: Any] in
                let muscleRows = ex.muscleBreakdown.prefix(5).map { m -> [String: Any] in
                    ["musculo": m.muscle.rawValue, "pct": m.sharePct, "primario": m.isPrimary]
                }
                let setRows = ex.sets.enumerated().prefix(10).map { (idx, s) -> [String: Any] in
                    var sd: [String: Any] = [
                        "indice": idx + 1,
                        "peso_kg": s.weightKg,
                        "tipo": s.setKind.rawValue,
                        "completada": s.completed
                    ]
                    if let r = s.reps { sd["reps"] = r }
                    if let sec = s.durationSeconds { sd["duracion_seg"] = sec }
                    return sd
                }
                return [
                    "id": ex.id,
                    "nombre": AppSecurityGuard.sanitizeUntrustedTextForAI(ex.name, maxLength: 80),
                    "modo": ex.trackingMode.rawValue,
                    "musculos": muscleRows,
                    "series": setRows
                ]
            }
        }
        return row
    }

    func buildCoachAppSettingsContext() -> [String: Any] {
        let alarmHHmm = String(format: "%02d:%02d", notificationSettings.smartAlarmHour, notificationSettings.smartAlarmMinute)
        let journalHHmm = String(format: "%02d:%02d", notificationSettings.journalReminderHour, notificationSettings.journalReminderMinute)
        let visibleTabNames = MainTab.allCases.filter { visibleTabs.contains($0) }.map(\.label)
        let visibleHomeSections = homeLayout.normalizedOrder.filter { homeLayout.isSectionVisible($0) }.map(\.rawValue)
        let hiddenHomeSections = homeLayout.hiddenSections.map(\.rawValue)
        let visibleHealthMetrics = HealthMetricKind.allCases.filter { homeLayout.isHealthMetricVisible($0) }.map(\.title)
        let hiddenHealthMetrics = homeLayout.hiddenHealthMetrics.map(\.title)
        let hiddenHabitTitles = allCatalogAndCustomEntries
            .filter { hiddenJournalHabitIds.contains($0.id) }
            .map(\.title)

        var dict: [String: Any] = [
            "tema_oscuro": isDarkModeActive,
            "pestanas_visibles": visibleTabNames,
            "inicio_compacto": homeLayout.isCompactMode,
            "inicio_secciones_visibles_en_orden": visibleHomeSections,
            "inicio_secciones_ocultas": hiddenHomeSections,
            "monitor_salud_visibles": visibleHealthMetrics,
            "monitor_salud_ocultas": hiddenHealthMetrics,
            "modo_objetivo_global": globalGoalMode.rawValue,
            "objetivo_sueno_pct": sleepGoalPct,
            "semana_descarga_activa": autoDeloadModeActive,
            "nutricion_dinamica_strain": dynamicStrainNutritionEnabled,
            "tono_coach": coachPersonalityTone.rawValue,
            "detalle_coach": coachDetailLevel.rawValue,
            "motor_ia": coachAIEngine.shortTitle,
            "memoria_automatica_ia": coachAutoMemoryMode.displayName,
            "lectura_voz_automatica": voiceReadoutAutoEnabled,
            "ocultar_mensajes_ia_integrados": hideAiMessages,
            "ocultar_datos_personales_ia": redactPIIFromAI,
            "bloqueo_biometrico_faceid": biometricAppLockEnabled,
            "escudo_privacidad_multitarea": privacyBlurOnBackgroundEnabled,
            "metodo_vfc": AppDistributionChannel.displayName(for: hrvCalculationMethod),
            "vfc_respiracion_matutina": useMindfulMorningHrv,
            "alarma_inteligente_activa": smartAlarmEnabled,
            "alarma_hora": alarmHHmm,
            "alarma_ventana_min": notificationSettings.smartAlarmWindowMinutes,
            "alarma_modo": notificationSettings.smartAlarmMode.title,
            "alarma_haptica": notificationSettings.smartAlarmHapticProfile.title,
            "alarma_dias_semana": notificationSettings.smartAlarmWeekdays,
            "alarma_posponer_min": notificationSettings.smartAlarmSnoozeMinutes,
            "alarma_sonido_respaldo": notificationSettings.smartAlarmBackupSoundEnabled,
            "recordatorio_diario_activo": notificationSettings.journalReminderEnabled,
            "recordatorio_diario_hora": journalHHmm,
            "recordatorio_acostarse_activo": notificationSettings.bedtimeReminderEnabled,
            "recordatorio_acostarse_antes_min": notificationSettings.bedtimeLeadMinutes,
            "deteccion_siestas_auto": notificationSettings.autoNapDetectionEnabled,
            "notificacion_siestas": notificationSettings.napDetectionNotificationEnabled,
            "confirmar_siestas_manual": notificationSettings.requireNapConfirmation,
            "notificacion_fin_entreno": notificationSettings.workoutFinishedNotificationEnabled,
            "habitos_ocultos_diario": hiddenHabitTitles,
            "ciudad_clima": redactPIIFromAI ? "OMITIDA_POR_PRIVACIDAD" : (weatherCityName.isEmpty ? "AUTO" : weatherCityName),
            "calendario_conectado": calendarSyncEnabled,
            "calendario_privacidad": calendarPrivacyMode.label,
            "calendario_permite_escribir_ia": calendarAllowCoachWrites,
            "seguimiento_ciclo_activo": cycleTrackingSettings.isEnabled
        ]
        if AppDistributionChannel.supportsProprietaryWearableProtocols {
            dict["modo_fusion_sensores"] = dualSensorFusionMode.displayName
            dict["cambio_automatico_sensor"] = autoSensorModeSwitchingEnabled
            dict["ubicacion_whoop"] = whoopWearPlacementMode.displayName
            dict["whoop_broadcast_fc"] = whoopBroadcastHrEnabled
            dict["whoop_sincronizar_alarma"] = whoopFirmwareAlarmSyncEnabled
            dict["whoop_haptica_entrenos"] = whoopWorkoutHapticsEnabled
            dict["whoop_haptica_dlmo"] = whoopCircadianDlmoHapticEnabled
            dict["auto_deteccion_entrenos_whoop"] = notificationSettings.autoWhoopWorkoutDetectionEnabled
            dict["helio_modo_directo_0xfee0"] = helioTelemetry.isChannelAuthenticated
            dict["helio_colocacion"] = helioTelemetry.placementIsBicep ? "Bíceps" : "Muñeca"
            dict["helio_alarma_inteligente"] = notificationSettings.helioSmartAlarmEnabled
            dict["helio_auto_deteccion_entrenos"] = notificationSettings.autoHelioWorkoutDetectionEnabled
            dict["helio_exportar_apple_salud"] = helioTelemetry.autoExportHealthKitEnabled
        }
        return dict
    }

    // MARK: - 2. Real Wearable HR Window Extractor (WHOOP BLE + Live HealthKit / Watch / Helio + WatchRaw Fallback)

    func resolveRealHeartRateForWindow(
        dateIso: String,
        startEpochSec: Int64,
        durationMin: Int,
        calendar: Calendar = .current
    ) async -> WorkoutWindowHeartRateAttachment? {
        let durSec = Int64(max(durationMin, 1) * 60)
        let endEpochSec = startEpochSec + durSec
        guard endEpochSec > startEpochSec else { return nil }

        let zoneBounds = userKarvonenZoneBoundaries(for: dateIso)
        let rhrRef = Double(zoneBounds.rhr)
        let maxHr = Double(zoneBounds.maxHr)

        // Helper: Keytel physiological HR-based active expenditure (used ONLY when real wearable HR samples exist!)
        func keytelActiveKcal(avgHr: Double, minutes: Double) -> Int? {
            guard avgHr >= 55.0, minutes >= 1.0 else { return nil }
            let age = userProfile.effectiveAgeYears
            let weight = max(latestBodyWeightKg ?? userProfile.weightKg, 35.0)
            let kcalPerMin: Double
            switch userProfile.sex {
            case .male:
                kcalPerMin = (-55.0969 + (0.6309 * avgHr) + (0.1988 * weight) + (0.2017 * age)) / 4.184
            case .female:
                kcalPerMin = (-20.4022 + (0.4472 * avgHr) - (0.1263 * weight) + (0.074 * age)) / 4.184
            case .nonBinary:
                let m = (-55.0969 + (0.6309 * avgHr) + (0.1988 * weight) + (0.2017 * age)) / 4.184
                let f = (-20.4022 + (0.4472 * avgHr) - (0.1263 * weight) + (0.074 * age)) / 4.184
                kcalPerMin = (m + f) / 2.0
            }
            let est = Int((max(kcalPerMin, 1.8) * minutes).rounded())
            return est > 0 ? est : nil
        }

        // Source A: WHOOP BLE continuous cache (check target date + next day if crossing midnight)
        let whoopCandidate: WorkoutWindowHeartRateAttachment? = {
            var candidateBins: [WhoopBleFiveMinBin] = whoopSensorCacheByDate[dateIso]?.sortedBins ?? []
            if let dt = AppFormatters.parseIsoDay(dateIso, calendar: calendar),
               let nextDt = calendar.date(byAdding: .day, value: 1, to: dt) {
                let nextIso = AppFormatters.isoDayString(from: nextDt, calendar: calendar)
                if let nextBins = whoopSensorCacheByDate[nextIso]?.sortedBins {
                    candidateBins.append(contentsOf: nextBins)
                }
            }
            let matchedBins = candidateBins.filter {
                $0.avgHrBpm >= 35.0 && $0.epochSec >= (startEpochSec - 180) && $0.epochSec <= (endEpochSec + 180)
            }
            guard !matchedBins.isEmpty else { return nil }
            let oneMinPts = DualSensorFusionEngine.expandBinsToOneMinutePoints(matchedBins, preserveBinExtrema: true).filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= startEpochSec && ep <= endEpochSec
            }
            let samples: [TimedBiometricPoint] = oneMinPts.count >= 2
                ? oneMinPts
                : matchedBins.map {
                    TimedBiometricPoint(minuteOfDay: $0.minuteOfDay, value: AppleHealthExportImporter.round1($0.avgHrBpm), epochSec: $0.epochSec)
                }
            guard !samples.isEmpty else { return nil }
            let unboostedMeans = DualSensorFusionEngine.expandBinsToOneMinutePoints(matchedBins, preserveBinExtrema: false).filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= startEpochSec && ep <= endEpochSec
            }
            let meanSrc = unboostedMeans.isEmpty ? samples : unboostedMeans
            let meanHr = meanSrc.map(\.value).reduce(0, +) / Double(meanSrc.count)
            let avgInt = Int(meanHr.rounded())
            let minInt = Int((samples.map(\.value).min() ?? meanHr).rounded())
            let maxInt = Int((samples.map(\.value).max() ?? meanHr).rounded())
            let zoneSec6 = DualSensorFusionEngine.karvonenZoneSeconds6(from: matchedBins, rhrRef: rhrRef, maxHr: maxHr)
            let zoneMin6 = zoneSec6.map { Int((Double($0) / 60.0).rounded()) }

            // Bevel-style peak-anchored HRR1 / HRR2 using workout + post-workout (+240s) WHOOP samples
            let postBins = candidateBins.filter { $0.avgHrBpm >= 35.0 && $0.epochSec >= endEpochSec - 60 && $0.epochSec <= endEpochSec + 300 }
            let post1m = DualSensorFusionEngine.expandBinsToOneMinutePoints(postBins, preserveBinExtrema: true).filter { pt in
                guard let ep = pt.epochSec else { return false }
                return ep >= endEpochSec && ep <= endEpochSec + 240
            }
            let peakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                workoutHrSamples: samples,
                postWorkoutHrSamples: post1m,
                workoutEndEpochSec: endEpochSec,
                rhrBpm: rhrRef,
                maxHrBpm: maxHr
            )
            let devLabel = whoopSensorCacheByDate[dateIso]?.displayDeviceLabel ?? preferredWhoopModel.displayName
            return WorkoutWindowHeartRateAttachment(
                hrSamples: samples,
                avgHrBpm: avgInt,
                minHrBpm: minInt,
                maxHrBpm: maxInt,
                hrZoneSeconds6: zoneSec6,
                hrZoneMinutes6: zoneMin6,
                activeKcal: keytelActiveKcal(avgHr: meanHr, minutes: Double(durationMin)),
                hrRecovery1MinBpm: peakHrr?.hrr1MinBpm,
                hrRecovery2MinBpm: peakHrr?.hrr2MinBpm,
                hrRecoveryPeakHrBpm: peakHrr?.peakHrBpm,
                hrRecoveryAfter1MinBpm: peakHrr?.hrAt1MinBpm,
                hrRecoveryPeakEpochSec: peakHrr?.peakEpochSec,
                sourceLabel: "\(devLabel) BLE"
            )
        }()

        // Source B: Live Apple Health raw HR samples (Apple Watch, Amazfit Helio Strap / Zepp, chest strap)
        var healthKitCandidate: WorkoutWindowHeartRateAttachment? = nil
        #if os(iOS)
        if healthKitAuthorized {
            syncHealthKitConfiguration()
            let startDt = Date(timeIntervalSince1970: TimeInterval(startEpochSec))
            let endDt = Date(timeIntervalSince1970: TimeInterval(endEpochSec))
            if let hk = await HealthKitReader.shared.fetchHeartRateTelemetryForWindow(
                startDate: startDt,
                endDate: endDt,
                restingHr: rhrRef
            ), !hk.hrSamples.isEmpty {
                let pts: [TimedBiometricPoint] = hk.hrSamples.map { s in
                    let c = calendar.dateComponents([.hour, .minute], from: s.date)
                    return TimedBiometricPoint(
                        minuteOfDay: (c.hour ?? 0) * 60 + (c.minute ?? 0),
                        value: AppleHealthExportImporter.round1(s.value),
                        epochSec: Int64(s.date.timeIntervalSince1970)
                    )
                }
                let hkPeakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                    workoutHrSamples: pts,
                    postWorkoutHrSamples: [],
                    workoutEndEpochSec: endEpochSec,
                    rhrBpm: rhrRef,
                    maxHrBpm: maxHr
                )
                let zoneMin6 = hk.zoneSeconds6.map { Int((Double($0) / 60.0).rounded()) }
                let kcalVal = hk.activeCalories ?? keytelActiveKcal(avgHr: Double(hk.avgHeartRate), minutes: Double(durationMin))
                healthKitCandidate = WorkoutWindowHeartRateAttachment(
                    hrSamples: pts,
                    avgHrBpm: hk.avgHeartRate,
                    minHrBpm: hk.minHeartRate,
                    maxHrBpm: hk.maxHeartRate,
                    hrZoneSeconds6: hk.zoneSeconds6,
                    hrZoneMinutes6: zoneMin6,
                    activeKcal: kcalVal,
                    hrRecovery1MinBpm: hkPeakHrr?.hrr1MinBpm,
                    hrRecovery2MinBpm: hkPeakHrr?.hrr2MinBpm,
                    hrRecoveryPeakHrBpm: hkPeakHrr?.peakHrBpm,
                    hrRecoveryAfter1MinBpm: hkPeakHrr?.hrAt1MinBpm,
                    hrRecoveryPeakEpochSec: hkPeakHrr?.peakEpochSec,
                    sourceLabel: hk.sourceLabel
                )
            }
        }
        #endif

        // Source C: Cached WatchRaw intraday HR fallback (works offline & in unit tests)
        if healthKitCandidate == nil, let raw = watchRawByDate[dateIso], !raw.intradayHr5m.isEmpty {
            let winPts = raw.intradayHr5m.filter { pt in
                guard pt.value >= 35.0, let ep = pt.epochSec else { return false }
                return ep >= (startEpochSec - 180) && ep <= (endEpochSec + 180)
            }.sorted { ($0.epochSec ?? 0) < ($1.epochSec ?? 0) }
            if !winPts.isEmpty {
                let meanHr = winPts.map(\.value).reduce(0, +) / Double(winPts.count)
                let avgInt = Int(meanHr.rounded())
                let minInt = Int((winPts.map(\.value).min() ?? meanHr).rounded())
                let maxInt = Int((winPts.map(\.value).max() ?? meanHr).rounded())
                var sec6 = [0, 0, 0, 0, 0, 0]
                let perPtSec = max(Int(durSec) / max(winPts.count, 1), 30)
                for pt in winPts {
                    let z = DualSensorFusionEngine.karvonenZoneIndex(bpm: pt.value, rhrRef: rhrRef, maxHr: maxHr)
                    sec6[z] += perPtSec
                }
                let min6 = sec6.map { Int((Double($0) / 60.0).rounded()) }
                let rawPeakHrr = WhoopPhysiologyEngine.computePeakAnchoredHeartRateRecovery(
                    workoutHrSamples: winPts,
                    postWorkoutHrSamples: [],
                    workoutEndEpochSec: endEpochSec,
                    rhrBpm: rhrRef,
                    maxHrBpm: maxHr
                )
                healthKitCandidate = WorkoutWindowHeartRateAttachment(
                    hrSamples: winPts,
                    avgHrBpm: avgInt,
                    minHrBpm: minInt,
                    maxHrBpm: maxInt,
                    hrZoneSeconds6: sec6,
                    hrZoneMinutes6: min6,
                    activeKcal: keytelActiveKcal(avgHr: meanHr, minutes: Double(durationMin)),
                    hrRecovery1MinBpm: rawPeakHrr?.hrr1MinBpm,
                    hrRecovery2MinBpm: rawPeakHrr?.hrr2MinBpm,
                    hrRecoveryPeakHrBpm: rawPeakHrr?.peakHrBpm,
                    hrRecoveryAfter1MinBpm: rawPeakHrr?.hrAt1MinBpm,
                    hrRecoveryPeakEpochSec: rawPeakHrr?.peakEpochSec,
                    sourceLabel: raw.primaryWearableSourceLabel ?? "Apple Watch"
                )
            }
        }

        // Select best real stream honoring user's fusion mode and real sample density
        switch (whoopCandidate, healthKitCandidate) {
        case (let w?, let h?):
            switch dualSensorFusionMode {
            case .whoopPrimary:
                return w.hrSamples.count >= 2 ? w : h
            case .appleWatchPrimary:
                return h.hrSamples.count >= 2 ? h : w
            case .autoBestOfBoth:
                return h.hrSamples.count >= w.hrSamples.count ? h : w
            }
        case (let w?, nil):
            return w
        case (nil, let h?):
            return h
        case (nil, nil):
            return nil
        }
    }

    // MARK: - 3. Async Tool Router (Supports Live HealthKit HR Attachment + Full App Configuration)

    func executeCoachToolCallAsync(
        name: String,
        argsJson: String,
        attachedPhotoFilename: String? = nil
    ) async -> (responseJson: String, appliedAction: CoachAppliedAction?) {
        let args: [String: Any] = {
            guard let d = argsJson.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
            return obj
        }()

        switch name {
        case "log_workout":
            return await executeCoachLogWorkoutAsync(args: args)
        case "edit_or_delete_workout":
            return await executeCoachEditOrDeleteWorkoutAsync(args: args)
        case "configure_app_settings":
            return executeCoachConfigureAppSettings(args: args)
        default:
            return executeCoachToolCall(name: name, argsJson: argsJson, attachedPhotoFilename: attachedPhotoFilename)
        }
    }

    // MARK: - 4. Exercise, Set & Muscle Parsing Helpers

    private func foldCoachText(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: AppFormatters.esLocale)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parseSetKind(_ raw: String?) -> StrengthSetKind {
        let f = foldCoachText(raw ?? "")
        if f.contains("calent") || f.contains("warm") || f == "cal" { return .warmup }
        if f.contains("drop") || f.contains("descend") { return .dropSet }
        if f.contains("super") || f == "ss" { return .superset }
        return .effective
    }

    private func parseCoachNumber(_ anyVal: Any?) -> Double? {
        if let d = anyVal as? Double { return d }
        if let i = anyVal as? Int { return Double(i) }
        if let n = anyVal as? NSNumber { return n.doubleValue }
        if let s = anyVal as? String {
            return Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return nil
    }

    private func parseCoachInt(_ anyVal: Any?) -> Int? {
        if let i = anyVal as? Int { return i }
        if let d = anyVal as? Double { return Int(d.rounded()) }
        if let n = anyVal as? NSNumber { return Int(n.doubleValue.rounded()) }
        if let s = anyVal as? String, let d = Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespacesAndNewlines)) {
            return Int(d.rounded())
        }
        return nil
    }

    private func parseCoachBool(_ anyVal: Any?) -> Bool? {
        if let b = anyVal as? Bool { return b }
        if let n = anyVal as? NSNumber { return n.boolValue }
        if let s = anyVal as? String {
            let low = s.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
            if ["true", "1", "si", "sí", "yes", "on"].contains(low) { return true }
            if ["false", "0", "no", "off"].contains(low) { return false }
        }
        return nil
    }

    private func parseMuscleBreakdown(from item: [String: Any], fallbackExerciseName: String) -> [MuscleShareEntry] {
        var shares: [MuscleShareEntry] = []

        if let mArr = item["muscles"] as? [[String: Any]], !mArr.isEmpty {
            for mObj in mArr {
                guard let rawName = (mObj["muscle"] as? String) ?? (mObj["musculo"] as? String) ?? (mObj["name"] as? String),
                      let kind = GeminiCoachService.resolveMuscleKind(rawName) else { continue }
                let pct = max(1, parseCoachInt(mObj["share_pct"] ?? mObj["pct"]) ?? 25)
                let isPrim = parseCoachBool(mObj["is_primary"] ?? mObj["primario"]) ?? (pct >= 30)
                if let dupIdx = shares.firstIndex(where: { $0.muscle == kind }) {
                    shares[dupIdx].sharePct += pct
                    shares[dupIdx].isPrimary = shares[dupIdx].isPrimary || isPrim
                } else {
                    shares.append(MuscleShareEntry(muscle: kind, sharePct: pct, isPrimary: isPrim))
                }
            }
        } else if let mStrings = item["muscles"] as? [String], !mStrings.isEmpty {
            let kinds = mStrings.compactMap { GeminiCoachService.resolveMuscleKind($0) }
            for (idx, kind) in kinds.enumerated() where !shares.contains(where: { $0.muscle == kind }) {
                let isPrim = idx == 0
                let pct = idx == 0 ? 55 : max(10, 45 / max(kinds.count - 1, 1))
                shares.append(MuscleShareEntry(muscle: kind, sharePct: pct, isPrimary: isPrim))
            }
        }

        if shares.isEmpty {
            if let primRaw = item["primary_muscle"] as? String, let primKind = GeminiCoachService.resolveMuscleKind(primRaw) {
                var secKinds: [MuscleGroupKind] = []
                if let secs = item["secondary_muscles"] as? [String] {
                    secKinds = secs.compactMap { GeminiCoachService.resolveMuscleKind($0) }.filter { $0 != primKind }
                }
                if secKinds.isEmpty {
                    shares.append(MuscleShareEntry(muscle: primKind, sharePct: 100, isPrimary: true))
                } else {
                    shares.append(MuscleShareEntry(muscle: primKind, sharePct: 60, isPrimary: true))
                    let secEach = max(10, 40 / secKinds.count)
                    for sk in secKinds where !shares.contains(where: { $0.muscle == sk }) {
                        shares.append(MuscleShareEntry(muscle: sk, sharePct: secEach, isPrimary: false))
                    }
                }
            }
        }

        if shares.isEmpty {
            shares = GeminiCoachService.inferBiomechanicalMuscles(for: fallbackExerciseName)
        }
        return GeminiCoachService.normalizeMuscleShares(shares)
    }

    private func parseSets(from item: [String: Any], mode: inout ExerciseTrackingMode) -> [WorkoutExerciseSetEntry] {
        var result: [WorkoutExerciseSetEntry] = []

        if let sArr = item["sets"] as? [[String: Any]], !sArr.isEmpty {
            for sObj in sArr.prefix(20) {
                let rawW = parseCoachNumber(sObj["weight_kg"] ?? sObj["peso_kg"]) ?? 0
                let safeW = rawW.isFinite ? min(max(rawW, 0), 1000.0) : 0
                let w = ((safeW * 2.0).rounded()) / 2.0
                let durSec = parseCoachInt(sObj["duration_sec"] ?? sObj["duracion_seg"])
                let reps = parseCoachInt(sObj["reps"])
                let kind = parseSetKind((sObj["set_kind"] as? String) ?? (sObj["tipo"] as? String))
                let completed = parseCoachBool(sObj["completed"] ?? sObj["completada"]) ?? true
                if let sec = durSec, sec > 0 {
                    mode = .time
                    result.append(WorkoutExerciseSetEntry(weightKg: w, reps: nil, durationSeconds: min(sec, 7200), setKind: kind, completed: completed))
                } else {
                    let r = max(reps ?? 10, 1)
                    result.append(WorkoutExerciseSetEntry(weightKg: w, reps: min(r, 500), durationSeconds: nil, setKind: kind, completed: completed))
                }
            }
            return result
        }

        // Shorthand uniform sets: e.g. sets_count: 4, reps: 10, weight_kg: 80 (or sets: 4)
        let count = parseCoachInt(item["sets_count"] ?? (item["sets"] is [[String: Any]] ? nil : item["sets"])) ?? 0
        if count > 0 {
            let clampedCount = min(max(count, 1), 20)
            let rawW = parseCoachNumber(item["weight_kg"] ?? item["peso_kg"]) ?? 0
            let safeW = rawW.isFinite ? min(max(rawW, 0), 1000.0) : 0
            let w = ((safeW * 2.0).rounded()) / 2.0
            let durSec = parseCoachInt(item["duration_sec"] ?? item["duracion_seg"])
            let reps = parseCoachInt(item["reps"])
            let kind = parseSetKind((item["set_kind"] as? String) ?? (item["tipo"] as? String))
            for _ in 0..<clampedCount {
                if let sec = durSec, sec > 0 {
                    mode = .time
                    result.append(WorkoutExerciseSetEntry(weightKg: w, reps: nil, durationSeconds: min(sec, 7200), setKind: kind, completed: true))
                } else {
                    result.append(WorkoutExerciseSetEntry(weightKg: w, reps: min(max(reps ?? 10, 1), 500), durationSeconds: nil, setKind: kind, completed: true))
                }
            }
        }
        return result
    }

    private func parseWorkoutExerciseEntry(from item: [String: Any]) -> WorkoutExerciseEntry? {
        guard let rawName = (item["name"] as? String) ?? (item["nombre"] as? String) else { return nil }
        let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }

        let rawMode = foldCoachText((item["tracking_mode"] as? String) ?? (item["modo"] as? String) ?? "")
        var mode: ExerciseTrackingMode = (rawMode == "time" || rawMode == "tiempo" || rawMode == "segundos") ? .time : .reps
        let parsedSets = parseSets(from: item, mode: &mode)
        let muscles = parseMuscleBreakdown(from: item, fallbackExerciseName: name)
        let note = ((item["note"] as? String) ?? (item["ai_explanation"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)

        return WorkoutExerciseEntry(
            id: (item["id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString,
            name: name,
            trackingMode: mode,
            sets: parsedSets,
            muscleBreakdown: muscles,
            aiExplanation: (note?.isEmpty == false) ? note : nil,
            detectedByAI: true
        )
    }

    private func buildStartEpoch(dateIso: String, startHHmm: String, calendar: Calendar = .current) -> Int64? {
        guard let dayDt = AppFormatters.parseIsoDay(dateIso, calendar: calendar) else { return nil }
        let parts = startHHmm.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              let dt = calendar.date(bySettingHour: h, minute: m, second: 0, of: dayDt) else { return nil }
        return Int64(dt.timeIntervalSince1970)
    }

    private func computeEndHHmm(startHHmm: String, durationMin: Int) -> String {
        let parts = startHHmm.split(separator: ":")
        if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
            let totalM = (h * 60 + m + max(durationMin, 1)) % (24 * 60)
            return String(format: "%02d:%02d", totalM / 60, totalM % 60)
        }
        return startHHmm
    }

    private func computeDurationBetween(startHHmm: String, endHHmm: String) -> Int? {
        let sp = startHHmm.split(separator: ":")
        let ep = endHHmm.split(separator: ":")
        guard sp.count == 2, ep.count == 2,
              let sh = Int(sp[0]), let sm = Int(sp[1]),
              let eh = Int(ep[0]), let em = Int(ep[1]) else { return nil }
        var diff = (eh * 60 + em) - (sh * 60 + sm)
        if diff <= 0 { diff += 24 * 60 }
        return (1...600).contains(diff) ? diff : nil
    }

    // MARK: - 5. Upgraded `log_workout` (From Scratch with Exercises, Sets, Muscles & Real Wearable HR!)

    func executeCoachLogWorkoutAsync(args: [String: Any]) async -> (responseJson: String, appliedAction: CoachAppliedAction?) {
        func str(_ k: String) -> String? {
            (args[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard let rawTitle = str("title"), !rawTitle.isEmpty else {
            return (encodeToolResponse(["ok": false, "error": "Falta el nombre del entrenamiento."]), nil)
        }
        let title = String(rawTitle.prefix(100))
        guard let iso = parseStrictCoachDateIso(str("date_iso")) else {
            return (encodeToolResponse(["ok": false, "error": "Fecha inválida. Usa yyyy-MM-dd, 'hoy' o 'ayer'."]), nil)
        }

        let rawExercises = Array(((args["exercises"] as? [[String: Any]]) ?? []).prefix(25))
        let parsedExercises = rawExercises.compactMap { parseWorkoutExerciseEntry(from: $0) }

        let nowFmt = AppFormatters.hhmm
        let explicitStart = normalizeCoachHHmm(str("start_time_hhmm"))
        let explicitEnd = normalizeCoachHHmm(str("end_time_hhmm"))

        let explicitDur = parseCoachInt(args["duration_min"])
        let derivedDur: Int = {
            if let d = explicitDur, d > 0 { return min(max(d, 1), 600) }
            if let st = explicitStart, let en = explicitEnd, let diff = computeDurationBetween(startHHmm: st, endHHmm: en) {
                return diff
            }
            if !parsedExercises.isEmpty {
                let totalSetsCount = parsedExercises.reduce(0) { $0 + max($1.sets.count, 1) }
                return min(max(totalSetsCount * 3 + 8, 15), 180)
            }
            return 45
        }()

        let startStr: String = {
            if let st = explicitStart { return st }
            if let en = explicitEnd {
                let parts = en.split(separator: ":")
                if parts.count == 2, let eh = Int(parts[0]), let em = Int(parts[1]) {
                    let startM = ((eh * 60 + em - derivedDur) % (24 * 60) + 24 * 60) % (24 * 60)
                    return String(format: "%02d:%02d", startM / 60, startM % 60)
                }
            }
            let defaultStart = Date().addingTimeInterval(-Double(derivedDur * 60))
            return nowFmt.string(from: defaultStart)
        }()
        let endStr = explicitEnd ?? computeEndHHmm(startHHmm: startStr, durationMin: derivedDur)
        let startEpoch = buildStartEpoch(dateIso: iso, startHHmm: startStr)

        let cat: String = {
            if let explicitCat = str("category"), !explicitCat.isEmpty { return explicitCat }
            return !parsedExercises.isEmpty ? "Fuerza" : "Cardio"
        }()

        // Attach REAL wearable HR telemetry for [startEpoch, startEpoch + duration] whenever requested (default true!)
        let shouldAttachHr = parseCoachBool(args["attach_recorded_hr"]) ?? true
        var hrAttach: WorkoutWindowHeartRateAttachment? = nil
        if shouldAttachHr, let sEp = startEpoch {
            hrAttach = await resolveRealHeartRateForWindow(dateIso: iso, startEpochSec: sEp, durationMin: derivedDur)
        }

        let manualAvgHr = parseCoachInt(args["avg_hr_bpm"]).flatMap { (30...240).contains($0) ? $0 : nil }
        let finalAvgHr = max(0, min(manualAvgHr ?? hrAttach?.avgHrBpm ?? 0, 240))
        let finalMinHr = hrAttach?.minHrBpm
        let finalMaxHr = hrAttach?.maxHrBpm
        let estKcal: Int = {
            if let explicitK = parseCoachInt(args["kcal"]), explicitK >= 0 { return min(explicitK, 10_000) }
            if let realK = hrAttach?.activeKcal, realK > 0 { return min(realK, 10_000) }
            return max(Int((Double(derivedDur) * (cat == "Fuerza" ? 5.8 : 7.8)).rounded()), 35)
        }()

        let explicitTargetMuscles: [String]? = {
            guard let rawM = args["target_muscles"] as? [String], !rawM.isEmpty else { return nil }
            let resolved = rawM.prefix(12).compactMap { GeminiCoachService.resolveMuscleKind($0)?.rawValue }
            var dedup: [String] = []
            for m in resolved where !dedup.contains(m) { dedup.append(m) }
            return dedup.isEmpty ? nil : dedup
        }()

        let rpeVal = parseCoachInt(args["rpe"]).map { min(max($0, 1), 10) }
        let noteVal = str("notes").flatMap { $0.isEmpty ? nil : String($0.prefix(500)) }
        let distKm = parseCoachNumber(args["distance_km"]).flatMap { ($0.isFinite && $0 > 0) ? min($0, 500.0) : nil }
        let elevM = parseCoachNumber(args["elevation_m"]).flatMap { ($0.isFinite && $0 > 0) ? min($0, 15_000.0) : nil }
        let sourceLabel = hrAttach.map { "Coach IA + \($0.sourceLabel)" } ?? "Coach IA"

        let wkId = "ai_wk_\(UUID().uuidString.prefix(8))"
        let wk = EffortEventItem(
            id: wkId,
            title: title,
            timeRange: "\(startStr) - \(endStr)",
            durationMin: derivedDur,
            avgHrBpm: finalAvgHr,
            strainScore: 0,
            strainPct: 0,
            categoryLabel: cat,
            kcal: estKcal,
            distanceKm: distKm,
            elevationM: elevM,
            dateIso: iso,
            startEpochSec: startEpoch,
            hrZoneMinutes6: hrAttach?.hrZoneMinutes6,
            hrRecovery1MinBpm: hrAttach?.hrRecovery1MinBpm,
            targetMuscles: explicitTargetMuscles,
            rpe: rpeVal,
            activeDurationSec: derivedDur * 60,
            totalDurationSec: derivedDur * 60,
            minHrBpm: finalMinHr,
            maxHrBpm: finalMaxHr,
            sourceName: sourceLabel,
            reflectionNote: noteVal,
            hrZoneSeconds6: hrAttach?.hrZoneSeconds6,
            hrSamples: hrAttach?.hrSamples,
            hrRecovery2MinBpm: hrAttach?.hrRecovery2MinBpm,
            hrRecoveryPeakHrBpm: hrAttach?.hrRecoveryPeakHrBpm,
            hrRecoveryAfter1MinBpm: hrAttach?.hrRecoveryAfter1MinBpm,
            hrRecoveryPeakEpochSec: hrAttach?.hrRecoveryPeakEpochSec
        )

        updateWorkout(wk, originalDateIso: iso)
        if !parsedExercises.isEmpty {
            saveWorkoutExercises(workoutId: wkId, dateIso: iso, exercises: parsedExercises)
            // Preserve explicit muscle override if user explicitly requested additional target muscles
            if let explicitM = explicitTargetMuscles, var d = realHistory[iso],
               let idx = d.workouts.firstIndex(where: { $0.id == wkId }) {
                var mergedM = d.workouts[idx].targetMuscles ?? []
                for m in explicitM where !mergedM.contains(m) { mergedM.append(m) }
                d.workouts[idx].targetMuscles = mergedM
                realHistory[iso] = d
                persistState()
            }
        }

        let finalWk = activeHistory[iso]?.workouts.first(where: { $0.id == wkId }) ?? wk
        let dayStrainPct = activeHistory[iso]?.strainPct ?? 0

        var detailParts: [String] = ["\(finalWk.title) · \(finalWk.durationMin) min · \(startStr)–\(endStr)"]
        if !parsedExercises.isEmpty {
            let totalSets = finalWk.totalSets ?? parsedExercises.reduce(0) { $0 + $1.sets.count }
            detailParts.append("\(parsedExercises.count) ej. · \(totalSets) series")
        }
        if finalWk.avgHrBpm > 0 {
            detailParts.append("FC \(finalWk.avgHrBpm) ppm")
        }
        if let m = finalWk.targetMuscles, !m.isEmpty {
            detailParts.append(m.prefix(3).joined(separator: ", "))
        }

        let action = CoachAppliedAction(
            id: UUID().uuidString,
            icon: parsedExercises.isEmpty ? "figure.run" : "dumbbell.fill",
            badgeColorHex: 0x3BD671,
            title: "Entreno registrado",
            detail: detailParts.joined(separator: " · "),
            undoPayload: .deleteWorkout(workoutId: wkId, dateIso: iso),
            openedWorkoutId: wkId,
            openedWorkoutDateIso: iso
        )

        var resp: [String: Any] = [
            "ok": true,
            "workout_id": wkId,
            "date_iso": iso,
            "title": finalWk.title,
            "time_range": finalWk.timeRange,
            "duration_min": finalWk.durationMin,
            "kcal": finalWk.kcal,
            "strain_21": finalWk.strainScore,
            "strain_pct": finalWk.strainPct,
            "day_strain_pct": dayStrainPct,
            "exercises_count": finalWk.loggedExercises?.count ?? 0,
            "total_sets": finalWk.totalSets ?? 0,
            "total_volume_kg": finalWk.totalVolumeKg ?? 0,
            "target_muscles": finalWk.targetMuscles ?? [],
            "hr_attached": hrAttach != nil
        ]
        if let hr = hrAttach {
            resp["avg_hr_bpm"] = hr.avgHrBpm
            resp["max_hr_bpm"] = hr.maxHrBpm
            resp["hr_samples_count"] = hr.hrSamples.count
            resp["hr_source"] = hr.sourceLabel
        } else if finalWk.avgHrBpm > 0 {
            resp["avg_hr_bpm"] = finalWk.avgHrBpm
        } else {
            resp["hr_note"] = "No había muestras reales de FC registradas por tu reloj o banda en esa franja horaria."
        }
        return (encodeToolResponse(resp), action)
    }

    // MARK: - 6. Upgraded `edit_or_delete_workout` (Surgical Exercise/Set/Muscle/HR Editing + True Strain-Removing Deletion)

    func executeCoachEditOrDeleteWorkoutAsync(args: [String: Any]) async -> (responseJson: String, appliedAction: CoachAppliedAction?) {
        func str(_ k: String) -> String? {
            (args[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let rawDate = str("date_iso")
        guard let preferredIso = parseStrictCoachDateIso(rawDate) else {
            return (encodeToolResponse(["ok": false, "error": "Fecha inválida. Usa yyyy-MM-dd, 'hoy' o 'ayer'."]), nil)
        }

        let wkId = str("workout_id")
        let matchTitle = str("match_title").map(foldCoachText)
        let isDelete = parseCoachBool(args["delete"]) == true

        // Search preferred date first; if no explicit date was supplied, check trailing 7 days for ID or exact/partial title
        var searchDates: [String] = [preferredIso]
        if rawDate == nil || rawDate!.isEmpty {
            let cal = Calendar.current
            for back in 0..<7 {
                if let dt = cal.date(byAdding: .day, value: -back, to: Date()) {
                    let candIso = isoFormatter.string(from: dt)
                    if !searchDates.contains(candIso) { searchDates.append(candIso) }
                }
            }
        }

        var foundIso: String? = nil
        var foundWorkout: EffortEventItem? = nil

        for iso in searchDates {
            let list = activeHistory[iso]?.workouts ?? []
            if let id = wkId, !id.isEmpty, let match = list.first(where: { $0.id == id }) {
                foundIso = iso; foundWorkout = match; break
            }
            if let mt = matchTitle, !mt.isEmpty {
                if let exact = list.first(where: { foldCoachText($0.title) == mt }) {
                    foundIso = iso; foundWorkout = exact; break
                }
                if let partial = list.first(where: { foldCoachText($0.title).contains(mt) || mt.contains(foldCoachText($0.title)) }) {
                    foundIso = iso; foundWorkout = partial; break
                }
            }
        }

        // Single-workout convenience fallback ONLY for non-delete edits on preferredIso
        if foundWorkout == nil && !isDelete && wkId == nil && matchTitle == nil {
            let list = activeHistory[preferredIso]?.workouts ?? []
            if list.count == 1 {
                foundIso = preferredIso
                foundWorkout = list.first
            }
        }

        guard let sourceIso = foundIso, let original = foundWorkout else {
            let errMsg = (isDelete && wkId == nil && matchTitle == nil)
                ? "Indica el nombre o ID exacto del entrenamiento que quieres eliminar."
                : "No encontré ese entrenamiento en \(preferredIso)."
            return (encodeToolResponse(["ok": false, "error": errMsg]), nil)
        }

        let previousStrengthLogsForWorkout = strengthLogs.filter { $0.workoutId == original.id }

        // ── DELETE PATH (Removes workout, HR zones, active kcal, muscular load, daily strain & Energy drain!)
        if isDelete {
            let strainBefore = activeHistory[sourceIso]?.strainPct ?? 0
            let strain21Before = activeHistory[sourceIso]?.strain21 ?? 0
            deleteWorkout(id: original.id, dateIso: sourceIso)
            let createdExclusion = deletedWorkoutExclusions[original.id]
            let strainAfter = activeHistory[sourceIso]?.strainPct ?? 0
            let strain21After = activeHistory[sourceIso]?.strain21 ?? 0

            let strainDeltaTxt = strainBefore != strainAfter
                ? "Esfuerzo \(strainBefore)% → \(strainAfter)%"
                : "Esfuerzo recalculado (\(strainAfter)%)"
            let action = CoachAppliedAction(
                id: UUID().uuidString,
                icon: "trash.fill",
                badgeColorHex: 0xF97316,
                title: "Entreno eliminado",
                detail: "\(original.title) · \(original.durationMin) min · \(strainDeltaTxt)",
                undoPayload: .restoreDeletedWorkout(
                    workout: original,
                    dateIso: sourceIso,
                    exclusion: createdExclusion,
                    previousStrengthLogs: previousStrengthLogsForWorkout
                )
            )
            return (encodeToolResponse([
                "ok": true,
                "deleted_id": original.id,
                "deleted_title": original.title,
                "date_iso": sourceIso,
                "removed_kcal": original.kcal,
                "day_strain_pct_before": strainBefore,
                "day_strain_pct_after": strainAfter,
                "day_strain_21_before": strain21Before,
                "day_strain_21_after": strain21After
            ]), action)
        }

        // ── EDIT PATH
        var edited = original
        var targetIso = sourceIso
        if let rawNewDate = str("new_date_iso"), !rawNewDate.isEmpty {
            guard let validNew = parseStrictCoachDateIso(rawNewDate) else {
                return (encodeToolResponse(["ok": false, "error": "Nueva fecha inválida. Usa yyyy-MM-dd."]), nil)
            }
            targetIso = validNew
        }

        var timeWindowChanged = false
        if let nt = str("new_title"), !nt.isEmpty { edited.title = String(nt.prefix(100)) }
        if let ncat = str("new_category"), !ncat.isEmpty { edited.categoryLabel = String(ncat.prefix(40)) }
        if let nk = parseCoachInt(args["new_kcal"]), nk >= 0 { edited.kcal = min(nk, 10_000) }
        if let dist = parseCoachNumber(args["new_distance_km"]), dist.isFinite, dist >= 0 { edited.distanceKm = dist > 0 ? min(dist, 500.0) : nil }
        if let elev = parseCoachNumber(args["new_elevation_m"]), elev.isFinite, elev >= 0 { edited.elevationM = elev > 0 ? min(elev, 15_000.0) : nil }
        if let rpe = parseCoachInt(args["rpe"]) { edited.rpe = min(max(rpe, 1), 10) }
        if let notes = str("notes") { edited.reflectionNote = notes.isEmpty ? nil : String(notes.prefix(500)) }

        let explicitStart = normalizeCoachHHmm(str("new_start_time_hhmm"))
        let explicitEnd = normalizeCoachHHmm(str("new_end_time_hhmm"))
        if let nd = parseCoachInt(args["new_duration_min"]), nd > 0 {
            edited.durationMin = min(nd, 600)
            edited.activeDurationSec = edited.durationMin * 60
            edited.totalDurationSec = edited.durationMin * 60
            timeWindowChanged = true
        }
        if let ns = explicitStart {
            if let ne = explicitEnd, parseCoachInt(args["new_duration_min"]) == nil,
               let diff = computeDurationBetween(startHHmm: ns, endHHmm: ne) {
                edited.durationMin = diff
                edited.activeDurationSec = diff * 60
                edited.totalDurationSec = diff * 60
            }
            let endStr = explicitEnd ?? computeEndHHmm(startHHmm: ns, durationMin: edited.durationMin)
            edited.timeRange = "\(ns) - \(endStr)"
            edited.startEpochSec = buildStartEpoch(dateIso: targetIso, startHHmm: ns)
            timeWindowChanged = true
        } else if targetIso != sourceIso {
            // Re-anchor startEpochSec on the new date using existing start HH:mm if parseable
            let existingStart = normalizeCoachHHmm(edited.timeRange.components(separatedBy: "-").first)
            if let st = existingStart {
                edited.startEpochSec = buildStartEpoch(dateIso: targetIso, startHHmm: st)
                timeWindowChanged = true
            }
        } else if timeWindowChanged, let existingStart = normalizeCoachHHmm(edited.timeRange.components(separatedBy: "-").first) {
            let endStr = explicitEnd ?? computeEndHHmm(startHHmm: existingStart, durationMin: edited.durationMin)
            edited.timeRange = "\(existingStart) - \(endStr)"
        }

        // Attach or refresh REAL wearable HR if requested OR if time window changed (and no explicit manual HR override)
        let manualHr = parseCoachInt(args["new_avg_hr_bpm"]).flatMap { (0...240).contains($0) ? $0 : nil }
        let requestedHrAttach = parseCoachBool(args["attach_recorded_hr"])
        var attachedHr: WorkoutWindowHeartRateAttachment? = nil
        if let mHr = manualHr, mHr >= 0 {
            edited.avgHrBpm = mHr
        } else if (requestedHrAttach == true) || (timeWindowChanged && requestedHrAttach != false) {
            let startEpForHr: Int64? = edited.startEpochSec ?? {
                let firstToken = edited.timeRange.components(separatedBy: "-").first
                guard let hhmm = normalizeCoachHHmm(firstToken) else { return nil }
                return buildStartEpoch(dateIso: targetIso, startHHmm: hhmm)
            }()
            if let sEp = startEpForHr {
                edited.startEpochSec = sEp
                if let hr = await resolveRealHeartRateForWindow(dateIso: targetIso, startEpochSec: sEp, durationMin: edited.durationMin) {
                    attachedHr = hr
                    edited.hrSamples = hr.hrSamples
                    edited.avgHrBpm = hr.avgHrBpm
                    edited.minHrBpm = hr.minHrBpm
                    edited.maxHrBpm = hr.maxHrBpm
                    edited.hrZoneSeconds6 = hr.hrZoneSeconds6
                    edited.hrZoneMinutes6 = hr.hrZoneMinutes6
                    if let h1 = hr.hrRecovery1MinBpm { edited.hrRecovery1MinBpm = h1 }
                    if let h2 = hr.hrRecovery2MinBpm { edited.hrRecovery2MinBpm = h2 }
                    if let pk = hr.hrRecoveryPeakHrBpm { edited.hrRecoveryPeakHrBpm = pk }
                    if let a1 = hr.hrRecoveryAfter1MinBpm { edited.hrRecoveryAfter1MinBpm = a1 }
                    if let ep = hr.hrRecoveryPeakEpochSec { edited.hrRecoveryPeakEpochSec = ep }
                    if parseCoachInt(args["new_kcal"]) == nil, edited.kcal <= 0, let k = hr.activeKcal {
                        edited.kcal = k
                    }
                    if edited.sourceName == nil || edited.sourceName == "Coach IA" {
                        edited.sourceName = "Coach IA + \(hr.sourceLabel)"
                    }
                }
            }
        }

        // Apply Exercises & Granular Set/Muscle Edits
        var workingExercises: [WorkoutExerciseEntry] = edited.loggedExercises ?? []
        var exercisesTouched = false

        if let rawExercises = args["exercises"] as? [[String: Any]] {
            let mode = foldCoachText(str("exercises_mode") ?? "update_or_add")
            let incoming = rawExercises.compactMap { parseWorkoutExerciseEntry(from: $0) }
            switch mode {
            case "replace", "reemplazar":
                workingExercises = incoming
                exercisesTouched = true
            case "append", "anadir", "añadir":
                for ex in incoming {
                    if let idx = workingExercises.firstIndex(where: { foldCoachText($0.name) == foldCoachText(ex.name) }) {
                        workingExercises[idx].sets.append(contentsOf: ex.sets)
                        if !ex.muscleBreakdown.isEmpty {
                            workingExercises[idx].muscleBreakdown = ex.muscleBreakdown
                        }
                    } else {
                        workingExercises.append(ex)
                    }
                }
                exercisesTouched = true
            default: // update_or_add
                for ex in incoming {
                    if let idx = workingExercises.firstIndex(where: { $0.id == ex.id || foldCoachText($0.name) == foldCoachText(ex.name) }) {
                        if !ex.sets.isEmpty { workingExercises[idx].sets = ex.sets }
                        if !ex.muscleBreakdown.isEmpty { workingExercises[idx].muscleBreakdown = ex.muscleBreakdown }
                        workingExercises[idx].trackingMode = ex.trackingMode
                        if let note = ex.aiExplanation { workingExercises[idx].aiExplanation = note }
                    } else {
                        workingExercises.append(ex)
                    }
                }
                exercisesTouched = true
            }
        }

        if let removeNames = args["remove_exercises"] as? [String], !removeNames.isEmpty {
            let foldedRemoves = removeNames.map(foldCoachText).filter { !$0.isEmpty }
            workingExercises.removeAll { ex in
                let fn = foldCoachText(ex.name)
                return foldedRemoves.contains { rm in ex.id == rm || fn == rm || fn.contains(rm) }
            }
            exercisesTouched = true
        }

        if let ops = args["exercise_operations"] as? [[String: Any]], !ops.isEmpty {
            for opObj in ops {
                let op = foldCoachText((opObj["op"] as? String) ?? "")
                let exId = (opObj["exercise_id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let exName = ((opObj["exercise_name"] as? String) ?? (opObj["name"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)

                func findExerciseIndex() -> Int? {
                    if let id = exId, !id.isEmpty, let i = workingExercises.firstIndex(where: { $0.id == id }) { return i }
                    if let nm = exName, !nm.isEmpty {
                        let fn = foldCoachText(nm)
                        if let exact = workingExercises.firstIndex(where: { foldCoachText($0.name) == fn }) { return exact }
                        if let partial = workingExercises.firstIndex(where: { foldCoachText($0.name).contains(fn) || fn.contains(foldCoachText($0.name)) }) { return partial }
                    }
                    return nil
                }

                switch op {
                case "add_exercise", "anadir_ejercicio":
                    var synth = opObj
                    if synth["name"] == nil, let nm = exName { synth["name"] = nm }
                    if let parsed = parseWorkoutExerciseEntry(from: synth) {
                        workingExercises.append(parsed)
                        exercisesTouched = true
                    }

                case "remove_exercise", "eliminar_ejercicio":
                    if let idx = findExerciseIndex() {
                        workingExercises.remove(at: idx)
                        exercisesTouched = true
                    }

                case "rename_exercise", "renombrar_ejercicio":
                    if let idx = findExerciseIndex(),
                       let nn = (opObj["new_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !nn.isEmpty {
                        workingExercises[idx].name = nn
                        if opObj["muscles"] != nil || opObj["primary_muscle"] != nil {
                            workingExercises[idx].muscleBreakdown = parseMuscleBreakdown(from: opObj, fallbackExerciseName: nn)
                        }
                        exercisesTouched = true
                    }

                case "set_muscles", "asignar_musculos":
                    if let idx = findExerciseIndex() {
                        workingExercises[idx].muscleBreakdown = parseMuscleBreakdown(from: opObj, fallbackExerciseName: workingExercises[idx].name)
                        exercisesTouched = true
                    }

                case "add_sets", "anadir_series":
                    if let idx = findExerciseIndex() {
                        var m = workingExercises[idx].trackingMode
                        var newSets = parseSets(from: opObj, mode: &m)
                        if newSets.isEmpty, (opObj["reps"] != nil || opObj["weight_kg"] != nil || opObj["duration_sec"] != nil) {
                            var single = opObj
                            single["sets_count"] = 1
                            newSets = parseSets(from: single, mode: &m)
                        }
                        if !newSets.isEmpty {
                            workingExercises[idx].trackingMode = m
                            workingExercises[idx].sets.append(contentsOf: newSets)
                            exercisesTouched = true
                        }
                    } else if let nm = exName, !nm.isEmpty {
                        // Convenience: if user says "añade 3x10 de curl bíceps" and the exercise wasn't in the workout yet, add it!
                        var synth = opObj
                        synth["name"] = nm
                        if let parsed = parseWorkoutExerciseEntry(from: synth) {
                            workingExercises.append(parsed)
                            exercisesTouched = true
                        }
                    }

                case "replace_sets", "reemplazar_series":
                    if let idx = findExerciseIndex() {
                        var m = workingExercises[idx].trackingMode
                        let newSets = parseSets(from: opObj, mode: &m)
                        workingExercises[idx].trackingMode = m
                        workingExercises[idx].sets = newSets
                        exercisesTouched = true
                    }

                case "update_set", "editar_serie":
                    if let idx = findExerciseIndex(), !workingExercises[idx].sets.isEmpty {
                        let rawIdx = parseCoachInt(opObj["set_index"]) ?? -1
                        let sIdx: Int = (rawIdx <= 0) ? (workingExercises[idx].sets.count - 1) : (rawIdx - 1)
                        if workingExercises[idx].sets.indices.contains(sIdx) {
                            if let w = parseCoachNumber(opObj["weight_kg"] ?? opObj["peso_kg"]) {
                                workingExercises[idx].sets[sIdx].weightKg = max(0, (w * 2.0).rounded() / 2.0)
                            }
                            if let r = parseCoachInt(opObj["reps"]), r > 0 {
                                workingExercises[idx].sets[sIdx].reps = min(r, 500)
                                workingExercises[idx].sets[sIdx].durationSeconds = nil
                                workingExercises[idx].trackingMode = .reps
                            }
                            if let sec = parseCoachInt(opObj["duration_sec"] ?? opObj["duracion_seg"]), sec > 0 {
                                workingExercises[idx].sets[sIdx].durationSeconds = min(sec, 7200)
                                workingExercises[idx].sets[sIdx].reps = nil
                                workingExercises[idx].trackingMode = .time
                            }
                            if let sk = (opObj["set_kind"] as? String) ?? (opObj["tipo"] as? String) {
                                workingExercises[idx].sets[sIdx].setKind = parseSetKind(sk)
                            }
                            if let comp = parseCoachBool(opObj["completed"] ?? opObj["completada"]) {
                                workingExercises[idx].sets[sIdx].completed = comp
                            }
                            exercisesTouched = true
                        }
                    }

                case "remove_set", "eliminar_serie":
                    if let idx = findExerciseIndex(), !workingExercises[idx].sets.isEmpty {
                        let rawIdx = parseCoachInt(opObj["set_index"]) ?? -1
                        let sIdx: Int = (rawIdx <= 0) ? (workingExercises[idx].sets.count - 1) : (rawIdx - 1)
                        if workingExercises[idx].sets.indices.contains(sIdx) {
                            workingExercises[idx].sets.remove(at: sIdx)
                            exercisesTouched = true
                        }
                    }

                default:
                    break
                }
            }
        }

        // Explicit target muscle list override on the workout itself
        let explicitTargetMuscles: [String]? = {
            guard let rawM = args["target_muscles"] as? [String], !rawM.isEmpty else { return nil }
            var out: [String] = []
            for rm in rawM {
                if let resolved = GeminiCoachService.resolveMuscleKind(rm)?.rawValue, !out.contains(resolved) {
                    out.append(resolved)
                }
            }
            return out.isEmpty ? nil : out
        }()
        if let em = explicitTargetMuscles {
            edited.targetMuscles = em
        }

        if exercisesTouched && !workingExercises.isEmpty && edited.categoryLabel == "Actividad" {
            edited.categoryLabel = "Fuerza"
        }

        // Move between dates cleanly if `new_date_iso` changed
        if targetIso != sourceIso {
            if var oldDay = realHistory[sourceIso] {
                oldDay.workouts.removeAll { $0.id == original.id }
                realHistory[sourceIso] = oldDay
                recomputeWorkoutAndDayStrain(dateIso: sourceIso, mutatedWorkoutId: nil, persist: false)
            }
            if var rawOld = watchRawByDate[sourceIso] {
                rawOld.workouts.removeAll { $0.id == original.id }
                watchRawByDate[sourceIso] = rawOld
            }
            // Prevent HealthKit re-sync from resurrecting a duplicate on `sourceIso`, and keep `strengthLogs` dates aligned!
            if UUID(uuidString: original.id) != nil {
                deletedWorkoutIds.insert(original.id)
                if let sEp = original.startEpochSec {
                    let eEp = sEp + Int64(max(original.durationMin, 5) * 60)
                    deletedWorkoutExclusions[original.id] = DeletedWorkoutExclusion(
                        id: original.id,
                        dateIso: sourceIso,
                        startEpochSec: sEp,
                        endEpochSec: eEp
                    )
                }
                edited = EffortEventItem(
                    id: "moved_\(UUID().uuidString)",
                    title: edited.title,
                    timeRange: edited.timeRange,
                    durationMin: edited.durationMin,
                    avgHrBpm: edited.avgHrBpm,
                    strainScore: edited.strainScore,
                    strainPct: edited.strainPct,
                    categoryLabel: edited.categoryLabel,
                    kcal: edited.kcal,
                    distanceKm: edited.distanceKm,
                    elevationM: edited.elevationM,
                    dateIso: targetIso,
                    startEpochSec: edited.startEpochSec,
                    avgPowerW: edited.avgPowerW,
                    avgCadenceRpm: edited.avgCadenceRpm,
                    hrZoneMinutes6: edited.hrZoneMinutes6,
                    hrRecovery1MinBpm: edited.hrRecovery1MinBpm,
                    totalSets: edited.totalSets,
                    totalVolumeKg: edited.totalVolumeKg,
                    targetMuscles: edited.targetMuscles,
                    rpe: edited.rpe,
                    activeDurationSec: edited.activeDurationSec,
                    totalDurationSec: edited.totalDurationSec,
                    totalKcal: edited.totalKcal,
                    minHrBpm: edited.minHrBpm,
                    maxHrBpm: edited.maxHrBpm,
                    sourceName: edited.sourceName,
                    reflectionNote: edited.reflectionNote,
                    hrZoneSeconds6: edited.hrZoneSeconds6,
                    hrSamples: edited.hrSamples,
                    routePoints: edited.routePoints,
                    locationName: edited.locationName,
                    splits: edited.splits,
                    loggedExercises: edited.loggedExercises
                )
            } else {
                edited.dateIso = targetIso
            }
            for idx in strengthLogs.indices where strengthLogs[idx].workoutId == original.id {
                strengthLogs[idx].dateIso = targetIso
                strengthLogs[idx].workoutId = edited.id
            }
        }

        updateWorkout(edited, originalDateIso: targetIso)
        if exercisesTouched {
            saveWorkoutExercises(workoutId: edited.id, dateIso: targetIso, exercises: workingExercises)
            if let em = explicitTargetMuscles, var d = realHistory[targetIso],
               let idx = d.workouts.firstIndex(where: { $0.id == edited.id }) {
                var mergedM = d.workouts[idx].targetMuscles ?? []
                for m in em where !mergedM.contains(m) { mergedM.append(m) }
                d.workouts[idx].targetMuscles = mergedM
                realHistory[targetIso] = d
                persistState()
            }
        }

        let finalWk = activeHistory[targetIso]?.workouts.first(where: { $0.id == edited.id }) ?? edited
        var detailBits: [String] = ["\(finalWk.title) · \(finalWk.durationMin) min · \(finalWk.timeRange)"]
        if let exs = finalWk.loggedExercises, !exs.isEmpty {
            let setsCnt = finalWk.totalSets ?? exs.reduce(0) { $0 + $1.sets.count }
            detailBits.append("\(exs.count) ej. · \(setsCnt) series")
        }
        if let hr = attachedHr {
            detailBits.append("FC \(hr.avgHrBpm) ppm (\(hr.sourceLabel))")
        } else if finalWk.avgHrBpm > 0 {
            detailBits.append("FC \(finalWk.avgHrBpm) ppm")
        }

        let action = CoachAppliedAction(
            id: UUID().uuidString,
            icon: (finalWk.loggedExercises?.isEmpty == false) ? "dumbbell.fill" : "figure.run",
            badgeColorHex: 0x6E95F5,
            title: "Entreno actualizado",
            detail: detailBits.joined(separator: " · "),
            undoPayload: .restoreEditedWorkout(
                previousWorkout: original,
                previousDateIso: sourceIso,
                movedToDateIso: targetIso != sourceIso ? targetIso : nil,
                previousStrengthLogs: previousStrengthLogsForWorkout
            ),
            openedWorkoutId: finalWk.id,
            openedWorkoutDateIso: targetIso
        )

        var resp: [String: Any] = [
            "ok": true,
            "workout_id": finalWk.id,
            "date_iso": targetIso,
            "title": finalWk.title,
            "time_range": finalWk.timeRange,
            "duration_min": finalWk.durationMin,
            "kcal": finalWk.kcal,
            "strain_21": finalWk.strainScore,
            "strain_pct": finalWk.strainPct,
            "day_strain_pct": activeHistory[targetIso]?.strainPct ?? 0,
            "exercises_count": finalWk.loggedExercises?.count ?? 0,
            "total_sets": finalWk.totalSets ?? 0,
            "total_volume_kg": finalWk.totalVolumeKg ?? 0,
            "target_muscles": finalWk.targetMuscles ?? [],
            "hr_attached": attachedHr != nil
        ]
        if let hr = attachedHr {
            resp["avg_hr_bpm"] = hr.avgHrBpm
            resp["max_hr_bpm"] = hr.maxHrBpm
            resp["hr_samples_count"] = hr.hrSamples.count
            resp["hr_source"] = hr.sourceLabel
        } else if requestedHrAttach == true {
            resp["hr_note"] = "No había muestras reales de FC registradas en esa franja horaria."
        }
        return (encodeToolResponse(resp), action)
    }

    // MARK: - 7. Master App Configuration & Personalization Tool (`configure_app_settings`)

    func captureCoachAppSettingsSnapshot() -> CoachAppSettingsSnapshot {
        CoachAppSettingsSnapshot(
            isDarkMode: isDarkModeActive,
            visibleTabs: MainTab.allCases.filter { visibleTabs.contains($0) },
            homeLayout: homeLayout,
            userProfile: userProfile,
            globalGoalMode: globalGoalMode,
            sleepGoalPct: sleepGoalPct,
            autoDeloadModeActive: autoDeloadModeActive,
            dynamicStrainNutritionEnabled: dynamicStrainNutritionEnabled,
            customNutritionGoals: customNutritionGoals,
            coachPersonalityTone: coachPersonalityTone,
            coachDetailLevel: coachDetailLevel,
            coachAIEngine: coachAIEngine,
            coachAutoMemoryMode: coachAutoMemoryMode,
            voiceReadoutAutoEnabled: voiceReadoutAutoEnabled,
            redactPIIFromAI: redactPIIFromAI,
            hideAiMessages: hideAiMessages,
            dualSensorFusionMode: dualSensorFusionMode,
            autoSensorModeSwitchingEnabled: autoSensorModeSwitchingEnabled,
            hrvCalculationMethod: hrvCalculationMethod,
            useMindfulMorningHrv: useMindfulMorningHrv,
            whoopWearPlacementMode: whoopWearPlacementMode,
            whoopBroadcastHrEnabled: whoopBroadcastHrEnabled,
            whoopFirmwareAlarmSyncEnabled: whoopFirmwareAlarmSyncEnabled,
            whoopWorkoutHapticsEnabled: whoopWorkoutHapticsEnabled,
            whoopCircadianDlmoHapticEnabled: whoopCircadianDlmoHapticEnabled,
            smartAlarmEnabled: smartAlarmEnabled,
            notificationSettings: notificationSettings,
            hiddenJournalHabitIds: Array(hiddenJournalHabitIds).sorted(),
            enabledExtraJournalHabitIds: Array(enabledExtraJournalHabitIds).sorted(),
            weatherCityName: weatherCityName,
            calendarSyncEnabled: calendarSyncEnabled,
            calendarPrivacyMode: calendarPrivacyMode,
            calendarAllowCoachWrites: calendarAllowCoachWrites,
            cycleTrackingSettings: cycleTrackingSettings
        )
    }

    func restoreCoachAppSettingsSnapshot(_ snap: CoachAppSettingsSnapshot) {
        if isDarkModeActive != snap.isDarkMode { setDarkMode(snap.isDarkMode) }
        visibleTabs = snap.visibleTabs.isEmpty ? Set(MainTab.allCases) : Set(snap.visibleTabs)
        homeLayout = snap.homeLayout
        if userProfile != snap.userProfile { updateProfile(snap.userProfile) }
        if globalGoalMode != snap.globalGoalMode { setGlobalGoalMode(snap.globalGoalMode) }
        if sleepGoalPct != snap.sleepGoalPct { setSleepGoalPct(snap.sleepGoalPct) }
        if autoDeloadModeActive != snap.autoDeloadModeActive { toggleAutoDeloadMode(snap.autoDeloadModeActive) }
        if dynamicStrainNutritionEnabled != snap.dynamicStrainNutritionEnabled {
            setDynamicStrainNutrition(enabled: snap.dynamicStrainNutritionEnabled)
        }
        if customNutritionGoals != snap.customNutritionGoals { updateNutritionGoals(snap.customNutritionGoals) }
        if coachPersonalityTone != snap.coachPersonalityTone || coachDetailLevel != snap.coachDetailLevel {
            setCoachPersonality(tone: snap.coachPersonalityTone, detail: snap.coachDetailLevel)
        }
        if coachAIEngine != snap.coachAIEngine { setCoachAIEngine(snap.coachAIEngine) }
        if coachAutoMemoryMode != snap.coachAutoMemoryMode { setCoachAutoMemoryMode(snap.coachAutoMemoryMode) }
        voiceReadoutAutoEnabled = snap.voiceReadoutAutoEnabled
        if redactPIIFromAI != snap.redactPIIFromAI {
            updateAIPrivacySettings(cloudAIEnabled: cloudAIEnabled, allowKeylessFallback: allowKeylessAIFallback, redactPII: snap.redactPIIFromAI)
        }
        if let prevHideAi = snap.hideAiMessages, hideAiMessages != prevHideAi {
            setHideAiMessages(prevHideAi)
        }
        if autoSensorModeSwitchingEnabled != snap.autoSensorModeSwitchingEnabled {
            setAutoSensorModeSwitching(snap.autoSensorModeSwitchingEnabled)
        }
        if dualSensorFusionMode != snap.dualSensorFusionMode {
            setDualSensorFusionMode(snap.dualSensorFusionMode, userInitiated: true)
        }
        if hrvCalculationMethod != snap.hrvCalculationMethod {
            setHRVCalculationMethod(snap.hrvCalculationMethod)
        }
        if useMindfulMorningHrv != snap.useMindfulMorningHrv {
            setUseMindfulMorningHrv(snap.useMindfulMorningHrv)
        }
        if whoopWearPlacementMode != snap.whoopWearPlacementMode {
            setWhoopWearPlacementMode(snap.whoopWearPlacementMode)
        }
        if whoopBroadcastHrEnabled != snap.whoopBroadcastHrEnabled { setWhoopBroadcastHr(snap.whoopBroadcastHrEnabled) }
        if whoopFirmwareAlarmSyncEnabled != snap.whoopFirmwareAlarmSyncEnabled { setWhoopFirmwareAlarmSync(snap.whoopFirmwareAlarmSyncEnabled) }
        if whoopWorkoutHapticsEnabled != snap.whoopWorkoutHapticsEnabled { setWhoopWorkoutHaptics(snap.whoopWorkoutHapticsEnabled) }
        if whoopCircadianDlmoHapticEnabled != snap.whoopCircadianDlmoHapticEnabled { setWhoopCircadianDlmoHaptic(snap.whoopCircadianDlmoHapticEnabled) }
        if smartAlarmEnabled != snap.smartAlarmEnabled { setSmartAlarmEnabled(snap.smartAlarmEnabled, promptPermission: false) }
        if notificationSettings != snap.notificationSettings { updateNotificationSettings(snap.notificationSettings, promptPermission: false) }
        hiddenJournalHabitIds = Set(snap.hiddenJournalHabitIds)
        if let prevExtra = snap.enabledExtraJournalHabitIds {
            enabledExtraJournalHabitIds = Set(prevExtra)
        }
        if weatherCityName != snap.weatherCityName { updateWeatherCity(snap.weatherCityName) }
        calendarSyncEnabled = snap.calendarSyncEnabled
        if calendarPrivacyMode != snap.calendarPrivacyMode { setCalendarPrivacyMode(snap.calendarPrivacyMode) }
        if calendarAllowCoachWrites != snap.calendarAllowCoachWrites { setCalendarAllowCoachWrites(snap.calendarAllowCoachWrites) }
        if cycleTrackingSettings != snap.cycleTrackingSettings { updateCycleTrackingSettings(snap.cycleTrackingSettings) }
        dataRevision += 1
        persistState()
        publishWidgetSnapshot(triggerReload: true, forceReload: false)
        pushWatchSnapshotNow(force: true)
    }

    func executeCoachConfigureAppSettings(args: [String: Any]) -> (responseJson: String, appliedAction: CoachAppliedAction?) {
        func str(_ k: String) -> String? {
            (args[k] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let prevSnapshot = captureCoachAppSettingsSnapshot()
        var changes: [String] = []
        var needsReconcile = false

        // 1. Appearance & Navigation Tabs
        if let dark = parseCoachBool(args["dark_mode"]) {
            setDarkMode(dark)
            changes.append(dark ? "Modo oscuro" : "Modo claro")
        }

        func matchTab(_ raw: String) -> MainTab? {
            let f = foldCoachText(raw)
            if f.contains("inicio") || f == "hoy" || f == "home" { return .hoy }
            if f.contains("diario") || f.contains("journal") { return .diario }
            if f.contains("fitness") || f.contains("entreno") { return .fitness }
            if f.contains("biolog") || f.contains("salud") { return .biologia }
            if f.contains("amig") || f.contains("social") || f.contains("grupo") || f.contains("reto") { return .amigos }
            return nil
        }

        if let tabNames = args["visible_tabs"] as? [String], !tabNames.isEmpty {
            let resolved = Set(tabNames.compactMap(matchTab))
            if !resolved.isEmpty {
                visibleTabs = resolved
                let labels = MainTab.allCases.filter { resolved.contains($0) }.map(\.label).joined(separator: ", ")
                changes.append("Pestañas: \(labels)")
            }
        }
        if let showTabs = args["show_tabs"] as? [String] {
            for t in showTabs.compactMap(matchTab) {
                visibleTabs.insert(t)
                changes.append("Mostrar pestaña \(t.label)")
            }
        }
        if let hideTabs = args["hide_tabs"] as? [String] {
            for t in hideTabs.compactMap(matchTab) where visibleTabs.contains(t) && visibleTabs.count > 1 {
                visibleTabs.remove(t)
                changes.append("Ocultar pestaña \(t.label)")
            }
        }

        // 2. Home Screen Layout & Health Monitor Customization
        func matchHomeSection(_ raw: String) -> HomeSectionKind? {
            let f = foldCoachText(raw)
            if f.contains("agenda") || f.contains("calendari") || f.contains("evento") { return .calendarAgenda }
            if f.contains("reloj") || f.contains("biologic") || f.contains("circadian") || f.contains("dlmo") { return .circadianClock }
            if f.contains("anillo") || f.contains("hero") || f.contains("principal") { return .heroRings }
            if f.contains("mental") || f.contains("fisic") || f.contains("no metabol") { return .mentalPhysicalStress }
            if f.contains("estres") || f.contains("energ") || f.contains("bateria") { return .stressEnergy }
            if f.contains("frecuencia") || f.contains("pulso") || f.contains("ritmo cardiac") || f.contains("heart") { return .heartRate }
            if f.contains("monitor") || f.contains("vital") || f.contains("salud") { return .healthMonitor }
            if f.contains("carga") || f.contains("cardio") { return .cardioLoad }
            if f.contains("nutric") || f.contains("comida") { return .nutrition }
            if f.contains("seman") || f.contains("resumen") { return .weeklyReview }
            if f.contains("activ") || f.contains("recient") || f.contains("entreno") { return .recentActivity }
            return HomeSectionKind.allCases.first { foldCoachText($0.rawValue).contains(f) }
        }

        func matchHealthMetric(_ raw: String) -> HealthMetricKind? {
            let f = foldCoachText(raw)
            if f == "fr" || f.contains("respir") { return .respiratoryRate }
            if f == "fcr" || f.contains("reposo") || f == "rhr" { return .restingHeartRate }
            if f == "vfc" || f == "hrv" || f.contains("variabil") { return .hrv }
            if f.contains("spo2") || f.contains("oxigen") { return .oxygenSaturation }
            if f.contains("temp") { return .wristTemperature }
            if f.contains("sueno") || f.contains("sleep") { return .sleepDuration }
            return nil
        }

        if parseCoachBool(args["reset_home_layout"]) == true {
            homeLayout = HomeLayoutPreferences()
            changes.append("Inicio restablecido por defecto")
        }
        if let compact = parseCoachBool(args["home_compact_mode"]) {
            homeLayout.isCompactMode = compact
            changes.append(compact ? "Inicio compacto" : "Inicio estándar")
        }
        if let orderRaw = args["home_section_order"] as? [String], !orderRaw.isEmpty {
            var newOrder: [HomeSectionKind] = []
            for s in orderRaw {
                if let k = matchHomeSection(s), !newOrder.contains(k) { newOrder.append(k) }
            }
            for k in HomeSectionKind.allCases where !newOrder.contains(k) { newOrder.append(k) }
            if !newOrder.isEmpty {
                homeLayout.sectionOrder = newOrder
                changes.append("Orden de Inicio actualizado")
            }
        }
        if let showSecs = args["show_home_sections"] as? [String] {
            let matched = showSecs.compactMap(matchHomeSection)
            for k in matched { homeLayout.hiddenSections.removeAll { $0 == k } }
            if !matched.isEmpty { changes.append("Mostrar en Inicio: \(matched.map(\.rawValue).joined(separator: ", "))") }
        }
        if let hideSecs = args["hide_home_sections"] as? [String] {
            let matched = hideSecs.compactMap(matchHomeSection)
            var hiddenApplied: [String] = []
            for k in matched where !homeLayout.hiddenSections.contains(k) {
                let remainingVisible = HomeSectionKind.allCases.filter { !homeLayout.hiddenSections.contains($0) }.count
                if remainingVisible > 1 {
                    homeLayout.hiddenSections.append(k)
                    hiddenApplied.append(k.rawValue)
                }
            }
            if !hiddenApplied.isEmpty { changes.append("Ocultar en Inicio: \(hiddenApplied.joined(separator: ", "))") }
        }
        if let showMetrics = args["show_health_metrics"] as? [String] {
            let matched = showMetrics.compactMap(matchHealthMetric)
            for k in matched { homeLayout.hiddenHealthMetrics.removeAll { $0 == k } }
            if !matched.isEmpty { changes.append("Monitor visible: \(matched.map(\.title).joined(separator: ", "))") }
        }
        if let hideMetrics = args["hide_health_metrics"] as? [String] {
            let matched = hideMetrics.compactMap(matchHealthMetric)
            var hiddenApplied: [String] = []
            for k in matched where !homeLayout.hiddenHealthMetrics.contains(k) {
                let remainingVisible = HealthMetricKind.allCases.filter { !homeLayout.hiddenHealthMetrics.contains($0) }.count
                if remainingVisible > 1 {
                    homeLayout.hiddenHealthMetrics.append(k)
                    hiddenApplied.append(k.title)
                }
            }
            if !hiddenApplied.isEmpty { changes.append("Oculto en Monitor: \(hiddenApplied.joined(separator: ", "))") }
        }

        // 3. User Profile & Physiology Calibration
        var prof = userProfile
        var profileChanged = false
        if let fn = str("first_name"), !fn.isEmpty { prof.userName = fn; profileChanged = true; changes.append("Nombre: \(fn)") }
        if let ln = str("last_name") { prof.lastName = ln; profileChanged = true; changes.append("Apellidos actualizados") }
        if let bdRaw = str("birth_date_iso"), let bdIso = parseStrictCoachDateIso(bdRaw), let bd = AppFormatters.parseIsoDay(bdIso) {
            prof.setBirthDate(bd)
            profileChanged = true
            changes.append("Nacimiento: \(bdIso)")
        } else if let age = parseCoachNumber(args["age_years"]), (13.0...99.0).contains(age) {
            prof.ageYears = age
            prof.birthDateIso = nil
            profileChanged = true
            changes.append("Edad: \(Int(age.rounded())) años")
        }
        if let sexRaw = str("sex"), !sexRaw.isEmpty {
            let sf = foldCoachText(sexRaw)
            if sf.contains("mujer") || sf.contains("femen") || sf == "female" {
                prof.sex = .female; profileChanged = true; changes.append("Sexo: Mujer")
            } else if sf.contains("no bin") || sf.contains("non") {
                prof.sex = .nonBinary; profileChanged = true; changes.append("Sexo: No binario")
            } else if sf.contains("hombre") || sf.contains("mascul") || sf == "male" {
                prof.sex = .male; profileChanged = true; changes.append("Sexo: Hombre")
            }
        }
        if let w = parseCoachNumber(args["weight_kg"]), (25.0...280.0).contains(w) {
            prof.weightKg = AppleHealthExportImporter.round1(w)
            profileChanged = true
            changes.append(String(format: "Peso perfil: %.1f kg", locale: AppFormatters.esLocale, prof.weightKg))
        }
        if let h = parseCoachNumber(args["height_cm"]), (110.0...235.0).contains(h) {
            prof.heightCm = AppleHealthExportImporter.round1(h)
            profileChanged = true
            changes.append("Altura: \(Int(h.rounded())) cm")
        }
        if let bf = parseCoachNumber(args["body_fat_pct"]), (3.0...65.0).contains(bf) {
            prof.bodyFatPct = AppleHealthExportImporter.round1(bf)
            profileChanged = true
            changes.append(String(format: "Grasa perfil: %.1f%%", locale: AppFormatters.esLocale, bf))
        }
        if let rhrCal = parseCoachNumber(args["resting_hr_calibration_bpm"]), (32.0...110.0).contains(rhrCal) {
            prof.restingHrCalibrationBpm = AppleHealthExportImporter.round1(rhrCal)
            profileChanged = true
            changes.append("FCR calibración: \(Int(rhrCal.rounded())) ppm")
        }
        if let hrvCal = parseCoachNumber(args["hrv_calibration_ms"]), (10.0...250.0).contains(hrvCal) {
            prof.hrvCalibrationMs = AppleHealthExportImporter.round1(hrvCal)
            profileChanged = true
            changes.append("VFC calibración: \(Int(hrvCal.rounded())) ms")
        }
        if profileChanged {
            updateProfile(prof)
        }

        // 4. Goals, Sleep Mode & Nutrition
        if let gmRaw = str("global_goal_mode"), !gmRaw.isEmpty {
            let gmf = foldCoachText(gmRaw)
            if let matched = GlobalGoalMode.allCases.first(where: { foldCoachText($0.rawValue).contains(gmf) || gmf.contains(foldCoachText($0.rawValue)) }) {
                setGlobalGoalMode(matched)
                changes.append("Modo \(matched.emoji) \(matched.rawValue)")
            }
        }
        if let sp = parseCoachInt(args["sleep_goal_pct"]), [70, 85, 100].contains(sp) {
            setSleepGoalPct(sp)
            changes.append("Objetivo sueño: \(sp)%")
        }
        if let dl = parseCoachBool(args["auto_deload"]) {
            toggleAutoDeloadMode(dl)
            changes.append(dl ? "Semana de descarga ON" : "Semana de descarga OFF")
        }
        if let dynNut = parseCoachBool(args["dynamic_strain_nutrition"]) {
            setDynamicStrainNutrition(enabled: dynNut)
            changes.append(dynNut ? "Nutrición dinámica ON" : "Nutrición dinámica OFF")
        }
        var nutGoals = customNutritionGoals
        var nutChanged = false
        if let c = parseCoachInt(args["nutrition_calories_kcal"]), (900...7000).contains(c) { nutGoals.caloriesKcal = c; nutChanged = true }
        if let p = parseCoachInt(args["nutrition_protein_g"]), (30...450).contains(p) { nutGoals.proteinG = p; nutChanged = true }
        if let cb = parseCoachInt(args["nutrition_carbs_g"]), (20...800).contains(cb) { nutGoals.carbsG = cb; nutChanged = true }
        if let f = parseCoachInt(args["nutrition_fat_g"]), (20...300).contains(f) { nutGoals.fatG = f; nutChanged = true }
        if nutChanged {
            updateNutritionGoals(nutGoals)
            let eff = effectiveNutritionGoals
            changes.append("Macros: \(eff.kcal) kcal · \(eff.proteinG)P/\(eff.carbsG)C/\(eff.fatG)G")
        }

        // 5. AI Coach Personality, Detail, Engine, Memory, Voice & Privacy
        var nextTone = coachPersonalityTone
        var nextDetail = coachDetailLevel
        var coachStyleChanged = false
        if let tRaw = str("coach_tone"), !tRaw.isEmpty {
            let tf = foldCoachText(tRaw)
            if let matched = CoachPersonalityTone.allCases.first(where: { foldCoachText($0.rawValue).contains(tf) || tf.contains(foldCoachText($0.rawValue)) }) {
                nextTone = matched
                coachStyleChanged = true
                changes.append("Tono Coach: \(matched.rawValue)")
            }
        }
        if let dRaw = str("coach_detail_level"), !dRaw.isEmpty {
            let df = foldCoachText(dRaw)
            if let matched = CoachDetailLevel.allCases.first(where: { foldCoachText($0.rawValue).contains(df) || df.contains(foldCoachText($0.rawValue)) }) {
                nextDetail = matched
                coachStyleChanged = true
                changes.append("Detalle Coach: \(matched.rawValue)")
            }
        }
        if coachStyleChanged {
            setCoachPersonality(tone: nextTone, detail: nextDetail)
        }
        var securityBlockedNotes: [String] = []
        if let engRaw = str("coach_ai_engine"), !engRaw.isEmpty {
            let ef = foldCoachText(engRaw)
            let matched: CoachAIEngine? = {
                if ef.contains("gemini") { return .gemini }
                if ef.contains("hibrid") || ef.contains("hybrid") { return .hybrid }
                if ef.contains("apple") || ef.contains("local") { return .appleIntelligence }
                return nil
            }()
            if let eng = matched {
                if AppSecurityGuard.isCoachAllowedToChangeAIEngine(current: coachAIEngine, requested: eng) {
                    setCoachAIEngine(eng)
                    changes.append("Motor IA: \(eng.shortTitle)")
                } else {
                    securityBlockedNotes.append("Por seguridad, cambiar de IA local a la nube solo puede hacerse manualmente desde Ajustes → Inteligencia Artificial.")
                }
            }
        }
        if let memRaw = str("coach_auto_memory_mode"), !memRaw.isEmpty {
            let mf = foldCoachText(memRaw)
            let matched: CoachAutoMemoryMode? = {
                if mf.contains("auto") { return .automatic }
                if mf.contains("pregunt") || mf.contains("ask") { return .askBeforeSaving }
                if mf.contains("off") || mf.contains("desact") || mf.contains("manual") { return .off }
                return nil
            }()
            if let mode = matched {
                if AppSecurityGuard.isCoachAllowedToChangeAutoMemoryMode(current: coachAutoMemoryMode, requested: mode) {
                    setCoachAutoMemoryMode(mode)
                    changes.append("Memoria IA: \(mode.displayName)")
                } else {
                    securityBlockedNotes.append("Por seguridad, activar la captura automática de memoria solo puede hacerse manualmente desde Ajustes → Inteligencia Artificial.")
                }
            }
        }
        if let voice = parseCoachBool(args["voice_readout_auto"]) {
            voiceReadoutAutoEnabled = voice
            changes.append(voice ? "Lectura en voz alta ON" : "Lectura en voz alta OFF")
        }
        if let redact = parseCoachBool(args["redact_pii_from_ai"]) {
            if AppSecurityGuard.isCoachAllowedToChangeRedaction(currentRedactPII: redactPIIFromAI, requestedRedactPII: redact) {
                updateAIPrivacySettings(cloudAIEnabled: cloudAIEnabled, allowKeylessFallback: allowKeylessAIFallback, redactPII: redact)
                changes.append(redact ? "Privacidad PII máxima ON" : "Privacidad PII máxima OFF")
            } else {
                securityBlockedNotes.append("Por seguridad, desactivar «Ocultar datos personales (PII)» solo puede hacerse manualmente desde Ajustes → Inteligencia Artificial.")
            }
        }
        if let hideMsgs = parseCoachBool(args["hide_ai_messages"]) {
            setHideAiMessages(hideMsgs)
            changes.append(hideMsgs ? "Mensajes automáticos de IA ocultos" : "Mensajes automáticos de IA visibles")
        }

        // 6. Sensors, Dual Fusion, HRV Method & WHOOP Hardware Settings
        if let autoSwitch = parseCoachBool(args["auto_sensor_mode_switching"]) {
            setAutoSensorModeSwitching(autoSwitch)
            changes.append(autoSwitch ? "Cambio auto sensor ON" : "Cambio auto sensor OFF")
        }
        if let fRaw = str("dual_sensor_fusion_mode"), !fRaw.isEmpty {
            let ff = foldCoachText(fRaw)
            let matched: DualSensorFusionMode? = {
                if ff.contains("whoop") { return .whoopPrimary }
                if ff.contains("watch") || ff.contains("apple") { return .appleWatchPrimary }
                if ff.contains("auto") || ff.contains("dual") || ff.contains("mejor") { return .autoBestOfBoth }
                return nil
            }()
            if let mode = matched {
                setDualSensorFusionMode(mode, userInitiated: true)
                changes.append("Fusión sensores: \(mode.displayName)")
            }
        }
        if let hrvRaw = str("hrv_calculation_method"), !hrvRaw.isEmpty {
            let hf = foldCoachText(hrvRaw)
            let matched: HRVCalculationMethod? = {
                if hf.contains("estandar") || hf.contains("nativo") || hf.contains("apple") || hf.contains("salud") || hf.contains("sdnn") { return .appleHealth }
                if hf.contains("rendimiento") || hf.contains("profund") || hf.contains("sws") || hf.contains("reactiv") || hf.contains("deport") || hf.contains("whoop") { return .whoop }
                if hf.contains("equilibr") || hf.contains("noche") || hf.contains("sueno completo") || hf.contains("bevel") || hf.contains("improving") || hf.contains("rmssd") { return .bevel }
                return nil
            }()
            if let method = matched {
                setHRVCalculationMethod(method)
                changes.append("Protocolo VFC: \(AppDistributionChannel.displayName(for: method))")
            }
        }
        if let mindful = parseCoachBool(args["use_mindful_morning_hrv"]) {
            setUseMindfulMorningHrv(mindful)
            changes.append(mindful ? "VFC Mindfulness matutina ON" : "VFC Mindfulness matutina OFF")
        }
        if let placeRaw = str("whoop_wear_placement"), !placeRaw.isEmpty {
            let pf = foldCoachText(placeRaw)
            let matched: WhoopWearPlacementMode? = {
                if pf.contains("bicep") || pf.contains("brazo") { return .bicep }
                if pf.contains("munec") || pf.contains("wrist") { return .wrist }
                if pf.contains("auto") { return .auto }
                return nil
            }()
            if let pm = matched {
                setWhoopWearPlacementMode(pm)
                changes.append("Ubicación WHOOP: \(pm.displayName)")
            }
        }
        if let bHr = parseCoachBool(args["whoop_broadcast_hr"]) {
            setWhoopBroadcastHr(bHr)
            changes.append(bHr ? "WHOOP Broadcast FC ON" : "WHOOP Broadcast FC OFF")
        }
        if let wAlarm = parseCoachBool(args["whoop_firmware_alarm_sync"]) {
            setWhoopFirmwareAlarmSync(wAlarm)
            changes.append(wAlarm ? "Alarma WHOOP ON" : "Alarma WHOOP OFF")
        }
        if let wHap = parseCoachBool(args["whoop_workout_haptics"]) {
            setWhoopWorkoutHaptics(wHap)
            changes.append(wHap ? "Háptica entreno WHOOP ON" : "Háptica entreno WHOOP OFF")
        }
        if let wDlmo = parseCoachBool(args["whoop_circadian_dlmo_haptic"]) {
            setWhoopCircadianDlmoHaptic(wDlmo)
            changes.append(wDlmo ? "Aviso DLMO WHOOP ON" : "Aviso DLMO WHOOP OFF")
        }

        // 7. Smart Alarm, Notifications, Naps & Auto-Workout Detection
        if let saEn = parseCoachBool(args["smart_alarm_enabled"]) {
            setSmartAlarmEnabled(saEn, promptPermission: true)
            changes.append(saEn ? "Alarma inteligente ON" : "Alarma inteligente OFF")
        }
        var notif = notificationSettings
        var notifChanged = false
        if let saTime = normalizeCoachHHmm(str("smart_alarm_time_hhmm")) {
            let parts = saTime.split(separator: ":")
            if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
                notif.smartAlarmHour = h
                notif.smartAlarmMinute = m
                notifChanged = true
                changes.append("Alarma: \(saTime)")
            }
        }
        if let saWin = parseCoachInt(args["smart_alarm_window_min"]), (0...30).contains(saWin) {
            notif.smartAlarmWindowMinutes = saWin
            notifChanged = true
            changes.append("Ventana alarma: \(saWin) min")
        }
        if let saModeRaw = str("smart_alarm_mode"), !saModeRaw.isEmpty {
            let mf = foldCoachText(saModeRaw)
            if mf.contains("liger") || mf.contains("light") { notif.smartAlarmMode = .lightSleep; notifChanged = true; changes.append("Modo alarma: Sueño ligero") }
            else if mf.contains("meta") || mf.contains("goal") || mf.contains("sueno") { notif.smartAlarmMode = .sleepGoal; notifChanged = true; changes.append("Modo alarma: Meta de sueño") }
            else if mf.contains("exact") || mf.contains("fija") { notif.smartAlarmMode = .exactTime; notifChanged = true; changes.append("Modo alarma: Hora exacta") }
        }
        if let saHapRaw = str("smart_alarm_haptic_profile"), !saHapRaw.isEmpty {
            let hf = foldCoachText(saHapRaw)
            if hf.contains("progres") || hf.contains("gentle") || hf.contains("ramp") { notif.smartAlarmHapticProfile = .gentleRamp; notifChanged = true; changes.append("Vibración alarma: Progresiva") }
            else if hf.contains("suav") || hf.contains("soft") { notif.smartAlarmHapticProfile = .soft; notifChanged = true; changes.append("Vibración alarma: Suave") }
            else if hf.contains("medi") || hf.contains("stand") { notif.smartAlarmHapticProfile = .standard; notifChanged = true; changes.append("Vibración alarma: Media") }
            else if hf.contains("intens") || hf.contains("fuerte") || hf.contains("strong") { notif.smartAlarmHapticProfile = .strong; notifChanged = true; changes.append("Vibración alarma: Intensa") }
        }
        if let rawDays = args["smart_alarm_weekdays"] as? [Any] {
            var parsedDays: [Int] = []
            for d in rawDays {
                if let n = parseCoachInt(d), (1...7).contains(n), !parsedDays.contains(n) {
                    parsedDays.append(n)
                } else if let s = d as? String {
                    let df = foldCoachText(s)
                    let code: Int? = {
                        if df.hasPrefix("dom") || df.hasPrefix("sun") { return 1 }
                        if df.hasPrefix("lun") || df.hasPrefix("mon") { return 2 }
                        if df.hasPrefix("mar") || df.hasPrefix("tue") { return 3 }
                        if df.hasPrefix("mie") || df.hasPrefix("wed") { return 4 }
                        if df.hasPrefix("jue") || df.hasPrefix("thu") { return 5 }
                        if df.hasPrefix("vie") || df.hasPrefix("fri") { return 6 }
                        if df.hasPrefix("sab") || df.hasPrefix("sat") { return 7 }
                        return nil
                    }()
                    if let c = code, !parsedDays.contains(c) { parsedDays.append(c) }
                }
            }
            notif.smartAlarmWeekdays = parsedDays.sorted()
            notifChanged = true
            changes.append(parsedDays.isEmpty ? "Alarma: todos los días" : "Días alarma actualizados")
        }
        if let snooze = parseCoachInt(args["smart_alarm_snooze_min"]), (1...20).contains(snooze) {
            notif.smartAlarmSnoozeMinutes = snooze
            notifChanged = true
            changes.append("Posponer alarma: \(snooze) min")
        }
        if let bSound = parseCoachBool(args["smart_alarm_backup_sound"]) {
            notif.smartAlarmBackupSoundEnabled = bSound
            notifChanged = true
            changes.append(bSound ? "Sonido respaldo alarma ON" : "Sonido respaldo alarma OFF")
        }
        if let helioAlarm = parseCoachBool(args["helio_smart_alarm_enabled"]) {
            notif.helioSmartAlarmEnabled = helioAlarm
            if !helioAlarm {
                helioSmartAlarmDetector = nil
                helioSmartAlarmScheduleKey = nil
                helioSmartAlarmPreWindowHrs = []
            }
            notifChanged = true
            changes.append(helioAlarm ? "Alarma inteligente Helio ON" : "Alarma inteligente Helio OFF")
        }
        if let jrEn = parseCoachBool(args["journal_reminder_enabled"]) {
            notif.journalReminderEnabled = jrEn
            notifChanged = true
            changes.append(jrEn ? "Recordatorio Diario ON" : "Recordatorio Diario OFF")
        }
        if let jrTime = normalizeCoachHHmm(str("journal_reminder_time_hhmm")) {
            let parts = jrTime.split(separator: ":")
            if parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]) {
                notif.journalReminderHour = h
                notif.journalReminderMinute = m
                notif.journalReminderEnabled = true
                notifChanged = true
                changes.append("Recordatorio Diario: \(jrTime)")
            }
        }
        if let brEn = parseCoachBool(args["bedtime_reminder_enabled"]) {
            notif.bedtimeReminderEnabled = brEn
            notifChanged = true
            changes.append(brEn ? "Aviso acostarse ON" : "Aviso acostarse OFF")
        }
        if let brLead = parseCoachInt(args["bedtime_lead_min"]), (10...120).contains(brLead) {
            notif.bedtimeLeadMinutes = brLead
            notifChanged = true
            changes.append("Aviso acostarse: \(brLead) min antes")
        }
        if let napAuto = parseCoachBool(args["auto_nap_detection"]) {
            notif.autoNapDetectionEnabled = napAuto
            notifChanged = true
            needsReconcile = true
            changes.append(napAuto ? "Detección siestas ON" : "Detección siestas OFF")
        }
        if let napNotif = parseCoachBool(args["nap_notification_enabled"]) {
            notif.napDetectionNotificationEnabled = napNotif
            notifChanged = true
            changes.append(napNotif ? "Aviso siestas ON" : "Aviso siestas OFF")
        }
        if let napConf = parseCoachBool(args["require_nap_confirmation"]) {
            notif.requireNapConfirmation = napConf
            notifChanged = true
            needsReconcile = true
            changes.append(napConf ? "Confirmar siestas ON" : "Confirmar siestas OFF")
        }
        if let autoWhoopWk = parseCoachBool(args["auto_whoop_workout_detection"]) {
            notif.autoWhoopWorkoutDetectionEnabled = autoWhoopWk
            notifChanged = true
            needsReconcile = true
            changes.append(autoWhoopWk ? "Auto-entrenos WHOOP ON" : "Auto-entrenos WHOOP OFF")
        }
        if let wkDoneNotif = parseCoachBool(args["workout_finished_notification"]) {
            notif.workoutFinishedNotificationEnabled = wkDoneNotif
            notifChanged = true
            changes.append(wkDoneNotif ? "Aviso fin de entreno ON" : "Aviso fin de entreno OFF")
        }
        if notifChanged {
            updateNotificationSettings(notif, promptPermission: true)
            pushWatchSnapshotNow(force: true)
        }

        // 8. Journal Habit Visibility, Weather, Calendar & Cycle Tracking
        let allSpecs = allCatalogAndCustomEntries.filter { !$0.isAuto }
        func resolveHabitId(_ raw: String) -> (id: String, title: String)? {
            let rf = foldCoachText(raw)
            if let exact = allSpecs.first(where: { foldCoachText($0.id) == rf || foldCoachText($0.title) == rf }) {
                return (exact.id, exact.title)
            }
            if let partial = allSpecs.first(where: { foldCoachText($0.title).contains(rf) || rf.contains(foldCoachText($0.title)) }) {
                return (partial.id, partial.title)
            }
            return nil
        }
        if let hideHabits = args["hide_journal_habits"] as? [String], !hideHabits.isEmpty {
            var hiddenNames: [String] = []
            for h in hideHabits {
                if let resolved = resolveHabitId(h) {
                    if let catItem = JournalCatalog.byId[resolved.id] {
                        setJournalCatalogItemActive(catItem, active: false)
                    } else {
                        hiddenJournalHabitIds.insert(resolved.id)
                    }
                    hiddenNames.append(resolved.title)
                }
            }
            if !hiddenNames.isEmpty { changes.append("Hábitos ocultos: \(hiddenNames.joined(separator: ", "))") }
        }
        if let showHabits = args["show_journal_habits"] as? [String], !showHabits.isEmpty {
            var shownNames: [String] = []
            for h in showHabits {
                if let resolved = resolveHabitId(h) {
                    if let catItem = JournalCatalog.byId[resolved.id] {
                        setJournalCatalogItemActive(catItem, active: true)
                    } else {
                        hiddenJournalHabitIds.remove(resolved.id)
                    }
                    shownNames.append(resolved.title)
                }
            }
            if !shownNames.isEmpty { changes.append("Hábitos visibles: \(shownNames.joined(separator: ", "))") }
        }
        if let city = str("weather_city"), !city.isEmpty {
            updateWeatherCity(city)
            changes.append("Ciudad clima: \(city)")
        }
        if let calSync = parseCoachBool(args["calendar_sync_enabled"]) {
            if AppSecurityGuard.isCoachAllowedToChangeCalendarSync(currentEnabled: calendarSyncEnabled, requestedEnabled: calSync) {
                if calSync {
                    Task { @MainActor in await self.connectAppleAndGoogleCalendar() }
                    changes.append("Calendario sincronizado ON")
                } else {
                    disconnectCalendarSync()
                    changes.append("Calendario desconectado")
                }
            } else {
                securityBlockedNotes.append("Por seguridad, activar la sincronización de Calendario solo puede hacerse manualmente desde Ajustes.")
            }
        }
        if let calPrivRaw = str("calendar_privacy_mode"), !calPrivRaw.isEmpty {
            let cf = foldCoachText(calPrivRaw)
            let requestedMode: CalendarPrivacyMode? = {
                if cf.contains("titul") || cf.contains("full") || cf.contains("complet") { return .fullTitles }
                if cf.contains("categ") || cf.contains("hueco") { return .categoriesOnly }
                if cf.contains("desact") || cf.contains("off") || cf.contains("disab") { return .disabled }
                return nil
            }()
            if let reqMode = requestedMode {
                if AppSecurityGuard.isCoachAllowedToChangeCalendarPrivacy(current: calendarPrivacyMode, requested: reqMode) {
                    setCalendarPrivacyMode(reqMode)
                    switch reqMode {
                    case .fullTitles: changes.append("Calendario: Títulos y horarios")
                    case .categoriesOnly: changes.append("Calendario: Solo categorías")
                    case .disabled: changes.append("Calendario: Desactivado")
                    }
                } else {
                    securityBlockedNotes.append("Por seguridad, ampliar la privacidad del calendario a títulos completos requiere confirmación manual en Ajustes → Calendario.")
                }
            }
        }
        if let calWrite = parseCoachBool(args["calendar_allow_coach_writes"]) {
            if AppSecurityGuard.isCoachAllowedToChangeCalendarWrites(currentAllowWrites: calendarAllowCoachWrites, requestedAllowWrites: calWrite) {
                setCalendarAllowCoachWrites(calWrite)
                changes.append(calWrite ? "Escritura calendario IA ON" : "Escritura calendario IA OFF")
            } else {
                securityBlockedNotes.append("Por seguridad, activar permisos de escritura en el calendario solo puede hacerse manualmente desde Ajustes → Calendario.")
            }
        }

        var cyc = cycleTrackingSettings
        var cycChanged = false
        if let cycEn = parseCoachBool(args["cycle_tracking_enabled"]) { cyc.isEnabled = cycEn; cycChanged = true; changes.append(cycEn ? "Seguimiento ciclo ON" : "Seguimiento ciclo OFF") }
        if let lp = str("cycle_last_period_iso"), let isoLp = parseStrictCoachDateIso(lp) { cyc.lastPeriodStartIso = isoLp; cycChanged = true; changes.append("Último periodo: \(isoLp)") }
        if let cl = parseCoachInt(args["cycle_length_days"]), (21...45).contains(cl) { cyc.cycleLengthDays = cl; cycChanged = true; changes.append("Ciclo: \(cl) días") }
        if let pd = parseCoachInt(args["cycle_period_duration_days"]), (2...10).contains(pd) { cyc.periodDurationDays = pd; cycChanged = true; changes.append("Duración periodo: \(pd) días") }
        if cycChanged {
            updateCycleTrackingSettings(cyc)
        }

        guard !changes.isEmpty else {
            let errMsg = securityBlockedNotes.isEmpty
                ? "No se reconoció ningún ajuste válido para modificar."
                : securityBlockedNotes.joined(separator: " ")
            return (encodeToolResponse(["ok": false, "error": errMsg, "blocked_by_security_policy": !securityBlockedNotes.isEmpty]), nil)
        }

        if needsReconcile && (!watchRawByDate.isEmpty || !whoopSensorCacheByDate.isEmpty) {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true, forceSync: true)
        } else {
            dataRevision += 1
            persistState()
        }
        publishWidgetSnapshot(triggerReload: true, forceReload: false)

        let summaryDetail = changes.prefix(4).joined(separator: " · ") + (changes.count > 4 ? " (+\(changes.count - 4) más)" : "")
        let action = CoachAppliedAction(
            id: UUID().uuidString,
            icon: "slider.horizontal.3",
            badgeColorHex: 0x38D9B5,
            title: "Ajustes de la app actualizados",
            detail: summaryDetail,
            undoPayload: .restoreAppSettings(snapshot: prevSnapshot)
        )
        return (encodeToolResponse(["ok": true, "applied_changes": changes]), action)
    }

    // MARK: - 8. Open Created/Edited Workout Directly from Coach Chat

    func openWorkoutFromCoach(workoutId: String, dateIso: String?) {
        pendingDeepLinkRoute = DeepLinkRequest(
            destination: .workoutDetail,
            workoutId: workoutId,
            dateIso: dateIso
        )
    }
}
