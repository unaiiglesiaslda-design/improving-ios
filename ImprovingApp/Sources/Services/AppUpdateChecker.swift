import Foundation

/// Immutable metadata published by CI (`version.json` on GitHub Releases) after each successful TestFlight upload.
struct AppUpdateManifest: Codable, Equatable, Sendable {
    let version: String
    let build: Int
    let notes: String?
    let publishedAtEpoch: Double?
    let testflightUrl: String?

    var releaseKey: String { "\(version)#\(build)" }

    /// Apple TestFlight typically takes 2–5 minutes after `altool` upload to finish processing a new build.
    var isLikelyProcessingInTestFlight: Bool {
        guard let ep = publishedAtEpoch, ep > 0 else { return false }
        let ageSec = Date().timeIntervalSince1970 - ep
        return ageSec >= 0 && ageSec < 240.0
    }
}

/// Zero-secret, zero-cache HTTPS checker that compares the installed TestFlight `(version, build)` against the
/// latest release manifest published by GitHub Actions after a successful TestFlight upload.
enum AppUpdateChecker {
    static let defaultFeedURLString = "https://github.com/unaiiglesiaslda-design/improving-ios/releases/latest/download/version.json"
    static let testFlightAppURL = URL(string: "itms-beta://")!
    static let testFlightWebFallbackURL = URL(string: "https://testflight.apple.com")!
    private static let maxResponseBytes = 16 * 1024

    static func installedVersionAndBuild(bundle: Bundle = .main) -> (version: String, build: Int) {
        let ver = (bundle.infoDictionary?["CFBundleShortVersionString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "1.0.0"
        let buildRaw = (bundle.infoDictionary?["CFBundleVersion"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
        return (ver, Int(buildRaw) ?? 0)
    }

    /// Strict semantic version + build-number comparison.
    /// Returns `true` ONLY when `remote` is strictly newer than `installed` and both fields pass format validation.
    static func isRemoteNewer(
        remoteVersion: String,
        remoteBuild: Int,
        installedVersion: String,
        installedBuild: Int
    ) -> Bool {
        guard isValidSemver(remoteVersion), remoteBuild > 0, remoteBuild <= 9_999_999 else {
            return false
        }
        let remoteParts = parseSemverParts(remoteVersion)
        let localParts = parseSemverParts(installedVersion)
        let count = max(remoteParts.count, localParts.count)
        for idx in 0..<count {
            let r = idx < remoteParts.count ? remoteParts[idx] : 0
            let l = idx < localParts.count ? localParts[idx] : 0
            if r != l { return r > l }
        }
        return remoteBuild > installedBuild
    }

    /// Prevents open-redirect / arbitrary URL-scheme injection: only permits `itms-beta://` or `https://testflight.apple.com/...`.
    static func resolvedSafeUpdateURL(from raw: String?) -> URL {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased() else {
            return testFlightAppURL
        }
        if scheme == "itms-beta" {
            return url
        }
        if scheme == "https", let host = url.host?.lowercased(), host == "testflight.apple.com" {
            return url
        }
        return testFlightAppURL
    }

    static func fetchLatestManifest(feedURLString: String = defaultFeedURLString) async -> AppUpdateManifest? {
        guard let url = URL(string: feedURLString), url.scheme?.lowercased() == "https" else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 10)
        req.setValue("no-cache", forHTTPHeaderField: "Cache-Control")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let session = AppSecurityGuard.makeSecureEphemeralSession(timeout: 10)
        defer { session.finishTasksAndInvalidate() }

        do {
            let (data, http) = try await AppSecurityGuard.fetchBoundedData(
                request: req,
                session: session,
                maxBytes: maxResponseBytes
            )
            guard http.statusCode == 200,
                  !data.isEmpty else {
                return nil
            }
            let decoded = try JSONDecoder().decode(AppUpdateManifest.self, from: data)
            guard isValidSemver(decoded.version), decoded.build > 0, decoded.build <= 9_999_999 else {
                return nil
            }
            let safeNotes: String? = decoded.notes.flatMap { raw in
                let cleaned = AppSecurityGuard.sanitizeUntrustedTextForAI(raw, maxLength: 140)
                return cleaned.isEmpty ? nil : cleaned
            }
            return AppUpdateManifest(
                version: decoded.version.trimmingCharacters(in: .whitespacesAndNewlines),
                build: decoded.build,
                notes: safeNotes,
                publishedAtEpoch: decoded.publishedAtEpoch,
                testflightUrl: decoded.testflightUrl
            )
        } catch {
            return nil
        }
    }

    private static func isValidSemver(_ value: String) -> Bool {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count) else { return false }
        return parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) }
    }

    private static func parseSemverParts(_ value: String) -> [Int] {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(separator: ".")
            .compactMap { Int($0) }
    }
}
