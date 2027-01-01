import XCTest
import Observation
import CryptoKit
import Combine
import AVFoundation
import CoreBluetooth
import AppleWatchReader
import WhoopProtocol
import WhoopBLE
#if os(iOS)
import HealthKit
#endif
@testable import Improving

/// Deterministic URLProtocol stub for testing GeminiCoachService and OpenFoodFactsService without network I/O.
private final class P3MockURLProtocol: URLProtocol {
    static let lock = NSLock()
    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    static var requestCount: Int = 0
    static var capturedHosts: [String] = []

    static func reset(handler: @escaping (URLRequest) throws -> (HTTPURLResponse, Data)) {
        lock.lock()
        defer { lock.unlock() }
        self.handler = handler
        self.requestCount = 0
        self.capturedHosts = []
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        P3MockURLProtocol.lock.lock()
        P3MockURLProtocol.requestCount += 1
        if let h = request.url?.host { P3MockURLProtocol.capturedHosts.append(h) }
        let currentHandler = P3MockURLProtocol.handler
        P3MockURLProtocol.lock.unlock()

        guard let currentHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (resp, data) = try currentHandler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

final class P3ServicesAndIntegrationTests: XCTestCase {

    private func makeMockSession() -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [P3MockURLProtocol.self]
        return URLSession(configuration: cfg)
    }

    // MARK: - 1. GeminiCoachService (429 Retry, 401 Immediate Abort, Keyless Privacy Gate)

    func testGeminiCoachService429Retry401AbortAndKeylessPrivacyGate() async throws {
        let session = makeMockSession()
        let service = GeminiCoachService(session: session)

        // A. HTTP 429 with Retry-After: 0 retries cleanly and succeeds on HTTP 200!
        var callNum = 0
        P3MockURLProtocol.reset { req in
            callNum += 1
            let url = req.url ?? URL(string: "https://generativelanguage.googleapis.com")!
            if callNum == 1 {
                let r429 = HTTPURLResponse(url: url, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "0"])!
                return (r429, Data("{\"error\":{\"message\":\"Rate limit\"}}".utf8))
            }
            let okJson = """
            {"candidates":[{"content":{"parts":[{"text":"Tu VFC de 78 ms indica recuperación óptima para entrenar fuerte hoy."}]}}]}
            """
            let r200 = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (r200, Data(okJson.utf8))
        }

        let retryRes = await service.askLiveCoach(
            prompt: "¿Entreno fuerte hoy?",
            apiKey: "AIzaFakeTestKey123",
            selectedModel: "gemini-2.5-flash",
            userName: "Aitor",
            biometricContextJson: "{\"hrv_ms\":78}",
            availableHighlights: ["VFC 78 ms"],
            missingCategories: [],
            history: [],
            allowCloudAI: true,
            allowKeylessFallback: false
        )
        XCTAssertTrue(retryRes.usedLiveCloud)
        XCTAssertTrue(retryRes.text.contains("78 ms"))
        XCTAssertEqual(callNum, 2)

        // B. HTTP 401 API_KEY_INVALID aborts immediately on the first model (no 3-model fanout or pollinations leak!)
        P3MockURLProtocol.reset { req in
            let url = req.url ?? URL(string: "https://generativelanguage.googleapis.com")!
            let r401 = HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)!
            return (r401, Data("{\"error\":{\"message\":\"API_KEY_INVALID\"}}".utf8))
        }
        let abortRes = await service.askLiveCoach(
            prompt: "Hola",
            apiKey: "AIzaInvalidKey",
            selectedModel: "gemini-2.5-flash",
            userName: "Aitor",
            biometricContextJson: "{}",
            availableHighlights: [],
            missingCategories: [],
            history: [],
            allowCloudAI: true,
            allowKeylessFallback: false
        )
        XCTAssertFalse(abortRes.usedLiveCloud)
        XCTAssertEqual(P3MockURLProtocol.requestCount, 1)
        XCTAssertFalse(P3MockURLProtocol.capturedHosts.contains("text.pollinations.ai"))

        // C. With empty API key & allowKeylessFallback == false, ZERO external network requests are sent!
        P3MockURLProtocol.reset { req in
            let url = req.url ?? URL(string: "https://example.com")!
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data())
        }
        let offlineRes = await service.askLiveCoach(
            prompt: "Resumen",
            apiKey: "",
            selectedModel: "auto",
            userName: "Aitor",
            biometricContextJson: "{}",
            availableHighlights: [],
            missingCategories: [],
            history: [],
            allowCloudAI: true,
            allowKeylessFallback: false
        )
        XCTAssertFalse(offlineRes.usedLiveCloud)
        XCTAssertEqual(P3MockURLProtocol.requestCount, 0)
    }

    func testGeminiModelRankingWeeklyParserAndSanitizer() {
        let ranked = GeminiCoachService.rankDiscoveredModels([
            ("models/text-embedding-004", ["embedContent"]),
            ("models/gemini-2.5-flash-lite", ["generateContent"]),
            ("models/gemini-3.1-flash-lite", ["generateContent"]),
            ("models/gemma-3-27b", ["generateContent"]),
            ("models/gemini-2.5-flash-native-audio", ["generateContent"]),
            ("models/gemini-3-flash", ["generateContent"])
        ])
        XCTAssertEqual(ranked.first, "gemini-3.1-flash-lite")
        XCTAssertTrue(ranked.contains("gemini-3-flash"))
        XCTAssertFalse(ranked.contains("gemma-3-27b"))
        XCTAssertFalse(ranked.contains("gemini-2.5-flash-native-audio"))

        let weeklyJson = """
        {"headline":"Semana en ascenso","takeaways":["VFC estable toda la semana","Mantener 8h de sueño"]}
        """
        let parsed = GeminiCoachService.parseWeeklyReviewJson(
            weeklyJson,
            weekKey: "2026-W48",
            generatedAt: "10:00",
            modelUsed: "gemini-3-flash",
            isLiveAI: true
        )
        XCTAssertEqual(parsed?.headline, "Semana en ascenso")
        XCTAssertEqual(parsed?.takeaways.first, "VFC estable toda la semana")

        let sanitized = GeminiCoachService.sanitizeDirectHumanText("Opinión IA: **Buen ritmo** (sin fatiga)")
        XCTAssertFalse(sanitized.contains("**"))
        XCTAssertFalse(sanitized.contains("("))
        XCTAssertFalse(sanitized.lowercased().hasPrefix("opinión"))
    }

    // MARK: - 2. OpenFoodFactsService (503 Retry, JSON Decode & Cache Hit)

    func testOpenFoodFactsRetryDecodeAndMemoryCache() async {
        let session = makeMockSession()
        let barcode = "8412345999001"
        var offCalls = 0
        P3MockURLProtocol.reset { req in
            offCalls += 1
            let url = req.url ?? URL(string: "https://world.openfoodfacts.org")!
            if offCalls == 1 {
                return (HTTPURLResponse(url: url, statusCode: 503, httpVersion: nil, headerFields: nil)!, Data())
            }
            let payload = """
            {
              "status": 1,
              "product": {
                "code": "\(barcode)",
                "product_name_es": "Yogur Griego Natural",
                "brands": "Improving Dairy",
                "serving_quantity": 125,
                "nutriscore_grade": "a",
                "nova_group": 1,
                "nutriments": {
                  "energy-kcal_100g": 95,
                  "proteins_100g": 9.5,
                  "carbohydrates_100g": 3.8,
                  "fat_100g": 4.5,
                  "sugars_100g": 3.5,
                  "salt_100g": 0.12,
                  "fiber_100g": 0.0,
                  "calcium_100g": 0.14
                }
              }
            }
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(payload.utf8))
        }

        let first = await OpenFoodFactsService.lookupProduct(barcode: barcode, session: session)
        XCTAssertNil(first.errorMessage)
        XCTAssertEqual(first.product?.productName, "Yogur Griego Natural")
        XCTAssertEqual(offCalls, 2)

        let meal = first.product?.toMealEstimate(grams: 200)
        XCTAssertEqual(meal?.kcal, 190)
        XCTAssertEqual(meal?.proteinG, 19)

        // Second lookup must hit memory cache with ZERO extra HTTP requests!
        let cached = await OpenFoodFactsService.lookupProduct(barcode: barcode, session: session)
        XCTAssertEqual(cached.product?.productName, "Yogur Griego Natural")
        XCTAssertEqual(offCalls, 2)
    }

    // MARK: - 3. WhoopExportImporter Real CSV Ingestion

    func testWhoopExportImporterParsesCyclesSleepsAndWorkouts() {
        let cyclesCsv = """
        Cycle start time,Recovery score %,Resting heart rate (bpm),Heart rate variability (ms),Day Strain,Blood oxygen %,Respiratory rate (rpm),Sleep performance %
        2026-11-20 23:10:00,84,49,81.5,14.2,98.2,14.3,91
        """
        let sleepsCsv = """
        Wake onset,Asleep duration (min),In bed duration (min),Deep (SWS) duration (min),REM duration (min),Sleep performance %
        2026-11-20 07:20:00,468,495,94,108,91
        """
        let workoutsCsv = """
        Workout start time,Activity name,Duration (min),Average HR (bpm),Activity Strain,Energy burned (cal)
        2026-11-20 18:00:00,Running,45,158,13.6,540
        """

        let res = WhoopExportImporter.parseNamedCsvs([
            ("physiological_cycles.csv", Data(cyclesCsv.utf8)),
            ("sleeps.csv", Data(sleepsCsv.utf8)),
            ("workouts.csv", Data(workoutsCsv.utf8))
        ])

        XCTAssertNil(res.errorMessage)
        XCTAssertEqual(res.days.count, 1)
        let day = res.days["2026-11-20"]
        XCTAssertEqual(day?.recoveryPct, 84)
        XCTAssertEqual(day?.restingHrBpm, 49)
        XCTAssertEqual(day?.hrvMs, 81.5)
        XCTAssertEqual(day?.hrvMethodLabel, "RMSSD · WHOOP")
        XCTAssertEqual(day?.asleepMinutes, 468)
        XCTAssertEqual(day?.deepMinutes, 94)
        XCTAssertEqual(day?.remMinutes, 108)
        XCTAssertEqual(day?.workouts.count, 1)
        XCTAssertEqual(day?.workouts.first?.title, "Running")
    }

    // MARK: - 4. ZipArchiveReader Stored Roundtrip + ZIP-Bomb Rejection

    private func buildSyntheticStoredZip(entryName: String, payload: Data, fakeUncompressedSize: UInt32? = nil) -> Data {
        func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)] }
        func le32(_ v: UInt32) -> [UInt8] {
            [UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)]
        }
        let nameBytes = [UInt8](entryName.utf8)
        let compSize = UInt32(payload.count)
        let uncompSize = fakeUncompressedSize ?? compSize

        var out: [UInt8] = []
        // Local file header (0x04034b50)
        out += [0x50, 0x4B, 0x03, 0x04]
        out += le16(20) // version needed
        out += le16(0)  // flags
        out += le16(0)  // method 0 = stored
        out += le16(0) + le16(0) // time/date
        out += le32(0)  // crc32 (unused by reader)
        out += le32(compSize)
        out += le32(uncompSize)
        out += le16(UInt16(nameBytes.count))
        out += le16(0)  // extra len
        out += nameBytes
        out += [UInt8](payload)

        let cdOffset = UInt32(out.count)
        // Central directory header (0x02014b50)
        out += [0x50, 0x4B, 0x01, 0x02]
        out += le16(20) + le16(20)
        out += le16(0) + le16(0) // flags + method stored
        out += le16(0) + le16(0) // time/date
        out += le32(0) // crc
        out += le32(compSize)
        out += le32(uncompSize)
        out += le16(UInt16(nameBytes.count))
        out += le16(0) + le16(0) // extra + comment
        out += le16(0) + le16(0) // disk + internal attrs
        out += le32(0) // external attrs
        out += le32(0) // local header offset
        out += nameBytes

        let cdSize = UInt32(out.count) - cdOffset
        // End of central directory (0x06054b50)
        out += [0x50, 0x4B, 0x05, 0x06]
        out += le16(0) + le16(0)
        out += le16(1) + le16(1)
        out += le32(cdSize)
        out += le32(cdOffset)
        out += le16(0)
        return Data(out)
    }

    func testZipArchiveReaderRoundTripAndZipBombProtection() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_zip_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // A. Valid stored ZIP round-trip
        let expectedXml = Data("<HealthData locale=\"es_ES\"></HealthData>".utf8)
        let validZipUrl = tmpDir.appendingPathComponent("valid.zip")
        try buildSyntheticStoredZip(entryName: "apple_health_export/export.xml", payload: expectedXml).write(to: validZipUrl)

        let entries = try ZipArchiveReader.listEntries(in: validZipUrl)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.name, "apple_health_export/export.xml")
        let extracted = try ZipArchiveReader.readEntryData(try XCTUnwrap(entries.first), from: validZipUrl)
        XCTAssertEqual(extracted, expectedXml)

        // B. Oversized header (> 1.5 GB cap) triggers ZipError.archiveTooLarge instead of OOM!
        let bombZipUrl = tmpDir.appendingPathComponent("bomb.zip")
        try buildSyntheticStoredZip(entryName: "bomb.xml", payload: Data("abc".utf8), fakeUncompressedSize: 2_000_000_000).write(to: bombZipUrl)
        let bombEntries = try ZipArchiveReader.listEntries(in: bombZipUrl)
        XCTAssertThrowsError(try ZipArchiveReader.readEntryData(try XCTUnwrap(bombEntries.first), from: bombZipUrl)) { err in
            guard case ZipArchiveReader.ZipError.archiveTooLarge = err else {
                XCTFail("Expected ZipError.archiveTooLarge, got \(err)")
                return
            }
        }
    }

    // MARK: - 5. Widget Snapshot, Notification Plan & P3 Regressions

    func testWidgetSnapshotNotificationsAndP3Regressions() throws {
        // Widget snapshot Codable roundtrip
        let snap = ImprovingWidgetSnapshot.placeholder
        let data = try JSONEncoder().encode(snap)
        let decoded = try JSONDecoder().decode(ImprovingWidgetSnapshot.self, from: data)
        XCTAssertEqual(decoded.dateIso, snap.dateIso)
        XCTAssertEqual(decoded.recoveryPct, snap.recoveryPct)
        XCTAssertFalse(decoded.isEmpty)

        // SmartNotificationSettings legacy JSON decode defaults cleanly
        let legacyNotif = try JSONDecoder().decode(SmartNotificationSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(legacyNotif.journalReminderHour, 22)
        XCTAssertEqual(legacyNotif.smartAlarmHour, 7)

        let sleepPlan = LocalNotificationManager.computeSleepNotificationPlan(
            wakeHour: 6, wakeMinute: 30, sleepNeedMinutes: 480, leadMinutes: 30
        )
        XCTAssertEqual(sleepPlan.bedtimeLabel, "22:30")
        XCTAssertEqual(sleepPlan.notifyLabel, "22:00")

        // P3 #103: nonBinary VO2 max & HRR norms sit strictly between female and male norms + observedPeakHr override
        var maleP = UserPhysiologyProfile(ageYears: 30, sex: .male, weightKg: 75, heightCm: 178)
        maleP.birthDateIso = nil
        var femaleP = UserPhysiologyProfile(ageYears: 30, sex: .female, weightKg: 75, heightCm: 178)
        femaleP.birthDateIso = nil
        var nbP = UserPhysiologyProfile(ageYears: 30, sex: .nonBinary, weightKg: 75, heightCm: 178)
        nbP.birthDateIso = nil

        let mNorm = WhoopPhysiologyEngine.computePersonalizedNorms(profile: maleP)
        let fNorm = WhoopPhysiologyEngine.computePersonalizedNorms(profile: femaleP)
        let nbNorm = WhoopPhysiologyEngine.computePersonalizedNorms(profile: nbP, observedPeakHrBpm: 204)
        XCTAssertGreaterThan(nbNorm.vo2GoodThreshold, fNorm.vo2GoodThreshold)
        XCTAssertLessThan(nbNorm.vo2GoodThreshold, mNorm.vo2GoodThreshold)
        XCTAssertGreaterThan(nbNorm.vo2ExcellentThreshold, fNorm.vo2ExcellentThreshold)
        XCTAssertLessThan(nbNorm.vo2ExcellentThreshold, mNorm.vo2ExcellentThreshold)
        XCTAssertEqual(nbNorm.maxHrBpm, 204)

        // P3 #104: HomeLayoutPreferences.isCompactMode backward-compatible Codable
        let legacyLayout = try JSONDecoder().decode(HomeLayoutPreferences.self, from: Data("{}".utf8))
        XCTAssertFalse(legacyLayout.isCompactMode)
        var compactLayout = HomeLayoutPreferences()
        compactLayout.isCompactMode = true
        let layoutRT = try JSONDecoder().decode(HomeLayoutPreferences.self, from: try JSONEncoder().encode(compactLayout))
        XCTAssertTrue(layoutRT.isCompactMode)

        // P3 #89: Unified Spanish FitnessRangeControlBar options
        XCTAssertEqual(FitnessRangeControlBar.options, ["7 d", "30 d", "3 M", "1 A", "Año"])
        XCTAssertEqual(FitnessRangeControlBar.spanDays(for: "7 d"), 7)
        XCTAssertGreaterThanOrEqual(FitnessRangeControlBar.spanDays(for: "Año"), 7)

        // P3 #102: computeMultiPeriodTrendRows does NOT linearly fabricate daily points across a 50-day missing gap!
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: Date())
        let dOld = cal.date(byAdding: .day, value: -60, to: anchor)!
        let dNow = anchor
        let hist: [String: RealBiometricDaySummary] = [
            AppFormatters.isoDayString(from: dOld): RealBiometricDaySummary(dateIso: AppFormatters.isoDayString(from: dOld), vo2MaxMlKgMin: 44.0),
            AppFormatters.isoDayString(from: dNow): RealBiometricDaySummary(dateIso: AppFormatters.isoDayString(from: dNow), vo2MaxMlKgMin: 50.0)
        ]
        let trends = WhoopPhysiologyEngine.computeMultiPeriodTrendRows(history: hist, anchorDate: anchor, extractor: \.vo2MaxMlKgMin)
        let row90 = trends.first(where: { $0.periodDays == 90 })
        // With 60-day gap NOT interpolated, rolling7 only has ~8 populated days instead of 61 fabricated days!
        XCTAssertLessThan(row90?.sparklinePoints.count ?? 99, 20)

        // P3 #114: L10n Spanish defaults
        XCTAssertEqual(L10n.coachTitle, "Coach IA")
        XCTAssertEqual(L10n.basics, "Fundamentos")
        XCTAssertEqual(L10n.yearToDate, "Año")
    }

    // MARK: - 6. WHOOP Parity Suite (Next-Day Lag, Naps, Sleep Consistency, 2+ Vitals Alert, Pace of Aging & Strength RPE)

    @MainActor
    func testWhoopParityFeaturesEndToEnd() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_whoop_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storeUrl = tmpDir.appendingPathComponent("store.json")
        let store = ImprovingStore(persistenceURL: storeUrl)
        store.hasImportedOrPairedRealData = true

        // 1. Sleep Consistency % (tight schedule > 90%, chaotic schedule < 60%)
        let consistent = WhoopPhysiologyEngine.computeSleepConsistencyPercent(sessions: [
            (23 * 60 + 10, 7 * 60 + 15),
            (23 * 60 + 20, 7 * 60 + 20),
            (23 * 60 + 15, 7 * 60 + 10),
            (23 * 60 + 05, 7 * 60 + 15),
        ])
        let erratic = WhoopPhysiologyEngine.computeSleepConsistencyPercent(sessions: [
            (22 * 60, 6 * 60),
            (1 * 60 + 30, 10 * 60),
            (23 * 60, 7 * 60),
            (2 * 60, 11 * 60),
        ])
        XCTAssertGreaterThanOrEqual(consistent ?? 0, 90)
        XCTAssertLessThan(erratic ?? 100, 60)

        // 2. Nap Credit + WHOOP Sleep Coach 3-Mode Planner (100% / 85% / 70%) + Persistence
        let todayIso = store.isoFormatter.string(from: Date())
        store.setSleepGoalPct(100)
        let fullNeed = store.tonightSleepNeedBreakdown.totalMin
        store.logNap(minutes: 60, for: todayIso)
        let afterNapNeed = store.tonightSleepNeedBreakdown.totalMin
        XCTAssertEqual(store.napCreditMinutes(for: todayIso), 51) // 60 * 0.85 = 51 min credit
        XCTAssertLessThan(afterNapNeed, fullNeed)
        store.setSleepGoalPct(70)
        let getByNeed = store.tonightSleepNeedBreakdown.totalMin
        XCTAssertLessThan(getByNeed, afterNapNeed)
        store.flushPersistenceNow()
        let reloaded = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloaded.napMinutes(for: todayIso), 60)
        XCTAssertEqual(reloaded.sleepGoalPct, 70)

        // 3. 2+ Unhealthy Overnight Vitals -> Critical Health Monitor Alert + Automatic Effort Cap Reduction!
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for back in 1...14 {
            let dt = cal.date(byAdding: .day, value: -back, to: today)!
            let iso = store.isoFormatter.string(from: dt)
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                restingHrBpm: 50.0,
                hrvMs: 78.0,
                respRateRpm: 14.0,
                wristTempAbsoluteC: 35.8,
                spo2Percent: 98.0,
                strainPct: 55,
                recoveryPct: 75
            )
        }
        // Normal day first
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 50.0,
            hrvMs: 78.0,
            respRateRpm: 14.0,
            wristTempAbsoluteC: 35.8,
            spo2Percent: 98.0,
            recoveryPct: 75
        )
        store.dataRevision += 1
        let normalRange = store.personalizedEffortTarget(for: todayIso).range
        XCTAssertFalse(store.healthMonitorAlert(for: todayIso).isCritical)

        // Now simulate illness onset: HRV drops sharply, RHR spikes, Wrist Temp elevates!
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 64.0,
            hrvMs: 36.0,
            respRateRpm: 17.5,
            wristTempAbsoluteC: 37.2,
            spo2Percent: 98.0,
            recoveryPct: 75
        )
        store.dataRevision += 1
        let sickAlert = store.healthMonitorAlert(for: todayIso)
        let sickRange = store.personalizedEffortTarget(for: todayIso).range
        XCTAssertTrue(sickAlert.isCritical)
        XCTAssertGreaterThanOrEqual(sickAlert.count, 3)
        XCTAssertLessThan(sickRange.upperBound, normalRange.upperBound - 0.12)

        // 4. WHOOP Healthspan Pace of Aging (improving bio age -> < 1.0x; worsening -> > 1.0x)
        let prof = UserPhysiologyProfile(ageYears: 30, sex: .male, weightKg: 74, heightCm: 178)
        let youngEval = WhoopPhysiologyEngine.computeBiologicalAge(profile: prof, meanRhr: 47, meanHrv: 92, meanSleepHours: 8.0, meanSteps: 11500, vo2Max: 56)
        let olderPrior = WhoopPhysiologyEngine.computeBiologicalAge(profile: prof, meanRhr: 58, meanHrv: 58, meanSleepHours: 6.8, meanSteps: 6000, vo2Max: 44)
        let improvingPace = WhoopPhysiologyEngine.computePaceOfAging(currentEval: youngEval, priorEval: olderPrior)
        XCTAssertLessThan(improvingPace.multiplier, 0.9)
        let worseningPace = WhoopPhysiologyEngine.computePaceOfAging(currentEval: olderPrior, priorEval: youngEval)
        XCTAssertGreaterThan(worseningPace.multiplier, 1.1)

        // 5. Strength Trainer RPE (RPE 9 produces meaningfully higher muscular strain than RPE 3 for identical tonnage!)
        let lowRpe = WhoopPhysiologyEngine.computeWorkoutStrain(durationMin: 45, kcal: 240, avgHrBpm: 0, totalSets: 12, totalVolumeKg: 6000, rpe: 3)
        let highRpe = WhoopPhysiologyEngine.computeWorkoutStrain(durationMin: 45, kcal: 240, avgHrBpm: 0, totalSets: 12, totalVolumeKg: 6000, rpe: 9)
        XCTAssertGreaterThanOrEqual(highRpe.strainPct, lowRpe.strainPct + 8)
        XCTAssertGreaterThan(highRpe.strain21, lowRpe.strain21 + 1.0)
        let sampleSets = [
            StrengthLoggedSet(id: "s1", dateIso: todayIso, exercise: "Sentadilla", reps: 8, weightKg: 100, primaryMuscles: [.cuadriceps], secondaryMuscles: [.gluteos], completed: true)
        ]
        store.logCompletedStrengthSession(title: "Pierna Fuerza", durationMin: 50, kcal: 300, sets: sampleSets, rpe: 9)
        XCTAssertEqual(store.realHistory[todayIso]?.workouts.first?.rpe, 9)
    }

    // MARK: - 7. Bevel & WHOOP Supremacy Suite (Apartado 1 [1,2,4,5,6,7,8] + Apartado 2 [1,2,3])

    @MainActor
    func testBevelAndWhoopSupremacySuiteEndToEnd() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_supremacy_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storeUrl = tmpDir.appendingPathComponent("store.json")
        let store = ImprovingStore(persistenceURL: storeUrl)
        store.hasImportedOrPairedRealData = true
        let todayIso = store.isoFormatter.string(from: Date())
        let cal = Calendar.current
        let yesterdayIso = store.isoFormatter.string(from: cal.date(byAdding: .day, value: -1, to: Date())!)

        // 1. Strength Builder Catalog, Epley 1RM, PRs & Progressive Overload + Auto-Deload scaling
        XCTAssertGreaterThanOrEqual(StrengthCatalogExercise.all.count, 30)
        let benchSet = StrengthLoggedSet(
            id: "b1",
            dateIso: yesterdayIso,
            exercise: "Press banca con barra",
            reps: 8,
            weightKg: 80.0,
            primaryMuscles: [.pectorales],
            secondaryMuscles: [.triceps, .hombros],
            completed: true,
            setKind: .effective,
            rpe: 8,
            rir: 2
        )
        store.strengthLogs = [benchSet]
        XCTAssertEqual(benchSet.estimatedOneRepMaxKg, 80.0 * (1.0 + 8.0 / 30.0), accuracy: 0.05)

        let greenSnap = WhoopPhysiologyEngine.computeExercisePerformanceSnapshot(
            exerciseName: "Press banca con barra",
            logs: store.strengthLogs,
            recoveryPct: 82,
            deloadActive: false
        )
        XCTAssertEqual(greenSnap.suggestedWeightKg, 82.5, accuracy: 0.01)

        let deloadSnap = WhoopPhysiologyEngine.computeExercisePerformanceSnapshot(
            exerciseName: "Press banca con barra",
            logs: store.strengthLogs,
            recoveryPct: 82,
            deloadActive: true
        )
        XCTAssertEqual(deloadSnap.suggestedWeightKg, 67.5, accuracy: 0.01) // 80 * 0.85 rounded to 2.5

        // 2. Quantified Journal, Auto-Sync from Nutrition & 5h Caffeine Half-Life + Fasting Window
        let morningMeal = NutritionMealItem(id: "m1", title: "Huevos y avena", timeLabel: "09:00", kcal: 520, proteinG: 36, carbsG: 50, fatG: 18, qualityScore: 90, fiberG: 8.5)
        let lateCoffee = NutritionMealItem(id: "m2", title: "Doble espresso tarde", timeLabel: "18:00", kcal: 15, proteinG: 0, carbsG: 2, fatG: 0, qualityScore: 80, caffeineMg: 200)
        let lateDinner = NutritionMealItem(id: "m3", title: "Salmón con arroz", timeLabel: "21:30", kcal: 680, proteinG: 48, carbsG: 65, fatG: 22, qualityScore: 88, fiberG: 6.0, omega3G: 2.1)
        store.saveMeal(morningMeal, for: todayIso)
        store.saveMeal(lateCoffee, for: todayIso)
        store.saveMeal(lateDinner, for: todayIso)

        // Auto-synced into Diario without double entry!
        XCTAssertEqual(store.journalCheckinsByDate[todayIso]?["caffeine"], .yes)
        XCTAssertEqual(store.journalQuantitiesByDate[todayIso]?["caffeine"] ?? 0, 200.0, accuracy: 0.1)
        XCTAssertEqual(store.journalEventTime(habitId: "caffeine", for: todayIso), "18:00")
        XCTAssertEqual(store.journalCheckinsByDate[todayIso]?["late_meal"], .yes)

        let timing = WhoopPhysiologyEngine.computeCaffeineAndMealTiming(meals: store.mealsByDate[todayIso] ?? [], bedtimeMinutesOfDay: 23 * 60)
        XCTAssertEqual(timing.estimatedCaffeineAtBedtimeMg, 100.0, accuracy: 0.5) // 5h elapsed (18:00 -> 23:00) = exactly 1 half-life (200 * 0.5 = 100 mg)
        XCTAssertFalse(timing.caffeineClearForSleep)
        XCTAssertEqual(timing.eatingWindowHours ?? 0, 12.5, accuracy: 0.15)
        XCTAssertEqual(timing.fastingHours ?? 0, 11.5, accuracy: 0.15)
        XCTAssertEqual(timing.hoursFromLastMealToBedtime ?? 0, 1.5, accuracy: 0.15)

        // 3. Zero-Friction Nutrition: Repeat Yesterday, Multi-Ingredient Recipes & Quantified Micronutrients
        store.mealsByDate[yesterdayIso] = [morningMeal]
        store.mealsByDate[todayIso] = []
        let copied = store.repeatYesterdayMeals(for: todayIso)
        XCTAssertEqual(copied, 1)
        XCTAssertEqual(store.mealsByDate[todayIso]?.count, 1)

        let recipe = NutritionRecipeTemplate(
            id: "rec_1",
            title: "Bowl Longevidad",
            emoji: "🥗",
            servings: 2,
            ingredients: [
                NutritionRecipeIngredient(id: "ri1", name: "Pollo", grams: 300, kcal: 500, proteinG: 90, carbsG: 0, fatG: 12, fiberG: 0),
                NutritionRecipeIngredient(id: "ri2", name: "Quinoa", grams: 200, kcal: 300, proteinG: 10, carbsG: 54, fatG: 4, fiberG: 7)
            ]
        )
        store.saveNutritionRecipe(recipe)
        store.logRecipeServing(recipe, servingsCount: 1.0, for: todayIso)
        XCTAssertEqual(recipe.kcalPerServing, 400)
        XCTAssertEqual(recipe.proteinPerServing, 50)
        XCTAssertEqual(store.dailyMicronutrientsSnapshot.count, 8)

        // 4. Coach Memory, Global Goal Modes & Morning Briefing
        store.addCoachMemoryNote("Preparo media maratón en noviembre")
        XCTAssertEqual(store.coachMemoryNotes.count, 1)
        store.setGlobalGoalMode(.definicion)
        let defKcal = store.effectiveNutritionGoals.kcal
        store.setGlobalGoalMode(.volumen)
        let volKcal = store.effectiveNutritionGoals.kcal
        XCTAssertGreaterThan(volKcal, defKcal + 350)
        XCTAssertEqual(store.morningBriefingSnapshot.goalMode, .volumen)

        // 5. 9-Pillar Healthspan, Circadian Alignment, Menstrual Cycle Luteal Calibration & Overtraining Auto-Deload
        let prof = UserPhysiologyProfile(ageYears: 32, sex: .female, weightKg: 62, heightCm: 168)
        let bio9 = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof,
            meanRhr: 50,
            meanHrv: 82,
            meanSleepHours: 7.9,
            meanSteps: 10500,
            vo2Max: 49,
            sleepConsistencyPct: 90,
            weeklyZone1To3Min: 180,
            weeklyZone4To5Min: 35,
            weeklyStrengthMin: 95
        )
        XCTAssertTrue(bio9.hasSleepConsistency && bio9.hasWeeklyZones && bio9.hasWeeklyStrength)
        XCTAssertLessThan(bio9.sleepConsistencyDelta, 0)
        XCTAssertLessThan(bio9.weeklyZonesDelta, 0)
        XCTAssertLessThan(bio9.weeklyStrengthDelta, 0)

        // Menstrual Cycle Luteal Phase (22 days after period start)
        let lutealStart = cal.date(byAdding: .day, value: -21, to: Date())!
        let cycleCfg = CycleTrackingSettings(
            isEnabled: true,
            lastPeriodStartIso: store.isoFormatter.string(from: lutealStart),
            cycleLengthDays: 28,
            periodDurationDays: 5
        )
        let cycleSnap = WhoopPhysiologyEngine.computeCyclePhase(settings: cycleCfg, referenceDate: Date())
        XCTAssertEqual(cycleSnap?.phase, .luteal)
        XCTAssertEqual(cycleSnap?.isLutealCalibrationActive, true)

        // Overtraining detector & Clinical PDF/CSV Export
        let overDays = [
            RealBiometricDaySummary(dateIso: "2026-11-23", hrvMs: 74, sleepDebtMinutes: 85, workouts: [EffortEventItem(id: "w1", title: "HIIT", timeRange: "18:00", durationMin: 50, avgHrBpm: 165, strainScore: 16, strainPct: 80, categoryLabel: "Cardio", kcal: 550, rpe: 9)]),
            RealBiometricDaySummary(dateIso: "2026-11-24", hrvMs: 65, sleepDebtMinutes: 90, workouts: [EffortEventItem(id: "w2", title: "Fuerza", timeRange: "18:00", durationMin: 60, avgHrBpm: 145, strainScore: 15, strainPct: 75, categoryLabel: "Fuerza", kcal: 420, rpe: 9)]),
            RealBiometricDaySummary(dateIso: "2026-11-25", hrvMs: 56, sleepDebtMinutes: 95)
        ]
        let deloadAssess = WhoopPhysiologyEngine.computeOvertrainingDeloadAssessment(recentDays: overDays, acwr: 1.42, deloadModeActive: false)
        XCTAssertEqual(deloadAssess.riskLevel, 2)
        XCTAssertEqual(deloadAssess.deloadWeightFactor, 0.85, accuracy: 0.01)

        let pdfUrl = try ClinicalReportExporter.generateClinicalPDF(store: store, periodDays: 30)
        let pdfData = try Data(contentsOf: pdfUrl)
        XCTAssertGreaterThan(pdfData.count, 1024)
        let csvUrl = try ClinicalReportExporter.generateBiometricCSV(store: store, periodDays: 30)
        let csvStr = try String(contentsOf: csvUrl, encoding: .utf8)
        XCTAssertTrue(csvStr.contains("Fecha,Recuperacion_Pct"))

        // Persistence round-trip for all new fields
        store.updateCycleTrackingSettings(cycleCfg)
        store.toggleAutoDeloadMode(true)
        store.flushPersistenceNow()
        let reloaded = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloaded.coachMemoryNotes, ["Preparo media maratón en noviembre"])
        XCTAssertEqual(reloaded.globalGoalMode, .volumen)
        XCTAssertEqual(reloaded.nutritionRecipes.count, 1)
        XCTAssertTrue(reloaded.cycleTrackingSettings.isEnabled)
        XCTAssertTrue(reloaded.autoDeloadModeActive)

        // 6. Caffeine Pharmacokinetic Window (T½ 5.5 h, 20 mg sleep threshold) & Goal Mode Emojis
        XCTAssertEqual(GlobalGoalMode.allCases.map(\.emoji).count, 5)
        XCTAssertEqual(WhoopPhysiologyEngine.caffeineClearanceMinutes(totalMg: 28), 160)   // 2 h 40 min
        XCTAssertEqual(WhoopPhysiologyEngine.caffeineClearanceMinutes(totalMg: 34), 253)   // 4 h 13 min
        XCTAssertEqual(WhoopPhysiologyEngine.caffeineClearanceMinutes(totalMg: 46), 397)   // 6 h 37 min
        XCTAssertEqual(WhoopPhysiologyEngine.caffeineClearanceMinutes(totalMg: 80), 660)   // 11 h
        XCTAssertEqual(WhoopPhysiologyEngine.caffeineClearanceMinutes(totalMg: 160), 990)  // 16 h 30 min
        XCTAssertEqual(WhoopPhysiologyEngine.caffeineClearanceMinutes(totalMg: 200), 1096) // 18 h 16 min

        store.mealsByDate[todayIso] = []
        store.logQuickCaffeineDrink(title: "Espresso (30 ml)", mg: 65, emoji: "☕", timeLabel: "10:00", for: todayIso)
        let cSnap = WhoopPhysiologyEngine.computeCaffeineWindowTimeline(
            meals: store.mealsByDate[todayIso] ?? [],
            wakeMinuteOfDay: 7 * 60 + 30,
            bedtimeMinuteOfDay: 23 * 60 + 30,
            nowMinuteOfDay: 11 * 60
        )
        XCTAssertEqual(cSnap.phase, .optimal)
        XCTAssertGreaterThan(cSnap.currentBodyMg, 50.0)
        XCTAssertLessThanOrEqual(cSnap.residualAtBedtimeMg, 20.0)
        XCTAssertTrue(WhoopPhysiologyEngine.isDrinkSafeForSleepNow(drinkMg: 28, snapshot: cSnap))
        XCTAssertFalse(WhoopPhysiologyEngine.isDrinkSafeForSleepNow(drinkMg: 160, snapshot: cSnap))
        XCTAssertEqual(cSnap.curvePoints.count, 65)

        // 7. Polish round checks: 0-kcal caffeine drinks do not pollute nutrition score/mealCount,
        // deleting a meal clears auto-synced Diario caffeine, and custom goal overrides can be reset cleanly.
        XCTAssertNil(store.nutritionScore(for: todayIso))
        let cafOnlyTotals = store.nutritionDayTotals(for: todayIso)
        XCTAssertEqual(cafOnlyTotals.mealCount, 0)
        XCTAssertEqual(cafOnlyTotals.kcal, 0)
        XCTAssertEqual(store.journalCheckinsByDate[todayIso]?["caffeine"], .yes)
        XCTAssertEqual(store.journalQuantitiesByDate[todayIso]?["caffeine"] ?? 0, 65.0, accuracy: 0.1)

        if let espId = store.mealsByDate[todayIso]?.first?.id {
            store.deleteMeal(id: espId, for: todayIso)
        }
        XCTAssertNil(store.journalCheckinsByDate[todayIso]?["caffeine"])
        XCTAssertNil(store.journalQuantitiesByDate[todayIso]?["caffeine"])

        XCTAssertFalse(store.hasCustomNutritionGoalOverrides)
        store.updateNutritionGoals(CustomNutritionGoals(caloriesKcal: 1850))
        XCTAssertTrue(store.hasCustomNutritionGoalOverrides)
        XCTAssertEqual(store.effectiveNutritionGoals.kcal, 1850)
        store.clearCustomNutritionGoals()
        XCTAssertFalse(store.hasCustomNutritionGoalOverrides)
        XCTAssertEqual(store.effectiveNutritionGoals.kcal, volKcal)
    }

    @MainActor
    func testWeatherCarbCyclingLongTermJournalAgenticPlanningAndCrossCausality() throws {
        let storeUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_supremacy_v2_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: storeUrl) }
        let store = ImprovingStore(persistenceURL: storeUrl)
        store.hasImportedOrPairedRealData = true
        let todayIso = store.selectedDateIso

        // 1. Open-Meteo Weather Physiology Parsing + Hydration & Effort Target Adjustment
        let openMeteoJson = """
        {
          "current": {
            "temperature_2m": 31.5,
            "relative_humidity_2m": 74,
            "apparent_temperature": 35.2,
            "uv_index": 8.4,
            "wind_speed_10m": 9.5,
            "weather_code": 0
          }
        }
        """
        let baseHydration = store.effectiveHydrationGoalMl
        let baseEffortHigh = store.optimalEffortRange.upperBound
        let wSnap = try XCTUnwrap(
            WeatherContextService.parseOpenMeteoResponse(
                data: try XCTUnwrap(openMeteoJson.data(using: .utf8)),
                cityName: "Valencia",
                latitude: 39.4699,
                longitude: -0.3763
            )
        )
        XCTAssertEqual(wSnap.heatStressLevel, 2)
        XCTAssertGreaterThanOrEqual(wSnap.estimatedHrDriftBpm, 6)
        XCTAssertGreaterThanOrEqual(wSnap.extraHydrationMl, 600)
        XCTAssertGreaterThanOrEqual(wSnap.strainAdjustmentPct, 7)
        store.weatherCityName = "Valencia"
        store.weatherSnapshot = wSnap
        store.dataRevision += 1
        XCTAssertGreaterThanOrEqual(store.effectiveHydrationGoalMl, baseHydration + 600.0)
        XCTAssertLessThan(store.optimalEffortRange.upperBound, baseEffortHigh)

        // 2. Dynamic Strain-Based Carb Cycling (High Load >= 14 vs Rest Day < 7)
        store.setDynamicStrainNutrition(enabled: true)
        store.realHistory[todayIso] = RealBiometricDaySummary(dateIso: todayIso, strain21: 16.5, strainPct: 79, recoveryPct: 78)
        store.dataRevision += 1
        let highSnap = store.dynamicStrainNutritionSnapshot
        XCTAssertTrue(highSnap.isHighLoad)
        XCTAssertGreaterThan(highSnap.kcalDelta, 200)
        XCTAssertGreaterThan(highSnap.carbsDeltaG, 45)
        XCTAssertGreaterThanOrEqual(highSnap.extraHydrationMl, 500)
        let highGoals = store.effectiveNutritionGoals

        store.realHistory[todayIso] = RealBiometricDaySummary(dateIso: todayIso, strain21: 4.5, strainPct: 21, recoveryPct: 78)
        store.dataRevision += 1
        let restSnap = store.dynamicStrainNutritionSnapshot
        XCTAssertTrue(restSnap.isRestDay)
        XCTAssertLessThan(restSnap.kcalDelta, 0)
        XCTAssertLessThan(restSnap.carbsDeltaG, 0)
        XCTAssertGreaterThan(restSnap.proteinDeltaG, 0)
        let restGoals = store.effectiveNutritionGoals
        XCTAssertGreaterThan(highGoals.carbsG, restGoals.carbsG + 60)

        // 3. 30-day & 6-month Journal Trends (Recovery, Sleep, HRV, Stress) + Coach Personality & Archive
        let cal = Calendar.current
        for back in 1...40 {
            let d = cal.date(byAdding: .day, value: -back, to: store.selectedDate)!
            let iso = store.isoFormatter.string(from: d)
            let isYes = (back % 2 == 0)
            store.journalCheckinsByDate[iso] = ["magnesium": isYes ? .yes : .no]
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                restingHrBpm: isYes ? 50.0 : 55.0,
                hrvMs: isYes ? 78.0 : 62.0,
                deepMinutes: isYes ? 98 : 68,
                sleepPct: isYes ? 88 : 74,
                recoveryPct: isYes ? 82 : 64,
                stressScore: isYes ? 28 : 44
            )
            // Cross-domain meals: high protein & early dinner vs low protein & late dinner + late caffeine
            store.mealsByDate[iso] = [
                NutritionMealItem(
                    id: "cm_\(back)",
                    title: isYes ? "Salmón con quinoa" : "Pizza rápida",
                    timeLabel: isYes ? "19:30" : "22:00",
                    kcal: 700,
                    proteinG: isYes ? 150 : 60,
                    carbsG: 65,
                    fatG: 20,
                    qualityScore: isYes ? 90 : 52,
                    caffeineMg: isYes ? 65 : 220
                )
            ]
        }
        store.dataRevision += 1
        let hrvImpacts30 = store.computeJournalImpacts(for: .hrv, windowDays: 30)
        let magHrv = try XCTUnwrap(hrvImpacts30.first(where: { $0.id == "magnesium" }))
        XCTAssertEqual(magHrv.reliability, .high)
        XCTAssertEqual(magHrv.unitSuffix, " ms")
        XCTAssertNotEqual(magHrv.impactPct, 0)

        let stressImpacts6m = store.computeJournalImpacts(for: .stress, windowDays: 180)
        let magStress = try XCTUnwrap(stressImpacts6m.first(where: { $0.id == "magnesium" }))
        XCTAssertEqual(magStress.unitSuffix, " pts")
        XCTAssertTrue(magStress.isBeneficialImpact) // lowering stress is beneficial!

        // Cross-domain causality & Diario AI context
        let causal = store.unifiedCausalInsights
        XCTAssertTrue(causal.contains(where: { $0.id == "cross_protein_recovery" || $0.id == "cross_meal_timing_deep" || $0.id == "cross_caffeine_hrv" }))
        XCTAssertTrue(causal.contains(where: { $0.id == "cross_weather_thermal" }))
        let diarioFacts = store.buildSectionFacts(for: .diario)
        XCTAssertTrue(diarioFacts.hasData)
        let coachCtx = store.buildBiometricContextJson()
        XCTAssertTrue(coachCtx.json.contains("contexto_meteorologico_hoy"))
        XCTAssertTrue(coachCtx.json.contains("causalidad_cruzada_local"))
        XCTAssertTrue(coachCtx.json.contains("correlaciones_diario_30d_6m"))
        XCTAssertTrue(coachCtx.json.contains("nutricion_dinamica_strain"))

        // 4. Agentic Tools #13 (create_strength_routine) & #14 (propose_macro_meals) + 1-Tap Undo + 1-Tap Meal Log
        let rtRes = store.executeCoachToolCall(
            name: "create_strength_routine",
            argsJson: #"{"name":"Empuje Recuperación Alta","category":"Fuerza","exercises":[{"name":"Press banca con barra","sets":4,"reps":8,"weight_kg":75,"primary_muscle":"Pectorales"},{"name":"Press militar","sets":3,"reps":10,"weight_kg":40,"primary_muscle":"Hombros"}]}"#
        )
        let rtAction = try XCTUnwrap(rtRes.appliedAction)
        let rtId = try XCTUnwrap(rtAction.launchedRoutineId)
        XCTAssertTrue(store.workoutRoutines.contains(where: { $0.id == rtId && $0.exercises.count == 2 }))
        store.launchStrengthRoutineById(rtId)
        XCTAssertEqual(store.pendingLaunchRoutine?.id, rtId)

        let mealPropRes = store.executeCoachToolCall(
            name: "propose_macro_meals",
            argsJson: #"{"options":[{"title":"Bowl de salmón y arroz","emoji":"🍣","description":"180g salmón, 200g arroz, aguacate","kcal":680,"protein_g":46,"carbs_g":64,"fat_g":22,"fiber_g":7,"quality_score":92},{"title":"Tortilla de claras y boniato","emoji":"🍳","description":"5 claras, 2 huevos, 250g boniato","kcal":540,"protein_g":42,"carbs_g":58,"fat_g":14,"fiber_g":8,"quality_score":90}]}"#
        )
        let mealAction = try XCTUnwrap(mealPropRes.appliedAction)
        XCTAssertEqual(mealAction.suggestedMeals.count, 2)
        let msg = CoachChatMessage(id: "msg_test_1", isUser: false, text: "Aquí tienes 2 opciones", timestampLabel: "21:00", isSuggestionChip: false, appliedActions: [mealAction, rtAction])
        store.coachMessages = [msg]
        let firstOptId = try XCTUnwrap(mealAction.suggestedMeals.first?.id)
        store.logSuggestedMealFromCoach(messageId: msg.id, actionId: mealAction.id, optionId: firstOptId)
        XCTAssertTrue(store.mealsToday.contains(where: { $0.title == "Bowl de salmón y arroz" }))
        XCTAssertTrue(store.coachMessages[0].appliedActions[0].suggestedMeals[0].isLogged)

        // Undo created routine
        store.undoCoachAction(messageId: msg.id, actionId: rtAction.id)
        XCTAssertFalse(store.workoutRoutines.contains(where: { $0.id == rtId }))

        // 5. Coach Personality + Detail + Insights Archive persistence round-trip
        store.setCoachPersonality(tone: .cientifico, detail: .detallado)
        store.archiveAiInsight(section: .diario, emoji: "📓", headline: "Tu VFC responde al magnesio", body: "En 30 días tu VFC subió con magnesio y cena temprana.")
        store.flushPersistenceNow()

        let reloaded = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloaded.weatherCityName, "Valencia")
        XCTAssertEqual(reloaded.weatherSnapshot?.temperatureC, 31.5)
        XCTAssertEqual(reloaded.coachPersonalityTone, .cientifico)
        XCTAssertEqual(reloaded.coachDetailLevel, .detallado)
        XCTAssertEqual(reloaded.archivedAiInsights.count, 1)
        XCTAssertTrue(reloaded.dynamicStrainNutritionEnabled)
    }

    @MainActor
    func testPerfectAISupremacySleepGatedRecoveryTwinRadarSimulatorAnd19Tools() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_aiv2_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let storeUrl = tmpDir.appendingPathComponent("store.json")
        let store = ImprovingStore(persistenceURL: storeUrl)
        store.hasImportedOrPairedRealData = true
        let todayIso = store.selectedDateIso

        // 1. Strict Sleep-Gated Recovery Rule: NO sleep record -> recoveryPct MUST be nil in importer AND hidden in Store!
        let noSleepRaw = AppleHealthExportImporter.MutableAppleDay(dateIso: "2026-11-25")
        noSleepRaw.rhrValues.append(51.0)
        noSleepRaw.hrvRmssdSamples.append((1_764_060_000, 74.0))
        let builtNoSleep = AppleHealthExportImporter.buildSummaries(
            from: ["2026-11-25": noSleepRaw],
            sourceName: "Apple Watch",
            profile: store.userProfile
        )
        XCTAssertNil(builtNoSleep.days["2026-11-25"]?.recoveryPct)

        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 51.0,
            hrvMs: 74.0,
            recoveryPct: 82
        )
        store.dataRevision += 1
        XCTAssertFalse(store.dataAvailability.hasRecoveryData)
        XCTAssertEqual(store.recoveryPercent, 0)
        XCTAssertTrue(store.buildBiometricContextJson().json.contains("PENDIENTE_REGISTRO_SUENO"))

        // Once real sleep is recorded -> Recovery unlocks immediately!
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 51.0,
            hrvMs: 74.0,
            asleepMinutes: 465,
            deepMinutes: 92,
            sleepPct: 88,
            strain21: 12.0,
            strainPct: 54,
            recoveryPct: 84,
            workouts: [
                EffortEventItem(
                    id: "wk_audit_1",
                    title: "Carrera Tempo",
                    timeRange: "08:00 - 08:50",
                    durationMin: 50,
                    avgHrBpm: 162,
                    strainScore: 14.2,
                    strainPct: 68,
                    categoryLabel: "Carrera",
                    kcal: 540,
                    dateIso: todayIso
                )
            ]
        )
        store.dataRevision += 1
        XCTAssertTrue(store.dataAvailability.hasRecoveryData)
        XCTAssertEqual(store.recoveryPercent, 84)

        // 2. Domain-Scoped Section Coaching Cache (adding water does NOT invalidate Sueño or Fitness!)
        let sleepKeyBefore = store.coachingSlotKey(for: .sueno)
        let fitKeyBefore = store.coachingSlotKey(for: .fitness)
        let diarioKeyBefore = store.coachingSlotKey(for: .diario)
        store.addNutrientAmount(key: "hidratacion", amount: 300, dateIso: todayIso)
        XCTAssertEqual(store.coachingSlotKey(for: .sueno), sleepKeyBefore)
        XCTAssertEqual(store.coachingSlotKey(for: .fitness), fitKeyBefore)
        XCTAssertNotEqual(store.coachingSlotKey(for: .diario), diarioKeyBefore)

        // 3. Subjective Contradiction Override & Proactive Immunity Radar
        let rangeBeforeSick = store.optimalEffortRange.upperBound
        store.setJournalCheck(habitId: "fever", state: .yes, for: todayIso)
        store.setJournalMood(1, for: todayIso)
        let radar = store.proactiveImmunityRadarSnapshot
        XCTAssertTrue(radar.hasActiveWarning)
        XCTAssertNotNil(radar.subjectiveMismatchText)
        XCTAssertLessThan(store.optimalEffortRange.upperBound, rangeBeforeSick)

        // 4. Full 8 Micronutrients in Meal JSON Parser & Coach `log_meal`
        let mealJson = #"{"title":"Salmón con espinacas","emoji":"🐟","kcal":610,"protein_g":44,"carbs_g":32,"fat_g":28,"fiber_g":8.5,"sugar_g":3.2,"sodium_mg":480,"potassium_mg":920,"magnesium_mg":110,"iron_mg":3.4,"vitamin_d_mcg":11.5,"omega3_g":2.4,"quality_score":94}"#
        let parsedEst = try XCTUnwrap(GeminiCoachService.parseMealEstimateJson(mealJson))
        XCTAssertEqual(parsedEst.fiberG, 8.5, accuracy: 0.05)
        XCTAssertEqual(parsedEst.omega3G, 2.4, accuracy: 0.05)
        XCTAssertEqual(parsedEst.magnesiumMg, 110, accuracy: 0.1)

        _ = store.executeCoachToolCall(name: "log_meal", argsJson: mealJson)
        let micros = store.dailyMicronutrientsSnapshot
        XCTAssertGreaterThanOrEqual(micros.first(where: { $0.id == "micro_omega3" })?.currentValue ?? 0, 2.3)

        // 5. Sanitizer preserves biomarker codes ("Vitamina D 25-OH") & strips follow-up marker cleanly
        let cleanBio = GeminiCoachService.sanitizeDirectHumanText("Tu Vitamina D (25-OH) subió bien.")
        XCTAssertTrue(cleanBio.contains("Vitamina D 25-OH"))
        XCTAssertFalse(cleanBio.contains("("))
        let stripped = GeminiCoachService.stripFollowUpMarker(from: "Buen descanso hoy.\n[[SUGERENCIAS: Crear rutina | Clavar macros | Simular noche]]")
        XCTAssertEqual(stripped.cleanText, "Buen descanso hoy.")
        XCTAssertEqual(stripped.chips.count, 3)

        // 6. Tools #15-#19 + Undo + Post-Workout Audit
        let memSave = store.executeCoachToolCall(name: "save_coach_memory", argsJson: #"{"note":"Molestia leve en gemelo derecho"}"#)
        XCTAssertTrue(store.coachMemoryNotes.contains("Molestia leve en gemelo derecho"))
        let memUpd = store.executeCoachToolCall(name: "manage_coach_memory", argsJson: #"{"action":"replace","match_text":"gemelo","new_note":"Gemelo derecho 100% recuperado"}"#)
        XCTAssertTrue(store.coachMemoryNotes.contains("Gemelo derecho 100% recuperado"))

        let simTool = store.executeCoachToolCall(name: "simulate_what_if_scenario", argsJson: #"{"sleep_hours":5.5,"alcohol_drinks":3,"caffeine_mg":160,"caffeine_hour":19,"dinner_lead_hours":1.0}"#)
        let simAct = try XCTUnwrap(simTool.appliedAction)
        let simRes = try XCTUnwrap(simAct.simulationResult)
        XCTAssertLessThan(simRes.recoveryDeltaPct, 0)
        XCTAssertFalse(simRes.mitigationSteps.isEmpty)

        let microTool = store.executeCoachToolCall(name: "generate_weekly_microcycle", argsJson: #"{"title":"Media Maratón Donosti","sport_focus":"Carrera / Resistencia","target_date_iso":"2026-12-20"}"#)
        let microAct = try XCTUnwrap(microTool.appliedAction)
        XCTAssertNotNil(store.adaptiveMicrocycleSnapshot)
        XCTAssertEqual(store.adaptiveMicrocycleSnapshot?.days.count, 7)

        let modeTool = store.executeCoachToolCall(name: "set_goal_and_sleep_mode", argsJson: #"{"goal_mode":"Rendimiento","sleep_mode_pct":100}"#)
        XCTAssertEqual(store.globalGoalMode, .rendimiento)

        // Undo memory & microcycle
        let mTest = CoachChatMessage(id: "m_v2", isUser: false, text: "Listo", timestampLabel: "12:00", isSuggestionChip: false, appliedActions: [
            try XCTUnwrap(memSave.appliedAction),
            try XCTUnwrap(memUpd.appliedAction),
            microAct,
            try XCTUnwrap(modeTool.appliedAction)
        ])
        store.coachMessages = [mTest]
        store.undoCoachAction(messageId: "m_v2", actionId: microAct.id)
        XCTAssertNil(store.activeGoalEventPlan)

        // Post-workout audit check
        let wk = try XCTUnwrap(store.workoutsToday.first)
        let audit = store.postWorkoutAudit(for: wk)
        XCTAssertGreaterThan(audit.glycogenRefillCarbsG, 20)
        XCTAssertGreaterThan(audit.rehydrationMl, 350)

        // Multi-turn history preserves appliedActions recap!
        let normContents = await GeminiCoachService.shared.buildNormalizedGeminiContents(
            history: [CoachChatMessage(id: "h1", isUser: true, text: "Simula", timestampLabel: "11:59", isSuggestionChip: false), mTest],
            currentPrompt: "¿Qué opinas?"
        )
        let serializedHistory = String(data: try JSONSerialization.data(withJSONObject: normContents), encoding: .utf8) ?? ""
        XCTAssertTrue(serializedHistory.contains("Acciones aplicadas en la app"))
    }

    @MainActor
    func testHRVMethodsAIStrengthParserZeroFabricationAndStrictSleepGating() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_v3_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storeUrl = tmpDir.appendingPathComponent("store.json")

        // 1. Strict Zero-Fabrication: fresh store has NO fake simulatedHistory, NO sleep, NO recovery
        let store = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertTrue(store.simulatedHistory.isEmpty)
        XCTAssertTrue(store.activeHistory.isEmpty)
        XCTAssertFalse(store.dataAvailability.hasSleepData)
        XCTAssertFalse(store.dataAvailability.hasRecoveryData)
        XCTAssertEqual(store.sleepPercent, 0)
        XCTAssertEqual(store.recoveryPercent, 0)

        // 2. Strict Real-Sleep Gating: day with HRV/RHR/stale sleepPct & recoveryPct but NO real sleep record -> hidden & purged!
        let todayIso = store.selectedDateIso
        store.hasImportedOrPairedRealData = true
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 52.0,
            hrvMs: 70.0,
            sleepPct: 85,
            recoveryPct: 79
        )
        XCTAssertFalse(store.realHistory[todayIso]!.hasRecordedSleep)
        XCTAssertFalse(store.dataAvailability.hasSleepData)
        XCTAssertFalse(store.dataAvailability.hasRecoveryData)
        XCTAssertNil(store.validSleepPct(for: store.realHistory[todayIso]))
        XCTAssertNil(store.validRecoveryPct(for: store.realHistory[todayIso]))

        store.recomputeMetricsForCurrentProfile()
        XCTAssertNil(store.realHistory[todayIso]?.sleepPct)
        XCTAssertNil(store.realHistory[todayIso]?.recoveryPct)

        // Once real sleep minutes exist -> Sleep & Recovery unlock cleanly!
        store.realHistory[todayIso]?.asleepMinutes = 455
        store.realHistory[todayIso]?.deepMinutes = 84
        store.realHistory[todayIso]?.remMinutes = 102
        store.recomputeMetricsForCurrentProfile()
        XCTAssertTrue(store.realHistory[todayIso]!.hasRecordedSleep)
        XCTAssertTrue(store.dataAvailability.hasSleepData)
        XCTAssertTrue(store.dataAvailability.hasRecoveryData)
        XCTAssertGreaterThan(store.sleepPercent, 0)
        XCTAssertGreaterThan(store.recoveryPercent, 0)

        // 3. HRV calculation method selector persistence round-trip (Bevel / WHOOP / Apple Salud)
        XCTAssertEqual(store.hrvCalculationMethod, .bevel)
        store.setHRVCalculationMethod(.whoop)
        XCTAssertEqual(store.hrvCalculationMethod, .whoop)
        store.flushPersistenceNow()
        let reloaded = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloaded.hrvCalculationMethod, .whoop)
        reloaded.setHRVCalculationMethod(.appleHealth)
        XCTAssertEqual(reloaded.hrvCalculationMethod, .appleHealth)

        // 4. AI Strength Interpreter: Reps, Time (seconds/minutes), JSON & Name-only Zero-Fabrication
        let repsParsed = GeminiCoachService.analyzeStrengthLocally(inputText: "Press banca inclinado 4x10 75kg")
        let bench = try XCTUnwrap(repsParsed.exercises.first)
        XCTAssertEqual(bench.trackingMode, .reps)
        XCTAssertEqual(bench.sets.count, 4)
        XCTAssertEqual(bench.sets.first?.weightKg ?? 0, 75.0, accuracy: 0.1)
        XCTAssertEqual(bench.sets.first?.reps, 10)
        XCTAssertEqual(bench.muscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)
        XCTAssertTrue(bench.muscleBreakdown.contains(where: { $0.muscle == .pectorales && $0.isPrimary }))

        let timeParsed = GeminiCoachService.analyzeStrengthLocally(inputText: "Plancha abdominal 3x60s 10kg, paseo del granjero 3x45s 24kg")
        XCTAssertEqual(timeParsed.exercises.count, 2)
        XCTAssertEqual(timeParsed.exercises[0].trackingMode, .time)
        XCTAssertEqual(timeParsed.exercises[0].sets.count, 3)
        XCTAssertEqual(timeParsed.exercises[0].sets.first?.durationSeconds, 60)
        XCTAssertEqual(timeParsed.exercises[0].sets.first?.weightKg ?? 0, 10.0, accuracy: 0.1)
        XCTAssertTrue(timeParsed.exercises[0].muscleBreakdown.contains(where: { $0.muscle == .abdominales }))
        XCTAssertEqual(timeParsed.exercises[1].trackingMode, .time)
        XCTAssertEqual(timeParsed.exercises[1].sets.first?.durationSeconds, 45)
        XCTAssertTrue(timeParsed.exercises[1].muscleBreakdown.contains(where: { $0.muscle == .antebrazo }))

        let nameOnly = GeminiCoachService.analyzeStrengthLocally(inputText: "Hip thrust")
        let ht = try XCTUnwrap(nameOnly.exercises.first)
        XCTAssertTrue(ht.sets.isEmpty, "Name-only input must NEVER fabricate sets or weights!")
        XCTAssertTrue(ht.muscleBreakdown.contains(where: { $0.muscle == .gluteos && $0.isPrimary }))

        let aiJson = """
        {"exercises":[{"name":"Sentadilla trasera","tracking_mode":"reps","muscles":[{"muscle":"Cuádriceps","share_pct":50,"is_primary":true},{"muscle":"Glúteos","share_pct":35,"is_primary":true},{"muscle":"Isquiotibiales","share_pct":15,"is_primary":false}],"sets":[{"weight_kg":100,"reps":6,"duration_sec":null},{"weight_kg":100,"reps":6,"duration_sec":null}],"note":"Dominante de rodilla y cadera."}],"summary":"Sentadilla analizada."}
        """
        let parsedJson = try XCTUnwrap(GeminiCoachService.parseStrengthExercisesJson(aiJson, rawInput: "Sentadilla 2x6 100kg", usedLiveAI: true, modelUsed: "gemini-2.5-flash"))
        XCTAssertEqual(parsedJson.exercises.first?.sets.count, 2)
        XCTAssertEqual(parsedJson.exercises.first?.muscleBreakdown.reduce(0) { $0 + $1.sharePct }, 100)

        // 5. Workout merge preserves user reflection, RPE & AI-logged exercises while keeping fresh HealthKit telemetry
        let freshHk = EffortEventItem(
            id: "wk_merge_1",
            title: "Entrenamiento de fuerza tradicional",
            timeRange: "18:52 - 20:13",
            durationMin: 81,
            avgHrBpm: 121,
            strainScore: 10.1,
            strainPct: 48,
            categoryLabel: "Fuerza",
            kcal: 432,
            dateIso: todayIso,
            totalKcal: 536,
            minHrBpm: 80,
            maxHrBpm: 157,
            sourceName: "Apple Watch de Unai",
            hrZoneSeconds6: [502, 1620, 2324, 403, 0, 0]
        )
        var annotated = freshHk
        annotated.reflectionNote = "Muy buenas sensaciones en empuje"
        annotated.rpe = 8
        annotated.loggedExercises = [bench]
        let merged = ImprovingStore.mergeWorkoutPreservingUserAnnotations(fresh: freshHk, existing: annotated)
        XCTAssertEqual(merged.reflectionNote, "Muy buenas sensaciones en empuje")
        XCTAssertEqual(merged.rpe, 8)
        XCTAssertEqual(merged.loggedExercises?.count, 1)
        XCTAssertEqual(merged.totalKcal, 536)
        XCTAssertEqual(merged.sourceName, "Apple Watch de Unai")

        // 6. Diario manual habit ticks (✓ / ✕) do NOT invalidate Diario coaching signature (zero scroll jump!)
        let diarioSigBefore = store.sectionDataSignature(for: .diario)
        store.setJournalCheck(habitId: "magnesium", state: .yes, for: todayIso)
        let diarioSigAfterYes = store.sectionDataSignature(for: .diario)
        store.setJournalCheck(habitId: "alcohol", state: .no, for: todayIso)
        let diarioSigAfterNo = store.sectionDataSignature(for: .diario)
        XCTAssertEqual(diarioSigBefore, diarioSigAfterYes)
        XCTAssertEqual(diarioSigBefore, diarioSigAfterNo)

        // 7. Immunity radar strictly omits "Vigilancia autonómica preventiva" (only triggers on real possible illness)
        let mildDay = RealBiometricDaySummary(dateIso: todayIso, restingHrBpm: 53.0, hrvMs: 60.0, asleepMinutes: 420, sleepPct: 80, recoveryPct: 70)
        let baselineDays = (1...10).map { i in
            RealBiometricDaySummary(dateIso: String(format: "2026-11-%02d", i), restingHrBpm: 50.0, hrvMs: 70.0, asleepMinutes: 450, sleepPct: 85, recoveryPct: 78)
        }
        let mildRadar = WhoopPhysiologyEngine.computeProactiveImmunityRadar(
            todaySummary: mildDay,
            trailing60Summaries: baselineDays + [mildDay],
            acwr: 1.5,
            journalToday: [:],
            moodToday: 2,
            noteToday: ""
        )
        XCTAssertFalse(mildRadar.hasActiveWarning)
        XCTAssertEqual(mildRadar.riskLevel, 0)
        XCTAssertFalse(mildRadar.headline.localizedCaseInsensitiveContains("vigilancia"))

        let illRadar = WhoopPhysiologyEngine.computeProactiveImmunityRadar(
            todaySummary: mildDay,
            trailing60Summaries: baselineDays + [mildDay],
            acwr: 1.0,
            journalToday: ["fever": .yes],
            moodToday: 2,
            noteToday: ""
        )
        XCTAssertTrue(illRadar.hasActiveWarning)
        XCTAssertEqual(illRadar.riskLevel, 2)
    }

    // MARK: - 14. Method-Specific Physiology Calibration (Bevel vs WHOOP vs Apple Salud)

    func testMethodSpecificPhysiologyCalibrationBevelWhoopAndAppleHealth() {
        let prof = UserPhysiologyProfile(ageYears: 30, sex: .male, weightKg: 74, heightCm: 178)
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: prof)

        // 1. Baseline windows & label inference
        XCTAssertEqual(HRVCalculationMethod.bevel.baselineWindowDays, 60)
        XCTAssertEqual(HRVCalculationMethod.whoop.baselineWindowDays, 30)
        XCTAssertEqual(HRVCalculationMethod.appleHealth.baselineWindowDays, 60)

        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("SDNN · Apple Salud"), .appleHealth)
        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("SDNN · Estándar (Salud)"), .appleHealth)
        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("SDNN · WHOOP (Sueño profundo)"), .appleHealth)
        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("SDNN · Rendimiento (Sueño profundo)"), .appleHealth)
        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("RMSSD · WHOOP (Último sueño profundo)"), .whoop)
        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("RMSSD · Rendimiento (SWS ponderado)"), .whoop)
        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("RMSSD · Bevel (Todo el sueño)"), .bevel)
        XCTAssertEqual(HRVCalculationMethod.inferFromLabel("RMSSD · Equilibrado (Toda la noche)"), .bevel)

        // Intuitive trademark-free protocol labels
        XCTAssertEqual(HRVCalculationMethod.bevel.displayName, "Equilibrado")
        XCTAssertEqual(HRVCalculationMethod.whoop.displayName, "Rendimiento")
        XCTAssertEqual(HRVCalculationMethod.appleHealth.displayName, "Estándar")
        XCTAssertEqual(HRVCalculationMethod.displayMethodLabel("RMSSD · Bevel (Todo el sueño)"), "RMSSD · Equilibrado (Toda la noche)")
        XCTAssertEqual(HRVCalculationMethod.displayMethodLabel("RMSSD · WHOOP (SWS ponderado)"), "RMSSD · Rendimiento (SWS ponderado)")
        XCTAssertEqual(HRVCalculationMethod.displayMethodLabel("SDNN · Apple Salud"), "SDNN · Estándar (Salud)")
        XCTAssertEqual(HRVCalculationMethod.displayMethodLabel("RMSSD · WHOOP 4.0 + Watch (SWS)"), "RMSSD · WHOOP 4.0 + Watch (SWS)")
        for m in HRVCalculationMethod.allCases {
            XCTAssertFalse(m.displayName.localizedCaseInsensitiveContains("bevel"))
            XCTAssertFalse(m.displayName.localizedCaseInsensitiveContains("whoop"))
            XCTAssertFalse(m.shortLabel.localizedCaseInsensitiveContains("bevel"))
            XCTAssertFalse(m.shortLabel.localizedCaseInsensitiveContains("whoop"))
            XCTAssertFalse(m.pickerSubtitle.isEmpty)
        }

        // Arabic digit normalizer + clean WhatsApp timestamp sanitizer
        XCTAssertEqual(
            GeminiCoachService.sanitizeDirectHumanText("Recuperación al ochenta y cuatro por ciento tras siete horas y media y cinco minutos en zona dos."),
            "Recuperación al 84% tras 7h 30m y 5 min en Zona 2."
        )
        XCTAssertEqual(
            GeminiCoachService.sanitizeDirectHumanText("Haz tres series de doce repeticiones y bebe dos litros."),
            "Haz 3 series de 12 repeticiones y bebe 2 L."
        )
        XCTAssertTrue(GeminiCoachService.sanitizeDirectHumanText("Descansa un día entero.").contains("un día"))
        XCTAssertEqual(GeminiCoachService.sanitizeDirectHumanText("Sigue un horario regular."), "Sigue un horario regular.")
        XCTAssertEqual(GeminiCoachService.sanitizeDirectHumanText("Deja el estrés en un segundo plano."), "Deja el estrés en un segundo plano.")
        XCTAssertEqual(GeminiCoachService.sanitizeDirectHumanText("Evita una meseta esta semana."), "Evita una meseta esta semana.")
        XCTAssertEqual(ImprovingStore.cleanClockTimestamp("18:15 · Apple Int."), "18:15")
        XCTAssertEqual(ImprovingStore.cleanClockTimestamp("09:04"), "09:04")

        // Apple HealthKit full activity catalog, bidirectional Watch commands & unilateral detection
        XCTAssertGreaterThanOrEqual(AppleWorkoutActivityCatalog.all.count, 85)
        XCTAssertEqual(Set(AppleWorkoutActivityCatalog.all.map(\.id)).count, AppleWorkoutActivityCatalog.all.count)
        for cat in WorkoutActivityCategory.allCases {
            XCTAssertFalse(AppleWorkoutActivityCatalog.activities(in: cat).isEmpty)
        }
        let padelDef = AppleWorkoutActivityCatalog.definition(forId: "padel")
        XCTAssertEqual(padelDef?.name, "Pádel")
        XCTAssertEqual(padelDef?.hkActivityType, .tennis)
        let poolSwim = AppleWorkoutActivityCatalog.definition(forId: "swimming_pool")
        let openWater = AppleWorkoutActivityCatalog.definition(forId: "swimming_open_water")
        XCTAssertEqual(poolSwim?.isPoolSwim, true)
        XCTAssertEqual(poolSwim?.gpsMode, .none)
        XCTAssertEqual(openWater?.isOpenWaterSwim, true)
        XCTAssertEqual(openWater?.gpsMode, .requiredOutdoor)
        if let poolCfg = poolSwim?.makeHKWorkoutConfiguration(poolLengthMeters: 50.0) {
            XCTAssertEqual(poolCfg.activityType, .swimming)
            XCTAssertEqual(poolCfg.swimmingLocationType, .pool)
            XCTAssertEqual(poolCfg.lapLength?.doubleValue(for: .meter()), 50.0)
        }
        let soccerDef = AppleWorkoutActivityCatalog.definition(forId: "soccer")
        XCTAssertEqual(soccerDef?.gpsMode, .optionalOutdoor)
        XCTAssertEqual(AppleWorkoutActivityCatalog.definition(forId: "cycling_outdoor")?.speedMode, .speedKmh)
        XCTAssertEqual(AppleWorkoutActivityCatalog.definition(forId: "running_outdoor")?.speedMode, .pacePerKm)
        XCTAssertFalse(AppleWorkoutActivityCatalog.search("futbol").isEmpty)
        XCTAssertFalse(AppleWorkoutActivityCatalog.search("piscina").isEmpty)

        // WatchWorkoutRemoteCommand round-trip
        let remoteCmd = WatchWorkoutRemoteCommand(
            action: .start,
            sessionId: "sess_test_1",
            activityCatalogId: "swimming_pool",
            workoutTitle: "Nadar en piscina",
            poolLengthMeters: 25.0,
            proImuEnabled: false
        )
        let encodedCmd = remoteCmd.encodedUserInfo()
        XCTAssertNotNil(encodedCmd)
        let decodedCmd = encodedCmd.flatMap { WatchWorkoutRemoteCommand.decode(from: $0) }
        XCTAssertEqual(decodedCmd?.action, .start)
        XCTAssertEqual(decodedCmd?.sessionId, "sess_test_1")
        XCTAssertEqual(decodedCmd?.poolLengthMeters, 25.0)

        // Unilateral vs Bilateral detection & WorkoutExerciseEntry persistence
        XCTAssertTrue(GeminiCoachService.isLikelyUnilateralExercise("Remo unilateral con mancuerna"))
        XCTAssertTrue(GeminiCoachService.isLikelyUnilateralExercise("Sentadilla búlgara"))
        XCTAssertTrue(GeminiCoachService.isLikelyUnilateralExercise("Curl alterno con mancuernas"))
        XCTAssertTrue(GeminiCoachService.isLikelyUnilateralExercise("Zancadas caminando"))
        XCTAssertFalse(GeminiCoachService.isLikelyUnilateralExercise("Press banca con barra"))
        XCTAssertFalse(GeminiCoachService.isLikelyUnilateralExercise("Dominadas pronas"))
        let uniEntry = WorkoutExerciseEntry(
            name: "Remo unilateral",
            trackingMode: .reps,
            sets: [WorkoutExerciseSetEntry(weightKg: 16, reps: 20)],
            muscleBreakdown: [MuscleShareEntry(muscle: .dorsales, sharePct: 100, isPrimary: true)],
            isUnilateral: true
        )
        if let uniData = try? JSONEncoder().encode(uniEntry),
           let uniDecoded = try? JSONDecoder().decode(WorkoutExerciseEntry.self, from: uniData) {
            XCTAssertEqual(uniDecoded.isUnilateral, true)
            XCTAssertEqual(uniDecoded.totalVolumeKg, 320.0, accuracy: 0.01)
        } else {
            XCTFail("WorkoutExerciseEntry Codable round-trip failed")
        }

        // Optimal WHOOP-style strain target scales with recovery
        let lowRecTarget = LiveWorkoutCoordinator.optimalStrainTarget(forRecoveryPct: 28)
        let highRecTarget = LiveWorkoutCoordinator.optimalStrainTarget(forRecoveryPct: 88)
        XCTAssertLessThan(lowRecTarget.high, highRecTarget.low)

        // 2. Rolling baseline honors 30d window for WHOOP vs 60d for Bevel / Apple Salud
        let old30 = Array(repeating: 48.0, count: 30)
        let recent30 = Array(repeating: 60.0, count: 30)
        let combined60 = old30 + recent30
        let base30 = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: combined60,
            populationMean: 54.0,
            populationSigma: 5.0,
            floorSigma: 2.0,
            windowDays: HRVCalculationMethod.whoop.baselineWindowDays
        )
        let base60 = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: combined60,
            populationMean: 54.0,
            populationSigma: 5.0,
            floorSigma: 2.0,
            windowDays: HRVCalculationMethod.bevel.baselineWindowDays
        )
        XCTAssertEqual(base30.count, 30)
        XCTAssertEqual(base60.count, 60)
        XCTAssertEqual(base30.mean, 60.0, accuracy: 0.2)
        XCTAssertEqual(base60.mean, 54.0, accuracy: 0.2)

        // 3. Recovery weights: WHOOP incorporates Sleep % (15%) while Bevel prioritizes HRV/RHR (0% sleep weight when HRV is present)
        let bevelHrv = norms.hrvExpectedMs * HRVCalculationMethod.bevel.hrvPopulationScale
        let bevelLnBase = PersonalBaselineStats(mean: log(bevelHrv), sigma: 0.16, count: 30)
        let rhrBase = PersonalBaselineStats(mean: norms.restingHrExpected, sigma: 2.5, count: 30)
        let respBase = PersonalBaselineStats(mean: 15.0, sigma: 0.6, count: 30)

        let whoopHighSleep = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: bevelHrv * 1.08,
            rhrBpm: norms.restingHrExpected,
            respRpm: 15.0,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.0,
            lnHrvBaseline: PersonalBaselineStats(mean: log(bevelHrv * 1.08), sigma: 0.16, count: 30),
            rhrBaseline: rhrBase,
            respBaseline: respBase,
            profile: prof,
            sleepPct: 95,
            method: .whoop
        )!
        let whoopLowSleep = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: bevelHrv * 1.08,
            rhrBpm: norms.restingHrExpected,
            respRpm: 15.0,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.0,
            lnHrvBaseline: PersonalBaselineStats(mean: log(bevelHrv * 1.08), sigma: 0.16, count: 30),
            rhrBaseline: rhrBase,
            respBaseline: respBase,
            profile: prof,
            sleepPct: 45,
            method: .whoop
        )!
        XCTAssertGreaterThan(whoopHighSleep, whoopLowSleep + 5)

        let bevelHighSleep = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: bevelHrv,
            rhrBpm: norms.restingHrExpected,
            respRpm: 15.0,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.0,
            lnHrvBaseline: bevelLnBase,
            rhrBaseline: rhrBase,
            respBaseline: respBase,
            profile: prof,
            sleepPct: 95,
            method: .bevel
        )!
        let bevelLowSleep = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: bevelHrv,
            rhrBpm: norms.restingHrExpected,
            respRpm: 15.0,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.0,
            lnHrvBaseline: bevelLnBase,
            rhrBaseline: rhrBase,
            respBaseline: respBase,
            profile: prof,
            sleepPct: 45,
            method: .bevel
        )!
        XCTAssertEqual(bevelHighSleep, bevelLowSleep)

        // Apple Salud SDNN at matched cohort scale (1.18x) should NOT artificially inflate Recovery vs Bevel RMSSD (1.0x)
        let appleHrv = norms.hrvExpectedMs * HRVCalculationMethod.appleHealth.hrvPopulationScale
        let appleRecAtExpected = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: appleHrv,
            rhrBpm: norms.restingHrExpected,
            respRpm: 15.0,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.0,
            lnHrvBaseline: PersonalBaselineStats(mean: log(appleHrv), sigma: 0.17, count: 30),
            rhrBaseline: rhrBase,
            respBaseline: respBase,
            profile: prof,
            sleepPct: 68,
            method: .appleHealth
        )!
        XCTAssertLessThanOrEqual(abs(appleRecAtExpected - bevelHighSleep), 2)

        // 4. Stress HRV damping stays within per-method bounds and dampens SDNN fluctuations most strongly
        for method in HRVCalculationMethod.allCases {
            let bounds = method.stressHrvGainBounds
            let lowFactor = WhoopPhysiologyEngine.computeStressHrvFactor(hrvMs: 20.0, lnHrvBaselineMean: log(70.0), method: method)
            let highFactor = WhoopPhysiologyEngine.computeStressHrvFactor(hrvMs: 150.0, lnHrvBaselineMean: log(70.0), method: method)
            XCTAssertGreaterThanOrEqual(lowFactor, bounds.min)
            XCTAssertLessThanOrEqual(lowFactor, bounds.max)
            XCTAssertGreaterThanOrEqual(highFactor, bounds.min)
            XCTAssertLessThanOrEqual(highFactor, bounds.max)
        }
        let appleStressDrop = WhoopPhysiologyEngine.computeStressHrvFactor(hrvMs: 52.0, lnHrvBaselineMean: log(70.0), method: .appleHealth)
        let whoopStressDrop = WhoopPhysiologyEngine.computeStressHrvFactor(hrvMs: 52.0, lnHrvBaselineMean: log(70.0), method: .whoop)
        XCTAssertLessThan(abs(appleStressDrop - 1.0), abs(whoopStressDrop - 1.0))

        // 5. Biological Age normalizes HRV scale fairly across Bevel, WHOOP, and Apple Salud SDNN
        let bioBevel = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: norms.restingHrExpected,
            meanHrv: norms.hrvExpectedMs * HRVCalculationMethod.bevel.hrvPopulationScale,
            meanSleepHours: 7.8, meanSteps: 8500, vo2Max: 46, hrvMethod: .bevel
        )
        let bioWhoop = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: norms.restingHrExpected,
            meanHrv: norms.hrvExpectedMs * HRVCalculationMethod.whoop.hrvPopulationScale,
            meanSleepHours: 7.8, meanSteps: 8500, vo2Max: 46, hrvMethod: .whoop
        )
        let bioApple = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: norms.restingHrExpected,
            meanHrv: norms.hrvExpectedMs * HRVCalculationMethod.appleHealth.hrvPopulationScale,
            meanSleepHours: 7.8, meanSteps: 8500, vo2Max: 46, hrvMethod: .appleHealth
        )
        XCTAssertEqual(bioBevel.autonomicDelta, 0.0, accuracy: 0.05)
        XCTAssertEqual(bioWhoop.autonomicDelta, 0.0, accuracy: 0.05)
        XCTAssertEqual(bioApple.autonomicDelta, 0.0, accuracy: 0.05)
        XCTAssertEqual(bioBevel.bioAgeYears, bioApple.bioAgeYears, accuracy: 0.05)

        // 6. Personal vital normal band scales cold-start priors cleanly by method
        let bevelBand = WhoopPhysiologyEngine.computePersonalVitalNormalBand(kind: .hrv, trailingValues: [], profile: prof, method: .bevel)
        let whoopBand = WhoopPhysiologyEngine.computePersonalVitalNormalBand(kind: .hrv, trailingValues: [], profile: prof, method: .whoop)
        let appleBand = WhoopPhysiologyEngine.computePersonalVitalNormalBand(kind: .hrv, trailingValues: [], profile: prof, method: .appleHealth)
        XCTAssertGreaterThan(whoopBand.high, bevelBand.high)
        XCTAssertGreaterThan(appleBand.high, whoopBand.high)
    }

    // MARK: - 15. Phases 1-5 WHOOP & Bevel Physiology Parity Upgrades

    func testPhase1MotionFilteredStressDaytimeHrvAndWhoopScale() throws {
        let dayStart: Int64 = 1_764_547_200
        let wkStart: Int64 = dayStart + 36_000 // 10:00
        let wkEnd: Int64 = dayStart + 39_600   // 11:00

        let t0900: Int64 = dayStart + 32_400
        let t1010: Int64 = dayStart + 36_600
        let t1105: Int64 = dayStart + 39_900
        let t1300: Int64 = dayStart + 46_800
        let t1500: Int64 = dayStart + 54_000
        let t1455: Int64 = dayStart + 53_700

        let hrSamples: [(Int64, Int, Double)] = [
            (t0900, 540, 105.0),
            (t1010, 610, 158.0),
            (t1105, 665, 118.0),
            (t1300, 780, 105.0),
            (t1500, 900, 95.0)
        ]
        let walkBin: Int = 780 / 5
        // Default `includeWorkoutStress: true` measures physiological stress during workout (`t1010`, tagged `isWorkout == true`)
        // AND smoothly dampens post-workout EPOC recovery (`t1105`) without leaving dead holes!
        let stressWithWorkout = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: hrSamples,
            rhrRef: 54.0,
            maxHr: 190.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            workoutSpans: [wkStart...wkEnd],
            stepBuckets5m: [walkBin: 220],
            method: .bevel
        )
        XCTAssertEqual(stressWithWorkout.count, 5)
        let wkStressPt = try XCTUnwrap(stressWithWorkout.first(where: { $0.minuteOfDay == 610 }))
        XCTAssertEqual(wkStressPt.isWorkout, true)
        XCTAssertGreaterThan(wkStressPt.value, 65.0)

        // Legacy opt-out (`includeWorkoutStress: false`) excludes workout + cooldown bins
        let stressNoHrv = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: hrSamples,
            rhrRef: 54.0,
            maxHr: 190.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            workoutSpans: [wkStart...wkEnd],
            stepBuckets5m: [walkBin: 220],
            method: .bevel,
            includeWorkoutStress: false
        )
        XCTAssertEqual(stressNoHrv.count, 3)
        let stationary9 = stressNoHrv.first(where: { $0.minuteOfDay == 540 })?.value ?? 0.0
        let walking13 = stressNoHrv.first(where: { $0.minuteOfDay == 780 })?.value ?? 0.0
        XCTAssertLessThan(walking13, stationary9 - 8.0)

        let oneSample: [(Int64, Int, Double)] = [(t1500, 900, 95.0)]
        let lowDayHrv: [(Int64, Double)] = [(t1455, 32.0)]
        let highDayHrv: [(Int64, Double)] = [(t1455, 110.0)]
        let lnBase: Double = log(72.0)

        let stressLow = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: oneSample,
            rhrRef: 54.0,
            maxHr: 190.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            daytimeHrvSamples: lowDayHrv,
            daytimeLnHrvBaselineMean: lnBase,
            method: .whoop
        ).first?.value ?? 0.0

        let stressHigh = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: oneSample,
            rhrRef: 54.0,
            maxHr: 190.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            daytimeHrvSamples: highDayHrv,
            daytimeLnHrvBaselineMean: lnBase,
            method: .whoop
        ).first?.value ?? 0.0

        XCTAssertGreaterThan(stressLow, stressHigh + 3.0)
        XCTAssertEqual(HRVCalculationMethod.stress0to3Value(50), 1.5, accuracy: 0.05)
        XCTAssertTrue(HRVCalculationMethod.formatStressValue(100, method: .whoop).hasPrefix("3"))
    }

    func testPhase2DynamicSleepNeedNapsAndWhoop4NightConsistency() {
        let debtNoNap = WhoopPhysiologyEngine.updateCumulativeSleepDebt(
            previousDebtMinutes: 40.0,
            asleepMinutes: 400,
            targetMinutes: 480.0,
            napMinutes: 0
        )
        let debtWithNap = WhoopPhysiologyEngine.updateCumulativeSleepDebt(
            previousDebtMinutes: 40.0,
            asleepMinutes: 400,
            targetMinutes: 480.0,
            napMinutes: 45
        )
        XCTAssertLessThan(debtWithNap, debtNoNap)

        let whoopLow = WhoopPhysiologyEngine.computeDynamicSleepNeed(
            baseTargetMinutes: 480, accumulatedDebtMinutes: 90,
            strain21: 6.0, strainPct: 25, napCreditMinutes: 0, method: .whoop
        )
        let whoopHigh = WhoopPhysiologyEngine.computeDynamicSleepNeed(
            baseTargetMinutes: 480, accumulatedDebtMinutes: 90,
            strain21: 18.0, strainPct: 86, napCreditMinutes: 0, method: .whoop
        )
        let bevelNeed = WhoopPhysiologyEngine.computeDynamicSleepNeed(
            baseTargetMinutes: 480, accumulatedDebtMinutes: 90,
            strain21: 18.0, strainPct: 86, napCreditMinutes: 30, method: .bevel
        )
        XCTAssertGreaterThan(whoopHigh.strainExtraMin, whoopLow.strainExtraMin + 40)
        XCTAssertGreaterThan(whoopHigh.debtMin, bevelNeed.debtMin)
        XCTAssertEqual(WhoopPhysiologyEngine.computeWhoopSleepPerformancePercent(asleepMinutes: 420, sleepNeedMinutes: 480), 88)

        let nights: [(Int, Int)] = [
            (1260, 300),
            (120, 600),
            (1380, 420),
            (1385, 425),
            (1380, 420),
            (1385, 420)
        ]
        let whoopCons = WhoopPhysiologyEngine.computeSleepConsistencyPercent(sessions: nights, method: .whoop) ?? 0
        let bevelCons = WhoopPhysiologyEngine.computeSleepConsistencyPercent(sessions: nights, method: .bevel) ?? 0
        XCTAssertGreaterThan(whoopCons, 90)
        XCTAssertGreaterThan(whoopCons, bevelCons + 20)
    }

    func testPhase3EwmaBaselineDecayAndLutealCalibration() {
        let prof = UserPhysiologyProfile(ageYears: 28, sex: .female, weightKg: 62, heightCm: 168)
        let norms = WhoopPhysiologyEngine.computePersonalizedNorms(profile: prof)

        var shiftedSeries: [Double] = []
        for idx in 0..<20 {
            shiftedSeries.append(54.0 + Double((idx % 3) * 3))
        }
        for idx in 0..<10 {
            shiftedSeries.append(72.0 + Double((idx % 3) * 2))
        }
        let ewmaBase = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: shiftedSeries,
            populationMean: 60.0,
            populationSigma: 6.0,
            floorSigma: 2.0,
            windowDays: 30,
            useEwmaDecay: true,
            ewmaHalfLifeDays: 11.0
        )
        let flatBase = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: shiftedSeries,
            populationMean: 60.0,
            populationSigma: 6.0,
            floorSigma: 2.0,
            windowDays: 30,
            useEwmaDecay: false
        )
        XCTAssertGreaterThan(ewmaBase.mean, flatBase.mean + 2.0)

        let baseHrv = PersonalBaselineStats(mean: log(norms.hrvExpectedMs), sigma: 0.16, count: 30)
        let baseRhr = PersonalBaselineStats(mean: norms.restingHrExpected, sigma: 2.2, count: 30)
        let baseResp = PersonalBaselineStats(mean: 15.0, sigma: 0.6, count: 30)

        let recNonLuteal = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: norms.hrvExpectedMs * 0.90,
            rhrBpm: norms.restingHrExpected + 2.2,
            respRpm: 15.0,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.65,
            lnHrvBaseline: baseHrv,
            rhrBaseline: baseRhr,
            respBaseline: baseResp,
            profile: prof,
            sleepPct: 82,
            method: .whoop,
            lutealPhaseActive: false
        ) ?? 0

        let recLuteal = WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: norms.hrvExpectedMs * 0.90,
            rhrBpm: norms.restingHrExpected + 2.2,
            respRpm: 15.0,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.65,
            lnHrvBaseline: baseHrv,
            rhrBaseline: baseRhr,
            respBaseline: baseResp,
            profile: prof,
            sleepPct: 82,
            method: .whoop,
            lutealPhaseActive: true
        ) ?? 0

        XCTAssertGreaterThan(recLuteal, recNonLuteal + 8)
    }

    func testPhase4SampleTrimpBiomechanicalStrengthAndUncappedStrain() {
        let dayStart: Int64 = 1_764_547_200
        var steadySamples: [TimedBiometricPoint] = []
        var hiitSamples: [TimedBiometricPoint] = []
        for i in 0..<40 {
            let minOfDay: Int = 600 + i
            let ep: Int64 = dayStart + Int64(minOfDay) * 60
            steadySamples.append(TimedBiometricPoint(minuteOfDay: minOfDay, value: 145.0, epochSec: ep))
            let hiitBpm: Double = (i % 2 == 0) ? 175.0 : 115.0
            hiitSamples.append(TimedBiometricPoint(minuteOfDay: minOfDay, value: hiitBpm, epochSec: ep))
        }
        let steadyStrain = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: 40, kcal: 380, avgHrBpm: 145, rhrBpm: 54.0, maxHrBpm: 192.0, hrSamples: steadySamples
        )
        let hiitStrain = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: 40, kcal: 380, avgHrBpm: 145, rhrBpm: 54.0, maxHrBpm: 192.0, hrSamples: hiitSamples
        )
        XCTAssertGreaterThan(hiitStrain.strainPct, steadyStrain.strainPct)

        let sets: [WorkoutExerciseSetEntry] = [
            WorkoutExerciseSetEntry(weightKg: 60.0, reps: 10),
            WorkoutExerciseSetEntry(weightKg: 60.0, reps: 10),
            WorkoutExerciseSetEntry(weightKg: 60.0, reps: 10)
        ]
        let squatEx = WorkoutExerciseEntry(
            name: "Sentadilla trasera",
            sets: sets,
            muscleBreakdown: [
                MuscleShareEntry(muscle: .cuadriceps, sharePct: 50, isPrimary: true),
                MuscleShareEntry(muscle: .gluteos, sharePct: 35, isPrimary: true),
                MuscleShareEntry(muscle: .lumbares, sharePct: 15, isPrimary: false)
            ]
        )
        let curlEx = WorkoutExerciseEntry(
            name: "Curl de bíceps",
            sets: sets,
            muscleBreakdown: [
                MuscleShareEntry(muscle: .biceps, sharePct: 80, isPrimary: true),
                MuscleShareEntry(muscle: .antebrazo, sharePct: 20, isPrimary: false)
            ]
        )
        XCTAssertGreaterThan(
            WhoopPhysiologyEngine.biomechanicalMultiplier(for: squatEx),
            WhoopPhysiologyEngine.biomechanicalMultiplier(for: curlEx)
        )
        let squatWk = EffortEventItem(
            id: "s1", title: "Fuerza", timeRange: "18:00 - 19:00",
            durationMin: 60, avgHrBpm: 118, strainScore: 0.0, strainPct: 0,
            categoryLabel: "Fuerza", kcal: 300, rpe: 8, loggedExercises: [squatEx]
        )
        let curlWk = EffortEventItem(
            id: "s2", title: "Fuerza", timeRange: "18:00 - 19:00",
            durationMin: 60, avgHrBpm: 118, strainScore: 0.0, strainPct: 0,
            categoryLabel: "Fuerza", kcal: 300, rpe: 8, loggedExercises: [curlEx]
        )
        let squatBio = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(for: squatWk, userWeightKg: 62.0)
        let curlBio = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(for: curlWk, userWeightKg: 62.0)
        XCTAssertGreaterThan(squatBio, curlBio * 1.5)

        let ultraStrain = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: 240, kcal: 2400, avgHrBpm: 162, rhrBpm: 50.0, maxHrBpm: 192.0,
            hrZoneSeconds6: [0, 600, 3000, 5400, 4200, 1200]
        )
        XCTAssertGreaterThan(ultraStrain.strainPct, 100)
        XCTAssertLessThanOrEqual(ultraStrain.strain21, 21.0)
    }

    func testPhase5ExponentialEnergyBankNapsAndPausedStressWorkoutDrain() {
        let dayStart: Int64 = 1_764_547_200
        let wkStart: Int64 = dayStart + 36_000
        let wkEnd: Int64 = dayStart + 39_600
        let napStart: Int64 = dayStart + 50_400
        let napEnd: Int64 = napStart + 2_700

        let dayStress: [TimedBiometricPoint] = [
            TimedBiometricPoint(minuteOfDay: 480, value: 25.0, epochSec: dayStart + 28_800),
            TimedBiometricPoint(minuteOfDay: 720, value: 30.0, epochSec: dayStart + 43_200),
            TimedBiometricPoint(minuteOfDay: 960, value: 28.0, epochSec: dayStart + 57_600),
            TimedBiometricPoint(minuteOfDay: 1200, value: 30.0, epochSec: dayStart + 72_000)
        ]

        let energyWithoutNap = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: dayStress,
            startingEnergy: 75.0,
            recoveryPct: 80,
            sleepPct: 82,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            workoutSpans: [wkStart...wkEnd],
            dayStartEpoch: dayStart,
            napSpans: []
        )
        let energyWithNap = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: dayStress,
            startingEnergy: 75.0,
            recoveryPct: 80,
            sleepPct: 82,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            workoutSpans: [wkStart...wkEnd],
            dayStartEpoch: dayStart,
            napSpans: [napStart...napEnd]
        )
        let endWithNap = energyWithNap.last?.value ?? 0.0
        let endWithoutNap = energyWithoutNap.last?.value ?? 0.0
        XCTAssertGreaterThan(endWithNap, endWithoutNap + 3.0)

        let preWk = energyWithoutNap.first(where: { $0.minuteOfDay == 600 })?.value ?? 0.0
        let postWk = energyWithoutNap.first(where: { $0.minuteOfDay == 660 })?.value ?? 0.0
        XCTAssertLessThan(postWk, preWk - 4.0)
    }

    // MARK: - 16. Precision Audit Regression Tests (Zero Calorie Double-Count, Awake Stress, Robust Temp, Causal Naps & WHOOP Display)

    func testPrecisionAuditZeroDoubleCountAwakeStressRobustTempAndDebtDecay() {
        let prof = UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 74, heightCm: 178)

        // 1. Zero double-counting of workout calories in computeBevelStrain
        let ride = EffortEventItem(
            id: "ride_900", title: "Bici al aire libre", timeRange: "08:00 - 09:30",
            durationMin: 90, avgHrBpm: 152, strainScore: 0.0, strainPct: 0,
            categoryLabel: "Ciclismo", kcal: 900
        )
        let strainNoKcal = WhoopPhysiologyEngine.computeBevelStrain(
            profile: prof, rhrBpm: 55.0, hrZoneMinutes: [0, 0, 0, 0, 0], workouts: [ride], activeKcal: nil
        )!
        let strainExactWorkoutKcal = WhoopPhysiologyEngine.computeBevelStrain(
            profile: prof, rhrBpm: 55.0, hrZoneMinutes: [0, 0, 0, 0, 0], workouts: [ride], activeKcal: 900.0
        )!
        let strainWithPassiveExtra = WhoopPhysiologyEngine.computeBevelStrain(
            profile: prof, rhrBpm: 55.0, hrZoneMinutes: [0, 0, 0, 0, 0], workouts: [ride], activeKcal: 1400.0
        )!
        XCTAssertEqual(strainExactWorkoutKcal.strainPct, strainNoKcal.strainPct)
        XCTAssertGreaterThan(strainWithPassiveExtra.strainPct, strainExactWorkoutKcal.strainPct)

        // 2. Awake-only daily stress score ignores 8 hours of low sleeping stress
        let dayStart: Int64 = 1_764_547_200
        let sleepS: Int64 = dayStart
        let sleepE: Int64 = dayStart + 28_800 // 00:00..08:00
        var pts: [TimedBiometricPoint] = []
        for i in 0..<8 {
            let ep: Int64 = dayStart + Int64(i) * 3600
            pts.append(TimedBiometricPoint(minuteOfDay: i * 60, value: 8.0, epochSec: ep))
        }
        for i in 9..<13 {
            let ep: Int64 = dayStart + Int64(i) * 3600
            pts.append(TimedBiometricPoint(minuteOfDay: i * 60, value: 60.0, epochSec: ep))
        }
        let awakeMean = WhoopPhysiologyEngine.computeAwakeDailyStressScore(
            stressSamples5m: pts, sleepStartEpoch: sleepS, sleepEndEpoch: sleepE
        )
        XCTAssertEqual(awakeMean, 60)

        // 3. Robust 30-day wrist temperature median resists 3-night fever contamination
        var temps: [Double] = Array(repeating: 36.4, count: 27)
        temps.append(contentsOf: [38.6, 38.9, 38.7])
        let medTemp = WhoopPhysiologyEngine.robustMedian(temps) ?? 0.0
        XCTAssertEqual(medTemp, 36.4, accuracy: 0.01)

        // 4. Sleep debt decays naturally across unrecorded watch-off days
        let decayed2d = WhoopPhysiologyEngine.decaySleepDebtAcrossUnrecordedDays(previousDebtMinutes: 120.0, missedDays: 2)
        XCTAssertLessThan(decayed2d, 70.0)
        XCTAssertGreaterThan(decayed2d, 55.0)
    }

    @MainActor
    func testPrecisionAuditCausalNapsAndWhoopVisualDisplayParity() {
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_precision_audit_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }

        let store = ImprovingStore(persistenceURL: tmpUrl)
        store.hasImportedOrPairedRealData = true
        store.hrvCalculationMethod = .whoop

        let todayIso = store.isoFormatter.string(from: Date())
        let yesterdayDate = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let yesterdayIso = store.isoFormatter.string(from: yesterdayDate)

        store.realHistory[yesterdayIso] = RealBiometricDaySummary(
            dateIso: yesterdayIso, restingHrBpm: 54.0, hrvMs: 70.0,
            hrvMethodLabel: "RMSSD · WHOOP (SWS ponderado)",
            asleepMinutes: 450, inBedMinutes: 480, deepMinutes: 85, remMinutes: 100, coreMinutes: 265,
            strain21: 14.0, strainPct: 68
        )
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso, restingHrBpm: 55.0, hrvMs: 68.0,
            hrvMethodLabel: "RMSSD · WHOOP (SWS ponderado)",
            asleepMinutes: 360, inBedMinutes: 390, deepMinutes: 65, remMinutes: 80, coreMinutes: 215,
            strain21: 12.4, strainPct: 58
        )
        store.recomputeMetricsForCurrentProfile()
        let perfBefore = store.realHistory[todayIso]?.sleepPerformancePct ?? 0
        let debtBefore = store.realHistory[todayIso]?.sleepDebtMinutes ?? 0

        // Logging an afternoon nap TODAY must NOT retroactively inflate LAST night's Sleep Performance,
        // while still paying down sleep debt going into TONIGHT!
        store.logNap(minutes: 90, for: todayIso)
        store.recomputeMetricsForCurrentProfile()
        let perfAfter = store.realHistory[todayIso]?.sleepPerformancePct ?? 0
        let debtAfter = store.realHistory[todayIso]?.sleepDebtMinutes ?? 0
        XCTAssertEqual(perfAfter, perfBefore)
        XCTAssertLessThan(debtAfter, debtBefore)

        // Visual display stays unified in Bevel 0–100 / % style even when WHOOP physiology engine is active
        XCTAssertTrue(store.isWhoopMode)
        XCTAssertTrue(store.displayEffortCenterText.contains("%"))
        XCTAssertEqual(store.displaySleepPercent, store.sleepPercent)
        XCTAssertFalse(store.usesWhoopStressScale)
        XCTAssertEqual(store.stressScaleSuffix, "/100")
        XCTAssertEqual(store.formatStressScore(48), "48")

        // Switching to Bevel preserves the exact same 0–100 / % display format
        store.hrvCalculationMethod = .bevel
        XCTAssertFalse(store.isWhoopMode)
        XCTAssertTrue(store.displayEffortCenterText.contains("%"))
        XCTAssertEqual(store.displaySleepPercent, store.sleepPercent)
        XCTAssertFalse(store.usesWhoopStressScale)
    }

    // MARK: - 17. Early-Morning (01:00 AM Madrugada) Zero Sleep/Recovery Leakage Tests

    func testEarlyMorningMadrugadaRejectsPrevEveningNapInBedAndShortMicroSleep() throws {
        // Simulates 01:00 AM on 2026-11-25 before the user has actually slept:
        // - 2026-11-24 had a full real night (00:30–08:00) + an evening nap (18:30–19:15 ending BEFORE midnight)
        // - Bedtime InBed schedule ("En la cama" + rawValue "0") + Awake ("2") + 40-min couch doze (23:50–00:30)
        // - Awake HR/HRV/RHR readings at 00:15–01:00 on 2026-11-25
        let env = ShortcutsSyncEnvelope(
            source: "Atajos de Apple",
            hrValues: ["50", "52", "72", "70", "68"],
            hrDates: [
                "24/11/2026, 3:00",
                "24/11/2026, 5:00",
                "25/11/2026, 0:15",
                "25/11/2026, 0:45",
                "25/11/2026, 1:00"
            ],
            hrvValues: ["74,0 ms", "42,0 ms"],
            hrvDates: ["24/11/2026, 4:00", "25/11/2026, 0:30"],
            rhrValues: ["49,0", "54,0"],
            rhrDates: ["24/11/2026, 6:00", "25/11/2026, 0:50"],
            sleepValues: [
                "Dormido (Profundo)",
                "Dormido (REM)",
                "Dormido (Esencial)",
                "Dormido",
                "En la cama",
                "0",
                "2",
                "Dormido (Esencial)"
            ],
            sleepStarts: [
                "24/11/2026, 0:30",
                "24/11/2026, 2:00",
                "24/11/2026, 3:45",
                "24/11/2026, 18:00",
                "24/11/2026, 23:30",
                "25/11/2026, 0:00",
                "25/11/2026, 0:30",
                "24/11/2026, 23:50"
            ],
            sleepEnds: [
                "24/11/2026, 2:00",
                "24/11/2026, 3:45",
                "24/11/2026, 8:00",
                "24/11/2026, 20:30",
                "25/11/2026, 1:00",
                "25/11/2026, 0:55",
                "25/11/2026, 0:55",
                "25/11/2026, 0:30"
            ]
        )

        let res = ShortcutsHealthSyncImporter.parseEnvelope(env)
        XCTAssertNil(res.errorMessage)

        let yesterday = try XCTUnwrap(res.days["2026-11-24"])
        XCTAssertTrue(yesterday.hasRecordedSleep)
        XCTAssertNotNil(yesterday.sleepPct)
        XCTAssertNotNil(yesterday.recoveryPct)

        let madrugada = try XCTUnwrap(res.days["2026-11-25"])
        XCTAssertFalse(madrugada.hasRecordedSleep)
        XCTAssertNil(madrugada.asleepMinutes)
        XCTAssertNil(madrugada.sleepPct)
        XCTAssertNil(madrugada.recoveryPct)
        XCTAssertNil(madrugada.sleepSession)
    }

    @MainActor
    func testMadrugadaStoreWidgetAndPersistenceNeverLeakYesterdayOrMicroSleep() throws {
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_madrugada_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }

        let store = ImprovingStore(persistenceURL: tmpUrl)
        store.hasImportedOrPairedRealData = true
        store.hrvCalculationMethod = .whoop

        let todayIso = store.isoFormatter.string(from: Date())
        let yesterdayDate = Calendar.current.date(byAdding: .day, value: -1, to: Date())!
        let yesterdayIso = store.isoFormatter.string(from: yesterdayDate)

        // Yesterday has full sleep + recovery; today (01:00 AM) has NO record yet!
        store.realHistory[yesterdayIso] = RealBiometricDaySummary(
            dateIso: yesterdayIso,
            restingHrBpm: 50.0,
            hrvMs: 74.0,
            asleepMinutes: 450,
            inBedMinutes: 480,
            deepMinutes: 90,
            remMinutes: 105,
            coreMinutes: 255,
            sleepPct: 88,
            recoveryPct: 82,
            sleepPerformancePct: 92
        )
        store.recomputeMetricsForCurrentProfile()

        // Today MUST show ZERO Sleep & Recovery scores (neither from yesterday nor fabricated!)
        XCTAssertFalse(store.dataAvailability.hasSleepData)
        XCTAssertFalse(store.dataAvailability.hasRecoveryData)
        XCTAssertEqual(store.sleepPercent, 0)
        XCTAssertEqual(store.displaySleepPercent, 0)
        XCTAssertEqual(store.recoveryPercent, 0)
        XCTAssertEqual(store.sleepDurationText, "--")
        XCTAssertEqual(store.sleepInBedText, "--")

        // Widget snapshot MUST NOT fall back to yesterday's Sleep % or Recovery %!
        store.publishWidgetSnapshot(triggerReload: false, forceReload: true)
        if let widgetSnap = WidgetSnapshotStore.load() {
            XCTAssertEqual(widgetSnap.dateIso, todayIso)
            XCTAssertEqual(widgetSnap.dateLabel, "Hoy")
            XCTAssertNil(widgetSnap.recoveryPct)
            XCTAssertNil(widgetSnap.sleepPct)
            XCTAssertEqual(widgetSnap.sleepDurationText, "--")
        }

        // Sub-primary micro-sleep (45 min) merged or persisted on disk must be purged cleanly on reload!
        let staleMicro = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 53.0,
            hrvMs: 65.0,
            asleepMinutes: 45,
            sleepPct: 35,
            recoveryPct: 68,
            sleepPerformancePct: 12
        )
        let merged = WhoopExportImporter.mergeDays(
            existing: [todayIso: staleMicro],
            imported: [todayIso: RealBiometricDaySummary(dateIso: todayIso, liveHrBpm: 68)]
        )
        XCTAssertNil(merged[todayIso]?.sleepPct)
        XCTAssertNil(merged[todayIso]?.sleepPerformancePct)
        XCTAssertNil(merged[todayIso]?.recoveryPct)

        store.realHistory[todayIso] = staleMicro
        store.flushPersistenceNow()
        let reloaded = ImprovingStore(persistenceURL: tmpUrl)
        XCTAssertFalse(reloaded.dataAvailability.hasSleepData)
        XCTAssertFalse(reloaded.dataAvailability.hasRecoveryData)
        XCTAssertNil(reloaded.realHistory[todayIso]?.sleepPct)
        XCTAssertNil(reloaded.realHistory[todayIso]?.recoveryPct)
        XCTAssertNil(reloaded.realHistory[todayIso]?.asleepMinutes)

        // Once a genuine primary sleep (>= 120 min) is recorded, Sleep & Recovery unlock immediately!
        reloaded.realHistory[todayIso]?.asleepMinutes = 420
        reloaded.realHistory[todayIso]?.inBedMinutes = 450
        reloaded.realHistory[todayIso]?.deepMinutes = 80
        reloaded.realHistory[todayIso]?.remMinutes = 95
        reloaded.realHistory[todayIso]?.coreMinutes = 245
        reloaded.recomputeMetricsForCurrentProfile()
        XCTAssertTrue(reloaded.dataAvailability.hasSleepData)
        XCTAssertTrue(reloaded.dataAvailability.hasRecoveryData)
        XCTAssertGreaterThan(reloaded.displaySleepPercent, 0)
        XCTAssertGreaterThan(reloaded.recoveryPercent, 0)
    }

    @MainActor
    func testIsolatedLiveStatesDoNotInvalidateImprovingStore() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_live_iso_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        let storeChanges = AtomicObservationFlag()
        let timerChanges = AtomicObservationFlag()
        let bleChanges = AtomicObservationFlag()

        withObservationTracking {
            _ = store.recoveryPercent
            _ = store.dayOffset
        } onChange: {
            storeChanges.increment()
        }
        withObservationTracking {
            _ = store.restTimer.isRunning
            _ = store.restTimer.secondsRemaining
        } onChange: {
            timerChanges.increment()
        }
        withObservationTracking {
            _ = store.liveBleTelemetry.liveHrBpm
            _ = store.liveBleTelemetry.packetsReceived
        } onChange: {
            bleChanges.increment()
        }

        store.restTimerRunning = true
        store.restTimerSeconds = 75
        store.whoopLiveHrBpm = 128
        store.whoopPacketsReceived = 42

        XCTAssertEqual(storeChanges.value, 0)
        XCTAssertGreaterThanOrEqual(timerChanges.value, 1)
        XCTAssertGreaterThanOrEqual(bleChanges.value, 1)
        XCTAssertTrue(store.restTimerRunning)
        XCTAssertEqual(store.restTimerSeconds, 75)
        XCTAssertEqual(store.whoopLiveHrBpm, 128)
        XCTAssertEqual(store.whoopPacketsReceived, 42)
    }

    @MainActor
    func testPartitionedDirtyPersistenceSkipsCleanBiometricsAndPreservesData() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_dirty_persist_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let storeUrl = tmpDir.appendingPathComponent("store.json")
        let dbUrl = ImprovingSQLiteStore.sqliteURL(for: storeUrl)
        let store = ImprovingStore(persistenceURL: storeUrl)
        let todayIso: String = store.isoFormatter.string(from: Date())

        store.hasImportedOrPairedRealData = true
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            stepsCount: 4200,
            activeKcal: 310
        )
        store.flushPersistenceNow()
        XCTAssertTrue(FileManager.default.fileExists(atPath: dbUrl.path))
        XCTAssertTrue(store.sqliteStats.isWALModeActive)
        let bioUpdatedBefore = try XCTUnwrap(
            store.sqliteStore.rowUpdatedAt(table: "biometric_days", keyCol: "date_iso", key: todayIso)
        )

        // Small delay so any accidental rewrite would produce a strictly newer timestamp
        Thread.sleep(forTimeInterval: 0.025)

        // Journal/hydration-only mutation MUST NOT rewrite the untouched biometrics SQLite row
        store.hydrationGlassesByDate[todayIso] = 7
        store.flushPersistenceNow()
        let bioUpdatedAfterCore = try XCTUnwrap(
            store.sqliteStore.rowUpdatedAt(table: "biometric_days", keyCol: "date_iso", key: todayIso)
        )
        XCTAssertEqual(bioUpdatedAfterCore, bioUpdatedBefore)

        // Reloading from SQLite WAL MUST preserve BOTH hydration AND untouched biometrics
        let reloadedCore = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloadedCore.hydrationGlassesByDate[todayIso], 7)
        XCTAssertEqual(reloadedCore.realHistory[todayIso]?.stepsCount, 4200)

        // Mutating biometrics MUST update ONLY the modified biometrics row in SQLite WAL
        Thread.sleep(forTimeInterval: 0.025)
        reloadedCore.realHistory[todayIso]?.stepsCount = 8900
        reloadedCore.flushPersistenceNow()
        let bioUpdatedAfterBio = try XCTUnwrap(
            reloadedCore.sqliteStore.rowUpdatedAt(table: "biometric_days", keyCol: "date_iso", key: todayIso)
        )
        XCTAssertGreaterThan(bioUpdatedAfterBio, bioUpdatedBefore)

        let reloadedBio = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloadedBio.realHistory[todayIso]?.stepsCount, 8900)
    }

    func testRollingBedtimeNotificationsAndHealthKitCopy() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        let plan = LocalNotificationManager.computeSleepNotificationPlan(
            wakeHour: 7,
            wakeMinute: 0,
            sleepNeedMinutes: 480,
            leadMinutes: 30
        )
        XCTAssertEqual(plan.notifyLabel, "22:30")
        XCTAssertEqual(plan.bedtimeLabel, "23:00")

        // 14:00 daytime -> schedules personalized tonight + 7 rolling future nights
        var daytimeComps = DateComponents()
        daytimeComps.year = 2026
        daytimeComps.month = 12
        daytimeComps.day = 1
        daytimeComps.hour = 14
        daytimeComps.minute = 0
        let daytimeNow = try XCTUnwrap(cal.date(from: daytimeComps))

        let daytimeEntries = LocalNotificationManager.buildRollingBedtimeSchedule(
            now: daytimeNow,
            calendar: cal,
            plan: plan,
            sleepDebtMinutes: 45,
            strainPercent: 72,
            hasStrainData: true,
            userName: "Aitor",
            daysAhead: 7
        )
        XCTAssertEqual(daytimeEntries.count, 8)
        XCTAssertEqual(daytimeEntries[0].identifier, "com.improving.notif.sleep.bedtime.today")
        XCTAssertTrue(daytimeEntries[0].isPersonalizedTonight)
        XCTAssertTrue(daytimeEntries[0].body.contains("deuda +45 min"))
        XCTAssertTrue(daytimeEntries[0].body.contains("esfuerzo 72%"))
        XCTAssertEqual(daytimeEntries[1].identifier, "com.improving.notif.sleep.bedtime.d1")
        XCTAssertFalse(daytimeEntries[1].isPersonalizedTonight)
        XCTAssertFalse(daytimeEntries[1].body.contains("deuda +45 min"))

        // 23:15 after tonight's bedtime notify -> skips tonight, schedules d1...d7
        var lateComps = daytimeComps
        lateComps.hour = 23
        lateComps.minute = 15
        let lateNow = try XCTUnwrap(cal.date(from: lateComps))
        let lateEntries = LocalNotificationManager.buildRollingBedtimeSchedule(
            now: lateNow,
            calendar: cal,
            plan: plan,
            sleepDebtMinutes: 45,
            strainPercent: 72,
            hasStrainData: true,
            userName: "Aitor",
            daysAhead: 7
        )
        XCTAssertEqual(lateEntries.count, 7)
        XCTAssertEqual(lateEntries.first?.identifier, "com.improving.notif.sleep.bedtime.d1")
        XCTAssertTrue(lateEntries.allSatisfy { $0.fireDate > lateNow })

        let hkCopy = LocalNotificationManager.smartAlarmBody(userName: "Aitor", usesLiveHealthKit: true)
        XCTAssertTrue(hkCopy.contains("Abre Improving"))
        XCTAssertFalse(hkCopy.contains("Sync Improving"))

        let shortcutCopy = LocalNotificationManager.smartAlarmBody(userName: "Aitor", usesLiveHealthKit: false)
        XCTAssertTrue(shortcutCopy.contains("Sync Improving"))
    }

    #if os(iOS)
    @MainActor
    func testHealthKitResyncCleansStaleHrvDeletedWorkoutsAndRestDayStrain() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_hk_clean_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let day1 = cal.date(byAdding: .day, value: -2, to: today)!
        let day2 = cal.date(byAdding: .day, value: -1, to: today)!
        let iso1: String = store.isoFormatter.string(from: day1)
        let iso2: String = store.isoFormatter.string(from: day2)

        let hkWorkout = EffortEventItem(
            id: UUID().uuidString,
            title: "Carrera exterior",
            timeRange: "08:00 - 08:45",
            durationMin: 45,
            avgHrBpm: 156,
            strainScore: 12.5,
            strainPct: 60,
            categoryLabel: "Cardio",
            kcal: 480,
            dateIso: iso1,
            sourceName: "Apple Watch"
        )
        let manualWorkout = EffortEventItem(
            id: UUID().uuidString,
            title: "Pesas manuales",
            timeRange: "18:00 - 18:45",
            durationMin: 45,
            avgHrBpm: 0,
            strainScore: 8.0,
            strainPct: 38,
            categoryLabel: "Fuerza",
            kcal: 260,
            dateIso: iso1,
            sourceName: nil
        )
        let shortcutWorkout = EffortEventItem(
            id: "sh_wk_1",
            title: "Bici",
            timeRange: "10:00 - 10:30",
            durationMin: 30,
            avgHrBpm: 135,
            strainScore: 7.0,
            strainPct: 33,
            categoryLabel: "Cardio",
            kcal: 240,
            dateIso: iso1,
            sourceName: "Apple Health"
        )
        XCTAssertTrue(ImprovingStore.isHealthKitImportedWorkout(hkWorkout))
        XCTAssertFalse(ImprovingStore.isHealthKitImportedWorkout(manualWorkout))
        XCTAssertFalse(ImprovingStore.isHealthKitImportedWorkout(shortcutWorkout))

        // Seed day1 with stale Bevel HRV + HK workout + manual workout, and day2 with stale strain
        store.realHistory[iso1] = RealBiometricDaySummary(
            dateIso: iso1,
            restingHrBpm: 52.0,
            hrvMs: 71.0,
            hrvMethodLabel: "RMSSD · Bevel (Todo el sueño)",
            workouts: [hkWorkout, manualWorkout],
            hrvSampleCount: 12
        )
        store.realHistory[iso2] = RealBiometricDaySummary(
            dateIso: iso2,
            strain21: 15.0,
            strainPct: 71
        )

        let emptyHrv = ProcessedNightlyHRV(medianHRV: 0, weightedHRV: 0, sampleCount: 0, confidence: .low, method: "RMSSD · WHOOP")
        let emptyHr = ProcessedNightlyHeartRate(restingHR: 0, sleepingMeanHR: 0, sleepingMinHR: 0)
        let emptyVitals = ProcessedNocturnalVitals()

        // Re-sync day1 with NO HRV & NO HealthKit workouts, plus day2 as a complete rest day (nil strain)
        let snap1 = DailyHealthSnapshot(
            day: day1,
            sleep: nil,
            hrv: emptyHrv,
            heartRate: emptyHr,
            vitals: emptyVitals,
            steps: 6000,
            activeCalories: nil,
            basalCalories: nil,
            workouts: [],
            liveHeartRate: nil,
            intradayHrSamples: [],
            sleepHrSamples: [],
            sleepHrvSamples: [],
            sleepRespSamples: [],
            sleepSpo2Samples: [],
            vo2Max: nil,
            hrRecoveryBpm: nil,
            bodyWeightKg: nil,
            bodyFatPct: nil,
            leanMassKg: nil,
            systolicBp: nil,
            diastolicBp: nil,
            daylightMinutes: nil,
            sleepNoiseOver50Db: nil
        )
        let snap2 = DailyHealthSnapshot(
            day: day2,
            sleep: nil,
            hrv: emptyHrv,
            heartRate: emptyHr,
            vitals: emptyVitals,
            steps: 1200,
            activeCalories: nil,
            basalCalories: nil,
            workouts: [],
            liveHeartRate: nil,
            intradayHrSamples: [],
            sleepHrSamples: [],
            sleepHrvSamples: [],
            sleepRespSamples: [],
            sleepSpo2Samples: [],
            vo2Max: nil,
            hrRecoveryBpm: nil,
            bodyWeightKg: nil,
            bodyFatPct: nil,
            leanMassKg: nil,
            systolicBp: nil,
            diastolicBp: nil,
            daylightMinutes: nil,
            sleepNoiseOver50Db: nil
        )

        store.ingestHealthKitSnapshots([snap1, snap2])

        // Day 1: stale HRV & deleted HK workout removed, manual Improving workout preserved!
        let d1 = try XCTUnwrap(store.realHistory[iso1])
        XCTAssertNil(d1.hrvMs)
        XCTAssertNil(d1.hrvMethodLabel)
        XCTAssertNil(d1.hrvSampleCount)
        XCTAssertEqual(d1.workouts.count, 1)
        XCTAssertEqual(d1.workouts.first?.title, "Pesas manuales")

        // Day 2: rest day cleared stale strain cleanly!
        let d2 = try XCTUnwrap(store.realHistory[iso2])
        XCTAssertNil(d2.strain21)
        XCTAssertNil(d2.strainPct)
    }

    func testKubiosAdaptiveRmssdPreservesHighHrvAthletesAndRejectsEctopicArtifacts() throws {
        // Construct a clean 60-beat high-HRV athlete series (mean RR = 1200 ms / 50 bpm, strong RSA ~135 ms RMSSD)
        let meanRr: Double = 1200.0
        let period: Double = 4.6
        let rsaAmp: Double = 152.0
        var cleanRr: [Double] = []
        cleanRr.reserveCapacity(60)
        for i in 0..<60 {
            let phase: Double = 2.0 * Double.pi * Double(i) / period
            cleanRr.append(meanRr + rsaAmp * sin(phase))
        }

        // Compute exact ground-truth RMSSD directly from cleanRr
        var gtSq: Double = 0.0
        for i in 1..<cleanRr.count {
            let d: Double = cleanRr[i] - cleanRr[i - 1]
            gtSq += d * d
        }
        let groundTruth: Double = sqrt(gtSq / Double(cleanRr.count - 1))
        XCTAssertGreaterThan(groundTruth, 120.0)

        // Convert RR intervals to cumulative beat timestamps for HealthKitReader.computeBeatSeriesRmssd
        func makeBeats(_ rrs: [Double]) -> [(TimeInterval, Bool)] {
            var t: TimeInterval = 0.0
            var out: [(TimeInterval, Bool)] = [(0.0, false)]
            for rr in rrs {
                t += rr / 1000.0
                out.append((t, false))
            }
            return out
        }

        let hkClean = try XCTUnwrap(HealthKitReader.computeBeatSeriesRmssd(beats: makeBeats(cleanRr)))
        let engClean = try XCTUnwrap(WhoopPhysiologyEngine.computeRmssdFromRRSegments([cleanRr]))
        // Zero high-HRV downward clipping! (Previously fixed 200 ms cap crushed ~135 ms down to ~104 ms!)
        XCTAssertEqual(hkClean, groundTruth, accuracy: 2.0)
        XCTAssertEqual(engClean, groundTruth, accuracy: 2.0)

        // Now inject an ectopic premature-compensatory pair (-38% / +42%) and a missed beat (+92%)
        var noisyRr: [Double] = cleanRr
        noisyRr[18] = meanRr * 0.62
        noisyRr[19] = meanRr * 1.42
        noisyRr[40] = 1980.0

        let hkNoisy = try XCTUnwrap(HealthKitReader.computeBeatSeriesRmssd(beats: makeBeats(noisyRr)))
        let engNoisy = try XCTUnwrap(WhoopPhysiologyEngine.computeRmssdFromRRSegments([noisyRr]))
        // Ectopic & missed-beat spikes must be rejected cleanly (stay near ground truth, NOT blow up > 210 ms!)
        XCTAssertEqual(hkNoisy, groundTruth, accuracy: 12.0)
        XCTAssertEqual(engNoisy, groundTruth, accuracy: 12.0)
    }

    func testPhase1PurePersonalRecoveryBeatWeightedHrvAndSleepConsistency() throws {
        // 1. Mature baseline (>= 14 days): 0% population cohort bias! High-HRV athlete (base 110 ms) fatigued at 82 ms
        // MUST get identical pure-personal score regardless of population profile!
        var athlete = UserPhysiologyProfile()
        athlete.ageYears = 24.0
        athlete.sex = .male
        let hrvBase = PersonalBaselineStats(mean: log(110.0), sigma: 0.16, count: 30)
        let rhrBase = PersonalBaselineStats(mean: 49.0, sigma: 2.0, count: 30)
        let respBase = PersonalBaselineStats(mean: 14.2, sigma: 0.6, count: 30)

        let recWithProfile = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: 82.0, rhrBpm: 52.0, respRpm: 14.5, spo2Pct: 98.0, wristTempDeltaC: 0.0,
            lnHrvBaseline: hrvBase, rhrBaseline: rhrBase, respBaseline: respBase,
            profile: athlete, method: .bevel
        ))
        let recNoProfile = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: 82.0, rhrBpm: 52.0, respRpm: 14.5, spo2Pct: 98.0, wristTempDeltaC: 0.0,
            lnHrvBaseline: hrvBase, rhrBaseline: rhrBase, respBaseline: respBase,
            profile: nil, method: .bevel
        ))
        XCTAssertEqual(recWithProfile, recNoProfile)
        XCTAssertLessThan(recWithProfile, 45)

        // 2. Beat-quality-weighted HRV gives full 60-beat Watch strips higher weight than choppy 10-beat strips
        let now = Date()
        let weightedSamples: [TimedHealthSample] = [
            TimedHealthSample(date: now, value: 90.0, cleanPairCount: 60),
            TimedHealthSample(date: now.addingTimeInterval(900), value: 90.0, cleanPairCount: 60),
            TimedHealthSample(date: now.addingTimeInterval(1800), value: 50.0, cleanPairCount: 10)
        ]
        let unweightedGeom: Double = exp((log(90.0) + log(90.0) + log(50.0)) / 3.0)
        let weightedGeom: Double = HealthKitReader.aggregateWeightedHrv(weightedSamples)
        XCTAssertGreaterThan(weightedGeom, unweightedGeom + 8.0)

        // 3. Circadian Sleep Consistency integrates cleanly into Bevel Sleep Score
        let consistentSleep: Int = WhoopPhysiologyEngine.computeBevelSleepScore(
            asleepMinutes: 465, inBedMinutes: 490, deepMinutes: 82, remMinutes: 100,
            awakeMinutes: 12, awakeCount: 1, hrDipPct: 14.0, targetMinutes: 480.0,
            consistencyPct: 92
        )
        let erraticSleep: Int = WhoopPhysiologyEngine.computeBevelSleepScore(
            asleepMinutes: 465, inBedMinutes: 490, deepMinutes: 82, remMinutes: 100,
            awakeMinutes: 12, awakeCount: 1, hrDipPct: 14.0, targetMinutes: 480.0,
            consistencyPct: 38
        )
        XCTAssertGreaterThan(consistentSleep, erraticSleep + 3)

        // 4. Learned personal sleep need adapts toward top-recovery nights once >= 21 real nights exist
        var history: [RealBiometricDaySummary] = []
        history.reserveCapacity(30)
        for i in 1...30 {
            let isTop: Bool = (i % 3 == 0)
            let day = RealBiometricDaySummary(
                dateIso: String(format: "2026-11-%02d", i),
                asleepMinutes: isTop ? 430 : 380,
                recoveryPct: isTop ? 89 : 54
            )
            history.append(day)
        }
        let learned: Int = WhoopPhysiologyEngine.computeLearnedBaseSleepMinutes(history: history, fallbackMinutes: 480)
        XCTAssertLessThan(learned, 468)
        XCTAssertGreaterThanOrEqual(learned, 420)
    }

    func testPhase2DynamicStressCooldownActiveKcalAndStrainScaledEnergy() throws {
        // 1. Dynamic post-workout EPOC cooldown scales with workout Strain
        XCTAssertEqual(AppleHealthExportImporter.dynamicPostWorkoutCooldownSeconds(forStrainPct: 88), 45 * 60)
        XCTAssertEqual(AppleHealthExportImporter.dynamicPostWorkoutCooldownSeconds(forStrainPct: 65), 30 * 60)
        XCTAssertEqual(AppleHealthExportImporter.dynamicPostWorkoutCooldownSeconds(forStrainPct: 40), 20 * 60)
        XCTAssertEqual(AppleHealthExportImporter.dynamicPostWorkoutCooldownSeconds(forStrainPct: 18), 15 * 60)

        let baseDay: Int64 = 1_764_547_200 // 00:00 UTC
        let wkStart: Int64 = baseDay + 10 * 3600
        let wkEnd: Int64 = baseDay + 11 * 3600
        let tPost25: Int64 = wkEnd + 25 * 60
        let t1400: Int64 = baseDay + 14 * 3600
        let bin1400: Int = (14 * 60) / 5

        let hrSamples: [(Int64, Int, Double)] = [
            (tPost25, 11 * 60 + 25, 112.0),
            (t1400, 14 * 60, 112.0)
        ]

        // 25 min after brutal 88% workout -> inside 45m EPOC cooldown: excluded when `includeWorkoutStress: false`,
        // smoothly EPOC-dampened below resting equivalent when `includeWorkoutStress: true`!
        let stressHardExcluded = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: hrSamples, rhrRef: 54.0, maxHr: 192.0, hrvFactor: 1.0,
            sleepStartEpoch: nil, sleepEndEpoch: nil,
            workoutLoadSpans: [(span: wkStart...wkEnd, strainPct: 88)],
            includeWorkoutStress: false
        )
        XCTAssertEqual(stressHardExcluded.count, 1)
        XCTAssertEqual(stressHardExcluded.first?.minuteOfDay, 14 * 60)

        let stressHardContinuous = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: hrSamples, rhrRef: 54.0, maxHr: 192.0, hrvFactor: 1.0,
            sleepStartEpoch: nil, sleepEndEpoch: nil,
            workoutLoadSpans: [(span: wkStart...wkEnd, strainPct: 88)],
            includeWorkoutStress: true
        )
        XCTAssertEqual(stressHardContinuous.count, 2)
        let postHardVal = try XCTUnwrap(stressHardContinuous.first(where: { $0.minuteOfDay == 11 * 60 + 25 })?.value)
        let baseline1400Val = try XCTUnwrap(stressHardContinuous.first(where: { $0.minuteOfDay == 14 * 60 })?.value)
        XCTAssertLessThan(postHardVal, baseline1400Val - 8.0)

        // 25 min after light 18% walk -> past 15m cooldown (unattenuated!)
        let stressLight = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: hrSamples, rhrRef: 54.0, maxHr: 192.0, hrvFactor: 1.0,
            sleepStartEpoch: nil, sleepEndEpoch: nil,
            workoutLoadSpans: [(span: wkStart...wkEnd, strainPct: 18)],
            includeWorkoutStress: false
        )
        XCTAssertEqual(stressLight.count, 2)

        // Non-step physical exertion (0 steps, 24 active kcal in 5m) lowers stress dramatically vs stationary HR
        let stationaryStress = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: [(t1400, 14 * 60, 112.0)], rhrRef: 54.0, maxHr: 192.0, hrvFactor: 1.0,
            sleepStartEpoch: nil, sleepEndEpoch: nil
        ).first?.value ?? 0.0
        let activeExertionStress = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: [(t1400, 14 * 60, 112.0)], rhrRef: 54.0, maxHr: 192.0, hrvFactor: 1.0,
            sleepStartEpoch: nil, sleepEndEpoch: nil,
            activeKcalBuckets5m: [bin1400: 24.0]
        ).first?.value ?? 0.0
        XCTAssertLessThan(activeExertionStress, stationaryStress - 10.0)

        // 2. Energy Bank drains strictly MORE for high-strain workouts & extreme heat stress
        let morningAnchor = TimedBiometricPoint(minuteOfDay: 9 * 60, value: 18.0, epochSec: baseDay + 9 * 3600)
        let eveningAnchor = TimedBiometricPoint(minuteOfDay: 18 * 60, value: 38.0, epochSec: baseDay + 18 * 3600)

        let energyLightWk = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: [morningAnchor, eveningAnchor],
            startingEnergy: 90.0, recoveryPct: 80, sleepPct: 82,
            sleepStartEpoch: nil, sleepEndEpoch: nil,
            dayStartEpoch: baseDay,
            workoutLoadSpans: [(span: wkStart...wkEnd, strainPct: 18)],
            heatStressLevel: 0
        )
        let energyHardWk = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: [morningAnchor, eveningAnchor],
            startingEnergy: 90.0, recoveryPct: 80, sleepPct: 82,
            sleepStartEpoch: nil, sleepEndEpoch: nil,
            dayStartEpoch: baseDay,
            workoutLoadSpans: [(span: wkStart...wkEnd, strainPct: 90)],
            heatStressLevel: 0
        )
        let energyHardHeat = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: [morningAnchor, eveningAnchor],
            startingEnergy: 90.0, recoveryPct: 80, sleepPct: 82,
            sleepStartEpoch: nil, sleepEndEpoch: nil,
            dayStartEpoch: baseDay,
            workoutLoadSpans: [(span: wkStart...wkEnd, strainPct: 90)],
            heatStressLevel: 2
        )
        let endLight = try XCTUnwrap(energyLightWk.last?.value)
        let endHard = try XCTUnwrap(energyHardWk.last?.value)
        let endHeat = try XCTUnwrap(energyHardHeat.last?.value)
        XCTAssertLessThan(endHard, endLight - 4.0)
        XCTAssertLessThan(endHeat, endHard - 1.5)
    }

    @MainActor
    func testWatchContractSnapshotMadrugadaHonestyAndInboundEventDedup() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_watch_bridge_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        let todayIso: String = store.isoFormatter.string(from: Date())

        // 1. Madrugada before primary sleep (>= 120 min): Watch snapshot MUST report nil Recovery & Sleep
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 51.0,
            hrvMs: 74.0,
            strainPct: 12,
            energyBankPercent: 62
        )
        let preSleepSnap = store.buildWatchSnapshot()
        XCTAssertNil(preSleepSnap.recoveryPct)
        XCTAssertNil(preSleepSnap.sleepPct)
        XCTAssertEqual(preSleepSnap.sleepDurationText, "--")
        XCTAssertEqual(preSleepSnap.strainPct, 12)
        XCTAssertFalse(preSleepSnap.isStale(now: preSleepSnap.updatedAt.addingTimeInterval(3600)))
        XCTAssertTrue(preSleepSnap.isStale(now: preSleepSnap.updatedAt.addingTimeInterval(37 * 3600)))

        // visibleStateEquals ignores updatedAt timestamp while detecting visible metric changes
        var sameVisible = preSleepSnap
        sameVisible.updatedAt = preSleepSnap.updatedAt.addingTimeInterval(600)
        XCTAssertTrue(preSleepSnap.visibleStateEquals(sameVisible))
        sameVisible.waterGlassesToday += 1
        XCTAssertFalse(preSleepSnap.visibleStateEquals(sameVisible))

        // 2. Once real primary sleep exists, Watch snapshot unlocks Sleep % & Recovery %
        store.realHistory[todayIso]?.asleepMinutes = 450
        store.realHistory[todayIso]?.sleepPct = 88
        store.realHistory[todayIso]?.recoveryPct = 81
        let awakeSnap = store.buildWatchSnapshot()
        XCTAssertEqual(awakeSnap.recoveryPct, 81)
        XCTAssertEqual(awakeSnap.sleepPct, 88)
        XCTAssertEqual(awakeSnap.sleepDurationText, "7h 30m")

        // 3. Inbound Watch events (water, habit, strength workout) apply cleanly & deduplicate by eventId!
        let bridge = WatchConnectivityBridge.shared
        bridge.resetForTests()

        let waterEv = WatchInboundEvent(eventId: "w_ev_1", kind: .addWaterGlass, dateIso: todayIso, waterDelta: 1)
        let encodedWater = try XCTUnwrap(waterEv.encodedUserInfo())
        let decodedWater = try XCTUnwrap(WatchInboundEvent.decode(from: encodedWater))
        XCTAssertEqual(decodedWater.eventId, "w_ev_1")
        XCTAssertTrue(bridge.handleInboundEvent(decodedWater, into: store))
        XCTAssertFalse(bridge.handleInboundEvent(decodedWater, into: store)) // Duplicate ignored!
        XCTAssertEqual(store.hydrationGlassesByDate[todayIso], 1)

        let habitEv = WatchInboundEvent(eventId: "w_ev_2", kind: .toggleHabit, dateIso: todayIso, habitId: "creatine", habitEnabled: true)
        XCTAssertTrue(bridge.handleInboundEvent(habitEv, into: store))
        XCTAssertEqual(store.journalCheckinsByDate[todayIso]?["creatine"], .yes)

        let setPayload = WatchCompletedSetPayload(
            exercise: "Press banca",
            reps: 8,
            weightKg: 75.0,
            primaryMuscleRawValues: ["Pectorales"]
        )
        let wkEv = WatchInboundEvent(
            eventId: "w_ev_3",
            kind: .completeStrengthSession,
            dateIso: todayIso,
            workoutTitle: "Empuje Watch",
            durationMin: 40,
            kcal: 280,
            rpe: 8,
            completedSets: [setPayload, setPayload]
        )
        XCTAssertTrue(bridge.handleInboundEvent(wkEv, into: store))
        XCTAssertFalse(bridge.handleInboundEvent(wkEv, into: store)) // Duplicate ignored!
        XCTAssertTrue(store.realHistory[todayIso]?.workouts.contains(where: { $0.title == "Empuje Watch" }) == true)
        XCTAssertEqual(store.strengthLogs.count, 2)
    }

    @MainActor
    func testSmartAlarmLightSleepDetectorSchedulingHapticRampAndBridgeSync() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        // 1. Midnight-crossing schedule (22:00 -> target 00:15 with 30m window => 23:45..00:15)
        var nightComps = DateComponents()
        nightComps.year = 2026
        nightComps.month = 12
        nightComps.day = 1
        nightComps.hour = 22
        nightComps.minute = 0
        let nightNow = try XCTUnwrap(cal.date(from: nightComps))

        let midnightCfg = WatchSmartAlarmConfig(
            enabled: true,
            targetHour: 0,
            targetMinute: 15,
            windowMinutes: 30,
            mode: .lightSleep,
            hapticProfile: .gentleRamp
        )
        let midnightSched = try XCTUnwrap(SmartWakeEngine.computeNextSchedule(config: midnightCfg, now: nightNow, calendar: cal))
        XCTAssertEqual(midnightSched.effectiveWindowMinutes, 30)
        XCTAssertEqual(Int(midnightSched.targetWakeDate.timeIntervalSince(midnightSched.windowStartDate)), 1800)
        XCTAssertEqual(Int(midnightSched.targetWakeDate.timeIntervalSince(midnightSched.sessionStartDate)), 1500)
        XCTAssertTrue(midnightSched.withinWatch36hHorizon)

        // Exact-time schedule opens 60s before targetWakeDate for crisp on-the-dot haptics
        let exactCfg = WatchSmartAlarmConfig(enabled: true, targetHour: 7, targetMinute: 30, windowMinutes: 20, mode: .exactTime)
        let exactSched = try XCTUnwrap(SmartWakeEngine.computeNextSchedule(config: exactCfg, now: nightNow, calendar: cal))
        XCTAssertEqual(exactSched.effectiveWindowMinutes, 0)
        XCTAssertEqual(Int(exactSched.targetWakeDate.timeIntervalSince(exactSched.sessionStartDate)), 60)

        // Weekday filter (Mon-Fri on Saturday 09:00 -> Monday > 36h horizon!)
        var satComps = DateComponents()
        satComps.year = 2026
        satComps.month = 12
        satComps.day = 5 // Saturday
        satComps.hour = 9
        satComps.minute = 0
        let satNow = try XCTUnwrap(cal.date(from: satComps))
        let weekdayCfg = WatchSmartAlarmConfig(enabled: true, targetHour: 7, targetMinute: 0, windowMinutes: 20, mode: .lightSleep, weekdays: [2, 3, 4, 5, 6])
        let weekdaySched = try XCTUnwrap(SmartWakeEngine.computeNextSchedule(config: weekdayCfg, now: satNow, calendar: cal))
        XCTAssertEqual(cal.component(.weekday, from: weekdaySched.targetWakeDate), 2) // Monday
        XCTAssertFalse(weekdaySched.withinWatch36hHorizon)

        // 2. Deep sleep stillness + flat HR MUST NOT trigger early; hard deadline MUST ALWAYS trigger
        let morningCfg = WatchSmartAlarmConfig(enabled: true, targetHour: 7, targetMinute: 30, windowMinutes: 30, mode: .lightSleep)
        let morningSched = try XCTUnwrap(SmartWakeEngine.computeNextSchedule(config: morningCfg, now: nightNow, calendar: cal))
        var deepDetector = SmartSleepPhaseDetector(config: morningCfg, schedule: morningSched, baselineSleepingHrBpm: 52.0)
        deepDetector.ingestPreWindowNocturnalHrSamples([50.0, 51.0, 51.5, 52.0, 50.5, 51.0])

        let stillSamples: [(x: Double, y: Double, z: Double)] = Array(repeating: (0.0, 0.0, 1.001), count: 50)
        let stillEpoch = SmartMotionEpoch.summarizeAccelerometerSamples(stillSamples, timestamp: morningSched.windowStartDate.addingTimeInterval(300))
        XCTAssertLessThan(stillEpoch.motionScore, 0.05)

        for frac in [0.15, 0.45, 0.75, 0.95] {
            let t = morningSched.windowStartDate.addingTimeInterval(1800.0 * frac)
            let ev = deepDetector.evaluate(now: t, motionEpoch: stillEpoch, recentHrBpm: 51.0, hrSampleAgeSeconds: 60.0)
            XCTAssertFalse(ev.shouldTrigger)
        }
        let deadlineEv = deepDetector.evaluate(now: morningSched.targetWakeDate, motionEpoch: stillEpoch, recentHrBpm: 51.0, hrSampleAgeSeconds: 60.0)
        XCTAssertTrue(deadlineEv.shouldTrigger)
        XCTAssertEqual(deadlineEv.reason, .hardDeadline)

        // 3. Real light-sleep transition (wrist motion + HR elevation +6.5 bpm) at mid-window triggers immediately!
        var lightDetector = SmartSleepPhaseDetector(config: morningCfg, schedule: morningSched, baselineSleepingHrBpm: 52.0)
        lightDetector.ingestPreWindowNocturnalHrSamples([50.0, 51.0, 50.5, 52.0, 51.0, 50.0])

        var activeSamples: [(x: Double, y: Double, z: Double)] = []
        for i in 0..<60 {
            let boost: Double = (i % 2 == 0) ? 0.11 : 0.04
            activeSamples.append((boost, 0.03, 1.0 + boost))
        }
        let midTime = morningSched.windowStartDate.addingTimeInterval(1800.0 * 0.55)
        let activeEpoch = SmartMotionEpoch.summarizeAccelerometerSamples(activeSamples, timestamp: midTime)
        XCTAssertGreaterThan(activeEpoch.motionScore, 0.55)

        let lightEv = lightDetector.evaluate(now: midTime, motionEpoch: activeEpoch, recentHrBpm: 57.5, hrSampleAgeSeconds: 45.0)
        XCTAssertTrue(lightEv.shouldTrigger)
        XCTAssertEqual(lightEv.reason, .lightSleepMotionAndHr)

        // 4. WHOOP-style Sleep Goal mode wakes once sleepNeedMinutes is achieved without deep SWS
        let goalCfg = WatchSmartAlarmConfig(enabled: true, targetHour: 7, targetMinute: 30, windowMinutes: 30, mode: .sleepGoal, sleepNeedMinutes: 460)
        let goalSched = try XCTUnwrap(SmartWakeEngine.computeNextSchedule(config: goalCfg, now: nightNow, calendar: cal))
        var goalDetector = SmartSleepPhaseDetector(config: goalCfg, schedule: goalSched, baselineSleepingHrBpm: 52.0)
        let goalEv = goalDetector.evaluate(
            now: goalSched.windowStartDate.addingTimeInterval(1800.0 * 0.55),
            motionEpoch: stillEpoch,
            recentHrBpm: 52.0,
            hrSampleAgeSeconds: 30.0,
            estimatedAsleepMinutes: 470
        )
        XCTAssertTrue(goalEv.shouldTrigger)
        XCTAssertEqual(goalEv.reason, .sleepGoalReached)

        // 5. Progressive silent haptic ramp escalates smoothly on gentleRamp and starts firm on strong
        let g0 = SmartWakeEngine.hapticRampStep(elapsedSeconds: 2.0, profile: .gentleRamp)
        let g1 = SmartWakeEngine.hapticRampStep(elapsedSeconds: 18.0, profile: .gentleRamp)
        let g2 = SmartWakeEngine.hapticRampStep(elapsedSeconds: 35.0, profile: .gentleRamp)
        XCTAssertEqual(g0.tier, 0)
        XCTAssertEqual(g1.tier, 1)
        XCTAssertEqual(g2.tier, 2)
        XCTAssertGreaterThan(g0.intervalSeconds, g2.intervalSeconds)
        XCTAssertEqual(SmartWakeEngine.hapticRampStep(elapsedSeconds: 0.0, profile: .strong).tier, 2)

        // 6. Full iPhone <-> WatchConnectivityBridge Smart Alarm armed/config/dismissed round-trip & dedup
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_smart_alarm_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        let bridge = WatchConnectivityBridge.shared
        bridge.resetForTests()

        var cfg = store.notificationSettings
        cfg.smartAlarmHour = 7
        cfg.smartAlarmMinute = 15
        cfg.smartAlarmWindowMinutes = 20
        cfg.smartAlarmMode = .lightSleep
        store.updateNotificationSettings(cfg, promptPermission: false)
        store.setSmartAlarmEnabled(true, promptPermission: false)

        let snap = store.buildWatchSnapshot()
        XCTAssertEqual(snap.smartAlarm?.enabled, true)
        XCTAssertEqual(snap.smartAlarm?.targetTimeText, "07:15")
        XCTAssertEqual(snap.smartAlarm?.windowRangeText, "06:55–07:15")
        XCTAssertFalse(store.isSmartAlarmArmedOnWatch())

        // Watch confirms WKExtendedRuntimeSession armed -> iPhone displays armed ✓
        let futureTarget = Date().addingTimeInterval(8 * 3600)
        let futureStart = futureTarget.addingTimeInterval(-20 * 60)
        let armedEv = WatchInboundEvent(
            eventId: "alarm_arm_1",
            kind: .smartAlarmArmed,
            dateIso: store.isoFormatter.string(from: Date()),
            alarmConfig: snap.smartAlarm,
            alarmWindowStartDate: futureStart,
            alarmTargetDate: futureTarget
        )
        XCTAssertTrue(bridge.handleInboundEvent(armedEv, into: store))
        XCTAssertTrue(store.isSmartAlarmArmedOnWatch())

        // Editing time on iPhone invalidates stale Watch armed confirmation honestly!
        var editedCfg = store.notificationSettings
        editedCfg.smartAlarmMinute = 45
        store.updateNotificationSettings(editedCfg, promptPermission: false)
        XCTAssertFalse(store.isSmartAlarmArmedOnWatch())

        // Watch quick-edit syncs back to iPhone cleanly
        let watchUpdatedCfg = WatchSmartAlarmConfig(enabled: true, targetHour: 6, targetMinute: 50, windowMinutes: 15, mode: .sleepGoal)
        let updateEv = WatchInboundEvent(
            eventId: "alarm_cfg_1",
            kind: .updateSmartAlarmConfig,
            dateIso: store.isoFormatter.string(from: Date()),
            alarmConfig: watchUpdatedCfg
        )
        XCTAssertTrue(bridge.handleInboundEvent(updateEv, into: store))
        XCTAssertEqual(store.notificationSettings.smartAlarmHour, 6)
        XCTAssertEqual(store.notificationSettings.smartAlarmMinute, 50)
        XCTAssertEqual(store.notificationSettings.smartAlarmMode, .sleepGoal)

        // Watch dismisses alarm -> saves wake record, clears armed state, and deduplicates!
        let rec = WatchSmartAlarmWakeRecord(
            id: "wake_rec_1",
            dateIso: store.isoFormatter.string(from: Date()),
            targetWakeDate: futureTarget,
            actualWakeDate: futureTarget.addingTimeInterval(-12 * 60),
            windowMinutes: 20,
            minutesBeforeDeadline: 12,
            lightSleepScore: 0.72,
            peakMotionG: 0.14,
            hrElevationBpm: 5.5,
            reason: .lightSleepMotionAndHr,
            mode: .lightSleep
        )
        let dismissEv = WatchInboundEvent(
            eventId: "alarm_dismiss_1",
            kind: .smartAlarmDismissed,
            dateIso: rec.dateIso,
            wakeRecord: rec
        )
        XCTAssertTrue(bridge.handleInboundEvent(dismissEv, into: store))
        XCTAssertFalse(bridge.handleInboundEvent(dismissEv, into: store)) // Dedup!
        XCTAssertEqual(store.notificationSettings.smartAlarmWakeHistory.count, 1)
        XCTAssertEqual(store.notificationSettings.smartAlarmWakeHistory.first?.minutesBeforeDeadline, 12)
        XCTAssertFalse(store.isSmartAlarmArmedOnWatch())
    }

    @MainActor
    func testLightsOutBedtimeExactSleepLatencyWatchSyncAndSanityGuard() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current

        // 1. Night-ownership mapping: both 23:20 and 01:35 AM map to the same morning wakeDateIso!
        let beforeMidnight = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 20)))
        let afterMidnight = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 1, minute: 35)))
        XCTAssertEqual(SmartWakeEngine.wakeDateIso(forLightsOut: beforeMidnight, calendar: cal), "2026-12-02")
        XCTAssertEqual(SmartWakeEngine.wakeDateIso(forLightsOut: afterMidnight, calendar: cal), "2026-12-02")

        // 2. Exact latency calculation when Apple Health omits `inBed`
        let lightsOut = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 24)))
        let asleepStart = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 38)))
        let resolved = try XCTUnwrap(SmartWakeEngine.resolveSleepLatency(
            explicitLightsOutDate: lightsOut,
            asleepStartDate: asleepStart,
            healthKitInBedStartDate: nil,
            healthKitFallbackLatencyMinutes: nil
        ))
        XCTAssertEqual(resolved.latencyMinutes, 14)
        XCTAssertTrue(resolved.isExplicitLightsOut)
        XCTAssertEqual(resolved.sourceLabel, "Luces apagadas")

        // 3. Anti-false-positive sanity guard (> 150 min early couch tap rejected cleanly, falls back to HealthKit inBed!)
        let wayTooEarly = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 19, minute: 30)))
        let hkInBed = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 23, minute: 26)))
        let fallbackResolved = try XCTUnwrap(SmartWakeEngine.resolveSleepLatency(
            explicitLightsOutDate: wayTooEarly,
            asleepStartDate: asleepStart,
            healthKitInBedStartDate: hkInBed,
            healthKitFallbackLatencyMinutes: nil
        ))
        XCTAssertEqual(fallbackResolved.latencyMinutes, 12)
        XCTAssertFalse(fallbackResolved.isExplicitLightsOut)
        XCTAssertEqual(fallbackResolved.sourceLabel, "Apple Salud")

        // 4. End-to-end Watch `.lightsOutStarted` -> HealthKit sleep ingestion computes exact latency & refines inBedMinutes!
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_lights_out_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        let bridge = WatchConnectivityBridge.shared
        bridge.resetForTests()

        let localCal = Calendar.current
        let todayStart = localCal.startOfDay(for: Date())
        let wakeDay = localCal.date(byAdding: .day, value: -1, to: todayStart)!
        let wakeIso = store.isoFormatter.string(from: wakeDay)
        let sleepStart = wakeDay.addingTimeInterval(0.5 * 3600) // 00:30 local
        let sleepEnd = wakeDay.addingTimeInterval(7.5 * 3600)   // 07:30 local
        let tappedLightsOut = sleepStart.addingTimeInterval(-16 * 60) // 00:14 local -> 16 min latency

        let loEv = WatchInboundEvent(
            eventId: "lo_ev_1",
            kind: .lightsOutStarted,
            dateIso: wakeIso,
            lightsOutDate: tappedLightsOut
        )
        XCTAssertTrue(bridge.handleInboundEvent(loEv, into: store))
        XCTAssertNotNil(store.notificationSettings.bedtimeLightsOutEpochByWakeDate[wakeIso])

        let nightSession = NightlySleepSession(
            startDate: sleepStart,
            endDate: sleepEnd,
            inBedMinutes: 420,
            totalAsleepMinutes: 420,
            deepMinutes: 85,
            remMinutes: 100,
            coreMinutes: 235,
            awakeMinutes: 0,
            latencyMinutes: nil, // Apple Health iOS 18 omitted `inBed`!
            efficiencyPct: 100.0,
            restorativePct: 44.0,
            isPrimary: true,
            sourceName: "Apple Watch",
            stages: [],
            asleepIntervals: [(sleepStart, sleepEnd)],
            awakeIntervals: [],
            deepIntervals: []
        )
        let snap = DailyHealthSnapshot(
            day: wakeDay,
            sleep: nightSession,
            hrv: ProcessedNightlyHRV(medianHRV: 68, weightedHRV: 68, sampleCount: 12, confidence: .high),
            heartRate: ProcessedNightlyHeartRate(restingHR: 52, sleepingMeanHR: 54, sleepingMinHR: 48),
            vitals: ProcessedNocturnalVitals(),
            steps: 5000,
            activeCalories: 350,
            basalCalories: nil,
            workouts: [],
            liveHeartRate: nil,
            intradayHrSamples: [],
            sleepHrSamples: [],
            sleepHrvSamples: [],
            sleepRespSamples: [],
            sleepSpo2Samples: [],
            vo2Max: nil,
            hrRecoveryBpm: nil,
            bodyWeightKg: nil,
            bodyFatPct: nil,
            leanMassKg: nil,
            systolicBp: nil,
            diastolicBp: nil,
            daylightMinutes: nil,
            sleepNoiseOver50Db: nil
        )
        store.ingestHealthKitSnapshots([snap])

        let ingested = try XCTUnwrap(store.realHistory[wakeIso])
        XCTAssertEqual(ingested.sleepSession?.latencyMinutes, 16)
        XCTAssertEqual(ingested.sleepSession?.latencySourceLabel, "Luces apagadas")
        XCTAssertNotNil(ingested.sleepSession?.lightsOutTimeLabel)
        XCTAssertNotNil(ingested.sleepSession?.asleepStartTimeLabel)
        XCTAssertEqual(ingested.inBedMinutes, 436) // 420 asleep + 16 latency!
        XCTAssertLessThan(ingested.sleepSession?.efficiencyPct ?? 100, 100)

        // Cancel lights-out removes the bedtime entry cleanly
        let cancelEv = WatchInboundEvent(eventId: "lo_cancel_1", kind: .lightsOutCancelled, dateIso: wakeIso)
        XCTAssertTrue(bridge.handleInboundEvent(cancelEv, into: store))
        XCTAssertNil(store.notificationSettings.bedtimeLightsOutEpochByWakeDate[wakeIso])
    }

    @MainActor
    func testPhase3ObservedMaxHrSetBySetMuscularLoadAndJournalWelchDetrend() throws {
        // 1. Observed FCmax auto-calibration rejects isolated optical spikes and learns verified peaks
        let prof = UserPhysiologyProfile(ageYears: 30, sex: .male, weightKg: 75, heightCm: 178) // Tanaka = 187 bpm
        var glitchSamples: [TimedBiometricPoint] = []
        for i in 0..<12 {
            let bpm: Double = (i == 5) ? 218.0 : 152.0
            glitchSamples.append(TimedBiometricPoint(minuteOfDay: 600 + i, value: bpm, epochSec: Int64(1_764_547_200 + i * 60)))
        }
        let glitchWk = EffortEventItem(
            id: "g1", title: "Rodaje", timeRange: "10:00 - 10:30",
            durationMin: 30, avgHrBpm: 152, strainScore: 0, strainPct: 0,
            categoryLabel: "Cardio", kcal: 300, hrSamples: glitchSamples
        )
        let glitchDay = RealBiometricDaySummary(dateIso: "2026-11-10", workouts: [glitchWk])
        XCTAssertEqual(WhoopPhysiologyEngine.computeObservedPeakHrBpm(history: [glitchDay], profile: prof), 0)

        var raceSamples1: [TimedBiometricPoint] = []
        var raceSamples2: [TimedBiometricPoint] = []
        for i in 0..<12 {
            let b1: Double = (i >= 4) ? 198.0 : 172.0
            let b2: Double = (i >= 4) ? 196.0 : 170.0
            raceSamples1.append(TimedBiometricPoint(minuteOfDay: 600 + i, value: b1, epochSec: Int64(1_764_547_200 + i * 60)))
            raceSamples2.append(TimedBiometricPoint(minuteOfDay: 600 + i, value: b2, epochSec: Int64(1_764_633_600 + i * 60)))
        }
        let raceWk1 = EffortEventItem(id: "r1", title: "Series 5K", timeRange: "10:00 - 10:30", durationMin: 30, avgHrBpm: 185, strainScore: 0, strainPct: 0, categoryLabel: "Cardio", kcal: 420, hrSamples: raceSamples1)
        let raceWk2 = EffortEventItem(id: "r2", title: "Test 10K", timeRange: "10:00 - 10:40", durationMin: 40, avgHrBpm: 183, strainScore: 0, strainPct: 0, categoryLabel: "Cardio", kcal: 540, hrSamples: raceSamples2)
        let raceDays = [
            RealBiometricDaySummary(dateIso: "2026-11-11", workouts: [raceWk1]),
            RealBiometricDaySummary(dateIso: "2026-11-18", workouts: [raceWk2])
        ]
        let observedPeak = WhoopPhysiologyEngine.computeObservedPeakHrBpm(history: raceDays, profile: prof)
        XCTAssertGreaterThanOrEqual(observedPeak, 196)
        XCTAssertEqual(WhoopPhysiologyEngine.computeMaxHeartRate(profile: prof, observedPeakBpm: observedPeak), observedPeak)

        // 2. Set-by-set muscular load weights heavy %1RM sets & drop sets higher than equal-tonnage light sets!
        let heavySets: [WorkoutExerciseSetEntry] = [
            WorkoutExerciseSetEntry(weightKg: 100.0, reps: 6, setKind: .effective),
            WorkoutExerciseSetEntry(weightKg: 100.0, reps: 6, setKind: .effective),
            WorkoutExerciseSetEntry(weightKg: 100.0, reps: 6, setKind: .effective)
        ]
        let lightSets: [WorkoutExerciseSetEntry] = [
            WorkoutExerciseSetEntry(weightKg: 50.0, reps: 12, setKind: .effective),
            WorkoutExerciseSetEntry(weightKg: 50.0, reps: 12, setKind: .effective),
            WorkoutExerciseSetEntry(weightKg: 50.0, reps: 12, setKind: .effective)
        ]
        let dropSets: [WorkoutExerciseSetEntry] = [
            WorkoutExerciseSetEntry(weightKg: 100.0, reps: 6, setKind: .effective),
            WorkoutExerciseSetEntry(weightKg: 100.0, reps: 6, setKind: .effective),
            WorkoutExerciseSetEntry(weightKg: 100.0, reps: 6, setKind: .dropSet)
        ]
        let squatMuscles = [MuscleShareEntry(muscle: .cuadriceps, sharePct: 60, isPrimary: true), MuscleShareEntry(muscle: .gluteos, sharePct: 40, isPrimary: true)]
        let heavyWk = EffortEventItem(id: "sh", title: "Fuerza", timeRange: "18:00 - 19:00", durationMin: 60, avgHrBpm: 118, strainScore: 0, strainPct: 0, categoryLabel: "Fuerza", kcal: 300, rpe: 8, loggedExercises: [WorkoutExerciseEntry(name: "Sentadilla", sets: heavySets, muscleBreakdown: squatMuscles)])
        let lightWk = EffortEventItem(id: "sl", title: "Fuerza", timeRange: "18:00 - 19:00", durationMin: 60, avgHrBpm: 118, strainScore: 0, strainPct: 0, categoryLabel: "Fuerza", kcal: 300, rpe: 8, loggedExercises: [WorkoutExerciseEntry(name: "Sentadilla", sets: lightSets, muscleBreakdown: squatMuscles)])
        let dropWk = EffortEventItem(id: "sd", title: "Fuerza", timeRange: "18:00 - 19:00", durationMin: 60, avgHrBpm: 118, strainScore: 0, strainPct: 0, categoryLabel: "Fuerza", kcal: 300, rpe: 8, loggedExercises: [WorkoutExerciseEntry(name: "Sentadilla", sets: dropSets, muscleBreakdown: squatMuscles)])
        let hist1RM: [String: Double] = ["sentadilla": 120.0]

        let heavyLoad = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(for: heavyWk, userWeightKg: 75.0, historicalBest1RMByExercise: hist1RM)
        let lightLoad = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(for: lightWk, userWeightKg: 75.0, historicalBest1RMByExercise: hist1RM)
        let dropLoad = WhoopPhysiologyEngine.computeBiomechanicalMuscularLoad(for: dropWk, userWeightKg: 75.0, historicalBest1RMByExercise: hist1RM)
        XCTAssertGreaterThan(heavyLoad, lightLoad * 1.10)
        XCTAssertGreaterThan(dropLoad, heavyLoad)

        // 3. Exact Student-t p-value & Welch's t-test on Diario rolling-baseline deviations
        XCTAssertEqual(WhoopPhysiologyEngine.studentTTwoTailedPValue(absT: 2.086, df: 20.0), 0.05, accuracy: 0.002)
        XCTAssertEqual(WhoopPhysiologyEngine.studentTTwoTailedPValue(absT: 0.0, df: 20.0), 1.0, accuracy: 0.001)

        let sigRes = try XCTUnwrap(WhoopPhysiologyEngine.computeWelchTTest(
            yesValues: [11.0, 9.0, 12.0, 10.0, 13.0, 8.0, 11.0, 10.0],
            noValues: [-9.0, -11.0, -8.0, -10.0, -12.0, -7.0, -9.0, -10.0]
        ))
        XCTAssertTrue(sigRes.isSignificant95)
        XCTAssertLessThan(sigRes.pValue, 0.01)

        let noiseRes = try XCTUnwrap(WhoopPhysiologyEngine.computeWelchTTest(
            yesValues: [4.0, -3.0, 5.0, -4.0, 2.0, -1.0],
            noValues: [3.0, -2.0, 4.0, -5.0, 1.0, 0.0]
        ))
        XCTAssertFalse(noiseRes.isSignificant95)
        XCTAssertGreaterThan(noiseRes.pValue, 0.40)

        // End-to-end Diario rolling-baseline detrending removes pure seasonal step drift!
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_journal_welch_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for back in (0..<42).reversed() {
            let d = cal.date(byAdding: .day, value: -back, to: today)!
            let iso = store.isoFormatter.string(from: d)
            // Seasonal step: first 21 days recovery=55 (magnesium=no), last 21 days recovery=80 (magnesium=yes)
            let isSecondHalf = back < 21
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                asleepMinutes: 450,
                sleepPct: 84,
                recoveryPct: isSecondHalf ? 80 : 55
            )
            store.journalCheckinsByDate[iso] = [
                "magnesium": isSecondHalf ? .yes : .no,
                "creatine": (back % 2 == 0) ? .yes : .no
            ]
        }
        // Give creatine a genuine alternating +14/-14 next-day causal boost on top of the flat baseline
        for back in (0..<41).reversed() {
            let dPrev = cal.date(byAdding: .day, value: -(back + 1), to: today)!
            let isoPrev = store.isoFormatter.string(from: dPrev)
            let dCur = cal.date(byAdding: .day, value: -back, to: today)!
            let isoCur = store.isoFormatter.string(from: dCur)
            let tookCreatine = store.journalCheckinsByDate[isoPrev]?["creatine"] == .yes
            if var day = store.realHistory[isoCur] {
                day.recoveryPct = min(max((day.recoveryPct ?? 65) + (tookCreatine ? 10 : -10), 10), 99)
                store.realHistory[isoCur] = day
            }
        }
        store.dataRevision += 1
        let impacts = store.computeJournalImpacts(for: .recovery, windowDays: 60)
        let creatineImpact = try XCTUnwrap(impacts.first(where: { $0.id == "creatine" }))
        let magImpact = try XCTUnwrap(impacts.first(where: { $0.id == "magnesium" }))
        XCTAssertTrue(creatineImpact.isStatisticallySignificant)
        XCTAssertGreaterThan(creatineImpact.impactPct, 14)
        // Detrended seasonal step for magnesium is drastically smaller than naive +25 raw difference!
        XCTAssertLessThan(magImpact.impactPct, 12)
    }

    func testPhase4PhenoAgeBloodworkRecencyDecayAndHealthKitBasalTdee() throws {
        // 1. PhenoAge Tier 1 (HbA1c / PCR) carries higher clinical aging weight than Tier 3 (Vitamina D)
        let highHba1c = LabBiomarkerItem(id: "l1", name: "HbA1c", value: 6.4, unit: "%", refMin: 4.0, refMax: 5.6, optimalMin: 4.5, optimalMax: 5.2, status: .high, category: "Metabolismo")
        let lowVitD = LabBiomarkerItem(id: "l2", name: "Vitamina D", value: 18.0, unit: "ng/mL", refMin: 30.0, refMax: 100.0, optimalMin: 45.0, optimalMax: 70.0, status: .low, category: "Vitaminas")
        let tier1Fresh = WhoopPhysiologyEngine.computeBloodLabsAgeImpact(biomarkers: [highHba1c], reportAgeDays: 30)
        let tier3Fresh = WhoopPhysiologyEngine.computeBloodLabsAgeImpact(biomarkers: [lowVitD], reportAgeDays: 30)
        XCTAssertGreaterThan(tier1Fresh.totalDelta, tier3Fresh.totalDelta)

        // Lab recency decay attenuates a stale 2-year-old panel cleanly vs a fresh 30-day panel
        let tier1Stale = WhoopPhysiologyEngine.computeBloodLabsAgeImpact(biomarkers: [highHba1c], reportAgeDays: 730)
        XCTAssertLessThan(tier1Stale.totalDelta, tier1Fresh.totalDelta * 0.65)
        XCTAssertGreaterThan(tier1Stale.totalDelta, 0.0)

        // 2. HealthKit basalKcal + activeKcal calibrated TDEE adapts to real metabolism and ignores watch-off partial days
        let prof = UserPhysiologyProfile(ageYears: 26, sex: .male, weightKg: 74, heightCm: 178)
        let fallbackMet = WhoopPhysiologyEngine.computeCalibratedMaintenanceKcal(profile: prof, recentHistory: [])
        XCTAssertFalse(fallbackMet.usedRealBasal)

        var athleteDays: [RealBiometricDaySummary] = []
        for i in 1...7 {
            var d = RealBiometricDaySummary(dateIso: String(format: "2026-11-%02d", i), activeKcal: 980)
            d.basalKcal = 1980
            athleteDays.append(d)
        }
        // Inject 2 partial watch-off days (basalKcal = 390) — MUST be ignored by physiological clamp!
        var partial1 = RealBiometricDaySummary(dateIso: "2026-11-08", activeKcal: 90)
        partial1.basalKcal = 390
        var partial2 = RealBiometricDaySummary(dateIso: "2026-11-09", activeKcal: 80)
        partial2.basalKcal = 410
        athleteDays.append(contentsOf: [partial1, partial2])

        let calibrated = WhoopPhysiologyEngine.computeCalibratedMaintenanceKcal(profile: prof, recentHistory: athleteDays)
        XCTAssertTrue(calibrated.usedRealBasal)
        XCTAssertGreaterThan(calibrated.bmrKcal, fallbackMet.bmrKcal + 120)
        XCTAssertGreaterThan(calibrated.maintenanceKcal, fallbackMet.maintenanceKcal + 350)
    }

    @MainActor
    func testUnifiedKarvonenHrZonesPauseExclusionWorkoutStressAndEnergyOverlays() throws {
        // 1. Pause exclusion in HealthKitReader Karvonen zone integration:
        //    A 10-min paused break at 72 bpm must NOT inflate Z0 or drag down active avgHR!
        let t0 = Date(timeIntervalSince1970: 1_764_580_000)
        let pauseStart = t0.addingTimeInterval(10 * 60)
        let pauseEnd = t0.addingTimeInterval(20 * 60)
        let tEnd = t0.addingTimeInterval(30 * 60)
        let activeSpans = HealthKitReader.activeWorkoutIntervals(
            startDate: t0,
            endDate: tEnd,
            pauseEvents: [(isPause: true, date: pauseStart), (isPause: false, date: pauseEnd)]
        )
        XCTAssertEqual(activeSpans.count, 2)

        var samples: [TimedHealthSample] = []
        // First 10m active at 158 bpm (~77% HRR for maxHr=190, rhr=50 -> Z3)
        for m in stride(from: 0, to: 10, by: 1) {
            samples.append(TimedHealthSample(date: t0.addingTimeInterval(Double(m * 60)), value: 158.0))
        }
        // 10m PAUSED at 72 bpm (would be Z0 if pauses weren't excluded!)
        for m in stride(from: 10, to: 20, by: 1) {
            samples.append(TimedHealthSample(date: t0.addingTimeInterval(Double(m * 60)), value: 72.0))
        }
        // Final 10m active at 162 bpm (~80% HRR -> Z4)
        for m in stride(from: 20, to: 30, by: 1) {
            samples.append(TimedHealthSample(date: t0.addingTimeInterval(Double(m * 60)), value: 162.0))
        }

        let integrated = HealthKitReader.integrateKarvonenZoneSeconds(
            samples: samples,
            activeIntervals: activeSpans,
            maxHr: 190.0,
            restingHr: 50.0
        )
        XCTAssertEqual(integrated.z0, 0)
        XCTAssertGreaterThan(integrated.z3, 500)
        XCTAssertGreaterThan(integrated.z4, 500)
        XCTAssertGreaterThan(integrated.avgHr, 155.0)
        XCTAssertTrue(integrated.reachedZone4)

        // 2. Observed 90-day FCmax propagates identically into hrZoneRangesBpm & userKarvonenZoneBoundaries
        let prof = UserPhysiologyProfile(ageYears: 30, sex: .male, weightKg: 75, heightCm: 178) // Tanaka = 187
        let tanakaZones = WhoopPhysiologyEngine.hrZoneRangesBpm(profile: prof, restingHrBpm: 50.0, observedPeakHrBpm: 0)
        let calibratedZones = WhoopPhysiologyEngine.hrZoneRangesBpm(profile: prof, restingHrBpm: 50.0, observedPeakHrBpm: 200)
        XCTAssertGreaterThan(calibratedZones[4].low, tanakaZones[4].low + 8)
        XCTAssertEqual(calibratedZones[5].high, 200)

        // 3. End-to-end workout stress + Energy Bank workout drain + TimelineWorkoutOverlay visibility
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_wk_energy_stress_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let todayIso = store.isoFormatter.string(from: todayStart)
        let dayStartEp = Int64(todayStart.timeIntervalSince1970)
        let wkStartEp = dayStartEp + 17 * 3600
        let wkEndEp = dayStartEp + 18 * 3600

        var hrTuples: [(Int64, Int, Double)] = []
        // Calm morning & afternoon + hard 60-min run 17:00-18:00
        for minOfDay in stride(from: 8 * 60, through: 20 * 60, by: 10) {
            let ep = dayStartEp + Int64(minOfDay * 60)
            let bpm: Double = (minOfDay >= 17 * 60 && minOfDay <= 18 * 60) ? 166.0 : 66.0
            hrTuples.append((ep, minOfDay, bpm))
        }
        let stressPts = AppleHealthExportImporter.buildFiveMinuteStressSamples(
            hrSamples: hrTuples,
            rhrRef: 52.0,
            maxHr: 192.0,
            hrvFactor: 1.0,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            workoutLoadSpans: [(span: wkStartEp...wkEndEp, strainPct: 78)],
            includeWorkoutStress: true
        )
        let workoutStressPts = stressPts.filter { $0.isWorkout == true }
        XCTAssertGreaterThanOrEqual(workoutStressPts.count, 5)
        XCTAssertGreaterThan(workoutStressPts.map(\.value).max() ?? 0, 75.0)

        // Resting awake daily stress excludes active workout peaks so baseline autonomic stress stays calm!
        let restingAvg = try XCTUnwrap(WhoopPhysiologyEngine.computeAwakeDailyStressScore(
            stressSamples5m: stressPts,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            includeWorkoutSamples: false
        ))
        let allAwakeAvg = try XCTUnwrap(WhoopPhysiologyEngine.computeAwakeDailyStressScore(
            stressSamples5m: stressPts,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            includeWorkoutSamples: true
        ))
        XCTAssertLessThan(restingAvg, allAwakeAvg)

        let energyPts = AppleHealthExportImporter.buildContinuousFiveMinuteEnergySamples(
            stressSamples: stressPts,
            startingEnergy: 88.0,
            recoveryPct: 84,
            sleepPct: 86,
            sleepStartEpoch: nil,
            sleepEndEpoch: nil,
            dayStartEpoch: dayStartEp,
            workoutLoadSpans: [(span: wkStartEp...wkEndEp, strainPct: 78)]
        )
        let runWorkout = EffortEventItem(
            id: "wk_run_1",
            title: "Carrera",
            timeRange: "17:00 - 18:00",
            durationMin: 60,
            avgHrBpm: 166,
            strainScore: 15.2,
            strainPct: 78,
            categoryLabel: "Cardio",
            kcal: 640,
            dateIso: todayIso,
            startEpochSec: wkStartEp
        )
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 52.0,
            stressScore: restingAvg,
            energyBankPercent: Int((energyPts.last?.value ?? 50).rounded()),
            stressSamples5m: stressPts,
            energySamples5m: energyPts,
            workouts: [runWorkout]
        )
        store.dataRevision += 1

        let overlays = store.workoutTimelineOverlaysToday
        XCTAssertEqual(overlays.count, 1)
        let ov = try XCTUnwrap(overlays.first)
        XCTAssertEqual(ov.title, "Carrera")
        XCTAssertEqual(ov.sfSymbol, "figure.run")
        XCTAssertLessThan(ov.energyDeltaPct ?? 0, -10)
        XCTAssertGreaterThan(ov.avgWorkoutStress ?? 0, 70)
        XCTAssertGreaterThan(ov.peakWorkoutStress ?? 0, 75)
    }

    // MARK: - 29. Dual-Sensor Fusion (WHOOP 4.0 Direct BLE + Apple Watch HealthKit)

    @MainActor
    func testWhoop4DirectBleAndAppleWatchDualSensorFusion() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current

        let prevDay = try XCTUnwrap(AppFormatters.parseIsoDay("2026-11-28", calendar: cal))
        let wakeDay = try XCTUnwrap(AppFormatters.parseIsoDay("2026-11-29", calendar: cal))
        let prevStart = Int(cal.startOfDay(for: prevDay).timeIntervalSince1970)
        let wakeStart = Int(cal.startOfDay(for: wakeDay).timeIntervalSince1970)

        // 1. Build realistic WHOOP 4.0 historical streams:
        //    - Overnight sleep 23:00 (prevDay) -> 06:30 (wakeDay): low HR ~50 bpm, high RMSSD (~80-90 ms) with 0.25 Hz (15 rpm) RSA modulation,
        //      still wrist gravity (~0.002 g delta), per-device shifted skinTemp raw ~1290 (far from global 826 anchor!)
        //    - Morning Watch-charging gap 09:00-10:30: calm awake HR ~68 bpm
        //    - Afternoon WHOOP-only workout 18:00-18:45 (without Watch): sustained HR ~158 bpm
        var hrSamples: [HRSample] = []
        var rrSamples: [RRInterval] = []
        var gravSamples: [GravitySample] = []
        var tempSamples: [SkinTempSample] = []

        // Overnight window: 23:00 prevDay -> 06:30 wakeDay (7.5h)
        let sleepStartSec = prevStart + 23 * 3600
        let sleepEndSec = wakeStart + 6 * 3600 + 30 * 60
        for binStart in stride(from: sleepStartSec, to: sleepEndSec, by: 300) {
            // 1 Hz HR & gravity (60 samples per 5-min bin sufficient for tests)
            for s in 0..<30 {
                let ts = binStart + s * 5
                hrSamples.append(HRSample(ts: ts, bpm: 50))
                gravSamples.append(GravitySample(ts: ts, x: 0.01, y: 0.01, z: 0.999))
                gravSamples.append(GravitySample(ts: ts + 1, x: 0.011, y: 0.01, z: 0.999))
                tempSamples.append(SkinTempSample(ts: ts, raw: 1290))
            }
            // Continuous beat-to-beat R-R with clean 0.25 Hz (15.0 rpm) RSA wave + ~75-85 ms RMSSD
            var t = 0.0
            for beat in 0..<180 {
                let rsaOffset = 48.0 * sin(2.0 * Double.pi * 0.25 * t)
                let altOffset = (beat % 2 == 0) ? 34.0 : -34.0
                let rr = Int((1160.0 + rsaOffset + altOffset).rounded())
                rrSamples.append(RRInterval(ts: binStart + Int(t), rrMs: rr, srcChannel: .whoop4Historical))
                t += Double(rr) / 1000.0
            }
        }

        // Morning Watch-off charging gap 09:00 -> 10:30 (calm HR 68 bpm)
        for binStart in stride(from: wakeStart + 9 * 3600, to: wakeStart + 10 * 3600 + 30 * 60, by: 300) {
            for s in 0..<10 {
                hrSamples.append(HRSample(ts: binStart + s * 10, bpm: 68))
            }
        }

        // Afternoon WHOOP-only workout 18:00 -> 18:45 (45 min at 158 bpm)
        let whoopOnlyWkStart = wakeStart + 18 * 3600
        let whoopOnlyWkEnd = wakeStart + 18 * 3600 + 45 * 60
        for binStart in stride(from: whoopOnlyWkStart, to: whoopOnlyWkEnd, by: 300) {
            for s in 0..<15 {
                hrSamples.append(HRSample(ts: binStart + s * 10, bpm: 158))
            }
        }

        let whoopStreams = Streams(
            hr: hrSamples,
            rr: rrSamples,
            skinTemp: tempSamples,
            gravity: gravSamples
        )
        var cache: [String: WhoopBleDailySensorCache] = [:]
        let touched = DualSensorFusionEngine.ingestStreamsIntoCache(
            whoopStreams,
            family: .whoop4,
            cache: &cache,
            calendar: cal
        )
        XCTAssertTrue(touched.contains("2026-11-28"))
        XCTAssertTrue(touched.contains("2026-11-29"))

        let learnedAnchor = DualSensorFusionEngine.computePerDeviceWhoop4SkinTempAnchor(cache: cache)
        XCTAssertEqual(learnedAnchor, 1290.0, accuracy: 2.0)

        let nightBins = DualSensorFusionEngine.overnightBins(forWakeDateIso: "2026-11-29", cache: cache, calendar: cal)
        XCTAssertGreaterThanOrEqual(nightBins.count, 80)
        let rsaReadings = nightBins.compactMap(\.rsaRespRpm)
        XCTAssertGreaterThanOrEqual(rsaReadings.count, 5, "Continuous 0.25 Hz RSA wave should yield clean respiratory rate readings")
        if let medRsa = WhoopPhysiologyEngine.robustMedian(rsaReadings) {
            XCTAssertEqual(medRsa, 15.0, accuracy: 1.0)
        }

        // 2. Fuse WHOOP 4.0 cache with a rich Apple Watch day (staged Deep/REM/Core sleep + GPS workout + VO2 + SpO2 + Watch HRV 62 ms)
        let swsStart = Int64(wakeStart + 1 * 3600)
        let swsEnd = Int64(wakeStart + 2 * 3600 + 30 * 60)
        let watchStages: [SleepStageBlock] = [
            SleepStageBlock(id: "st1", stage: .core, startEpochSec: Int64(sleepStartSec), endEpochSec: swsStart),
            SleepStageBlock(id: "st2", stage: .deep, startEpochSec: swsStart, endEpochSec: swsEnd),
            SleepStageBlock(id: "st3", stage: .rem, startEpochSec: swsEnd, endEpochSec: Int64(sleepEndSec))
        ]
        let watchGpsWorkout = EffortEventItem(
            id: UUID().uuidString,
            title: "Carrera exterior",
            timeRange: "08:00 - 08:40",
            durationMin: 40,
            avgHrBpm: 152,
            strainScore: 12.1,
            strainPct: 58,
            categoryLabel: "Carrera",
            kcal: 440,
            distanceKm: 7.4,
            dateIso: "2026-11-29",
            startEpochSec: Int64(wakeStart + 8 * 3600),
            sourceName: "Apple Watch",
            hrZoneSeconds6: [60, 300, 900, 840, 300, 0],
            routePoints: [WorkoutRoutePoint(latitude: 43.263, longitude: -2.935, altitudeM: 18, speedMps: 3.1, epochSec: Int64(wakeStart + 8 * 3600))]
        )
        let watchDay = RealBiometricDaySummary(
            dateIso: "2026-11-29",
            restingHrBpm: 54.0,
            hrvMs: 62.0,
            hrvMethodLabel: "RMSSD · Bevel",
            respRateRpm: 14.6,
            wristTempDeltaC: 0.1,
            wristTempAbsoluteC: 36.4,
            spo2Percent: 98.0,
            asleepMinutes: 450,
            inBedMinutes: 465,
            deepMinutes: 90,
            remMinutes: 120,
            coreMinutes: 240,
            awakeMinutes: 15,
            sleepSession: SleepSessionDetail(
                startEpochSec: Int64(sleepStartSec),
                endEpochSec: Int64(sleepEndSec),
                sourceName: "Apple Watch",
                stages: watchStages
            ),
            stepsCount: 9_850,
            vo2MaxMlKgMin: 52.4,
            activeKcal: 680,
            workouts: [watchGpsWorkout],
            hrvSampleCount: 5
        )
        let profile = UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 74, heightCm: 178)

        let fusedAuto = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: watchDay,
            cache: cache,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .whoop,
            profile: profile,
            observedPeakHrBpm: 0,
            priorWhoopSkinTempRawBaseline: 1286.0,
            whoop4AnchorRaw: learnedAnchor,
            restingHrHint: 52.0,
            lnHrvBaselineMean: log(72.0),
            daytimeLnHrvBaselineMean: log(52.0),
            calendar: cal,
            autoWhoopWorkoutDetectionEnabled: true
        )

        // Best-of-both assertions:
        XCTAssertEqual(fusedAuto.dualSensorFusionLabel, "Fusión Dual · WHOOP 4.0 + Watch")
        XCTAssertEqual(fusedAuto.sleepSourceLabel, "Apple Watch")
        XCTAssertEqual(fusedAuto.deepMinutes, 90, "Apple Watch Deep sleep stages must be preserved")
        XCTAssertEqual(fusedAuto.remMinutes, 120, "Apple Watch REM sleep stages must be preserved")
        XCTAssertEqual(fusedAuto.vo2MaxMlKgMin, 52.4, "Apple Watch VO2 max must be preserved")
        XCTAssertEqual(fusedAuto.spo2Percent, 98.0, "Apple Watch SpO2 must be preserved")
        XCTAssertEqual(fusedAuto.wristTempAbsoluteC, 36.4, "Apple Watch absolute temp must be preserved")
        XCTAssertEqual(fusedAuto.stepsCount, 9_850, "Apple Watch steps must be preserved")
        XCTAssertEqual(fusedAuto.hrvSourceDeviceLabel, "WHOOP 4.0 BLE")
        XCTAssertTrue(fusedAuto.hrvMethodLabel?.contains("WHOOP 4.0 + Watch") == true)
        XCTAssertTrue(fusedAuto.hrvMethodLabel?.contains("SWS") == true)
        XCTAssertGreaterThan(fusedAuto.hrvMs ?? 0, 65.0, "WHOOP 4.0 continuous RMSSD inside Watch SWS should replace sparse Watch HRV")
        XCTAssertEqual(fusedAuto.restingHrBpm ?? 0, 50.0, accuracy: 0.5)
        XCTAssertEqual(fusedAuto.watchBaselineHrvMs, 62.0, "Watch baseline HRV must be preserved for lossless mode switching")
        XCTAssertGreaterThan(fusedAuto.sleepSession?.sleepHrvSamples.count ?? 0, 20, "Overnight HRV chart should be upgraded with WHOOP dense 5-min points")
        // Workouts: Watch GPS workout preserved + WHOOP-only workout appended (zero duplication)
        XCTAssertEqual(fusedAuto.workouts.count, 2)
        XCTAssertTrue(fusedAuto.workouts.contains(where: { $0.routePoints?.isEmpty == false && $0.title == "Carrera exterior" }))
        XCTAssertTrue(fusedAuto.workouts.contains(where: { $0.sourceName == "WHOOP 4.0 BLE" }))
        // Morning Watch-charging gap (09:00-10:30) filled in stressSamples5m
        XCTAssertTrue(fusedAuto.stressSamples5m.contains(where: { (9 * 60...10 * 60 + 25).contains($0.minuteOfDay) }))

        // 3. Switching to `.appleWatchPrimary` restores Apple Watch HRV instantaneously offline!
        let fusedWatchPrimary = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: fusedAuto,
            cache: cache,
            fusionMode: .appleWatchPrimary,
            hrvMethod: .bevel,
            profile: profile,
            observedPeakHrBpm: 0,
            priorWhoopSkinTempRawBaseline: 1286.0,
            whoop4AnchorRaw: learnedAnchor,
            restingHrHint: 52.0,
            lnHrvBaselineMean: log(72.0),
            daytimeLnHrvBaselineMean: log(52.0),
            calendar: cal
        )
        XCTAssertEqual(fusedWatchPrimary.hrvMs, 62.0)
        XCTAssertEqual(fusedWatchPrimary.hrvSourceDeviceLabel, "Apple Watch")
        XCTAssertEqual(fusedWatchPrimary.restingHrBpm, 54.0)

        // 4. Watch-off night fallback: WHOOP 4.0 rescues full sleep (>= 120 min), HRV, RSA resp & relative skinTempDeltaC!
        let emptyWatchOffDay = RealBiometricDaySummary(dateIso: "2026-11-29")
        let rescuedDay = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: emptyWatchOffDay,
            cache: cache,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .bevel,
            profile: profile,
            observedPeakHrBpm: 0,
            priorWhoopSkinTempRawBaseline: 1280.0,
            whoop4AnchorRaw: learnedAnchor,
            restingHrHint: 52.0,
            lnHrvBaselineMean: log(72.0),
            daytimeLnHrvBaselineMean: log(52.0),
            calendar: cal
        )
        XCTAssertTrue(rescuedDay.hasRecordedSleep)
        XCTAssertGreaterThanOrEqual(rescuedDay.asleepMinutes ?? 0, 400)
        XCTAssertEqual(rescuedDay.sleepSourceLabel, "WHOOP 4.0 (sin reloj)")
        XCTAssertEqual(rescuedDay.respRateRpm ?? 0, 15.0, accuracy: 1.0)
        XCTAssertEqual(rescuedDay.wristTempDeltaC ?? 0, 0.5, accuracy: 0.15)

        // 5. Madrugada safety gate: < 120 min WHOOP nocturnal fragment MUST NOT unlock sleep or recovery!
        var shortCache: [String: WhoopBleDailySensorCache] = [:]
        var shortHrs: [HRSample] = []
        for s in stride(from: 0, to: 65 * 60, by: 30) {
            shortHrs.append(HRSample(ts: wakeStart + s, bpm: 50))
        }
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: shortHrs), family: .whoop4, cache: &shortCache, calendar: cal)
        XCTAssertNil(DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: "2026-11-29",
            cache: shortCache,
            restingHrHint: 52.0,
            calendar: cal
        ))

        // 6. Store persistence round-trip for partitioned WHOOP 4.0 cache + fusion preferences + isolated HRV baseline label
        XCTAssertTrue(ImprovingStore.isWhoopBleHrvLabel("RMSSD · WHOOP 4.0 + Watch (SWS)"))
        XCTAssertFalse(ImprovingStore.isWhoopBleHrvLabel("RMSSD · Bevel"))

        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_whoop4_fusion_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storeURL = tmpDir.appendingPathComponent("store.json")

        let store = ImprovingStore(persistenceURL: storeURL)
        store.setPreferredWhoopModel(.whoop4)
        store.setDualSensorFusionMode(.autoBestOfBoth)
        store.setWhoopBroadcastHr(true)
        store.setWhoopFirmwareAlarmSync(true)
        store.whoopSensorCacheByDate = cache
        store.realHistory["2026-11-29"] = watchDay
        store.fuseWhoopCacheIntoHistory(forDates: ["2026-11-29"])
        store.flushPersistenceNow()

        let reloaded = ImprovingStore(persistenceURL: storeURL)
        XCTAssertEqual(reloaded.preferredWhoopModel, .whoop4)
        XCTAssertEqual(reloaded.dualSensorFusionMode, .autoBestOfBoth)
        XCTAssertTrue(reloaded.whoopBroadcastHrEnabled)
        XCTAssertTrue(reloaded.whoopFirmwareAlarmSyncEnabled)
        XCTAssertEqual(reloaded.whoopSensorCacheByDate["2026-11-29"]?.binsByMinute.count, cache["2026-11-29"]?.binsByMinute.count)
        XCTAssertEqual(reloaded.realHistory["2026-11-29"]?.dualSensorFusionLabel, "Fusión Dual · WHOOP 4.0 + Watch")
        XCTAssertNotNil(reloaded.realHistory["2026-11-29"]?.recoveryPct)
    }

    @MainActor
    func testDualSensorFusionV2ChunkBoundariesHiitGapHealingLastSwsNapsAndCoach() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone.current

        let prevDay = try XCTUnwrap(AppFormatters.parseIsoDay("2026-11-29", calendar: cal))
        let wakeDay = try XCTUnwrap(AppFormatters.parseIsoDay("2026-11-30", calendar: cal))
        let prevStart = Int(cal.startOfDay(for: prevDay).timeIntervalSince1970)
        let wakeStart = Int(cal.startOfDay(for: wakeDay).timeIntervalSince1970)
        let profile = UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 74, heightCm: 178) // maxHr=188

        // 1. Chunk-boundary additive merge + historical authority over live ticks
        let binStart = wakeStart + 10 * 3600
        let chunk1Hrs = (0..<120).map { HRSample(ts: binStart + $0, bpm: 60) }
        let chunk2Hrs = (120..<300).map { HRSample(ts: binStart + $0, bpm: 110) }
        var boundaryCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: chunk1Hrs), family: .whoop4, cache: &boundaryCache, isHistoricalOffload: true, calendar: cal)
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: chunk2Hrs), family: .whoop4, cache: &boundaryCache, isHistoricalOffload: true, calendar: cal)
        // Sparse live tick must NEVER overwrite authoritative historical bin!
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: [HRSample(ts: binStart + 5, bpm: 165)]), family: .whoop4, cache: &boundaryCache, isHistoricalOffload: false, calendar: cal)

        let mergedBin = try XCTUnwrap(boundaryCache["2026-11-30"]?.binsByMinute[10 * 60])
        XCTAssertEqual(mergedBin.hrSampleCount, 300)
        XCTAssertEqual(mergedBin.avgHrBpm, 90.0, accuracy: 0.5, "Split 5-min bin must merge weighted sum additively across chunks")
        XCTAssertEqual(mergedBin.maxHrBpm, 110.0, accuracy: 0.5, "Live BLE tick must not pollute authoritative historical bin")
        XCTAssertEqual(mergedBin.isHistoricalAuthoritative, true)

        // 2. 1 Hz HIIT interval preservation via hrBpm5HistogramSec (Zone 5 sprints inside 5-min bins!)
        var hiitHrs: [HRSample] = []
        let hiitStart = wakeStart + 17 * 3600
        for binIdx in 0..<4 { // 20-min HIIT: each 5-min bin has 90s sprint @ 184 bpm (Z5, 360s total >= 300s) + 210s jog @ 122 bpm (Z1)
            let bStart = hiitStart + binIdx * 300
            for s in 0..<90 { hiitHrs.append(HRSample(ts: bStart + s, bpm: 184)) }
            for s in 90..<300 { hiitHrs.append(HRSample(ts: bStart + s, bpm: 122)) }
        }
        var hiitCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: hiitHrs), family: .whoop4, cache: &hiitCache, isHistoricalOffload: true, calendar: cal)
        let hiitBins = hiitCache["2026-11-30"]?.sortedBins ?? []
        let hiitZones = DualSensorFusionEngine.karvonenZoneSeconds6(from: hiitBins, rhrRef: 52.0, maxHr: 188.0)
        XCTAssertGreaterThanOrEqual(hiitZones[5], 240, "1 Hz histogram must preserve Zone 5 sprint seconds instead of averaging them away!")
        let hiitWorkouts = DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-11-30",
            bins: hiitBins,
            existingWorkouts: [],
            sleepSpan: nil,
            rhrRef: 52.0,
            maxHr: 188.0,
            profile: profile,
            calendar: cal
        )
        XCTAssertEqual(hiitWorkouts.count, 1)
        XCTAssertTrue(hiitWorkouts[0].title.contains("Alta intensidad"))
        XCTAssertGreaterThanOrEqual(hiitWorkouts[0].hrZoneSeconds6?[5] ?? 0, 240)

        // 3. Partial optical dropout gap-healing (> 90s gap in middle of Apple Watch workout)
        let wkStart = Int64(wakeStart + 16 * 3600)
        var watchPts: [TimedBiometricPoint] = []
        // Watch records 16:00-16:06 and 16:20-16:30, dropping optical HR for 14 min in the middle!
        for m in 0...6 {
            watchPts.append(TimedBiometricPoint(minuteOfDay: 16 * 60 + m, value: 145, epochSec: wkStart + Int64(m * 60)))
        }
        for m in 20...30 {
            watchPts.append(TimedBiometricPoint(minuteOfDay: 16 * 60 + m, value: 152, epochSec: wkStart + Int64(m * 60)))
        }
        let watchWorkoutWithDropout = EffortEventItem(
            id: UUID().uuidString,
            title: "Fuerza + Remo",
            timeRange: "16:00 - 16:30",
            durationMin: 30,
            avgHrBpm: 148,
            strainScore: 9.2,
            strainPct: 44,
            categoryLabel: "Fuerza",
            kcal: 310,
            dateIso: "2026-11-30",
            startEpochSec: wkStart,
            sourceName: "Apple Watch",
            hrZoneSeconds6: [0, 0, 600, 360, 0, 0],
            hrSamples: watchPts,
            routePoints: [WorkoutRoutePoint(latitude: 43.26, longitude: -2.93, altitudeM: 12, speedMps: 0, epochSec: wkStart)]
        )
        var dropoutWhoopHrs: [HRSample] = []
        for s in stride(from: 0, to: 30 * 60, by: 5) {
            dropoutWhoopHrs.append(HRSample(ts: Int(wkStart) + s, bpm: 164))
        }
        var dropoutCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: dropoutWhoopHrs), family: .whoop4, cache: &dropoutCache, isHistoricalOffload: true, calendar: cal)
        let healedWorkout = DualSensorFusionEngine.enrichWorkoutWithWhoop(
            workout: watchWorkoutWithDropout,
            bins: dropoutCache["2026-11-30"]?.sortedBins ?? [],
            rhrRef: 52.0,
            maxHr: 188.0,
            profile: profile
        )
        XCTAssertGreaterThan(healedWorkout.hrSamples?.count ?? 0, watchPts.count + 8, "WHOOP 1-min HR should splice cleanly into the 14-min Watch optical dropout")
        XCTAssertEqual(healedWorkout.routePoints?.count, 1, "Watch GPS route must remain untouched")
        XCTAssertGreaterThan(healedWorkout.avgHrBpm, 148)

        // 4. Last-SWS prioritization in `.whoop` mode + concordance + Watch-off lights-out latency & daytime nap!
        var nightHrs: [HRSample] = []
        var nightRrs: [RRInterval] = []
        var nightGrav: [GravitySample] = []
        let slStart = prevStart + 23 * 3600
        let slEnd = wakeStart + 6 * 3600 + 30 * 60
        let earlySwsStart = wakeStart + 0 * 3600 + 30 * 60
        let earlySwsEnd = wakeStart + 1 * 3600 + 15 * 60
        let lateSwsStart = wakeStart + 4 * 3600 + 30 * 60
        let lateSwsEnd = wakeStart + 5 * 3600 + 15 * 60

        for bStart in stride(from: slStart, to: slEnd, by: 300) {
            let inLateSws = (bStart >= lateSwsStart && bStart < lateSwsEnd)
            let bpm = inLateSws ? 49 : 52
            for s in 0..<20 {
                nightHrs.append(HRSample(ts: bStart + s * 5, bpm: bpm))
                nightGrav.append(GravitySample(ts: bStart + s * 5, x: 0.01, y: 0.01, z: 0.999))
                nightGrav.append(GravitySample(ts: bStart + s * 5 + 1, x: 0.011, y: 0.01, z: 0.999))
            }
            // Early SWS: ~50 ms RMSSD; Late SWS: ~92 ms RMSSD!
            let alt = inLateSws ? 46.0 : 25.0
            for beat in 0..<60 {
                let rr = Int((1180.0 + (beat % 2 == 0 ? alt : -alt)).rounded())
                nightRrs.append(RRInterval(ts: bStart + beat * 2, rrMs: rr, srcChannel: .whoop4Historical))
            }
        }
        // Daytime quiet 40-min nap at 14:30 - 15:10 (still gravity + low HR ~52 bpm)
        let napStart = wakeStart + 14 * 3600 + 30 * 60
        let napEnd = wakeStart + 15 * 3600 + 10 * 60
        for bStart in stride(from: napStart, to: napEnd, by: 300) {
            for s in 0..<20 {
                nightHrs.append(HRSample(ts: bStart + s * 5, bpm: 52))
                nightGrav.append(GravitySample(ts: bStart + s * 5, x: 0.01, y: 0.01, z: 0.999))
                nightGrav.append(GravitySample(ts: bStart + s * 5 + 1, x: 0.011, y: 0.01, z: 0.999))
            }
        }

        var fullCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: nightHrs, rr: nightRrs, gravity: nightGrav), family: .whoop4, cache: &fullCache, isHistoricalOffload: true, calendar: cal)

        let twoSwsDay = RealBiometricDaySummary(
            dateIso: "2026-11-30",
            restingHrBpm: 50.0,
            hrvMs: 60.0,
            hrvMethodLabel: "RMSSD · WHOOP",
            asleepMinutes: 450,
            deepMinutes: 90,
            sleepSession: SleepSessionDetail(
                startEpochSec: Int64(slStart),
                endEpochSec: Int64(slEnd),
                sourceName: "Apple Watch",
                stages: [
                    SleepStageBlock(id: "e_sws", stage: .deep, startEpochSec: Int64(earlySwsStart), endEpochSec: Int64(earlySwsEnd)),
                    SleepStageBlock(id: "mid_c", stage: .core, startEpochSec: Int64(earlySwsEnd), endEpochSec: Int64(lateSwsStart)),
                    SleepStageBlock(id: "l_sws", stage: .deep, startEpochSec: Int64(lateSwsStart), endEpochSec: Int64(lateSwsEnd))
                ]
            )
        )
        let fusedLastSws = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: twoSwsDay,
            cache: fullCache,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .whoop,
            profile: profile,
            observedPeakHrBpm: 0,
            priorWhoopSkinTempRawBaseline: nil,
            whoop4AnchorRaw: Whoop4SkinTemp.anchorRaw,
            restingHrHint: 51.0,
            lnHrvBaselineMean: log(72.0),
            daytimeLnHrvBaselineMean: log(52.0),
            calendar: cal
        )
        XCTAssertTrue(fusedLastSws.hrvMethodLabel?.contains("Último SWS") == true)
        XCTAssertGreaterThan(fusedLastSws.hrvMs ?? 0, 82.0, "WHOOP mode should prioritize the final SWS cycle (~92 ms) over the early SWS cycle (~50 ms)")
        XCTAssertNotNil(fusedLastSws.dualSensorConcordanceLabel)
        XCTAssertTrue(fusedLastSws.dualSensorConcordanceLabel?.contains("ΔFCR Watch/WHOOP") == true)
        XCTAssertGreaterThanOrEqual(fusedLastSws.whoopNightCoveragePct ?? 0, 90)
        XCTAssertEqual(fusedLastSws.detectedNapMinutes, 40, "Quiet 40-min WHOOP afternoon nap must be detected automatically")
        XCTAssertEqual(fusedLastSws.detectedNapSpans?.count, 1)

        // Watch-off night honors explicit Lights-Out button + computes hrDipPct & continuityPct!
        let lightsOutDt = Date(timeIntervalSince1970: TimeInterval(slStart - 18 * 60))
        let watchOffRescued = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: RealBiometricDaySummary(dateIso: "2026-11-30"),
            cache: fullCache,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .bevel,
            profile: profile,
            observedPeakHrBpm: 0,
            priorWhoopSkinTempRawBaseline: nil,
            whoop4AnchorRaw: Whoop4SkinTemp.anchorRaw,
            restingHrHint: 51.0,
            lnHrvBaselineMean: log(72.0),
            daytimeLnHrvBaselineMean: log(52.0),
            daytimeHrRef: 68.0,
            explicitLightsOutDate: lightsOutDt,
            calendar: cal
        )
        XCTAssertEqual(watchOffRescued.sleepSession?.latencyMinutes, 18)
        XCTAssertNotNil(watchOffRescued.sleepSession?.lightsOutTimeLabel)
        XCTAssertGreaterThan(watchOffRescued.sleepSession?.hrDipPct ?? 0, 15.0)
        XCTAssertGreaterThanOrEqual(watchOffRescued.sleepSession?.continuityPct ?? 0, 80)

        // 5. 90-day raw cache pruning leaves recent days intact while trimming stale raw bins
        var pruneCache = fullCache
        pruneCache["2026-06-01"] = WhoopBleDailySensorCache(dateIso: "2026-06-01", deviceFamilyRaw: "whoop4", binsByMinute: [:], lastUpdatedEpoch: 0)
        let prunedCount = DualSensorFusionEngine.pruneOldCache(&pruneCache, keepDays: 90, referenceDate: wakeDay, calendar: cal)
        XCTAssertEqual(prunedCount, 1)
        XCTAssertNil(pruneCache["2026-06-01"])
        XCTAssertNotNil(pruneCache["2026-11-30"])

        // 6. Gemini AI Coach JSON surfaces dual-sensor fusion & concordance context!
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v2_coach_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        let todayIso = store.selectedDateIso
        let todayFused = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: fusedLastSws.restingHrBpm,
            hrvMs: fusedLastSws.hrvMs,
            hrvMethodLabel: fusedLastSws.hrvMethodLabel,
            asleepMinutes: fusedLastSws.asleepMinutes,
            sleepPct: 86,
            recoveryPct: 82,
            dualSensorFusionLabel: fusedLastSws.dualSensorFusionLabel,
            sleepSourceLabel: fusedLastSws.sleepSourceLabel,
            stressSourceLabel: fusedLastSws.stressSourceLabel,
            hrvSourceDeviceLabel: fusedLastSws.hrvSourceDeviceLabel,
            watchBaselineHrvMs: fusedLastSws.watchBaselineHrvMs,
            watchBaselineRhrBpm: fusedLastSws.watchBaselineRhrBpm,
            dualSensorConcordanceLabel: fusedLastSws.dualSensorConcordanceLabel,
            whoopNightCoveragePct: fusedLastSws.whoopNightCoveragePct
        )
        store.realHistory[todayIso] = todayFused
        store.whoopSensorCacheByDate = fullCache
        store.dataRevision += 1

        let coachJson = store.buildBiometricContextJson().json
        XCTAssertTrue(coachJson.contains("fusion_sensores_dual"))
        XCTAssertTrue(coachJson.contains("concordancia_sensores"))
        XCTAssertTrue(coachJson.contains("cobertura_nocturna_whoop_pct"))
    }

    func testDualSensorMixedDayHardeningPausesMotionStressZonesAndIdempotency() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let profile = UserPhysiologyProfile(ageYears: 30, sex: .male, weightKg: 75, heightCm: 178)
        let wakeDay = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 0, minute: 0))!
        let dayStart = Int(wakeDay.timeIntervalSince1970)

        // 1. Pause-aware gap-healing: Watch workout with a 5-min intentional pause MUST NOT splice resting WHOOP HR!
        let wkStart = Int64(dayStart + 9 * 3600)
        var watchRunPts: [TimedBiometricPoint] = []
        for m in 0...10 {
            watchRunPts.append(TimedBiometricPoint(minuteOfDay: 9 * 60 + m, value: 158, epochSec: wkStart + Int64(m * 60)))
        }
        // 5-min pause at minutes 11..15 (Watch excludes pause HR)
        for m in 16...30 {
            watchRunPts.append(TimedBiometricPoint(minuteOfDay: 9 * 60 + m, value: 162, epochSec: wkStart + Int64(m * 60)))
        }
        let pausedWatchRun = EffortEventItem(
            id: UUID().uuidString,
            title: "Carrera",
            timeRange: "09:00 - 09:30",
            durationMin: 25,
            avgHrBpm: 160,
            strainScore: 11.0,
            strainPct: 52,
            categoryLabel: "Cardio",
            kcal: 340,
            dateIso: "2026-12-01",
            startEpochSec: wkStart,
            activeDurationSec: 25 * 60,
            totalDurationSec: 30 * 60,
            sourceName: "Apple Watch",
            hrZoneSeconds6: [0, 0, 300, 900, 300, 0],
            hrSamples: watchRunPts
        )
        var pauseWhoopHrs: [HRSample] = []
        for s in stride(from: 0, to: 30 * 60, by: 5) {
            let inPause = (s >= 11 * 60 && s <= 15 * 60)
            pauseWhoopHrs.append(HRSample(ts: Int(wkStart) + s, bpm: inPause ? 84 : 160))
        }
        var pauseCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(
            Streams(hr: pauseWhoopHrs),
            family: .whoop4,
            cache: &pauseCache,
            isHistoricalOffload: true,
            calendar: cal
        )
        let afterPauseEnrich = DualSensorFusionEngine.enrichWorkoutWithWhoop(
            workout: pausedWatchRun,
            bins: pauseCache["2026-12-01"]?.sortedBins ?? [],
            rhrRef: 54.0,
            maxHr: 190.0,
            profile: profile
        )
        XCTAssertEqual(afterPauseEnrich.hrSamples?.count, watchRunPts.count, "Resting HR during a Watch pause must NEVER be spliced into active workout samples")
        XCTAssertEqual(afterPauseEnrich.avgHrBpm, 160)

        // 2. Watch-off WHOOP accelerometer `motionDeltaG` dampens walking HR lift while preserving seated mental stress!
        let deskStart = dayStart + 11 * 3600
        let walkStart = dayStart + 15 * 3600
        var motionHrs: [HRSample] = []
        var motionGrav: [GravitySample] = []
        for b in 0..<4 {
            let dTs = deskStart + b * 300
            let wTs = walkStart + b * 300
            for s in 0..<40 {
                // Identical 106 bpm HR in both stretches, but 0.03 g at desk vs 0.42 g brisk walking!
                motionHrs.append(HRSample(ts: dTs + s * 5, bpm: 106))
                motionGrav.append(GravitySample(ts: dTs + s * 5, x: 0.01, y: 0.01, z: 0.999))
                motionGrav.append(GravitySample(ts: dTs + s * 5 + 1, x: 0.03, y: 0.02, z: 0.998))

                motionHrs.append(HRSample(ts: wTs + s * 5, bpm: 106))
                motionGrav.append(GravitySample(ts: wTs + s * 5, x: 0.0, y: 0.0, z: 1.0))
                motionGrav.append(GravitySample(ts: wTs + s * 5 + 1, x: 0.30, y: 0.30, z: 0.90))
            }
        }
        var motionCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(
            Streams(hr: motionHrs, gravity: motionGrav),
            family: .whoop4,
            cache: &motionCache,
            isHistoricalOffload: true,
            calendar: cal
        )
        let motionFused = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: RealBiometricDaySummary(dateIso: "2026-12-01", restingHrBpm: 54.0, hrvMs: 65.0),
            cache: motionCache,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .bevel,
            profile: profile,
            observedPeakHrBpm: 190,
            priorWhoopSkinTempRawBaseline: nil,
            whoop4AnchorRaw: Whoop4SkinTemp.anchorRaw,
            restingHrHint: 54.0,
            lnHrvBaselineMean: log(65.0),
            daytimeLnHrvBaselineMean: log(50.0),
            calendar: cal
        )
        let deskStress = motionFused.stressSamples5m.filter { $0.minuteOfDay >= 660 && $0.minuteOfDay < 680 }.map(\.value)
        let walkStress = motionFused.stressSamples5m.filter { $0.minuteOfDay >= 900 && $0.minuteOfDay < 920 }.map(\.value)
        XCTAssertFalse(deskStress.isEmpty)
        XCTAssertFalse(walkStress.isEmpty)
        let avgDesk = deskStress.reduce(0, +) / Double(deskStress.count)
        let avgWalk = walkStress.reduce(0, +) / Double(walkStress.count)
        XCTAssertGreaterThan(avgDesk, avgWalk + 15.0, "WHOOP 4.0 motionDeltaG must dampen Watch-off walking HR lift without hiding seated mental stress")

        // 3. Mixed-day disjoint zones (Watch morning Z1 + Watch-off WHOOP afternoon Z1) + 100% idempotent offline re-fusion!
        let watchMorningDay = RealBiometricDaySummary(
            dateIso: "2026-12-01",
            restingHrBpm: 54.0,
            hrvMs: 68.0,
            hrZoneMinutes: [15, 0, 0, 0, 0],
            hrZone0Minutes: 30,
            stressSamples5m: [
                TimedBiometricPoint(minuteOfDay: 540, value: 32.0, epochSec: Int64(dayStart + 540 * 60)),
                TimedBiometricPoint(minuteOfDay: 545, value: 34.0, epochSec: Int64(dayStart + 545 * 60))
            ],
            stressSourceLabel: "Apple Watch"
        )
        var afternoonWhoopHrs: [HRSample] = []
        // 10 min of afternoon Z1 (~130 bpm, < 15 min standalone workout gate so it's pure Watch-off residual Z1!)
        for s in 0..<(10 * 60) {
            afternoonWhoopHrs.append(HRSample(ts: dayStart + 16 * 3600 + s, bpm: 130))
        }
        var mixedCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(
            Streams(hr: afternoonWhoopHrs),
            family: .whoop4,
            cache: &mixedCache,
            isHistoricalOffload: true,
            calendar: cal
        )
        let pass1 = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: watchMorningDay,
            cache: mixedCache,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .bevel,
            profile: profile,
            observedPeakHrBpm: 190,
            priorWhoopSkinTempRawBaseline: nil,
            whoop4AnchorRaw: Whoop4SkinTemp.anchorRaw,
            restingHrHint: 54.0,
            lnHrvBaselineMean: log(68.0),
            daytimeLnHrvBaselineMean: log(52.0),
            calendar: cal
        )
        XCTAssertGreaterThanOrEqual(pass1.hrZoneMinutes[0], 24, "Watch morning Z1 (15m) + Watch-off WHOOP afternoon residual Z1 (10m) must combine cleanly")
        XCTAssertGreaterThan(pass1.stressSamples5m.count, watchMorningDay.stressSamples5m.count)
        XCTAssertTrue(pass1.stressSourceLabel?.contains("WHOOP") == true)

        // Running offline fusion a second & third time MUST stay 100% idempotent (zero double-counting or stress drift!)
        let pass2 = DualSensorFusionEngine.fuseDayWithWhoopCache(
            day: pass1,
            cache: mixedCache,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .bevel,
            profile: profile,
            observedPeakHrBpm: 190,
            priorWhoopSkinTempRawBaseline: nil,
            whoop4AnchorRaw: Whoop4SkinTemp.anchorRaw,
            restingHrHint: 54.0,
            lnHrvBaselineMean: log(68.0),
            daytimeLnHrvBaselineMean: log(52.0),
            calendar: cal
        )
        XCTAssertEqual(pass2.hrZoneMinutes, pass1.hrZoneMinutes)
        XCTAssertEqual(pass2.stressSamples5m, pass1.stressSamples5m)
    }

    // MARK: - 30. Precision Masterplan Golden Datasets (Phases 1–6)

    @MainActor
    func testPrecisionMasterplanAllSixPhasesGoldenDatasets() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let profile = UserPhysiologyProfile(ageYears: 30, sex: .male, weightKg: 75, heightCm: 178)
        let wakeDay = try XCTUnwrap(AppFormatters.parseIsoDay("2026-12-01", calendar: cal))
        let prevDay = try XCTUnwrap(AppFormatters.parseIsoDay("2026-11-30", calendar: cal))
        let dayStart = Int(cal.startOfDay(for: wakeDay).timeIntervalSince1970)
        let prevStart = Int(cal.startOfDay(for: prevDay).timeIntervalSince1970)

        // Golden #1: Hardware R-R over-count rejection (2.1x), intra-second duplicate collapse & dead-battery 1970 RTC quarantine
        var badClockCache: [String: WhoopBleDailySensorCache] = [:]
        var overCountRRs: [RRInterval] = []
        for s in 0..<120 {
            // Emit 3 bogus 900 ms beats every second (rrCoverage = 2.7x -> cross-second over-count!)
            overCountRRs.append(RRInterval(ts: dayStart + 3600 + s, rrMs: 900, srcChannel: .whoop4Historical))
            overCountRRs.append(RRInterval(ts: dayStart + 3600 + s, rrMs: 950, srcChannel: .whoop4Historical))
            overCountRRs.append(RRInterval(ts: dayStart + 3600 + s, rrMs: 1000, srcChannel: .whoop4Historical))
        }
        let badClockHr = [HRSample(ts: 100_000, bpm: 60), HRSample(ts: dayStart + 3600, bpm: 52)]
        DualSensorFusionEngine.ingestStreamsIntoCache(
            Streams(hr: badClockHr, rr: overCountRRs),
            family: .whoop4,
            cache: &badClockCache,
            isHistoricalOffload: true,
            calendar: cal
        )
        XCTAssertNil(badClockCache["1970-01-02"], "Dead-battery 1970 RTC samples must be quarantined")
        let overBin = try XCTUnwrap(badClockCache["2026-12-01"]?.binsByMinute[60])
        XCTAssertNil(overBin.rmssdMs, "Over-counted R-R stream (> 1.10x) must return nil instead of poisoning baseline")
        XCTAssertEqual(overBin.rrOverCountRejected, true)

        // Intra-second duplicate collapse (`|Δrr| <= 30 ms` at same ts) recovers clean RMSSD
        var dupSamples: [(ts: Int, rrMs: Int)] = []
        for i in 0..<120 {
            let rr = (i % 2 == 0) ? 1040 : 960
            dupSamples.append((ts: dayStart + i, rrMs: rr))
            if i % 3 == 0 { dupSamples.append((ts: dayStart + i, rrMs: rr + 8)) }
        }
        let collapsedAudit = WhoopPhysiologyEngine.cleanAndAuditRRTachogram(samples: dupSamples)
        XCTAssertEqual(collapsedAudit.verdict, .overCountCollapsed)
        XCTAssertGreaterThan(collapsedAudit.rmssdMs ?? 0, 60.0)

        // Golden #2: Lomb-Scargle Frequency-Domain HRV (HF & LF/HF) + Baevsky Stress Index (SI)
        var calmT: [Double] = []
        var calmRR: [Double] = []
        var stressedRR: [Double] = []
        var tCur = 0.0
        for i in 0..<280 {
            let rrCalm = 1050.0 + 55.0 * sin(2.0 * Double.pi * 0.25 * tCur)
            calmT.append(tCur)
            calmRR.append(rrCalm)
            tCur += rrCalm / 1000.0
            stressedRR.append(720.0 + (i % 2 == 0 ? 12.0 : -12.0))
        }
        let freqCalm = try XCTUnwrap(WhoopPhysiologyEngine.computeLombScargleHrv(timesSec: calmT, rrMs: calmRR))
        XCTAssertGreaterThan(freqCalm.hfMs2, 100.0)
        XCTAssertNotNil(freqCalm.lfHfRatio)
        XCTAssertLessThan(freqCalm.lfHfRatio ?? 9.0, 0.8, "Pure 0.25 Hz parasympathetic wave should have low LF/HF")
        let calmSi = try XCTUnwrap(WhoopPhysiologyEngine.computeBaevskyStressIndex(cleanRrMs: calmRR))
        let stressedSi = try XCTUnwrap(WhoopPhysiologyEngine.computeBaevskyStressIndex(cleanRrMs: stressedRR))
        XCTAssertGreaterThan(stressedSi, calmSi * 2.5, "Baevsky SI must separate high sympathetic tension from calm rest")

        // Golden #3: Winsorized EWMA hard-outlier gate + Recovery marginal drivers + Parasympathetic saturation
        var stableLnHrv = Array(repeating: log(70.0), count: 18)
        stableLnHrv.append(log(12.0)) // single acute fever outlier (> 5σ)
        let robustBase = WhoopPhysiologyEngine.computeRollingBaseline(
            priorValues: stableLnHrv,
            populationMean: log(65.0),
            populationSigma: 0.24,
            floorSigma: 0.14,
            windowDays: 30,
            useEwmaDecay: true,
            ewmaHalfLifeDays: 11.0
        )
        XCTAssertEqual(exp(robustBase.mean), 70.0, accuracy: 2.5, "Mature hard-outlier gate must reject acute 5σ fever night")

        let driversRes = WhoopPhysiologyEngine.computeRecoveryDrivers(
            hrvMs: 46.0, // low HRV (z < -1.5)
            rhrBpm: 46.0, // unusually low RHR (z > +1.5)
            respRpm: 14.5,
            spo2Pct: 98.0,
            wristTempDeltaC: 0.0,
            lnHrvBaseline: PersonalBaselineStats(mean: log(70.0), sigma: 0.15, count: 20),
            rhrBaseline: PersonalBaselineStats(mean: 52.0, sigma: 2.0, count: 20),
            respBaseline: PersonalBaselineStats(mean: 14.5, sigma: 0.6, count: 20),
            profile: profile,
            sleepPct: 84,
            method: .whoop
        )
        XCTAssertFalse(driversRes.drivers.isEmpty)
        XCTAssertTrue(driversRes.parasympatheticSaturationDetected, "Low HRV + unusually low RHR must trigger parasympathetic saturation flag")

        // Golden #4: Correlated Mahalanobis Early Illness Radar + Luteal Phase calibration
        var healthyTrail: [RealBiometricDaySummary] = []
        for i in 1...14 {
            healthyTrail.append(RealBiometricDaySummary(
                dateIso: String(format: "2026-11-%02d", i),
                restingHrBpm: 52.0 + Double(i % 2),
                hrvMs: 72.0 + Double((i % 3) * 2),
                respRateRpm: 14.5,
                wristTempAbsoluteC: 36.2
            ))
        }
        let viralOnsetDay = RealBiometricDaySummary(
            dateIso: "2026-11-15",
            restingHrBpm: 56.5,
            hrvMs: 52.0,
            respRateRpm: 16.0,
            wristTempAbsoluteC: 36.65
        )
        let viralRadar = WhoopPhysiologyEngine.computeProactiveImmunityRadar(
            todaySummary: viralOnsetDay,
            trailing60Summaries: healthyTrail + [viralOnsetDay],
            acwr: 1.0,
            journalToday: [:],
            moodToday: nil,
            noteToday: "",
            lutealPhaseActive: false
        )
        XCTAssertEqual(viralRadar.riskLevel, 2, "3+ moderate aligned viral shifts must trigger Mahalanobis early warning")

        let lutealNormalDay = RealBiometricDaySummary(
            dateIso: "2026-11-15",
            restingHrBpm: 54.0,
            hrvMs: 65.0,
            respRateRpm: 14.6,
            wristTempAbsoluteC: 36.50
        )
        let lutealRadar = WhoopPhysiologyEngine.computeProactiveImmunityRadar(
            todaySummary: lutealNormalDay,
            trailing60Summaries: healthyTrail + [lutealNormalDay],
            acwr: 1.0,
            journalToday: [:],
            moodToday: nil,
            noteToday: "",
            lutealPhaseActive: true
        )
        XCTAssertEqual(lutealRadar.riskLevel, 0, "Expected luteal shift must NOT raise false illness alarms")

        // Golden #5: Watch-off WHOOP 4.0 4-Stage Sleep Classifier (Deep/REM/Core) + Recovery Slope + Watch↔WHOOP Temp/RHR Calibration
        var stagedHrs: [HRSample] = []
        var stagedRrs: [RRInterval] = []
        var stagedGrav: [GravitySample] = []
        let slS = prevStart + 23 * 3600
        let slE = dayStart + 6 * 3600 + 30 * 60
        for bStart in stride(from: slS, to: slE, by: 300) {
            let elapsedMin = (bStart - slS) / 60
            let isEarlyDeep = (elapsedMin >= 20 && elapsedMin < 140)
            let isLateRem = (elapsedMin >= 290 && elapsedMin < 390)
            for s in 0..<25 {
                let bpm: Int
                if isEarlyDeep { bpm = 46 }
                else if isLateRem { bpm = (s % 2 == 0) ? 59 : 51 }
                else { bpm = 52 }
                stagedHrs.append(HRSample(ts: bStart + s * 5, bpm: bpm))
                stagedGrav.append(GravitySample(ts: bStart + s * 5, x: 0.01, y: 0.01, z: 0.999, dynAccel: 0.008))
                stagedGrav.append(GravitySample(ts: bStart + s * 5 + 1, x: 0.011, y: 0.01, z: 0.999, dynAccel: 0.008))
            }
            let alt = isEarlyDeep ? 48.0 : (isLateRem ? 18.0 : 30.0)
            for beat in 0..<80 {
                let rr = Int((1150.0 + (beat % 2 == 0 ? alt : -alt)).rounded())
                stagedRrs.append(RRInterval(ts: bStart + beat * 2, rrMs: rr, srcChannel: .whoop4Historical))
            }
        }
        var stagedCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(
            Streams(hr: stagedHrs, rr: stagedRrs, gravity: stagedGrav),
            family: .whoop4,
            cache: &stagedCache,
            isHistoricalOffload: true,
            calendar: cal
        )
        let whoop4StagedSleep = try XCTUnwrap(DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: "2026-12-01",
            cache: stagedCache,
            restingHrHint: 51.0,
            daytimeHrRef: 68.0,
            calendar: cal
        ))
        XCTAssertGreaterThan(whoop4StagedSleep.deepMinutes ?? 0, 0, "4-stage classifier should identify early SWS Deep blocks")
        XCTAssertGreaterThan(whoop4StagedSleep.remMinutes ?? 0, 0, "4-stage classifier should identify late variable-HR REM blocks")
        XCTAssertEqual((whoop4StagedSleep.deepMinutes ?? 0) + (whoop4StagedSleep.remMinutes ?? 0) + (whoop4StagedSleep.coreMinutes ?? 0), whoop4StagedSleep.asleepMinutes)
        XCTAssertNotNil(whoop4StagedSleep.recoverySlopeBpmPerHour)

        // Cross-device Watch ↔ WHOOP 4.0 Temp & RHR calibration (12 dual-wear nights)
        var calHistory: [String: RealBiometricDaySummary] = [:]
        var calCache: [String: WhoopBleDailySensorCache] = [:]
        for idx in 1...12 {
            let iso = String(format: "2026-11-%02d", idx)
            let dt = try XCTUnwrap(AppFormatters.parseIsoDay(iso, calendar: cal))
            let ds = Int64(cal.startOfDay(for: dt).timeIntervalSince1970)
            let raw = 1240 + idx * 4 // 1244..1288 -> delta 44 raw units
            let watchC = 33.0 + Double(raw - 1250) * 0.04 // true slope = 0.04 °C/raw
            var binsMap: [Int: WhoopBleFiveMinBin] = [:]
            for b in 0..<10 {
                let mod = 60 + b * 5
                binsMap[mod] = WhoopBleFiveMinBin(
                    minuteOfDay: mod, epochSec: ds + Int64(mod * 60),
                    avgHrBpm: 50.0, minHrBpm: 49.0, maxHrBpm: 51.0, hrSampleCount: 30,
                    skinTempRawMedian: raw
                )
            }
            calCache[iso] = WhoopBleDailySensorCache(dateIso: iso, deviceFamilyRaw: "whoop4", binsByMinute: binsMap, lastUpdatedEpoch: ds)
            calHistory[iso] = RealBiometricDaySummary(
                dateIso: iso,
                restingHrBpm: 51.5,
                wristTempAbsoluteC: watchC,
                sleepSession: SleepSessionDetail(startEpochSec: ds + 3600, endEpochSec: ds + 7200, sourceName: "Apple Watch"),
                watchBaselineRhrBpm: 51.5
            )
        }
        let tempCal = try XCTUnwrap(WhoopPhysiologyEngine.calibrateWhoop4TempAgainstWatch(history: calHistory, cache: calCache))
        XCTAssertEqual(tempCal.slopeCPerRaw, 0.04, accuracy: 0.005)
        let rhrCal = try XCTUnwrap(WhoopPhysiologyEngine.calibrateWhoopRhrBiasAgainstWatch(history: calHistory, cache: calCache))
        XCTAssertEqual(rhrCal.offsetBpm, 1.5, accuracy: 0.2)

        // Golden #6: Power TSS / Aerobic Decoupling + 1 Hz WHOOP HRR 60s/120s + Raw Pre-Log CTL & real body weight
        let runStart = Int64(dayStart + 8 * 3600)
        let runEnd = runStart + 60 * 60
        let decSplits: [WorkoutSplitItem] = [
            WorkoutSplitItem(index: 1, segmentKm: 1, cumulativeKm: 1, durationSec: 300, avgSpeedKmh: 12.0, avgHrBpm: 144),
            WorkoutSplitItem(index: 2, segmentKm: 1, cumulativeKm: 2, durationSec: 300, avgSpeedKmh: 12.0, avgHrBpm: 146),
            WorkoutSplitItem(index: 3, segmentKm: 1, cumulativeKm: 3, durationSec: 300, avgSpeedKmh: 12.0, avgHrBpm: 156),
            WorkoutSplitItem(index: 4, segmentKm: 1, cumulativeKm: 4, durationSec: 300, avgSpeedKmh: 12.0, avgHrBpm: 160)
        ]
        let powerRun = EffortEventItem(
            id: "run_power_hrr",
            title: "Carrera 10K",
            timeRange: "08:00 - 09:00",
            durationMin: 60,
            avgHrBpm: 152,
            strainScore: 14.0,
            strainPct: 68,
            categoryLabel: "Carrera",
            kcal: 680,
            distanceKm: 10.0,
            dateIso: "2026-12-01",
            startEpochSec: runStart,
            avgPowerW: 275.0,
            activeDurationSec: 3600,
            totalDurationSec: 3600,
            sourceName: "Apple Watch",
            hrZoneSeconds6: [0, 300, 1200, 1500, 600, 0],
            hrSamples: [
                TimedBiometricPoint(minuteOfDay: 480, value: 146, epochSec: runStart),
                TimedBiometricPoint(minuteOfDay: 510, value: 154, epochSec: runStart + 1800),
                TimedBiometricPoint(minuteOfDay: 539, value: 164, epochSec: runEnd - 60)
            ],
            splits: decSplits
        )
        var hrrHrs: [HRSample] = []
        for s in 0..<60 { hrrHrs.append(HRSample(ts: Int(runEnd) - 60 + s, bpm: 166)) }
        for s in 0..<60 { hrrHrs.append(HRSample(ts: Int(runEnd) + 60 + s, bpm: 132)) } // +60s -> drop 34 bpm
        for s in 0..<60 { hrrHrs.append(HRSample(ts: Int(runEnd) + 120 + s, bpm: 114)) } // +120s -> drop 52 bpm
        var hrrCache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(Streams(hr: hrrHrs), family: .whoop4, cache: &hrrCache, isHistoricalOffload: true, calendar: cal)
        let enrichedRun = DualSensorFusionEngine.enrichWorkoutWithWhoop(
            workout: powerRun,
            bins: hrrCache["2026-12-01"]?.sortedBins ?? [],
            rhrRef: 52.0,
            maxHr: 190.0,
            profile: profile
        )
        XCTAssertEqual(enrichedRun.hrRecovery1MinBpm ?? 0, 34.0, accuracy: 3.0)
        XCTAssertEqual(enrichedRun.hrRecovery2MinBpm ?? 0, 52.0, accuracy: 3.0)
        XCTAssertGreaterThan(enrichedRun.powerTss ?? 0, 40.0)
        XCTAssertGreaterThan(enrichedRun.aerobicDecouplingPct ?? 0, 4.0)

        // Golden #7: Empirical Adaptive TDEE (MacroFactor) + Benjamini-Hochberg FDR multiple-testing protection
        var weightHist: [String: RealBiometricDaySummary] = [:]
        var intakeMap: [String: Int] = [:]
        for back in stride(from: 20, through: 0, by: -1) {
            let dt = cal.date(byAdding: .day, value: -back, to: wakeDay)!
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            // Steady -0.5 kg/week fat loss (-0.0714 kg/day) while eating 2500 kcal/day -> true TDEE ~3050 kcal!
            let w = 78.0 - Double(20 - back) * 0.0714
            weightHist[iso] = RealBiometricDaySummary(dateIso: iso, bodyWeightKg: w)
            intakeMap[iso] = 2500
        }
        let empTdee = try XCTUnwrap(WhoopPhysiologyEngine.computeEmpiricalAdaptiveTdee(
            profile: profile,
            history: weightHist,
            intakeKcalByDate: intakeMap,
            anchorDate: wakeDay,
            healthKitMaintenanceKcal: 2600,
            calendar: cal
        ))
        XCTAssertGreaterThan(empTdee.empiricalTdeeKcal, 2800)
        XCTAssertGreaterThan(empTdee.blendedMaintenanceKcal, 2680)

        // Benjamini-Hochberg FDR: 19 random noise habits + 1 real habit (`p = 0.0005`) -> rejects `p = 0.04` false positive!
        var pInputs: [(id: String, pValue: Double)] = [("real_habit", 0.0005), ("false_pos_004", 0.04)]
        for i in 1...18 { pInputs.append(("noise_\(i)", 0.15 + Double(i) * 0.04)) }
        let qMap = WhoopPhysiologyEngine.applyBenjaminiHochbergFDR(pValues: pInputs)
        XCTAssertLessThan(qMap["real_habit"] ?? 1.0, 0.05)
        XCTAssertGreaterThan(qMap["false_pos_004"] ?? 0.0, 0.15, "FDR must suppress nominal p=0.04 false positives across 20 habits")

        // Golden #8: Store Coach precision grounding + 48h dual-sensor diagnostic JSON export
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_precision_golden_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        store.realHistory[store.selectedDateIso] = RealBiometricDaySummary(
            dateIso: store.selectedDateIso,
            restingHrBpm: 50.0,
            hrvMs: 74.0,
            asleepMinutes: 460,
            sleepPct: 88,
            recoveryPct: 84,
            dualSensorFusionLabel: "Fusión Dual · WHOOP 4.0 + Watch",
            confidenceTierRaw: ScoreConfidenceTier.high.rawValue,
            baevskySiMean: 92.0,
            overnightLfHfRatio: 0.72
        )
        store.whoopSensorCacheByDate = stagedCache
        store.dataRevision += 1
        let coachJson = store.buildBiometricContextJson().json
        XCTAssertTrue(coachJson.contains("precision_y_confianza"))
        XCTAssertTrue(coachJson.contains("confianza_datos"))
        XCTAssertTrue(coachJson.contains("lthr_estimado_ppm"))
        let diagJson = store.exportDualSensorDiagnosticsJson()
        XCTAssertTrue(diagJson.contains("dias_48h"))
        XCTAssertTrue(diagJson.contains("modo_fusion"))
    }

    @MainActor
    func testWatchBevelOverhaulFullSnapshotAndBidirectionalSync() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_watch_overhaul_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let todayIso = store.isoFormatter.string(from: todayStart)
        let dayEp = Int64(todayStart.timeIntervalSince1970)

        // 1. Madrugada honesty rule: short 40-min fragment must keep recovery/sleep/sleepDetail strictly nil
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso,
            restingHrBpm: 54.0,
            hrvMs: 62.0,
            asleepMinutes: 40,
            sleepPct: 80,
            strainPct: 12,
            recoveryPct: 75
        )
        store.dataRevision += 1
        let madrugadaSnap = store.buildWatchSnapshot()
        XCTAssertNil(madrugadaSnap.recoveryPct)
        XCTAssertNil(madrugadaSnap.sleepPct)
        XCTAssertNil(madrugadaSnap.sleepDetail)

        // 2. Full rich day matching all Watch sections (Effort + Bike GPS/Splits + Sleep 4-stage + Stress/Energy + 6 Vitals + Cardio Load + Nutrition)
        let sleepStart = dayEp - 30 * 60 // 23:30 prev night
        let sleepEnd = dayEp + 7 * 3600 + 30 * 60 // 07:30
        let sleepSess = SleepSessionDetail(
            startEpochSec: sleepStart,
            endEpochSec: sleepEnd,
            startTimeLabel: "23:30",
            endTimeLabel: "7:30",
            awakeSeconds: 18 * 60,
            remSeconds: 102 * 60,
            coreSeconds: 255 * 60,
            deepSeconds: 85 * 60,
            efficiencyPct: 92,
            hrDipPct: 11.4,
            continuityPct: 90,
            stages: [
                SleepStageBlock(id: "st_1", stage: .core, startEpochSec: sleepStart, endEpochSec: sleepStart + 3600),
                SleepStageBlock(id: "st_2", stage: .deep, startEpochSec: sleepStart + 3600, endEpochSec: sleepStart + 8700),
                SleepStageBlock(id: "st_3", stage: .rem, startEpochSec: sleepStart + 8700, endEpochSec: sleepStart + 14820),
                SleepStageBlock(id: "st_4", stage: .awake, startEpochSec: sleepStart + 14820, endEpochSec: sleepStart + 15900),
                SleepStageBlock(id: "st_5", stage: .core, startEpochSec: sleepStart + 15900, endEpochSec: sleepEnd)
            ]
        )
        let bikeStart = dayEp + 12 * 3600 + 30 * 60
        let bikeWorkout = EffortEventItem(
            id: "wk_bike_watch",
            title: "Bici",
            timeRange: "12:30 - 12:41",
            durationMin: 11,
            avgHrBpm: 109,
            strainScore: 7.4,
            strainPct: 14,
            categoryLabel: "Ciclismo",
            kcal: 94,
            distanceKm: 2.38,
            elevationM: 12.0,
            dateIso: todayIso,
            startEpochSec: bikeStart,
            rpe: 6,
            activeDurationSec: 665,
            totalDurationSec: 688,
            totalKcal: 111,
            sourceName: "Apple Watch",
            hrZoneSeconds6: [0, 320, 210, 135, 0, 0],
            hrSamples: [
                TimedBiometricPoint(minuteOfDay: 750, value: 98, epochSec: bikeStart),
                TimedBiometricPoint(minuteOfDay: 755, value: 114, epochSec: bikeStart + 300),
                TimedBiometricPoint(minuteOfDay: 761, value: 118, epochSec: bikeStart + 660)
            ],
            routePoints: [
                WorkoutRoutePoint(latitude: 43.2630, longitude: -2.9350, epochSec: bikeStart),
                WorkoutRoutePoint(latitude: 43.2680, longitude: -2.9290, epochSec: bikeStart + 300),
                WorkoutRoutePoint(latitude: 43.2720, longitude: -2.9220, epochSec: bikeStart + 660)
            ],
            locationName: "Bilbao, España",
            splits: [
                WorkoutSplitItem(index: 1, segmentKm: 1.0, cumulativeKm: 1.0, durationSec: 218, avgSpeedKmh: 16.5, avgHrBpm: 106),
                WorkoutSplitItem(index: 2, segmentKm: 1.0, cumulativeKm: 2.0, durationSec: 263, avgSpeedKmh: 13.7, avgHrBpm: 111),
                WorkoutSplitItem(index: 3, segmentKm: 0.4, cumulativeKm: 2.4, durationSec: 184, avgSpeedKmh: 15.1, avgHrBpm: 114)
            ]
        )

        var stress5m: [TimedBiometricPoint] = []
        var energy5m: [TimedBiometricPoint] = []
        for m in stride(from: 60, through: 1120, by: 20) {
            let ep = dayEp + Int64(m * 60)
            let sVal: Double = m < 450 ? 15.0 : (m >= 740 && m <= 780 ? 72.0 : 38.0)
            let eVal: Double = m < 450 ? min(50.0 + Double(m) * 0.08, 86.0) : max(86.0 - Double(m - 450) * 0.07, 29.0)
            stress5m.append(TimedBiometricPoint(minuteOfDay: m, value: sVal, epochSec: ep))
            energy5m.append(TimedBiometricPoint(minuteOfDay: m, value: eVal, epochSec: ep))
        }

        var richDay = RealBiometricDaySummary(
            dateIso: todayIso,
            liveHrBpm: 73,
            restingHrBpm: 63.0,
            hrvMs: 49.0,
            respRateRpm: 14.2,
            wristTempAbsoluteC: 36.1,
            spo2Percent: 98.0,
            asleepMinutes: 442,
            inBedMinutes: 500,
            deepMinutes: 85,
            remMinutes: 102,
            coreMinutes: 255,
            awakeMinutes: 18,
            sleepPct: 96,
            sleepSession: sleepSess,
            strain21: 11.2,
            strainPct: 51,
            recoveryPct: 24,
            stressScore: 43,
            energyBankPercent: 29,
            stepsCount: 6420,
            activeKcal: 390,
            hrZoneMinutes: [44, 6, 4, 2, 0],
            hrZone0Minutes: 12,
            stressSamples5m: stress5m,
            energySamples5m: energy5m,
            workouts: [bikeWorkout],
            detectedNapMinutes: 30,
            detectedNapSpans: [
                SleepStageBlock(id: "nap_1", stage: .core, startEpochSec: dayEp + 16 * 3600 + 25 * 60, endEpochSec: dayEp + 16 * 3600 + 55 * 60)
            ]
        )
        richDay.basalKcal = 1620
        store.realHistory[todayIso] = richDay
        // Below 30% kcal unlock threshold initially -> nutrition score locked (nil)
        store.mealsByDate[todayIso] = []
        store.dataRevision += 1

        let fullSnap = store.buildWatchSnapshot()
        XCTAssertEqual(fullSnap.strainPct, 51)
        XCTAssertEqual(fullSnap.recoveryPct, 24)
        XCTAssertEqual(fullSnap.sleepPct, 96)
        XCTAssertEqual(fullSnap.energyPct, 29)
        XCTAssertEqual(fullSnap.lastDaytimeHrBpm, 73)
        XCTAssertFalse((fullSnap.fullDateLabel ?? "").isEmpty)
        XCTAssertFalse((fullSnap.shortDateLabel ?? "").isEmpty)
        XCTAssertEqual(fullSnap.hrZoneMinutes6?.count, 6)
        XCTAssertEqual(fullSnap.activities?.count, 1)
        let firstAct = try XCTUnwrap(fullSnap.activities?.first)
        XCTAssertEqual(firstAct.title, "Bici")
        XCTAssertEqual(firstAct.rpe, 6)
        XCTAssertEqual(firstAct.routeCoords.count, 3)
        XCTAssertEqual(firstAct.splits.count, 3)

        let sleepDet = try XCTUnwrap(fullSnap.sleepDetail)
        XCTAssertEqual(sleepDet.stages.count, 5)
        XCTAssertEqual(sleepDet.ratings.count, 6)
        XCTAssertEqual(sleepDet.naps.count, 1)

        XCTAssertEqual(fullSnap.healthMetrics?.count, 6)
        XCTAssertEqual(fullSnap.cardioLoad?.states.count, 7)
        let nutLocked = try XCTUnwrap(fullSnap.nutrition)
        XCTAssertNil(nutLocked.score)
        XCTAssertEqual(nutLocked.weeklyKcal7d.count, 7)
        XCTAssertEqual(nutLocked.factors.count, 9)
        XCTAssertEqual(nutLocked.nutrientGoals.count, 5)
        XCTAssertFalse((fullSnap.journalHabits ?? []).isEmpty)

        // Add meals above unlock threshold -> score unlocks
        store.mealsByDate[todayIso] = [
            NutritionMealItem(id: "m1", title: "Salmón con quinoa y brócoli", timeLabel: "14:00", kcal: 850, proteinG: 52, carbsG: 68, fatG: 34, qualityScore: 88, fiberG: 9.0, emoji: "🐟")
        ]
        let unlockedSnap = store.buildWatchSnapshot()
        XCTAssertNotNil(unlockedSnap.nutrition?.score)
        XCTAssertEqual(unlockedSnap.nutrition?.meals.count, 1)

        // 3. Schema v2 + Compact JSON encoding (< 55 KB WatchConnectivity budget) + lossless round-trip
        XCTAssertEqual(unlockedSnap.schemaVersion, ImprovingWatchSnapshot.currentSchemaVersion)
        let compacted = unlockedSnap.compacted(maxBytes: 50_000)
        let encoded = try JSONEncoder().encode(compacted)
        XCTAssertLessThan(encoded.count, 50_000, "Compacted Watch snapshot must stay under WCSession sendMessage 65 KB limit")
        let decoded = try JSONDecoder().decode(ImprovingWatchSnapshot.self, from: encoded)
        XCTAssertTrue(decoded.visibleStateEquals(compacted))

        // 4. Backward compatibility: legacy v1 snapshot JSON without extended fields decodes cleanly with schemaVersion == 1
        let legacyJson = """
        {"dateIso":"2026-12-02","dateLabel":"Hoy","strainPct":40,"recoveryPct":70,"sleepPct":85,"energyPct":60,"stressScore":30,"sleepDurationText":"7h 30m","sleepNeedText":"8h 00m","caloriesToday":0,"caloriesGoal":2200,"waterGlassesToday":2,"waterGoalGlasses":8,"checkedHabitIds":[],"routines":[],"maxHrBpm":190,"restingHrForZones":55.0,"updatedAt":0}
        """.data(using: .utf8)!
        let legacyDecoded = try JSONDecoder().decode(ImprovingWatchSnapshot.self, from: legacyJson)
        XCTAssertEqual(legacyDecoded.strainPct, 40)
        XCTAssertEqual(legacyDecoded.schemaVersion, 1)
        XCTAssertNil(legacyDecoded.nutrition)
        XCTAssertNil(legacyDecoded.healthMetrics)

        // 5. Bidirectional `.updateWorkoutRpe`, signed water +/-, habit uncheck -> .unset, and `.logCardioWorkout`
        let bridge = WatchConnectivityBridge.shared
        bridge.resetForTests()
        let rpeEv = WatchInboundEvent(
            eventId: "watch_rpe_1",
            kind: .updateWorkoutRpe,
            dateIso: todayIso,
            workoutId: "wk_bike_watch",
            rpe: 8
        )
        let rpePayload = try XCTUnwrap(rpeEv.encodedUserInfo())
        let rpeDecoded = try XCTUnwrap(WatchInboundEvent.decode(from: rpePayload))
        XCTAssertTrue(bridge.handleInboundEvent(rpeDecoded, into: store))
        XCTAssertFalse(bridge.handleInboundEvent(rpeDecoded, into: store)) // Duplicate rejected
        XCTAssertEqual(store.realHistory[todayIso]?.workouts.first(where: { $0.id == "wk_bike_watch" })?.rpe, 8)

        let waterPlus = WatchInboundEvent(eventId: "w_plus_1", kind: .addWaterGlass, dateIso: todayIso, waterDelta: 2)
        let waterMinus = WatchInboundEvent(eventId: "w_minus_1", kind: .addWaterGlass, dateIso: todayIso, waterDelta: -1)
        XCTAssertTrue(bridge.handleInboundEvent(waterPlus, into: store))
        XCTAssertEqual(store.hydrationGlassesByDate[todayIso], 2)
        XCTAssertTrue(bridge.handleInboundEvent(waterMinus, into: store))
        XCTAssertEqual(store.hydrationGlassesByDate[todayIso], 1)

        let habitOn = WatchInboundEvent(eventId: "h_on_1", kind: .toggleHabit, dateIso: todayIso, habitId: "magnesium", habitEnabled: true)
        let habitOff = WatchInboundEvent(eventId: "h_off_1", kind: .toggleHabit, dateIso: todayIso, habitId: "magnesium", habitEnabled: false)
        XCTAssertTrue(bridge.handleInboundEvent(habitOn, into: store))
        XCTAssertEqual(store.journalCheckinsByDate[todayIso]?["magnesium"], .yes)
        XCTAssertTrue(bridge.handleInboundEvent(habitOff, into: store))
        XCTAssertEqual(store.journalCheckinsByDate[todayIso]?["magnesium"], .unset)

        let cardioEv = WatchInboundEvent(
            eventId: "watch_run_1",
            kind: .logCardioWorkout,
            dateIso: todayIso,
            workoutTitle: "Carrera",
            durationMin: 32,
            kcal: 340,
            rpe: 7,
            distanceKm: 5.2,
            avgHrBpm: 154
        )
        XCTAssertTrue(bridge.handleInboundEvent(cardioEv, into: store))
        XCTAssertFalse(bridge.handleInboundEvent(cardioEv, into: store)) // Duplicate rejected
        XCTAssertTrue(store.realHistory[todayIso]?.workouts.contains(where: { $0.title == "Carrera" && $0.rpe == 7 }) == true)

        // 6. Soft haptic profile ramp step
        let softStep = SmartWakeEngine.hapticRampStep(elapsedSeconds: 18.0, profile: .soft)
        XCTAssertEqual(softStep.tier, 0)
        XCTAssertEqual(softStep.intervalSeconds, 2.8, accuracy: 0.01)
        XCTAssertEqual(WatchSmartAlarmHapticProfile.soft.title, "Suave")

        // 7. Rich WidgetKit placeholder snapshot feeds all 21 Apple Watch complications cleanly
        let ph = ImprovingWatchSnapshot.placeholder
        XCTAssertEqual(ph.schemaVersion, ImprovingWatchSnapshot.currentSchemaVersion)
        XCTAssertFalse((ph.stressCurve24h ?? []).isEmpty)
        XCTAssertFalse((ph.energyCurve24h ?? []).isEmpty)
        XCTAssertFalse((ph.energyRechargeSpans ?? []).isEmpty)
        XCTAssertEqual(ph.nutrition?.weeklyKcal7d.count, 7)
        XCTAssertNotNil(ph.nutrition?.score)
    }
    #endif

    // MARK: - High-Precision AI Meal Scanner (Vision Models, Decomposition, Atwater, BD ES, Vision OCR & Auto-EAN)

    func testHighPrecisionMealScannerVisionGroundingAtwaterAndOfflineParser() async throws {
        // 1. Vision model ranking prioritizes full Flash/Pro ABOVE -lite variants (while general ranking stays intact)
        let visionRanked = GeminiCoachService.rankVisionModels([
            ("models/gemini-3.5-flash-lite", ["generateContent"]),
            ("models/gemini-3.1-flash-lite", ["generateContent"]),
            ("models/gemini-3-flash", ["generateContent"]),
            ("models/gemini-2.5-flash", ["generateContent"]),
            ("models/gemini-3.5-flash", ["generateContent"]),
            ("models/text-embedding-004", ["embedContent"])
        ])
        XCTAssertEqual(visionRanked.first, "gemini-3.5-flash")
        XCTAssertEqual(visionRanked.dropFirst().first, "gemini-3-flash")
        XCTAssertEqual(visionRanked.dropFirst(2).first, "gemini-2.5-flash")

        // 2. Atwater reconciliation detects and corrects incoherent LLM totals while preserving accurate ones
        let okAtw = SpanishNutritionDatabase.reconcileAtwater(kcal: 510, proteinG: 24, carbsG: 34, fatG: 31)
        XCTAssertFalse(okAtw.adjusted)
        XCTAssertEqual(okAtw.kcal, 510)

        let badJson = #"{"title":"Plato incoherente","kcal":210,"protein_g":40,"carbs_g":50,"fat_g":25,"quality_score":80}"#
        let fixedEst = try XCTUnwrap(GeminiCoachService.parseMealEstimateJson(badJson))
        XCTAssertTrue(fixedEst.atwaterAdjusted)
        XCTAssertEqual(fixedEst.kcal, 585)

        // 3. Decomposed JSON parsing with ingredients[], scale_reference, confidence & clarifications[]
        let decompJson = """
        {
          "title": "Pollo plancha con arroz y brócoli",
          "emoji": "🍗",
          "scale_reference": "Plato llano estándar ~25 cm",
          "confidence": "high",
          "kcal": 490,
          "protein_g": 54,
          "carbs_g": 45,
          "fat_g": 7,
          "quality_score": 92,
          "ingredients": [
            {"name": "Pechuga de pollo a la plancha", "grams": 160, "preparation": "plancha", "is_hidden_calorie": false, "kcal": 264, "protein_g": 49.6, "carbs_g": 0, "fat_g": 5.8},
            {"name": "Arroz blanco cocido", "grams": 150, "preparation": "cocido", "is_hidden_calorie": false, "kcal": 195, "protein_g": 4.1, "carbs_g": 42.3, "fat_g": 0.5},
            {"name": "Brócoli", "grams": 100, "preparation": "al vapor", "is_hidden_calorie": false, "kcal": 34, "protein_g": 2.8, "carbs_g": 6.6, "fat_g": 0.4}
          ],
          "clarifications": [
            {"question": "¿Lleva aceite de oliva?", "options": [{"label": "Sin aceite", "instruction": "Sin aceite"}, {"label": "1 cda", "instruction": "Añadir 10g AOVE"}]}
          ],
          "summary": "Plato alto en proteína magra y fibra."
        }
        """
        let decompEst = try XCTUnwrap(GeminiCoachService.parseMealEstimateJson(decompJson))
        XCTAssertEqual(decompEst.ingredients.count, 3)
        XCTAssertEqual(decompEst.confidence, .high)
        XCTAssertEqual(decompEst.scaleReference, "Plato llano estándar ~25 cm")
        XCTAssertEqual(decompEst.clarifications.count, 1)

        // Grounding against Spanish BEDCA table enriches real micronutrients (potassium, magnesium, fiber)
        let grounded = await SpanishNutritionDatabase.groundIngredients(decompEst.ingredients, allowNetwork: false)
        XCTAssertEqual(grounded.groundedCount, 3)
        XCTAssertEqual(grounded.items.first?.dbSource, "BD ES")
        let agg = SpanishNutritionDatabase.aggregateIngredients(
            grounded.items,
            baseTitle: decompEst.title,
            summary: decompEst.aiSummary,
            usedLiveAI: true,
            modelUsed: "gemini-3-flash",
            confidence: .high,
            groundedCount: grounded.groundedCount
        )
        XCTAssertGreaterThan(agg.potassiumMg, 650)
        XCTAssertGreaterThan(agg.fiberG, 3.0)

        // 4. Offline Spanish natural-language gram & household unit parser ("200g", "150g", "1 cucharada")
        let offlineGramEst = SpanishNutritionDatabase.estimateMealFromText(
            "200g pechuga de pollo, 150g arroz blanco cocido y 1 cucharada de aceite de oliva",
            hasPhoto: false
        )
        XCTAssertEqual(offlineGramEst.ingredients.count, 3)
        XCTAssertEqual(offlineGramEst.confidence, .high)
        XCTAssertGreaterThanOrEqual(offlineGramEst.proteinG, 62)
        XCTAssertGreaterThanOrEqual(offlineGramEst.kcal, 580)
        XCTAssertLessThanOrEqual(offlineGramEst.kcal, 650)

        // 5. Offline EU/Spanish Nutrition Label OCR detector & deterministic parser
        let ocrLabel = """
        BARRITA PROTEICA AVENA CACAO
        Información nutricional por 100 g
        Valor energético 1650 kJ / 394 kcal
        Grasas 12,5 g
        de las cuales saturadas 3,4 g
        Hidratos de carbono 48 g
        de los cuales azúcares 6,2 g
        Fibra alimentaria 5,4 g
        Proteínas 20 g
        Sal 0,8 g
        Peso neto / Porción 50 g
        """
        XCTAssertTrue(MealVisionPreprocessor.detectNutritionLabel(in: ocrLabel))
        let labelEst = try XCTUnwrap(MealVisionPreprocessor.parseNutritionLabelOffline(from: ocrLabel))
        XCTAssertEqual(labelEst.detectedMode, "label_ocr")
        XCTAssertEqual(labelEst.confidence, .high)
        XCTAssertEqual(labelEst.proteinG, 10)
        XCTAssertEqual(labelEst.carbsG, 24)
        XCTAssertTrue((189...205).contains(labelEst.kcal))
        XCTAssertEqual(labelEst.fiberG, 2.7, accuracy: 0.2)
        XCTAssertEqual(labelEst.sodiumMg, 160, accuracy: 5)

        // 6. Auto-barcode detected by Vision inside a meal photo hits OpenFoodFacts directly
        let mockSession = makeMockSession()
        let coachSvc = GeminiCoachService(session: mockSession)
        let ean = "8412345888777"
        P3MockURLProtocol.reset { req in
            let url = req.url ?? URL(string: "https://world.openfoodfacts.org")!
            let payload = """
            {"status":1,"product":{"code":"\(ean)","product_name_es":"Avena Suave","brands":"Hacendado","serving_quantity":60,"nutriscore_grade":"a","nova_group":1,"nutriments":{"energy-kcal_100g":370,"proteins_100g":13,"carbohydrates_100g":60,"fat_100g":7,"fiber_100g":10,"sugars_100g":1,"salt_100g":0.02}}}
            """
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(payload.utf8))
        }
        let visionWithBarcode = MealVisionPreprocessResult(detectedBarcodes: [ean])
        let autoEanEst = await coachSvc.analyzeMealWithAI(
            descriptionText: "",
            jpegImagesData: [Data([0xFF, 0xD8, 0xFF])],
            visionPreprocess: visionWithBarcode,
            apiKey: "",
            selectedModel: "auto"
        )
        XCTAssertEqual(autoEanEst.modelUsed, "OpenFoodFacts")
        XCTAssertEqual(autoEanEst.detectedMode, "barcode")
        XCTAssertEqual(autoEanEst.confidence, .high)
        XCTAssertEqual(autoEanEst.kcal, 222)
        XCTAssertEqual(autoEanEst.ingredients.count, 1)
    }

    // MARK: - Photo-Only Depth / Spatial box_2d / Dishware / 14d Implicit Context / Pro Consensus Engine

    func testPhotoOnlyDepthSpatialGeometryConsensusAndImplicitContext() async throws {
        // 1. Pro Vision model ranking puts Pro models ahead of Flash for Pro Consensus mode
        let proRanked = GeminiCoachService.rankProVisionModels([
            ("models/gemini-3.5-flash-lite", ["generateContent"]),
            ("models/gemini-3-flash", ["generateContent"]),
            ("models/gemini-2.5-pro", ["generateContent"]),
            ("models/gemini-3-pro", ["generateContent"])
        ])
        XCTAssertEqual(proRanked.first, "gemini-3-pro")
        XCTAssertEqual(proRanked.dropFirst().first, "gemini-2.5-pro")

        // 2. Optical mm-per-1000-unit scale math at 36 cm with 26mm iPhone main camera
        let mmPer1000 = MealDepthExtractor.computeOpticalMmPerUnit1000(distanceCm: 36.0, focalLength35mm: 26.0)
        // Full frame width ≈ (36/26) * 360mm ≈ 498.5mm -> 0.4985 mm per 1/1000 unit
        XCTAssertEqual(mmPer1000, 0.4985, accuracy: 0.01)

        // 3. Spatial box_2d area (cm²) + volume (cm³) + density physics anchor with LiDAR depth
        let depth = MealDepthMetrics(
            source: "LiDAR",
            hasTrueDepth: true,
            cameraToFoodDistanceCm: 35.0,
            cameraToTableDistanceCm: 38.0,
            estimatedFoodHeightCm: 2.8,
            plateDiameterCm: 25.0,
            estimatedVolumeMl: 390.0,
            mmPerUnit1000X: 0.48,
            mmPerUnit1000Y: 0.48,
            tiltAngleDeg: 6.0,
            focalLength35mm: 26.0
        )
        let boxesJson = """
        {
          "container_type": "plato_llano",
          "plate_box_2d": [180, 180, 700, 700],
          "items": [
            {"name": "Pechuga de pollo a la plancha", "preparation": "plancha", "is_hidden_calorie": false, "box_2d": [240, 220, 560, 460], "height_cm": 1.8, "density_g_cm3": 0.96},
            {"name": "Arroz blanco cocido", "preparation": "cocido", "is_hidden_calorie": false, "box_2d": [260, 460, 620, 660], "height_cm": 3.0, "density_g_cm3": 0.78}
          ]
        }
        """
        let spatial = try XCTUnwrap(MealSpatialGeometryEngine.parseAndMeasure(rawJson: boxesJson, depth: depth, dishware: nil))
        XCTAssertEqual(spatial.plateDiameterCm, 25.0, accuracy: 1.0)
        XCTAssertEqual(spatial.measuredItems.count, 2)
        XCTAssertGreaterThan(spatial.measuredItems[0].areaCm2, 60.0)
        XCTAssertGreaterThan(spatial.measuredItems[0].physicsGrams, 80.0)
        XCTAssertTrue(spatial.promptSummary.contains("GEOMETRÍA ESPACIAL"))

        // Personal dishware overrides plate diameter deterministically
        let dish = SavedDishwareProfile(id: "dw_1", label: "Bol azul desayuno", containerType: "bol", diameterCm: 15.0, volumeMl: 450, featurePrintData: Data())
        let spatialWithDish = try XCTUnwrap(MealSpatialGeometryEngine.parseAndMeasure(rawJson: boxesJson, depth: nil, dishware: dish))
        XCTAssertEqual(spatialWithDish.plateDiameterCm, 15.0, accuracy: 0.1)
        XCTAssertTrue(spatialWithDish.promptSummary.contains("Bol azul desayuno"))

        // 4. Dual-Pass Self-Consistency Consensus Reconciler (tight agreement -> .high; wide divergence -> .low)
        let chickenA = MealIngredientItem.fromAbsoluteTotals(name: "Pechuga de pollo a la plancha", grams: 170, dbSource: "BD ES", kcal: 280, proteinG: 52.7, carbsG: 0, fatG: 6.1)
        let riceA = MealIngredientItem.fromAbsoluteTotals(name: "Arroz blanco cocido", grams: 150, dbSource: "BD ES", kcal: 195, proteinG: 4.1, carbsG: 42.3, fatG: 0.5)
        let estA = SpanishNutritionDatabase.aggregateIngredients([chickenA, riceA], baseTitle: "Pollo con arroz", summary: "Base.", usedLiveAI: true, modelUsed: "gemini-2.5-pro", confidence: .medium, groundedCount: 2)

        let chickenB = MealIngredientItem.fromAbsoluteTotals(name: "Pechuga de pollo", grams: 150, dbSource: "BD ES", kcal: 248, proteinG: 46.5, carbsG: 0, fatG: 5.4)
        let riceB = MealIngredientItem.fromAbsoluteTotals(name: "Arroz blanco", grams: 140, dbSource: "BD ES", kcal: 182, proteinG: 3.8, carbsG: 39.5, fatG: 0.4)
        let estB = SpanishNutritionDatabase.aggregateIngredients([chickenB, riceB], baseTitle: "Pollo con arroz", summary: "Ref.", usedLiveAI: true, modelUsed: "gemini-2.5-pro", confidence: .medium, groundedCount: 2)

        let fusedTight = MealConsensusReconciler.fuse(volumetric: estA, portionRef: estB, hasDepthOrDishware: true)
        XCTAssertGreaterThanOrEqual(fusedTight.agreementPct, 88)
        XCTAssertEqual(fusedTight.estimate.confidence, .high)
        XCTAssertEqual(fusedTight.estimate.ingredients.count, 2)
        // Weighted median between 170g (0.58) and 150g (0.42) = 161.6 -> 162g
        XCTAssertEqual(fusedTight.estimate.ingredients[0].grams, 162, accuracy: 2.0)

        let hugeChicken = MealIngredientItem.fromAbsoluteTotals(name: "Pechuga de pollo", grams: 320, dbSource: "BD ES", kcal: 528, proteinG: 99, carbsG: 0, fatG: 11.5)
        let estDivergent = SpanishNutritionDatabase.aggregateIngredients([hugeChicken, riceB], baseTitle: "Pollo con arroz", summary: "Ref.", usedLiveAI: true, modelUsed: "gemini-2.5-pro", confidence: .medium, groundedCount: 2)
        let fusedWide = MealConsensusReconciler.fuse(volumetric: estA, portionRef: estDivergent, hasDepthOrDishware: false)
        XCTAssertLessThan(fusedWide.agreementPct, 75)
        XCTAssertEqual(fusedWide.estimate.confidence, .low)

        // 5. Implicit 14-day meal context builder captures recurring habits with zero user typing
        let isoFmt = DateFormatter()
        isoFmt.dateFormat = "yyyy-MM-dd"
        let todayIso = isoFmt.string(from: Date())
        let m1 = NutritionMealItem(id: "m1", title: "Yogur proteico 0% con avena", timeLabel: "08:30", kcal: 320, proteinG: 24, carbsG: 42, fatG: 5, qualityScore: 92)
        let m2 = NutritionMealItem(id: "m2", title: "Yogur proteico 0% con avena", timeLabel: "08:40", kcal: 320, proteinG: 24, carbsG: 42, fatG: 5, qualityScore: 92)
        let ctx = ImplicitMealContextBuilder.buildContext(mealsByDate: [todayIso: [m1, m2]])
        XCTAssertTrue(ctx.contains("Yogur proteico 0% con avena"))
        XCTAssertTrue(ctx.contains("0%"))
        XCTAssertTrue(ctx.contains("España"))
    }

    // MARK: - 4-Mode Coach AI Engine (Gemini / Hybrid / Apple Intelligence / Sin IA) & Zero-AI Isolation

    @MainActor
    func testCoachAIEngineFourModesAndSinIAIsolation() async throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_ai_engine_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storeUrl = tmpDir.appendingPathComponent("store.json")

        let store = ImprovingStore(persistenceURL: storeUrl)
        store.cloudAIEnabled = true

        // 1. Default engine is Gemini with AI enabled & cloud allowed
        XCTAssertEqual(store.coachAIEngine, .gemini)
        XCTAssertTrue(store.isAIEnabled)
        XCTAssertTrue(store.effectiveCloudAIAllowed)
        XCTAssertFalse(CoachAIEngine.gemini.usesAppleIntelligence)

        // 2. Hybrid enables both Apple Intelligence and cloud Gemini fallback
        store.setCoachAIEngine(.hybrid)
        XCTAssertTrue(store.isAIEnabled)
        XCTAssertTrue(store.effectiveCloudAIAllowed)
        XCTAssertTrue(store.coachAIEngine.usesAppleIntelligence)
        XCTAssertTrue(store.coachAIEngine.allowsCloudGemini)

        // 3. Apple Intelligence is strictly on-device (NEVER allows cloud Gemini even when cloudAIEnabled == true)
        store.setCoachAIEngine(.appleIntelligence)
        XCTAssertTrue(store.isAIEnabled)
        XCTAssertFalse(store.effectiveCloudAIAllowed)
        XCTAssertTrue(store.coachAIEngine.usesAppleIntelligence)
        XCTAssertFalse(store.coachAIEngine.allowsCloudGemini)

        // 4. Sin IA (.disabled) clears caches and blocks every AI entrypoint completely
        let dummyCard = SectionCoachingCard(
            section: .hoy,
            emoji: "⚡",
            headline: "Test",
            body: "Body",
            slotKey: store.coachingSlotKey(for: .hoy),
            generatedAtLabel: "10:00",
            nextUpdateLabel: "12:00",
            isLiveAI: true
        )
        store.sectionCoachingCache[dummyCard.slotKey] = dummyCard
        store.weeklyAiInsightsCache["2026-W10"] = WeeklyAiReviewInsight(
            weekKey: "2026-W10",
            headline: "Semana sólida",
            takeaways: ["Uno"],
            generatedAtLabel: "10:00",
            modelUsed: "gemini",
            isLiveAI: true
        )

        store.setCoachAIEngine(.disabled)
        XCTAssertFalse(store.isAIEnabled)
        XCTAssertFalse(store.effectiveCloudAIAllowed)
        XCTAssertTrue(store.sectionCoachingCache.isEmpty)
        XCTAssertTrue(store.weeklyAiInsightsCache.isEmpty)
        XCTAssertNil(store.coachingCard(for: .hoy))

        let msgCountBefore = store.coachMessages.count
        store.sendCoachPrompt("¿Cómo estoy hoy?")
        XCTAssertEqual(store.coachMessages.count, msgCountBefore)
        XCTAssertFalse(store.isCoachThinking)

        store.refreshCoachingIfNeeded(for: .hoy, force: true)
        XCTAssertFalse(store.isLoadingCoaching(for: .hoy))

        let report = store.computeWeeklyReview()
        store.generateWeeklyReviewAI(report: report, force: true)
        XCTAssertFalse(store.isGeneratingWeeklyReviewAI)

        let metricInsight = await store.fetchMetricFloatingInsight(
            metricId: "hrv",
            metricTitle: "VFC",
            currentValueText: "72 ms",
            normalRangeText: "60–85 ms",
            recoveryPct: 80,
            strainPct: 40,
            hrvMs: 72,
            restingHrBpm: 50,
            sleepDurationText: "7h 45m",
            energyPct: 85,
            stressScore: 22,
            hasData: true
        )
        XCTAssertNil(metricInsight)

        // 5. Persisted across store restarts
        let reloaded = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloaded.coachAIEngine, .disabled)
        XCTAssertFalse(reloaded.isAIEnabled)

        reloaded.setCoachAIEngine(.appleIntelligence)
        let reloadedApple = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloadedApple.coachAIEngine, .appleIntelligence)
        XCTAssertFalse(reloadedApple.effectiveCloudAIAllowed)

        // 6. Apple Intelligence 4K-token context budget compaction stays strictly bounded
        let hugePayload = """
        {
          "hoy": {
            "recuperacion_pct": 84,
            "esfuerzo_pct": 48,
            "sueno_pct": 91,
            "sueno_min": 465,
            "vfc_ms": 78.4,
            "fcr_ppm": 49.2,
            "energia_pct": 88,
            "estres_score": 21,
            "pasos": 9420
          },
          "habitos_hoy": ["Creatina", "Magnesio", "Sol mañana"],
          "padding": "\(String(repeating: "x", count: 9000))"
        }
        """
        let compact = AppleIntelligenceCoachService.buildCompactBiometricSummary(
            from: hugePayload,
            userName: "Aitor",
            memoryNotes: ["Preparando 10K", "Evita lactosa"],
            maxChars: 1900
        )
        XCTAssertLessThanOrEqual(compact.count, 1900)
        XCTAssertTrue(compact.contains("Aitor"))
        XCTAssertTrue(compact.contains("Rec 84%"))
        XCTAssertTrue(compact.contains("VFC 78.4 ms"))
        XCTAssertTrue(compact.contains("Preparando 10K"))

        let manyMsgs = (0..<12).map { i in
            CoachChatMessage(
                id: "m_\(i)",
                isUser: i % 2 == 0,
                text: String(repeating: "mensaje \(i) ", count: 40),
                timestampLabel: "10:0\(i % 10)",
                isSuggestionChip: false
            )
        }
        let hist = AppleIntelligenceCoachService.buildCompactHistoryTranscript(from: manyMsgs, maxTurns: 4, maxCharsPerTurn: 180)
        XCTAssertLessThanOrEqual(hist.count, 900)
        XCTAssertTrue(hist.contains("mensaje 11"))
        XCTAssertFalse(hist.contains("mensaje 0"))
    }

    // MARK: - Persistent WHOOP BLE Telemetry Isolation, Off-Main Coalesced Fusion & Memoization

    private final class AtomicObservationFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var count: Int = 0
        func increment() {
            lock.lock()
            count += 1
            lock.unlock()
        }
        var value: Int {
            lock.lock()
            defer { lock.unlock() }
            return count
        }
    }

    @MainActor
    func testWhoopBleTelemetryIsolationPersistentCacheAndMemoization() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("improving_ble_perf_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storeUrl = tmpDir.appendingPathComponent("store.json")

        let store = ImprovingStore(persistenceURL: storeUrl)
        store.hasImportedOrPairedRealData = true

        // 1. Native @Observable domain isolation: high-frequency BLE telemetry, WHOOP cache, meals & coach mutations
        // MUST trigger ZERO Observation invalidations on Biología / Hoy biometric readers!
        let bioObserverCount = AtomicObservationFlag()
        let telemetryObserverCount = AtomicObservationFlag()

        withObservationTracking {
            _ = store.recoveryPercent
            _ = store.biologicalAgeSnapshot()
        } onChange: {
            bioObserverCount.increment()
        }
        withObservationTracking {
            _ = store.liveBleTelemetry.liveHrBpm
            _ = store.liveBleTelemetry.packetsReceived
        } onChange: {
            telemetryObserverCount.increment()
        }

        let nowSec = Int(Date().timeIntervalSince1970)
        let todayIso = store.isoFormatter.string(from: Date())
        for bpm in [62, 64, 63, 66, 65] {
            store.whoopLiveHrBpm = bpm
            store.whoopPacketsReceived += 1
        }
        store.whoopBacklogPagesBehind = 4
        store.whoopClockDriftSeconds = -12
        store.appendBleLog("Test live BLE log")

        let liveStream = Streams(
            hr: [HRSample(ts: nowSec, bpm: 65)],
            rr: [RRInterval(ts: nowSec, rrMs: 920, srcChannel: .whoop4Standard)]
        )
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(
            liveStream,
            family: .whoop4,
            cache: &store.whoopSensorCacheByDate,
            isHistoricalOffload: false
        )

        // Cross-tab mutations (meals & Coach chat) must ALSO leave Biología's Observation subscription untouched!
        store.addQuickMeal(title: "Yogur griego", kcal: 180, protein: 18, carbs: 10, fat: 6)
        store.coachMessages.append(
            CoachChatMessage(
                id: "c_iso",
                isUser: true,
                text: "Test aislamiento",
                timestampLabel: "10:00",
                isSuggestionChip: false
            )
        )

        XCTAssertEqual(bioObserverCount.value, 0, "BLE telemetry, WHOOP cache, meals & coach updates must NEVER invalidate Biología/biometric @Observable readers!")
        XCTAssertGreaterThan(telemetryObserverCount.value, 0)
        XCTAssertEqual(store.liveBleTelemetry.liveHrBpm, 65)
        XCTAssertEqual(store.liveBleTelemetry.cachedDaysCount, 1)
        XCTAssertEqual(store.liveBleTelemetry.backlogPagesBehind, 4)
        XCTAssertEqual(store.liveBleTelemetry.clockDriftSeconds, -12)

        // Verify cache-hit domain tracking STILL notifies Biología when realHistory genuinely changes!
        let cachedBioHitFlag = AtomicObservationFlag()
        withObservationTracking {
            _ = store.biologicalAgeSnapshot()
        } onChange: {
            cachedBioHitFlag.increment()
        }
        store.realHistory[todayIso] = RealBiometricDaySummary(dateIso: todayIso, restingHrBpm: 51, hrvMs: 74, stepsCount: 6500)
        XCTAssertGreaterThan(cachedBioHitFlag.value, 0, "Cached domain metrics must still notify @Observable views when their own domain updates!")

        // 2. Historical chunk ingestion queues coalesced fusion & persists whoopcache incrementally into SQLite WAL without blocking
        let chunkStreams = Streams(
            hr: (0..<12).map { HRSample(ts: nowSec - $0 * 60, bpm: 58 + ($0 % 5)) },
            rr: (0..<12).map { RRInterval(ts: nowSec - $0 * 60, rrMs: 960 + ($0 % 4) * 18, srcChannel: .whoop4Historical) }
        )
        store.ingestWhoopHistoricalChunk(streams: chunkStreams, endData: [1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertTrue(store.pendingWhoopFusionDates.contains(todayIso))

        store.handleAppEnteredBackground(flushDisk: true)
        XCTAssertTrue(store.pendingWhoopFusionDates.isEmpty)
        XCTAssertNotNil(store.realHistory[todayIso])

        let reloaded = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloaded.whoopSensorCacheByDate.count, 1)
        XCTAssertEqual(reloaded.liveBleTelemetry.cachedDaysCount, 1)

        // 3. Heavy physiological snapshots are memoized in O(1) via ensureDerivedCacheFresh() and invalidate cleanly on dataRevision change
        _ = store.healthMonitorAlert(for: todayIso)
        _ = store.overtrainingAssessment
        _ = store.morningBriefingSnapshot
        _ = store.proactiveImmunityRadarSnapshot
        _ = store.todayConfidenceEvaluation
        _ = store.dynamicLthrEstimate
        _ = store.personalSensitivityTwinSnapshot
        _ = store.todayRecoveryDriversBreakdown
        _ = store.runningBiomechanicsSnapshot

        XCTAssertNotNil(store.cachedHealthMonitorAlerts[todayIso])
        XCTAssertNotNil(store.cachedOvertrainingAssessment)
        XCTAssertNotNil(store.cachedMorningBriefing)
        XCTAssertNotNil(store.cachedProactiveImmunityRadar)
        XCTAssertNotNil(store.cachedTodayConfidence)
        XCTAssertNotNil(store.cachedDynamicLthr)
        XCTAssertNotNil(store.cachedPersonalSensitivityTwin)
        XCTAssertNotNil(store.cachedRecoveryDrivers)
        XCTAssertNotNil(store.cachedRunningBiomechanics)

        store.dataRevision += 1
        store.ensureDerivedCacheFresh()
        XCTAssertTrue(store.cachedHealthMonitorAlerts.isEmpty)
        XCTAssertNil(store.cachedMorningBriefing)
        XCTAssertNil(store.cachedOvertrainingAssessment)
        XCTAssertNil(store.cachedDynamicLthr)
    }

    @MainActor
    func testSQLiteLegacyV3MigrationAndEncryptedICloudVaultMerge() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_sqlite_icloud_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        // 1. Seed a legacy v3 partitioned JSON store WITHOUT any SQLite database yet
        let legacyUrl = tmpDir.appendingPathComponent("legacy_v3.json")
        let seedStore = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("builder.json"))
        seedStore.hasImportedOrPairedRealData = true
        seedStore.coachAIEngine = .appleIntelligence
        seedStore.realHistory["2026-11-28"] = RealBiometricDaySummary(
            dateIso: "2026-11-28",
            restingHrBpm: 49,
            hrvMs: 82,
            stepsCount: 9100
        )
        seedStore.mealsByDate["2026-11-28"] = [
            NutritionMealItem(id: "m_v3", title: "Bowl salmón", timeLabel: "14:00", kcal: 640, proteinG: 44, carbsG: 56, fatG: 22, qualityScore: 89)
        ]
        seedStore.journalCheckinsByDate["2026-11-28"] = ["magnesium": .yes]
        seedStore.journalMoodByDate["2026-11-28"] = 5
        seedStore.geminiApiKey = "AIzaSecretKeyShouldNotLeakToCloud"
        let legacySnap = seedStore.buildPersistedSnapshot()
        ImprovingStore.writeProtectedSnapshot(legacySnap, to: legacyUrl)

        let migratedDbUrl = ImprovingSQLiteStore.sqliteURL(for: legacyUrl)
        XCTAssertFalse(FileManager.default.fileExists(atPath: migratedDbUrl.path))

        // First load MUST auto-migrate v3 JSON -> native SQLite3 WAL with zero data loss!
        let migratedStore = ImprovingStore(persistenceURL: legacyUrl)
        XCTAssertTrue(FileManager.default.fileExists(atPath: migratedDbUrl.path))
        XCTAssertEqual(migratedStore.realHistory["2026-11-28"]?.hrvMs, 82)
        XCTAssertEqual(migratedStore.mealsByDate["2026-11-28"]?.first?.title, "Bowl salmón")
        XCTAssertEqual(migratedStore.journalCheckinsByDate["2026-11-28"]?["magnesium"], .yes)
        XCTAssertEqual(migratedStore.journalMoodByDate["2026-11-28"], 5)
        XCTAssertEqual(migratedStore.coachAIEngine, .appleIntelligence)
        XCTAssertNotNil(migratedStore.sqliteStore.getSyncMetadata(key: "migrated_from_v3_json"))

        // Remove legacy JSON files completely and reload: 100% of state must come cleanly from SQLite WAL!
        try? FileManager.default.removeItem(at: legacyUrl)
        try? FileManager.default.removeItem(at: ImprovingStore.companionURL(for: legacyUrl, suffix: "biometrics"))
        try? FileManager.default.removeItem(at: ImprovingStore.companionURL(for: legacyUrl, suffix: "coach"))
        try? FileManager.default.removeItem(at: ImprovingStore.companionURL(for: legacyUrl, suffix: "whoopcache"))
        let sqliteOnlyReload = ImprovingStore(persistenceURL: legacyUrl)
        XCTAssertEqual(sqliteOnlyReload.realHistory["2026-11-28"]?.stepsCount, 9100)
        XCTAssertEqual(sqliteOnlyReload.mealsByDate["2026-11-28"]?.count, 1)
        XCTAssertEqual(sqliteOnlyReload.journalMoodByDate["2026-11-28"], 5)

        // 2. AES-256-GCM + LZFSE cloud vault encryption, API-key sanitization & tamper rejection
        let key = SymmetricKey(size: .bits256)
        let encrypted = try ImprovingCloudBackupService.encryptSnapshot(legacySnap, using: key)
        let decrypted = try ImprovingCloudBackupService.decryptSnapshot(from: encrypted, using: key)
        XCTAssertEqual(decrypted.realHistory["2026-11-28"]?.hrvMs, 82)
        XCTAssertEqual(decrypted.mealsByDate["2026-11-28"]?.first?.id, "m_v3")
        XCTAssertEqual(decrypted.geminiApiKey, "", "Encrypted iCloud vault must NEVER contain plaintext Gemini API keys!")

        var tampered = encrypted
        tampered[tampered.count - 1] ^= 0xFF
        XCTAssertThrowsError(try ImprovingCloudBackupService.decryptSnapshot(from: tampered, using: key))
        XCTAssertThrowsError(try ImprovingCloudBackupService.decryptSnapshot(from: encrypted, using: SymmetricKey(size: .bits256)))

        // 3. Conflict-free multi-device merge preserves ALL local & remote days, workouts, meals & habits!
        var localSnap = legacySnap
        localSnap.realHistory["2026-11-29"] = RealBiometricDaySummary(dateIso: "2026-11-29", stepsCount: 5100)
        localSnap.mealsByDate["2026-11-29"] = [
            NutritionMealItem(id: "m_local", title: "Tortilla", timeLabel: "09:00", kcal: 380, proteinG: 28, carbsG: 12, fatG: 22, qualityScore: 84)
        ]

        var remoteSnap = legacySnap
        remoteSnap.realHistory["2026-11-29"] = RealBiometricDaySummary(
            dateIso: "2026-11-29",
            restingHrBpm: 50,
            hrvMs: 77,
            asleepMinutes: 460,
            sleepPct: 86,
            recoveryPct: 81,
            stepsCount: 8400
        )
        remoteSnap.realHistory["2026-11-30"] = RealBiometricDaySummary(dateIso: "2026-11-30", hrvMs: 79, stepsCount: 10200)
        remoteSnap.mealsByDate["2026-11-29"] = [
            NutritionMealItem(id: "m_remote", title: "Pollo y arroz", timeLabel: "14:30", kcal: 590, proteinG: 48, carbsG: 62, fatG: 14, qualityScore: 88)
        ]
        remoteSnap.journalCheckins["2026-11-30"] = ["creatine": .yes]

        let merged = ImprovingCloudBackupService.mergeSnapshots(local: localSnap, remote: remoteSnap)
        XCTAssertEqual(merged.realHistory.count, 3)
        XCTAssertEqual(merged.realHistory["2026-11-29"]?.stepsCount, 8400)
        XCTAssertEqual(merged.realHistory["2026-11-29"]?.hrvMs, 77)
        XCTAssertEqual(merged.realHistory["2026-11-30"]?.stepsCount, 10200)
        XCTAssertEqual(Set((merged.mealsByDate["2026-11-29"] ?? []).map(\.id)), Set(["m_local", "m_remote"]))
        XCTAssertEqual(merged.journalCheckins["2026-11-28"]?["magnesium"], .yes)
        XCTAssertEqual(merged.journalCheckins["2026-11-30"]?["creatine"], .yes)
    }

    @MainActor
    func testWhoopChargingEventsAndIsolatedLiveTelemetry() throws {
        // 1. Instant WHOOP charging & battery pack event classification
        XCTAssertEqual(WhoopBLEReader.interpretChargingTransition(eventKind: "CHARGING_ON(7)"), true)
        XCTAssertEqual(WhoopBLEReader.interpretChargingTransition(eventKind: "BATTERY_PACK_CONNECTED(21)"), true)
        XCTAssertEqual(WhoopBLEReader.interpretChargingTransition(eventKind: "CHARGING_OFF(8)"), false)
        XCTAssertEqual(WhoopBLEReader.interpretChargingTransition(eventKind: "BATTERY_PACK_REMOVED(22)"), false)
        XCTAssertEqual(WhoopBLEReader.interpretChargingTransition(eventKind: "BATTERY_LEVEL(3)", batteryCharging: true), true)
        XCTAssertEqual(WhoopBLEReader.interpretChargingTransition(eventKind: "BATTERY_LEVEL(3)", batteryCharging: false), false)
        XCTAssertNil(WhoopBLEReader.interpretChargingTransition(eventKind: "WRIST_ON(9)"))

        // 2. Charging & live HR transitions live strictly inside `LiveBleTelemetryState` (ZERO HoyScreen redraws!)
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_whoop_charge_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))

        let hoyObserver = AtomicObservationFlag()
        let pillObserver = AtomicObservationFlag()

        withObservationTracking {
            _ = store.recoveryPercent
            _ = store.dayOffset
        } onChange: {
            hoyObserver.increment()
        }
        withObservationTracking {
            _ = store.liveBleTelemetry.isCharging
            _ = store.liveBleTelemetry.liveHrBpm
            _ = store.liveBleTelemetry.batteryPercent
        } onChange: {
            pillObserver.increment()
        }

        store.whoopIsCharging = true
        store.whoopBatteryPackPct = 92
        store.liveBleTelemetry.batteryPercent = 76
        store.whoopLiveHrBpm = 61

        XCTAssertEqual(hoyObserver.value, 0, "WHOOP live HR and charging updates must NEVER redraw HoyScreen!")
        XCTAssertGreaterThanOrEqual(pillObserver.value, 1)
        XCTAssertTrue(store.whoopIsCharging)
        XCTAssertEqual(store.whoopBatteryPackPct, 92)
        XCTAssertEqual(store.liveBleTelemetry.liveHrBpm, 61)
    }

    @MainActor
    func testNormalizedNutrientBucketsAndSingleNapDebtCredit() throws {
        // 1. Fiber & minerals map cleanly to their own buckets instead of collapsing into "calcio"
        XCTAssertEqual(ImprovingStore.normalizedNutrientBucketKey("Fibra"), "fibra")
        XCTAssertEqual(ImprovingStore.normalizedNutrientBucketKey("Magnesio"), "magnesio")
        XCTAssertEqual(ImprovingStore.normalizedNutrientBucketKey("Vitamina D"), "vitamina_d")
        XCTAssertEqual(ImprovingStore.normalizedNutrientBucketKey("Potasio"), "potasio")
        XCTAssertNotEqual(ImprovingStore.normalizedNutrientBucketKey("Fibra"), "calcio")

        // 2. .optimal lab biomarkers do NOT count as out-of-range in Bio Age summary
        let lab = LabReportRecord(
            id: "lab_opt",
            dateIso: "2026-12-10",
            title: "Panel óptimo",
            sourceLabel: "PDF",
            summary: "",
            biomarkers: [
                LabBiomarkerItem(id: "b1", name: "Glucosa", value: 82, unit: "mg/dL", refMin: 70, refMax: 100, optimalMin: 72, optimalMax: 90, status: .optimal, category: "Metabolismo"),
                LabBiomarkerItem(id: "b2", name: "Ferritina", value: 110, unit: "ng/mL", refMin: 30, refMax: 300, optimalMin: 50, optimalMax: 150, status: .normal, category: "Minerales")
            ]
        )
        let insights = WhoopPhysiologyEngine.computeUnifiedCausalInsights(
            history: [:],
            mealsByDate: [:],
            strengthLogs: [],
            labReports: [lab],
            profile: UserPhysiologyProfile()
        )
        let bloodInsights = insights.filter { $0.id.hasPrefix("cross_blood_") }
        XCTAssertTrue(bloodInsights.isEmpty, ".optimal and .normal biomarkers must not emit out-of-range blood alerts")

        let highLab = LabReportRecord(
            id: "lab_high",
            dateIso: "2026-12-10",
            title: "Panel alterado",
            sourceLabel: "PDF",
            summary: "",
            biomarkers: [
                LabBiomarkerItem(id: "b3", name: "Glucosa", value: 118, unit: "mg/dL", refMin: 70, refMax: 100, optimalMin: 72, optimalMax: 90, status: .high, category: "Metabolismo")
            ]
        )
        let highInsights = WhoopPhysiologyEngine.computeUnifiedCausalInsights(
            history: [:],
            mealsByDate: [:],
            strengthLogs: [],
            labReports: [highLab],
            profile: UserPhysiologyProfile()
        )
        XCTAssertTrue(highInsights.contains(where: { $0.id.hasPrefix("cross_blood_") }))
    }

    @MainActor
    func testWhoopStandaloneWorkoutRejectsPhantomArtefactsAndRespectsOptInToggle() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let profile = UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 74, heightCm: 178) // maxHr = 188
        let rhr = 52.0
        let maxHr = 188.0
        let day = try XCTUnwrap(AppFormatters.parseIsoDay("2026-12-16", calendar: cal))
        let dayStart = Int64(cal.startOfDay(for: day).timeIntervalSince1970)

        func makeBin(
            minuteOfDay: Int,
            avgHr: Double,
            maxHrBpm: Double? = nil,
            sampleCount: Int = 300,
            hist: [Int: Int]? = nil,
            motionDeltaG: Double? = 0.22,
            dynAccelG: Double? = 0.20,
            offWristSec: Int? = 0,
            sigQual: Int? = 92
        ) -> WhoopBleFiveMinBin {
            let bucket = (Int(avgHr) / 5) * 5
            return WhoopBleFiveMinBin(
                minuteOfDay: minuteOfDay,
                epochSec: dayStart + Int64(minuteOfDay * 60),
                avgHrBpm: avgHr,
                minHrBpm: max(avgHr - 6, 40),
                maxHrBpm: maxHrBpm ?? (avgHr + 6),
                hrSampleCount: sampleCount,
                motionDeltaG: motionDeltaG,
                isHistoricalAuthoritative: true,
                hrBpm5HistogramSec: hist ?? [bucket: min(sampleCount, 300)],
                dynAccelG: dynAccelG,
                offWristSec: offWristSec,
                meanSignalQuality: sigQual
            )
        }

        // 1. Off-wrist strap noise rejected
        let offWristBins = [600, 605, 610].map { makeBin(minuteOfDay: $0, avgHr: 152, offWristSec: 120) }
        XCTAssertTrue(DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: offWristBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, calendar: cal
        ).isEmpty)

        // 2. Poor optical signal quality rejected
        let lowSigBins = [600, 605, 610].map { makeBin(minuteOfDay: $0, avgHr: 152, sigQual: 35) }
        XCTAssertTrue(DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: lowSigBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, calendar: cal
        ).isEmpty)

        // 3. Sparse live BLE ticks (< 12 samples) rejected
        let sparseBins = [600, 605, 610].map { makeBin(minuteOfDay: $0, avgHr: 152, sampleCount: 5) }
        XCTAssertTrue(DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: sparseBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, calendar: cal
        ).isEmpty)

        // 4. Single-second maxHr glitch on calm 108 bpm bins rejected
        let glitchBins = [600, 605, 610].map {
            makeBin(minuteOfDay: $0, avgHr: 108, maxHrBpm: 178, hist: [105: 298, 175: 2])
        }
        XCTAssertTrue(DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: glitchBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, calendar: cal
        ).isEmpty)

        // 5. Non-consecutive bins separated by 5-minute resting gaps rejected
        let gappedBins = [600, 610, 620].map { makeBin(minuteOfDay: $0, avgHr: 150) }
        XCTAssertTrue(DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: gappedBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, calendar: cal
        ).isEmpty)

        // 6. Sedentary motionless elevated HR (desk stress / caffeine / hot shower) rejected
        let sedentaryBins = [600, 605, 610].map {
            makeBin(minuteOfDay: $0, avgHr: 136, motionDeltaG: 0.03, dynAccelG: 0.02)
        }
        XCTAssertTrue(DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: sedentaryBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, calendar: cal
        ).isEmpty)

        // 7. WHOOP optical cadence lock contradicted by simultaneous Apple Watch resting HR rejected
        let realActiveBins = [600, 605, 610].map { makeBin(minuteOfDay: $0, avgHr: 148, motionDeltaG: 0.20, dynAccelG: 0.18) }
        let calmWatchHr: [(Int64, Int, Double)] = [
            (dayStart + 602 * 60, 602, 74.0),
            (dayStart + 607 * 60, 607, 76.0),
            (dayStart + 612 * 60, 612, 73.0)
        ]
        XCTAssertTrue(DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: realActiveBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, healthKitIntradayHr: calmWatchHr, calendar: cal
        ).isEmpty)

        // 8. Genuine continuous active WHOOP-only workout IS detected when no Watch contradiction exists
        let validDetected = DualSensorFusionEngine.detectStandaloneWhoopWorkouts(
            dateIso: "2026-12-16", bins: realActiveBins, existingWorkouts: [], sleepSpan: nil,
            rhrRef: rhr, maxHr: maxHr, profile: profile, calendar: cal
        )
        XCTAssertEqual(validDetected.count, 1)

        // 9. Default ReconcileConfig (autoWhoopWorkoutDetectionEnabled == false) creates ZERO wh_ble_wk_* workouts
        //    and automatically purges previously saved phantom wh_ble_wk_* workouts on reconcile!
        let binsMap = Dictionary(uniqueKeysWithValues: realActiveBins.map { ($0.minuteOfDay, $0) })
        let cache: [String: WhoopBleDailySensorCache] = [
            "2026-12-16": WhoopBleDailySensorCache(
                dateIso: "2026-12-16",
                deviceFamilyRaw: "whoop4",
                binsByMinute: binsMap,
                lastUpdatedEpoch: Double(dayStart + 700 * 60)
            )
        ]
        let oldPhantom = EffortEventItem(
            id: "wh_ble_wk_2026-12-16_600",
            title: "Actividad moderada (WHOOP 4.0)",
            timeRange: "10:00 - 10:15",
            durationMin: 15,
            avgHrBpm: 120,
            strainScore: 5.0,
            strainPct: 24,
            categoryLabel: "Actividad",
            kcal: 110,
            dateIso: "2026-12-16",
            startEpochSec: dayStart + 600 * 60,
            sourceName: "WHOOP 4.0 BLE"
        )
        let existingDay = RealBiometricDaySummary(dateIso: "2026-12-16", workouts: [oldPhantom])
        let defaultCfg = DualSensorFusionEngine.ReconcileConfig(
            profile: profile,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .whoop,
            calendar: cal
        )
        XCTAssertFalse(defaultCfg.autoWhoopWorkoutDetectionEnabled)
        let reconciledOff = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [:],
            whoopCacheByDate: cache,
            existingHistory: ["2026-12-16": existingDay],
            config: defaultCfg
        )
        XCTAssertTrue(reconciledOff["2026-12-16"]?.workouts.isEmpty == true, "Default off must purge old phantom wh_ble_wk_* workouts")
        XCTAssertGreaterThan(reconciledOff["2026-12-16"]?.hrZoneMinutes.reduce(0, +) ?? 0, 0, "Daily HR zones must still be preserved")

        let optInCfg = DualSensorFusionEngine.ReconcileConfig(
            profile: profile,
            fusionMode: .autoBestOfBoth,
            hrvMethod: .whoop,
            autoWhoopWorkoutDetectionEnabled: true,
            calendar: cal
        )
        let reconciledOn = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [:],
            whoopCacheByDate: cache,
            existingHistory: [:],
            config: optInCfg
        )
        XCTAssertEqual(reconciledOn["2026-12-16"]?.workouts.count, 1)
    }

    @MainActor
    func testAmazfitHelioStrapBleClassifierHealthKitAttributionAndReconciler() throws {
        // 1. Amazfit Helio Strap / Zepp BLE device classification
        XCTAssertTrue(HelioStrapBleClassifier.isLikelyHelioOrAmazfit(name: "Amazfit Helio Strap"))
        XCTAssertTrue(HelioStrapBleClassifier.isLikelyHelioOrAmazfit(name: "Helio Strap 4A12"))
        XCTAssertTrue(HelioStrapBleClassifier.isLikelyHelioOrAmazfit(name: "Sensor", manufacturerName: "Zepp Health", modelNumber: "A2445"))
        XCTAssertFalse(HelioStrapBleClassifier.isLikelyHelioOrAmazfit(name: "Polar H10"))

        // 2. Standard 0x2A37 BLE Heart Rate + R-R + Contact sanitization
        // Flags: 0x16 = 8-bit HR (bit0=0), contact supported & detected (bits1-2=11), no EE (bit3=0), RR present (bit4=1)
        // HR = 72 bpm, RR raw = 853 (853/1024*1000 = 833 ms)
        let packetOnWrist: [UInt8] = [0x16, 72, 0x55, 0x03]
        let parsed = try XCTUnwrap(StandardHeartRate.parse(packetOnWrist))
        XCTAssertEqual(parsed.hr, 72)
        XCTAssertEqual(parsed.contact, .supportedDetected)
        XCTAssertEqual(HelioStrapBleClassifier.sanitizeLiveHr(bpm: parsed.hr, contact: parsed.contact), 72)
        let validRr = HelioStrapBleClassifier.filterValidRrIntervals(parsed.rr)
        XCTAssertEqual(validRr.count, 1)
        XCTAssertTrue((830...836).contains(validRr[0]))

        // Contact supported but NOT detected (off-wrist) must reject live HR
        XCTAssertNil(HelioStrapBleClassifier.sanitizeLiveHr(bpm: 145, contact: .supportedNotDetected))
        XCTAssertNil(HelioStrapBleClassifier.sanitizeLiveHr(bpm: 20, contact: .supportedDetected))
        XCTAssertEqual(HelioStrapBleClassifier.filterValidRrIntervals([120, 820, 2600, 910]), [820, 910])

        // 3. WatchRawDaySnapshot Codable round-trip & merge preserves Amazfit Helio Strap HealthKit attribution
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = try XCTUnwrap(AppFormatters.parseIsoDay("2026-12-16", calendar: cal))
        let dayStart = Int64(cal.startOfDay(for: day).timeIntervalSince1970)
        let sleepSess = SleepSessionDetail(
            startEpochSec: dayStart - 3600,
            endEpochSec: dayStart + 6 * 3600 + 30 * 60,
            sourceName: "Amazfit Helio Strap",
            stages: [
                SleepStageBlock(id: "s1", stage: .core, startEpochSec: dayStart - 3600, endEpochSec: dayStart + 2 * 3600),
                SleepStageBlock(id: "s2", stage: .deep, startEpochSec: dayStart + 2 * 3600, endEpochSec: dayStart + 4 * 3600),
                SleepStageBlock(id: "s3", stage: .rem, startEpochSec: dayStart + 4 * 3600, endEpochSec: dayStart + 6 * 3600 + 30 * 60)
            ],
            sleepHrSamples: [TimedBiometricPoint(minuteOfDay: 120, value: 52.0, epochSec: dayStart + 2 * 3600)],
            sleepHrvSamples: [TimedBiometricPoint(minuteOfDay: 180, value: 78.0, epochSec: dayStart + 3 * 3600)]
        )
        let helioRaw = WatchRawDaySnapshot(
            dateIso: "2026-12-16",
            asleepMinutes: 450,
            inBedMinutes: 460,
            deepMinutes: 120,
            remMinutes: 150,
            coreMinutes: 180,
            awakeMinutes: 10,
            sleepSession: sleepSess,
            hrvMs: 78.0,
            hrvMethodLabel: "SDNN · Zepp",
            hrvSampleCount: 12,
            restingHrBpm: 52.0,
            intradayHr5m: [
                TimedBiometricPoint(minuteOfDay: 600, value: 68.0, epochSec: dayStart + 600 * 60),
                TimedBiometricPoint(minuteOfDay: 605, value: 70.0, epochSec: dayStart + 605 * 60)
            ],
            latestWatchWearEpoch: nil,
            latestHelioHealthKitEpoch: Double(dayStart + 605 * 60),
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        let encoded = try JSONEncoder().encode(helioRaw)
        let decoded = try JSONDecoder().decode(WatchRawDaySnapshot.self, from: encoded)
        XCTAssertEqual(decoded.primaryWearableSourceLabel, "Amazfit Helio Strap")
        XCTAssertEqual(decoded.latestHelioHealthKitEpoch, Double(dayStart + 605 * 60))

        // 4. Reconciler attributes Helio HealthKit days accurately as "Amazfit Helio Strap" (not "Apple Watch")
        let cfg = DualSensorFusionEngine.ReconcileConfig(
            profile: UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 74, heightCm: 178),
            fusionMode: .autoBestOfBoth,
            hrvMethod: .bevel,
            calendar: cal
        )
        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: ["2026-12-16": decoded],
            whoopCacheByDate: [:],
            existingHistory: [:],
            config: cfg
        )
        let resDay = try XCTUnwrap(reconciled["2026-12-16"])
        XCTAssertEqual(resDay.hrvSourceDeviceLabel, "Amazfit Helio Strap")
        XCTAssertEqual(resDay.sleepSession?.sleepHrSourceLabel, "Amazfit Helio Strap")
        XCTAssertEqual(resDay.sleepSession?.sleepHrvSourceLabel, "Amazfit Helio Strap")
        XCTAssertEqual(resDay.fusionProvenance?.sleepSource, "Amazfit Helio Strap")
        XCTAssertEqual(resDay.fusionProvenance?.hrvSource, "Amazfit Helio Strap")
    }

    @MainActor
    func testCoachCreateAndEditWorkoutWithExercisesMusclesAndRealHr() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_coach_wk_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))

        let iso = "2026-12-17"
        let cal = Calendar.current
        let dayDt = try XCTUnwrap(AppFormatters.parseIsoDay(iso, calendar: cal))
        let dayStart = Int64(cal.startOfDay(for: dayDt).timeIntervalSince1970)

        // Seed real WHOOP BLE 5-min bins for 18:00 - 19:00 (minuteOfDay 1080...1135)
        var binsMap: [Int: WhoopBleFiveMinBin] = [:]
        for mod in stride(from: 1080, through: 1135, by: 5) {
            let ep = dayStart + Int64(mod * 60)
            let bin = WhoopBleFiveMinBin(
                minuteOfDay: mod,
                epochSec: ep,
                avgHrBpm: 142.0,
                minHrBpm: 126.0,
                maxHrBpm: 162.0,
                hrSampleCount: 300,
                isHistoricalAuthoritative: true,
                hrBpm5HistogramSec: [140: 300],
                minuteHrValues: [0: 138.0, 1: 141.0, 2: 144.0, 3: 146.0, 4: 141.0]
            )
            binsMap[mod] = bin
        }
        store.whoopSensorCacheByDate[iso] = WhoopBleDailySensorCache(
            dateIso: iso,
            deviceFamilyRaw: "whoop4",
            binsByMinute: binsMap,
            lastUpdatedEpoch: dayStart + 19 * 3600
        )

        // 1. Create strength workout from scratch via AI Coach with exercises, sets, muscles & real HR window
        let createArgs: [String: Any] = [
            "title": "Fuerza Empuje",
            "category": "Fuerza",
            "date_iso": iso,
            "start_time_hhmm": "18:00",
            "end_time_hhmm": "19:00",
            "attach_recorded_hr": true,
            "rpe": 8,
            "exercises": [
                [
                    "name": "Press banca",
                    "sets_count": 3,
                    "reps": 8,
                    "weight_kg": 80.0,
                    "muscles": [
                        ["muscle": "Pectorales", "share_pct": 60, "is_primary": true],
                        ["muscle": "Tríceps", "share_pct": 25, "is_primary": false],
                        ["muscle": "Hombros", "share_pct": 15, "is_primary": false]
                    ]
                ],
                [
                    "name": "Fondos en paralelas",
                    "sets_count": 3,
                    "reps": 12,
                    "weight_kg": 0.0
                ]
            ]
        ]
        let createJson = String(data: try JSONSerialization.data(withJSONObject: createArgs), encoding: .utf8)!
        let (_, createAct) = await store.executeCoachToolCallAsync(name: "log_workout", argsJson: createJson)
        let createdAction = try XCTUnwrap(createAct)
        let wkId = try XCTUnwrap(createdAction.openedWorkoutId)

        let createdWk = try XCTUnwrap(store.activeHistory[iso]?.workouts.first(where: { $0.id == wkId }))
        XCTAssertEqual(createdWk.durationMin, 60)
        XCTAssertEqual(createdWk.loggedExercises?.count, 2)
        XCTAssertEqual(createdWk.totalSets, 6)
        XCTAssertEqual(createdWk.totalVolumeKg ?? 0, 1920.0, accuracy: 0.5)
        XCTAssertTrue(createdWk.targetMuscles?.contains("Pectorales") == true)
        XCTAssertGreaterThan(createdWk.avgHrBpm, 130)
        XCTAssertGreaterThanOrEqual(createdWk.hrSamples?.count ?? 0, 12)
        XCTAssertGreaterThan(createdWk.strainPct, 0)
        XCTAssertEqual(store.strengthLogs.filter { $0.workoutId == wkId }.count, 6)

        // 2. Surgically edit exercises & sets via `exercise_operations`
        let editArgs: [String: Any] = [
            "workout_id": wkId,
            "date_iso": iso,
            "exercise_operations": [
                ["op": "add_sets", "exercise_name": "Press banca", "sets_count": 1, "reps": 6, "weight_kg": 85.0],
                ["op": "update_set", "exercise_name": "Press banca", "set_index": 1, "reps": 8, "weight_kg": 82.5],
                ["op": "add_exercise", "name": "Elevaciones laterales", "sets_count": 3, "reps": 15, "weight_kg": 10.0, "primary_muscle": "Hombros"],
                ["op": "remove_exercise", "exercise_name": "Fondos en paralelas"]
            ]
        ]
        let editJson = String(data: try JSONSerialization.data(withJSONObject: editArgs), encoding: .utf8)!
        let (_, editAct) = await store.executeCoachToolCallAsync(name: "edit_or_delete_workout", argsJson: editJson)
        let appliedEdit = try XCTUnwrap(editAct)

        let editedWk = try XCTUnwrap(store.activeHistory[iso]?.workouts.first(where: { $0.id == wkId }))
        XCTAssertEqual(editedWk.loggedExercises?.count, 2)
        let bench = try XCTUnwrap(editedWk.loggedExercises?.first(where: { $0.name == "Press banca" }))
        XCTAssertEqual(bench.sets.count, 4)
        XCTAssertEqual(bench.sets[0].weightKg, 82.5, accuracy: 0.1)
        XCTAssertEqual(bench.sets[3].weightKg, 85.0, accuracy: 0.1)
        XCTAssertEqual(editedWk.totalSets, 7)
        XCTAssertTrue(editedWk.targetMuscles?.contains("Hombros") == true)
        XCTAssertEqual(store.strengthLogs.filter { $0.workoutId == wkId }.count, 7)

        // 3. 1-tap Undo reverts the edit cleanly
        let msgId = UUID().uuidString
        store.coachMessages = [
            CoachChatMessage(id: msgId, isUser: false, text: "Editado", timestampLabel: "19:05", isSuggestionChip: false, appliedActions: [appliedEdit])
        ]
        store.undoCoachAction(messageId: msgId, actionId: appliedEdit.id)
        let revertedWk = try XCTUnwrap(store.activeHistory[iso]?.workouts.first(where: { $0.id == wkId }))
        XCTAssertEqual(revertedWk.totalSets, 6)
        XCTAssertEqual(revertedWk.loggedExercises?.first(where: { $0.name == "Press banca" })?.sets.count, 3)
        XCTAssertEqual(revertedWk.loggedExercises?.first(where: { $0.name == "Press banca" })?.sets[0].weightKg ?? 0, 80.0, accuracy: 0.1)
        XCTAssertEqual(store.strengthLogs.filter { $0.workoutId == wkId }.count, 6)
    }

    @MainActor
    func testCoachDeleteWorkoutRemovesStrainZonesKcalAndUndoRestores() async throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_coach_del_wk_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))

        let iso = "2026-12-17"
        let cal = Calendar.current
        let dayDt = try XCTUnwrap(AppFormatters.parseIsoDay(iso, calendar: cal))
        let startEp = Int64(cal.startOfDay(for: dayDt).timeIntervalSince1970) + 10 * 3600

        let wkId = UUID().uuidString
        let wk = EffortEventItem(
            id: wkId,
            title: "Carrera intensa",
            timeRange: "10:00 - 10:50",
            durationMin: 50,
            avgHrBpm: 158,
            strainScore: 0,
            strainPct: 0,
            categoryLabel: "Carrera",
            kcal: 460,
            dateIso: iso,
            startEpochSec: startEp,
            hrZoneMinutes6: [0, 5, 15, 20, 10, 0],
            activeDurationSec: 3000,
            totalDurationSec: 3000,
            sourceName: "Apple Watch",
            hrZoneSeconds6: [0, 300, 900, 1200, 600, 0]
        )
        var day = RealBiometricDaySummary(dateIso: iso)
        day.restingHrBpm = 52
        day.activeKcal = 460
        day.hrZoneMinutes = [5, 15, 20, 10, 0]
        day.workouts = [wk]
        store.realHistory[iso] = day
        store.hasImportedOrPairedRealData = true
        store.watchRawByDate[iso] = WatchRawDaySnapshot(
            dateIso: iso,
            restingHrBpm: 52,
            activeKcal: 460,
            workouts: [wk],
            hrZoneMinutes: [5, 15, 20, 10, 0]
        )
        store.recomputeWorkoutAndDayStrain(dateIso: iso, mutatedWorkoutId: wkId)

        let strainBefore = store.realHistory[iso]?.strainPct ?? 0
        XCTAssertGreaterThan(strainBefore, 20)

        // Delete via AI Coach
        let delArgs: [String: Any] = ["workout_id": wkId, "date_iso": iso, "delete": true]
        let delJson = String(data: try JSONSerialization.data(withJSONObject: delArgs), encoding: .utf8)!
        let (_, delAct) = await store.executeCoachToolCallAsync(name: "edit_or_delete_workout", argsJson: delJson)
        let appliedDel = try XCTUnwrap(delAct)

        XCTAssertTrue(store.realHistory[iso]?.workouts.isEmpty == true)
        XCTAssertTrue(store.deletedWorkoutIds.contains(wkId))
        XCTAssertNotNil(store.deletedWorkoutExclusions[wkId])
        XCTAssertEqual(store.realHistory[iso]?.activeKcal, 0)
        XCTAssertEqual(store.realHistory[iso]?.hrZoneMinutes, [0, 0, 0, 0, 0])
        XCTAssertNil(store.realHistory[iso]?.strainPct)
        XCTAssertNil(store.realHistory[iso]?.strain21)

        // Reconciliation from raw HealthKit layer MUST NOT resurrect workout, kcal, HR zones, or strain!
        let cfg = store.makeReconcileConfig(calendar: cal)
        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: store.watchRawByDate,
            whoopCacheByDate: [:],
            existingHistory: store.realHistory,
            config: cfg
        )
        let recDay = try XCTUnwrap(reconciled[iso])
        XCTAssertTrue(recDay.workouts.isEmpty)
        XCTAssertEqual(recDay.activeKcal, 0)
        XCTAssertEqual(recDay.hrZoneMinutes, [0, 0, 0, 0, 0])
        XCTAssertNil(recDay.strainPct)

        // 1-tap Undo restores workout, zones, kcal & strain cleanly
        let msgId = UUID().uuidString
        store.coachMessages = [
            CoachChatMessage(id: msgId, isUser: false, text: "Eliminado", timestampLabel: "11:00", isSuggestionChip: false, appliedActions: [appliedDel])
        ]
        store.undoCoachAction(messageId: msgId, actionId: appliedDel.id)
        XCTAssertEqual(store.realHistory[iso]?.workouts.count, 1)
        XCTAssertFalse(store.deletedWorkoutIds.contains(wkId))
        XCTAssertNil(store.deletedWorkoutExclusions[wkId])
        XCTAssertEqual(store.realHistory[iso]?.activeKcal, 460)
        XCTAssertEqual(store.realHistory[iso]?.hrZoneMinutes, [5, 15, 20, 10, 0])
        XCTAssertGreaterThan(store.realHistory[iso]?.strainPct ?? 0, 20)
    }

    @MainActor
    func testCoachConfigureAppSettingsAndAtomicUndo() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_coach_cfg_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))

        let initialDark = store.isDarkModeActive
        let initialCompact = store.homeLayout.isCompactMode
        let initialGoal = store.globalGoalMode
        let initialTone = store.coachPersonalityTone
        let initialHrvMethod = store.hrvCalculationMethod
        let initialAlarmHour = store.notificationSettings.smartAlarmHour

        let cfgArgs: [String: Any] = [
            "dark_mode": !initialDark,
            "home_compact_mode": !initialCompact,
            "hide_home_sections": ["Nutrición"],
            "hide_health_metrics": ["FR"],
            "hide_tabs": ["Biología"],
            "weight_kg": 78.5,
            "height_cm": 182.0,
            "global_goal_mode": "Volumen",
            "sleep_goal_pct": 85,
            "coach_tone": "Científico",
            "coach_detail_level": "Breve",
            "hrv_calculation_method": "whoop",
            "dual_sensor_fusion_mode": "whoopPrimary",
            "whoop_wear_placement": "bicep",
            "smart_alarm_enabled": true,
            "smart_alarm_time_hhmm": "06:45",
            "smart_alarm_window_min": 15,
            "smart_alarm_mode": "sleep_goal",
            "journal_reminder_time_hhmm": "21:30",
            "hide_journal_habits": ["alcohol"],
            "weather_city": "Madrid"
        ]
        let cfgJson = String(data: try JSONSerialization.data(withJSONObject: cfgArgs), encoding: .utf8)!
        let (_, act) = store.executeCoachToolCall(name: "configure_app_settings", argsJson: cfgJson)
        let applied = try XCTUnwrap(act)

        XCTAssertEqual(store.isDarkModeActive, !initialDark)
        XCTAssertEqual(store.homeLayout.isCompactMode, !initialCompact)
        XCTAssertTrue(store.homeLayout.hiddenSections.contains(.nutrition))
        XCTAssertTrue(store.homeLayout.hiddenHealthMetrics.contains(.respiratoryRate))
        XCTAssertFalse(store.visibleTabs.contains(.biologia))
        XCTAssertEqual(store.userProfile.weightKg, 78.5, accuracy: 0.1)
        XCTAssertEqual(store.userProfile.heightCm, 182.0, accuracy: 0.1)
        XCTAssertEqual(store.globalGoalMode, .volumen)
        XCTAssertEqual(store.sleepGoalPct, 85)
        XCTAssertEqual(store.coachPersonalityTone, .cientifico)
        XCTAssertEqual(store.coachDetailLevel, .breve)
        XCTAssertEqual(store.hrvCalculationMethod, .whoop)
        XCTAssertEqual(store.dualSensorFusionMode, .whoopPrimary)
        XCTAssertEqual(store.whoopWearPlacementMode, .bicep)
        XCTAssertEqual(store.notificationSettings.smartAlarmHour, 6)
        XCTAssertEqual(store.notificationSettings.smartAlarmMinute, 45)
        XCTAssertEqual(store.notificationSettings.smartAlarmWindowMinutes, 15)
        XCTAssertEqual(store.notificationSettings.smartAlarmMode, .sleepGoal)
        XCTAssertEqual(store.notificationSettings.journalReminderHour, 21)
        XCTAssertEqual(store.notificationSettings.journalReminderMinute, 30)
        XCTAssertTrue(store.hiddenJournalHabitIds.contains("alcohol"))
        XCTAssertEqual(store.weatherCityName, "Madrid")

        // 1-tap Undo restores ALL app settings atomically
        let msgId = UUID().uuidString
        store.coachMessages = [
            CoachChatMessage(id: msgId, isUser: false, text: "Configurado", timestampLabel: "12:00", isSuggestionChip: false, appliedActions: [applied])
        ]
        store.undoCoachAction(messageId: msgId, actionId: applied.id)
        XCTAssertEqual(store.isDarkModeActive, initialDark)
        XCTAssertEqual(store.homeLayout.isCompactMode, initialCompact)
        XCTAssertFalse(store.homeLayout.hiddenSections.contains(.nutrition))
        XCTAssertFalse(store.homeLayout.hiddenHealthMetrics.contains(.respiratoryRate))
        XCTAssertTrue(store.visibleTabs.contains(.biologia))
        XCTAssertEqual(store.globalGoalMode, initialGoal)
        XCTAssertEqual(store.coachPersonalityTone, initialTone)
        XCTAssertEqual(store.hrvCalculationMethod, initialHrvMethod)
        XCTAssertEqual(store.notificationSettings.smartAlarmHour, initialAlarmHour)
        XCTAssertFalse(store.hiddenJournalHabitIds.contains("alcohol"))
    }

    @MainActor
    func testV161RestDayStrainWristTempDeltaPolarityAndBioAgeWithoutLabs() throws {
        let prof = UserPhysiologyProfile(ageYears: 25, sex: .male, weightKg: 74, heightCm: 178)

        // 1. Rest-day passive NEAT stays realistic (<= 14%) and is strictly monotonic across 0m -> 1m -> 10m Z1 (no cliff!)
        let rest0 = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelStrainBreakdown(
            profile: prof, rhrBpm: 54, hrZoneMinutes: [0, 0, 0, 0, 0], workouts: [], activeKcal: 500
        ))
        let rest1 = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelStrainBreakdown(
            profile: prof, rhrBpm: 54, hrZoneMinutes: [1, 0, 0, 0, 0], workouts: [], activeKcal: 500
        ))
        let rest10 = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelStrainBreakdown(
            profile: prof, rhrBpm: 54, hrZoneMinutes: [10, 0, 0, 0, 0], workouts: [], activeKcal: 500
        ))
        XCTAssertLessThanOrEqual(rest0.strainPct, 12, "500 kcal passive rest day must not inflate to 25-30%")
        XCTAssertGreaterThanOrEqual(rest1.strainPct, rest0.strainPct, "Adding 1m Z1 must never drop daily strain")
        XCTAssertGreaterThan(rest10.strainPct, rest0.strainPct)
        XCTAssertEqual(rest10.workoutsPctPoints + rest10.zonesPctPoints + rest10.passivePctPoints, rest10.strainPct)
        XCTAssertEqual(rest0.workoutsPctPoints, 0)
        XCTAssertEqual(rest0.zonesPctPoints, 0)
        XCTAssertEqual(rest0.passivePctPoints, rest0.strainPct)

        // 2. Wrist temperature delta formatting & thermal polarity (cooler = Optimal/never red; elevated = Warning/Alert!)
        XCTAssertEqual(ImprovingStore.formatTempDelta(-0.02, includeUnit: true), "0,0 °C")
        XCTAssertEqual(ImprovingStore.formatTempDelta(0.34, includeUnit: true), "+0,3 °C")
        XCTAssertEqual(ImprovingStore.formatTempDelta(-0.46, includeUnit: true), "-0,5 °C")

        let coolEval = WhoopPhysiologyEngine.evaluateVital(
            value: -0.8, bandLow: -0.5, bandHigh: 0.4, lowerIsBetter: true, hasData: true
        )
        XCTAssertEqual(coolEval.severity, .optimalExcellent)
        XCTAssertEqual(coolEval.statusLabel, "Óptimo")

        let hotEval = WhoopPhysiologyEngine.evaluateVital(
            value: 1.1, bandLow: -0.5, bandHigh: 0.4, lowerIsBetter: true, hasData: true
        )
        XCTAssertEqual(hotEval.severity, .alertOutOfRange)
        XCTAssertEqual(hotEval.statusLabel, "Elevado")

        let recBase = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: 70, rhrBpm: 52, respRpm: 14.5, spo2Pct: 98, wristTempDeltaC: 0.0,
            lnHrvBaseline: PersonalBaselineStats(mean: log(70.0), sigma: 0.2, count: 20),
            rhrBaseline: PersonalBaselineStats(mean: 52.0, sigma: 2.5, count: 20),
            respBaseline: PersonalBaselineStats(mean: 14.5, sigma: 0.6, count: 20)
        ))
        let recCool = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: 70, rhrBpm: 52, respRpm: 14.5, spo2Pct: 98, wristTempDeltaC: -0.9,
            lnHrvBaseline: PersonalBaselineStats(mean: log(70.0), sigma: 0.2, count: 20),
            rhrBaseline: PersonalBaselineStats(mean: 52.0, sigma: 2.5, count: 20),
            respBaseline: PersonalBaselineStats(mean: 14.5, sigma: 0.6, count: 20)
        ))
        let recHot = try XCTUnwrap(WhoopPhysiologyEngine.computeBevelRecoveryPercent(
            hrvMs: 70, rhrBpm: 52, respRpm: 14.5, spo2Pct: 98, wristTempDeltaC: 1.1,
            lnHrvBaseline: PersonalBaselineStats(mean: log(70.0), sigma: 0.2, count: 20),
            rhrBaseline: PersonalBaselineStats(mean: 52.0, sigma: 2.5, count: 20),
            respBaseline: PersonalBaselineStats(mean: 14.5, sigma: 0.6, count: 20)
        ))
        XCTAssertEqual(recCool, recBase, "Cooler nocturnal wrist temperature must never penalize Recovery")
        XCTAssertLessThan(recHot, recBase - 4, "Elevated fever-range wrist temperature must penalize Recovery")

        // 3. HealthMonitorAlert & Trend polarity: low temp/RHR/stress = good, never flagged; high = bad!
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v161_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        let todayIso = store.isoFormatter.string(from: today)
        for back in 1...10 {
            let dt = cal.date(byAdding: .day, value: -back, to: today)!
            let iso = store.isoFormatter.string(from: dt)
            store.realHistory[iso] = RealBiometricDaySummary(
                dateIso: iso, restingHrBpm: 56.0, hrvMs: 65.0, respRateRpm: 15.0,
                wristTempDeltaC: 0.0, wristTempAbsoluteC: 36.2, spo2Percent: 98.0,
                stressScore: 30
            )
        }
        store.realHistory[todayIso] = RealBiometricDaySummary(
            dateIso: todayIso, restingHrBpm: 46.0, hrvMs: 92.0, respRateRpm: 12.0,
            wristTempDeltaC: -0.8, wristTempAbsoluteC: 35.4, spo2Percent: 99.0,
            stressScore: 10
        )
        store.dataRevision += 1
        let coolAlert = store.healthMonitorAlert(for: todayIso)
        XCTAssertEqual(coolAlert.count, 0, "Optimal low RHR/FR/Temp must never trigger Health Monitor alerts")
        let rhrTrend = try XCTUnwrap(store.recoveryTrends.first { $0.id == "r_rhr" })
        let tempTrend = try XCTUnwrap(store.recoveryTrends.first { $0.id == "r_temp" })
        let stressTrend = try XCTUnwrap(store.stressTrends.first { $0.id == "st_score" })
        XCTAssertEqual(rhrTrend.statusTone, .optimalLow)
        XCTAssertEqual(tempTrend.statusTone, .optimalLow)
        XCTAssertEqual(tempTrend.valueText, "-0,8")
        XCTAssertEqual(stressTrend.statusTone, .optimalLow)

        // 4. Precision-weighted Biological Age: realistic BOTH without labs (100% wearable share) AND with labs (75% rebalanced + full PhenoAge lab delta)!
        let healthyNormalPanel: [LabBiomarkerItem] = [
            LabBiomarkerItem(id: "n1", name: "Glucosa", value: 84, unit: "mg/dL", refMin: 70, refMax: 100, optimalMin: 70, optimalMax: 100, status: .normal, category: "Metabolismo"),
            LabBiomarkerItem(id: "n2", name: "HbA1c", value: 5.0, unit: "%", refMin: 4.0, refMax: 5.7, optimalMin: 4.0, optimalMax: 5.7, status: .normal, category: "Metabolismo"),
            LabBiomarkerItem(id: "n3", name: "PCR ultrasensible", value: 0.4, unit: "mg/L", refMin: 0.0, refMax: 3.0, optimalMin: 0.0, optimalMax: 3.0, status: .normal, category: "Inflamación"),
            LabBiomarkerItem(id: "n4", name: "Colesterol HDL", value: 72, unit: "mg/dL", refMin: 40, refMax: 90, optimalMin: 40, optimalMax: 90, status: .normal, category: "Lípidos"),
            LabBiomarkerItem(id: "n5", name: "Colesterol LDL", value: 78, unit: "mg/dL", refMin: 50, refMax: 130, optimalMin: 50, optimalMax: 130, status: .normal, category: "Lípidos"),
            LabBiomarkerItem(id: "n6", name: "Triglicéridos", value: 65, unit: "mg/dL", refMin: 35, refMax: 150, optimalMin: 35, optimalMax: 150, status: .normal, category: "Lípidos"),
            LabBiomarkerItem(id: "n7", name: "Albúmina", value: 4.6, unit: "g/dL", refMin: 3.5, refMax: 5.2, optimalMin: 3.5, optimalMax: 5.2, status: .normal, category: "Proteínas"),
            LabBiomarkerItem(id: "n8", name: "Creatinina", value: 0.92, unit: "mg/dL", refMin: 0.6, refMax: 1.25, optimalMin: 0.6, optimalMax: 1.25, status: .normal, category: "Renal"),
            LabBiomarkerItem(id: "n9", name: "Hemoglobina", value: 15.0, unit: "g/dL", refMin: 13.0, refMax: 17.0, optimalMin: 13.0, optimalMax: 17.0, status: .normal, category: "Hematología"),
            LabBiomarkerItem(id: "n10", name: "TSH", value: 2.0, unit: "mIU/L", refMin: 0.4, refMax: 4.5, optimalMin: 0.4, optimalMax: 4.5, status: .normal, category: "Hormonas"),
            LabBiomarkerItem(id: "n11", name: "Vitamina D (25-OH)", value: 58, unit: "ng/mL", refMin: 30, refMax: 100, optimalMin: 30, optimalMax: 100, status: .normal, category: "Vitaminas")
        ]
        let healthyLabsImpact = WhoopPhysiologyEngine.computeBloodLabsAgeImpact(biomarkers: healthyNormalPanel, reportAgeDays: 10)
        XCTAssertLessThanOrEqual(healthyLabsImpact.totalDelta, -1.2, "Strong in-range blood panel must genuinely subtract biological years on the Labs card")
        XCTAssertTrue(healthyLabsImpact.impacts.prefix(5).allSatisfy { $0.deltaYears < 0 }, "Core healthy biomarkers must show visible negative impact, not 0.0")

        let borderlinePanel: [LabBiomarkerItem] = [
            LabBiomarkerItem(id: "b1", name: "Glucosa", value: 98, unit: "mg/dL", refMin: 70, refMax: 100, optimalMin: nil, optimalMax: nil, status: .normal, category: "Metabolismo"),
            LabBiomarkerItem(id: "b2", name: "Colesterol LDL", value: 126, unit: "mg/dL", refMin: 50, refMax: 130, optimalMin: nil, optimalMax: nil, status: .normal, category: "Lípidos"),
            LabBiomarkerItem(id: "b3", name: "Triglicéridos", value: 145, unit: "mg/dL", refMin: 35, refMax: 150, optimalMin: nil, optimalMax: nil, status: .normal, category: "Lípidos"),
            LabBiomarkerItem(id: "b4", name: "Colesterol HDL", value: 44, unit: "mg/dL", refMin: 40, refMax: 90, optimalMin: nil, optimalMax: nil, status: .normal, category: "Lípidos")
        ]
        let borderlineImpact = WhoopPhysiologyEngine.computeBloodLabsAgeImpact(biomarkers: borderlinePanel, reportAgeDays: 10)
        XCTAssertGreaterThanOrEqual(borderlineImpact.totalDelta, 0.0, "Borderline upper-normal metabolic labs must not subtract fake youth")

        let optimalPanel = healthyNormalPanel.map { item in
            LabBiomarkerItem(id: "opt_\(item.id)", name: item.name, value: item.value, unit: item.unit, refMin: item.refMin, refMax: item.refMax, optimalMin: item.optimalMin, optimalMax: item.optimalMax, status: .optimal, category: item.category)
        }
        let riskPanel: [LabBiomarkerItem] = [
            LabBiomarkerItem(id: "rk1", name: "HbA1c", value: 6.5, unit: "%", refMin: 4.0, refMax: 5.7, optimalMin: nil, optimalMax: nil, status: .high, category: "Metabolismo"),
            LabBiomarkerItem(id: "rk2", name: "Glucosa", value: 132, unit: "mg/dL", refMin: 70, refMax: 100, optimalMin: nil, optimalMax: nil, status: .high, category: "Metabolismo"),
            LabBiomarkerItem(id: "rk3", name: "PCR ultrasensible", value: 6.5, unit: "mg/L", refMin: 0.0, refMax: 3.0, optimalMin: nil, optimalMax: nil, status: .high, category: "Inflamación"),
            LabBiomarkerItem(id: "rk4", name: "Colesterol LDL", value: 185, unit: "mg/dL", refMin: 50, refMax: 130, optimalMin: nil, optimalMax: nil, status: .high, category: "Lípidos"),
            LabBiomarkerItem(id: "rk5", name: "Triglicéridos", value: 260, unit: "mg/dL", refMin: 35, refMax: 150, optimalMin: nil, optimalMax: nil, status: .high, category: "Lípidos")
        ]

        let bioNoLabs = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: 48, meanHrv: 88, meanSleepHours: 7.9, meanSteps: 10500, vo2Max: 53,
            latestWeightKg: 74, labBiomarkers: [], sleepConsistencyPct: 86, weeklyZone1To3Min: 165, weeklyZone4To5Min: 30, weeklyStrengthMin: 95
        )
        let bioWithHealthyLabs = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: 48, meanHrv: 88, meanSleepHours: 7.9, meanSteps: 10500, vo2Max: 53,
            latestWeightKg: 74, labBiomarkers: healthyNormalPanel, sleepConsistencyPct: 86, weeklyZone1To3Min: 165, weeklyZone4To5Min: 30, weeklyStrengthMin: 95
        )
        let bioWithOptimalLabs = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: 48, meanHrv: 88, meanSleepHours: 7.9, meanSteps: 10500, vo2Max: 53,
            latestWeightKg: 74, labBiomarkers: optimalPanel, sleepConsistencyPct: 86, weeklyZone1To3Min: 165, weeklyZone4To5Min: 30, weeklyStrengthMin: 95
        )
        let bioWithRiskLabs = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: 48, meanHrv: 88, meanSleepHours: 7.9, meanSteps: 10500, vo2Max: 53,
            latestWeightKg: 74, labBiomarkers: riskPanel, sleepConsistencyPct: 86, weeklyZone1To3Min: 165, weeklyZone4To5Min: 30, weeklyStrengthMin: 95
        )
        let bioWithOneOptimal = WhoopPhysiologyEngine.computeBiologicalAge(
            profile: prof, meanRhr: 48, meanHrv: 88, meanSleepHours: 7.9, meanSteps: 10500, vo2Max: 53,
            latestWeightKg: 74, labBiomarkers: [optimalPanel[0]], sleepConsistencyPct: 86, weeklyZone1To3Min: 165, weeklyZone4To5Min: 30, weeklyStrengthMin: 95
        )

        XCTAssertLessThan(bioNoLabs.deltaYears, -4.0, "Fit user without blood tests must see full real biological youth")
        XCTAssertLessThanOrEqual(bioWithHealthyLabs.bloodLabsDelta, -1.2, "Blood labs card must reflect real biological youth credit")
        XCTAssertLessThan(abs(bioNoLabs.bioAgeYears - bioWithHealthyLabs.bioAgeYears), 1.5, "Dynamic rebalancing avoids artificial 3-year cliff between no labs and healthy-normal labs")
        XCTAssertLessThan(bioWithOptimalLabs.bioAgeYears, bioNoLabs.bioAgeYears, "Truly optimal blood panel must make biological age younger")
        XCTAssertGreaterThan(bioWithRiskLabs.bioAgeYears, bioNoLabs.bioAgeYears + 2.0, "High-risk blood panel must shift biological age noticeably older")
        XCTAssertLessThanOrEqual(bioWithOneOptimal.bioAgeYears, bioNoLabs.bioAgeYears, "Adding 1 optimal biomarker must never regress biological age")

        // Visible pillar card sum equals hero delta cleanly (no hidden multiplier!)
        let visibleSum = bioWithHealthyLabs.sleepDelta + bioWithHealthyLabs.sleepConsistencyDelta
            + bioWithHealthyLabs.activityDelta + bioWithHealthyLabs.weeklyZonesDelta + bioWithHealthyLabs.weeklyStrengthDelta
            + bioWithHealthyLabs.fitnessDelta + bioWithHealthyLabs.autonomicDelta + bioWithHealthyLabs.bodyDelta
            + bioWithHealthyLabs.bloodLabsDelta
        if abs(visibleSum) < 9.4 {
            XCTAssertEqual(bioWithHealthyLabs.deltaYears, AppleHealthExportImporter.round1(visibleSum), accuracy: 0.15)
        }
    }

    @MainActor
    func testLiveVoiceCallProtocolRankingPcmAndChatTranscriptPersistence() throws {
        // 1. Gemini Live Audio model discovery ranking prioritizes gemini-4-live and excludes translate/transcribe
        let rawModels: [(name: String, methods: [String])] = [
            ("models/gemini-2.5-flash", ["generateContent"]),
            ("models/gemini-2.5-flash-native-audio-preview-12-2025", ["bidiGenerateContent"]),
            ("models/gemini-4-live-translate", ["bidiGenerateContent"]),
            ("models/gemini-4-live-transcribe", ["bidiGenerateContent"]),
            ("models/gemini-4-live-extended-thinking", ["bidiGenerateContent"]),
            ("models/gemini-3.1-flash-live-preview", ["bidiGenerateContent"]),
            ("models/gemini-4-live", ["bidiGenerateContent"])
        ]
        let ranked = GeminiCoachService.rankLiveAudioModels(rawModels)
        XCTAssertEqual(ranked.first, "gemini-4-live")
        XCTAssertEqual(ranked.count, 3)
        XCTAssertEqual(ranked[1], "gemini-3.1-flash-live-preview")
        XCTAssertEqual(ranked[2], "gemini-2.5-flash-native-audio-preview-12-2025")

        // 2. WebSocket URL sanitization & v1beta endpoint
        XCTAssertNil(LiveVoiceCallProtocol.buildWebSocketURL(apiKey: "   "))
        let wsUrl = try XCTUnwrap(LiveVoiceCallProtocol.buildWebSocketURL(apiKey: "  AIzaTestKey123 \n"))
        XCTAssertTrue(wsUrl.absoluteString.contains("v1beta.GenerativeService.BidiGenerateContent"))
        XCTAssertTrue(wsUrl.absoluteString.contains("key=AIzaTestKey123"))

        // 3. Setup, realtime audio (16kHz PCM), audioStreamEnd & toolResponse JSON wire contract
        let setupWithTools = LiveVoiceCallProtocol.buildSetupMessage(
            model: "gemini-4-live",
            voiceName: LiveCoachVoicePreset.aoede.rawValue,
            systemInstruction: "Eres Improving IA.",
            includeTools: true
        )
        let setupDict = try XCTUnwrap(setupWithTools["setup"] as? [String: Any])
        XCTAssertEqual(setupDict["model"] as? String, "models/gemini-4-live")
        let genCfg = try XCTUnwrap(setupDict["generationConfig"] as? [String: Any])
        XCTAssertEqual(genCfg["responseModalities"] as? [String], ["AUDIO"])
        XCTAssertNotNil(setupDict["inputAudioTranscription"])
        XCTAssertNotNil(setupDict["outputAudioTranscription"])
        let toolsArr = try XCTUnwrap(setupDict["tools"] as? [[String: Any]])
        XCTAssertFalse((toolsArr.first?["functionDeclarations"] as? [[String: Any]] ?? []).isEmpty)

        let setupNoTools = LiveVoiceCallProtocol.buildSetupMessage(
            model: "models/gemini-4-live",
            voiceName: "Kore",
            systemInstruction: "Hola",
            includeTools: false
        )
        XCTAssertNil((setupNoTools["setup"] as? [String: Any])?["tools"])

        let pcmSampleBytes = Data([0x00, 0x20, 0x00, 0x40, 0x00, 0x60, 0x00, 0x20])
        let audioMsg = LiveVoiceCallProtocol.buildRealtimeAudioMessage(pcm16kData: pcmSampleBytes)
        let rtInput = try XCTUnwrap(audioMsg["realtimeInput"] as? [String: Any])
        let audioObj = try XCTUnwrap(rtInput["audio"] as? [String: Any])
        XCTAssertEqual(audioObj["mimeType"] as? String, "audio/pcm;rate=16000")
        XCTAssertEqual(audioObj["data"] as? String, pcmSampleBytes.base64EncodedString())

        let toolReply = LiveVoiceCallProtocol.buildToolResponseMessage(
            id: "call_1",
            name: "log_workout",
            responseDict: ["ok": true]
        )
        let toolRespObj = try XCTUnwrap(toolReply["toolResponse"] as? [String: Any])
        let fnResps = try XCTUnwrap(toolRespObj["functionResponses"] as? [[String: Any]])
        XCTAssertEqual(fnResps.first?["id"] as? String, "call_1")
        XCTAssertEqual(fnResps.first?["name"] as? String, "log_workout")

        // 4. Multi-part server event parser handles setupComplete + audio + transcripts + toolCalls + turnComplete + interrupted
        let complexFrame: [String: Any] = [
            "setupComplete": [String: Any](),
            "goAway": ["timeLeft": "45s"],
            "serverContent": [
                "interrupted": true,
                "turnComplete": true,
                "inputTranscription": ["text": "Apúntame press banca"],
                "outputTranscription": ["text": "Listo, registrado."],
                "modelTurn": [
                    "parts": [
                        ["inlineData": ["mimeType": "audio/pcm;rate=24000", "data": pcmSampleBytes.base64EncodedString()]]
                    ]
                ]
            ],
            "toolCall": [
                "functionCalls": [
                    ["id": "tc_42", "name": "log_workout", "args": ["title": "Press banca", "duration_min": 40]]
                ]
            ]
        ]
        let parsed = LiveVoiceCallProtocol.parseServerEvent(from: complexFrame)
        XCTAssertTrue(parsed.setupComplete)
        XCTAssertEqual(parsed.goAwayTimeLeft, "45s")
        XCTAssertTrue(parsed.interrupted)
        XCTAssertTrue(parsed.turnComplete)
        XCTAssertEqual(parsed.inputTranscriptDelta, "Apúntame press banca")
        XCTAssertEqual(parsed.outputTranscriptDelta, "Listo, registrado.")
        XCTAssertEqual(parsed.audioChunks24k.count, 1)
        XCTAssertEqual(parsed.audioChunks24k.first, pcmSampleBytes)
        XCTAssertEqual(parsed.toolCalls.count, 1)
        XCTAssertEqual(parsed.toolCalls.first?.name, "log_workout")
        XCTAssertTrue(parsed.toolCalls.first?.argsJson.contains("Press banca") == true)

        // 5. Int16 LE PCM 24kHz -> 24kHz mono AND 48kHz stereo Float32 hardware playback conversion
        let fmt24k = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 24_000, channels: 1, interleaved: false))
        let converted = try XCTUnwrap(LiveVoiceCallProtocol.convertInt16PcmToFloat32Buffer(pcmData: pcmSampleBytes, format: fmt24k))
        XCTAssertEqual(converted.buffer.frameLength, 4)
        XCTAssertGreaterThan(converted.rms, 0.05)

        let fmt48kStereo = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 2, interleaved: false))
        let upsampled = try XCTUnwrap(LiveVoiceCallProtocol.convertInt16PcmToFloat32Buffer(pcmData: pcmSampleBytes, format: fmt48kStereo))
        XCTAssertEqual(upsampled.buffer.frameLength, 8, "24kHz -> 48kHz playback upsampling must double frame count for iOS VP-IO")
        XCTAssertEqual(upsampled.buffer.floatChannelData?[0][0] ?? 0, upsampled.buffer.floatChannelData?[1][0] ?? -1, accuracy: 0.0001)
        XCTAssertGreaterThan(upsampled.rms, 0.05)

        // 5b. Pure-Swift mic extractor & resampler (48kHz stereo & 8kHz HFP -> 16kHz Int16 mono PCM)
        let mic48kBuf = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: fmt48kStereo, frameCapacity: 480))
        mic48kBuf.frameLength = 480
        for i in 0..<480 {
            let s = Float(sin(2.0 * Double.pi * 440.0 * Double(i) / 48_000.0)) * 0.5
            mic48kBuf.floatChannelData?[0][i] = s
            mic48kBuf.floatChannelData?[1][i] = s
        }
        let extractedMono = LiveVoiceCallProtocol.extractMonoFloat32(from: mic48kBuf)
        XCTAssertEqual(extractedMono.count, 480)
        let down16k = LiveVoiceCallProtocol.resampleFloat32ToInt16Pcm16k(samples: extractedMono, sourceSampleRate: 48_000.0)
        XCTAssertEqual(down16k.pcm16k.count, 160 * 2, "480 frames @ 48kHz must downsample cleanly to 160 Int16 frames (320 bytes) @ 16kHz")
        XCTAssertGreaterThan(down16k.rms, 0.2)

        let up16k = LiveVoiceCallProtocol.resampleFloat32ToInt16Pcm16k(samples: Array(extractedMono.prefix(80)), sourceSampleRate: 8_000.0)
        XCTAssertEqual(up16k.pcm16k.count, 160 * 2, "80 frames @ 8kHz Bluetooth HFP must upsample cleanly to 160 Int16 frames @ 16kHz")

        // 5c. Model-aware greeting payload: realtimeInput.text on Gemini 3.x/4.x vs clientContent on Gemini 2.5
        let greet4 = LiveVoiceCallProtocol.buildClientGreetingMessage(prompt: "Hola", model: "gemini-4-live")
        XCTAssertEqual((greet4["realtimeInput"] as? [String: Any])?["text"] as? String, "Hola")
        let greet25 = LiveVoiceCallProtocol.buildClientGreetingMessage(prompt: "Hola", model: "gemini-2.5-flash-native-audio-preview-12-2025")
        XCTAssertNotNil(greet25["clientContent"])

        // 6. Persisting Live Call transcript into chat + thread history preserves applied actions
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v170_call_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))

        let sampleAction = CoachAppliedAction(
            id: "act_call_1",
            icon: "dumbbell.fill",
            badgeColorHex: 0x3BD671,
            title: "Entreno registrado",
            detail: "Press banca · 4×8"
        )
        store.appendLiveCallTranscriptToChat(
            entries: [
                LiveCallTranscriptEntry(id: "u1", isUser: true, text: "Registra press banca 4 por 8", timestampLabel: "19:10"),
                LiveCallTranscriptEntry(id: "a1", isUser: false, text: "Hecho, ya tienes el press banca guardado.", timestampLabel: "19:10", appliedActions: [sampleAction])
            ],
            modeLabel: "Gemini Live · gemini-4-live",
            durationSeconds: 74
        )
        XCTAssertEqual(store.coachMessages.count, 2)
        XCTAssertEqual(store.coachMessages[1].verdictTitle, "Llamada de voz (01:14)")
        XCTAssertEqual(store.coachMessages[1].modelUsed, "Gemini Live · gemini-4-live")
        XCTAssertEqual(store.coachMessages[1].appliedActions.first?.id, "act_call_1")
        XCTAssertEqual(store.coachThreads.first?.messages.count, 2)
    }

    @MainActor
    func testV175FullAuditFixesRegressionSuite() async throws {
        // 1. iCloud mergeSnapshots: WHOOP 5-min bin granularity + Coach thread message union + preferRemoteSettings
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v175_audit_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))

        var localSnap = store.buildPersistedSnapshot()
        var remoteSnap = store.buildPersistedSnapshot()
        let bin600 = WhoopBleFiveMinBin(minuteOfDay: 600, epochSec: 1_764_320_000, avgHrBpm: 62, minHrBpm: 58, maxHrBpm: 68, hrSampleCount: 280, isHistoricalAuthoritative: true)
        let bin605 = WhoopBleFiveMinBin(minuteOfDay: 605, epochSec: 1_764_320_300, avgHrBpm: 64, minHrBpm: 60, maxHrBpm: 70, hrSampleCount: 280, isHistoricalAuthoritative: true)
        localSnap.whoopSensorCacheByDate = ["2026-12-20": WhoopBleDailySensorCache(dateIso: "2026-12-20", deviceFamilyRaw: "whoop4", binsByMinute: [600: bin600], lastUpdatedEpoch: 1_764_320_100)]
        remoteSnap.whoopSensorCacheByDate = ["2026-12-20": WhoopBleDailySensorCache(dateIso: "2026-12-20", deviceFamilyRaw: "whoop4", binsByMinute: [605: bin605], lastUpdatedEpoch: 1_764_320_400)]

        let msgLocal = CoachChatMessage(id: "m_local", isUser: true, verdictTitle: nil, text: "Hola local", bullets: [], timestampLabel: "09:00", isSuggestionChip: false)
        let msgRemote = CoachChatMessage(id: "m_remote", isUser: false, verdictTitle: nil, text: "Hola remoto", bullets: [], timestampLabel: "09:01", isSuggestionChip: false)
        localSnap.coachThreads = [CoachChatThread(id: "th_shared", title: "Chat", dateIso: "2026-12-20", updatedAtLabel: "09:00", messages: [msgLocal])]
        remoteSnap.coachThreads = [CoachChatThread(id: "th_shared", title: "Chat", dateIso: "2026-12-20", updatedAtLabel: "09:01", messages: [msgRemote])]
        remoteSnap.isDarkMode = false
        remoteSnap.sleepGoalPct = 100

        let merged = ImprovingCloudBackupService.mergeSnapshots(local: localSnap, remote: remoteSnap, preferRemoteSettings: true)
        XCTAssertEqual(merged.whoopSensorCacheByDate?["2026-12-20"]?.binsByMinute.count, 2, "WHOOP 5-min bins from both devices must merge at bin granularity")
        XCTAssertEqual(Set(merged.coachThreads?.first(where: { $0.id == "th_shared" })?.messages.map(\.id) ?? []), Set(["m_local", "m_remote"]))
        XCTAssertEqual(merged.isDarkMode, false)
        XCTAssertEqual(merged.sleepGoalPct, 100)

        // 2. SpanishNutritionDatabase Tier A <100g saved-food scaling (e.g. 30g scoop = 120 kcal / 24g protein)
        let scoopSaved = SavedFoodLibraryItem(
            id: "fav_whey",
            kind: .favorite,
            emoji: "🥤",
            title: "Proteína Whey Isolate",
            kcal: 120,
            proteinG: 24,
            carbsG: 2,
            fatG: 1,
            qualityScore: 88
        )
        let rawScoop = MealIngredientItem.fromAbsoluteTotals(
            name: "Proteína Whey Isolate",
            grams: 30,
            kcal: 100,
            proteinG: 20,
            carbsG: 3,
            fatG: 1
        )
        let grounded = await SpanishNutritionDatabase.groundIngredients([rawScoop], savedFoods: [scoopSaved], allowNetwork: false)
        XCTAssertEqual(grounded.groundedCount, 1)
        XCTAssertEqual(grounded.items.first?.kcal, 120, "30g scoop must preserve full 120 kcal instead of dividing by 100g")
        XCTAssertEqual(grounded.items.first?.proteinG ?? 0, 24.0, accuracy: 0.2)

        // 3. Unified Caffeine: food meal + quick caffeine add via addNutrientAmount("cafeina")
        let todayIso = store.selectedDateIso
        let chocoMeal = NutritionMealItem(id: "meal_choco", title: "Tarta de chocolate", timeLabel: "13:30", kcal: 420, proteinG: 8, carbsG: 52, fatG: 20, qualityScore: 54, caffeineMg: 45)
        store.saveMeal(chocoMeal, for: todayIso)
        store.addNutrientAmount(key: "cafeina", amount: 80, dateIso: todayIso)
        XCTAssertEqual(store.totalCaffeineTodayMg, 125.0, accuracy: 0.5)
        XCTAssertEqual(store.mealsByDate[todayIso]?.count, 2, "Adding caffeine via NutrientDetailScreen must create a 0-kcal drink so timeline & total stay unified")

        // 4. Hidden Diario habits excluded from manualCompletedCount
        store.setJournalCheck(habitId: "caffeine", state: .yes)
        store.setJournalCheck(habitId: "creatine", state: .yes)
        let beforeHide = store.manualCompletedCount(for: todayIso)
        store.hiddenJournalHabitIds.insert("caffeine")
        let afterHide = store.manualCompletedCount(for: todayIso)
        XCTAssertEqual(afterHide, beforeHide - 1, "Hidden habits must not inflate manualCompletedCount")

        // 5. AppleIntelligenceCoachService compact summary prioritizes core baselines & newest 3 workouts
        let sampleCtx: [String: Any] = [
            "metricas_hoy": ["recuperacion_pct": 82, "sueno_duracion": "PENDIENTE_REGISTRO_SUENO", "vfc_ms": 74],
            "lineas_base_7d_30d": [
                "alcohol_dias": 0, "azucar_dias": 1, "cafeina_dias": 4, "calorias_media": 2100,
                "creatina_dias": 6, "estres_medio": 28, "fcr_media_7d": 51, "vfc_media_7d": 76
            ],
            "entrenamientos_ultimos_7d": [
                ["titulo": "Antiguo1", "duracion_min": 30],
                ["titulo": "Antiguo2", "duracion_min": 30],
                ["titulo": "Reciente3", "duracion_min": 45],
                ["titulo": "Reciente4", "duracion_min": 50],
                ["titulo": "MasNuevo5", "duracion_min": 60]
            ]
        ]
        let ctxData = try JSONSerialization.data(withJSONObject: sampleCtx)
        let ctxStr = String(data: ctxData, encoding: .utf8) ?? "{}"
        let compact = AppleIntelligenceCoachService.buildCompactBiometricSummary(from: ctxStr, userName: "Aitor")
        XCTAssertFalse(compact.contains("PENDIENTE_REGISTRO_SUENO"))
        XCTAssertTrue(compact.contains("vfc_media_7d=76"))
        XCTAssertTrue(compact.contains("fcr_media_7d=51"))
        XCTAssertTrue(compact.contains("MasNuevo5"))
        XCTAssertFalse(compact.contains("Antiguo1"))

        // 6. ShortcutsHealthSyncImporter: empty envelope guard, swimming before distance, basal rejection, meter conversion, Health Auto Export sleep units
        XCTAssertFalse(ShortcutsHealthSyncImporter.envelopeHasAnyContent(ShortcutsSyncEnvelope()))
        let haeJson = """
        {
          "data": {
            "metrics": [
              {"name": "swimming_distance", "units": "m", "data": [{"date": "2026-12-20 10:00:00 +0100", "qty": 1500}]},
              {"name": "resting_energy", "units": "kcal", "data": [{"date": "2026-12-20 12:00:00 +0100", "qty": 1700}]},
              {"name": "active_energy", "units": "kcal", "data": [{"date": "2026-12-20 12:00:00 +0100", "qty": 420}]},
              {"name": "walking_running_distance", "units": "500m", "data": [{"date": "2026-12-20 18:00:00 +0100", "qty": 500}]},
              {"name": "sleep_analysis", "units": "min", "data": [
                {"sleepStart": "2026-12-19 23:30:00 +0100", "sleepEnd": "2026-12-20 07:30:00 +0100", "deep": 12, "rem": 90, "core": 300, "awake": 10}
              ]}
            ]
          }
        }
        """
        let haeRes = ShortcutsHealthSyncImporter.parseRawText(haeJson)
        let haeDay = try XCTUnwrap(haeRes.days["2026-12-20"])
        XCTAssertEqual(haeDay.activeKcal ?? 0, 420, "Resting/basal energy must never contaminate activeKcal")
        XCTAssertEqual(haeDay.distanceKm ?? 0, 2.0, accuracy: 0.15, "1500m swim + 500m walk = 2.0 km")
        XCTAssertEqual((haeDay.sleepSession?.deepSeconds ?? 0) / 60, 12, "12 min with units='min' must stay 12 min, not 12 hours")

        // 7. WatchSnapshot complicationStateEquals ignores non-complication edits & compacted preserves endpoints
        var snapA = ImprovingWatchSnapshot.placeholder
        var snapB = snapA
        snapB.waterGlassesToday += 1
        snapB.checkedHabitIds.append("creatine")
        XCTAssertTrue(snapA.complicationStateEquals(snapB), "Water/habit toggles should not trigger unnecessary Watch WidgetKit reloads")
        snapB.recoveryPct = (snapA.recoveryPct ?? 50) - 5
        XCTAssertFalse(snapA.complicationStateEquals(snapB))

        var bigSnap = ImprovingWatchSnapshot.placeholder
        bigSnap.stressCurve24h = (0..<280).map { WatchSeriesPoint(minuteOfDay: $0 * 5, value: Double($0 % 100)) }
        let compacted = bigSnap.compacted(maxBytes: 12_000)
        XCTAssertEqual(compacted.stressCurve24h?.first?.minuteOfDay, 0)
        XCTAssertEqual(compacted.stressCurve24h?.last?.minuteOfDay, 279 * 5)
    }

    @MainActor
    func testV180Tier1AutonomicInsightsAndHideAiMessages() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v180_autonomic_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true

        // 1. Nocturnal HR Curve Morphology (Hammock pattern + Dip % + Silent Arousal + Restorative hours)
        let baseSleepStart: Int64 = 1_766_271_600 // 23:00
        var sleepHr: [TimedBiometricPoint] = []
        // 8h night sampled every 15 min (33 samples): starts 64 bpm, dips to 48 bpm around mid-night (hammock), gentle rise to 55 bpm, plus 1 silent spike at 03:00 (+16 bpm)
        for i in 0..<33 {
            let elapsedMin = i * 15
            let mod = (23 * 60 + elapsedMin) % 1440
            let t = Double(i) / 32.0
            var bpm = 48.0 + pow((t - 0.45) * 2.0, 2) * 14.0
            if i == 16 { bpm += 16.0 } // silent autonomic arousal spike
            sleepHr.append(TimedBiometricPoint(minuteOfDay: mod, value: bpm, epochSec: baseSleepStart + Int64(elapsedMin * 60)))
        }
        let sleepSess = SleepSessionDetail(
            startEpochSec: baseSleepStart,
            endEpochSec: baseSleepStart + 8 * 3600,
            startTimeLabel: "23:00",
            endTimeLabel: "07:00",
            efficiencyPct: 93,
            hrDipPct: 16.5,
            sleepHrSamples: sleepHr
        )
        let dayForNight = RealBiometricDaySummary(
            dateIso: "2026-12-22",
            restingHrBpm: 50.0,
            hrvMs: 74.0,
            asleepMinutes: 460,
            inBedMinutes: 480,
            sleepSession: sleepSess
        )
        let noc = try XCTUnwrap(AutonomicDeepInsightsEngine.computeNocturnalHrMorphology(
            daySummary: dayForNight,
            whoopNightBins: [],
            daytimeReferenceHrBpm: 68.0,
            personalRhrBaselineBpm: 50.0,
            personalHrvBaselineMs: 70.0
        ))
        XCTAssertEqual(noc.pattern, .hammock)
        XCTAssertEqual(noc.dipClass, .optimalDipper)
        XCTAssertGreaterThanOrEqual(noc.silentArousalsCount, 1)
        XCTAssertGreaterThan(noc.restorativeMinutes, 180)
        XCTAssertLessThanOrEqual(noc.restorativeMinutes, 460)

        // 2. Mental (Non-Metabolic) vs Physical Stress Separation (quiet peak vs workout/walking)
        var bins: [Int: WhoopBleFiveMinBin] = [:]
        // Calm morning 09:00..10:55 (62 bpm, quiet)
        for m in stride(from: 540, to: 660, by: 5) {
            bins[m] = WhoopBleFiveMinBin(minuteOfDay: m, epochSec: Int64(m * 60), avgHrBpm: 62, minHrBpm: 59, maxHrBpm: 65, hrSampleCount: 280, motionDeltaG: 0.008, stepDelta: 4)
        }
        // Quiet mental stress peak 11:00..11:30 (82 bpm, seated, 0 steps, minimal accel)
        for m in stride(from: 660, to: 690, by: 5) {
            bins[m] = WhoopBleFiveMinBin(minuteOfDay: m, epochSec: Int64(m * 60), avgHrBpm: 82, minHrBpm: 78, maxHrBpm: 88, hrSampleCount: 280, motionDeltaG: 0.006, stepDelta: 2)
        }
        // Physical walking/workout 18:00..18:45 (128 bpm, high steps & motion)
        for m in stride(from: 1080, to: 1125, by: 5) {
            bins[m] = WhoopBleFiveMinBin(minuteOfDay: m, epochSec: Int64(m * 60), avgHrBpm: 128, minHrBpm: 115, maxHrBpm: 142, hrSampleCount: 280, motionDeltaG: 0.14, stepDelta: 140)
        }
        let cache = WhoopBleDailySensorCache(dateIso: "2026-12-22", deviceFamilyRaw: "whoop4", binsByMinute: bins, lastUpdatedEpoch: 1_766_350_000)
        let coffee = NutritionMealItem(id: "c1", title: "Espresso", timeLabel: "10:30", kcal: 5, proteinG: 0, carbsG: 0, fatG: 0, qualityScore: 80, caffeineMg: 100)
        let mp = AutonomicDeepInsightsEngine.computeMentalPhysicalStress(
            daySummary: dayForNight,
            watchRaw: nil,
            whoopCache: cache,
            personalRhrBpm: 50.0,
            personalHrvMs: 70.0,
            sleepWindowMinutes: 0...420,
            workoutRanges: [1080...1125],
            meals: [coffee]
        )
        XCTAssertTrue(mp.hasData)
        XCTAssertEqual(mp.mentalStressMinutes, 30)
        XCTAssertEqual(mp.physicalLoadMinutes, 45)
        XCTAssertEqual(mp.peaks.count, 1)
        XCTAssertTrue(mp.peaks.first?.contextHint?.contains("cafeína") == true)

        // 3. HRV Stability (CV% 7d) + False-Green Parasympathetic Saturation Detector
        let anchorDate = store.isoFormatter.date(from: "2026-12-22")!
        var hist: [String: RealBiometricDaySummary] = [:]
        for offset in 1..<25 {
            let dt = Calendar.current.date(byAdding: .day, value: -offset, to: anchorDate)!
            let iso = store.isoFormatter.string(from: dt)
            hist[iso] = RealBiometricDaySummary(dateIso: iso, restingHrBpm: 52.0, hrvMs: 62.0 + Double(offset % 4) * 2.0, strainPct: offset <= 3 ? 78 : 45)
        }
        // Today jumps sharply to 108 ms under heavy 3-day strain -> possible parasympathetic saturation (false green)
        hist["2026-12-22"] = RealBiometricDaySummary(dateIso: "2026-12-22", restingHrBpm: 50.0, hrvMs: 108.0, strainPct: 75)
        let heavyLoad = TrainingLoadAnalysis(tab: .cardio, currentLoad: 78, currentState: .overtraining, optimalLow: 40, optimalHigh: 65, gaugeMax: 100, points: [], breakdown: [], hasAnyData: true, chronicLoad: 52)
        let satReport = AutonomicDeepInsightsEngine.computeHrvStabilityAndPeak(
            history: hist,
            anchorDate: anchorDate,
            cardioLoad: heavyLoad,
            overtraining: nil
        )
        XCTAssertTrue(satReport.hasEnoughDataForCv)
        XCTAssertTrue(satReport.isPossibleParasympatheticSaturation, "Extreme HRV spike under heavy acute load must flag possible false green")
        XCTAssertEqual(satReport.readinessState, .possibleFalseGreenSaturation)

        // 4. Hide AI Messages setting keeps AI enabled while suppressing embedded cards + Coach JSON includes all 3 blocks
        store.realHistory = hist
        store.realHistory["2026-12-22"] = dayForNight
        store.whoopSensorCacheByDate["2026-12-22"] = cache
        store.selectDate(anchorDate)

        XCTAssertTrue(store.isAIEnabled)
        XCTAssertTrue(store.shouldShowEmbeddedAiMessages)
        store.setHideAiMessages(true)
        XCTAssertTrue(store.isAIEnabled, "Hiding embedded AI messages must NOT disable Coach AI")
        XCTAssertFalse(store.shouldShowEmbeddedAiMessages)
        XCTAssertTrue(store.isCoachingMessageDismissed(for: .hoy))
        XCTAssertTrue(store.isCoachingMessageDismissed(for: .recuperacion))

        let ctxJson = store.buildBiometricContextJson().json
        XCTAssertTrue(ctxJson.contains("curva_fc_nocturna_sueno_restaurador"))
        XCTAssertTrue(ctxJson.contains("estres_mental_vs_fisico_hoy"))
        XCTAssertTrue(ctxJson.contains("estabilidad_vfc_y_pico"))

        // 5. HomeLayoutPreferences defaults `.mentalPhysicalStress` hidden until activated in "Editar Inicio"
        let defaultLayout = HomeLayoutPreferences()
        XCTAssertFalse(defaultLayout.isSectionVisible(.mentalPhysicalStress))
        XCTAssertTrue(defaultLayout.isSectionVisible(.stressEnergy))
    }

    @MainActor
    func testV190JournalCatalogAutoTrackBiologyAndAiTwin() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v190_journal_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true

        // 1. Complete 15-section catalog with new items unselected by default
        XCTAssertGreaterThanOrEqual(JournalCatalog.allItems.count, 175)
        XCTAssertEqual(JournalSectionKind.allCases.count, 15)
        let z2Item = try XCTUnwrap(JournalCatalog.byId["zone2_cardio"])
        let saunaItem = try XCTUnwrap(JournalCatalog.byId["sauna"])
        XCTAssertFalse(store.isJournalCatalogItemActive(z2Item), "Extra catalog habits must start unselected until enabled by user or AI")
        XCTAssertFalse(store.isJournalCatalogItemActive(saunaItem))
        XCTAssertTrue(z2Item.supportsAutoTrack)

        // 2. Enabling Zone 2 cardio auto-tracks from real Z2 minutes AND yields to explicit manual/AI override
        store.setJournalCatalogItemActive(z2Item, active: true)
        XCTAssertTrue(store.isJournalCatalogItemActive(z2Item))
        let iso = store.selectedDateIso
        store.realHistory[iso] = RealBiometricDaySummary(
            dateIso: iso,
            restingHrBpm: 50.0,
            hrvMs: 72.0,
            stepsCount: 11200,
            hrZoneMinutes: [6, 26, 8, 2, 0]
        )
        let autoEval = store.effectiveJournalHabitState(id: "zone2_cardio", for: iso)
        XCTAssertEqual(autoEval.state, .yes)
        XCTAssertTrue(autoEval.isAuto)

        // Manual or Coach IA override always takes precedence over automatic detection
        store.setJournalCheck(habitId: "zone2_cardio", state: .no, for: iso)
        let overrideEval = store.effectiveJournalHabitState(id: "zone2_cardio", for: iso)
        XCTAssertEqual(overrideEval.state, .no)
        XCTAssertFalse(overrideEval.isAuto)

        // 3. Fuzzy resolution for Coach IA & Persistence round-trip of enabledExtraJournalHabitIds
        XCTAssertEqual(JournalCatalog.fuzzyMatch(query: "zona 2")?.id, "zone2_cardio")
        XCTAssertEqual(JournalCatalog.fuzzyMatch(query: "sauna")?.id, "sauna")
        store.setJournalCatalogItemActive(saunaItem, active: true)
        let snap = store.buildPersistedSnapshot()
        XCTAssertTrue(snap.enabledExtraJournalHabitIds?.contains("sauna") == true)
        XCTAssertTrue(snap.enabledExtraJournalHabitIds?.contains("zone2_cardio") == true)

        // 4. Coach AI JSON carries personal physiological twin context + BioLongevityMetricKind covers Steps & Sleep Consistency
        let ctxJson = store.buildBiometricContextJson().json
        XCTAssertTrue(ctxJson.contains("gemelo_fisiologico_personal"))
        XCTAssertEqual(BioLongevityMetricKind.allCases.count, 2)
    }

    @MainActor
    func testV191AnchoredMetricCalendarBuilderAndPresentation() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v191_cal_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true

        let cal = MetricCalendarGridBuilder.mondayFirstCalendar()
        let dec23 = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12)))
        let dec1 = try XCTUnwrap(cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 12)))

        store.realHistory["2026-12-23"] = RealBiometricDaySummary(
            dateIso: "2026-12-23",
            restingHrBpm: 50.0,
            hrvMs: 76.0,
            asleepMinutes: 460,
            sleepPct: 86,
            strainPct: 54,
            recoveryPct: 82,
            stressScore: 28,
            energyBankPercent: 72,
            energySamples5m: [
                TimedBiometricPoint(minuteOfDay: 420, value: 94.0),
                TimedBiometricPoint(minuteOfDay: 720, value: 72.0)
            ]
        )
        store.mealsByDate["2026-12-23"] = [
            NutritionMealItem(
                id: "m1",
                title: "Salmón con quinoa",
                timeLabel: "14:00",
                kcal: 640,
                proteinG: 44,
                carbsG: 52,
                fatG: 24,
                qualityScore: 88
            )
        ]

        // 1. Dec 2026 Monday-first alignment: Dec 1 is Tuesday -> 1 leading placeholder + 31 days + 3 trailing placeholders = 35 cells
        let cells = MetricCalendarGridBuilder.buildMonthCells(
            monthStart: dec1,
            selectedDateIso: "2026-12-23",
            store: store,
            now: dec23
        )
        XCTAssertEqual(cells.count, 35)
        if case .placeholder = cells[0] { } else { XCTFail("Dec 1, 2026 is Tuesday so Monday slot 0 must be placeholder") }
        if case .placeholder = cells[34] { } else { XCTFail("Trailing slot 34 must be placeholder") }

        let dayCells: [MetricCalendarDaySnapshot] = cells.compactMap {
            if case .day(let d) = $0 { return d }
            return nil
        }
        XCTAssertEqual(dayCells.count, 31)

        // 2. Real metrics on Dec 23 populate all 6 calendar tabs accurately (including peak vs current energy)
        let d23 = try XCTUnwrap(dayCells.first(where: { $0.dateIso == "2026-12-23" }))
        XCTAssertTrue(d23.isToday)
        XCTAssertTrue(d23.isSelected)
        XCTAssertFalse(d23.isFuture)
        XCTAssertEqual(d23.strainPct, 54)
        XCTAssertEqual(d23.recoveryPct, 82)
        XCTAssertEqual(d23.sleepPct, 86)
        XCTAssertEqual(d23.stressScore, 28)
        XCTAssertEqual(d23.energyCurrentPct, 72)
        XCTAssertEqual(d23.energyPeakPct, 94)
        XCTAssertEqual(d23.nutritionScore, 88)

        // 3. Future days (Dec 24..31) stay strictly empty with zero fabricated metrics
        let d24 = try XCTUnwrap(dayCells.first(where: { $0.dateIso == "2026-12-24" }))
        XCTAssertTrue(d24.isFuture)
        XCTAssertNil(d24.recoveryPct)
        XCTAssertNil(d24.strainPct)
        XCTAssertNil(d24.sleepPct)
        XCTAssertNil(d24.stressScore)
        XCTAssertNil(d24.energyCurrentPct)
        XCTAssertNil(d24.nutritionScore)

        // 4. Presentation lifecycle & ID-guarded dismiss
        XCTAssertEqual(MetricCalendarTab.allCases.count, 6)
        store.openMetricCalendar(from: CGRect(x: 16, y: 62, width: 38, height: 38), preferredTab: .strain)
        let firstId = try XCTUnwrap(store.metricCalendarPresentation?.id)
        XCTAssertEqual(store.metricCalendarPresentation?.preferredTab, .strain)
        store.clearMetricCalendarPresentationIfMatching(UUID())
        XCTAssertNotNil(store.metricCalendarPresentation, "Stale dismiss ID must not clear active calendar")
        store.clearMetricCalendarPresentationIfMatching(firstId)
        XCTAssertNil(store.metricCalendarPresentation)
    }

    @MainActor
    func testV192SixFixesAndExpandedJournalAutoTrack() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v192_fixes_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true

        let iso = store.selectedDateIso

        // 1. Catalog exposes 65+ real auto-trackable habits & setJournalCatalogItemActive bumps journalDomainRevision
        XCTAssertGreaterThanOrEqual(JournalCatalog.autoTrackableItems.count, 65)
        let prevRev = store.journalDomainRevision
        let z2 = try XCTUnwrap(JournalCatalog.byId["zone2_cardio"])
        store.setJournalCatalogItemActive(z2, active: true)
        XCTAssertGreaterThan(store.journalDomainRevision, prevRev)

        // 2. Explicit .unset override clears an AUTO habit to neutral (does NOT snap back to .yes AUTO!)
        store.realHistory[iso] = RealBiometricDaySummary(
            dateIso: iso,
            restingHrBpm: 50.0,
            hrvMs: 74.0,
            wristTempDeltaC: 1.15,
            hrZoneMinutes: [4, 28, 6, 0, 0],
            workouts: [
                EffortEventItem(
                    id: "wk_leg",
                    title: "Pierna hipertrofia",
                    timeRange: "10:00 - 10:50",
                    durationMin: 50,
                    avgHrBpm: 132,
                    strainScore: 12.0,
                    strainPct: 48,
                    categoryLabel: "Fuerza",
                    kcal: 360,
                    totalSets: 14,
                    targetMuscles: ["Cuádriceps", "Glúteos"]
                ),
                EffortEventItem(
                    id: "wk_walk",
                    title: "Paseo ligero",
                    timeRange: "14:40 - 15:05",
                    durationMin: 25,
                    avgHrBpm: 98,
                    strainScore: 4.0,
                    strainPct: 12,
                    categoryLabel: "Caminar",
                    kcal: 110
                )
            ]
        )
        XCTAssertEqual(store.effectiveJournalHabitState(id: "zone2_cardio", for: iso).state, .yes)
        XCTAssertTrue(store.effectiveJournalHabitState(id: "zone2_cardio", for: iso).isAuto)
        store.setJournalCheck(habitId: "zone2_cardio", state: .unset, for: iso)
        XCTAssertEqual(store.effectiveJournalHabitState(id: "zone2_cardio", for: iso).state, .unset)
        XCTAssertFalse(store.effectiveJournalHabitState(id: "zone2_cardio", for: iso).isAuto)

        // 3. Expanded real Nutrition / Workout / Fever / Alarm auto-tracking
        store.mealsByDate[iso] = [
            NutritionMealItem(
                id: "m_auto_1",
                title: "Salmón con ensalada y batido whey",
                timeLabel: "14:00",
                kcal: 720,
                proteinG: 54,
                carbsG: 32,
                fatG: 26,
                qualityScore: 90,
                caffeineMg: 80,
                qualityFactors: NutritionQualityFactors(vegetables: 1.0, omega3: 1.0)
            )
        ]
        XCTAssertEqual(store.effectiveJournalHabitState(id: "caffeine", for: iso).state, .yes)
        XCTAssertTrue(store.effectiveJournalHabitState(id: "caffeine", for: iso).isAuto)
        XCTAssertEqual(store.effectiveJournalHabitState(id: "fatty_fish", for: iso).state, .yes)
        XCTAssertEqual(store.effectiveJournalHabitState(id: "veggie_servings", for: iso).state, .yes)
        XCTAssertEqual(store.effectiveJournalHabitState(id: "protein_powder", for: iso).state, .yes)
        XCTAssertEqual(store.effectiveJournalHabitState(id: "heavy_leg_day", for: iso).state, .yes)
        XCTAssertEqual(store.effectiveJournalHabitState(id: "post_meal_walk", for: iso).state, .yes)
        XCTAssertEqual(store.effectiveJournalHabitState(id: "fever", for: iso).state, .yes)

        // 4. slept_in does NOT falsely fire against default 07:30 alarm when user has no alarm configured & < 4 nights history
        XCTAssertEqual(store.effectiveJournalHabitState(id: "slept_in", for: iso).state, .unset)

        // 5. 1-tap Activate All AUTO turns on every auto-trackable habit cleanly
        store.setAllAutoTrackableJournalHabitsActive(true)
        XCTAssertTrue(JournalCatalog.autoTrackableItems.allSatisfy { store.isJournalCatalogItemActive($0) })
    }

    @MainActor
    func testV193LaunchWatchdogPerformanceAndCrashGuards() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v193_launch_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("store.json"))
        store.hasImportedOrPairedRealData = true
        store.setAllAutoTrackableJournalHabitsActive(true)

        // Populate 90 days of history and verify scanning 365 carousel days stays well below watchdog budget
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        for back in 0..<90 {
            if let dt = cal.date(byAdding: .day, value: -back, to: today) {
                let k = store.isoFormatter.string(from: dt)
                store.realHistory[k] = RealBiometricDaySummary(
                    dateIso: k,
                    restingHrBpm: 51.0,
                    hrvMs: 72.0,
                    asleepMinutes: 440,
                    sleepPct: 84,
                    strainPct: 48,
                    recoveryPct: 79,
                    stepsCount: 9500,
                    hrZoneMinutes: [10, 24, 6, 0, 0]
                )
            }
        }

        let t0 = CFAbsoluteTimeGetCurrent()
        for back in 0..<365 {
            if let dt = cal.date(byAdding: .day, value: -back, to: today) {
                _ = store.manualCompletedCount(for: store.isoFormatter.string(from: dt))
            }
        }
        let elapsedSec = CFAbsoluteTimeGetCurrent() - t0
        XCTAssertLessThan(elapsedSec, 2.0, "365-day Diario carousel scan must stay well under iOS launch watchdog budget (actual: \(elapsedSec)s)")

        // Sparse boundary HR samples in nocturnal curve must never yield greatestFiniteMagnitude nadirHr
        let baseEp: Int64 = 1_764_547_200
        let edgeOnlySamples: [TimedBiometricPoint] = [
            TimedBiometricPoint(minuteOfDay: 0, value: 58, epochSec: baseEp),
            TimedBiometricPoint(minuteOfDay: 2, value: 56, epochSec: baseEp + 120),
            TimedBiometricPoint(minuteOfDay: 4, value: 55, epochSec: baseEp + 240),
            TimedBiometricPoint(minuteOfDay: 356, value: 54, epochSec: baseEp + 356 * 60),
            TimedBiometricPoint(minuteOfDay: 358, value: 56, epochSec: baseEp + 358 * 60),
            TimedBiometricPoint(minuteOfDay: 360, value: 59, epochSec: baseEp + 360 * 60)
        ]
        let edgeDay = RealBiometricDaySummary(
            dateIso: "2026-12-23",
            restingHrBpm: 54.0,
            asleepMinutes: 360,
            sleepSession: SleepSessionDetail(
                startEpochSec: baseEp,
                endEpochSec: baseEp + 360 * 60,
                sleepHrSamples: edgeOnlySamples
            )
        )
        let report = AutonomicDeepInsightsEngine.computeNocturnalHrMorphology(
            daySummary: edgeDay,
            whoopNightBins: [],
            daytimeReferenceHrBpm: 72.0,
            personalRhrBaselineBpm: 54.0,
            personalHrvBaselineMs: 70.0
        )
        XCTAssertNotNil(report)
        if let r = report {
            XCTAssertTrue(r.nadirHrBpm.isFinite && r.nadirHrBpm < 200.0)
        }
    }

    @MainActor
    func testDualModeContinuousDailyEffortWithoutWorkoutsAndHelioMultiServiceDiscovery() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let iso = "2026-12-25"
        let day = try XCTUnwrap(AppFormatters.parseIsoDay(iso, calendar: cal))
        let dayStart = Int64(cal.startOfDay(for: day).timeIntervalSince1970)

        // 1. Dual Mode WHOOP-worn daytime bins (no logged workouts, Watch off/no activeKcal) MUST build real continuous Effort > 0%
        var binsByMinute: [Int: WhoopBleFiveMinBin] = [:]
        // 3 hours of light awake walking/errands (09:00..12:00) -> HR 88..105 bpm (below Z1), moderate motion 0.14g
        for binIdx in 0..<36 {
            let mod = 9 * 60 + binIdx * 5
            let ep = dayStart + Int64(mod * 60)
            let bpm = 92.0 + Double(binIdx % 5) * 3.0
            binsByMinute[mod] = WhoopBleFiveMinBin(
                minuteOfDay: mod,
                epochSec: ep,
                avgHrBpm: bpm,
                minHrBpm: bpm - 4,
                maxHrBpm: bpm + 6,
                hrSampleCount: 300,
                rmssdMs: nil,
                rrBeatCount: 0,
                motionDeltaG: 0.14,
                stepDelta: 220,
                skinTempRawMedian: nil,
                hrBpm5HistogramSec: [Int(bpm / 5) * 5: 300],
                minuteHrValues: [0: bpm, 1: bpm, 2: bpm, 3: bpm, 4: bpm],
                offWristSec: 0,
                meanSignalQuality: 400
            )
        }
        let whoopCache: [String: WhoopBleDailySensorCache] = [
            iso: WhoopBleDailySensorCache(
                dateIso: iso,
                deviceFamilyRaw: "whoop5",
                binsByMinute: binsByMinute,
                lastUpdatedEpoch: dayStart + 12 * 3600
            )
        ]
        let cfg = DualSensorFusionEngine.ReconcileConfig(
            profile: UserPhysiologyProfile(),
            fusionMode: .autoBestOfBoth,
            hrvMethod: .bevel,
            calendar: cal,
            nowEpoch: Double(dayStart + 13 * 3600)
        )
        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [:],
            whoopCacheByDate: whoopCache,
            existingHistory: [:],
            config: cfg
        )
        let fusedDay = try XCTUnwrap(reconciled[iso])
        XCTAssertTrue(fusedDay.workouts.isEmpty)
        XCTAssertGreaterThan(fusedDay.activeKcal ?? 0, 150, "Watch-off WHOOP daytime movement must yield real passive activeKcal")
        XCTAssertGreaterThan(fusedDay.strainPct ?? 0, 0, "Dual Mode daily Effort must rise continuously throughout the day without workouts")
        XCTAssertLessThan(fusedDay.strainPct ?? 100, 35, "Moderate walking NEAT must stay realistic and never over-inflate")

        // 2. Zero double-counting when Apple Watch ALREADY recorded activeKcal buckets on the exact same bins
        var watchBuckets: [Int: Double] = [:]
        for binIdx in 0..<36 {
            let bucket5 = (9 * 60 + binIdx * 5) / 5
            watchBuckets[bucket5] = 8.0
        }
        let watchOffNeat = DualSensorFusionEngine.estimateWhoopWatchOffActiveKcal(
            dayBins: Array(binsByMinute.values),
            sleepSpan: nil,
            workoutSpans: [],
            watchActiveKcalBuckets5m: watchBuckets,
            watchCoveredHrBins: [],
            rhrRef: 54.0,
            maxHr: 192.0,
            profile: UserPhysiologyProfile()
        )
        XCTAssertEqual(watchOffNeat, 0, "WHOOP Watch-off NEAT must be strictly 0 on bins already covered by Apple Watch activeEnergyBurned")

        // 3. Amazfit Helio Strap multi-service discovery classifier (0xFEE0/0xFEE1, SIG 0x0157, WHOOP exclusion, saved UUID match)
        let huamiMfgData = Data([0x57, 0x01, 0x02, 0x10]) // LE 0x0157 = Anhui Huami
        XCTAssertTrue(HelioStrapBleClassifier.isHuamiManufacturerData(huamiMfgData))
        XCTAssertTrue(HelioStrapBleClassifier.isLikelyHelioOrAmazfit(
            name: nil,
            serviceUUIDs: [CBUUID(string: "FEE0")],
            manufacturerData: nil
        ))
        XCTAssertTrue(HelioStrapBleClassifier.shouldIncludeDiscoveredPeripheral(
            name: nil,
            serviceUUIDs: [],
            manufacturerData: huamiMfgData,
            isSavedMatch: false
        ))
        XCTAssertFalse(HelioStrapBleClassifier.shouldIncludeDiscoveredPeripheral(
            name: "WHOOP 4B12345",
            serviceUUIDs: [CBUUID(string: "180D")],
            manufacturerData: nil,
            isSavedMatch: false
        ))
        XCTAssertTrue(HelioStrapBleClassifier.shouldIncludeDiscoveredPeripheral(
            name: nil,
            serviceUUIDs: [],
            manufacturerData: nil,
            isSavedMatch: true
        ))
        XCTAssertEqual(HelioStrapBleClassifier.extractValidRrIntervals(rrStandardMs: [], rrRawTicks: [812, 830]), [812, 830])

        // 4. Simultaneous Apple Watch + Amazfit Helio Strap workout deduplication heals missing calories without doubling Effort
        let tStart = Date(timeIntervalSince1970: Double(dayStart + 10 * 3600))
        let tEnd = tStart.addingTimeInterval(45 * 60)
        let watchRun = WorkoutSummary(
            id: UUID(),
            activityType: .running,
            name: "Carrera al aire libre",
            categoryLabel: "Carrera",
            sfSymbol: "figure.run",
            startDate: tStart,
            endDate: tEnd,
            durationMinutes: 45,
            activeCalories: 0, // Suppose active calories were missing on Watch record
            avgHeartRate: 152,
            minHeartRate: 118,
            maxHeartRate: 174,
            distanceKm: 7.5,
            sourceName: "Apple Watch",
            hrSamples: [
                TimedHealthSample(date: tStart, value: 120),
                TimedHealthSample(date: tStart.addingTimeInterval(600), value: 155),
                TimedHealthSample(date: tStart.addingTimeInterval(1800), value: 174),
                TimedHealthSample(date: tEnd, value: 145)
            ]
        )
        let helioRun = WorkoutSummary(
            id: UUID(),
            activityType: .running,
            name: "Carrera al aire libre",
            categoryLabel: "Carrera",
            sfSymbol: "figure.run",
            startDate: tStart.addingTimeInterval(60),
            endDate: tEnd.addingTimeInterval(-30),
            durationMinutes: 43,
            activeCalories: 465,
            avgHeartRate: 151,
            maxHeartRate: 172,
            sourceName: "Amazfit Helio Strap"
        )
        let separateHelioStrength = WorkoutSummary(
            id: UUID(),
            activityType: .traditionalStrengthTraining,
            name: "Entrenamiento de fuerza tradicional",
            categoryLabel: "Fuerza",
            sfSymbol: "figure.strengthtraining.traditional",
            startDate: tStart.addingTimeInterval(6 * 3600),
            endDate: tStart.addingTimeInterval(7 * 3600),
            durationMinutes: 60,
            activeCalories: 310,
            avgHeartRate: 118,
            maxHeartRate: 148,
            isStrength: true,
            sourceName: "Amazfit Helio Strap"
        )
        let deduped = HealthKitReader.deduplicateSimultaneousWorkouts([watchRun, helioRun, separateHelioStrength])
        XCTAssertEqual(deduped.count, 2, "Overlapping Watch + Helio run must collapse into 1 while separate afternoon workout stays intact")
        XCTAssertEqual(deduped[0].id, watchRun.id, "Richer Apple Watch run should stay primary")
        XCTAssertEqual(deduped[0].activeCalories, 465, "Missing activeCalories must be healed from overlapping Helio workout")
        XCTAssertEqual(deduped[1].id, separateHelioStrength.id)

        // 5. Helio-only intraday HR MUST NOT trick wear detection into reporting Apple Watch as `.worn`
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("helio_wear_check_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let store = ImprovingStore(persistenceURL: tmpDir.appendingPathComponent("state.json"))
        let nowDate = Date()
        let todayIso = store.isoFormatter.string(from: nowDate)
        let nowEp = nowDate.timeIntervalSince1970
        store.watchRawByDate[todayIso] = WatchRawDaySnapshot(
            dateIso: todayIso,
            capturedAtEpoch: nowEp,
            intradayHr5m: [TimedBiometricPoint(minuteOfDay: 600, value: 68.0, epochSec: Int64(nowEp - 120))],
            latestWatchWearEpoch: nil,
            latestHelioHealthKitEpoch: nowEp - 120,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        store.healthKitAuthorized = true
        store.evaluateAutoSensorFusionModeIfNeeded(now: nowDate, force: true)
        XCTAssertNotEqual(store.currentSensorWearSnapshot.watchStatus, .worn, "Fresh Helio Strap HR must NEVER falsely mark Apple Watch as worn")
    }

    func testHelioLogNormalRmssdBaselineIsolationAndSmartLightSleepAlarm() {
        // 1. MAD-protected log-normal geometric mean rejects ectopic spikes while preserving single Zepp summary
        let cleanGeo = HealthKitReader.aggregateLogNormalGeometricMean([58.0, 60.0, 61.0, 62.0, 220.0]) ?? 0.0
        XCTAssertEqual(cleanGeo, 60.23, accuracy: 0.6, "MAD outlier filter must reject 220 ms artifact and compute log-normal geometric mean")
        XCTAssertEqual(HealthKitReader.aggregateLogNormalGeometricMean([74.0]) ?? 0.0, 74.0, accuracy: 0.01)

        // 2. Strictly isolated `priorLnHrvHelio` RMSSD pool must NEVER be skewed by prior Apple Watch SDNN (1.18x) nights
        let cal = Calendar(identifier: .gregorian)
        let baseDate = cal.date(from: DateComponents(year: 2026, month: 4, day: 1, hour: 12))!
        var watchRaw: [String: WatchRawDaySnapshot] = [:]
        for offset in 0..<10 {
            let dt = cal.date(byAdding: .day, value: offset, to: baseDate)!
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            watchRaw[iso] = WatchRawDaySnapshot(
                dateIso: iso,
                capturedAtEpoch: dt.timeIntervalSince1970,
                asleepMinutes: 450,
                inBedMinutes: 470,
                hrvMs: 98.0,
                hrvMethodLabel: "SDNN (Apple Salud)",
                hrvSampleCount: 5,
                restingHrBpm: 54.0,
                latestWatchWearEpoch: dt.timeIntervalSince1970,
                primaryWearableSourceLabel: "Apple Watch"
            )
        }
        var lastHelioIso = ""
        for offset in 10..<17 {
            let dt = cal.date(byAdding: .day, value: offset, to: baseDate)!
            let iso = AppFormatters.isoDayString(from: dt, calendar: cal)
            lastHelioIso = iso
            watchRaw[iso] = WatchRawDaySnapshot(
                dateIso: iso,
                capturedAtEpoch: dt.timeIntervalSince1970,
                asleepMinutes: 455,
                inBedMinutes: 475,
                hrvMs: 56.0,
                hrvMethodLabel: "RMSSD · Helio Strap (Zepp)",
                hrvSampleCount: 1,
                restingHrBpm: 54.0,
                latestHelioHealthKitEpoch: dt.timeIntervalSince1970,
                primaryWearableSourceLabel: "Amazfit Helio Strap"
            )
        }
        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: watchRaw,
            whoopCacheByDate: [:],
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: UserPhysiologyProfile(),
                fusionMode: .autoBestOfBoth,
                hrvMethod: .bevel,
                calendar: cal,
                nowEpoch: cal.date(byAdding: .day, value: 18, to: baseDate)!.timeIntervalSince1970
            )
        )
        let helioDay = reconciled[lastHelioIso]
        XCTAssertNotNil(helioDay)
        XCTAssertEqual(helioDay?.hrvMethodLabel, "RMSSD · Helio Strap (Zepp)")
        // At exact personal Helio baseline (56 ms vs 6 prior Helio nights at 56 ms), Recovery must be ~63% (NOT crushed by Watch 98 ms SDNN!)
        XCTAssertGreaterThanOrEqual(helioDay?.recoveryPct ?? 0, 52, "Isolated Helio RMSSD baseline must keep Recovery near baseline (~63%) instead of comparing against Watch SDNN")
        XCTAssertLessThanOrEqual(helioDay?.recoveryPct ?? 100, 78)

        // 3. Helio BLE HR-only Smart Light-Sleep Alarm detector
        let wakeTarget = cal.date(from: DateComponents(year: 2026, month: 4, day: 20, hour: 7, minute: 0))!
        let windowStart = wakeTarget.addingTimeInterval(-30 * 60) // 06:30
        let cfg = WatchSmartAlarmConfig(
            enabled: true,
            targetHour: 7,
            targetMinute: 0,
            windowMinutes: 30,
            mode: .lightSleep,
            hapticProfile: .gentleRamp,
            weekdays: [],
            snoozeMinutes: 9,
            sleepNeedMinutes: 450,
            backupSoundEnabled: true
        )
        let sched = SmartAlarmWindowSchedule(
            sessionStartDate: windowStart,
            windowStartDate: windowStart,
            targetWakeDate: wakeTarget,
            effectiveWindowMinutes: 30,
            withinWatch36hHorizon: true
        )
        var det = SmartSleepPhaseDetector(config: cfg, schedule: sched, baselineSleepingHrBpm: 54.0)
        det.ingestPreWindowNocturnalHrSamples([48.0, 49.0, 50.0, 50.0, 51.0, 52.0, 54.0])
        XCTAssertLessThanOrEqual(det.baselineSleepingHrBpm, 50.5, "30th percentile deep-sleep HR floor should lock near ~49–50 bpm")

        // Before wake window: never trigger even on HR bump
        let preEval = det.evaluateHeartRateOnly(now: windowStart.addingTimeInterval(-600), recentHrBpm: 62.0, hrSampleAgeSeconds: 0)
        XCTAssertFalse(preEval.shouldTrigger)

        // Early window in deep sleep: do not trigger
        let deepEval = det.evaluateHeartRateOnly(now: windowStart.addingTimeInterval(300), recentHrBpm: 50.0, hrSampleAgeSeconds: 0)
        XCTAssertFalse(deepEval.shouldTrigger)

        // Early-mid window (progress = 0.40 < 0.60): requires 2 consecutive elevated light-sleep HR epochs
        let riseTime = windowStart.addingTimeInterval(12 * 60) // 06:42
        let firstRise = det.evaluateHeartRateOnly(now: riseTime, recentHrBpm: 59.0, hrSampleAgeSeconds: 0)
        XCTAssertFalse(firstRise.shouldTrigger, "Early window must enforce 2-epoch hysteresis against single-beat spikes")
        let secondRise = det.evaluateHeartRateOnly(now: riseTime.addingTimeInterval(15), recentHrBpm: 59.0, hrSampleAgeSeconds: 0)
        XCTAssertTrue(secondRise.shouldTrigger)
        XCTAssertEqual(secondRise.reason, .lightSleepMotionAndHr)

        // Guaranteed hard deadline even if HR stays at deep-sleep floor
        var deadlineDet = SmartSleepPhaseDetector(config: cfg, schedule: sched, baselineSleepingHrBpm: 50.0)
        let hardEval = deadlineDet.evaluateHeartRateOnly(now: wakeTarget, recentHrBpm: 49.0, hrSampleAgeSeconds: 0)
        XCTAssertTrue(hardEval.shouldTrigger)
        XCTAssertEqual(hardEval.reason, .hardDeadline)

        // 4. MorningBiometricLock MUST upgrade automatically when Zepp/Helio later syncs more overnight HRV readings (3 -> 10)
        //    and preserve "Amazfit Helio Strap" attribution on sleepSpo2Samples & sleepHrvSamples!
        let nightDate = cal.date(from: DateComponents(year: 2026, month: 4, day: 21, hour: 8, minute: 0))!
        let nightIso = AppFormatters.isoDayString(from: nightDate, calendar: cal)
        let sEp = Int64(nightDate.addingTimeInterval(-7.5 * 3600).timeIntervalSince1970)
        let eEp = Int64(nightDate.timeIntervalSince1970)
        let earlyHrvPts = (0..<3).map { i in
            TimedBiometricPoint(minuteOfDay: 60 + i * 90, value: 52.0, epochSec: sEp + Int64(i * 5400))
        }
        let fullHrvPts = (0..<10).map { i in
            TimedBiometricPoint(minuteOfDay: 30 + i * 40, value: 68.0, epochSec: sEp + Int64(i * 2400))
        }
        let spo2Pts = (0..<6).map { i in
            TimedBiometricPoint(minuteOfDay: 45 + i * 60, value: 98.0, epochSec: sEp + Int64(i * 3600))
        }
        let earlySession = SleepSessionDetail(
            startEpochSec: sEp,
            endEpochSec: eEp,
            startTimeLabel: "00:30",
            endTimeLabel: "08:00",
            startDateTimeLabel: "21/04/26 a las 00:30",
            sourceName: "Amazfit Helio Strap",
            sleepHrvSamples: earlyHrvPts,
            sleepSpo2Samples: spo2Pts
        )
        let pass1 = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [
                nightIso: WatchRawDaySnapshot(
                    dateIso: nightIso,
                    capturedAtEpoch: Double(eEp) + 1200,
                    asleepMinutes: 430,
                    inBedMinutes: 450,
                    sleepSession: earlySession,
                    hrvMs: 52.0,
                    hrvMethodLabel: "RMSSD · Helio Strap (Zepp)",
                    hrvSampleCount: 3,
                    restingHrBpm: 53.0,
                    spo2Percent: 98.0,
                    latestHelioHealthKitEpoch: Double(eEp) + 1200,
                    primaryWearableSourceLabel: "Amazfit Helio Strap"
                )
            ],
            whoopCacheByDate: [:],
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: UserPhysiologyProfile(),
                fusionMode: .autoBestOfBoth,
                hrvMethod: .bevel,
                calendar: cal,
                nowEpoch: Double(eEp) + 1800
            )
        )
        XCTAssertEqual(pass1[nightIso]?.hrvSampleCount, 3)
        XCTAssertEqual(pass1[nightIso]?.sleepSession?.sleepSpo2SourceLabel, "Amazfit Helio Strap")

        var fullSession = earlySession
        fullSession.sleepHrvSamples = fullHrvPts
        let pass2 = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: [
                nightIso: WatchRawDaySnapshot(
                    dateIso: nightIso,
                    capturedAtEpoch: Double(eEp) + 3600,
                    asleepMinutes: 430,
                    inBedMinutes: 450,
                    sleepSession: fullSession,
                    hrvMs: 68.0,
                    hrvMethodLabel: "RMSSD · Helio Strap (Zepp)",
                    hrvSampleCount: 10,
                    restingHrBpm: 53.0,
                    spo2Percent: 98.0,
                    latestHelioHealthKitEpoch: Double(eEp) + 3600,
                    primaryWearableSourceLabel: "Amazfit Helio Strap"
                )
            ],
            whoopCacheByDate: [:],
            existingHistory: pass1,
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: UserPhysiologyProfile(),
                fusionMode: .autoBestOfBoth,
                hrvMethod: .bevel,
                calendar: cal,
                nowEpoch: Double(eEp) + 3600
            )
        )
        XCTAssertEqual(pass2[nightIso]?.hrvSampleCount, 10, "Morning lock must unlock cleanly when Zepp later syncs more overnight HRV readings")
        XCTAssertEqual(pass2[nightIso]?.hrvMs ?? 0, 68.0, accuracy: 0.2)
        XCTAssertEqual(pass2[nightIso]?.sleepSession?.sleepHrvSamples.count, 10)
        XCTAssertEqual(pass2[nightIso]?.sleepSession?.sleepSpo2Samples.count, 6)
        XCTAssertEqual(pass2[nightIso]?.sleepSession?.sleepSpo2SourceLabel, "Amazfit Helio Strap")
    }

    @MainActor
    func testV1130PersistenceReliabilityTempIsolationAndCrossDeviceGuards() throws {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v1130_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let storeUrl = tmpDir.appendingPathComponent("store.json")

        // 1. Rapid debounced persistState(immediate: false) followed immediately by persistState(immediate: true)
        // must NEVER drop earlier edits to disk.
        let store1 = ImprovingStore(persistenceURL: storeUrl)
        let iso = "2026-12-26"
        store1.selectDate(iso: iso)
        store1.mealsByDate[iso] = [
            NutritionMealItem(
                id: "m_rapid_1",
                title: "Avena con proteína",
                timeLabel: "09:00",
                kcal: 480,
                proteinG: 36,
                carbsG: 54,
                fatG: 12,
                qualityScore: 88
            )
        ]
        store1.persistState(immediate: false) // would have advanced lastPersistedMealsByDate prematurely before fix
        store1.mealsByDate[iso]?.append(
            NutritionMealItem(
                id: "m_rapid_2",
                title: "Salmón con arroz",
                timeLabel: "13:30",
                kcal: 640,
                proteinG: 44,
                carbsG: 62,
                fatG: 20,
                qualityScore: 92
            )
        )
        store1.persistState(immediate: true)

        let reloaded = ImprovingStore(persistenceURL: storeUrl)
        XCTAssertEqual(reloaded.mealsByDate[iso]?.count, 2, "Immediate flush after debounced edit must persist both meals losslessly")

        // 2. Duplicate-ID guard in logCompletedStrengthSession must prevent duplicate strengthLogs sets AND preserve avgHrBpm + targetIso
        let setRec = StrengthLoggedSet(
            id: "s_1",
            dateIso: "2020-01-01",
            exercise: "Press Banca",
            reps: 8,
            weightKg: 80,
            primaryMuscles: [.pectorales],
            secondaryMuscles: [.triceps],
            completed: true,
            rpe: 8
        )
        let w1 = store1.logCompletedStrengthSession(
            title: "Pecho Fuerza",
            durationMin: 45,
            kcal: 320,
            sets: [setRec],
            rpe: 8,
            dateIso: iso,
            endedAt: Date(timeIntervalSince1970: 1_766_743_500),
            customWorkoutId: "watch_strength_dedup_1",
            sourceName: "Apple Watch",
            avgHrBpm: 134
        )
        let countAfterFirst = store1.strengthLogs.count
        let w2 = store1.logCompletedStrengthSession(
            title: "Pecho Fuerza",
            durationMin: 45,
            kcal: 320,
            sets: [setRec],
            rpe: 8,
            dateIso: iso,
            endedAt: Date(timeIntervalSince1970: 1_766_743_500),
            customWorkoutId: "watch_strength_dedup_1",
            sourceName: "Apple Watch",
            avgHrBpm: 134
        )
        XCTAssertEqual(w1.id, w2.id)
        XCTAssertEqual(w1.avgHrBpm, 134)
        XCTAssertEqual(store1.strengthLogs.count, countAfterFirst, "Duplicate workout replay must NOT append duplicate strengthLogs")
        XCTAssertEqual(store1.strengthLogs.last?.dateIso, iso, "Enriched strength log dateIso must match targetIso")

        // 3. Cycle tracking disabled must hide currentCyclePhaseSnapshot even if lastPeriodStartIso is populated
        store1.userProfile.sex = .female
        store1.cycleTrackingSettings = CycleTrackingSettings(
            isEnabled: false,
            lastPeriodStartIso: "2026-12-15",
            cycleLengthDays: 28,
            periodDurationDays: 5
        )
        XCTAssertNil(store1.currentCyclePhaseSnapshot, "Disabled cycle tracking must return nil even when lastPeriodStartIso is set")

        // 4. WatchRawDaySnapshot.mergeNonRegressively must preserve hrZone0Minutes even when Z1..Z5 == 0
        let baseRaw = WatchRawDaySnapshot(dateIso: iso, hrZoneMinutes: [0, 0, 0, 0, 0], hrZone0Minutes: 0)
        let incomingRaw = WatchRawDaySnapshot(dateIso: iso, hrZoneMinutes: [0, 0, 0, 0, 0], hrZone0Minutes: 42)
        let mergedRaw = baseRaw.mergeNonRegressively(with: incomingRaw)
        XCTAssertEqual(mergedRaw.hrZone0Minutes, 42, "Z0 minutes must update even when active Z1..Z5 minutes are all 0")

        // 5. Helio vs Watch temperature baseline isolation in DualSensorFusionEngine:
        // Switching from Watch (~36.4 C wrist) to Helio (~33.2 C skin) must NOT trigger a false -3.2 C fever/hypothermia recovery penalty
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        var rawMap: [String: WatchRawDaySnapshot] = [:]
        let dayStartBase: Int64 = 1_765_843_200 // 2025-12-16T00:00Z
        for idx in 0..<7 {
            let dEpoch = dayStartBase + Int64(idx * 86_400)
            let dIso = store1.isoFormatter.string(from: Date(timeIntervalSince1970: Double(dEpoch)))
            let isHelioDay = (idx >= 5)
            rawMap[dIso] = WatchRawDaySnapshot(
                dateIso: dIso,
                capturedAtEpoch: Double(dEpoch + 30_000),
                asleepMinutes: 450,
                inBedMinutes: 470,
                sleepSession: SleepSessionDetail(
                    startEpochSec: dEpoch,
                    endEpochSec: dEpoch + 450 * 60,
                    sourceName: isHelioDay ? "Amazfit Helio Strap" : "Apple Watch"
                ),
                hrvMs: 65.0,
                restingHrBpm: 52.0,
                wristTempAbsoluteC: isHelioDay ? 33.2 : 36.4,
                primaryWearableSourceLabel: isHelioDay ? "Amazfit Helio Strap" : "Apple Watch"
            )
        }
        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: rawMap,
            whoopCacheByDate: [:],
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: UserPhysiologyProfile(),
                fusionMode: .autoBestOfBoth,
                hrvMethod: .bevel,
                calendar: cal,
                nowEpoch: Double(dayStartBase + 7 * 86_400)
            )
        )
        let lastIso = store1.isoFormatter.string(from: Date(timeIntervalSince1970: Double(dayStartBase + 6 * 86_400)))
        if let delta = reconciled[lastIso]?.wristTempDeltaC {
            XCTAssertLessThan(abs(delta), 0.5, "Helio temperature delta must compare against Helio baseline, never Watch wrist baseline (got \(delta))")
        }
    }

    @MainActor
    func testV1131HelioDenseBridgeSelectionAndOvernightDirectBleRrPersistence() throws {
        // 1. HealthKitReader.selectDensestHelioOrBridgeHrvPool:
        //    - Preserves all native Zepp samples when no denser bridge exists
        //    - Automatically selects a dense ZeppSync/LeibFit/Shortcuts bridge curve (e.g. 24 pts) over Zepp's 3 sparse points
        //    - Never pulls Apple Watch SDNN samples into the Helio pool
        let baseDate = Date(timeIntervalSince1970: 1_766_707_200)
        let zepp3: [HealthKitReader.TaggedSdnnSample] = [0, 120, 240].map { minOff in
            HealthKitReader.TaggedSdnnSample(
                sample: TimedHealthSample(date: baseDate.addingTimeInterval(Double(minOff * 60)), value: 58.0),
                isHelio: true,
                isAppleWatch: false,
                sourceKey: "com.huami.watch"
            )
        }
        let watch10: [HealthKitReader.TaggedSdnnSample] = (0..<10).map { i in
            HealthKitReader.TaggedSdnnSample(
                sample: TimedHealthSample(date: baseDate.addingTimeInterval(Double(i * 1800)), value: 92.0),
                isHelio: false,
                isAppleWatch: true,
                sourceKey: "com.apple.health.watch"
            )
        }
        let onlyZepp = HealthKitReader.selectDensestHelioOrBridgeHrvPool(from: zepp3 + watch10, allowNonWatchBridge: true)
        XCTAssertEqual(onlyZepp.count, 3, "Must keep all 3 native Zepp samples and never mix Apple Watch SDNN")

        let bridge24: [HealthKitReader.TaggedSdnnSample] = (0..<24).map { i in
            HealthKitReader.TaggedSdnnSample(
                sample: TimedHealthSample(date: baseDate.addingTimeInterval(Double(i * 900)), value: 64.0 + Double(i % 5)),
                isHelio: false,
                isAppleWatch: false,
                sourceKey: "com.apple.shortcuts"
            )
        }
        let withBridge = HealthKitReader.selectDensestHelioOrBridgeHrvPool(from: zepp3 + watch10 + bridge24, allowNonWatchBridge: true)
        XCTAssertEqual(withBridge.count, 24, "Must automatically prefer denser non-Watch bridge curve over sparse 3-point Zepp export")

        // 2. Overnight direct BLE R-R persisted in `helioDirectNightHrv5m` BEFORE `sleepSession` exists
        //    must automatically upgrade sparse 3-point Zepp sleep HRV when morning sleep syncs!
        let nightIso = "2026-12-26"
        let sEp: Int64 = 1_766_707_200 // 00:00 UTC
        let eEp: Int64 = sEp + 7 * 3600
        let directBins: [TimedBiometricPoint] = (0..<16).map { idx in
            let ep = sEp + Int64(idx * 1500)
            return TimedBiometricPoint(minuteOfDay: (idx * 25) % 1440, value: 66.0 + Double(idx % 4), epochSec: ep)
        }
        let overnightRawBeforeSleep = WatchRawDaySnapshot(
            dateIso: nightIso,
            capturedAtEpoch: Double(eEp) - 600,
            helioDirectNightHrv5m: directBins,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        let sparseZeppPts: [TimedBiometricPoint] = [0, 2, 5].map { hr in
            TimedBiometricPoint(minuteOfDay: hr * 60, value: 55.0, epochSec: sEp + Int64(hr * 3600))
        }
        let morningZeppIncoming = WatchRawDaySnapshot(
            dateIso: nightIso,
            capturedAtEpoch: Double(eEp) + 1800,
            asleepMinutes: 400,
            inBedMinutes: 420,
            sleepSession: SleepSessionDetail(
                startEpochSec: sEp,
                endEpochSec: eEp,
                sourceName: "Amazfit Helio Strap",
                sleepHrvSamples: sparseZeppPts
            ),
            hrvMs: 55.0,
            hrvMethodLabel: "RMSSD · Helio Strap (Zepp)",
            hrvSampleCount: 3,
            restingHrBpm: 52.0,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        let merged = WatchRawDaySnapshot.mergeNonRegressively(existing: overnightRawBeforeSleep, incoming: morningZeppIncoming)
        XCTAssertEqual(merged.helioDirectNightHrv5m.count, 16)
        XCTAssertEqual(merged.sleepSession?.sleepHrvSamples.count, 16, "Persisted overnight BLE R-R must upgrade sparse 3-point Zepp sleep HRV curve")
        XCTAssertEqual(merged.hrvSampleCount, 16)
        XCTAssertEqual(merged.hrvMethodLabel, "RMSSD · Helio BLE (R-R directo)")
    }

    func testV1140HelioProtocolCryptoHandshakeChunkingAndFullHistoryAggregator() throws {
        // 1. Keychain Auth Key hex parser & validator
        let keyData = try XCTUnwrap(HelioKeychainStore.parseHexAuthKey("0x0011 2233-4455:6677 8899aabbccddeeff"))
        XCTAssertEqual(keyData.count, 16)
        XCTAssertEqual(HelioKeychainStore.maskedFingerprint(for: keyData), "••••EEFF")
        XCTAssertNil(HelioKeychainStore.parseHexAuthKey("00000000000000000000000000000000"), "All-zero auth key must be rejected")
        XCTAssertNil(HelioKeychainStore.parseHexAuthKey("001122"), "Short auth key must be rejected")

        // 2. NIST B-163 (sect163r2) field & curve invariants + golden scalar multiplication vector
        XCTAssertTrue(HelioB163.isOnCurve(HelioB163.G))
        XCTAssertTrue(HelioB163.multiply(HelioB163.N, HelioB163.G).isInfinity, "Generator G must have exact order N")

        let aElem = HelioGF2_163(w0: 0x89AB_CDEF_0123_4567, w1: 0x0123_4567_89AB_CDEF, w2: 0x0000_0001_2345_6789)
        XCTAssertEqual(HelioB163.mul(aElem, HelioB163.inv(aElem)), .one, "a * inv(a) must equal 1 in GF(2^163)")

        // Golden vector verified independently against reference NIST B-163 arithmetic:
        // k = 0x123456789abcdef0123456789abcdef012345678
        let testK = HelioGF2_163(w0: 0x9ABC_DEF0_1234_5678, w1: 0x9ABC_DEF0_1234_5678, w2: 0x0000_0000_1234_5678)
        let testP = HelioB163.multiply(testK, HelioB163.G)
        XCTAssertTrue(HelioB163.isOnCurve(testP))
        let expPx = HelioGF2_163(w0: 0xC848_0E95_6496_02E3, w1: 0xB7E3_89DD_E6E4_269D, w2: 0x0000_0007_8865_0D46)
        let expPy = HelioGF2_163(w0: 0xA426_EB61_0357_1E4B, w1: 0xE262_E5F3_109B_91D5, w2: 0x0000_0005_78B2_AF4D)
        XCTAssertEqual(testP.x, expPx, "B-163 scalar multiplication X coordinate must match NIST B-163 golden vector")
        XCTAssertEqual(testP.y, expPy, "B-163 scalar multiplication Y coordinate must match NIST B-163 golden vector")

        // Verify pure-Swift IEEE CRC-32 & Apple Compression RFC 1950 zlib inflate
        XCTAssertEqual(HelioCryptoPrimitives.crc32(Array("123456789".utf8)), 0xCBF4_3926)
        let zlibFixture: [UInt8] = [
            0x78, 0x9C, 0xF3, 0x48, 0xCD, 0xC9, 0xCC, 0x0F, 0x2E, 0x29, 0x4A, 0x2C,
            0x88, 0xF7, 0x08, 0x0A, 0x8B, 0x0F, 0xF2, 0x0D, 0x0E, 0x76, 0x89, 0x37,
            0x32, 0x30, 0x32, 0x53, 0xF4, 0xA0, 0xAA, 0x0C, 0x00, 0x29, 0xA5, 0x21, 0xF1
        ]
        let inflated = try HelioCryptoPrimitives.inflateZlib(zlibFixture)
        XCTAssertEqual(String(bytes: inflated, encoding: .utf8), String(repeating: "HelioStrap_HRV_RMSSD_2026!", count: 4))

        // Re-check byte-exact LE encoding of GX (lowest byte 0x36 first, byte 23 == 0x00)
        let encodedG = HelioB163.encodePoint(HelioB163.G)
        XCTAssertEqual(encodedG.count, 48)
        XCTAssertEqual(encodedG[0], 0x36)
        XCTAssertEqual(encodedG[23], 0x00)

        // Order-2 cofactor point (0, sqrt(b)) is on curve but MUST be rejected by subgroup check
        let orderTwoY = HelioGF2_163(w0: 0xDA89_C039_69F3_4DA5, w1: 0xDF89_2759_3D21_C366, w2: 0x0000_0002_C25B_85BA)
        let orderTwoPt = HelioB163.Point(x: .zero, y: orderTwoY)
        XCTAssertTrue(HelioB163.isOnCurve(orderTwoPt))
        XCTAssertThrowsError(try HelioB163.decodePoint(HelioB163.encodePoint(orderTwoPt)))

        // 3. Full 2-step Auth Handshake + AES-128-ECB Channel Cipher + Chunk Reassembly
        let authKeyBytes = [UInt8](keyData)
        let strapKeys = HelioB163.generateKeyPair()
        let phoneHs = try HelioAuthHandshake(authKey: authKeyBytes)
        XCTAssertEqual(phoneHs.step1Request.count, 52)
        XCTAssertEqual(Array(phoneHs.step1Request[0..<4]), [0x04, 0x02, 0x00, 0x02])

        let challenge: [UInt8] = (0..<16).map { UInt8(($0 * 7) & 0xFF) }
        let strapShared = try HelioB163.sharedSecret(privateKey: strapKeys.privateKey, peerPublic: Array(phoneHs.step1Request[4..<52]))
        let strapCipher = try HelioChannelCipher(sharedSecret: strapShared, authKey: authKeyBytes)

        let step1Reply: [UInt8] = [0x01] + challenge + strapKeys.publicKey
        let step2Req = try phoneHs.handleStep1Reply(step1Reply)
        XCTAssertEqual(step2Req.count, 33)
        XCTAssertEqual(step2Req[0], 0x05)
        let expAuthEnc = try HelioCryptoPrimitives.aesEcbEncrypt(key: authKeyBytes, data: challenge)
        let expSessEnc = try HelioCryptoPrimitives.aesEcbEncrypt(key: strapCipher.sessionKey, data: challenge)
        XCTAssertEqual(Array(step2Req[1..<17]), expAuthEnc)
        XCTAssertEqual(Array(step2Req[17..<33]), expSessEnc)

        let phoneCipher = try phoneHs.handleStep2Reply([0x01])
        XCTAssertEqual(phoneCipher.sessionKey, strapCipher.sessionKey)

        // Wrong key returns status 0x26 error
        let badHs = try HelioAuthHandshake(authKey: [UInt8](repeating: 0xAA, count: 16))
        _ = try badHs.handleStep1Reply(step1Reply)
        XCTAssertThrowsError(try badHs.handleStep2Reply([0x26]))

        // Multi-chunk encrypted message round-trip at default 20-byte MTU
        let secretPayload: [UInt8] = (0..<64).map { UInt8(($0 * 3 + 11) & 0xFF) }
        let encryptedBody = try phoneCipher.encrypt(sessionId: 7, payload: secretPayload)
        let chunks = HelioChunkCodec.buildChunks(
            endpoint: HelioEndpoint.history,
            sessionId: 7,
            data: encryptedBody,
            plainLength: secretPayload.count,
            encrypted: true,
            payloadMtu: 20
        )
        XCTAssertGreaterThan(chunks.count, 3)

        var receivedMsg: HelioChannelMessage? = nil
        let reassembler = HelioChunkReassembler(
            isKnownEndpoint: { $0 == HelioEndpoint.history },
            decrypt: { sid, raw, len in try strapCipher.decrypt(sessionId: sid, cipher: raw, plainLength: len) },
            onMessage: { receivedMsg = $0 }
        )
        for ch in chunks {
            _ = reassembler.accept(ch)
        }
        XCTAssertEqual(receivedMsg?.endpoint, HelioEndpoint.history)
        XCTAssertEqual(receivedMsg?.payload, secretPayload)

        // 4. Binary History Parsers (SleepResult 594 B, HRV_RMSSD 73, SpO2 38, Breath 56, SkinTemp 46, Activity 1) + Day Aggregator
        let tz = TimeZone(secondsFromGMT: 0)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let midnight: Int64 = 1_766_707_200 // 2025-12-26T00:00:00Z
        // Build 594-byte SleepResult for 23:30 (-30m -> raw 1410) to 07:00 (+420m -> raw 1860)
        var slBytes: [UInt8] = []
        slBytes += HelioByteCodec.u32LE(UInt32(midnight + 7 * 3600)) // ts
        slBytes += HelioByteCodec.u32LE(UInt32(midnight))            // belongTime
        slBytes += [2, 1]                                            // version=2, hasMainSleep=1
        slBytes += HelioByteCodec.u16LE(1410) + HelioByteCodec.u16LE(1860) // mainStart, mainEnd
        slBytes += HelioByteCodec.u16LE(1400) + HelioByteCodec.u16LE(1865) // onBed, offBed
        slBytes += [1, 1, 0, 52, 86, 0]                              // remSup, shortSup, hasShort, aveHr, score, shortCount
        slBytes += [UInt8](repeating: 0, count: 60)                  // 10 shortSleeps * 6B
        slBytes += [3, 0]                                            // mainStageCount=3, napStageCount=0
        // 3 stages: Light 1410..1530 (code 4), Deep 1530..1680 (code 5), REM 1680..1860 (code 8)
        slBytes += HelioByteCodec.u16LE(1410) + HelioByteCodec.u16LE(1530) + [4]
        slBytes += HelioByteCodec.u16LE(1530) + HelioByteCodec.u16LE(1680) + [5]
        slBytes += HelioByteCodec.u16LE(1680) + HelioByteCodec.u16LE(1860) + [8]
        slBytes += [UInt8](repeating: 0, count: 47 * 5)              // remaining 47 main stage slots
        slBytes += [UInt8](repeating: 0, count: 50 * 5)              // 50 nap stage slots
        slBytes += HelioByteCodec.u16LE(180) + HelioByteCodec.u16LE(120) + HelioByteCodec.u16LE(150) + HelioByteCodec.u16LE(0)
        XCTAssertEqual(slBytes.count, HelioHistoryParsers.sleepResultSize)

        let parsedSleep = HelioHistoryParsers.parseSleepResult(payload: slBytes).records
        XCTAssertEqual(parsedSleep.count, 1)
        XCTAssertEqual(parsedSleep[0].deepMinutes, 150)
        XCTAssertEqual(parsedSleep[0].remMinutes, 180)
        XCTAssertEqual(parsedSleep[0].lightMinutes, 120)

        // 20 dense overnight HRV_RMSSD (Type 73) readings across sleep!
        var hrvBytes: [UInt8] = []
        for i in 0..<20 {
            let ts = UInt32(midnight + Int64(i * 1200))
            hrvBytes += HelioByteCodec.u32LE(ts) + [0, UInt8(62 + (i % 7))]
        }
        let parsedHrv = HelioHistoryParsers.parseHrvRmssd(payload: hrvBytes).records
        XCTAssertEqual(parsedHrv.count, 20)

        // Skin temperature (Type 46): 10 minutes at 33.45 C (3345)
        var tempBytes: [UInt8] = []
        for _ in 0..<10 {
            tempBytes += HelioByteCodec.u16LE(2200) + HelioByteCodec.u16LE(3345) + [0, 0, 0, 0]
        }
        let parsedTemp = HelioHistoryParsers.parseSkinTemperature(payload: tempBytes, headerTime: midnight + 3600).records
        XCTAssertEqual(parsedTemp.count, 10)
        XCTAssertEqual(parsedTemp[0].plausibleSkinCelsius ?? 0, 33.45, accuracy: 0.01)

        var bundle = HelioDirectSyncBundle()
        bundle.sleepResults = parsedSleep
        bundle.hrvRmssd = parsedHrv
        bundle.skinTemp = parsedTemp
        bundle.restingHr = [HelioRestingHrRecord(timestamp: midnight + 3600, rhrBpm: 51)]
        bundle.spo2 = (0..<6).map { HelioSpo2Record(timestamp: midnight + Int64($0 * 3600), spo2Pct: 98, isSleepSample: true) }
        bundle.breathRate = (0..<6).map { HelioBreathRateRecord(timestamp: midnight + Int64($0 * 3600), breathRateRpm: 14) }

        let daySnaps = HelioHistoryDayAggregator.buildWatchRawSnapshots(from: bundle, timeZone: tz, nowEpoch: Double(midnight + 36_000))
        let wakeIso = AppFormatters.isoDayString(from: Date(timeIntervalSince1970: TimeInterval(midnight)), calendar: cal)
        let snap = try XCTUnwrap(daySnaps[wakeIso])
        XCTAssertEqual(snap.asleepMinutes, 450)
        XCTAssertEqual(snap.hrvSampleCount, 20, "Direct Helio BLE history must preserve all 20 overnight RMSSD readings")
        XCTAssertEqual(snap.sleepSession?.sleepHrvSamples.count, 20)
        XCTAssertEqual(snap.sleepSession?.sleepSpo2Samples.count, 6)
        XCTAssertEqual(snap.sleepSession?.sleepRespSamples.count, 6)
        XCTAssertEqual(snap.hrvMethodLabel, "RMSSD · Helio BLE (Histórico directo)")
        XCTAssertEqual(snap.wristTempAbsoluteC ?? 0, 33.45, accuracy: 0.02)
        XCTAssertEqual(snap.restingHrBpm ?? 0, 51.0, accuracy: 0.1)

        // Sparse 3-point Zepp HealthKit update arriving later must NEVER overwrite our 20-point direct BLE curve!
        let sparseZepp = WatchRawDaySnapshot(
            dateIso: wakeIso,
            capturedAtEpoch: Double(midnight + 40_000),
            asleepMinutes: 450,
            inBedMinutes: 450,
            sleepSession: SleepSessionDetail(
                startEpochSec: midnight - 1800,
                endEpochSec: midnight + 7 * 3600,
                sourceName: "Amazfit Helio Strap",
                sleepHrvSamples: (0..<3).map { TimedBiometricPoint(minuteOfDay: $0 * 120, value: 55, epochSec: midnight + Int64($0 * 7200)) }
            ),
            hrvMs: 55.0,
            hrvMethodLabel: "RMSSD · Helio Strap (Zepp)",
            hrvSampleCount: 3,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        let protected = WatchRawDaySnapshot.mergeNonRegressively(existing: snap, incoming: sparseZepp)
        XCTAssertEqual(protected.hrvSampleCount, 20)
        XCTAssertEqual(protected.sleepSession?.sleepHrvSamples.count, 20)
        XCTAssertEqual(protected.hrvMethodLabel, "RMSSD · Helio BLE (Histórico directo)")
    }

    func testV1141WhoopAlarmReadbackHrBroadcasterAndBanisterFemaleMultiplier() throws {
        // 1. Block 2: GET_ALARM_TIME (cmd 67) readback decoder — WHOOP 4.0 fw 41.17.6.0 11-byte shape
        //    Layout: [0x01][storedFlag=0x01][u32 LE epoch]@2[00 00][04 00 20]
        //    Verifies offset 2 is decoded (and offset 1 is NEVER misread into a 256x-shifted 2045 date!).
        let targetEpoch: UInt32 = 1_798_272_000 // 2026-12-26 08:00:00 UTC
        let epBytes: [UInt8] = [
            UInt8(targetEpoch & 0xFF),
            UInt8((targetEpoch >> 8) & 0xFF),
            UInt8((targetEpoch >> 16) & 0xFF),
            UInt8((targetEpoch >> 24) & 0xFF)
        ]
        let whoop4ReadbackPayload: [UInt8] = [0x01, 0x01] + epBytes + [0x00, 0x00, 0x04, 0x00, 0x20]
        XCTAssertEqual(whoop4ReadbackPayload.count, 11)
        XCTAssertEqual(
            WhoopAlarmReadback.decodePayload(whoop4ReadbackPayload, family: .whoop4),
            .armed(epoch: targetEpoch)
        )
        XCTAssertTrue(WhoopAlarmReadback.matchesTarget(readbackEpoch: targetEpoch, targetEpoch: Int(targetEpoch) + 15))

        // WHOOP 4.0 explicit cleared slot (`storedFlag = 0x00`, epoch = 0)
        let whoop4ClearedPayload: [UInt8] = [0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x04, 0x00, 0x20]
        XCTAssertEqual(WhoopAlarmReadback.decodePayload(whoop4ClearedPayload, family: .whoop4), .cleared)

        // WHOOP 5.0 / MG Rev-4 GET_ALARM_TIME request & 21-byte reply (`[0x04][alarmId=1][u32 LE epoch]@2...`)
        XCTAssertEqual(AlarmPayload.getAlarmRev4(alarmId: 1), [0x04, 0x01])
        let whoop5ArmedPayload: [UInt8] = [0x04, 0x01] + epBytes + [UInt8](repeating: 0, count: 15)
        XCTAssertEqual(
            WhoopAlarmReadback.decodePayload(whoop5ArmedPayload, family: .whoop5),
            .armed(epoch: targetEpoch)
        )
        let whoop5ClearedPayload: [UInt8] = [0x04, 0x01, 0, 0, 0, 0] + [UInt8](repeating: 0, count: 15)
        XCTAssertEqual(WhoopAlarmReadback.decodePayload(whoop5ClearedPayload, family: .whoop5), .cleared)

        // 2. Block 2: Phone-side BLE HR Broadcaster (0x2A37 SIG Heart Rate Measurement encoder)
        XCTAssertEqual(WhoopHrBroadcaster.measurement(bpm: 72), [0x00, 72])
        XCTAssertEqual(WhoopHrBroadcaster.measurement(bpm: 185), [0x00, 185])
        XCTAssertEqual(WhoopHrBroadcaster.measurement(bpm: 260), [0x01, 0x04, 0x01]) // 260 = 0x0104 LE
        XCTAssertEqual(WhoopHrBroadcaster.measurement(bpm: -5), [0x00, 0])

        // 3. Block 3: Published Morton, Fitz-Clarke & Banister (1990) female multiplier (0.86 * e^(1.67x))
        XCTAssertEqual(BiologicalSexOption.male.banisterCoefficients, BanisterCoefficients(scale: 0.64, b: 1.92))
        XCTAssertEqual(BiologicalSexOption.female.banisterCoefficients, BanisterCoefficients(scale: 0.86, b: 1.67))
        XCTAssertEqual(BanisterCoefficients.forExponent(1.67).scale, 0.86, accuracy: 0.0001)
        XCTAssertEqual(BanisterCoefficients.forExponent(1.92).scale, 0.64, accuracy: 0.0001)

        // At moderate aerobic intensity (frac ~ 0.60), published female TRIMP (0.86 * e^(1.67*0.6))
        // must exceed men's TRIMP (0.64 * e^(1.92*0.6)) because 0.86*2.724=2.34 > 0.64*3.164=2.02!
        let femaleProfile = UserPhysiologyProfile(ageYears: 28, sex: .female)
        let maleProfile = UserPhysiologyProfile(ageYears: 28, sex: .male)
        let sampleWorkout = EffortEventItem(
            id: UUID().uuidString,
            title: "Carrera Z2",
            timeRange: "08:00 - 08:45",
            durationMin: 45,
            avgHrBpm: 138,
            strainScore: 11.5,
            strainPct: 50,
            categoryLabel: "Cardio",
            kcal: 380
        )
        let femaleTrimp = WhoopPhysiologyEngine.computeRawCardioTrimpForTrainingLoad(
            workout: sampleWorkout,
            profile: femaleProfile,
            rhrBpm: 55.0,
            maxHrBpm: 192.0
        )
        let maleTrimp = WhoopPhysiologyEngine.computeRawCardioTrimpForTrainingLoad(
            workout: sampleWorkout,
            profile: maleProfile,
            rhrBpm: 55.0,
            maxHrBpm: 192.0
        )
        XCTAssertGreaterThan(femaleTrimp, maleTrimp, "Published Banister pair (0.86*e^1.67x) must exceed (0.64*e^1.92x) at moderate aerobic intensity")

        let femaleStrain = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: 45,
            kcal: 380,
            avgHrBpm: 138,
            rhrBpm: 55.0,
            maxHrBpm: 192.0,
            banisterB: BiologicalSexOption.female.banisterB
        )
        let maleStrain = WhoopPhysiologyEngine.computeWorkoutStrain(
            durationMin: 45,
            kcal: 380,
            avgHrBpm: 138,
            rhrBpm: 55.0,
            maxHrBpm: 192.0,
            banisterB: BiologicalSexOption.male.banisterB
        )
        XCTAssertGreaterThan(femaleStrain.strain21, maleStrain.strain21)
    }

    func testV1142WhoopSleepStagerV2PsgHighRes30sAndLegacyFallback() throws {
        // 1. RSA spectral peakedness: regular 0.25 Hz (15 brpm) sinusoid MUST score strictly higher than irregular jitter
        var regularBeats: [(Double, Double)] = []
        var irregularBeats: [(Double, Double)] = []
        var t = 0.0
        for i in 0..<180 {
            let regRr = 1000.0 + 45.0 * sin(2.0 * Double.pi * 0.25 * t)
            regularBeats.append((t, regRr))
            let irrRr = 920.0 + 35.0 * sin(2.0 * Double.pi * 0.17 * t) + 45.0 * cos(2.0 * Double.pi * 0.37 * t) + Double((i * 37) % 53 - 26)
            irregularBeats.append((t, irrRr))
            t += 1.0
        }
        let regPeaked = try XCTUnwrap(WhoopSleepStagerV2.computeRsaRegularity(regularBeats))
        let irrPeaked = try XCTUnwrap(WhoopSleepStagerV2.computeRsaRegularity(irregularBeats))
        XCTAssertGreaterThan(regPeaked, irrPeaked, "Regular sinusoidal breathing must have higher RSA spectral peakedness than irregular REM-like breathing")

        // 2. Build a realistic 7-hour synthetic WHOOP 4.0 night (23:00 -> 06:00 UTC) and ingest via `ingestStreamsIntoCache`:
        //    - 23:00..23:10: light restlessness / wake onset
        //    - 23:10..00:45: ultra-flat low HR (48 bpm), very low jerk, regular 0.25 Hz RSA -> Deep sleep
        //    - 00:45..02:00: calm core sleep (52 bpm)
        //    - 02:00..02:10: brief genuine wake burst (high jerk + elevated HR) -> WASO
        //    - 02:10..04:00: core + moderate sleep
        //    - 04:00..05:30: elevated variable HR (57..66 bpm), motionless wrist, irregular RSA -> REM sleep
        //    - 05:30..06:00: light morning core sleep
        let tz = TimeZone(secondsFromGMT: 0)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let startEp: Int64 = 1_766_703_600 // 2025-12-25 23:00:00 UTC
        let endEp: Int64 = startEp + 7 * 3600 // 2025-12-26 06:00:00 UTC
        let wakeIso = "2025-12-26"

        var hrSamples: [HRSample] = []
        var rrSamples: [RRInterval] = []
        var gravSamples: [GravitySample] = []
        hrSamples.reserveCapacity(7 * 3600)
        rrSamples.reserveCapacity(7 * 3600)
        gravSamples.reserveCapacity(7 * 3600)

        for secOff in 0..<(7 * 3600) {
            let ts = Int(startEp) + secOff
            let minOff = Double(secOff) / 60.0
            let bpm: Int
            let jerkAmp: Double
            let rrMs: Int
            if minOff < 10 {
                // Onset restless
                bpm = 64 + Int(4.0 * sin(Double(secOff) * 0.2))
                jerkAmp = (secOff % 4 == 0) ? 0.14 : 0.002
                rrMs = 930
            } else if minOff < 105 {
                // Deep SWS: flat 48 bpm, quiescent wrist, crisp 0.25 Hz RSA
                bpm = 48 + ((secOff % 90 == 0) ? 1 : 0)
                jerkAmp = 0.0008
                rrMs = Int((1250.0 + 48.0 * sin(2.0 * Double.pi * 0.25 * Double(secOff))).rounded())
            } else if minOff < 180 {
                // Core
                bpm = 52 + Int(2.0 * sin(Double(secOff) * 0.04))
                jerkAmp = 0.0012
                rrMs = Int((1150.0 + 25.0 * sin(2.0 * Double.pi * 0.22 * Double(secOff))).rounded())
            } else if minOff < 190 {
                // Brief mid-night wake burst (must transition wake -> light, NEVER wake -> deep/rem!)
                bpm = 72 + Int(5.0 * sin(Double(secOff) * 0.3))
                jerkAmp = (secOff % 3 == 0) ? 0.18 : 0.015
                rrMs = 830
            } else if minOff < 300 {
                // Core
                bpm = 53 + Int(2.5 * sin(Double(secOff) * 0.05))
                jerkAmp = 0.0011
                rrMs = Int((1130.0 + 22.0 * sin(2.0 * Double.pi * 0.24 * Double(secOff))).rounded())
            } else if minOff < 390 {
                // REM: variable elevated HR, motionless wrist, irregular RSA
                bpm = 59 + Int(6.0 * sin(Double(secOff) * 0.09) + 3.0 * cos(Double(secOff) * 0.23))
                jerkAmp = 0.0009
                rrMs = Int((1010.0 + 30.0 * sin(2.0 * Double.pi * 0.16 * Double(secOff)) + 35.0 * cos(2.0 * Double.pi * 0.36 * Double(secOff))).rounded())
            } else {
                // Pre-wake Core
                bpm = 54 + Int(2.0 * sin(Double(secOff) * 0.05))
                jerkAmp = 0.0014
                rrMs = 1110
            }
            hrSamples.append(HRSample(ts: ts, bpm: bpm))
            rrSamples.append(RRInterval(ts: ts, rrMs: rrMs, srcChannel: .whoop4Historical))
            let sign = (secOff % 2 == 0) ? 1.0 : -1.0
            gravSamples.append(GravitySample(ts: ts, x: 0.0 + sign * jerkAmp, y: 0.0, z: 1.0))
        }

        let streams = Streams(hr: hrSamples, rr: rrSamples, gravity: gravSamples)
        var cache: [String: WhoopBleDailySensorCache] = [:]
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(
            streams,
            family: .whoop4,
            cache: &cache,
            isHistoricalOffload: true,
            calendar: cal,
            nowEpoch: endEp + 7200
        )

        // Verify 30-second nocturnal epochs were captured on both evening & wake dates
        let padded = DualSensorFusionEngine.overnightSleepEpochs30s(
            forWakeDateIso: wakeIso,
            cache: cache,
            startEp: startEp,
            endEp: endEp,
            calendar: cal
        )
        XCTAssertGreaterThanOrEqual(padded.count, 750, "7-hour historical WHOOP offload must populate ~840 30-second nocturnal epochs")

        let highRes = try XCTUnwrap(WhoopSleepStagerV2.stageHighRes30s(
            paddedEpochs: padded,
            startEp: startEp,
            endEp: endEp,
            wakeDateIso: wakeIso
        ))
        XCTAssertTrue(highRes.usedHighRes30s)
        XCTAssertGreaterThan(highRes.deepMinutes, 30, "Flat low-HR 1st-half SWS block must be classified as Deep")
        XCTAssertGreaterThan(highRes.remMinutes, 30, "Variable HR irregular-RSA 2nd-half block must be classified as REM")
        XCTAssertGreaterThan(highRes.coreMinutes, 60)

        // Verify PSG forbidden transitions: NEVER awake -> deep or awake -> rem
        for idx in 1..<highRes.stages.count {
            let prev = highRes.stages[idx - 1].stage
            let cur = highRes.stages[idx].stage
            if prev == .awake {
                XCTAssertNotEqual(cur, .deep, "PSG rule violation: direct awake -> deep transition must not occur")
                XCTAssertNotEqual(cur, .rem, "PSG rule violation: direct awake -> rem transition must not occur")
            }
        }

        // Verify 60-minute REM-latency guard prevents premature REM in first 45 minutes of sleep
        let earlyRem = highRes.stages.filter { $0.stage == .rem && $0.startEpochSec < startEp + 45 * 60 }
        XCTAssertTrue(earlyRem.isEmpty, "REM-latency guard must suppress premature REM in first 45 minutes")

        // 3. Verify `detectStandaloneWhoopSleep` automatically uses 30s high-res epochs & `pruneOldCache` compacts >21d epochs
        let standalone = try XCTUnwrap(DualSensorFusionEngine.detectStandaloneWhoopSleep(
            wakeDateIso: wakeIso,
            cache: cache,
            restingHrHint: 49.0,
            daytimeHrRef: 72.0,
            calendar: cal,
            nowEpoch: Double(endEp + 7200)
        ))
        XCTAssertGreaterThan(standalone.deepMinutes ?? 0, 25)
        XCTAssertGreaterThan(standalone.remMinutes ?? 0, 25)
        XCTAssertTrue(standalone.stages.first?.id.hasPrefix("wh4_v2_") == true, "Standalone WHOOP sleep must use high-res 30s SleepStagerV2 when epochs are present")

        // Prune 30 days later: 5-min bins retained (within 90d), 30s epochs pruned (>21d)
        let thirtyDaysLater = Date(timeIntervalSince1970: TimeInterval(endEp + 30 * 86_400))
        _ = DualSensorFusionEngine.pruneOldCache(&cache, keepDays: 90, referenceDate: thirtyDaysLater, calendar: cal)
        XCTAssertNotNil(cache[wakeIso], "5-min bins must survive 90-day retention")
        XCTAssertNil(cache[wakeIso]?.sleepEpochs30s, "30-second high-res epochs older than 21 days must be pruned to cap storage")
    }

    func testV1143WhoopSleepStagerCircadianDetrendMicroArousalFilterAndContinuity() throws {
        // 1. Reproduce a 9h 10m late-morning WHOOP 4.0 night (03:00 -> 12:10 UTC) with:
        //    - strong circadian morning HR rise (+9.5 bpm from 44.5 -> 54.0 bpm)
        //    - 15 brief 25-second bed rollovers (normal sleep posture shifts, NOT real awakenings)
        //    - ultra-low WHOOP 4.0 quiescent gravity noise (~0.0003 g)
        //    Verify:
        //      a) Micro-rollovers do NOT create a forest of 15+ wake needles (<= 3 wake blocks)
        //      b) Morning circadian HR drift does NOT glue the entire second half to REM (REM <= 32%, Core >= 42%)
        //      c) Continuity stays healthy (>= 78%) rather than collapsing to 25% red
        let tz = TimeZone(secondsFromGMT: 0)!
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let startEp: Int64 = 1_766_718_000 // 2025-12-26 03:00:00 UTC
        let durSec = 550 * 60              // 9h 10m
        let endEp = startEp + Int64(durSec)
        let wakeIso = "2025-12-26"

        let rolloverStarts: [Int] = [
            2700, 5600, 6200, 9900, 14500, 15800, 18200, 20300,
            21200, 22400, 23600, 26100, 27400, 28800, 30200
        ]

        var hrSamples: [HRSample] = []
        var rrSamples: [RRInterval] = []
        var gravSamples: [GravitySample] = []
        hrSamples.reserveCapacity(durSec)
        rrSamples.reserveCapacity(durSec)
        gravSamples.reserveCapacity(durSec)

        for s in 0..<durSec {
            let ts = Int(startEp) + s
            let frac = Double(s) / Double(durSec)
            let cyc = Double(s % 5700) / 5700.0
            let isRoll = rolloverStarts.contains { s >= $0 && s < $0 + 25 }
            let isDeep = (s < 14000) && (cyc >= 0.15 && cyc <= 0.48)
            let isRem = (s > 4800) && (cyc >= 0.72)

            let baseHr = 44.5 + 9.5 * frac
            let bpmVal: Double
            let jerkAmp: Double
            let rrMs: Int
            if isRoll {
                bpmVal = baseHr + 7.0
                jerkAmp = (s % 4 == 0) ? 0.14 : 0.02
                rrMs = 1040
            } else if isDeep {
                bpmVal = baseHr - 1.5 + 0.3 * sin(Double(s) * 0.03)
                jerkAmp = 0.0003
                rrMs = Int((1260.0 + 42.0 * sin(2.0 * Double.pi * 0.25 * Double(s))).rounded())
            } else if isRem {
                bpmVal = baseHr + 2.8 + 2.2 * sin(Double(s) * 0.11) + 1.2 * cos(Double(s) * 0.27)
                jerkAmp = 0.0004
                rrMs = Int((1100.0 + 28.0 * sin(2.0 * Double.pi * 0.16 * Double(s)) + 32.0 * cos(2.0 * Double.pi * 0.35 * Double(s))).rounded())
            } else {
                bpmVal = baseHr + 0.7 * sin(Double(s) * 0.05)
                jerkAmp = 0.00035
                rrMs = Int((1180.0 + 22.0 * sin(2.0 * Double.pi * 0.23 * Double(s))).rounded())
            }
            hrSamples.append(HRSample(ts: ts, bpm: Int(bpmVal.rounded())))
            rrSamples.append(RRInterval(ts: ts, rrMs: rrMs, srcChannel: .whoop4Historical))
            let sign = (s % 2 == 0) ? 1.0 : -1.0
            gravSamples.append(GravitySample(ts: ts, x: sign * jerkAmp, y: 0.0, z: 1.0))
        }

        let streams = Streams(hr: hrSamples, rr: rrSamples, gravity: gravSamples)
        var cache: [String: WhoopBleDailySensorCache] = [:]
        _ = DualSensorFusionEngine.ingestStreamsIntoCache(
            streams,
            family: .whoop4,
            cache: &cache,
            isHistoricalOffload: true,
            calendar: cal,
            nowEpoch: endEp + 7200
        )

        let padded = DualSensorFusionEngine.overnightSleepEpochs30s(
            forWakeDateIso: wakeIso,
            cache: cache,
            startEp: startEp,
            endEp: endEp,
            calendar: cal
        )
        let staged = try XCTUnwrap(WhoopSleepStagerV2.stageHighRes30s(
            paddedEpochs: padded,
            startEp: startEp,
            endEp: endEp,
            wakeDateIso: wakeIso
        ))
        let totalMin = max(staged.deepMinutes + staged.remMinutes + staged.coreMinutes + staged.awakeMinutes, 1)
        let remPct = Double(staged.remMinutes) / Double(totalMin) * 100.0
        let corePct = Double(staged.coreMinutes) / Double(totalMin) * 100.0
        let wakeBlocks = staged.stages.filter { $0.stage == .awake }.count
        let cont = WhoopPhysiologyEngine.computeSleepContinuity(stages: staged.stages, awakeMinutes: staged.awakeMinutes)

        XCTAssertLessThanOrEqual(wakeBlocks, 3, "Brief 25s bed rollovers must not fragment the hypnogram into dozens of wake needles")
        XCTAssertLessThanOrEqual(remPct, 32.0, "90-min circadian HR detrend must prevent late-morning cortisol rise from inflating REM to 40%")
        XCTAssertGreaterThanOrEqual(corePct, 42.0, "Core sleep must retain healthy physiological dominance (~45–60%)")
        XCTAssertGreaterThanOrEqual(cont.continuityPct, 80, "High-efficiency night without real awakenings must score healthy continuity")

        // 2. Continuity unit checks: real sustained awakenings penalize cleanly; brief micro-arousals & leading wake do not crash score
        let t0: Int64 = 1_766_700_000
        let uninterrupted: [SleepStageBlock] = [
            SleepStageBlock(id: "u0", stage: .awake, startEpochSec: t0, endEpochSec: t0 + 300), // leading latency (not interior WASO)
            SleepStageBlock(id: "u1", stage: .core, startEpochSec: t0 + 300, endEpochSec: t0 + 28800)
        ]
        let uninterruptedCont = WhoopPhysiologyEngine.computeSleepContinuity(stages: uninterrupted, awakeMinutes: 5)
        XCTAssertEqual(uninterruptedCont.continuityPct, 100)
        XCTAssertEqual(uninterruptedCont.significantAwakeCount, 0)

        let microOnly: [SleepStageBlock] = [
            SleepStageBlock(id: "m0", stage: .core, startEpochSec: t0, endEpochSec: t0 + 3600),
            SleepStageBlock(id: "m1", stage: .awake, startEpochSec: t0 + 3600, endEpochSec: t0 + 3660),
            SleepStageBlock(id: "m2", stage: .core, startEpochSec: t0 + 3660, endEpochSec: t0 + 7200),
            SleepStageBlock(id: "m3", stage: .awake, startEpochSec: t0 + 7200, endEpochSec: t0 + 7260),
            SleepStageBlock(id: "m4", stage: .core, startEpochSec: t0 + 7260, endEpochSec: t0 + 28800)
        ]
        let microCont = WhoopPhysiologyEngine.computeSleepContinuity(stages: microOnly, awakeMinutes: 2)
        XCTAssertEqual(microCont.significantAwakeCount, 0)
        XCTAssertGreaterThanOrEqual(microCont.continuityPct, 90)

        let fragmented: [SleepStageBlock] = [
            SleepStageBlock(id: "f0", stage: .core, startEpochSec: t0, endEpochSec: t0 + 3600),
            SleepStageBlock(id: "f1", stage: .awake, startEpochSec: t0 + 3600, endEpochSec: t0 + 4500),
            SleepStageBlock(id: "f2", stage: .core, startEpochSec: t0 + 4500, endEpochSec: t0 + 10800),
            SleepStageBlock(id: "f3", stage: .awake, startEpochSec: t0 + 10800, endEpochSec: t0 + 11700),
            SleepStageBlock(id: "f4", stage: .core, startEpochSec: t0 + 11700, endEpochSec: t0 + 18000),
            SleepStageBlock(id: "f5", stage: .awake, startEpochSec: t0 + 18000, endEpochSec: t0 + 18900),
            SleepStageBlock(id: "f6", stage: .core, startEpochSec: t0 + 18900, endEpochSec: t0 + 25200),
            SleepStageBlock(id: "f7", stage: .awake, startEpochSec: t0 + 25200, endEpochSec: t0 + 26100),
            SleepStageBlock(id: "f8", stage: .core, startEpochSec: t0 + 26100, endEpochSec: t0 + 28800)
        ]
        let fragmentedCont = WhoopPhysiologyEngine.computeSleepContinuity(stages: fragmented, awakeMinutes: 60)
        XCTAssertEqual(fragmentedCont.significantAwakeCount, 4)
        XCTAssertLessThanOrEqual(fragmentedCont.continuityPct, 40, "Four 15-minute real awakenings must still score poor continuity")
    }

    @MainActor
    func testV1150HelioEliteZeppAuthDirectMetricsAutoWorkoutsAndZeppCsvImporter() throws {
        // 1. In-app 1-step Zepp Login allowlist, cookie parsing & multi-device auth_key extraction
        XCTAssertTrue(HelioZeppAuthParser.isAllowedLoginURL(URL(string: "https://watchface.zepp.com/")!))
        XCTAssertTrue(HelioZeppAuthParser.isAllowedLoginURL(URL(string: "https://account-de2.huami.com/login")!))
        XCTAssertTrue(HelioZeppAuthParser.isAllowedLoginURL(URL(string: "https://accounts.google.com/o/oauth2/v2/auth")!))
        XCTAssertFalse(HelioZeppAuthParser.isAllowedLoginURL(URL(string: "http://watchface.zepp.com/")!))
        XCTAssertFalse(HelioZeppAuthParser.isAllowedLoginURL(URL(string: "https://evil-zepp-phish.example.com/")!))

        let cookieJson = "%7B%22token_info%22%3A%7B%22user_id%22%3A7086596307%2C%22app_token%22%3A%22tok_abc_123%22%7D%7D"
        let parsedCreds = try XCTUnwrap(HelioZeppAuthParser.parseCookieCredentials(cookies: ["hm-user-login-info": cookieJson]))
        XCTAssertEqual(parsedCreds.userId, "7086596307")
        XCTAssertEqual(parsedCreds.appToken, "tok_abc_123")

        let devicesPayload = """
        {
          "items": [
            {
              "macAddress": "AA:BB:CC:DD:EE:01",
              "deviceSource": 100,
              "activeStatus": 0,
              "additionalInfo": "{\\"productName\\":\\"Old Band\\",\\"auth_key\\":\\"00112233445566778899aabbccddeeff\\"}"
            },
            {
              "macAddress": "AA:BB:CC:DD:EE:02",
              "deviceSource": 265,
              "activeStatus": 1,
              "additionalInfo": "{\\"productName\\":\\"Amazfit Helio Strap\\",\\"hardwareVersion\\":\\"A2445\\",\\"auth_key\\":\\"fedcba98765432100123456789abcdef\\"}"
            },
            {
              "macAddress": "AA:BB:CC:DD:EE:03",
              "deviceSource": 200,
              "activeStatus": 1,
              "additionalInfo": "{\\"auth_key\\":\\"INVALID_SHORT\\"}"
            }
          ]
        }
        """.data(using: .utf8)!
        let devices = HelioZeppAuthParser.parseDevicesResponse(data: devicesPayload)
        XCTAssertEqual(devices.count, 2)
        XCTAssertEqual(devices.first?.macAddress, "AA:BB:CC:DD:EE:02")
        XCTAssertTrue(devices.first?.isLikelyHelio == true)
        XCTAssertEqual(devices.first?.authKeyHex, "fedcba98765432100123456789abcdef")

        // 2. Direct Helio History Aggregator: Sleep continuity/HR Dip/Slope, Native Stress (Type 19),
        //    Historical Keytel kcal, Sedentary guard & Genuine Auto-Workout with Peak-Anchored HRR!
        let tz = TimeZone(secondsFromGMT: 0)!
        let dayMidnight: Int64 = 1_766_707_200 // 2025-12-26 00:00:00 UTC
        let sleepStart = dayMidnight + 60 * 60       // 01:00 (rawMin = 1500)
        let sleepEnd = dayMidnight + 8 * 3600        // 08:00 (rawMin = 1920)
        let sleepRec = HelioSleepResultRecord(
            timestamp: sleepEnd,
            belongTime: dayMidnight + 4 * 3600,
            version: 1,
            hasMainSleep: true,
            mainSleepStartMin: 1500,
            mainSleepEndMin: 1920,
            onBedMin: 1490,
            offBedMin: 1925,
            averageHr: 50,
            sleepScore: 86,
            shortSleeps: [],
            mainStages: [
                HelioSleepStageRecord(startMin: 1500, stopMin: 1620, rawCode: 5), // Deep 120m
                HelioSleepStageRecord(startMin: 1620, stopMin: 1780, rawCode: 4), // Light 160m
                HelioSleepStageRecord(startMin: 1780, stopMin: 1790, rawCode: 7), // Awake 10m
                HelioSleepStageRecord(startMin: 1790, stopMin: 1920, rawCode: 8)  // REM 130m
            ],
            remMinutes: 130,
            lightMinutes: 160,
            deepMinutes: 120,
            wakeMinutes: 10
        )

        var acts: [HelioActivityRecord] = []
        // Overnight sleeping HR (01:00 -> 08:00) drifting down gently from 54 -> 47 bpm
        for m in 60..<480 {
            let hrVal = UInt8(max(45, 54 - (m - 60) / 60))
            acts.append(HelioActivityRecord(timestamp: dayMidnight + Int64(m * 60), rawMode: 1, intensity: 0, steps: 0, rawHr: hrVal))
        }
        // Daytime normal awake HR (09:00 -> 11:00) at 68 bpm
        for m in 540..<660 {
            acts.append(HelioActivityRecord(timestamp: dayMidnight + Int64(m * 60), rawMode: 1, intensity: 10, steps: 12, rawHr: 68))
        }
        // Sedentary stress spike (12:00 -> 12:20): HR 122 bpm with 0 steps & 0 intensity -> MUST BE REJECTED by sedentary guard!
        for m in 720..<740 {
            acts.append(HelioActivityRecord(timestamp: dayMidnight + Int64(m * 60), rawMode: 1, intensity: 0, steps: 0, rawHr: 122))
        }
        // Genuine 25-min run (17:00 -> 17:25): HR rises to 174 bpm peak at min 22, drops during 17:25 -> 17:30 cool-down
        for m in 1020..<1045 {
            let offset = m - 1020
            let hrVal: UInt8 = (offset == 22) ? 174 : (offset >= 18 ? 166 : 155)
            acts.append(HelioActivityRecord(timestamp: dayMidnight + Int64(m * 60), rawMode: 1, intensity: 85, steps: 145, rawHr: hrVal))
        }
        // Post-run recovery minutes (17:25 -> 17:30)
        for (idx, bpm) in [138, 122, 110, 102, 95].enumerated() {
            acts.append(HelioActivityRecord(timestamp: dayMidnight + Int64((1045 + idx) * 60), rawMode: 1, intensity: 10, steps: 20, rawHr: UInt8(bpm)))
        }

        let stressRecs: [HelioStressRecord] = [
            HelioStressRecord(timestamp: dayMidnight + 10 * 3600, stress: 32),
            HelioStressRecord(timestamp: dayMidnight + 14 * 3600, stress: 64)
        ]

        var bundle = HelioDirectSyncBundle()
        bundle.sleepResults = [sleepRec]
        bundle.activity = acts
        bundle.stress = stressRecs
        bundle.restingHr = [HelioRestingHrRecord(timestamp: sleepEnd, rhrBpm: 48)]

        let prof = UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 75, heightCm: 178)
        let snaps = HelioHistoryDayAggregator.buildWatchRawSnapshots(
            from: bundle,
            profile: prof,
            placementIsBicep: false,
            autoWorkoutDetectionEnabled: true,
            timeZone: tz,
            nowEpoch: Double(dayMidnight + 20 * 3600)
        )
        let snap = try XCTUnwrap(snaps["2025-12-26"])
        XCTAssertEqual(snap.sleepSession?.startEpochSec, sleepStart)
        XCTAssertNotNil(snap.sleepSession?.continuityPct)
        XCTAssertGreaterThan(snap.sleepSession?.hrDipPct ?? 0, 10.0, "Awake daytime HR vs sleeping HR must yield honest positive HR Dip")
        XCTAssertNotNil(snap.sleepSession?.recoverySlopeBpmPerHour)
        XCTAssertEqual(snap.helioDirectStress5m.count, 2)
        XCTAssertGreaterThan(snap.activeKcal ?? 0, 150, "Historical Keytel kcal fallback must populate active calories without Type 88")
        XCTAssertEqual(snap.workouts.count, 1, "Sedentary stress spike must be rejected and only the genuine 25-min run detected")
        let autoRun = try XCTUnwrap(snap.workouts.first)
        XCTAssertTrue(autoRun.id.hasPrefix("helio_ble_wk_"))
        XCTAssertGreaterThan(autoRun.strainScore, 0)
        XCTAssertGreaterThan(autoRun.kcal, 120)
        XCTAssertEqual(autoRun.maxHrBpm, 174)
        XCTAssertGreaterThanOrEqual(autoRun.hrRecoveryPeakHrBpm ?? 0, 170)
        XCTAssertGreaterThan(autoRun.hrRecovery1MinBpm ?? 0, 10.0)

        // Explicit live workout in same window suppresses duplicate auto-detected helio_ble_wk_ on merge!
        var explicitSnap = WatchRawDaySnapshot(dateIso: "2025-12-26", capturedAtEpoch: Double(dayMidnight + 19 * 3600))
        explicitSnap.workouts = [
            EffortEventItem(
                id: "helio_live_wk_2025-12-26_\(dayMidnight + 1020 * 60)",
                title: "Correr (Helio)",
                timeRange: "17:00 – 17:25",
                durationMin: 25,
                avgHrBpm: 158,
                strainScore: 10.2,
                strainPct: 48,
                categoryLabel: "Cardio",
                kcal: 310,
                dateIso: "2025-12-26",
                startEpochSec: dayMidnight + 1020 * 60,
                activeDurationSec: 1500,
                totalDurationSec: 1500
            )
        ]
        let mergedNoDup = WatchRawDaySnapshot.mergeNonRegressively(existing: explicitSnap, incoming: snap, allowExplicitClear: false)
        XCTAssertEqual(mergedNoDup.workouts.count, 1)
        XCTAssertTrue(mergedNoDup.workouts.first?.id.hasPrefix("helio_live_wk_") == true)

        // 3. HealthKitHelioExporter write-set safety: strictly excludes read-only wrist temp & clinical body temp
        #if os(iOS)
        let writable = HealthKitHelioExporter.writableShareTypes
        XCTAssertTrue(writable.contains(HKObjectType.workoutType()))
        if let hrvType = HKObjectType.quantityType(forIdentifier: .heartRateVariabilitySDNN) {
            XCTAssertTrue(writable.contains(hrvType))
        }
        if let bodyTemp = HKObjectType.quantityType(forIdentifier: .bodyTemperature) {
            XCTAssertFalse(writable.contains(bodyTemp), "Peripheral wrist temp must NEVER be written to clinical bodyTemperature")
        }
        if #available(iOS 16.0, *), let wristTemp = HKObjectType.quantityType(forIdentifier: .appleSleepingWristTemperature) {
            XCTAssertFalse(writable.contains(wristTemp), "Read-only appleSleepingWristTemperature must NEVER be requested in toShare:")
        }
        #endif

        // 4. Official Zepp GDPR CSV Importer (SLEEP, HEARTRATE_AUTO, ACTIVITY, SPORT, BODY)
        let sleepCsv = """
        date,deepSleepTime,shallowSleepTime,wakeTime,start,stop,REMTime
        2026-01-10,105,245,15,2026-01-10 00:30:00,2026-01-10 08:00:00,85
        """.data(using: .utf8)!
        let hrCsv = """
        date,time,heartRate
        2026-01-10,01:00:00,51
        2026-01-10,02:00:00,49
        2026-01-10,03:00:00,48
        2026-01-10,04:00:00,50
        2026-01-10,05:00:00,52
        2026-01-10,06:00:00,53
        2026-01-10,10:00:00,72
        2026-01-10,10:30:00,74
        2026-01-10,11:00:00,71
        2026-01-10,11:30:00,75
        2026-01-10,12:00:00,73
        2026-01-10,12:30:00,70
        2026-01-10,13:00:00,76
        2026-01-10,13:30:00,72
        2026-01-10,14:00:00,74
        2026-01-10,14:30:00,73
        """.data(using: .utf8)!
        let activityCsv = """
        date,steps,distance,calories
        2026-01-10,11240,8600,485
        """.data(using: .utf8)!
        let sportCsv = """
        type,startTime,sportTime,distance,calories,avgHeartRate
        1,2026-01-10 18:00:00,2100,6200,380,156
        """.data(using: .utf8)!
        let bodyCsv = """
        time,weight,bmi,fatRate
        2026-01-10 08:15:00,74.5,23.5,14.2
        """.data(using: .utf8)!

        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = tz
        let zeppRes = ZeppExportImporter.parseNamedCsvs(
            [
                ("SLEEP/SLEEP_2026.csv", sleepCsv),
                ("HEARTRATE_AUTO/HEARTRATE_AUTO_2026.csv", hrCsv),
                ("ACTIVITY/ACTIVITY_2026.csv", activityCsv),
                ("SPORT/SPORT_2026.csv", sportCsv),
                ("BODY/BODY_2026.csv", bodyCsv)
            ],
            profile: prof,
            calendar: utcCal
        )
        XCTAssertNil(zeppRes.errorMessage)
        XCTAssertEqual(zeppRes.workoutsCount, 1)
        let importedDay = try XCTUnwrap(zeppRes.days["2026-01-10"])
        XCTAssertEqual(importedDay.asleepMinutes, 435)
        XCTAssertEqual(importedDay.deepMinutes, 105)
        XCTAssertEqual(importedDay.remMinutes, 85)
        XCTAssertGreaterThan(importedDay.sleepPct ?? 0, 70)
        XCTAssertEqual(importedDay.stepsCount, 11240)
        XCTAssertEqual(importedDay.activeKcal, 485)
        XCTAssertEqual(importedDay.bodyWeightKg, 74.5)
        XCTAssertEqual(importedDay.bodyFatPct, 14.2)
        XCTAssertNotNil(importedDay.leanMassKg)
        XCTAssertGreaterThan(importedDay.sleepSession?.hrDipPct ?? 0, 15.0)
        XCTAssertEqual(importedDay.workouts.first?.distanceKm, 6.2)
    }

    @MainActor
    func testV1151HelioZeroDefectAuditRegressionSuite() throws {
        let tz = TimeZone(secondsFromGMT: 0)!
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = tz

        // G1: Apple Health echo-loop filter strictly blocks Improving's own exports while allowing real Watch/Zepp samples
        XCTAssertTrue(HealthKitReader.isOwnImprovingHealthKitSource(
            bundleIdentifier: "com.improving.health.ios",
            syncIdentifier: nil,
            ownBundleIdentifier: "com.improving.health.ios"
        ))
        XCTAssertTrue(HealthKitReader.isOwnImprovingHealthKitSource(
            bundleIdentifier: "com.other.app",
            syncIdentifier: "com.improving.helio.sleep.1766707200",
            ownBundleIdentifier: "com.improving.health.ios"
        ))
        XCTAssertFalse(HealthKitReader.isOwnImprovingHealthKitSource(
            bundleIdentifier: "com.apple.health.1234",
            syncIdentifier: nil,
            ownBundleIdentifier: "com.improving.health.ios"
        ))
        XCTAssertFalse(HealthKitReader.isOwnImprovingHealthKitSource(
            bundleIdentifier: "com.huami.watch",
            syncIdentifier: "zepp_sync_123",
            ownBundleIdentifier: "com.improving.health.ios"
        ))

        // G2: Zepp 1-step login: region inference (`id-dns`), active-over-inactive MAC dedup & `deviceSource` 10289411 Helio detection
        let cookieWithRegion = [
            "hm-user-login-info": "%7B%22token_info%22%3A%7B%22user_id%22%3A7086596307%2C%22app_token%22%3A%22tok_xyz%22%7D%2C%22domain_info%22%3A%7B%22id-dns%22%3A%22https%3A%2F%2Faccount-de2.huami.com%22%7D%7D"
        ]
        let creds = try XCTUnwrap(HelioZeppAuthParser.parseCookieCredentials(cookies: cookieWithRegion))
        XCTAssertEqual(creds.userId, "7086596307")
        XCTAssertEqual(creds.appToken, "tok_xyz")
        XCTAssertEqual(creds.preferredRegionHost, "api-mifit-de2.zepp.com")
        let hosts = HelioZeppAuthParser.prioritizedHosts(preferredRegionHost: creds.preferredRegionHost)
        XCTAssertEqual(hosts.first, "api-mifit-de2.zepp.com")
        XCTAssertTrue(hosts.contains("api-mifit-de2.huami.com"))

        let dupMacJson = """
        {
          "items": [
            {
              "macAddress": "11:22:33:44:55:66",
              "deviceSource": 10289411,
              "activeStatus": 0,
              "additionalInfo": "{\\"auth_key\\":\\"00000000000000000000000000000001\\"}"
            },
            {
              "macAddress": "11:22:33:44:55:66",
              "deviceSource": 10289411,
              "activeStatus": 1,
              "additionalInfo": "{\\"auth_key\\":\\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\\"}"
            }
          ]
        }
        """.data(using: .utf8)!
        let deduped = HelioZeppAuthParser.parseDevicesResponse(data: dupMacJson)
        XCTAssertEqual(deduped.count, 1)
        XCTAssertTrue(deduped[0].isActive)
        XCTAssertTrue(deduped[0].isLikelyHelio, "deviceSource 10289411 must be recognized as Amazfit Helio Strap even without productName")
        XCTAssertEqual(deduped[0].authKeyHex, "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")

        // G3: 4-byte vs 8-byte activity record detection (even when payload.count % 8 == 0!)
        var payload4b: [UInt8] = []
        for i in 0..<12 {
            payload4b.append(contentsOf: [1, 15, 20, UInt8(62 + (i % 5))])
        }
        var payload8b: [UInt8] = []
        for i in 0..<6 {
            payload8b.append(contentsOf: [1, 15, 20, UInt8(64 + (i % 4)), 0, 0, 0, 0])
        }
        XCTAssertEqual(HelioHistoryParsers.detectActivityRecordSize(payload: payload4b, sizeField: 0), 4)
        XCTAssertEqual(HelioHistoryParsers.detectActivityRecordSize(payload: payload8b, sizeField: 0), 8)

        // G3 + G6: Cross-midnight sleep isolation, incremental sync without sleepResult, female walking Keytel kcal,
        //          daily HR zone reconciliation & Watch+Helio wristTemp isolation!
        let day1Mid: Int64 = 1_766_707_200 // 2025-12-26 00:00 UTC
        let day2Mid: Int64 = day1Mid + 86_400 // 2025-12-27 00:00 UTC
        // Night starts at 23:00 on Dec 26 (day1Mid + 23h) -> wakes at 07:00 on Dec 27 (day2Mid + 7h)
        let crossSleepStart = day1Mid + 23 * 3600
        let crossSleepEnd = day2Mid + 7 * 3600
        let femaleProf = UserPhysiologyProfile(ageYears: 28, sex: .female, weightKg: 55, heightCm: 165)

        var incBundle = HelioDirectSyncBundle()
        // Activity spanning 23:00 Dec 26 .. 07:00 Dec 27 + morning walk at 09:00..09:30 (HR 112 bpm)
        var incActs: [HelioActivityRecord] = []
        for m in 0..<480 {
            incActs.append(HelioActivityRecord(timestamp: crossSleepStart + Int64(m * 60), rawMode: 1, intensity: 0, steps: 0, rawHr: 52))
        }
        for m in 540..<570 {
            incActs.append(HelioActivityRecord(timestamp: day2Mid + Int64(m * 60), rawMode: 1, intensity: 35, steps: 105, rawHr: 112))
        }
        incBundle.activity = incActs
        // Pass knownSleepSpansByDate simulating an incremental midday sync where Type 16 sleepResult wasn't re-fetched!
        let incSnaps = HelioHistoryDayAggregator.buildWatchRawSnapshots(
            from: incBundle,
            profile: femaleProf,
            placementIsBicep: false,
            autoWorkoutDetectionEnabled: false,
            knownSleepSpansByDate: ["2025-12-27": crossSleepStart...crossSleepEnd],
            timeZone: tz,
            nowEpoch: Double(day2Mid + 12 * 3600)
        )
        let dec26Snap = try XCTUnwrap(incSnaps["2025-12-26"])
        let dec27Snap = try XCTUnwrap(incSnaps["2025-12-27"])
        XCTAssertTrue(dec26Snap.activeKcalBuckets5m.isEmpty, "Pre-midnight 23:00..23:59 sleep bins must NOT leak kcal onto Dec 26")
        XCTAssertGreaterThan(dec27Snap.activeKcal ?? 0, 50, "Unclamped Keytel net kcal must record realistic calories for a 55 kg female brisk walk")

        // Watch + Helio merge must NEVER overwrite Apple Watch sleep or wrist temperature with Helio data
        let watchDay = WatchRawDaySnapshot(
            dateIso: "2025-12-27",
            capturedAtEpoch: Double(day2Mid + 10 * 3600),
            asleepMinutes: 460,
            sleepSession: SleepSessionDetail(
                startEpochSec: crossSleepStart,
                endEpochSec: crossSleepEnd,
                startTimeLabel: "23:00",
                endTimeLabel: "07:00",
                startDateTimeLabel: "27 dic",
                sourceName: "Apple Watch"
            ),
            wristTempAbsoluteC: 36.2,
            latestWatchWearEpoch: Double(day2Mid + 9 * 3600),
            primaryWearableSourceLabel: "Apple Watch",
            wristTempSourceIsHelio: false
        )
        let helioDay = WatchRawDaySnapshot(
            dateIso: "2025-12-27",
            capturedAtEpoch: Double(day2Mid + 11 * 3600),
            asleepMinutes: 440,
            sleepSession: SleepSessionDetail(
                startEpochSec: crossSleepStart + 600,
                endEpochSec: crossSleepEnd - 600,
                startTimeLabel: "23:10",
                endTimeLabel: "06:50",
                startDateTimeLabel: "27 dic",
                sourceName: "Amazfit Helio Strap"
            ),
            wristTempAbsoluteC: 33.4,
            latestHelioHealthKitEpoch: Double(day2Mid + 11 * 3600),
            primaryWearableSourceLabel: "Amazfit Helio Strap",
            wristTempSourceIsHelio: true
        )
        let fusedWH = WatchRawDaySnapshot.mergeNonRegressively(existing: watchDay, incoming: helioDay, allowExplicitClear: false)
        XCTAssertEqual(fusedWH.sleepSession?.sourceName, "Apple Watch")
        XCTAssertEqual(fusedWH.wristTempAbsoluteC, 36.2)
        XCTAssertEqual(fusedWH.wristTempSourceIsHelio, false)

        // G4: Native Live Helio Workout Controller (wall-clock elapsed, pause intervals, O(1) stats & extrema-preserving HR downsampling)
        let ctrl = HelioLiveWorkoutController()
        let t0 = Date(timeIntervalSince1970: 1_766_750_400)
        ctrl.start(sport: .running, enableGps: false, profile: femaleProf, rhr: 55.0, maxHr: 192.0, sourceName: "Amazfit Helio Strap", initialHr: nil)
        for sec in 0..<300 {
            let bpm = (sec == 180) ? 184 : (sec == 240 ? 112 : 148)
            ctrl.ingestLiveHeartRate(bpm: bpm, at: t0.addingTimeInterval(Double(sec)))
        }
        ctrl.togglePause(at: t0.addingTimeInterval(300))
        ctrl.togglePause(at: t0.addingTimeInterval(360)) // 60s pause
        let built = ctrl.finishAndBuildWorkout(at: t0.addingTimeInterval(420), calendar: utcCal)
        XCTAssertEqual(built.pauseIntervals.count, 1)
        XCTAssertEqual(built.workout.maxHrBpm, 184)
        XCTAssertEqual(built.workout.minHrBpm, 112)
        let peakInDownsampled = built.workout.hrSamples?.map(\.value).max() ?? 0
        XCTAssertEqual(peakInDownsampled, 184.0, "Extrema-preserving downsampling must preserve exact true peak BPM")

        // G5: Real-world Zepp GDPR CSV format (`+0000` with space, `HH:mm`, pre-midnight sleep HR, SPORT without avgHeartRate joined to HEARTRATE_AUTO, <20m GPS noise filter)
        let realSleepCsv = """
        date,deepSleepTime,shallowSleepTime,wakeTime,start,stop,REMTime
        2026-02-05,95,250,15,2026-02-04 23:15:00 +0000,2026-02-05 07:15:00 +0000,90
        """.data(using: .utf8)!
        let realHrCsv = """
        date,time,heartRate
        2026-02-04,23:30,52
        2026-02-05,01:00,49
        2026-02-05,03:00,48
        2026-02-05,05:00,50
        2026-02-05,06:30,51
        2026-02-05,12:00,72
        2026-02-05,18:05,148
        2026-02-05,18:10,156
        2026-02-05,18:15,164
        2026-02-05,18:20,172
        2026-02-05,18:25,168
        2026-02-05,18:30,155
        """.data(using: .utf8)!
        // Note: NO avgHeartRate column + tiny 12m indoor GPS noise (must be nil!)
        let realSportCsv = """
        type,startTime,sportTime,distance,calories
        10,2026-02-05 18:00:00 +0000,1800,12,260
        """.data(using: .utf8)!
        let zeppReal = ZeppExportImporter.parseNamedCsvs(
            [
                ("SLEEP_2026.csv", realSleepCsv),
                ("HEARTRATE_AUTO_2026.csv", realHrCsv),
                ("SPORT_2026.csv", realSportCsv)
            ],
            profile: femaleProf,
            calendar: utcCal
        )
        XCTAssertNil(zeppReal.errorMessage)
        let zDay = try XCTUnwrap(zeppReal.days["2026-02-05"])
        XCTAssertEqual(zDay.sleepSession?.sleepHrSamples.count, 5, "Pre-midnight 23:30 HR must be sliced into cross-midnight sleep session")
        let zWk = try XCTUnwrap(zDay.workouts.first)
        XCTAssertGreaterThan(zWk.avgHrBpm, 150, "SPORT row without avgHeartRate must join HEARTRATE_AUTO automatically")
        XCTAssertEqual(zWk.maxHrBpm, 172)
        XCTAssertNil(zWk.distanceKm, "Sub-20m indoor GPS noise must be suppressed")

        // G5 Store Reconciler check: importing Zepp days seeds watchRawByDate so reconciliation preserves & enriches them!
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v1151_zepp_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }
        let store = ImprovingStore(persistenceURL: tmpUrl)
        store.applyImportedResult(zeppReal, navigateToLatest: false)
        XCTAssertNotNil(store.watchRawByDate["2026-02-05"])
        XCTAssertNotNil(store.realHistory["2026-02-05"]?.sleepPct)
        XCTAssertEqual(store.realHistory["2026-02-05"]?.workouts.count, 1)

        // G6: NapDetectionSource Helio badges
        XCTAssertEqual(NapDetectionSource.helioStrap.badgeLabel, "Helio Strap")
        XCTAssertEqual(NapDetectionSource.helioInferred.badgeLabel, "Helio BLE")
    }

    // MARK: - v1.16.0: Deep Protocol Audit — Bloque A (WHOOP 4.0 + 5.0/MG) & Bloque B/C (Helio Strap A2445)

    func testV1160Whoop4And5ProtocolAuditFixesAndFusionStreamWiring() throws {
        // 1. WHOOP MG ECG Labrador wire fixes (upstream ryanbr/noop): 100 samples, WristSelection 1/2, ControlSignal 1/2
        XCTAssertEqual(Whoop5Ecg.samplesPerRawRecord, 100)
        XCTAssertEqual(Whoop5Ecg.rawWaveformEnd, 234)
        XCTAssertEqual(Whoop5Ecg.WristSelection.right.rawValue, 1)
        XCTAssertEqual(Whoop5Ecg.WristSelection.left.rawValue, 2)
        XCTAssertEqual(Whoop5Ecg.ControlSignal.stop.rawValue, 1)
        XCTAssertEqual(Whoop5Ecg.ControlSignal.start.rawValue, 2)

        // 2. WHOOP 5/MG 50.42.1.0 64-byte namedConfigBody64 + polarity-safe enableR22Sequence5042
        let cfg64 = Whoop5Config.namedConfigBody64(name: "whoop_live_hr_in_adv_ind_pkt", value: 0x31)
        XCTAssertEqual(cfg64.count, 64)
        XCTAssertEqual(cfg64[32], 0x31)
        XCTAssertEqual(cfg64[33], 0x00)
        XCTAssertTrue(Whoop5Config.enableR22Sequence5042.contains(Whoop5Config.Flag("enable_r22_packets", 0x31)))
        XCTAssertTrue(Whoop5Config.enableR22Sequence5042.contains(Whoop5Config.Flag("disable_pip_r26_packets", 0x30)))
        XCTAssertFalse(Whoop5Config.enableR22Sequence5042.contains { $0.name == "enable_sig11_during_sleep" })
        XCTAssertFalse(Whoop5Config.enableR22Sequence5042.contains { $0.name == "enable_sig12" })

        // 3. BodyLocationProbe: WHOOP 4.0 6-byte [origin_seq, result, rev, loc, conf, status] AND WHOOP 5/MG [1,0,255,on_body]
        let w4Inner: [UInt8] = [36, 0x01, 84, 0x07, 0x01, 0x01, 0x01, 0x64, 0x02]
        let w4Frame: [UInt8] = [0xAA, 0x0D, 0x00, 0x00] + w4Inner + [0, 0, 0, 0]
        let w4Probe = BodyLocationProbe.format(frame: w4Frame, cmdOff: 6, isWhoop5: false, prevPayloadHex: nil)
        XCTAssertTrue(w4Probe.text.contains("origin_seq: 7"))
        XCTAssertTrue(w4Probe.text.contains("location:   1"))

        let w5Puffin = puffinCommandFrame(cmd: 84, seq: 1, payload: [0x03, 0x01, 0x01, 0x00, 0xFF, 0x01], type: 36)
        let w5Probe = BodyLocationProbe.format(frame: w5Puffin, cmdOff: 10, isWhoop5: true, prevPayloadHex: nil)
        XCTAssertTrue(w5Probe.text.contains("ON_BODY"))

        // 4. WHOOP 5/MG Commands 108/140/141/146/147 + 15-byte advertising name cap
        XCTAssertEqual(WhoopCommand.toggleOpticalMode.rawValue, 108)
        XCTAssertEqual(WhoopCommand.setAdvertisingName5.rawValue, 140)
        XCTAssertEqual(WhoopCommand.getAdvertisingName5.rawValue, 141)
        XCTAssertEqual(WhoopCommand.setClock5.rawValue, 146)
        XCTAssertEqual(WhoopCommand.getClock5.rawValue, 147)
        XCTAssertEqual(WhoopCommand.maxAdvertisingNameBytes, 15)
        let namePay = WhoopCommand.advertisingName5Payload("12345678901234567890")
        XCTAssertEqual(namePay[0], 0x01)
        XCTAssertEqual(namePay[1], 15)
        XCTAssertEqual(namePay.count, 17)
        let clk5Pay = WhoopCommand.setClock5Payload(epochSec: 1_766_800_000)
        XCTAssertEqual(clk5Pay.count, 7)
        XCTAssertEqual(clk5Pay[0], 0x01)

        // 5. WHOOP 5/MG COMMAND_RESPONSE decoding for GET_BATTERY_LEVEL (26), GET_CLOCK (147), GET_ADVERTISING_NAME (141)
        let battFrame = puffinCommandFrame(cmd: 26, seq: 2, payload: [0x02, 0x01, 0x52, 0x00, 0x00, 0x00], type: 36) // 82%
        let battDecoded = parseFrame(battFrame, family: .whoop5)
        XCTAssertEqual(battDecoded.parsed["battery_pct"]?.doubleValue, 82.0)
        let battFailFrame = puffinCommandFrame(cmd: 26, seq: 3, payload: [0x03, 0x00, 0x52, 0x00, 0x00, 0x00], type: 36) // FAILURE
        let battFailDecoded = parseFrame(battFailFrame, family: .whoop5)
        XCTAssertNil(battFailDecoded.parsed["battery_pct"])

        let clkVal: UInt32 = 1_766_800_123
        let clkResp = puffinCommandFrame(cmd: 147, seq: 4, payload: [
            0x04, 0x01, 0x01,
            UInt8(clkVal & 0xFF), UInt8((clkVal >> 8) & 0xFF), UInt8((clkVal >> 16) & 0xFF), UInt8((clkVal >> 24) & 0xFF),
            0x00, 0x00
        ], type: 36)
        let clkDecoded = parseFrame(clkResp, family: .whoop5)
        XCTAssertEqual(clkDecoded.parsed["clock"]?.intValue, Int(clkVal))

        var nameBuf = [UInt8](repeating: 0, count: 16)
        let rawNameBytes = Array("WHOOP".utf8)
        for i in 0..<rawNameBytes.count { nameBuf[i] = rawNameBytes[i] }
        let nameResp = puffinCommandFrame(cmd: 141, seq: 5, payload: [0x05, 0x01, 0x01, 0x00, UInt8(rawNameBytes.count)] + nameBuf, type: 36)
        let nameDecoded = parseFrame(nameResp, family: .whoop5)
        XCTAssertEqual(nameDecoded.parsed["device_name"]?.stringValue, "WHOOP")

        // 6. DualSensorFusionEngine.ingestStreamsIntoCache: WHOOP 5 sleepState, v18Aux quality gate, steps activityClass, ppgHr fallback, WHOOP 4 ambientLight
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let baseTs = 1_766_793_600 // 2025-12-27 00:00:00 UTC

        // Bin 0 (00:00): off-wrist via v18Aux opticalBaselineA == 0 && opticalBaselineB == 0 -> HR must be excluded!
        // Bin 1 (00:05): on-wrist asleep (state=2) + v18Aux bad quality (20 samples, bit7=0 & amp 128/128) -> HR/bandAsleepSec kept, R-R gated!
        // Bin 2 (00:10): no measured HR, only ppgHr (conf=0.82) + step activityClass=2 (run) -> fallback HR & activityClass populated!
        var streams = Streams()
        streams.hr = [
            HRSample(ts: baseTs + 10, bpm: 95),
            HRSample(ts: baseTs + 310, bpm: 52)
        ]
        streams.sleepState = [
            SleepStateSample(ts: baseTs + 10, state: 0, rawByte: 0x00),
            SleepStateSample(ts: baseTs + 310, state: 2, rawByte: 0x20),
            SleepStateSample(ts: baseTs + 311, state: 2, rawByte: 0x20)
        ]
        streams.rr = (0..<20).map { i in
            RRInterval(ts: baseTs + 305 + i, rrMs: 950 + (i % 2) * 40, srcChannel: .whoop5Historical)
        }
        streams.v18Aux = [
            V18AuxSample(ts: baseTs + 10, opticalBaselineA: 0, opticalBaselineB: 0)
        ] + (0..<20).map { i in
            V18AuxSample(ts: baseTs + 305 + i, hrQualityFlags: 0x00, opticalBaselineA: 100, opticalBaselineB: 100, opticalAmpA: 128, opticalAmpB: 128)
        }
        streams.ppgHr = [PpgHrSample(ts: baseTs + 610, bpm: 64, conf: 0.82)]
        streams.steps = [
            StepSample(ts: baseTs + 605, counter: 100, activityClass: 2),
            StepSample(ts: baseTs + 610, counter: 112, activityClass: 2)
        ]
        streams.ambientLight = [
            AmbientLightSample(ts: baseTs + 310, raw: 12),
            AmbientLightSample(ts: baseTs + 311, raw: 28)
        ]

        var cache: [String: WhoopBleDailySensorCache] = [:]
        DualSensorFusionEngine.ingestStreamsIntoCache(
            streams,
            family: .whoop5,
            cache: &cache,
            isHistoricalOffload: true,
            calendar: utcCal,
            nowEpoch: Int64(baseTs + 3600)
        )
        let dayCache = try XCTUnwrap(cache["2025-12-27"])
        // Bin 0 off-wrist: HR rejected (`hrSampleCount == 0`, `avgHrBpm == 0`), `offWristSec == 1`
        let bin0 = try XCTUnwrap(dayCache.binsByMinute[0])
        XCTAssertEqual(bin0.hrSampleCount, 0)
        XCTAssertEqual(bin0.avgHrBpm, 0.0)
        XCTAssertEqual(bin0.offWristSec, 1)
        // Bin 1: bandAsleepSec = 2, ambientLight populated, R-R gated by v18Aux bad optical quality (>= 15 samples)
        let bin1 = try XCTUnwrap(dayCache.binsByMinute[5])
        XCTAssertEqual(bin1.bandAsleepSec, 2)
        XCTAssertEqual(bin1.ambientLightMax, 28)
        XCTAssertNil(bin1.rmssdMs, "v18Aux optical quality dropout must gate RMSSD")
        // Bin 2: ppgHr fallback filled HR and activityClass = 2 (run)
        let bin2 = try XCTUnwrap(dayCache.binsByMinute[10])
        XCTAssertEqual(bin2.avgHrBpm, 64.0)
        XCTAssertEqual(bin2.dominantActivityClass, 2)
    }

    func testV1160HelioProtocolAuditFixesAndAdvancedServices() throws {
        // 1. Both Helio Strap Zepp deviceSource IDs recognized
        XCTAssertTrue(ZeppDiscoveredDevice.knownHelioDeviceSources.contains(10_289_410))
        XCTAssertTrue(ZeppDiscoveredDevice.knownHelioDeviceSources.contains(10_289_411))

        // 2. TimeSync 0x0047: Sunday=0, DST=0x08 when active, nextDstRequest 7 bytes
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        let sundayUtc = utcCal.date(from: DateComponents(year: 2025, month: 12, day: 28, hour: 10, minute: 30, second: 0))!
        let tsReq = HelioTimeSyncCodec.setRequest(date: sundayUtc, timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertEqual(tsReq.count, 12)
        XCTAssertEqual(tsReq[8], 0, "Sunday must map to DOW=0 in Zepp OS 0x0047")
        XCTAssertEqual(tsReq[10], 0x00, "UTC has no DST -> dst byte must be 0x00")
        let madridSummer = utcCal.date(from: DateComponents(year: 2025, month: 7, day: 15, hour: 10, minute: 0, second: 0))!
        if let madridTz = TimeZone(identifier: "Europe/Madrid") {
            let summerReq = HelioTimeSyncCodec.setRequest(date: madridSummer, timeZone: madridTz)
            XCTAssertEqual(summerReq[10], 0x08, "Summer DST must set 0x08 flag")
            let nextDst = HelioTimeSyncCodec.nextDstRequest(date: madridSummer, timeZone: madridTz)
            XCTAssertEqual(nextDst.count, 7)
            XCTAssertEqual(nextDst[0], 0x07)
        }

        // 3. UserInfo 0x0017 bitmask & encoding (bits 0,1,2,3,5 -> mask 0x2F)
        let profilePay = try XCTUnwrap(HelioUserProfileCodec.channelPayload(
            birthYear: 1996, birthMonth: 5, birthDay: 20, genderCode: 0, heightCm: 178, weightKg: 74.5, wearLocationByte: 0x02
        ))
        XCTAssertEqual(profilePay[0], 0x01)
        XCTAssertEqual(HelioByteCodec.readU32LE(profilePay, at: 1), 0x2F)

        // 4. Unsolicited 0x001D sleep state & health alerts + StepTotals plausibility
        XCTAssertEqual(HelioSleepStatePushCodec.parse([0x06, 0x01]), true)
        XCTAssertEqual(HelioSleepStatePushCodec.parse([0x06, 0x00]), false)
        let alertBytes: [UInt8] = [0x0D, 0x01] + HelioByteCodec.u32LE(1_766_800_000) + HelioByteCodec.u32LE(185)
        let alert = try XCTUnwrap(HelioHealthAlert.parse(alertBytes))
        XCTAssertEqual(alert.type, .highHeartRate)
        XCTAssertEqual(alert.value, 185)
        XCTAssertTrue(HelioStepTotals(steps: 5000, distanceMeters: 3600, calories: 210).isPlausible)
        XCTAssertFalse(HelioStepTotals(steps: 50000, distanceMeters: 10, calories: 0).isPlausible)

        // 5. DeviceFeatures 0x0028: activityRecordSize (8B) + SpO2 versioned bit 25 + Group-2 bits
        var g2 = [UInt8](repeating: 0, count: 9)
        g2[25 / 8] |= (1 << (25 % 8)) // isSpo2Versioned
        g2[66 / 8] |= (1 << (66 % 8)) // HRV
        let featPayload: [UInt8] = [0x02, 0x01, 0x0A, 9] + g2 + [2, 0x08, 0x00]
        let feats = try XCTUnwrap(HelioDeviceFeatures.parseMessage(featPayload))
        XCTAssertEqual(feats.activityRecordSize, 8)
        XCTAssertEqual(feats.isSpo2Versioned, true)
        XCTAssertEqual(feats.group2(bit: HelioDeviceFeatures.g2Hrv), true)

        // 6. Native Alarms 0x000F: Apple weekdays -> Monday-first mask + roundtrip encode/parseList
        XCTAssertEqual(HelioAlarm.daysMask(fromAppleWeekdays: [2, 3, 4, 5, 6]), HelioAlarm.weekdays)
        XCTAssertEqual(HelioAlarm.daysMask(fromAppleWeekdays: [1]), 0x40) // Sun
        let alarmCaps = try XCTUnwrap(HelioAlarmCodec.parseVersion([0x02, 0x03, 0x0A, 0x01, 0x01, 0x01]))
        XCTAssertEqual(alarmCaps.maxCount, 10)
        XCTAssertTrue(alarmCaps.titles)
        XCTAssertTrue(alarmCaps.smartSupported)
        let a0 = HelioAlarm(index: 0, hour: 7, minute: 15, days: HelioAlarm.weekdays, enabled: true, smart: true, title: "Improving")
        let addBytes = HelioAlarmCodec.add(a0, titles: true, workdays: true)
        let listReply = [HelioAlarmCodec.opList + 1, 0x01] + Array(addBytes.dropFirst(2))
        let parsedAlarms = try XCTUnwrap(HelioAlarmCodec.parseList(listReply, titles: true))
        XCTAssertEqual(parsedAlarms.count, 1)
        XCTAssertEqual(parsedAlarms[0].hour, 7)
        XCTAssertEqual(parsedAlarms[0].minute, 15)
        XCTAssertEqual(parsedAlarms[0].title, "Improving")
        XCTAssertTrue(parsedAlarms[0].enabled && parsedAlarms[0].smart)

        // 7. Settings 0x000A: parse Health group + write bool & enum
        let setProto = try XCTUnwrap(HelioSettingsCodec.parseVersion([0x02, 0x03, 0x02, 0x08, 0x0A]))
        XCTAssertEqual(setProto.version, 3)
        XCTAssertEqual(setProto.groups, [0x08, 0x0A])
        // Reply with 2 settings (no options, v3 -> 0 flag trailer bytes): keyHrPush=true, keyHrInterval=0xFE
        let setReply: [UInt8] = [0x04, 0x01, 0x08, 0x01, 0x00, 0x02,
                                 HelioSettingsCodec.keyHrPush, HelioSettingsCodec.typeBool, 0x01,
                                 HelioSettingsCodec.keyHrInterval, HelioSettingsCodec.typeEnum, HelioSettingsCodec.hrContinuousValue]
        let grp = try XCTUnwrap(HelioSettingsCodec.parse(setReply, protocolVersion: 3))
        XCTAssertEqual(grp[HelioSettingsCodec.keyHrPush]?.boolValue, true)
        XCTAssertEqual(grp[HelioSettingsCodec.keyHrInterval]?.number, Int64(HelioSettingsCodec.hrContinuousValue))
        let wrPay = HelioSettingsCodec.write(group: 0x08, version: 1, settings: [
            HelioSettingsCodec.boolSetting(key: HelioSettingsCodec.keyHrPush, on: true)
        ])
        XCTAssertEqual(wrPay, [0x05, 0x08, 0x01, 0x00, 0x01, HelioSettingsCodec.keyHrPush, HelioSettingsCodec.typeBool, 0x01])

        // 8. SportSession 0x0019: capabilities, config, state & HR_NORMAL push
        let scCaps = try XCTUnwrap(HelioSportSessionCodec.parseVersion([0x10, 0x01, 0x01, 0x03, 0x01, 0x01, 0x01, 0, 0, 0, 0]))
        XCTAssertEqual(scCaps.version, 3)
        XCTAssertTrue(scCaps.supportsRecoveryHr)
        let scCfg = HelioSportSessionCodec.config(sportType: 1, caps: scCaps, recoveryHr: true)
        XCTAssertEqual(scCfg, [0x02, 0x01, 0x00, 0x00, 0x01])
        XCTAssertEqual(HelioSportSessionCodec.parsePush([0x13, 0x00]), .status(0))
        XCTAssertEqual(HelioSportSessionCodec.parsePush([0x11, 0x02]), .stateChanged(.pause))

        // 9. Readiness 0x0049 & PAI 0x0022
        var r44 = [UInt8](repeating: 0, count: 44)
        let rTs = HelioByteCodec.u32LE(1_766_793_600)
        for i in 0..<4 { r44[i] = rTs[i]; r44[4 + i] = rTs[i] }
        r44[10] = 68; r44[11] = 49; r44[13] = 2; r44[14] = 1
        r44[15] = 86; r44[16] = 88; r44[17] = 84; r44[18] = 90; r44[19] = 80; r44[20] = 85; r44[21] = 92
        let readyList = try XCTUnwrap(HelioReadinessCodec.parseScores([0x09, 0x00, 0x01] + r44))
        XCTAssertEqual(readyList.first?.score, 86)
        XCTAssertEqual(readyList.first?.sleepHrvMs, 68)
        XCTAssertEqual(readyList.first?.algorithmVersion, "2.1")

        // 10. Extended GDSP Parsers (SEC_HR_V2 trailing 0xFF strip, RECOVERY_HR, DAILY_MAX_HR) & SleepResult inclusive +1
        let secHrV2Pay = HelioByteCodec.u32LE(1_766_800_000) + HelioByteCodec.u16LE(5) + [140, 145, 150, 0xFF, 0xFF]
        let secParsed = HelioExtendedGdspParsers.parseSecondHrV2(payload: secHrV2Pay)
        XCTAssertEqual(secParsed.records.count, 3)
        XCTAssertEqual(secParsed.records.last?.bpm, 150)
        XCTAssertEqual(secParsed.nextCursor, 1_766_800_003)

        let recHrPay = HelioByteCodec.u32LE(1_766_800_000) + HelioByteCodec.u32LE(3) + [168, 150, 134]
        let recHrParsed = HelioExtendedGdspParsers.parseRecoveryHr(payload: recHrPay)
        XCTAssertEqual(recHrParsed.records.first?.hrSamplesBpm, [168, 150, 134])

        // 11. Aggregator builds native Type 5+6 workout with peak-anchored HRR from 180s recovery tail & filters overlapping naps
        let wkStart: Int64 = 1_766_836_800 // 2025-12-27 12:00:00 UTC
        var detailSamples: [(epochSec: Int64, bpm: Int)] = []
        for s in 0..<1800 {
            let bpm = (s == 1500) ? 176 : 152
            detailSamples.append((wkStart + Int64(s), bpm))
        }
        for s in 1...120 {
            detailSamples.append((wkStart + 1800 + Int64(s), max(118, 174 - s / 2)))
        }
        var bundle = HelioDirectSyncBundle()
        bundle.workoutSummaries = [HelioWorkoutSummaryRecord(
            timestamp: wkStart, sportType: 1, subtype: nil, totalTimeSec: 1800, exerciseTimeSec: 1800,
            calories: 320, averageHr: 153, maxHr: 176, minHr: 120, aerobicTE: 3.4, anaerobicTE: 1.2,
            trainingLoad: 78, vo2max: 54, steps: 2600
        )]
        bundle.workoutDetails = [HelioWorkoutDetailRecord(trackId: wkStart, heartRateSamples: detailSamples)]
        let maleProf = UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 76, heightCm: 180, restingHrCalibrationBpm: 50)
        let snaps = HelioHistoryDayAggregator.buildWatchRawSnapshots(
            from: bundle,
            profile: maleProf,
            timeZone: utcCal.timeZone,
            nowEpoch: Double(wkStart + 3600)
        )
        let daySnap = try XCTUnwrap(snaps["2025-12-27"])
        XCTAssertEqual(daySnap.vo2MaxMlKgMin, 54.0)
        let nativeWk = try XCTUnwrap(daySnap.workouts.first { $0.id.hasPrefix("helio_gdsp_wk_") })
        XCTAssertEqual(nativeWk.maxHrBpm, 176)
        XCTAssertGreaterThan(nativeWk.strainScore, 0)
        XCTAssertNotNil(nativeWk.hrRecovery1MinBpm, "180s SportDetail tail must yield peak-anchored 1-min HRR")
    }

    // MARK: - v1.16.1: Health Monitor Night/Day VFC/SpO₂/FR + Compact Zepp-Style Daytime HR Home Card

    @MainActor
    func testV1161HealthMonitorNightDayAndCompactDaytimeHrHomeCard() throws {
        // 1. HomeSectionKind.heartRate auto-inserts into legacy HomeLayoutPreferences and stays visible by default
        let legacyJson = """
        {"sectionOrder":["Anillos principales","Estrés y Energía","Monitor de salud"],"hiddenSections":[],"hiddenHealthMetrics":[],"isCompactMode":false}
        """.data(using: .utf8)!
        let decodedLayout = try JSONDecoder().decode(HomeLayoutPreferences.self, from: legacyJson)
        let norm = decodedLayout.normalizedOrder
        XCTAssertTrue(norm.contains(.heartRate))
        XCTAssertTrue(decodedLayout.isSectionVisible(.heartRate))
        let stressPos = try XCTUnwrap(norm.firstIndex(of: .stressEnergy))
        let hrPos = try XCTUnwrap(norm.firstIndex(of: .heartRate))
        XCTAssertGreaterThan(hrPos, stressPos)

        // 2. WatchRawDaySnapshot Codable backward compatibility & non-regressive merge for daytime SpO₂ & FR
        let baseEp: Int64 = 1_766_793_600 // 2025-12-27 00:00:00 UTC
        let rawA = WatchRawDaySnapshot(
            dateIso: "2025-12-27",
            capturedAtEpoch: Double(baseEp + 36000),
            daytimeSpo2Samples: [TimedBiometricPoint(minuteOfDay: 660, value: 98.0, epochSec: baseEp + 660 * 60)],
            daytimeRespSamples: [TimedBiometricPoint(minuteOfDay: 720, value: 14.5, epochSec: baseEp + 720 * 60)]
        )
        let rawB = WatchRawDaySnapshot(
            dateIso: "2025-12-27",
            capturedAtEpoch: Double(baseEp + 54000),
            daytimeSpo2Samples: [TimedBiometricPoint(minuteOfDay: 900, value: 99.0, epochSec: baseEp + 900 * 60)],
            daytimeRespSamples: [TimedBiometricPoint(minuteOfDay: 960, value: 15.2, epochSec: baseEp + 960 * 60)]
        )
        let mergedRaw = WatchRawDaySnapshot.mergeNonRegressively(existing: rawA, incoming: rawB, allowExplicitClear: false)
        XCTAssertEqual(mergedRaw.daytimeSpo2Samples.count, 2)
        XCTAssertEqual(mergedRaw.daytimeRespSamples.count, 2)
        let roundTripped = try JSONDecoder().decode(WatchRawDaySnapshot.self, from: try JSONEncoder().encode(mergedRaw))
        XCTAssertEqual(roundTripped.daytimeSpo2Samples.count, 2)
        XCTAssertEqual(roundTripped.daytimeRespSamples.count, 2)

        // 3. HelioHistoryDayAggregator splits nocturnal vs daytime SpO₂ & FR cleanly without overlap
        var utcCal = Calendar(identifier: .gregorian)
        utcCal.timeZone = TimeZone(secondsFromGMT: 0)!
        var helioBundle = HelioDirectSyncBundle()
        helioBundle.spo2 = [
            HelioSpo2Record(timestamp: baseEp + 14 * 3600, spo2Pct: 98, isSleepSample: false),
            HelioSpo2Record(timestamp: baseEp + 17 * 3600, spo2Pct: 99, isSleepSample: false)
        ]
        helioBundle.breathRate = [
            HelioBreathRateRecord(timestamp: baseEp + 15 * 3600, breathRateRpm: 15)
        ]
        let maleProf = UserPhysiologyProfile(ageYears: 28, sex: .male, weightKg: 76, heightCm: 180, restingHrCalibrationBpm: 50)
        let helioSnaps = HelioHistoryDayAggregator.buildWatchRawSnapshots(
            from: helioBundle,
            profile: maleProf,
            timeZone: utcCal.timeZone,
            nowEpoch: Double(baseEp + 72000)
        )
        let helioDay = try XCTUnwrap(helioSnaps["2025-12-27"])
        XCTAssertEqual(helioDay.daytimeSpo2Samples.count, 2)
        XCTAssertEqual(helioDay.daytimeRespSamples.count, 1)

        // 4. Store healthMonitorVitalSeries (Night & Day for VFC, SpO₂, FR) + intradayHeartRateSummary (WHOOP + Watch + Workout peak)
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v1161_vitals_hr_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }
        let store = ImprovingStore(persistenceURL: tmpUrl)
        let iso = "2025-12-27"
        let sleepStart = baseEp + 60 * 60   // 01:00
        let sleepEnd = baseEp + 8 * 3600    // 08:00
        store.watchRawByDate[iso] = WatchRawDaySnapshot(
            dateIso: iso,
            capturedAtEpoch: Double(baseEp + 60000),
            sleepSession: SleepSessionDetail(
                startEpochSec: sleepStart,
                endEpochSec: sleepEnd,
                startTimeLabel: "01:00",
                endTimeLabel: "08:00",
                startDateTimeLabel: "27 dic",
                sourceName: "Apple Watch",
                sleepHrvSamples: [TimedBiometricPoint(minuteOfDay: 180, value: 84.0, epochSec: baseEp + 180 * 60)],
                sleepRespSamples: [TimedBiometricPoint(minuteOfDay: 240, value: 13.8, epochSec: baseEp + 240 * 60)],
                sleepSpo2Samples: [TimedBiometricPoint(minuteOfDay: 300, value: 97.0, epochSec: baseEp + 300 * 60)]
            ),
            restingHrBpm: 51.0,
            workouts: [
                EffortEventItem(
                    id: "wk_peak_test",
                    title: "Carrera",
                    timeRange: "18:00 - 18:30",
                    durationMin: 30,
                    avgHrBpm: 152,
                    strainScore: 11.2,
                    strainPct: 55,
                    categoryLabel: "Cardio",
                    kcal: 340,
                    startEpochSec: baseEp + 18 * 3600,
                    minHrBpm: 118,
                    maxHrBpm: 178
                )
            ],
            intradayHr5m: [
                TimedBiometricPoint(minuteOfDay: 600, value: 68.0, epochSec: baseEp + 600 * 60),
                TimedBiometricPoint(minuteOfDay: 900, value: 82.0, epochSec: baseEp + 900 * 60)
            ],
            daytimeHrvSamples: [TimedBiometricPoint(minuteOfDay: 720, value: 58.0, epochSec: baseEp + 720 * 60)],
            daytimeSpo2Samples: [TimedBiometricPoint(minuteOfDay: 780, value: 99.0, epochSec: baseEp + 780 * 60)],
            daytimeRespSamples: [] // Intentionally empty -> only Noche available for FR!
        )
        store.whoopSensorCacheByDate[iso] = WhoopBleDailySensorCache(
            dateIso: iso,
            deviceFamilyRaw: "whoop4",
            binsByMinute: [
                180: WhoopBleFiveMinBin(minuteOfDay: 180, epochSec: baseEp + 180 * 60, avgHrBpm: 49.0, minHrBpm: 47.0, maxHrBpm: 52.0, hrSampleCount: 60, rmssdMs: 88.0, rrBeatCount: 55),
                720: WhoopBleFiveMinBin(minuteOfDay: 720, epochSec: baseEp + 720 * 60, avgHrBpm: 74.0, minHrBpm: 70.0, maxHrBpm: 79.0, hrSampleCount: 60, rmssdMs: 52.0, rrBeatCount: 60)
            ],
            lastUpdatedEpoch: baseEp + 60000
        )

        let hrvNight = store.healthMonitorVitalSeries(for: .hrv, period: .night, dateIso: iso)
        let hrvDay = store.healthMonitorVitalSeries(for: .hrv, period: .day, dateIso: iso)
        let spo2Night = store.healthMonitorVitalSeries(for: .oxygenSaturation, period: .night, dateIso: iso)
        let spo2Day = store.healthMonitorVitalSeries(for: .oxygenSaturation, period: .day, dateIso: iso)
        let respNight = store.healthMonitorVitalSeries(for: .respiratoryRate, period: .night, dateIso: iso)
        let respDay = store.healthMonitorVitalSeries(for: .respiratoryRate, period: .day, dateIso: iso)

        XCTAssertEqual(hrvNight.samples.count, 1)
        XCTAssertEqual(hrvDay.samples.count, 1)
        XCTAssertEqual(spo2Night.samples.count, 1)
        XCTAssertEqual(spo2Day.samples.count, 1)
        XCTAssertEqual(respNight.samples.count, 1)
        XCTAssertTrue(respDay.samples.isEmpty, "When no daytime FR exists, day series must remain empty so only Noche is shown")

        let hrSummary = store.intradayHeartRateSummary(for: iso)
        XCTAssertTrue(hrSummary.hasData)
        XCTAssertEqual(hrSummary.samples.count, 4, "WHOOP (180, 720) + Watch (600, 900) must fuse into 4 sorted 5-min bins")
        XCTAssertEqual(hrSummary.minBpm, 49, "Card Min must match the plotted curve minimum 1:1")
        XCTAssertEqual(hrSummary.maxBpm, 82, "Card Max must match the plotted curve maximum 1:1")
        XCTAssertEqual(hrSummary.avgBpm, 68, "Card Avg must match the plotted curve mean 1:1")
        XCTAssertEqual(hrSummary.restingHrBpm, 51)
    }

    // MARK: - v1.16.2: Curved Rolling Personal Trend Zone Ribbon (Health Monitor, Trends, Biology & Home Sparklines)

    @MainActor
    func testV1162RollingTrendRibbonEngineAndPriorWindowSeries() throws {
        // 1. Upward physiological trend (HRV climbing 55 -> 85 ms) bends the ribbon upward instead of staying flat
        let prior: [Double?] = (0..<14).map { _ in 56.0 }
        let rising: [Double?] = (0..<20).map { i in 56.0 + Double(i) * 1.6 }
        let band = RollingTrendBandEngine.compute(
            priorValues: prior,
            windowValues: rising,
            anchorLow: 52.0,
            anchorHigh: 72.0
        )
        XCTAssertEqual(band.lows.count, 20)
        XCTAssertEqual(band.highs.count, 20)
        for i in 0..<20 {
            XCTAssertGreaterThan(band.highs[i], band.lows[i], "Upper contour must stay strictly above lower contour")
        }
        let startMid = (band.lows[0] + band.highs[0]) * 0.5
        let endMid = (band.lows[19] + band.highs[19]) * 0.5
        XCTAssertGreaterThan(endMid - startMid, 8.0, "Rolling trend zone must follow genuine multi-day trend drift")

        // 2. Single extreme outlier night must NOT drag the trend zone up to swallow the anomaly
        var withSpike: [Double?] = Array(repeating: 62.0, count: 14)
        withSpike[10] = 145.0
        let spikeBand = RollingTrendBandEngine.compute(
            priorValues: Array(repeating: 62.0, count: 10),
            windowValues: withSpike,
            anchorLow: 54.0,
            anchorHigh: 70.0
        )
        XCTAssertLessThan(spikeBand.highs[10], 95.0, "Outlier spike must break visibly outside the trend zone")

        // 2b. Non-negative domain clamping & upperBound (SpO₂ <= 100%, steps/sleep >= 0, Δ°C negative allowed)
        let spo2Band = RollingTrendBandEngine.compute(
            priorValues: Array(repeating: 99.0, count: 10),
            windowValues: Array(repeating: 99.2, count: 10),
            anchorLow: 95.0,
            anchorHigh: 100.0,
            upperBound: 100.0
        )
        XCTAssertTrue(spo2Band.highs.allSatisfy { $0 <= 100.0 }, "SpO₂ upper contour must stay clamped <= 100%")
        let lowDeepBand = RollingTrendBandEngine.compute(
            priorValues: Array(repeating: 15.0, count: 10),
            windowValues: Array(repeating: 12.0, count: 10),
            anchorLow: 55.0,
            anchorHigh: 115.0
        )
        XCTAssertTrue(lowDeepBand.lows.allSatisfy { $0 >= 0.0 }, "Non-negative metrics must never produce negative lower contour")
        let tempBand = RollingTrendBandEngine.compute(
            priorValues: Array(repeating: -0.3, count: 10),
            windowValues: Array(repeating: -0.4, count: 10),
            anchorLow: -0.5,
            anchorHigh: 0.5
        )
        XCTAssertTrue(tempBand.lows.allSatisfy { $0 < 0.0 }, "Signed temperature delta band must remain unconstrained below zero")

        // 3. metricWindowSeries populates 28-day priorValues for warm-starting day 0
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v1162_ribbon_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }
        let store = ImprovingStore(persistenceURL: tmpUrl)
        let cal = Calendar(identifier: .gregorian)
        let today = cal.startOfDay(for: store.selectedDate)
        for offset in 0..<40 {
            if let dt = cal.date(byAdding: .day, value: -offset, to: today) {
                let iso = store.isoFormatter.string(from: dt)
                store.realHistory[iso] = RealBiometricDaySummary(
                    dateIso: iso,
                    hrvMs: 70.0 + Double(40 - offset) * 0.4,
                    hrZoneMinutes: [0, 0, 0, 0, 0],
                    stressSeries24h: [],
                    energySeries24h: [],
                    stressSamples5m: [],
                    energySamples5m: [],
                    strengthMinutes: 0,
                    workouts: []
                )
            }
        }
        let win = store.metricWindowSeries(for: .hrv, spanDays: 14, windowPageOffset: 0)
        XCTAssertEqual(win.values.count, 14)
        XCTAssertEqual(win.priorValues.count, 28)
        XCTAssertGreaterThanOrEqual(win.priorValues.compactMap { $0 }.count, 20)
    }

    // MARK: - v1.16.3: Sleep-Anchored Physiological Night/Day Boundaries (Never Truncated or Started at 00:00)

    @MainActor
    func testV1163SleepAnchoredNightDayBoundariesAcrossMidnight() throws {
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v1163_sleep_anchored_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }
        let store = ImprovingStore(persistenceURL: tmpUrl)
        let cal = Calendar.current
        let d27Date = try XCTUnwrap(store.isoFormatter.date(from: "2025-12-27"))
        let d27Start = Int64(cal.startOfDay(for: d27Date).timeIntervalSince1970)
        let d28Start = d27Start + 86_400

        // Day 27 sleep: 03:00 -> 12:10; Day 28 sleep: 02:00 -> 10:00 (both post-midnight!)
        let d27SleepStart = d27Start + 3 * 3600
        let d27SleepEnd = d27Start + 12 * 3600 + 10 * 60
        let d28SleepStart = d28Start + 2 * 3600
        let d28SleepEnd = d28Start + 10 * 3600

        store.watchRawByDate["2025-12-27"] = WatchRawDaySnapshot(
            dateIso: "2025-12-27",
            capturedAtEpoch: Double(d28Start),
            sleepSession: SleepSessionDetail(
                startEpochSec: d27SleepStart,
                endEpochSec: d27SleepEnd,
                startTimeLabel: "03:00",
                endTimeLabel: "12:10",
                startDateTimeLabel: "27 dic",
                sourceName: "WHOOP 4.0",
                sleepHrvSamples: [
                    // Stray 00:30 pre-sleep sample MUST be stripped from Noche!
                    TimedBiometricPoint(minuteOfDay: 30, value: 44.0, epochSec: d27Start + 30 * 60),
                    TimedBiometricPoint(minuteOfDay: 300, value: 82.0, epochSec: d27Start + 5 * 3600),
                    TimedBiometricPoint(minuteOfDay: 660, value: 86.0, epochSec: d27Start + 11 * 3600)
                ],
                sleepSpo2Samples: [
                    TimedBiometricPoint(minuteOfDay: 360, value: 97.0, epochSec: d27Start + 6 * 3600)
                ]
            ),
            daytimeSpo2Samples: [
                // 01:00 BEFORE Dec 27 sleep -> belongs to Dec 26's waking day, NOT Dec 27!
                TimedBiometricPoint(minuteOfDay: 60, value: 96.0, epochSec: d27Start + 60 * 60),
                // 15:00 AFTER waking up -> belongs to Dec 27's Día!
                TimedBiometricPoint(minuteOfDay: 900, value: 99.0, epochSec: d27Start + 15 * 3600)
            ]
        )
        store.watchRawByDate["2025-12-28"] = WatchRawDaySnapshot(
            dateIso: "2025-12-28",
            capturedAtEpoch: Double(d28Start + 50000),
            sleepSession: SleepSessionDetail(
                startEpochSec: d28SleepStart,
                endEpochSec: d28SleepEnd,
                startTimeLabel: "02:00",
                endTimeLabel: "10:00",
                startDateTimeLabel: "28 dic",
                sourceName: "WHOOP 4.0",
                sleepHrvSamples: [
                    // 01:50 pre-bed sample inside Dec 28 Noche's 15m margin MUST NOT double-count in Dec 27 Día!
                    TimedBiometricPoint(minuteOfDay: 110, value: 79.0, epochSec: d28Start + 110 * 60),
                    TimedBiometricPoint(minuteOfDay: 240, value: 85.0, epochSec: d28Start + 4 * 3600)
                ]
            ),
            daytimeSpo2Samples: [
                // 00:45 on Dec 28 BEFORE Dec 28 sleep -> belongs to Dec 27's Día across midnight!
                TimedBiometricPoint(minuteOfDay: 45, value: 98.0, epochSec: d28Start + 45 * 60),
                // 13:00 on Dec 28 -> belongs to Dec 28's Día, NOT Dec 27!
                TimedBiometricPoint(minuteOfDay: 780, value: 97.0, epochSec: d28Start + 13 * 3600)
            ]
        )
        // WHOOP 5-min HRV bins across Dec 27 & Dec 28
        store.whoopSensorCacheByDate["2025-12-27"] = WhoopBleDailySensorCache(
            dateIso: "2025-12-27",
            deviceFamilyRaw: "whoop4",
            binsByMinute: [
                30: WhoopBleFiveMinBin(minuteOfDay: 30, epochSec: d27Start + 30 * 60, avgHrBpm: 72, minHrBpm: 70, maxHrBpm: 75, hrSampleCount: 60, rmssdMs: 42.0, rrBeatCount: 60),
                735: WhoopBleFiveMinBin(minuteOfDay: 735, epochSec: d27Start + 735 * 60, avgHrBpm: 68, minHrBpm: 65, maxHrBpm: 71, hrSampleCount: 60, rmssdMs: 61.0, rrBeatCount: 60),
                1410: WhoopBleFiveMinBin(minuteOfDay: 1410, epochSec: d27Start + 1410 * 60, avgHrBpm: 64, minHrBpm: 61, maxHrBpm: 68, hrSampleCount: 60, rmssdMs: 58.0, rrBeatCount: 60)
            ],
            lastUpdatedEpoch: d28Start
        )
        store.whoopSensorCacheByDate["2025-12-28"] = WhoopBleDailySensorCache(
            dateIso: "2025-12-28",
            deviceFamilyRaw: "whoop4",
            binsByMinute: [
                30: WhoopBleFiveMinBin(minuteOfDay: 30, epochSec: d28Start + 30 * 60, avgHrBpm: 62, minHrBpm: 60, maxHrBpm: 65, hrSampleCount: 60, rmssdMs: 55.0, rrBeatCount: 60),
                90: WhoopBleFiveMinBin(minuteOfDay: 90, epochSec: d28Start + 90 * 60, avgHrBpm: 60, minHrBpm: 58, maxHrBpm: 62, hrSampleCount: 60, rmssdMs: 59.0, rrBeatCount: 60),
                110: WhoopBleFiveMinBin(minuteOfDay: 110, epochSec: d28Start + 110 * 60, avgHrBpm: 54, minHrBpm: 52, maxHrBpm: 56, hrSampleCount: 60, rmssdMs: 79.0, rrBeatCount: 60),
                150: WhoopBleFiveMinBin(minuteOfDay: 150, epochSec: d28Start + 150 * 60, avgHrBpm: 50, minHrBpm: 48, maxHrBpm: 52, hrSampleCount: 60, rmssdMs: 88.0, rrBeatCount: 60)
            ],
            lastUpdatedEpoch: d28Start + 50000
        )

        // 1. Dec 27 Noche HRV: strictly inside [03:00, 12:10] (stray 00:30 excluded!)
        let d27HrvNight = store.healthMonitorVitalSeries(for: .hrv, period: .night, dateIso: "2025-12-27")
        XCTAssertEqual(d27HrvNight.samples.map(\.minuteOfDay), [300, 660])

        // 2. Dec 27 Día HRV: strictly (12:10 -> earliest Dec 28 Noche sample at 01:50) in chronological order:
        //    NO 00:30 pre-sleep D27, INCLUDES 00:30 & 01:30 of D28, EXCLUDES 01:50 (owned by D28 Noche) and 02:30!
        let d27HrvDay = store.healthMonitorVitalSeries(for: .hrv, period: .day, dateIso: "2025-12-27")
        XCTAssertEqual(d27HrvDay.samples.map(\.minuteOfDay), [735, 1410, 30, 90])

        // 2b. Dec 28 Noche HRV includes its 01:50 pre-bed sample (zero overlap with Dec 27 Día!)
        let d28HrvNight = store.healthMonitorVitalSeries(for: .hrv, period: .night, dateIso: "2025-12-28")
        XCTAssertEqual(d28HrvNight.samples.map(\.minuteOfDay), [110, 240])

        // 3. Dec 27 Día SpO₂: starts at 15:00 (excludes 01:00 pre-sleep) and includes 00:45 post-midnight before Dec 28 sleep!
        let d27Spo2Day = store.healthMonitorVitalSeries(for: .oxygenSaturation, period: .day, dateIso: "2025-12-27")
        XCTAssertEqual(d27Spo2Day.samples.map(\.minuteOfDay), [900, 45])

        // 4. Day with no sleep session returns empty Noche, and hands off 06:00 boundary symmetrically with Dec 28
        let d29Start = Int64(cal.startOfDay(for: try XCTUnwrap(cal.date(byAdding: .day, value: 2, to: d27Date))).timeIntervalSince1970)
        store.watchRawByDate["2025-12-29"] = WatchRawDaySnapshot(
            dateIso: "2025-12-29",
            capturedAtEpoch: Double(d29Start + 50000),
            daytimeSpo2Samples: [
                // 04:00 belongs to Dec 28's waking day; exact 06:00:00 and 12:00 belong to Dec 29's Día!
                TimedBiometricPoint(minuteOfDay: 240, value: 97.0, epochSec: d29Start + 4 * 3600),
                TimedBiometricPoint(minuteOfDay: 360, value: 98.0, epochSec: d29Start + 6 * 3600),
                TimedBiometricPoint(minuteOfDay: 720, value: 99.0, epochSec: d29Start + 12 * 3600)
            ]
        )
        let d29Spo2Night = store.healthMonitorVitalSeries(for: .oxygenSaturation, period: .night, dateIso: "2025-12-29")
        XCTAssertTrue(d29Spo2Night.samples.isEmpty, "Days without sleep must not invent a Noche curve")
        let d28Spo2Day = store.healthMonitorVitalSeries(for: .oxygenSaturation, period: .day, dateIso: "2025-12-28")
        XCTAssertEqual(d28Spo2Day.samples.map(\.minuteOfDay), [780, 240])
        let d29Spo2Day = store.healthMonitorVitalSeries(for: .oxygenSaturation, period: .day, dateIso: "2025-12-29")
        XCTAssertEqual(d29Spo2Day.samples.map(\.minuteOfDay), [360, 720])
    }

    // MARK: - v1.16.4: HR Card Stats 1:1 Chart Consistency Across All Modes & Helio Strap Skin Temp Accuracy

    @MainActor
    func testV1164HeartRateStatsExactMatchAndHelioSkinTemp() throws {
        // 1. Intraday HR card Mín / Media / Máx MUST match plotted curve 1:1 across ALL 3 fusion modes
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v1164_hr_temp_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }
        let store = ImprovingStore(persistenceURL: tmpUrl)
        let iso = "2025-12-27"
        let baseEp: Int64 = 1_766_793_600
        store.watchRawByDate[iso] = WatchRawDaySnapshot(
            dateIso: iso,
            capturedAtEpoch: Double(baseEp + 60000),
            workouts: [
                EffortEventItem(
                    id: "wk_spike_v1164",
                    title: "HIIT",
                    timeRange: "18:00 - 18:30",
                    durationMin: 30,
                    avgHrBpm: 150,
                    strainScore: 12.0,
                    strainPct: 60,
                    categoryLabel: "Cardio",
                    kcal: 350,
                    startEpochSec: baseEp + 18 * 3600,
                    minHrBpm: 40,
                    maxHrBpm: 192
                )
            ],
            intradayHr5m: [
                TimedBiometricPoint(minuteOfDay: 600, value: 60.0, epochSec: baseEp + 600 * 60),
                TimedBiometricPoint(minuteOfDay: 720, value: 80.0, epochSec: baseEp + 720 * 60),
                TimedBiometricPoint(minuteOfDay: 900, value: 100.0, epochSec: baseEp + 900 * 60)
            ]
        )
        store.whoopSensorCacheByDate[iso] = WhoopBleDailySensorCache(
            dateIso: iso,
            deviceFamilyRaw: "whoop4",
            binsByMinute: [
                600: WhoopBleFiveMinBin(minuteOfDay: 600, epochSec: baseEp + 600 * 60, avgHrBpm: 54.0, minHrBpm: 42.0, maxHrBpm: 170.0, hrSampleCount: 60),
                720: WhoopBleFiveMinBin(minuteOfDay: 720, epochSec: baseEp + 720 * 60, avgHrBpm: 72.0, minHrBpm: 50.0, maxHrBpm: 165.0, hrSampleCount: 60),
                900: WhoopBleFiveMinBin(minuteOfDay: 900, epochSec: baseEp + 900 * 60, avgHrBpm: 90.0, minHrBpm: 60.0, maxHrBpm: 185.0, hrSampleCount: 60)
            ],
            lastUpdatedEpoch: baseEp + 60000
        )

        for mode in [DualSensorFusionMode.autoBestOfBoth, .whoopPrimary, .appleWatchPrimary] {
            store.dualSensorFusionMode = mode
            let s = store.intradayHeartRateSummary(for: iso)
            let vals = s.samples.map(\.value)
            XCTAssertFalse(vals.isEmpty)
            XCTAssertEqual(s.minBpm, vals.min().map { Int($0.rounded()) }, "Min must match curve min in mode \(mode)")
            XCTAssertEqual(s.maxBpm, vals.max().map { Int($0.rounded()) }, "Max must match curve max in mode \(mode)")
            XCTAssertEqual(s.avgBpm, Int((vals.reduce(0, +) / Double(vals.count)).rounded()), "Avg must match curve mean in mode \(mode)")
        }

        // 2. Helio Type 46 skin temperature parser supports BOTH Layout A (timestamped u32+s16) and Layout B (env s16 + touch s16)
        let tsVal: UInt32 = UInt32(baseEp + 3 * 3600)
        let tempRawA: Int16 = 3425 // 34.25 °C
        let layoutA: [UInt8] = [
            UInt8(tsVal & 0xFF), UInt8((tsVal >> 8) & 0xFF), UInt8((tsVal >> 16) & 0xFF), UInt8((tsVal >> 24) & 0xFF),
            UInt8(bitPattern: Int8(truncatingIfNeeded: tempRawA & 0xFF)), UInt8(bitPattern: Int8(truncatingIfNeeded: (tempRawA >> 8) & 0xFF)),
            0x00, 0x00
        ]
        let parsedA = HelioHistoryParsers.parseSkinTemperature(payload: layoutA, headerTime: baseEp)
        XCTAssertEqual(parsedA.records.count, 1)
        XCTAssertEqual(parsedA.records[0].timestamp, Int64(tsVal))
        XCTAssertEqual(try XCTUnwrap(parsedA.records[0].skinCelsius), 34.25, accuracy: 0.001)

        let envRawB: Int16 = 2250  // 22.50 °C ambient
        let touchRawB: Int16 = 3418 // 34.18 °C skin
        let layoutB: [UInt8] = [
            UInt8(bitPattern: Int8(truncatingIfNeeded: envRawB & 0xFF)), UInt8(bitPattern: Int8(truncatingIfNeeded: (envRawB >> 8) & 0xFF)),
            UInt8(bitPattern: Int8(truncatingIfNeeded: touchRawB & 0xFF)), UInt8(bitPattern: Int8(truncatingIfNeeded: (touchRawB >> 8) & 0xFF)),
            0x00, 0x00, 0x00, 0x00
        ]
        let parsedB = HelioHistoryParsers.parseSkinTemperature(payload: layoutB, headerTime: baseEp + 7200)
        XCTAssertEqual(parsedB.records.count, 1)
        XCTAssertEqual(parsedB.records[0].timestamp, baseEp + 7200)
        XCTAssertEqual(try XCTUnwrap(parsedB.records[0].skinCelsius), 34.18, accuracy: 0.001)
    }

    // MARK: - v1.17.0: Friends Privacy Filter, Stealth Mode, Leaderboards, 1v1 Challenges & HR Workout Shading

    @MainActor
    func testV1170FriendsPrivacyLeaderboardChallengeAndHrWorkoutBands() throws {
        // 1. Short invite codes strictly match IMPR-/TEAM- 5-char unambiguous alphabet
        let friendCode = ImprovingFriendsService.generateShortCode(prefix: "IMPR", length: 5)
        let teamCode = ImprovingFriendsService.generateShortCode(prefix: "TEAM", length: 5)
        XCTAssertTrue(friendCode.hasPrefix("IMPR-"))
        XCTAssertEqual(friendCode.count, 10)
        XCTAssertTrue(teamCode.hasPrefix("TEAM-"))
        XCTAssertEqual(teamCode.count, 10)

        // 2. Stealth Mode guarantees ZERO payload (nil) & granular privacy toggles mask disabled metrics + serialize explicit JSON null
        let sampleDay = RealBiometricDaySummary(
            dateIso: "2026-12-28",
            restingHrBpm: 48.4,
            hrvMs: 84.2,
            asleepMinutes: 462,
            sleepPct: 88,
            strain21: 14.3,
            strainPct: 68,
            recoveryPct: 82,
            energyBankPercent: 74,
            stepsCount: 11250,
            workouts: [
                EffortEventItem(
                    id: "wk_v1170_1",
                    title: "Fútbol 7",
                    timeRange: "19:00 - 20:05",
                    durationMin: 65,
                    avgHrBpm: 158,
                    strainScore: 14.3,
                    strainPct: 68,
                    categoryLabel: "Fútbol",
                    kcal: 640
                )
            ]
        )

        var profile = SocialProfile(
            userId: "user-a",
            friendCode: "IMPR-ABCDE",
            displayName: "Aitor",
            avatarEmoji: "🏃",
            avatarColorHex: "10B981",
            wearableBadge: "WHOOP 4.0",
            stealthMode: true,
            shareRecovery: true,
            shareSleep: true,
            shareStrain: true,
            shareEnergy: true,
            shareSteps: true,
            shareWorkouts: true,
            shareAdvancedVitals: true,
            updatedAt: nil
        )
        XCTAssertNil(
            ImprovingFriendsService.buildPrivacyFilteredSnapshot(
                userId: profile.userId,
                dateIso: "2026-12-28",
                summary: sampleDay,
                profile: profile,
                wearableLabel: "WHOOP 4.0"
            ),
            "Stealth mode must NEVER produce an uploadable biometric snapshot"
        )

        profile.stealthMode = false
        profile.shareSteps = false
        profile.shareAdvancedVitals = false
        profile.shareWorkouts = false
        let filtered = try XCTUnwrap(
            ImprovingFriendsService.buildPrivacyFilteredSnapshot(
                userId: profile.userId,
                dateIso: "2026-12-28",
                summary: sampleDay,
                profile: profile,
                wearableLabel: "WHOOP 4.0"
            )
        )
        XCTAssertEqual(filtered.recoveryPct, 82)
        XCTAssertEqual(filtered.sleepPct, 88)
        XCTAssertEqual(filtered.strainPct, 68)
        XCTAssertNil(filtered.steps)
        XCTAssertNil(filtered.hrvMs)
        XCTAssertNil(filtered.rhrBpm)
        XCTAssertTrue(filtered.workoutsSummary.isEmpty)

        // Verify explicit JSON `null` encoding so PostgREST upsert clears disabled columns
        let encodedJson = String(data: try JSONEncoder().encode(filtered), encoding: .utf8) ?? ""
        XCTAssertTrue(encodedJson.contains("\"steps\":null"))
        XCTAssertTrue(encodedJson.contains("\"hrv_ms\":null"))

        // 3. Leaderboard ranks highest score first and pushes stealth users to bottom
        let friendB = SocialProfile(
            userId: "user-b", friendCode: "IMPR-22222", displayName: "Unai",
            avatarEmoji: "⚽️", avatarColorHex: "3B82F6", wearableBadge: "Apple Watch",
            stealthMode: false, shareRecovery: true, shareSleep: true, shareStrain: true,
            shareEnergy: true, shareSteps: true, shareWorkouts: true, shareAdvancedVitals: false, updatedAt: nil
        )
        let friendC = SocialProfile(
            userId: "user-c", friendCode: "IMPR-33333", displayName: "Marta",
            avatarEmoji: "🧘", avatarColorHex: "8B5CF6", wearableBadge: "Helio Strap",
            stealthMode: true, shareRecovery: true, shareSleep: true, shareStrain: true,
            shareEnergy: true, shareSteps: true, shareWorkouts: true, shareAdvancedVitals: false, updatedAt: nil
        )
        let snaps: [String: [String: SocialDailySnapshot]] = [
            "user-a": [
                "2026-12-28": SocialDailySnapshot(userId: "user-a", dateIso: "2026-12-28", recoveryPct: 82, sleepPct: 88, strainPct: 68),
                "2026-12-27": SocialDailySnapshot(userId: "user-a", dateIso: "2026-12-27", recoveryPct: 74, sleepPct: 80, strainPct: 52)
            ],
            "user-b": [
                "2026-12-28": SocialDailySnapshot(userId: "user-b", dateIso: "2026-12-28", recoveryPct: 70, sleepPct: 85, strainPct: 84),
                "2026-12-27": SocialDailySnapshot(userId: "user-b", dateIso: "2026-12-27", recoveryPct: 65, sleepPct: 78, strainPct: 76)
            ]
        ]
        let lb = ImprovingFriendsService.computeLeaderboard(
            profiles: [profile, friendB, friendC],
            snapshotsByUser: snaps,
            currentUserId: "user-a",
            metric: .strain,
            timeframe: .week7d,
            dateIsos: ["2026-12-27", "2026-12-28"]
        )
        XCTAssertEqual(lb.map(\.profile.userId), ["user-b", "user-a", "user-c"])
        XCTAssertEqual(lb[0].rank, 1)
        XCTAssertEqual(lb[0].scoreValue, 80.0, accuracy: 0.01)
        XCTAssertTrue(lb[2].isStealthHidden)

        // 4. 7-day 1v1 challenge progress totals
        let ch = SocialChallenge(
            id: "ch-1",
            challengerId: "user-a",
            opponentId: "user-b",
            metric: "strain",
            startDateIso: "2026-12-27",
            endDateIso: "2027-01-02",
            status: "active",
            createdAt: nil
        )
        let prog = ImprovingFriendsService.computeChallengeProgress(
            challenge: ch,
            myUserId: "user-a",
            snapshotsByUser: snaps,
            todayIso: "2026-12-28"
        )
        XCTAssertEqual(prog.daysTotal, 7)
        XCTAssertEqual(prog.daysElapsed, 2)
        XCTAssertEqual(prog.myTotal, 120.0, accuracy: 0.01)
        XCTAssertEqual(prog.opponentTotal, 160.0, accuracy: 0.01)
        XCTAssertFalse(prog.myWinning)

        // 5. Intraday HR summary emits clipped workoutBands for workouts & naps
        let tmpUrl = FileManager.default.temporaryDirectory
            .appendingPathComponent("improving_v1170_hr_bands_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tmpUrl) }
        let store = ImprovingStore(persistenceURL: tmpUrl)
        let cal = Calendar.current
        let dayStart = Int64(cal.startOfDay(for: try XCTUnwrap(store.isoFormatter.date(from: "2026-12-28"))).timeIntervalSince1970)
        store.watchRawByDate["2026-12-28"] = WatchRawDaySnapshot(
            dateIso: "2026-12-28",
            capturedAtEpoch: Double(dayStart + 75_000),
            workouts: [
                EffortEventItem(
                    id: "wk_band_1",
                    title: "Fútbol 7",
                    timeRange: "19:00 - 20:05",
                    durationMin: 65,
                    avgHrBpm: 158,
                    strainScore: 14.3,
                    strainPct: 68,
                    categoryLabel: "Fútbol",
                    kcal: 640,
                    startEpochSec: dayStart + 19 * 3600
                )
            ],
            intradayHr5m: [
                TimedBiometricPoint(minuteOfDay: 1140, value: 155.0, epochSec: dayStart + 1140 * 60),
                TimedBiometricPoint(minuteOfDay: 1170, value: 164.0, epochSec: dayStart + 1170 * 60)
            ]
        )
        let hrSummary = store.intradayHeartRateSummary(for: "2026-12-28")
        XCTAssertEqual(hrSummary.workoutBands.count, 1)
        XCTAssertEqual(hrSummary.workoutBands[0].title, "Fútbol 7")
        XCTAssertEqual(hrSummary.workoutBands[0].range, 1140...1205)
        XCTAssertFalse(hrSummary.workoutBands[0].isNap)
        XCTAssertTrue(MainTab.allCases.contains(.amigos))
    }

    // MARK: - v1.17.1: Strong Password Policy, Cryptographic Nonce/SHA256 & JWT AAL2 MFA Inspection

    func testV1171PasswordStrengthNonceSha256AndJwtAalParsing() {
        // 1. Password policy rejects short, letters-only, or common weak passwords
        XCTAssertFalse(ImprovingFriendsService.evaluatePasswordStrength("abc123").isValidForSignup)
        XCTAssertFalse(ImprovingFriendsService.evaluatePasswordStrength("password123").isValidForSignup)
        XCTAssertFalse(ImprovingFriendsService.evaluatePasswordStrength("12345678").isValidForSignup)
        XCTAssertFalse(ImprovingFriendsService.evaluatePasswordStrength("onlyletters").isValidForSignup)
        XCTAssertFalse(ImprovingFriendsService.evaluatePasswordStrength("aaaaaaaa").isValidForSignup)

        let strong = ImprovingFriendsService.evaluatePasswordStrength("Impr0v!ng2026")
        XCTAssertTrue(strong.isValidForSignup)
        XCTAssertEqual(strong.score, 4)

        // 2. Cryptographic nonce & deterministic SHA-256 hex digest for Sign in with Apple
        let n1 = ImprovingFriendsService.generateRandomNonce(length: 32)
        let n2 = ImprovingFriendsService.generateRandomNonce(length: 32)
        XCTAssertEqual(n1.count, 32)
        XCTAssertNotEqual(n1, n2)
        let h1 = ImprovingFriendsService.sha256Hex("abc")
        XCTAssertEqual(h1, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")

        // 3. JWT AAL claim parser detects aal1 vs aal2 cleanly (base64url without padding)
        func makeFakeJwt(payloadJson: String) -> String {
            let hdr = Data("{\"alg\":\"ES256\"}".utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            let body = Data(payloadJson.utf8).base64EncodedString()
                .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            return "\(hdr).\(body).sig"
        }
        XCTAssertEqual(ImprovingFriendsService.extractJwtAal(from: makeFakeJwt(payloadJson: "{\"sub\":\"u1\",\"aal\":\"aal2\"}")), "aal2")
        XCTAssertEqual(ImprovingFriendsService.extractJwtAal(from: makeFakeJwt(payloadJson: "{\"sub\":\"u1\",\"aal\":\"aal1\"}")), "aal1")
        XCTAssertEqual(ImprovingFriendsService.extractJwtAal(from: "malformed"), "aal1")

        // 4. Deep-link auth callback parser handles both fragment (#access_token=...) and query (?token_hash=...)
        let fragUrl = URL(string: "improving://auth-callback#access_token=at123&refresh_token=rt456&type=recovery&expires_in=3600")!
        let fragParams = ImprovingFriendsService.parseAuthCallbackParameters(from: fragUrl)
        XCTAssertEqual(fragParams["access_token"], "at123")
        XCTAssertEqual(fragParams["refresh_token"], "rt456")
        XCTAssertEqual(fragParams["type"], "recovery")

        let queryUrl = URL(string: "improving://auth-callback?token_hash=th999&type=signup")!
        let queryParams = ImprovingFriendsService.parseAuthCallbackParameters(from: queryUrl)
        XCTAssertEqual(queryParams["token_hash"], "th999")
        XCTAssertEqual(queryParams["type"], "signup")
    }

    // MARK: - v1.18.0: CORE Biometric Mascot 7-State Resolver & Priority Rules

    func testV1180CoreMascotStateResolutionAllSevenStates() {
        // 1. Voice call takes highest priority over everything
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 92, hasRecoveryData: true, isThinking: true, isVoiceCall: true, justCompletedGoal: true, hourOfDay: 14),
            .voiceCall
        )
        // 2. Active AI thinking -> analyzing vortex
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 88, hasRecoveryData: true, isThinking: true, isVoiceCall: false, justCompletedGoal: true, hourOfDay: 14),
            .analyzing
        )
        // 3. Completed goal / applied AI action -> celebratory effervescence
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 62, hasRecoveryData: true, isThinking: false, isVoiceCall: false, justCompletedGoal: true, hourOfDay: 14),
            .goalCompleted
        )
        // 4. Night window (23:00-05:59) -> rest / sleep calm indigo mode
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 85, hasRecoveryData: true, isThinking: false, isVoiceCall: false, justCompletedGoal: false, hourOfDay: 1),
            .restSleep
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 65, hasRecoveryData: true, isThinking: false, isVoiceCall: false, justCompletedGoal: false, hourOfDay: 23),
            .restSleep
        )
        // 5. Daytime optimal recovery (>=80%) -> highEnergy
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 86, hasRecoveryData: true, isThinking: false, isVoiceCall: false, justCompletedGoal: false, hourOfDay: 10),
            .highEnergy
        )
        // 6. Daytime moderate recovery (50-79%) or missing data -> defaultState
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 64, hasRecoveryData: true, isThinking: false, isVoiceCall: false, justCompletedGoal: false, hourOfDay: 12),
            .defaultState
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: nil, hasRecoveryData: false, isThinking: false, isVoiceCall: false, justCompletedGoal: false, hourOfDay: 12),
            .defaultState
        )
        // 7. Daytime low recovery (<50%) -> fatigue
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 34, hasRecoveryData: true, isThinking: false, isVoiceCall: false, justCompletedGoal: false, hourOfDay: 15),
            .fatigue
        )
        // All 14 cases covered (7 base + 7 physiological states, excluding immuneAlert)
        XCTAssertEqual(CoreMascotState.allCases.count, 14)

        // New physiological states & strict priority resolution
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 85, hasRecoveryData: true, isThinking: false, isLiveWorkoutActive: true, hourOfDay: 18),
            .liveWorkout
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 70, hasRecoveryData: true, isThinking: false, isVagalBreathingActive: true, hourOfDay: 20),
            .vagalCalm
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: nil, hasRecoveryData: false, isThinking: false, isMorningCalibrating: true, hourOfDay: 8),
            .morningCalibrating
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 78, hasRecoveryData: true, isThinking: false, isHighStressActive: true, hourOfDay: 15),
            .highStress
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 82, hasRecoveryData: true, isThinking: false, isLowBatteryCritical: true, hourOfDay: 21),
            .lowBattery
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 72, hasRecoveryData: true, isThinking: false, isOverreachingActive: true, hourOfDay: 19),
            .overreaching
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 88, hasRecoveryData: true, isThinking: false, isPeakWindowActive: true, hourOfDay: 10),
            .peakWindow
        )
        XCTAssertEqual(
            CoreMascotState.resolve(recoveryPct: 68, hasRecoveryData: true, isThinking: false, isDeepRestCalm: true, hourOfDay: 21),
            .vagalCalm
        )
    }

    @MainActor
    func testCoreMascotExitsNightModeImmediatelyOnceSleepOrRecoveryArrives() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("core_mascot_wake_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }
        let store = ImprovingStore(persistenceURL: tempURL, headlessBackground: true)

        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: Date())
        let lightsOut0030 = cal.date(byAdding: .minute, value: 30, to: todayStart)!
        let morning0830 = cal.date(byAdding: .minute, value: 8 * 60 + 30, to: todayStart)!
        let wakeIso = SmartWakeEngine.wakeDateIso(forLightsOut: lightsOut0030)

        // 1. User tapped Lights Out at 00:30, no sleep/recovery recorded yet -> still in night mode
        store.beginLightsOutSleep(at: lightsOut0030)
        XCTAssertNotNil(store.activeLightsOutDate(now: morning0830))
        XCTAssertTrue(store.isBedtimeRestModeActive(now: morning0830))
        XCTAssertEqual(store.liveCoreMascotState(now: morning0830), .restSleep)

        // 2. At 08:30, sleep + optimal recovery (88%) syncs -> MUST immediately switch to .highEnergy (NOT wait until 14:30!)
        var day = RealBiometricDaySummary(dateIso: wakeIso)
        day.asleepMinutes = 450
        day.recoveryPct = 88
        day.sleepPct = 90
        store.realHistory[wakeIso] = day
        store.dayOffset = 0

        XCTAssertNil(store.activeLightsOutDate(now: morning0830))
        XCTAssertFalse(store.isBedtimeRestModeActive(now: morning0830))
        XCTAssertEqual(store.liveCoreMascotState(now: morning0830), .highEnergy)

        // Raw lights-out timestamp MUST still be preserved for exact sleep-latency calculations
        XCTAssertNotNil(store.notificationSettings.bedtimeLightsOutEpochByWakeDate[wakeIso])

        // 3. Low recovery (<50%) immediately triggers .fatigue
        day.recoveryPct = 38
        store.realHistory[wakeIso] = day
        XCTAssertEqual(store.liveCoreMascotState(now: morning0830), .fatigue)
    }

    // MARK: - v1.19.1: Helio Strap Skin Temperature Full-Night Protection, Cross-Midnight Union & Isolated Baseline

    func testV1191HelioSkinTempProtectionAndBaselineParity() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!

        // 1. Sparse incremental waking-edge fragment (15 min) must NEVER overwrite a full 420-min verified night!
        let sleepStart: Int64 = 1_798_502_400 // 2026-12-29 00:00:00 UTC
        let sleepEnd: Int64 = sleepStart + 7 * 3600 // 07:00:00 UTC
        var fullNightTemps: [HelioSkinTempRecord] = []
        for m in 0..<420 {
            let ts = sleepStart + Int64(m * 60)
            // Realistic stable nocturnal skin temp ~34.00 °C
            fullNightTemps.append(HelioSkinTempRecord(timestamp: ts, skinCelsius: 34.00, ambientCelsius: nil))
        }
        let fullCalc = HelioHistoryDayAggregator.computeNocturnalHelioSkinTemp(
            allTemp: fullNightTemps,
            sleepStart: sleepStart,
            sleepEnd: sleepEnd,
            stages: [],
            offWristEpochs: []
        )
        XCTAssertNotNil(fullCalc)
        XCTAssertEqual(fullCalc?.meanC ?? 0, 34.00, accuracy: 0.01)
        XCTAssertEqual(fullCalc?.sampleCount, 420)

        // Sparse 15-min waking edge fragment must be rejected (< 30 min minimum)
        var sparseEdgeTemps: [HelioSkinTempRecord] = []
        for m in 405..<420 {
            sparseEdgeTemps.append(HelioSkinTempRecord(timestamp: sleepStart + Int64(m * 60), skinCelsius: 35.30, ambientCelsius: nil))
        }
        let sparseCalc = HelioHistoryDayAggregator.computeNocturnalHelioSkinTemp(
            allTemp: sparseEdgeTemps,
            sleepStart: sleepStart,
            sleepEnd: sleepEnd,
            stages: [],
            offWristEpochs: []
        )
        XCTAssertNil(sparseCalc)

        // 2. Non-regressive merge protects fuller verified night even if an incoming snapshot has fewer samples
        let existingFull = WatchRawDaySnapshot(
            dateIso: "2026-12-29",
            wristTempAbsoluteC: 34.00,
            wristTempSampleCount: 420,
            primaryWearableSourceLabel: "Amazfit Helio Strap",
            wristTempSourceIsHelio: true
        )
        let incomingSparse = WatchRawDaySnapshot(
            dateIso: "2026-12-29",
            wristTempAbsoluteC: 35.20,
            wristTempSampleCount: 35,
            primaryWearableSourceLabel: "Amazfit Helio Strap",
            wristTempSourceIsHelio: true
        )
        let merged = WatchRawDaySnapshot.mergeNonRegressively(existing: existingFull, incoming: incomingSparse)
        XCTAssertEqual(merged.wristTempAbsoluteC ?? 0, 34.00, accuracy: 0.01)
        XCTAssertEqual(merged.wristTempSampleCount, 420)

        // 3. Reconciler isolates verified direct Helio BLE nights from corrupted legacy cold nights (32.8 °C -> no fake +1.2 °C!)
        var watchRaw: [String: WatchRawDaySnapshot] = [:]
        // 5 legacy unverified cold-contaminated nights at 32.8 °C (wristTempSampleCount == nil)
        for day in 18...22 {
            let iso = String(format: "2026-12-%02d", day)
            let dt = AppFormatters.parseIsoDay(iso, calendar: cal)!
            let sEp = Int64(dt.timeIntervalSince1970)
            let eEp = sEp + 7 * 3600
            watchRaw[iso] = WatchRawDaySnapshot(
                dateIso: iso,
                asleepMinutes: 420,
                inBedMinutes: 430,
                deepMinutes: 90,
                remMinutes: 100,
                coreMinutes: 230,
                awakeMinutes: 10,
                sleepSession: SleepSessionDetail(startEpochSec: sEp, endEpochSec: eEp, sourceName: "Amazfit Helio Strap"),
                wristTempAbsoluteC: 32.80,
                wristTempSampleCount: nil,
                primaryWearableSourceLabel: "Amazfit Helio Strap",
                wristTempSourceIsHelio: true
            )
        }
        // 5 verified direct Helio BLE nights at 34.00 °C + tonight at 34.10 °C -> must show +0.1 °C (NOT +1.2 °C!)
        for day in 23...28 {
            let iso = String(format: "2026-12-%02d", day)
            let dt = AppFormatters.parseIsoDay(iso, calendar: cal)!
            let sEp = Int64(dt.timeIntervalSince1970)
            let eEp = sEp + 7 * 3600
            let tempC = (day == 28) ? 34.10 : 34.00
            watchRaw[iso] = WatchRawDaySnapshot(
                dateIso: iso,
                asleepMinutes: 420,
                inBedMinutes: 430,
                deepMinutes: 90,
                remMinutes: 100,
                coreMinutes: 230,
                awakeMinutes: 10,
                sleepSession: SleepSessionDetail(startEpochSec: sEp, endEpochSec: eEp, sourceName: "Amazfit Helio Strap"),
                wristTempAbsoluteC: tempC,
                wristTempSampleCount: 420,
                primaryWearableSourceLabel: "Amazfit Helio Strap",
                wristTempSourceIsHelio: true
            )
        }
        let reconciled = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: watchRaw,
            whoopCacheByDate: [:],
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: UserPhysiologyProfile(),
                fusionMode: .appleWatchPrimary,
                hrvMethod: .bevel,
                calendar: cal,
                nowEpoch: Double(sleepEnd + 3600)
            )
        )
        XCTAssertEqual(reconciled["2026-12-28"]?.wristTempDeltaC ?? 99.0, 0.1, accuracy: 0.05)
    }

    func testV1230HelioNocturnalHrvProtectionAndFriendsPhase2Analytics() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let sleepStart: Int64 = 1_798_416_000 // 2026-12-28 00:00:00 UTC
        let sleepEnd: Int64 = sleepStart + 7 * 3600

        // 1. Pre-bed (-10m) & post-wake (+20m) low awake RMSSD readings (28–32 ms) MUST NOT drag down sleeping RMSSD (80 ms)!
        var rmssdRecords: [HelioHrvRmssdRecord] = []
        for m in -15..<0 {
            rmssdRecords.append(HelioHrvRmssdRecord(timestamp: sleepStart + Int64(m * 60), tzQuarters: 0, rmssdMs: 30))
        }
        for m in 0..<420 where m % 5 == 0 {
            rmssdRecords.append(HelioHrvRmssdRecord(timestamp: sleepStart + Int64(m * 60), tzQuarters: 0, rmssdMs: (m % 10 == 0) ? 70 : 90))
        }
        for m in 425..<450 {
            rmssdRecords.append(HelioHrvRmssdRecord(timestamp: sleepStart + Int64(m * 60), tzQuarters: 0, rmssdMs: 28))
        }
        let hrvRes = HelioHistoryDayAggregator.computeNocturnalHelioHrv(
            allRmssd: rmssdRecords,
            allSdnn: [],
            sleepStart: sleepStart,
            sleepEnd: sleepEnd,
            stages: [],
            offWristEpochs: [],
            minuteOfDayFor: { Int(($0 - sleepStart) / 60) % 1440 }
        )
        XCTAssertNotNil(hrvRes)
        // Exact arithmetic mean of 70 & 90 = 80.0 ms (not geometric ~79.37, and not dragged down to ~60 ms by post-wake 28 ms!)
        XCTAssertEqual(hrvRes?.hrvMs ?? 0, 80.0, accuracy: 0.5)
        XCTAssertEqual(hrvRes?.points.count, 84)

        // 2. Sparse incremental Helio BLE sync (3 post-wake readings) must NEVER overwrite a fuller 84-sample night!
        let existingFull = WatchRawDaySnapshot(
            dateIso: "2026-12-28",
            hrvMs: 80.0,
            hrvMethodLabel: "RMSSD · Helio BLE (Histórico directo)",
            hrvSampleCount: 84,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        let incomingTiny = WatchRawDaySnapshot(
            dateIso: "2026-12-28",
            hrvMs: 31.0,
            hrvMethodLabel: "RMSSD · Helio BLE (Histórico directo)",
            hrvSampleCount: 3,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        let mergedHrv = WatchRawDaySnapshot.mergeNonRegressively(existing: existingFull, incoming: incomingTiny)
        XCTAssertEqual(mergedHrv.hrvMs ?? 0, 80.0, accuracy: 0.1)
        XCTAssertEqual(mergedHrv.hrvSampleCount, 84)

        // 3. Reconciler auto-heals a previously corrupted Helio night whose `hrvMs` was clobbered to 31 ms while
        //    `sleepSession.sleepHrvSamples` still retains the sleeping readings + old post-wake contamination!
        var corruptedCurve: [TimedBiometricPoint] = (0..<20).map { i in
            let ep = sleepStart + Int64(i * 1200)
            return TimedBiometricPoint(minuteOfDay: (i * 20) % 1440, value: 82.0, epochSec: ep)
        }
        corruptedCurve.append(TimedBiometricPoint(minuteOfDay: 440, value: 26.0, epochSec: sleepEnd + 1200))
        let corruptedRaw = WatchRawDaySnapshot(
            dateIso: "2026-12-28",
            asleepMinutes: 420,
            inBedMinutes: 430,
            sleepSession: SleepSessionDetail(
                startEpochSec: sleepStart,
                endEpochSec: sleepEnd,
                sourceName: "Amazfit Helio Strap",
                sleepHrvSamples: corruptedCurve
            ),
            hrvMs: 31.0,
            hrvMethodLabel: "RMSSD · Helio BLE (Histórico directo)",
            hrvSampleCount: 2,
            restingHrBpm: 50.0,
            primaryWearableSourceLabel: "Amazfit Helio Strap"
        )
        let healed = DualSensorFusionEngine.reconcileHistory(
            watchRawByDate: ["2026-12-28": corruptedRaw],
            whoopCacheByDate: [:],
            existingHistory: [:],
            config: DualSensorFusionEngine.ReconcileConfig(
                profile: UserPhysiologyProfile(),
                fusionMode: .appleWatchPrimary,
                hrvMethod: .bevel,
                calendar: cal,
                bypassMorningLock: true,
                nowEpoch: Double(sleepEnd + 3600)
            )
        )
        XCTAssertEqual(healed["2026-12-28"]?.hrvMs ?? 0, 82.0, accuracy: 0.5)
        XCTAssertEqual(healed["2026-12-28"]?.sleepSession?.sleepHrvSamples.count, 20)

        // 4. Friends Phase 2 analytics: consistency duel scoring + cooperative circle goal progress
        let snaps: [String: [String: SocialDailySnapshot]] = [
            "me": [
                "2026-12-27": SocialDailySnapshot(userId: "me", dateIso: "2026-12-27", recoveryPct: 80, sleepPct: 85, strainPct: 70, steps: 9000),
                "2026-12-28": SocialDailySnapshot(userId: "me", dateIso: "2026-12-28", recoveryPct: 76, sleepPct: 82, strainPct: 60, steps: 11000)
            ],
            "rival": [
                "2026-12-27": SocialDailySnapshot(userId: "rival", dateIso: "2026-12-27", recoveryPct: 72, sleepPct: 75, strainPct: 80, steps: 6000),
                "2026-12-28": SocialDailySnapshot(userId: "rival", dateIso: "2026-12-28", recoveryPct: 84, sleepPct: 79, strainPct: 50, steps: 8000)
            ]
        ]
        let consistencyDuel = SocialChallenge(
            id: "ch-v1230",
            challengerId: "me",
            opponentId: "rival",
            metric: "recovery",
            startDateIso: "2026-12-27",
            endDateIso: "2026-12-28",
            status: "active",
            scoringMode: SocialChallengeScoringMode.consistency.rawValue
        )
        let prog = ImprovingFriendsService.computeChallengeProgress(
            challenge: consistencyDuel,
            myUserId: "me",
            snapshotsByUser: snaps,
            todayIso: "2026-12-28",
            calendar: cal
        )
        XCTAssertEqual(prog.dailyBreakdown.count, 2)
        XCTAssertEqual(prog.myDaysWon, 1)
        XCTAssertEqual(prog.opponentDaysWon, 1)
        XCTAssertTrue(prog.isTied)

        let pMe = SocialProfile(
            userId: "me", friendCode: "IMPR-AAAAA", displayName: "Yo",
            avatarEmoji: "⚡", avatarColorHex: "10B981", wearableBadge: "Helio Strap",
            stealthMode: false, shareRecovery: true, shareSleep: true, shareStrain: true,
            shareEnergy: true, shareSteps: true, shareWorkouts: true, shareAdvancedVitals: true, updatedAt: nil
        )
        let pRival = SocialProfile(
            userId: "rival", friendCode: "IMPR-BBBBB", displayName: "Rival",
            avatarEmoji: "🔥", avatarColorHex: "3B82F6", wearableBadge: "WHOOP 4.0",
            stealthMode: false, shareRecovery: true, shareSleep: true, shareStrain: true,
            shareEnergy: true, shareSteps: true, shareWorkouts: true, shareAdvancedVitals: false, updatedAt: nil
        )
        let goal = SocialCircleGoal(
            id: "g-1",
            circleId: "c-1",
            createdBy: "me",
            title: "30k pasos en equipo",
            metric: SocialCircleGoalMetric.steps.rawValue,
            targetValue: 30_000,
            startDateIso: "2026-12-27",
            endDateIso: "2026-12-28",
            createdAt: nil
        )
        let goalProg = ImprovingFriendsService.computeCircleGoalProgress(
            goal: goal,
            members: [pMe, pRival],
            snapshotsByUser: snaps,
            currentUserId: "me",
            todayIso: "2026-12-28",
            calendar: cal
        )
        XCTAssertEqual(goalProg.currentValue, 34_000, accuracy: 0.1)
        XCTAssertTrue(goalProg.isCompleted)
    }

    func testV1230HelioNocturnalHrvProtectionAndFriendsPhase2Analytics() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let sleepStart: Int64 = 1_798_416_000 // 2026-12-28 00:00:00 UTC
        let sleepEnd: Int64 = sleepStart + 7 * 3600

        // 1. Pre-bed (-10m) & post-wake (+20m) low awake RMSSD readings (28–32 ms) MUST NOT drag down sleeping RMSSD (80 ms)!
        var rmssdRecords: [HelioHrvRmssdRecord] = []
        for m in -15..<0 {
            rmssdRecords.append(HelioHrvRmssdRecord(timestamp: sleepStart + Int64(m * 60), tzQuarters: 0, rmssdMs: 30))
        }
        for m in 0..<420 where m % 5 == 0 {
            rmssdRecords.append(HelioHrvRmssdRecord(timestamp: sleepStart + Int64(m * 60), tzQuarters: 0, rmssdMs: (m % 10 == 0) ? 70 : 90))
        }
        for m in 425..<450 {
            rmssdRecords.append(HelioHrvRmssdRecord(timestamp: sleepStart + Int64(m * 60), tzQuarters: 0, rmssdMs: 28))
        }
        let hrvRes = HelioHistoryDayAggregator.computeNocturnalHelioHrv(
            allRmssd: rmssdRecords,
            allSdnn: [],
            sleepStart: sleepStart,
            sleepEnd: sleepEnd,
            stages: [],
            offWristEpochs: [],
            sleepMidEpoch: (sleepStart + sleepEnd) / 2,
            method: .bevel
        )
        XCTAssertNotNil(hrvRes)
        if let h = hrvRes {
            XCTAssertGreaterThan(h.hrvMs, 72.0)
            XCTAssertLessThan(h.hrvMs, 88.0)
        }
    }

    @MainActor
    func testV1240DualFlavorAppleIntelligenceV2AndUgcModeration() throws {
        // 1. Apple Intelligence v2 intent classifier routes domain questions accurately
        XCTAssertEqual(ApplePromptIntent.classify("¿Por qué bajó mi sueño profundo y la latencia anoche?"), .sleep)
        XCTAssertEqual(ApplePromptIntent.classify("¿Qué debería cenar para llegar a mi objetivo de proteína y kcal?"), .nutrition)
        XCTAssertEqual(ApplePromptIntent.classify("¿Qué rutina de fuerza hago hoy si tengo piernas fatigadas?"), .fitness)
        XCTAssertEqual(ApplePromptIntent.classify("¿Qué significa mi vitamina D, ferritina y HbA1c en la analítica?"), .biologyLabs)
        XCTAssertEqual(ApplePromptIntent.classify("¿Por qué está baja mi recuperación y VFC hoy?"), .recovery)
        XCTAssertEqual(ApplePromptIntent.classify("Mi estrés mental y batería corporal hoy"), .stressEnergy)

        // 2. Intent-scoped context precomputes exact baseline deltas & injects recovery drivers, muscles & labs
        let sampleJson = """
        {
          "fecha_seleccionada": "2026-12-30",
          "perfil": { "edad": 25, "peso_kg": 72.0, "meta_sueno_h": 8.0 },
          "metricas_hoy": { "recuperacion_pct": 84, "vfc_ms": 88.0, "fc_reposo_ppm": 48.0, "sueno_pct": 90, "sueno_duracion": "7h 52m" },
          "lineas_base_7d_30d": { "recuperacion_media_30d": 72, "vfc_media_30d": 75.0, "fcr_media_30d": 51.0 },
          "precision_y_confianza": {
            "drivers_recuperacion": [
              { "factor": "VFC nocturna", "delta_pts": 11, "detalle": "+17% vs base" }
            ]
          },
          "frescura_muscular": {
            "musculos_frescos": ["Pectorales", "Espalda"],
            "musculos_fatigados": ["Cuádriceps"],
            "auto_deload_activo": false
          },
          "analiticas_recientes": [
            { "nombre": "Vitamina D (25-OH)", "valor": 24.0, "unidad": "ng/mL", "estado": "Bajo" }
          ]
        }
        """
        let recBrief = AppleIntelligenceCoachService.buildIntentScopedBiometricSummary(
            from: sampleJson,
            userName: "Aitor",
            intent: .recovery
        )
        XCTAssertTrue(recBrief.contains("+12% vs base 72%"))
        XCTAssertTrue(recBrief.contains("VFC nocturna (+11 pts)"))

        let fitBrief = AppleIntelligenceCoachService.buildIntentScopedBiometricSummary(
            from: sampleJson,
            userName: "Aitor",
            intent: .fitness
        )
        XCTAssertTrue(fitBrief.contains("Pectorales"))
        XCTAssertTrue(fitBrief.contains("Cuádriceps"))

        let labBrief = AppleIntelligenceCoachService.buildIntentScopedBiometricSummary(
            from: sampleJson,
            userName: "Aitor",
            intent: .biologyLabs
        )
        XCTAssertTrue(labBrief.contains("Vitamina D (25-OH)"))

        // 3. Expanded local blood lab clinical parser extracts key Spanish biomarkers
        let ocrLabText = """
        RESULTADOS ANALITICA GENERAL
        Glucosa basal: 86 mg/dL
        HbA1c: 5,1 %
        Vitamina D (25-OH): 26,4 ng/mL
        Ferritina: 92 ng/mL
        TSH: 1,85 uUI/mL
        Colesterol HDL: 64 mg/dL
        Colesterol LDL: 98 mg/dL
        """
        let parsedLabs = AppleIntelligenceCoachService.parseExpandedLabBiomarkersLocally(from: ocrLabText)
        XCTAssertGreaterThanOrEqual(parsedLabs.count, 6)
        let vitD = try XCTUnwrap(parsedLabs.first(where: { $0.name.contains("Vitamina D") }))
        XCTAssertEqual(vitD.value, 26.4, accuracy: 0.05)
        XCTAssertEqual(vitD.status, .low)

        // 4. AppDistributionChannel engine availability & legal/medical metadata invariants
        XCTAssertFalse(AppDistributionChannel.medicalDisclaimerShort.isEmpty)
        XCTAssertGreaterThanOrEqual(AppDistributionChannel.scientificReferences.count, 4)
        XCTAssertTrue(CoachAIEngine.availableCases.contains(.appleIntelligence))
        XCTAssertTrue(CoachAIEngine.availableCases.contains(.disabled))
        if AppDistributionChannel.isAppStoreBuild {
            XCTAssertFalse(AppDistributionChannel.supportsCloudGemini)
            XCTAssertFalse(AppDistributionChannel.supportsProprietaryWearableProtocols)
            XCTAssertFalse(AppDistributionChannel.supportsTestFlightUpdater)
            XCTAssertFalse(CoachAIEngine.availableCases.contains(.gemini))
            XCTAssertFalse(CoachAIEngine.availableCases.contains(.hybrid))
            XCTAssertEqual(CoachAIEngine.gemini.resolvedForCurrentBuild, .appleIntelligence)
        } else {
            XCTAssertTrue(AppDistributionChannel.supportsCloudGemini)
            XCTAssertTrue(AppDistributionChannel.supportsProprietaryWearableProtocols)
            XCTAssertTrue(AppDistributionChannel.supportsTestFlightUpdater)
            XCTAssertEqual(CoachAIEngine.availableCases.count, 4)
        }

        // 5. Amigos UGC Moderation: blocked users are immediately filtered out of acceptedFriends, requests & challenges
        let svc = ImprovingFriendsService(useKeychain: false)
        svc.session = SocialAuthSession(
            accessToken: "a.b.c",
            refreshToken: "r",
            userId: "me",
            email: "me@example.com",
            expiresAtEpoch: Date().timeIntervalSince1970 + 3600
        )
        let goodProf = SocialProfile(
            userId: "good", friendCode: "IMPR-11111", displayName: "Ana",
            avatarEmoji: "🏃", avatarColorHex: "10B981", wearableBadge: "Apple Watch",
            stealthMode: false, shareRecovery: true, shareSleep: true, shareStrain: true,
            shareEnergy: true, shareSteps: true, shareWorkouts: true, shareAdvancedVitals: false, updatedAt: nil
        )
        let badProf = SocialProfile(
            userId: "bad", friendCode: "IMPR-22222", displayName: "Spammer",
            avatarEmoji: "🔥", avatarColorHex: "EF4444", wearableBadge: "iPhone",
            stealthMode: false, shareRecovery: true, shareSleep: true, shareStrain: true,
            shareEnergy: true, shareSteps: true, shareWorkouts: true, shareAdvancedVitals: false, updatedAt: nil
        )
        svc.profilesById = ["good": goodProf, "bad": badProf]
        svc.friendships = [
            SocialFriendship(id: "f1", requesterId: "me", addresseeId: "good", status: "accepted", createdAt: nil),
            SocialFriendship(id: "f2", requesterId: "me", addresseeId: "bad", status: "accepted", createdAt: nil)
        ]
        XCTAssertEqual(svc.acceptedFriends.count, 2)
        svc.blockedUserIds.insert("bad")
        XCTAssertEqual(svc.acceptedFriends.map(\.userId), ["good"])
        XCTAssertNil(svc.snapshot(for: "bad", dateIso: "2026-12-30"))
        XCTAssertEqual(SocialReportReason.allCases.count, 5)
    }
}
