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
    private var authInFlight = false
    private var lastVitalsRefreshAt: Date = .distantPast

    func start() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        guard let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return }

        // Expire stale live HR readings (> 30 min old) so yesterday's BPM never shows as "live"
        if let lastDt = lastSampleDate, Date().timeIntervalSince(lastDt) > 1800 {
            currentBpm = nil
            lastSampleDate = nil
        }

        if !didRequestAuth {
            // Guard against back-to-back `.onAppear` / `.scenePhase` calls racing before user approves!
            guard !authInFlight else { return }
            authInFlight = true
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
            healthStore.requestAuthorization(toShare: nil, read: readTypes) { [weak self] ok, _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.authInFlight = false
                    self.didRequestAuth = true
                    self.healthKitAuthorized = ok
                    if ok {
                        self.launchAnchoredHrQuery(hrType: hrType)
                        self.refreshWristVitals(force: true)
                    }
                }
            }
        } else {
            if activeQuery == nil {
                launchAnchoredHrQuery(hrType: hrType)
            }
            refreshWristVitals(force: false)
        }
    }

    func stop() {
        if let q = activeQuery {
            healthStore.stop(q)
            activeQuery = nil
        }
    }

    func refreshWristVitals(force: Bool = false) {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        let now = Date()
        if !force && now.timeIntervalSince(lastVitalsRefreshAt) < 45 { return }
        lastVitalsRefreshAt = now

        // Restrict vitals to TODAY's calendar day so yesterday's vitals NEVER leak past midnight!
        let startOfToday = Calendar.current.startOfDay(for: now)
        fetchLatestQuantitySince(.heartRateVariabilitySDNN, unit: HKUnit.secondUnit(with: .milli), since: startOfToday) { [weak self] v in
            if let v, (5...300).contains(v) { self?.latestHrvMs = (v * 10.0).rounded() / 10.0 } else { self?.latestHrvMs = nil }
        }
        fetchLatestQuantitySince(.restingHeartRate, unit: HKUnit.count().unitDivided(by: .minute()), since: startOfToday) { [weak self] v in
            if let v, (30...140).contains(v) { self?.latestRestingHrBpm = (v * 10.0).rounded() / 10.0 } else { self?.latestRestingHrBpm = nil }
        }
        fetchLatestQuantitySince(.respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), since: startOfToday) { [weak self] v in
            if let v, (6...40).contains(v) { self?.latestRespRateRpm = (v * 10.0).rounded() / 10.0 } else { self?.latestRespRateRpm = nil }
        }
        fetchLatestQuantitySince(.oxygenSaturation, unit: HKUnit.percent(), since: startOfToday) { [weak self] v in
            if let v {
                let pct = v <= 1.0 ? v * 100.0 : v
                if (70...100).contains(pct) { self?.latestSpo2Pct = (pct * 10.0).rounded() / 10.0 } else { self?.latestSpo2Pct = nil }
            } else {
                self?.latestSpo2Pct = nil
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
        let startLookback = Date().addingTimeInterval(-30 * 60)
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

    private func fetchLatestQuantitySince(
        _ id: HKQuantityTypeIdentifier,
        unit: HKUnit,
        since start: Date,
        completion: @escaping @MainActor (Double?) -> Void
    ) {
        guard let qType = HKQuantityType.quantityType(forIdentifier: id) else { return }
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
