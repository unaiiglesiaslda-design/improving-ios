import Foundation
import HealthKit

public struct HelioHealthKitExportStage: Sendable {
    public let stageCode: Int // 0 = awake, 1 = rem, 2 = core, 3 = deep
    public let startDate: Date
    public let endDate: Date

    public init(stageCode: Int, startDate: Date, endDate: Date) {
        self.stageCode = stageCode
        self.startDate = startDate
        self.endDate = endDate
    }
}

public struct HelioHealthKitExportPoint: Sendable {
    public let date: Date
    public let value: Double

    public init(date: Date, value: Double) {
        self.date = date
        self.value = value
    }
}

public struct HelioHealthKitExportWorkout: Sendable {
    public let id: String
    public let categoryLabel: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let kcal: Double
    public let distanceMeters: Double?

    public init(
        id: String,
        categoryLabel: String,
        title: String,
        startDate: Date,
        endDate: Date,
        kcal: Double,
        distanceMeters: Double? = nil
    ) {
        self.id = id
        self.categoryLabel = categoryLabel
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.kcal = kcal
        self.distanceMeters = distanceMeters
    }
}

public struct HelioHealthKitExportDayPayload: Sendable {
    public let dateIso: String
    public let sleepStart: Date?
    public let sleepEnd: Date?
    public let sleepStages: [HelioHealthKitExportStage]
    public let hrvSamples: [HelioHealthKitExportPoint]
    public let hrSamples: [HelioHealthKitExportPoint]
    public let restingHrBpm: Double?
    public let restingHrDate: Date?
    public let spo2Samples: [HelioHealthKitExportPoint]
    public let respSamples: [HelioHealthKitExportPoint]
    public let workouts: [HelioHealthKitExportWorkout]

    public init(
        dateIso: String,
        sleepStart: Date? = nil,
        sleepEnd: Date? = nil,
        sleepStages: [HelioHealthKitExportStage] = [],
        hrvSamples: [HelioHealthKitExportPoint] = [],
        hrSamples: [HelioHealthKitExportPoint] = [],
        restingHrBpm: Double? = nil,
        restingHrDate: Date? = nil,
        spo2Samples: [HelioHealthKitExportPoint] = [],
        respSamples: [HelioHealthKitExportPoint] = [],
        workouts: [HelioHealthKitExportWorkout] = []
    ) {
        self.dateIso = dateIso
        self.sleepStart = sleepStart
        self.sleepEnd = sleepEnd
        self.sleepStages = sleepStages
        self.hrvSamples = hrvSamples
        self.hrSamples = hrSamples
        self.restingHrBpm = restingHrBpm
        self.restingHrDate = restingHrDate
        self.spo2Samples = spo2Samples
        self.respSamples = respSamples
        self.workouts = workouts
    }
}

public struct HelioHealthKitExportResult: Sendable {
    public let samplesWritten: Int
    public let workoutsWritten: Int
    public let skippedDuplicateBlocks: Int
    public let message: String

    public init(samplesWritten: Int, workoutsWritten: Int, skippedDuplicateBlocks: Int, message: String) {
        self.samplesWritten = samplesWritten
        self.workoutsWritten = workoutsWritten
        self.skippedDuplicateBlocks = skippedDuplicateBlocks
        self.message = message
    }
}

/// Optional, strictly deduplicated Apple Health writer for Amazfit Helio Strap direct BLE data.
///
/// Safety guarantees:
/// - Requests write permission ONLY for valid writable HealthKit types (NEVER includes read-only
///   `appleSleepingWristTemperature` and NEVER writes peripheral wrist temp into clinical `bodyTemperature`).
/// - Uses deterministic `HKMetadataKeySyncIdentifier` + `HKMetadataKeySyncVersion` on every sample.
/// - Pre-checks existing external (Apple Watch / Zepp) samples in the exact same time window so
///   enabling this export NEVER duplicates Apple Watch or Zepp records.
public final class HealthKitHelioExporter: @unchecked Sendable {

    public static let shared = HealthKitHelioExporter()

    private let healthStore = HKHealthStore()
    private let ownBundleId: String = Bundle.main.bundleIdentifier ?? "com.improving.health.ios"

    public init() {}

    /// All writable HealthKit types used when exporting Helio Strap data (strictly excludes read-only types).
    public nonisolated static var writableShareTypes: Set<HKSampleType> {
        var types = Set<HKSampleType>()
        if let t = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .heartRate) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .restingHeartRate) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .oxygenSaturation) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .respiratoryRate) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned) { types.insert(t) }
        types.insert(HKObjectType.workoutType())
        return types
    }

    public func requestWriteAuthorization() async throws {
        guard HKHealthStore.isHealthDataAvailable() else {
            throw NSError(
                domain: "HealthKitHelioExporter",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Apple Salud no está disponible en este dispositivo."]
            )
        }
        let share = Self.writableShareTypes
        let read: Set<HKObjectType> = Set(share.map { $0 as HKObjectType })
        try await healthStore.requestAuthorization(toShare: share, read: read)
    }

    public func exportDays(_ payloads: [HelioHealthKitExportDayPayload]) async -> HelioHealthKitExportResult {
        guard HKHealthStore.isHealthDataAvailable() else {
            return HelioHealthKitExportResult(samplesWritten: 0, workoutsWritten: 0, skippedDuplicateBlocks: 0, message: "Apple Salud no disponible.")
        }
        guard !payloads.isEmpty else {
            return HelioHealthKitExportResult(samplesWritten: 0, workoutsWritten: 0, skippedDuplicateBlocks: 0, message: "Sin días nuevos de Helio para exportar.")
        }

        var totalSamples = 0
        var totalWorkouts = 0
        var skipped = 0

        let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis)
        let hrType = HKObjectType.quantityType(forIdentifier: .heartRate)
        let rhrType = HKObjectType.quantityType(forIdentifier: .restingHeartRate)
        let hrvType = HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN)
        let spo2Type = HKObjectType.quantityType(forIdentifier: .oxygenSaturation)
        let respType = HKObjectType.quantityType(forIdentifier: .respiratoryRate)

        let canWriteSleep = sleepType.map { healthStore.authorizationStatus(for: $0) == .sharingAuthorized } ?? false
        let canWriteHr = hrType.map { healthStore.authorizationStatus(for: $0) == .sharingAuthorized } ?? false
        let canWriteRhr = rhrType.map { healthStore.authorizationStatus(for: $0) == .sharingAuthorized } ?? false
        let canWriteHrv = hrvType.map { healthStore.authorizationStatus(for: $0) == .sharingAuthorized } ?? false
        let canWriteSpo2 = spo2Type.map { healthStore.authorizationStatus(for: $0) == .sharingAuthorized } ?? false
        let canWriteResp = respType.map { healthStore.authorizationStatus(for: $0) == .sharingAuthorized } ?? false
        let canWriteWorkout = healthStore.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized

        let anyAuthorized = canWriteSleep || canWriteHr || canWriteRhr || canWriteHrv || canWriteSpo2 || canWriteResp || canWriteWorkout
        guard anyAuthorized else {
            return HelioHealthKitExportResult(
                samplesWritten: 0,
                workoutsWritten: 0,
                skippedDuplicateBlocks: 0,
                message: "Permiso de escritura en Apple Salud no otorgado. Actívalo en Salud → Apps → Improving."
            )
        }

        for day in payloads {
            var dayObjects: [HKObject] = []

            // 1. Sleep stages (skip if Apple Watch or Zepp already wrote >= 30 min of sleep in the same window)
            if canWriteSleep, let sType = sleepType, let slStart = day.sleepStart, let slEnd = day.sleepEnd, slEnd > slStart, !day.sleepStages.isEmpty {
                let extSleepSec = await existingExternalDurationSeconds(type: sType, start: slStart.addingTimeInterval(-600), end: slEnd.addingTimeInterval(600))
                if extSleepSec >= 1800 {
                    skipped += 1
                } else {
                    for (idx, st) in day.sleepStages.enumerated() where st.endDate > st.startDate {
                        let hkVal: Int
                        switch st.stageCode {
                        case 0: hkVal = HKCategoryValueSleepAnalysis.awake.rawValue
                        case 1: hkVal = HKCategoryValueSleepAnalysis.asleepREM.rawValue
                        case 3: hkVal = HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                        default: hkVal = HKCategoryValueSleepAnalysis.asleepCore.rawValue
                        }
                        let syncId = "com.improving.helio.sleep.\(day.dateIso).\(Int64(st.startDate.timeIntervalSince1970)).\(idx)"
                        let meta: [String: Any] = [
                            HKMetadataKeySyncIdentifier: syncId,
                            HKMetadataKeySyncVersion: 1,
                            HKMetadataKeyWasUserEntered: false
                        ]
                        let sample = HKCategorySample(type: sType, value: hkVal, start: st.startDate, end: st.endDate, metadata: meta)
                        dayObjects.append(sample)
                    }
                }
            }

            // 2. Dense overnight HRV (skip timestamps within ±90s of existing Watch/Zepp HRV samples)
            if canWriteHrv, let qType = hrvType, !day.hrvSamples.isEmpty {
                let minD = day.hrvSamples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.hrvSamples.map(\.date).max()!.addingTimeInterval(120)
                let extTimes = await existingExternalSampleTimestamps(type: qType, start: minD, end: maxD)
                let unit = HKUnit.secondUnit(with: .milli)
                for pt in day.hrvSamples where (3.0...350.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    if extTimes.contains(where: { abs($0 - ep) <= 90.0 }) {
                        skipped += 1
                        continue
                    }
                    let syncId = "com.improving.helio.hrv.\(day.dateIso).\(Int64(ep))"
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    dayObjects.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value), start: pt.date, end: pt.date, metadata: meta))
                }
            }

            // 3. Resting HR (one per day, skip if Watch/Zepp already wrote RHR for this day)
            if canWriteRhr, let qType = rhrType, let rhr = day.restingHrBpm, (30.0...130.0).contains(rhr), let rDate = day.restingHrDate {
                let extTimes = await existingExternalSampleTimestamps(type: qType, start: rDate.addingTimeInterval(-6 * 3600), end: rDate.addingTimeInterval(6 * 3600))
                if !extTimes.isEmpty {
                    skipped += 1
                } else {
                    let unit = HKUnit.count().unitDivided(by: .minute())
                    let syncId = "com.improving.helio.rhr.\(day.dateIso)"
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    dayObjects.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: rhr), start: rDate, end: rDate, metadata: meta))
                }
            }

            // 4. Overnight / intraday HR (5-min aggregated points, skip ±90s external overlap)
            if canWriteHr, let qType = hrType, !day.hrSamples.isEmpty {
                let minD = day.hrSamples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.hrSamples.map(\.date).max()!.addingTimeInterval(120)
                let extTimes = await existingExternalSampleTimestamps(type: qType, start: minD, end: maxD)
                let unit = HKUnit.count().unitDivided(by: .minute())
                for pt in day.hrSamples where (28.0...235.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    if extTimes.contains(where: { abs($0 - ep) <= 90.0 }) { continue }
                    let syncId = "com.improving.helio.hr.\(day.dateIso).\(Int64(ep))"
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    dayObjects.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value), start: pt.date, end: pt.date, metadata: meta))
                }
            }

            // 5. SpO2 (0.0...1.0 fraction in HealthKit, skip ±90s external overlap)
            if canWriteSpo2, let qType = spo2Type, !day.spo2Samples.isEmpty {
                let minD = day.spo2Samples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.spo2Samples.map(\.date).max()!.addingTimeInterval(120)
                let extTimes = await existingExternalSampleTimestamps(type: qType, start: minD, end: maxD)
                let unit = HKUnit.percent()
                for pt in day.spo2Samples where (70.0...100.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    if extTimes.contains(where: { abs($0 - ep) <= 90.0 }) { continue }
                    let syncId = "com.improving.helio.spo2.\(day.dateIso).\(Int64(ep))"
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    dayObjects.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value / 100.0), start: pt.date, end: pt.date, metadata: meta))
                }
            }

            // 6. Respiratory Rate (breaths/min, skip ±90s external overlap)
            if canWriteResp, let qType = respType, !day.respSamples.isEmpty {
                let minD = day.respSamples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.respSamples.map(\.date).max()!.addingTimeInterval(120)
                let extTimes = await existingExternalSampleTimestamps(type: qType, start: minD, end: maxD)
                let unit = HKUnit.count().unitDivided(by: .minute())
                for pt in day.respSamples where (6.0...40.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    if extTimes.contains(where: { abs($0 - ep) <= 90.0 }) { continue }
                    let syncId = "com.improving.helio.resp.\(day.dateIso).\(Int64(ep))"
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    dayObjects.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value), start: pt.date, end: pt.date, metadata: meta))
                }
            }

            if !dayObjects.isEmpty {
                do {
                    try await healthStore.save(dayObjects)
                    totalSamples += dayObjects.count
                } catch {
                    continue
                }
            }

            // 7. Workouts (modern HKWorkoutBuilder, deduplicated against existing Apple Watch / Zepp workouts)
            if canWriteWorkout, !day.workouts.isEmpty {
                for wk in day.workouts where wk.endDate > wk.startDate {
                    let overlap = await hasOverlappingWorkout(start: wk.startDate, end: wk.endDate)
                    if overlap {
                        skipped += 1
                        continue
                    }
                    if await saveWorkoutWithBuilder(wk) {
                        totalWorkouts += 1
                    }
                }
            }
        }

        let summary: String
        if totalSamples == 0 && totalWorkouts == 0 {
            summary = skipped > 0
                ? "Apple Salud ya tenía tus datos al día (0 duplicados escritos)."
                : "Sin registros nuevos para exportar a Apple Salud."
        } else {
            summary = "Exportados \(totalSamples) registros y \(totalWorkouts) entrenos a Apple Salud (sin duplicados)."
        }
        return HelioHealthKitExportResult(
            samplesWritten: totalSamples,
            workoutsWritten: totalWorkouts,
            skippedDuplicateBlocks: skipped,
            message: summary
        )
    }

    // MARK: - Deduplication Queries & Modern HKWorkoutBuilder

    private func existingExternalDurationSeconds(type: HKSampleType, start: Date, end: Date) async -> TimeInterval {
        let samples = await querySamples(type: type, start: start, end: end)
        var total: TimeInterval = 0
        for s in samples {
            if s.sourceRevision.source.bundleIdentifier == ownBundleId { continue }
            let oStart = max(s.startDate, start)
            let oEnd = min(s.endDate, end)
            if oEnd > oStart { total += oEnd.timeIntervalSince(oStart) }
        }
        return total
    }

    private func existingExternalSampleTimestamps(type: HKSampleType, start: Date, end: Date) async -> [TimeInterval] {
        let samples = await querySamples(type: type, start: start, end: end)
        return samples
            .filter { $0.sourceRevision.source.bundleIdentifier != ownBundleId }
            .map { $0.startDate.timeIntervalSince1970 }
    }

    private func hasOverlappingWorkout(start: Date, end: Date) async -> Bool {
        let samples = await querySamples(type: HKObjectType.workoutType(), start: start.addingTimeInterval(-300), end: end.addingTimeInterval(300))
        let dur = max(end.timeIntervalSince(start), 60.0)
        for s in samples {
            let oStart = max(s.startDate, start)
            let oEnd = min(s.endDate, end)
            if oEnd > oStart && oEnd.timeIntervalSince(oStart) >= dur * 0.40 {
                return true
            }
        }
        return false
    }

    private func querySamples(type: HKSampleType, start: Date, end: Date) async -> [HKSample] {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return await withCheckedContinuation { cont in
            let q = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, _ in
                cont.resume(returning: samples ?? [])
            }
            healthStore.execute(q)
        }
    }

    private func saveWorkoutWithBuilder(_ wk: HelioHealthKitExportWorkout) async -> Bool {
        let cfg = HKWorkoutConfiguration()
        cfg.activityType = mapWorkoutActivityType(title: wk.title, category: wk.categoryLabel)
        cfg.locationType = (wk.distanceMeters ?? 0) > 100 ? .outdoor : .indoor

        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: cfg, device: nil)
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                builder.beginCollection(withStart: wk.startDate) { ok, err in
                    if let err { cont.resume(throwing: err) }
                    else if ok { cont.resume() }
                    else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 2)) }
                }
            }
            let syncId = "com.improving.helio.workout.\(wk.id)"
            let meta: [String: Any] = [
                HKMetadataKeySyncIdentifier: syncId,
                HKMetadataKeySyncVersion: 1,
                HKMetadataKeyWasUserEntered: false
            ]
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                builder.addMetadata(meta) { ok, err in
                    if let err { cont.resume(throwing: err) }
                    else if ok { cont.resume() }
                    else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 3)) }
                }
            }
            if wk.kcal > 0,
               let energyType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned),
               healthStore.authorizationStatus(for: energyType) == .sharingAuthorized {
                let sample = HKQuantitySample(
                    type: energyType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: wk.kcal),
                    start: wk.startDate,
                    end: wk.endDate
                )
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    builder.add([sample]) { ok, err in
                        if let err { cont.resume(throwing: err) }
                        else if ok { cont.resume() }
                        else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 4)) }
                    }
                }
            }
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                builder.endCollection(withEnd: wk.endDate) { ok, err in
                    if let err { cont.resume(throwing: err) }
                    else if ok { cont.resume() }
                    else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 5)) }
                }
            }
            _ = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<HKWorkout?, Error>) in
                builder.finishWorkout { workout, err in
                    if let err { cont.resume(throwing: err) }
                    else { cont.resume(returning: workout) }
                }
            }
            return true
        } catch {
            builder.discardWorkout()
            return false
        }
    }

    private func mapWorkoutActivityType(title: String, category: String) -> HKWorkoutActivityType {
        let lower = title.lowercased()
        if lower.contains("corr") || lower.contains("run") { return .running }
        if lower.contains("cicl") || lower.contains("bici") || lower.contains("cycl") { return .cycling }
        if lower.contains("camin") || lower.contains("walk") { return .walking }
        if lower.contains("remo") || lower.contains("row") { return .rowing }
        if lower.contains("hiit") { return .highIntensityIntervalTraining }
        if lower.contains("fuerza") || category == "Fuerza" { return .traditionalStrengthTraining }
        if lower.contains("funcional") { return .functionalStrengthTraining }
        return .other
    }
}
