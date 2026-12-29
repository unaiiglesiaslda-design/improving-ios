import Foundation
import HealthKit
import CoreLocation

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

public struct HelioHealthKitExportRoutePoint: Sendable {
    public let latitude: Double
    public let longitude: Double
    public let altitudeMeters: Double?
    public let speedMps: Double?
    public let date: Date

    public init(
        latitude: Double,
        longitude: Double,
        altitudeMeters: Double? = nil,
        speedMps: Double? = nil,
        date: Date
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeMeters = altitudeMeters
        self.speedMps = speedMps
        self.date = date
    }
}

public struct HelioHealthKitExportPauseInterval: Sendable {
    public let pauseDate: Date
    public let resumeDate: Date

    public init(pauseDate: Date, resumeDate: Date) {
        self.pauseDate = pauseDate
        self.resumeDate = resumeDate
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
    public let elevationGainMeters: Double?
    public let hrSamples: [HelioHealthKitExportPoint]
    public let routePoints: [HelioHealthKitExportRoutePoint]
    public let pauseIntervals: [HelioHealthKitExportPauseInterval]

    public init(
        id: String,
        categoryLabel: String,
        title: String,
        startDate: Date,
        endDate: Date,
        kcal: Double,
        distanceMeters: Double? = nil,
        elevationGainMeters: Double? = nil,
        hrSamples: [HelioHealthKitExportPoint] = [],
        routePoints: [HelioHealthKitExportRoutePoint] = [],
        pauseIntervals: [HelioHealthKitExportPauseInterval] = []
    ) {
        self.id = id
        self.categoryLabel = categoryLabel
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.kcal = kcal
        self.distanceMeters = distanceMeters
        self.elevationGainMeters = elevationGainMeters
        self.hrSamples = hrSamples
        self.routePoints = routePoints
        self.pauseIntervals = pauseIntervals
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
/// - Tags every sample and workout with `HKDevice("Amazfit Helio Strap")` and deterministic
///   `HKMetadataKeySyncIdentifier` (`com.improving.helio.*`) + `HKMetadataKeySyncVersion`.
/// - Pre-checks existing external (Apple Watch / Zepp) AND own previously written samples in the
///   same window so enabling this export NEVER duplicates Watch, Zepp, or prior Helio records.
/// - Writes full workout telemetry: active energy, distance (`distanceWalkingRunning`/`distanceCycling`),
///   workout HR samples, elevation ascended, pause/resume `HKWorkoutEvent`s, and `HKWorkoutRouteBuilder` GPS route.
public final class HealthKitHelioExporter: @unchecked Sendable {

    public static let shared = HealthKitHelioExporter()

    private let healthStore = HKHealthStore()
    private let ownBundleId: String = Bundle.main.bundleIdentifier ?? "com.improving.health.ios"

    private var helioDevice: HKDevice {
        HKDevice(
            name: "Amazfit Helio Strap",
            manufacturer: "Amazfit",
            model: "A2445",
            hardwareVersion: nil,
            firmwareVersion: nil,
            softwareVersion: nil,
            localIdentifier: "com.improving.helio.a2445",
            udiDeviceIdentifier: nil
        )
    }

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
        if let t = HKObjectType.quantityType(forIdentifier: .distanceWalkingRunning) { types.insert(t) }
        if let t = HKObjectType.quantityType(forIdentifier: .distanceCycling) { types.insert(t) }
        types.insert(HKObjectType.workoutType())
        types.insert(HKSeriesType.workoutRoute())
        return types
    }

    public func hasAnyWriteAuthorization() -> Bool {
        Self.writableShareTypes.contains { healthStore.authorizationStatus(for: $0) == .sharingAuthorized }
    }

    public func hasUndeterminedWriteAuthorization() -> Bool {
        Self.writableShareTypes.contains { healthStore.authorizationStatus(for: $0) == .notDetermined }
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
        var failedBatches = 0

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

        let dev = helioDevice
        let cal = Calendar.current

        for day in payloads {
            // 1. Sleep stages (skip if Apple Watch, Zepp, or own prior Helio write already covers >= 30 min)
            if canWriteSleep, let sType = sleepType, let slStart = day.sleepStart, let slEnd = day.sleepEnd, slEnd > slStart, !day.sleepStages.isEmpty {
                let extSleepSec = await existingExternalDurationSeconds(type: sType, start: slStart.addingTimeInterval(-600), end: slEnd.addingTimeInterval(600))
                let ownIds = await existingOwnSyncIds(type: sType, start: slStart.addingTimeInterval(-600), end: slEnd.addingTimeInterval(600))
                if extSleepSec >= 1800 {
                    skipped += 1
                } else {
                    var sleepBatch: [HKObject] = []
                    for st in day.sleepStages where st.endDate > st.startDate {
                        let hkVal: Int
                        switch st.stageCode {
                        case 0: hkVal = HKCategoryValueSleepAnalysis.awake.rawValue
                        case 1: hkVal = HKCategoryValueSleepAnalysis.asleepREM.rawValue
                        case 3: hkVal = HKCategoryValueSleepAnalysis.asleepDeep.rawValue
                        default: hkVal = HKCategoryValueSleepAnalysis.asleepCore.rawValue
                        }
                        let syncId = "com.improving.helio.sleep.\(day.dateIso).\(Int64(st.startDate.timeIntervalSince1970)).\(st.stageCode)"
                        if ownIds.contains(syncId) {
                            skipped += 1
                            continue
                        }
                        let meta: [String: Any] = [
                            HKMetadataKeySyncIdentifier: syncId,
                            HKMetadataKeySyncVersion: 1,
                            HKMetadataKeyWasUserEntered: false
                        ]
                        sleepBatch.append(HKCategorySample(type: sType, value: hkVal, start: st.startDate, end: st.endDate, device: dev, metadata: meta))
                    }
                    if !sleepBatch.isEmpty {
                        if await saveBatch(sleepBatch) { totalSamples += sleepBatch.count } else { failedBatches += 1 }
                    }
                }
            }

            // 2. Dense overnight HRV (skip timestamps within ±90s of external Watch/Zepp OR already exported by us)
            if canWriteHrv, let qType = hrvType, !day.hrvSamples.isEmpty {
                let minD = day.hrvSamples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.hrvSamples.map(\.date).max()!.addingTimeInterval(120)
                let (extTimes, ownIds) = await existingTimestampsAndOwnSyncIds(type: qType, start: minD, end: maxD)
                let unit = HKUnit.secondUnit(with: .milli)
                var batch: [HKObject] = []
                for pt in day.hrvSamples where (3.0...350.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    let syncId = "com.improving.helio.hrv.\(day.dateIso).\(Int64(ep))"
                    if ownIds.contains(syncId) || extTimes.contains(where: { abs($0 - ep) <= 90.0 }) {
                        skipped += 1
                        continue
                    }
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    batch.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value), start: pt.date, end: pt.date, device: dev, metadata: meta))
                }
                if !batch.isEmpty {
                    if await saveBatch(batch) { totalSamples += batch.count } else { failedBatches += 1 }
                }
            }

            // 3. Resting HR (full calendar-day dedup against external Watch/Zepp AND own prior export!)
            if canWriteRhr, let qType = rhrType, let rhr = day.restingHrBpm, (30.0...130.0).contains(rhr), let rDate = day.restingHrDate {
                let dayStart = cal.startOfDay(for: rDate)
                let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? rDate.addingTimeInterval(86_400)
                let (extTimes, ownIds) = await existingTimestampsAndOwnSyncIds(type: qType, start: dayStart, end: dayEnd)
                let syncId = "com.improving.helio.rhr.\(day.dateIso)"
                if !extTimes.isEmpty || ownIds.contains(syncId) {
                    skipped += 1
                } else {
                    let unit = HKUnit.count().unitDivided(by: .minute())
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    let sample = HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: rhr), start: rDate, end: rDate, device: dev, metadata: meta)
                    if await saveBatch([sample]) { totalSamples += 1 } else { failedBatches += 1 }
                }
            }

            // 4. Overnight / intraday HR (5-min aggregated points, skip ±90s external overlap & own prior export)
            if canWriteHr, let qType = hrType, !day.hrSamples.isEmpty {
                let minD = day.hrSamples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.hrSamples.map(\.date).max()!.addingTimeInterval(120)
                let (extTimes, ownIds) = await existingTimestampsAndOwnSyncIds(type: qType, start: minD, end: maxD)
                let unit = HKUnit.count().unitDivided(by: .minute())
                var batch: [HKObject] = []
                for pt in day.hrSamples where (28.0...235.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    let syncId = "com.improving.helio.hr.\(day.dateIso).\(Int64(ep))"
                    if ownIds.contains(syncId) || extTimes.contains(where: { abs($0 - ep) <= 90.0 }) { continue }
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    batch.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value), start: pt.date, end: pt.date, device: dev, metadata: meta))
                }
                if !batch.isEmpty {
                    if await saveBatch(batch) { totalSamples += batch.count } else { failedBatches += 1 }
                }
            }

            // 5. SpO2 (0.0...1.0 fraction in HealthKit)
            if canWriteSpo2, let qType = spo2Type, !day.spo2Samples.isEmpty {
                let minD = day.spo2Samples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.spo2Samples.map(\.date).max()!.addingTimeInterval(120)
                let (extTimes, ownIds) = await existingTimestampsAndOwnSyncIds(type: qType, start: minD, end: maxD)
                let unit = HKUnit.percent()
                var batch: [HKObject] = []
                for pt in day.spo2Samples where (70.0...100.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    let syncId = "com.improving.helio.spo2.\(day.dateIso).\(Int64(ep))"
                    if ownIds.contains(syncId) || extTimes.contains(where: { abs($0 - ep) <= 90.0 }) { continue }
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    batch.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value / 100.0), start: pt.date, end: pt.date, device: dev, metadata: meta))
                }
                if !batch.isEmpty {
                    if await saveBatch(batch) { totalSamples += batch.count } else { failedBatches += 1 }
                }
            }

            // 6. Respiratory Rate (breaths/min)
            if canWriteResp, let qType = respType, !day.respSamples.isEmpty {
                let minD = day.respSamples.map(\.date).min()!.addingTimeInterval(-120)
                let maxD = day.respSamples.map(\.date).max()!.addingTimeInterval(120)
                let (extTimes, ownIds) = await existingTimestampsAndOwnSyncIds(type: qType, start: minD, end: maxD)
                let unit = HKUnit.count().unitDivided(by: .minute())
                var batch: [HKObject] = []
                for pt in day.respSamples where (6.0...40.0).contains(pt.value) {
                    let ep = pt.date.timeIntervalSince1970
                    let syncId = "com.improving.helio.resp.\(day.dateIso).\(Int64(ep))"
                    if ownIds.contains(syncId) || extTimes.contains(where: { abs($0 - ep) <= 90.0 }) { continue }
                    let meta: [String: Any] = [HKMetadataKeySyncIdentifier: syncId, HKMetadataKeySyncVersion: 1]
                    batch.append(HKQuantitySample(type: qType, quantity: HKQuantity(unit: unit, doubleValue: pt.value), start: pt.date, end: pt.date, device: dev, metadata: meta))
                }
                if !batch.isEmpty {
                    if await saveBatch(batch) { totalSamples += batch.count } else { failedBatches += 1 }
                }
            }

            // 7. Workouts (modern HKWorkoutBuilder + distance + HR + elevation + pauses + HKWorkoutRouteBuilder)
            if canWriteWorkout, !day.workouts.isEmpty {
                for wk in day.workouts where wk.endDate > wk.startDate {
                    let syncId = "com.improving.helio.workout.\(wk.id)"
                    let overlap = await hasOverlappingWorkout(start: wk.startDate, end: wk.endDate, syncId: syncId)
                    if overlap {
                        skipped += 1
                        continue
                    }
                    if await saveWorkoutWithBuilder(wk, device: dev) {
                        totalWorkouts += 1
                    } else {
                        failedBatches += 1
                    }
                }
            }
        }

        let summary: String
        if totalSamples == 0 && totalWorkouts == 0 {
            if failedBatches > 0 {
                summary = "Apple Salud rechazó \(failedBatches) bloque(s) (verifica permisos en Salud → Apps → Improving)."
            } else {
                summary = skipped > 0
                    ? "Apple Salud ya tenía tus datos al día (0 duplicados escritos)."
                    : "Sin registros nuevos para exportar a Apple Salud."
            }
        } else {
            let warn = failedBatches > 0 ? " (\(failedBatches) bloque(s) sin permiso)" : ""
            summary = "Exportados \(totalSamples) registros y \(totalWorkouts) entrenos a Apple Salud (sin duplicados)\(warn)."
        }
        return HelioHealthKitExportResult(
            samplesWritten: totalSamples,
            workoutsWritten: totalWorkouts,
            skippedDuplicateBlocks: skipped,
            message: summary
        )
    }

    // MARK: - Deduplication Queries & Modern HKWorkoutBuilder

    private func saveBatch(_ objects: [HKObject]) async -> Bool {
        guard !objects.isEmpty else { return true }
        do {
            try await healthStore.save(objects)
            return true
        } catch {
            return false
        }
    }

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

    private func existingOwnSyncIds(type: HKSampleType, start: Date, end: Date) async -> Set<String> {
        let samples = await querySamples(type: type, start: start, end: end)
        var ids = Set<String>()
        for s in samples where s.sourceRevision.source.bundleIdentifier == ownBundleId {
            if let syncId = s.metadata?[HKMetadataKeySyncIdentifier] as? String {
                ids.insert(syncId)
            }
        }
        return ids
    }

    private func existingTimestampsAndOwnSyncIds(type: HKSampleType, start: Date, end: Date) async -> (extTimes: [TimeInterval], ownSyncIds: Set<String>) {
        let samples = await querySamples(type: type, start: start, end: end)
        var ext: [TimeInterval] = []
        var own = Set<String>()
        for s in samples {
            if s.sourceRevision.source.bundleIdentifier == ownBundleId {
                if let syncId = s.metadata?[HKMetadataKeySyncIdentifier] as? String {
                    own.insert(syncId)
                }
            } else {
                ext.append(s.startDate.timeIntervalSince1970)
            }
        }
        return (ext, own)
    }

    private func hasOverlappingWorkout(start: Date, end: Date, syncId: String) async -> Bool {
        let samples = await querySamples(type: HKObjectType.workoutType(), start: start.addingTimeInterval(-300), end: end.addingTimeInterval(300))
        let dur = max(end.timeIntervalSince(start), 60.0)
        for s in samples {
            if let existingSyncId = s.metadata?[HKMetadataKeySyncIdentifier] as? String, existingSyncId == syncId {
                return true
            }
            let existingDur = max(s.endDate.timeIntervalSince(s.startDate), 60.0)
            let oStart = max(s.startDate, start)
            let oEnd = min(s.endDate, end)
            let minDur = min(dur, existingDur)
            if oEnd > oStart && oEnd.timeIntervalSince(oStart) >= minDur * 0.40 {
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

    private func saveWorkoutWithBuilder(_ wk: HelioHealthKitExportWorkout, device: HKDevice) async -> Bool {
        let actType = mapWorkoutActivityType(title: wk.title, category: wk.categoryLabel)
        let cfg = HKWorkoutConfiguration()
        cfg.activityType = actType
        cfg.locationType = ((wk.distanceMeters ?? 0) > 100 || !wk.routePoints.isEmpty) ? .outdoor : .indoor

        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: cfg, device: device)
        do {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                builder.beginCollection(withStart: wk.startDate) { ok, err in
                    if let err { cont.resume(throwing: err) }
                    else if ok { cont.resume() }
                    else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 2)) }
                }
            }
            let syncId = "com.improving.helio.workout.\(wk.id)"
            var meta: [String: Any] = [
                HKMetadataKeySyncIdentifier: syncId,
                HKMetadataKeySyncVersion: 1,
                HKMetadataKeyWasUserEntered: false,
                HKMetadataKeyIndoorWorkout: cfg.locationType == .indoor
            ]
            if let elev = wk.elevationGainMeters, elev >= 1.0 {
                meta[HKMetadataKeyElevationAscended] = HKQuantity(unit: .meter(), doubleValue: elev)
            }
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                builder.addMetadata(meta) { ok, err in
                    if let err { cont.resume(throwing: err) }
                    else if ok { cont.resume() }
                    else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 3)) }
                }
            }

            // Build workout quantity samples (energy, distance, HR)
            var samplesToAdd: [HKSample] = []
            if wk.kcal > 0,
               let energyType = HKObjectType.quantityType(forIdentifier: .activeEnergyBurned),
               healthStore.authorizationStatus(for: energyType) == .sharingAuthorized {
                samplesToAdd.append(HKQuantitySample(
                    type: energyType,
                    quantity: HKQuantity(unit: .kilocalorie(), doubleValue: wk.kcal),
                    start: wk.startDate,
                    end: wk.endDate,
                    device: device,
                    metadata: [HKMetadataKeySyncIdentifier: "\(syncId).kcal", HKMetadataKeySyncVersion: 1]
                ))
            }
            if let distM = wk.distanceMeters, distM >= 20.0 {
                let distId: HKQuantityTypeIdentifier = (actType == .cycling) ? .distanceCycling : .distanceWalkingRunning
                if let distType = HKObjectType.quantityType(forIdentifier: distId),
                   healthStore.authorizationStatus(for: distType) == .sharingAuthorized {
                    samplesToAdd.append(HKQuantitySample(
                        type: distType,
                        quantity: HKQuantity(unit: .meter(), doubleValue: distM),
                        start: wk.startDate,
                        end: wk.endDate,
                        device: device,
                        metadata: [HKMetadataKeySyncIdentifier: "\(syncId).dist", HKMetadataKeySyncVersion: 1]
                    ))
                }
            }
            if !wk.hrSamples.isEmpty,
               let hrType = HKObjectType.quantityType(forIdentifier: .heartRate),
               healthStore.authorizationStatus(for: hrType) == .sharingAuthorized {
                let bpmUnit = HKUnit.count().unitDivided(by: .minute())
                let strideStep = max(1, wk.hrSamples.count / 360)
                for (idx, pt) in wk.hrSamples.enumerated() where idx % strideStep == 0 {
                    guard (28.0...235.0).contains(pt.value),
                          pt.date >= wk.startDate,
                          pt.date <= wk.endDate else { continue }
                    samplesToAdd.append(HKQuantitySample(
                        type: hrType,
                        quantity: HKQuantity(unit: bpmUnit, doubleValue: pt.value),
                        start: pt.date,
                        end: pt.date,
                        device: device,
                        metadata: [HKMetadataKeySyncIdentifier: "\(syncId).hr.\(Int64(pt.date.timeIntervalSince1970))", HKMetadataKeySyncVersion: 1]
                    ))
                }
            }
            if !samplesToAdd.isEmpty {
                try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                    builder.add(samplesToAdd) { ok, err in
                        if let err { cont.resume(throwing: err) }
                        else if ok { cont.resume() }
                        else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 4)) }
                    }
                }
            }

            // Record pause / resume HKWorkoutEvents when present
            if !wk.pauseIntervals.isEmpty {
                var events: [HKWorkoutEvent] = []
                for p in wk.pauseIntervals where p.resumeDate > p.pauseDate && p.pauseDate >= wk.startDate && p.resumeDate <= wk.endDate {
                    events.append(HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: p.pauseDate, duration: 0), metadata: nil))
                    events.append(HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: p.resumeDate, duration: 0), metadata: nil))
                }
                if !events.isEmpty {
                    try? await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                        builder.addWorkoutEvents(events) { ok, err in
                            if let err { cont.resume(throwing: err) }
                            else if ok { cont.resume() }
                            else { cont.resume(throwing: NSError(domain: "HealthKitHelioExporter", code: 6)) }
                        }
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
            let finishedWorkout = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<HKWorkout?, Error>) in
                builder.finishWorkout { workout, err in
                    if let err { cont.resume(throwing: err) }
                    else { cont.resume(returning: workout) }
                }
            }

            // Attach outdoor GPS route cleanly via HKWorkoutRouteBuilder when authorized & present
            if let savedWorkout = finishedWorkout,
               wk.routePoints.count >= 2,
               healthStore.authorizationStatus(for: HKSeriesType.workoutRoute()) == .sharingAuthorized {
                let clLocations: [CLLocation] = wk.routePoints.map { rp in
                    CLLocation(
                        coordinate: CLLocationCoordinate2D(latitude: rp.latitude, longitude: rp.longitude),
                        altitude: rp.altitudeMeters ?? 0.0,
                        horizontalAccuracy: 8.0,
                        verticalAccuracy: rp.altitudeMeters != nil ? 10.0 : -1.0,
                        course: -1.0,
                        speed: rp.speedMps ?? -1.0,
                        timestamp: rp.date
                    )
                }
                let routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: device)
                let inserted: Bool = await withCheckedContinuation { cont in
                    routeBuilder.insertRouteData(clLocations) { ok, _ in
                        cont.resume(returning: ok)
                    }
                }
                if inserted {
                    let routeMeta: [String: Any] = [
                        HKMetadataKeySyncIdentifier: "\(syncId).route",
                        HKMetadataKeySyncVersion: 1
                    ]
                    let _: HKWorkoutRoute? = await withCheckedContinuation { cont in
                        routeBuilder.finishRoute(with: savedWorkout, metadata: routeMeta) { route, _ in
                            cont.resume(returning: route)
                        }
                    }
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
