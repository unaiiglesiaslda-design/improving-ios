import Foundation
import HealthKit

/// Lightweight foreground-only live heart rate observer for Apple Watch (`HKAnchoredObjectQuery`).
/// Starts ONLY in `.onAppear` and stops immediately in `.onDisappear` so it consumes ZERO background battery.
@MainActor
final class WatchLiveHRMonitor: ObservableObject {
    @Published var currentBpm: Int? = nil
    @Published var lastSampleDate: Date? = nil

    private let healthStore = HKHealthStore()
    private var activeQuery: HKAnchoredObjectQuery? = nil
    private var authorized = false

    func start() {
        guard HKHealthStore.isHealthDataAvailable() else { return }
        guard activeQuery == nil else { return }
        guard let hrType = HKQuantityType.quantityType(forIdentifier: .heartRate) else { return }

        if !authorized {
            healthStore.requestAuthorization(toShare: nil, read: [hrType]) { [weak self] ok, _ in
                Task { @MainActor [weak self] in
                    guard let self, ok else { return }
                    self.authorized = true
                    self.launchAnchoredQuery(hrType: hrType)
                }
            }
        } else {
            launchAnchoredQuery(hrType: hrType)
        }
    }

    func stop() {
        if let q = activeQuery {
            healthStore.stop(q)
            activeQuery = nil
        }
    }

    private func launchAnchoredQuery(hrType: HKQuantityType) {
        guard activeQuery == nil else { return }
        let startLookback = Date().addingTimeInterval(-15 * 60)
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
