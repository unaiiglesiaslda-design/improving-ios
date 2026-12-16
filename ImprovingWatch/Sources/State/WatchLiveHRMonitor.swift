import Foundation
import HealthKit

/// Foreground watchOS HealthKit live reader providing immediate wrist telemetry:
/// - Anchored live Heart Rate (4h lookback + real-time updates)
/// - Latest 24h HRV (SDNN), Resting HR, Respiratory Rate, SpO2, today's Active kcal & Steps
/// Used as a real live supplement on the wrist alongside the iPhone's fused WHOOP+Watch snapshot.
/// Starts in foreground and stops anchored queries on background so it uses zero background battery.
@MainActor
final class WatchLiveHRMonitor: ObservableObject {
    @Published var currentBpm: Int? = nil
    @Published var lastSampleDate: Date? = nil
    @Published var latestHrvMs: Double? = nil
    @Published var latestRestingHrBpm: Double? = nil
    @Published var latestRespRateRpm: Double? = nil
    @Published var latestSpo2Pct: Double? = nil
    @Published var todayActiveKcal: Int? = nil
    @Published var todaySteps: Int? = nil
    @Published var healthKitAuthorized: Bool = false

    private let healthStore = HKHealthStore()
    private var activeQuery: HKAnchoredObjectQuery? = nil
    private var didRequestAuth = false

    func start() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        guard let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return }

        if !didRequestAuth {
            var readTypes: Set<HKObjectType> = [hrType]
            let ids: [HKQuantityTypeIdentifier] = [
                .heartRateVariabilitySDNN,
                .restingHeartRate,
                .respiratoryRate,
                .oxygenSaturation,
                .activeEnergyBurned,
                .stepCount
            ]
            for id in ids {
                if let qt = HKQuantityType.quantityType(forIdentifier: id) {
                    readTypes.insert(qt)
                }
            }
            if let sleepType = HKCategoryType.categoryType(forIdentifier: .sleepAnalysis) {
                readTypes.insert(sleepType)
            }
            didRequestAuth = true
            healthStore.requestAuthorization(toShare: nil, read: readTypes) { [weak self] ok, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.healthKitAuthorized = ok
                    if ok {
                        self.launchAnchoredHrQuery(hrType: hrType)
                        self.refreshWristVitals()
                    }
                }
            }
        } else {
            if activeQuery == nil {
                launchAnchoredHrQuery(hrType: hrType)
            }
            refreshWristVitals()
        }
    }

    func stop() {
        if let q = activeQuery {
            healthStore.stop(q)
            activeQuery = nil
        }
    }

    func refreshWristVitals() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        fetchLatestQuantity(.heartRateVariabilitySDNN, unit: HKUnit.secondUnit(with: .milli), lookbackHours: 36) { [weak self] v in
            if let v, (5...300).contains(v) { self?.latestHrvMs = (v * 10.0).rounded() / 10.0 }
        }
        fetchLatestQuantity(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), lookbackHours: 36) { [weak self] v in
            if let v, (30...140).contains(v) { self?.latestRestingHrBpm = (v * 10.0).rounded() / 10.0 }
        }
        fetchLatestQuantity(.respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), lookbackHours: 36) { [weak self] v in
            if let v, (6...40).contains(v) { self?.latestRespRateRpm = (v * 10.0).rounded() / 10.0 }
        }
        fetchLatestQuantity(.oxygenSaturation, unit: HKUnit.percent(), lookbackHours: 36) { [weak self] v in
            if let v {
                let pct = v <= 1.0 ? v * 100.0 : v
                if (70...100).contains(pct) { self?.latestSpo2Pct = (pct * 10.0).rounded() / 10.0 }
            }
        }
        fetchTodayCumulativeSum(.activeEnergyBurned, unit: .kilocalorie()) { [weak self] v in
            if let v, v >= 0 { self?.todayActiveKcal = Int(v.rounded()) }
        }
        fetchTodayCumulativeSum(.stepCount, unit: .count()) { [weak self] v in
            if let v, v >= 0 { self?.todaySteps = Int(v.rounded()) }
        }
    }

    private func launchAnchoredHrQuery(hrType: HKQuantityType) {
        guard activeQuery == nil else { return }
        let startLookback = Date().addingTimeInterval(-4 * 3600)
        let pred = HKQuery.predicateForSamples(withStart: startLookback, end: nil, options: .strictStartDate)

        let query = HKAnchoredObjectQuery(
            type: hrType,
            predicate: pred,
            anchor: nil,
            limit: HKObjectQueryNoLimit
        ) { [weak self] _, samples, _, _, _ in
            self?.consume(samples: samples)
        }
        query.updateHandler = { [weak self] _, samples, _, _, _ in
            self?.consume(samples: samples)
        }
        activeQuery = query
        healthStore.execute(query)
    }

    private func fetchLatestQuantity(
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        lookbackHours: Double,
        completion: @escaping @MainActor (Double?) -> Void
    ) {
        guard let qType = HKQuantityType.quantityType(forIdentifier: id) else { return }
        let start = Date().addingTimeInterval(-lookbackHours * 3600)
        let pred = HKQuery.predicateForSamples(withStart: start, end: nil, options: .strictStartDate)
        let sort = NSSortDescriptor(key: HKSampleSortIdentifierEndDate, ascending: false)
        let query = HKSampleQuery(sampleType: qType, predicate: pred, limit: 1, sortDescriptors: [sort]) { _, samples, _ in
            let val = (samples?.first as? HKQuantitySample)?.quantity.doubleValue(for: unit)
            Task { @MainActor in
                completion(val)
            }
        }
        healthStore.execute(query)
    }

    private func fetchTodayCumulativeSum(
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        completion: @escaping @MainActor (Double?) -> Void
    ) {
        guard let qType = HKQuantityType.quantityType(forIdentifier: id) else { return }
        let startOfDay = Calendar.current.startOfDay(for: Date())
        let pred = HKQuery.predicateForSamples(withStart: startOfDay, end: Date(), options: .strictStartDate)
        let query = HKStatisticsQuery(quantityType: qType, quantitySamplePredicate: pred, options: .cumulativeSum) { _, stats, _ in
            let val = stats?.sumQuantity()?.doubleValue(for: unit)
            Task { @MainActor in
                completion(val)
            }
        }
        healthStore.execute(query)
    }

    nonisolated private func consume(samples: [HKSample]?) {
        guard let qSamples = samples as? [HKQuantitySample], let latest = qSamples.max(by: { $0.endDate < $1.endDate }) else {
            return
        }
        let unit = HKUnit.count().unitDivided(by: .minute())
        let bpm = Int(latest.quantity.doubleValue(for: unit).rounded())
        let dt = latest.endDate
        guard (30...235).contains(bpm) else { return }
        Task { @MainActor [weak self] in
            self?.currentBpm = bpm
            self?.lastSampleDate = dt
        }
    }
}
