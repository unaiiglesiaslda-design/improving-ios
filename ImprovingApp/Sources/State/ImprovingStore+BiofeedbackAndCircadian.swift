import Foundation
import UIKit
import WhoopProtocol
import WhoopBLE

// MARK: - Circadian Digital Twin, Strap Fit Guard, Vagal Resonance (437 Hz), Cardio Haptic Coach & Orthostatic Test

extension ImprovingStore {

    // MARK: - 1. Circadian Digital Twin (Forger-Jewett-Kronauer ODE + Calendar + DLMO Haptic)

    func circadianDigitalTwin(for dateIso: String? = nil, now: Date = Date()) -> CircadianDigitalTwinSnapshot? {
        ensureDerivedCacheFresh(observing: [.biometrics])
        let iso = dateIso ?? selectedDateIso
        let bucket5m = Int(now.timeIntervalSince1970 / 300.0)
        let calStamp: Double = (calendarSyncEnabled ? (calendarContextSnapshot?.updatedAtEpoch ?? calendarLastRefreshEpoch) : -1.0)
        if let hit = cachedCircadianTwin[iso], hit.bucket5m == bucket5m, hit.calStamp == calStamp {
            return hit.snapshot
        }
        let todayIso = isoFormatter.string(from: now)
        let calBrief: CalendarDayBrief? = {
            guard calendarSyncEnabled, let snap = calendarContextSnapshot else { return nil }
            if snap.todayBrief.dateIso == iso { return snap.todayBrief }
            if snap.tomorrowBrief.dateIso == iso { return snap.tomorrowBrief }
            return snap.upcomingDays.first(where: { $0.dateIso == iso })
        }()
        let targetDayDt: Date = {
            if iso == todayIso { return now }
            if let dt = AppFormatters.parseIsoDay(iso) {
                return Calendar.current.date(bySettingHour: 12, minute: 0, second: 0, of: dt) ?? dt
            }
            return now
        }()
        let evaluated = CircadianDigitalTwinEngine.evaluate(
            dateIso: iso,
            history: realHistory,
            whoopCache: whoopSensorCacheByDate,
            calendarBrief: calBrief,
            now: targetDayDt
        )
        cachedCircadianTwin[iso] = (bucket5m: bucket5m, calStamp: calStamp, snapshot: evaluated)
        return evaluated
    }

    func setWhoopCircadianDlmoHaptic(_ enabled: Bool) {
        whoopCircadianDlmoHapticEnabled = enabled
        persistState()
    }

    /// Fires one subtle evening wrist haptic pulse (`RUN_HAPTICS_PATTERN` `.pulseSoft` on WHOOP, or
    /// `0x1802` + iOS ANCS wrist alert on Amazfit Helio Strap) when within the circadian DLMO window.
    func evaluateCircadianDlmoHapticIfNeeded(now: Date = Date()) {
        guard whoopCircadianDlmoHapticEnabled,
              (whoopConnected || helioConnected),
              !whoopOffloadingHistory,
              !liveStrengthSession.isSessionActive,
              !liveBiofeedback.vagalActive,
              !liveBiofeedback.orthoActive else {
            return
        }
        let nowEp = now.timeIntervalSince1970
        guard nowEp - lastDlmoCheckEpoch >= 600.0 else { return }
        lastDlmoCheckEpoch = nowEp

        let todayIso = isoFormatter.string(from: now)
        guard lastDlmoHapticFiredDateIso != todayIso else { return }
        guard let twin = circadianDigitalTwin(for: todayIso, now: now),
              twin.shouldTriggerDlmoHapticNow else {
            return
        }

        lastDlmoHapticFiredDateIso = todayIso
        if whoopConnected {
            whoopBleReader.sendHapticPattern(.pulseSoft, loops: 2)
            appendBleLog("🌙 Aviso háptico DLMO (\(twin.dlmoLabel)): baja luces para proteger tu melatonina")
        } else if helioConnected {
            let direct = helioBleReader.triggerImmediateAlertHaptic(high: false)
            let dlmoText = twin.dlmoLabel
            Task { @MainActor in
                await LocalNotificationManager.shared.deliverHelioDlmoReminderNow(dlmoLabel: dlmoText)
            }
            appendHelioBleLog("🌙 Aviso circadiano DLMO (\(dlmoText)) enviado (\(direct ? "BLE 0x1802 + ANCS" : "ANCS Zepp")).")
        }
    }

    // MARK: - 2. Passive Optical Strap Fit Guard (`signal_quality@82`)

    func whoopStrapFitReport(for dateIso: String? = nil) -> WhoopStrapFitReport? {
        ensureDerivedCacheFresh(observing: [.biometrics])
        let iso = dateIso ?? selectedDateIso
        if let hit = cachedStrapFitReports[iso] {
            return hit
        }
        let report = WhoopStrapFitEvaluator.evaluate(
            dateIso: iso,
            history: realHistory,
            whoopCache: whoopSensorCacheByDate
        )
        cachedStrapFitReports.updateValue(report, forKey: iso)
        return report
    }

    /// Single cached O(1) lookup returning the active poor-fit report for today (avoids double evaluation on HoyScreen).
    var activePoorStrapFitBannerReport: WhoopStrapFitReport? {
        let todayIso = isoFormatter.string(from: Date())
        guard dismissedStrapFitBannerDateIso != todayIso else { return nil }
        guard let report = whoopStrapFitReport(for: todayIso), report.severity == .poorFit else { return nil }
        return report
    }

    var shouldShowPoorStrapFitBanner: Bool {
        activePoorStrapFitBannerReport != nil
    }

    func dismissStrapFitBannerForToday() {
        dismissedStrapFitBannerDateIso = isoFormatter.string(from: Date())
    }

    // MARK: - 3. Wrist vs. Bicep Placement Calibration (`cmd 84`)

    func setWhoopWearPlacementMode(_ mode: WhoopWearPlacementMode) {
        whoopWearPlacementMode = mode
        if mode == .auto && whoopConnected && !whoopOffloadingHistory {
            whoopBleReader.probeBodyLocationAndStatus()
        }
        persistState()
        if !whoopSensorCacheByDate.isEmpty {
            reconcileAllHistoryFromRawLayers(triggerNapNotifications: false, persist: true)
        }
    }

    func handleBodyLocationCalibration(_ reading: WhoopBodyLocationReading) {
        guard (reading.confidenceRaw ?? 0) >= 50 else {
            appendBleLog("⚠️ Ubicación WHOOP (\(reading.spanishLabel)) con baja confianza (\(reading.confidenceRaw ?? 0)%), ignorando cambio automático")
            return
        }
        if reading.locationRawLabel == "BICEP" {
            if whoopAutoDetectedPlacement != .bicep {
                whoopAutoDetectedPlacement = .bicep
                appendBleLog("💪 Calibración automática WHOOP → Bíceps (cmd 84)")
                persistState()
            }
        } else if reading.locationRawLabel == "WRIST" {
            if whoopAutoDetectedPlacement != .wrist {
                whoopAutoDetectedPlacement = .wrist
                appendBleLog("⌚ Calibración automática WHOOP → Muñeca (cmd 84)")
                persistState()
            }
        }
    }

    // MARK: - 4. Closed-Loop Vagal Resonance Biofeedback (437 Hz PPG + Haptics)

    func startVagalResonanceSession(sweepMode: Bool, targetRpm: Double? = nil) {
        if liveBiofeedback.orthoActive { cancelOrthostaticTest() }
        if liveBiofeedback.cardioActive { stopCardioZoneCoach() }
        guard !liveStrengthSession.isSessionActive else {
            appendBleLog("Detén la sesión de fuerza VBT antes de iniciar Resonancia Vagal")
            return
        }

        let startRpm: Double = sweepMode
            ? VagalResonanceAnalyzer.sweepFrequenciesRpm[0]
            : (targetRpm ?? personalVagalResonanceRpm ?? 5.5)

        biofeedbackPpgExtractor.reset()
        vagalBeatsBuffer.removeAll(keepingCapacity: true)
        vagalLastHapticPhaseKey = nil
        vagalLastHapticEpoch = 0
        vagalSessionStartedAt = Date()
        vagalStageStartedAt = Date()

        liveBiofeedback.vagalActive = true
        liveBiofeedback.vagalIsSweepMode = sweepMode
        liveBiofeedback.vagalTargetRpm = startRpm
        liveBiofeedback.vagalElapsedSec = 0
        liveBiofeedback.vagalStageIndex = 0
        liveBiofeedback.vagalSweepResults = []
        liveBiofeedback.vagalBeatHrTrace = []
        liveBiofeedback.vagalMetrics = VagalCoherenceLiveMetrics(
            targetRpm: startRpm,
            breathPhase: .inhale,
            phaseProgress: 0,
            coherencePct: 0,
            rsaSwingBpm: 0,
            liveRmssdMs: nil,
            liveBeatHrBpm: activeLiveBandHrBpm,
            beatCount: 0
        )

        if whoopConnected && preferredWhoopModel == .whoop4 && !whoopOffloadingHistory {
            startWhoopOpticalMonitor()
        }

        vagalTickTask?.cancel()
        vagalTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000) // ~8 Hz silky breath orb + haptic phase timing
                guard let self, self.liveBiofeedback.vagalActive, let started = self.vagalSessionStartedAt else { break }
                let now = Date()
                let totalElapsed = now.timeIntervalSince(started)
                let stageElapsed = now.timeIntervalSince(self.vagalStageStartedAt ?? started)
                self.liveBiofeedback.vagalElapsedSec = Int(totalElapsed)

                let curRpm = self.liveBiofeedback.vagalTargetRpm
                let metrics = VagalResonanceAnalyzer.evaluateCoherence(
                    beats: self.vagalBeatsBuffer,
                    targetRpm: curRpm,
                    elapsedSec: stageElapsed
                )
                self.liveBiofeedback.vagalMetrics = metrics

                // Trigger subtle eyes-closed haptic pacing on inhale/exhale transitions (min 3.5 s spacing!)
                let bState = VagalResonanceAnalyzer.breathState(elapsedSec: stageElapsed, targetRpm: curRpm)
                let phaseKey = "\(self.liveBiofeedback.vagalStageIndex)_\(bState.cycleIndex)_\(bState.phase.rawValue)"
                if phaseKey != self.vagalLastHapticPhaseKey {
                    self.vagalLastHapticPhaseKey = phaseKey
                    let nowEp = now.timeIntervalSince1970
                    if self.liveBiofeedback.vagalHapticPacingEnabled,
                       (nowEp - self.vagalLastHapticEpoch) >= 3.5 {
                        if self.whoopConnected && !self.whoopOffloadingHistory {
                            self.vagalLastHapticEpoch = nowEp
                            let pat: WhoopHapticPattern = (bState.phase == .inhale) ? .pulseSoft : .doubleTap
                            self.whoopBleReader.sendHapticPattern(pat, loops: 1)
                        } else if self.helioConnected {
                            self.vagalLastHapticEpoch = nowEp
                            if bState.phase == .inhale {
                                AppHaptics.lightImpact()
                            } else {
                                AppHaptics.selection()
                            }
                        }
                    }
                }

                // Sweep mode advances every 45 seconds across [6.5, 6.0, 5.5, 5.0, 4.5] rpm
                if self.liveBiofeedback.vagalIsSweepMode && stageElapsed >= 45.0 {
                    let stageRes = VagalResonanceAnalyzer.makeStageResult(rpm: curRpm, metrics: metrics)
                    self.liveBiofeedback.vagalSweepResults.append(stageRes)
                    let nextIdx = self.liveBiofeedback.vagalStageIndex + 1
                    if nextIdx < VagalResonanceAnalyzer.sweepFrequenciesRpm.count {
                        self.liveBiofeedback.vagalStageIndex = nextIdx
                        self.liveBiofeedback.vagalTargetRpm = VagalResonanceAnalyzer.sweepFrequenciesRpm[nextIdx]
                        self.vagalStageStartedAt = now
                        self.vagalBeatsBuffer.removeAll(keepingCapacity: true)
                    } else {
                        if let best = VagalResonanceAnalyzer.pickBestResonanceStage(self.liveBiofeedback.vagalSweepResults) {
                            self.personalVagalResonanceRpm = best.rpm
                            self.persistState()
                            self.appendBleLog("✓ Frecuencia de resonancia vagal calibrada: \(String(format: "%.1f", best.rpm)) rpm (coherencia \(best.coherencePct)%)")
                        }
                        AppHaptics.success()
                        self.stopVagalResonanceSession()
                        break
                    }
                }
            }
        }
    }

    func stopVagalResonanceSession() {
        vagalTickTask?.cancel()
        vagalTickTask = nil
        liveBiofeedback.vagalActive = false
        vagalSessionStartedAt = nil
        vagalStageStartedAt = nil
        if liveBleTelemetry.isLiveOpticalStreaming && !liveBiofeedback.orthoActive {
            stopWhoopOpticalMonitor()
        }
    }

    // MARK: - 5. Silent Haptic Cardio HR-Zone Coach

    func startCardioZoneCoach(preset: CardioZoneTargetPreset, customMin: Int? = nil, customMax: Int? = nil) {
        if liveBiofeedback.vagalActive { stopVagalResonanceSession() }
        if liveBiofeedback.orthoActive { cancelOrthostaticTest() }

        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: userProfile, observedPeakHrBpm: observedPeakHrBpm90d)
        let rhr = restingHrBpm > 30 ? restingHrBpm : norms.restingHrExpected
        let autoRange = preset.bpmRange(restingHr: rhr, maxHr: Double(max(norms.maxHrBpm, 150)))
        let lo = customMin ?? autoRange.minBpm
        let hi = max(lo + 5, customMax ?? autoRange.maxBpm)

        cardioStateMachine = CardioZoneHapticStateMachine(minBpm: lo, maxBpm: hi)
        cardioStartedAt = Date()
        liveBiofeedback.cardioActive = true
        liveBiofeedback.cardioPreset = preset
        liveBiofeedback.cardioMinBpm = lo
        liveBiofeedback.cardioMaxBpm = hi
        liveBiofeedback.cardioStatus = .inZone
        liveBiofeedback.cardioInZonePct = 0
        liveBiofeedback.cardioElapsedSec = 0
        liveBiofeedback.cardioCuesSent = 0
        liveBiofeedback.cardioLastCueText = "Monitorizando pulso en vivo (\(lo)–\(hi) ppm)…"

        if let hr = activeLiveBandHrBpm, hr > 30 {
            ingestLiveHrIntoCardioCoach(hr, now: Date())
        }

        cardioTickTask?.cancel()
        cardioTickTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard let self, self.liveBiofeedback.cardioActive, let started = self.cardioStartedAt else { break }
                self.liveBiofeedback.cardioElapsedSec = max(0, Int(Date().timeIntervalSince(started)))
                if let hr = self.activeLiveBandHrBpm, hr > 30 {
                    self.ingestLiveHrIntoCardioCoach(hr, now: Date())
                }
            }
        }
    }

    func stopCardioZoneCoach() {
        cardioTickTask?.cancel()
        cardioTickTask = nil
        liveBiofeedback.cardioActive = false
        cardioStateMachine = nil
        cardioStartedAt = nil
    }

    func ingestLiveHrIntoCardioCoach(_ bpm: Int, now: Date = Date()) {
        guard liveBiofeedback.cardioActive, var machine = cardioStateMachine else { return }
        let cue = machine.ingest(hrBpm: bpm, timestampEpoch: now.timeIntervalSince1970)
        cardioStateMachine = machine
        liveBiofeedback.cardioStatus = machine.currentStatus
        liveBiofeedback.cardioInZonePct = machine.inZonePct
        liveBiofeedback.cardioCuesSent = machine.cuesSentCount

        if let cue {
            liveBiofeedback.cardioLastCueText = cue.spanishMessage
            if whoopConnected && !whoopOffloadingHistory {
                switch cue {
                case .pushFaster:
                    whoopBleReader.sendHapticPattern(.pulseSoft, loops: 2)
                case .easeOff:
                    whoopBleReader.sendHapticPattern(.velocityLossAlert, loops: 3)
                case .backInZone:
                    whoopBleReader.sendHapticPattern(.doubleTap, loops: 1)
                }
            } else if helioConnected {
                switch cue {
                case .pushFaster:
                    AppHaptics.lightImpact()
                    _ = helioBleReader.triggerImmediateAlertHaptic(high: false)
                case .easeOff:
                    AppHaptics.warning()
                    _ = helioBleReader.triggerImmediateAlertHaptic(high: true)
                case .backInZone:
                    AppHaptics.success()
                }
            }
        }
    }

    // MARK: - 6. Morning Orthostatic Test + 437 Hz Arterial Morphology

    func startOrthostaticTest() {
        if liveBiofeedback.vagalActive { stopVagalResonanceSession() }
        if liveBiofeedback.cardioActive { stopCardioZoneCoach() }
        guard !liveStrengthSession.isSessionActive else {
            liveBiofeedback.orthoErrorText = "Finaliza primero la sesión de fuerza VBT."
            return
        }

        biofeedbackPpgExtractor.reset()
        orthoSupineIbIs.removeAll(keepingCapacity: true)
        orthoStandingIbIs.removeAll(keepingCapacity: true)
        orthoSupineCycles.removeAll(keepingCapacity: true)
        orthoSupineCycleDurs.removeAll(keepingCapacity: true)
        orthoUsed437HzOptical = false

        liveBiofeedback.orthoErrorText = nil
        liveBiofeedback.orthoLatestResult = nil
        liveBiofeedback.orthoSupineBeatsCount = 0
        liveBiofeedback.orthoStandingBeatsCount = 0
        liveBiofeedback.orthoPhase = .supine
        liveBiofeedback.orthoPhaseRemainingSec = 60

        if whoopConnected && preferredWhoopModel == .whoop4 && !whoopOffloadingHistory {
            orthoUsed437HzOptical = true
            startWhoopOpticalMonitor()
        }

        orthoTickTask?.cancel()
        orthoTickTask = Task { @MainActor [weak self] in
            // Phase 1: 60s Supine
            for sec in stride(from: 60, through: 1, by: -1) {
                guard let self, self.liveBiofeedback.orthoPhase == .supine else { return }
                self.liveBiofeedback.orthoPhaseRemainingSec = sec
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
            }
            guard let self, self.liveBiofeedback.orthoPhase == .supine else { return }

            // Snapshot supine 437 Hz cardiac cycles for arterial waveform morphology before standing!
            self.orthoSupineCycles = self.biofeedbackPpgExtractor.capturedCycles
            self.orthoSupineCycleDurs = self.biofeedbackPpgExtractor.capturedCycleDurationsMs

            // Transition: buzz wrist + iPhone so user stands up smoothly
            self.liveBiofeedback.orthoPhase = .transition
            AppHaptics.success()
            if self.whoopConnected && !self.whoopOffloadingHistory {
                self.whoopBleReader.sendHapticPattern(.longCue, loops: 2)
            } else if self.helioConnected {
                _ = self.helioBleReader.triggerImmediateAlertHaptic(high: true)
            }
            for sec in stride(from: 8, through: 1, by: -1) {
                guard self.liveBiofeedback.orthoPhase == .transition else { return }
                self.liveBiofeedback.orthoPhaseRemainingSec = sec
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
            }
            guard self.liveBiofeedback.orthoPhase == .transition else { return }

            // Phase 2: 60s Standing
            self.liveBiofeedback.orthoPhase = .standing
            for sec in stride(from: 60, through: 1, by: -1) {
                guard self.liveBiofeedback.orthoPhase == .standing else { return }
                self.liveBiofeedback.orthoPhaseRemainingSec = sec
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
            }
            guard self.liveBiofeedback.orthoPhase == .standing else { return }
            self.completeOrthostaticTest()
        }
    }

    func cancelOrthostaticTest() {
        orthoTickTask?.cancel()
        orthoTickTask = nil
        liveBiofeedback.orthoPhase = .idle
        liveBiofeedback.orthoPhaseRemainingSec = 0
        if liveBleTelemetry.isLiveOpticalStreaming && !liveBiofeedback.vagalActive {
            stopWhoopOpticalMonitor()
        }
    }

    private func completeOrthostaticTest() {
        orthoTickTask?.cancel()
        orthoTickTask = nil
        if liveBleTelemetry.isLiveOpticalStreaming && !liveBiofeedback.vagalActive {
            stopWhoopOpticalMonitor()
        }

        let morphology = ArterialWaveformAnalyzer.analyze(
            cycles: orthoSupineCycles,
            cycleDurationsMs: orthoSupineCycleDurs
        )
        let todayIso = isoFormatter.string(from: Date())
        let source = orthoUsed437HzOptical
            ? "WHOOP 4.0 PPG 437 Hz"
            : (whoopConnected ? "WHOOP BLE R-R" : "Amazfit Helio BLE R-R")

        if let record = OrthostaticTestEvaluator.evaluate(
            dateIso: todayIso,
            supineIbIs: orthoSupineIbIs,
            standingIbIs: orthoStandingIbIs,
            arterialWaveform: morphology,
            sourceLabel: source
        ) {
            liveBiofeedback.orthoLatestResult = record
            liveBiofeedback.orthoPhase = .completed
            orthostaticTestHistory.insert(record, at: 0)
            if orthostaticTestHistory.count > 30 {
                orthostaticTestHistory = Array(orthostaticTestHistory.prefix(30))
            }
            AppHaptics.success()
            if whoopConnected && !whoopOffloadingHistory {
                whoopBleReader.sendHapticPattern(.doubleTap, loops: 1)
            } else if helioConnected {
                _ = helioBleReader.triggerImmediateAlertHaptic(high: false)
            }
            persistState()
        } else {
            liveBiofeedback.orthoPhase = .idle
            liveBiofeedback.orthoErrorText = "Faltaron latidos limpios (\(orthoSupineIbIs.count) tumbado / \(orthoStandingIbIs.count) de pie). Mantén la muñeca quieta y bien ajustada e inténtalo de nuevo."
        }
    }

    // MARK: - 7. Shared Optical 437 Hz & Live R-R Feeders

    func ingestOpticalBatchIntoBiofeedback(_ batch: WhoopOpticalBatch) {
        guard liveBiofeedback.vagalActive || liveBiofeedback.orthoActive else { return }
        let newBeats = biofeedbackPpgExtractor.ingest(batch)
        guard !newBeats.isEmpty else { return }
        appendBiofeedbackBeats(newBeats)
    }

    func ingestLiveRrIntoBiofeedback(_ rrMs: [Int], timestamp: Date) {
        guard (liveBiofeedback.vagalActive || liveBiofeedback.orthoActive), !liveBleTelemetry.isLiveOpticalStreaming else { return }
        let valid = rrMs.filter { (320...1800).contains($0) }
        guard !valid.isEmpty else { return }
        let totalSpanSec = valid.reduce(0.0) { $0 + Double($1) / 1000.0 }
        var cursor = timestamp.timeIntervalSince1970 - totalSpanSec
        var beats: [PpgDetectedBeat] = []
        beats.reserveCapacity(valid.count)
        for ms in valid {
            cursor += Double(ms) / 1000.0
            beats.append(PpgDetectedBeat(timeSec: cursor, ibiMs: Double(ms)))
        }
        appendBiofeedbackBeats(beats)
    }

    private func appendBiofeedbackBeats(_ beats: [PpgDetectedBeat]) {
        if liveBiofeedback.vagalActive {
            vagalBeatsBuffer.append(contentsOf: beats)
            if vagalBeatsBuffer.count > 120 {
                vagalBeatsBuffer.removeFirst(vagalBeatsBuffer.count - 120)
            }
            liveBiofeedback.vagalBeatHrTrace = Array(vagalBeatsBuffer.suffix(40).map(\.hrBpm))
        }
        switch liveBiofeedback.orthoPhase {
        case .supine:
            orthoSupineIbIs.append(contentsOf: beats.map(\.ibiMs))
            liveBiofeedback.orthoSupineBeatsCount = orthoSupineIbIs.count
        case .standing:
            orthoStandingIbIs.append(contentsOf: beats.map(\.ibiMs))
            liveBiofeedback.orthoStandingBeatsCount = orthoStandingIbIs.count
        default:
            break
        }
    }
}
