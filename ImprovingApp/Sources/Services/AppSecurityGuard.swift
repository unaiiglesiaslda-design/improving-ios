import Compression
import Darwin
import Foundation
import Security

// MARK: - Centralized Cybersecurity & Defensive Input Guard (OWASP MASVS + LLM Top 10)

enum SecurityValidationError: LocalizedError, Equatable {
    case invalidURL(String)
    case insecureScheme(String)
    case forbiddenHost(String)
    case forbiddenPort(Int)
    case embeddedCredentialsNotAllowed
    case payloadTooLarge(maxBytes: Int)
    case decompressionLimitExceeded(maxBytes: Int)
    case decompressionFailed
    case unsafeFilename(String)
    case invalidImageFormat

    var errorDescription: String? {
        switch self {
        case .invalidURL(let msg): return "URL no válida: \(msg)"
        case .insecureScheme(let s): return "Conexión bloqueada por seguridad: se requiere HTTPS (se recibió «\(s)»)."
        case .forbiddenHost(let h): return "Host bloqueado por protección anti-SSRF («\(h)»)."
        case .forbiddenPort(let p): return "Puerto no permitido por seguridad (\(p))."
        case .embeddedCredentialsNotAllowed: return "No se permiten credenciales incrustadas en la URL."
        case .payloadTooLarge(let maxBytes): return "El archivo o respuesta supera el límite seguro (\(maxBytes / 1_048_576) MB)."
        case .decompressionLimitExceeded(let maxBytes): return "El archivo descomprimido supera el límite seguro (\(maxBytes / 1_048_576) MB)."
        case .decompressionFailed: return "No se pudo descomprimir el archivo de forma segura."
        case .unsafeFilename(let n): return "Nombre de archivo rechazado por seguridad («\(n)»)."
        case .invalidImageFormat: return "La imagen no tiene una firma JPEG/PNG válida."
        }
    }
}

/// Redirect-validating URLSession delegate that re-runs anti-SSRF HTTPS validation on EVERY HTTP 30x redirect
/// and strips sensitive auth headers (`x-goog-api-key`, `Authorization`) if a redirect changes host.
final class SecureRedirectValidatingDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let maxRedirects: Int
    private let lock = NSLock()
    private var redirectCounts: [ObjectIdentifier: Int] = [:]

    init(maxRedirects: Int = 5) {
        self.maxRedirects = maxRedirects
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let taskKey = ObjectIdentifier(task)
        lock.lock()
        let count = (redirectCounts[taskKey] ?? 0) + 1
        redirectCounts[taskKey] = count
        lock.unlock()

        guard count <= maxRedirects, let targetURL = request.url else {
            completionHandler(nil)
            return
        }
        guard case .success = AppSecurityGuard.validateExternalHTTPSURL(targetURL.absoluteString, allowWebcalUpgrade: false) else {
            completionHandler(nil)
            return
        }
        var safeReq = request
        let originalHost = task.originalRequest?.url?.host?.lowercased()
        let newHost = targetURL.host?.lowercased()
        if originalHost != newHost {
            safeReq.setValue(nil, forHTTPHeaderField: "Authorization")
            safeReq.setValue(nil, forHTTPHeaderField: "x-goog-api-key")
            safeReq.setValue(nil, forHTTPHeaderField: "apikey")
            safeReq.setValue(nil, forHTTPHeaderField: "apptoken")
            safeReq.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        completionHandler(safeReq)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let taskKey = ObjectIdentifier(task)
        lock.lock()
        redirectCounts.removeValue(forKey: taskKey)
        lock.unlock()
    }
}

enum AppSecurityGuard {
    // Hard resource-exhaustion bounds
    static let maxIcsResponseBytes = 5 * 1024 * 1024           // 5 MB max for external .ics calendar feeds
    static let maxBackupCompressedBytes = 64 * 1024 * 1024     // 64 MB max raw .improvingbak file
    static let maxBackupDecompressedBytes = 128 * 1024 * 1024  // 128 MB max decompressed .improvingbak JSON
    static let maxCloudVaultRawBytes = 48 * 1024 * 1024        // 48 MB max encrypted iCloud vault file
    static let maxCloudVaultDecompressedBytes = 96 * 1024 * 1024
    static let maxShortcutsTextBytes = 2 * 1024 * 1024         // 2 MB max URL/clipboard Shortcuts payload
    static let maxShortcutsFileBytes = 25 * 1024 * 1024        // 25 MB max JSON/TXT/CSV inbox file
    static let maxRestoredPhotoBytes = 8 * 1024 * 1024         // 8 MB max single restored JPEG/PNG
    static let maxRestoredMealPhotosCount = 400
    static let maxRestoredAvatarPhotosCount = 5
    static let maxOpenFoodFactsResponseBytes = 1 * 1024 * 1024 // 1 MB max barcode response
    static let maxWeatherResponseBytes = 512 * 1024            // 512 KB max weather JSON

    private static let sharedRedirectDelegate = SecureRedirectValidatingDelegate(maxRedirects: 5)

    /// Shared ephemeral URLSession with ZERO disk cache (`Cache.db`), ZERO cookies, TLS 1.2+,
    /// and strict anti-SSRF redirect validation.
    static let secureEphemeralSession: URLSession = makeSecureEphemeralSession(
        timeout: 15,
        resourceTimeout: 30,
        validateRedirects: true
    )

    static let secureLongRunningAISession: URLSession = makeSecureEphemeralSession(
        timeout: 45,
        resourceTimeout: 120,
        validateRedirects: true
    )

    static func makeSecureEphemeralSession(
        timeout: TimeInterval = 15,
        resourceTimeout: TimeInterval = 30,
        validateRedirects: Bool = true
    ) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.urlCredentialStorage = nil
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = resourceTimeout
        cfg.tlsMinimumSupportedProtocolVersion = .TLSv12
        if validateRedirects {
            return URLSession(configuration: cfg, delegate: sharedRedirectDelegate, delegateQueue: nil)
        }
        return URLSession(configuration: cfg)
    }

    // MARK: - 1. Strict HTTPS + Anti-SSRF URL Validation (CWE-918 / CWE-319)

    static func validateExternalHTTPSURL(
        _ rawString: String,
        allowWebcalUpgrade: Bool = false
    ) -> Result<URL, SecurityValidationError> {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2048 else {
            return .failure(.invalidURL("vacía o demasiado larga"))
        }
        if trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
            return .failure(.invalidURL("contiene caracteres de control"))
        }

        let normalized: String
        if allowWebcalUpgrade && trimmed.lowercased().hasPrefix("webcal://") {
            normalized = "https://" + trimmed.dropFirst("webcal://".count)
        } else {
            normalized = trimmed
        }

        guard let comps = URLComponents(string: normalized), let url = comps.url else {
            return .failure(.invalidURL("formato de URL incorrecto"))
        }

        let scheme = (comps.scheme ?? "").lowercased()
        guard scheme == "https" else {
            return .failure(.insecureScheme(scheme.isEmpty ? "desconocido" : scheme))
        }

        if comps.user != nil || comps.password != nil {
            return .failure(.embeddedCredentialsNotAllowed)
        }

        if let port = comps.port, port != 443 {
            return .failure(.forbiddenPort(port))
        }

        guard let rawHost = comps.host?.trimmingCharacters(in: .whitespacesAndNewlines), !rawHost.isEmpty else {
            return .failure(.invalidURL("falta el host"))
        }
        let host = rawHost.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard !host.isEmpty else {
            return .failure(.forbiddenHost(rawHost))
        }

        // Block localhost & internal/mDNS hostnames
        let forbiddenExactHosts: Set<String> = [
            "localhost", "localhost.localdomain", "ip6-localhost", "ip6-loopback",
            "metadata", "metadata.google.internal", "metadata.goog", "instance-data"
        ]
        if forbiddenExactHosts.contains(host) {
            return .failure(.forbiddenHost(host))
        }
        let forbiddenSuffixes = [".local", ".localhost", ".internal", ".lan", ".home", ".home.arpa", ".corp", ".intranet"]
        if forbiddenSuffixes.contains(where: { host.hasSuffix($0) }) {
            return .failure(.forbiddenHost(host))
        }

        // Block IPv4 literals (including decimal/hex/octal obfuscation): private/loopback/metadata AND raw IP hosts
        if let ipv4 = parseIPv4UInt32(host) {
            let reason = isNonPublicIPv4(ipv4) ? "\(host) (red privada/local)" : "\(host) (IP literal)"
            return .failure(.forbiddenHost(reason))
        }

        // Block IPv6 literals (loopback ::1, ULA fc00::/7, link-local fe80::/10, IPv4-mapped ::ffff:127.0.0.1, etc.)
        let unbracketed = host.hasPrefix("[") && host.hasSuffix("]")
            ? String(host.dropFirst().dropLast())
            : host
        if unbracketed.contains(":") {
            return .failure(.forbiddenHost(host))
        }

        // Require a real public-looking domain with at least one dot and valid LDH characters
        guard host.contains(".") else {
            return .failure(.forbiddenHost(host))
        }
        let allowedHostChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyz0123456789.-")
        guard host.unicodeScalars.allSatisfy({ allowedHostChars.contains($0) }) else {
            return .failure(.forbiddenHost(host))
        }

        return .success(url)
    }

    private static func parseIPv4UInt32(_ host: String) -> UInt32? {
        // Standard dotted IPv4 via inet_pton
        var addr4 = in_addr()
        if host.withCString({ inet_pton(AF_INET, $0, &addr4) }) == 1 {
            return UInt32(bigEndian: addr4.s_addr)
        }
        // Catch numeric/hex/octal single-integer or short-form IPv4 tricks (e.g. 2130706433, 0x7f000001, 0177.0.0.1)
        var legacyAddr = in_addr()
        if host.withCString({ inet_aton($0, &legacyAddr) }) != 0 {
            return UInt32(bigEndian: legacyAddr.s_addr)
        }
        return nil
    }

    private static func isNonPublicIPv4(_ ip: UInt32) -> Bool {
        let a = (ip >> 24) & 0xFF
        let b = (ip >> 16) & 0xFF
        if a == 0 { return true }                          // 0.0.0.0/8
        if a == 10 { return true }                         // 10.0.0.0/8 (RFC1918)
        if a == 100 && (b >= 64 && b <= 127) { return true } // 100.64.0.0/10 (CGNAT)
        if a == 127 { return true }                        // 127.0.0.0/8 (Loopback)
        if a == 169 && b == 254 { return true }            // 169.254.0.0/16 (Link-local / Cloud metadata)
        if a == 172 && (b >= 16 && b <= 31) { return true } // 172.16.0.0/12 (RFC1918)
        if a == 192 && b == 0 { return true }              // 192.0.0.0/16 (IETF/TEST-NET-1)
        if a == 192 && b == 168 { return true }            // 192.168.0.0/16 (RFC1918)
        if a == 198 && (b == 18 || b == 19) { return true } // 198.18.0.0/15 (Benchmark)
        if a >= 224 { return true }                        // Multicast & Reserved
        return false
    }

    /// Streams an HTTPS response into memory while enforcing a hard byte ceiling so hostile/huge servers cannot OOM the app.
    static func fetchBoundedData(
        request: URLRequest,
        session: URLSession = secureEphemeralSession,
        maxBytes: Int
    ) async throws -> (Data, HTTPURLResponse) {
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        if http.expectedContentLength > 0 && http.expectedContentLength > Int64(maxBytes) {
            throw SecurityValidationError.payloadTooLarge(maxBytes: maxBytes)
        }
        var buffer = Data()
        if http.expectedContentLength > 0 {
            buffer.reserveCapacity(min(Int(http.expectedContentLength), maxBytes))
        }
        for try await byte in bytes {
            if buffer.count >= maxBytes {
                throw SecurityValidationError.payloadTooLarge(maxBytes: maxBytes)
            }
            buffer.append(byte)
        }
        return (buffer, http)
    }

    // MARK: - 2. Bounded Streaming LZFSE Decompression (Anti-Decompression-Bomb, CWE-409)

    static func boundedDecompressLZFSE(_ compressed: Data, maxOutputBytes: Int) throws -> Data {
        guard !compressed.isEmpty else { throw SecurityValidationError.decompressionFailed }

        let dummyDst = UnsafeMutablePointer<UInt8>.allocate(capacity: 1)
        defer { dummyDst.deallocate() }
        var stream = compression_stream(
            dst_ptr: dummyDst,
            dst_size: 0,
            src_ptr: UnsafePointer<UInt8>(bitPattern: 1)!,
            src_size: 0,
            state: nil
        )
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_LZFSE) != COMPRESSION_STATUS_ERROR else {
            throw SecurityValidationError.decompressionFailed
        }
        defer { compression_stream_destroy(&stream) }

        let chunkSize = 64 * 1024
        let outBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { outBuf.deallocate() }

        var output = Data()
        output.reserveCapacity(min(compressed.count * 3, maxOutputBytes))

        var status: compression_status = COMPRESSION_STATUS_OK
        var exceeded = false

        compressed.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.bindMemory(to: UInt8.self).baseAddress else {
                status = COMPRESSION_STATUS_ERROR
                return
            }
            stream.src_ptr = base
            stream.src_size = compressed.count

            while true {
                stream.dst_ptr = outBuf
                stream.dst_size = chunkSize
                status = compression_stream_process(&stream, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - stream.dst_size
                if produced > 0 {
                    if output.count + produced > maxOutputBytes {
                        exceeded = true
                        return
                    }
                    output.append(outBuf, count: produced)
                }
                if status == COMPRESSION_STATUS_END || status == COMPRESSION_STATUS_ERROR {
                    return
                }
                if produced == 0 && stream.src_size == 0 {
                    status = COMPRESSION_STATUS_ERROR
                    return
                }
            }
        }

        if exceeded {
            throw SecurityValidationError.decompressionLimitExceeded(maxBytes: maxOutputBytes)
        }
        guard status == COMPRESSION_STATUS_END, !output.isEmpty else {
            throw SecurityValidationError.decompressionFailed
        }
        return output
    }

    // MARK: - 3. Safe File Size, Backup Exclusion, Filename & Image Magic-Byte Validation (CWE-22 / CWE-434)

    /// Marks sensitive caches, WAL/SHM journals, hot backups, and temporary sync files as excluded
    /// from unencrypted iCloud/iTunes device backups (OWASP MASVS-STORAGE-2).
    static func excludeFromBackup(_ url: URL) {
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }

    /// Removes stale temporary export/unzip artifacts older than `maxAgeSeconds` from `tmp/`.
    static func sweepStaleTemporaryExports(maxAgeSeconds: TimeInterval = 3600) {
        let fm = FileManager.default
        let tmpDir = fm.temporaryDirectory
        guard let items = try? fm.contentsOfDirectory(
            at: tmpDir,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-maxAgeSeconds)
        let trackedPrefixes = [
            "Improving_Backup_",
            "Improving_MPA_",
            "Improving_Informe_Clinico_",
            "improving_unzip_"
        ]
        for url in items {
            let name = url.lastPathComponent
            guard trackedPrefixes.contains(where: { name.hasPrefix($0) }) else { continue }
            let mdate = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            if mdate < cutoff {
                try? fm.removeItem(at: url)
            }
        }
    }

    static func fileSizeBytes(at url: URL) -> Int64? {
        if let vals = try? url.resourceValues(forKeys: [.fileSizeKey]), let sz = vals.fileSize {
            return Int64(sz)
        }
        if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let num = attrs[.size] as? NSNumber {
            return num.int64Value
        }
        return nil
    }

    static func sanitizedSafeFilename(
        _ rawName: String,
        allowedExtensions: Set<String> = ["jpg", "jpeg", "png"]
    ) -> String? {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 128 else { return nil }
        // Reject explicit traversal or nested paths rather than silently flattening malicious payloads
        if trimmed.contains("/") || trimmed.contains("\\") || trimmed.contains("..") || trimmed.hasPrefix(".") {
            return nil
        }
        if trimmed.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) {
            return nil
        }
        let base = URL(fileURLWithPath: trimmed).lastPathComponent
        guard base == trimmed, !base.hasPrefix(".") else { return nil }
        let ext = URL(fileURLWithPath: base).pathExtension.lowercased()
        guard allowedExtensions.contains(ext) else { return nil }
        let allowedChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-")
        guard base.unicodeScalars.allSatisfy({ allowedChars.contains($0) }) else { return nil }
        return base
    }

    /// Verifies that raw bytes actually begin with JPEG (`FF D8 FF`) or PNG (`89 50 4E 47 0D 0A 1A 0A`) signatures.
    static func isValidImageMagicBytes(_ data: Data, expectedExtension: String? = nil) -> Bool {
        let ext = expectedExtension?.lowercased()
        let bytes = [UInt8](data.prefix(8))
        let isJpeg: Bool = bytes.count >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF
        let isPng: Bool = bytes.count >= 8
            && bytes[0] == 0x89 && bytes[1] == 0x50 && bytes[2] == 0x4E && bytes[3] == 0x47
            && bytes[4] == 0x0D && bytes[5] == 0x0A && bytes[6] == 0x1A && bytes[7] == 0x0A
        if let ext {
            if ext == "png" { return isPng }
            if ext == "jpg" || ext == "jpeg" { return isJpeg }
            return false
        }
        return isJpeg || isPng
    }

    static func validateRestoredImage(
        filename: String,
        data: Data,
        maxBytes: Int = maxRestoredPhotoBytes
    ) -> Result<String, SecurityValidationError> {
        guard let safe = sanitizedSafeFilename(filename, allowedExtensions: ["jpg", "jpeg", "png"]) else {
            return .failure(.unsafeFilename(filename))
        }
        guard !data.isEmpty, data.count <= maxBytes else {
            return .failure(.payloadTooLarge(maxBytes: maxBytes))
        }
        let ext = URL(fileURLWithPath: safe).pathExtension.lowercased()
        guard isValidImageMagicBytes(data, expectedExtension: ext) else {
            return .failure(.invalidImageFormat)
        }
        return .success(safe)
    }

    // MARK: - 4. Secret / API Key Redaction (CWE-532 / CWE-209)

    static func redactSecrets(in text: String) -> String {
        guard !text.isEmpty else { return text }
        var result = text
        let patterns: [(String, String)] = [
            // Google / Gemini API keys (AIza...)
            (#"AIza[0-9A-Za-z_\-]{16,}"#, "[API_KEY_OCULTA]"),
            // Query parameter ?key=... or &key=...
            (#"([?&](?:api_?)?key=)[^&\s\"']+"#, "$1[OCULTA]"),
            // Bearer tokens
            (#"(?i)(Bearer\s+)[A-Za-z0-9\-\._~\+\/]+=*"#, "$1[TOKEN_OCULTO]"),
            // JWTs (header.payload.sig)
            (#"eyJ[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}\.[A-Za-z0-9_\-]{8,}"#, "[JWT_OCULTO]"),
            // Supabase secret keys & generic sk-... keys
            (#"sb_secret_[A-Za-z0-9_\-]{12,}"#, "[SECRET_OCULTO]"),
            (#"sk-[A-Za-z0-9_\-]{16,}"#, "[API_KEY_OCULTA]")
        ]
        for (pattern, replacement) in patterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: []) {
                let range = NSRange(result.startIndex..<result.endIndex, in: result)
                result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: replacement)
            }
        }
        return result
    }

    // MARK: - 5. Indirect Prompt-Injection Sanitization (OWASP LLM01 / CWE-1426)

    /// Sanitizes untrusted external strings (Calendar event titles, OpenFoodFacts names, PDF snippets,
    /// workout/journal notes) before they enter an LLM context JSON so hidden Unicode BiDi overrides,
    /// control characters, fake prompt headers, or `[[SUGERENCIAS:...]]` directives cannot hijack the Coach.
    static func sanitizeUntrustedTextForAI(_ raw: String, maxLength: Int = 220) -> String {
        guard !raw.isEmpty else { return "" }
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(min(raw.unicodeScalars.count, maxLength))

        var lastWasSpace = false
        for s in raw.unicodeScalars {
            let v = s.value
            // Drop zero-width / BiDi override / invisible formatting & C0/C1 control chars
            if v == 0x200B || v == 0x200C || v == 0x200D || v == 0x2060 || v == 0xFEFF
                || (v >= 0x202A && v <= 0x202E)
                || (v >= 0x2066 && v <= 0x2069)
                || v == 0x00AD {
                continue
            }
            if v == 0x0A || v == 0x0D || v == 0x09 {
                if !lastWasSpace {
                    scalars.append(" ")
                    lastWasSpace = true
                }
                continue
            }
            if v < 0x20 || v == 0x7F || (v >= 0x80 && v <= 0x9F) {
                continue
            }
            let isSpace = (v == 0x20)
            if isSpace && lastWasSpace { continue }
            scalars.append(s)
            lastWasSpace = isSpace
        }

        var cleaned = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        // Neutralize fake UI directive tags, model role delimiters & XML data-boundary breakout tags
        let forbiddenTokens = [
            "[[SUGERENCIAS:",
            "<|system|>", "<|assistant|>", "<|user|>", "<|im_start|>", "<|im_end|>",
            "<user_data_json>", "</user_data_json>",
            "<user_data>", "</user_data>",
            "<user_memory>", "</user_memory>",
            "<untrusted_ocr>", "</untrusted_ocr>",
            "<untrusted_data>", "</untrusted_data>"
        ]
        for tok in forbiddenTokens {
            cleaned = cleaned.replacingOccurrences(of: tok, with: " ", options: .caseInsensitive)
        }
        if cleaned.count > maxLength {
            cleaned = String(cleaned.prefix(maxLength - 1)) + "…"
        }
        return cleaned
    }

    /// Validates a strict `yyyy-MM-dd` ISO day string from untrusted sources (URL schemes, Watch events).
    static func isValidIsoDate(_ raw: String) -> Bool {
        guard raw.count == 10 else { return false }
        let chars = Array(raw)
        guard chars[4] == "-", chars[7] == "-" else { return false }
        for (idx, ch) in chars.enumerated() where idx != 4 && idx != 7 {
            guard ch.isASCII && ch.isNumber else { return false }
        }
        guard let month = Int(raw.dropFirst(5).prefix(2)), (1...12).contains(month),
              let day = Int(raw.dropFirst(8).prefix(2)), (1...31).contains(day) else {
            return false
        }
        return true
    }

    /// Validates deep-link workout IDs (`improving://workout/<id>`) against length & character bounds.
    static func sanitizedDeepLinkIdentifier(_ raw: String, maxLength: Int = 128) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxLength else { return nil }
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-:")
        guard trimmed.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        return trimmed
    }

    // MARK: - 6. AI Tool Privilege-Escalation Guard (OWASP LLM06 Excessive Agency)

    /// Returns `true` only if an AI tool is permitted to set a security/privacy control to the requested value.
    /// Rule: The AI Coach may TIGHTEN privacy, NEVER weaken security or expand its own write permissions.
    static func isCoachAllowedToChangeRedaction(currentRedactPII: Bool, requestedRedactPII: Bool) -> Bool {
        // Allowing true->true or false->true (tightening) is safe; blocking true->false (downgrade) via AI tool!
        if currentRedactPII && !requestedRedactPII { return false }
        return true
    }

    static func isCoachAllowedToChangeCalendarWrites(currentAllowWrites: Bool, requestedAllowWrites: Bool) -> Bool {
        // Coach can turn OFF its own calendar writes, never silently grant itself write permissions!
        if !currentAllowWrites && requestedAllowWrites { return false }
        return true
    }

    static func isCoachAllowedToChangeCalendarPrivacy(current: CalendarPrivacyMode, requested: CalendarPrivacyMode) -> Bool {
        // Strictness order: disabled (2) > categoriesOnly (1) > fullTitles (0)
        func strictness(_ m: CalendarPrivacyMode) -> Int {
            switch m {
            case .disabled: return 2
            case .categoriesOnly: return 1
            case .fullTitles: return 0
            }
        }
        return strictness(requested) >= strictness(current)
    }

    /// Prevents an AI tool call from escalating AI locality (e.g. disabled -> enabled, or Apple Intelligence -> cloud Gemini).
    static func isCoachAllowedToChangeAIEngine(current: CoachAIEngine, requested: CoachAIEngine) -> Bool {
        // Locality strictness: disabled (3) > appleIntelligence (2) > hybrid (1) > gemini (0)
        func localityRank(_ engine: CoachAIEngine) -> Int {
            switch engine {
            case .disabled: return 3
            case .appleIntelligence: return 2
            case .hybrid: return 1
            case .gemini: return 0
            }
        }
        return localityRank(requested) >= localityRank(current)
    }

    /// Prevents an AI tool call from escalating automatic memory capture (off -> askBeforeSaving -> automatic).
    static func isCoachAllowedToChangeAutoMemoryMode(current: CoachAutoMemoryMode, requested: CoachAutoMemoryMode) -> Bool {
        func strictness(_ mode: CoachAutoMemoryMode) -> Int {
            switch mode {
            case .off: return 2
            case .askBeforeSaving: return 1
            case .automatic: return 0
            }
        }
        return strictness(requested) >= strictness(current)
    }

    /// Prevents an AI tool call from silently re-enabling EventKit calendar ingestion.
    static func isCoachAllowedToChangeCalendarSync(currentEnabled: Bool, requestedEnabled: Bool) -> Bool {
        if !currentEnabled && requestedEnabled { return false }
        return true
    }

    /// Validates a canonical UUID string before interpolating into any REST filter query.
    static func isValidUUID(_ raw: String) -> Bool {
        UUID(uuidString: raw.trimmingCharacters(in: .whitespacesAndNewlines)) != nil
    }
}
