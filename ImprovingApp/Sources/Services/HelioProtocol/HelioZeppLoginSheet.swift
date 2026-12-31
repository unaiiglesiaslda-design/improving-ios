import SwiftUI
import UIKit
import WebKit

/// Discovered Amazfit / Zepp device extracted from the user's own authenticated Zepp session.
/// Note: `authKeyHex` lives strictly in memory during setup, is NEVER logged, and is moved directly
/// to hardware-backed Keychain (`HelioKeychainStore`) on user confirmation.
struct ZeppDiscoveredDevice: Identifiable, Equatable, Sendable {
    let id: String
    let macAddress: String
    let deviceSource: Int
    let activeStatus: Int
    let hardwareVersion: String?
    let productName: String?
    let authKeyHex: String

    /// Known Huami / Zepp `deviceSource` IDs for Amazfit Helio Strap (model A2445 — both regional SKUs).
    nonisolated static let knownHelioDeviceSources: Set<Int> = [10_289_410, 10_289_411]

    var isActive: Bool { activeStatus == 1 }

    var isLikelyHelio: Bool {
        if Self.knownHelioDeviceSources.contains(deviceSource) { return true }
        let joined = [productName, hardwareVersion]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        return joined.contains("helio") || joined.contains("a2445") || joined.contains("strap")
    }

    var displayName: String {
        if let p = productName, !p.isEmpty { return p }
        if isLikelyHelio { return "Amazfit Helio Strap" }
        if let hw = hardwareVersion, !hw.isEmpty { return "Amazfit / Zepp (\(hw))" }
        let suffix = macAddress.count >= 5 ? String(macAddress.suffix(5)) : macAddress
        return "Dispositivo Zepp (\(suffix))"
    }

    var maskedKey: String {
        guard let data = HelioKeychainStore.parseHexAuthKey(authKeyHex) else { return "••••" }
        return HelioKeychainStore.maskedFingerprint(for: data)
    }
}

struct ZeppCookieCredentials: Equatable, Sendable {
    let userId: String
    let appToken: String
    let preferredRegionHost: String?
}

/// Pure, unit-testable Zepp web cookie + `/users/{uid}/devices` JSON parser & host allowlist.
enum HelioZeppAuthParser {

    nonisolated static let regionalHosts: [String] = [
        "api-mifit-de2.zepp.com",
        "api-mifit-us2.zepp.com",
        "api-mifit-us3.zepp.com",
        "api-mifit.zepp.com",
        "api-mifit-sg2.zepp.com",
        "api-mifit-cn2.zepp.com",
        "api-mifit-ru2.zepp.com",
        "api-mifit-in2.zepp.com",
        "api-mifit-de2.huami.com",
        "api-mifit-us2.huami.com",
        "api-mifit.huami.com",
        "api-mifit-cn2.huami.com",
        "api-mifit-ru2.huami.com",
        "api-mifit-in2.huami.com"
    ]

    nonisolated static let appNamespaces: [String] = [
        "com.huami.midong",
        "com.huami.watch",
        "com.xiaomi.hm.health"
    ]

    /// Strict HTTPS domain allowlist for the ephemeral Zepp sign-in WebView (covers Zepp/Huami + Apple/Google/Facebook SSO).
    nonisolated static func isAllowedLoginURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "about" else {
            return false
        }
        if scheme == "about" { return url.absoluteString.lowercased() == "about:blank" }
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let allowedSuffixes = [
            "zepp.com",
            "huami.com",
            "amazfit.com",
            "xiaomi.com",
            "mi.com",
            "apple.com",
            "icloud.com",
            "cdn-apple.com",
            "google.com",
            "googleusercontent.com",
            "gstatic.com",
            "googleapis.com",
            "accounts.youtube.com",
            "facebook.com",
            "fbcdn.net",
            "recaptcha.net",
            "cloudflare.com"
        ]
        return allowedSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    /// Infers the matching `api-mifit-<region>.zepp.com` host from Zepp's `id-dns` cookie or `domain_info` JSON.
    nonisolated static func preferredApiHost(fromRegionHint hint: String?) -> String? {
        guard let raw = hint?.lowercased(), !raw.isEmpty else { return nil }
        for tag in ["de2", "us2", "us3", "sg2", "cn2", "ru2", "in2"] {
            if raw.contains("-\(tag).") || raw.contains("_\(tag)") || raw.hasSuffix(tag) {
                return "api-mifit-\(tag).zepp.com"
            }
        }
        return nil
    }

    /// Returns deduplicated regional hosts with the user's `preferredRegionHost` (plus its `.huami.com` sibling) prioritized first.
    nonisolated static func prioritizedHosts(preferredRegionHost: String?) -> [String] {
        var ordered: [String] = []
        if let pref = preferredRegionHost, !pref.isEmpty {
            ordered.append(pref)
            if pref.hasSuffix(".zepp.com") {
                ordered.append(pref.replacingOccurrences(of: ".zepp.com", with: ".huami.com"))
            }
        }
        for h in regionalHosts where !ordered.contains(h) {
            ordered.append(h)
        }
        return ordered
    }

    /// Strict cookie domain match preventing substring spoofing (e.g. `evil-zepp.com.attacker.org`).
    nonisolated static func isTrustedZeppCookieDomain(_ rawDomain: String) -> Bool {
        let normalized = rawDomain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        return normalized == "zepp.com" || normalized.hasSuffix(".zepp.com")
            || normalized == "huami.com" || normalized.hasSuffix(".huami.com")
    }
    /// Extracts `(userId, appToken, preferredRegionHost)` from active `watchface.zepp.com` cookies (zero credential persistence).
    nonisolated static func parseCookieCredentials(cookies: [String: String]) -> ZeppCookieCredentials? {
        let idDnsHint = cookies["id-dns"]?.removingPercentEncoding ?? cookies["id-dns"]
        if let rawCookie = cookies["hm-user-login-info"], !rawCookie.isEmpty {
            var decoded = rawCookie.removingPercentEncoding ?? rawCookie
            decoded = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
            if decoded.hasPrefix("\""), decoded.hasSuffix("\""), decoded.count >= 2 {
                decoded = String(decoded.dropFirst().dropLast())
            }
            if let data = decoded.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let tokInfo = obj["token_info"] as? [String: Any] {
                let uid = stringifyId(tokInfo["user_id"])
                let tok = (tokInfo["app_token"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let domainHint: String? = {
                    if let dInfo = obj["domain_info"] as? [String: Any] {
                        return (dInfo["id-dns"] as? String) ?? (dInfo["mifit-dns"] as? String) ?? (dInfo["region"] as? String)
                    }
                    return idDnsHint
                }()
                if !uid.isEmpty && !tok.isEmpty {
                    return ZeppCookieCredentials(
                        userId: uid,
                        appToken: tok,
                        preferredRegionHost: preferredApiHost(fromRegionHint: domainHint ?? idDnsHint)
                    )
                }
            }
        }
        let uid = (cookies["userid"]?.removingPercentEncoding ?? cookies["userid"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let tok = (cookies["apptoken"]?.removingPercentEncoding ?? cookies["apptoken"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !uid.isEmpty && !tok.isEmpty {
            return ZeppCookieCredentials(
                userId: uid,
                appToken: tok,
                preferredRegionHost: preferredApiHost(fromRegionHint: idDnsHint)
            )
        }
        return nil
    }

    /// Parses Zepp `/users/{uid}/devices` JSON payload, keeping only devices with a valid 16-byte (32-hex) `auth_key`.
    /// Sorts `activeStatus == 1` BEFORE deduplicating by MAC so stale inactive re-bindings NEVER shadow the live `auth_key`!
    nonisolated static func parseDevicesResponse(data: Data) -> [ZeppDiscoveredDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return []
        }
        var parsedAll: [ZeppDiscoveredDevice] = []
        for item in items {
            let mac = ((item["macAddress"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let src = (item["deviceSource"] as? Int) ?? Int(stringifyId(item["deviceSource"])) ?? 0
            let active = (item["activeStatus"] as? Int) ?? Int(stringifyId(item["activeStatus"])) ?? 0

            var addInfo: [String: Any] = [:]
            if let dict = item["additionalInfo"] as? [String: Any] {
                addInfo = dict
            } else if let str = item["additionalInfo"] as? String,
                      let d = str.data(using: .utf8),
                      let parsed = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
                addInfo = parsed
            }

            let rawKey = (addInfo["auth_key"] as? String)
                ?? (addInfo["authKey"] as? String)
                ?? (item["auth_key"] as? String)
                ?? ""
            guard let keyBytes = HelioKeychainStore.parseHexAuthKey(rawKey) else { continue }
            let cleanHex = keyBytes.map { String(format: "%02x", $0) }.joined()
            let hw = firstNonEmpty(
                addInfo["hardwareVersion"],
                addInfo["hardware_version"],
                addInfo["productVersion"],
                addInfo["model"],
                item["firmwareVersion"],
                item["deviceType"]
            )
            let prod = firstNonEmpty(
                addInfo["productName"],
                addInfo["product_name"],
                addInfo["deviceName"],
                addInfo["device_name"],
                item["deviceName"],
                item["productName"],
                addInfo["sn"]
            )
            let dedupeKey = mac.isEmpty ? cleanHex : mac
            parsedAll.append(ZeppDiscoveredDevice(
                id: dedupeKey,
                macAddress: mac.isEmpty ? "BLE" : mac,
                deviceSource: src,
                activeStatus: active,
                hardwareVersion: hw,
                productName: prod,
                authKeyHex: cleanHex
            ))
        }

        // Sort BEFORE deduplicating by MAC so activeStatus == 1 ALWAYS beats an older inactive entry for the same MAC!
        let sorted = parsedAll.sorted { a, b in
            if a.isActive != b.isActive { return a.isActive && !b.isActive }
            if a.isLikelyHelio != b.isLikelyHelio { return a.isLikelyHelio && !b.isLikelyHelio }
            return a.macAddress < b.macAddress
        }
        var seenIds = Set<String>()
        var out: [ZeppDiscoveredDevice] = []
        for dev in sorted {
            if seenIds.insert(dev.id).inserted {
                out.append(dev)
            }
        }
        return out
    }

    nonisolated private static func firstNonEmpty(_ values: Any?...) -> String? {
        for v in values {
            if let s = v as? String {
                let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { return t }
            }
        }
        return nil
    }

    nonisolated private static func stringifyId(_ val: Any?) -> String {
        if let s = val as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = val as? NSNumber { return n.stringValue }
        return ""
    }
}

/// Ephemeral concurrent network fetcher querying the user's Zepp regional servers (`id-dns` priority first,
/// then `.zepp.com` + `.huami.com` across regions) using the verified `apptoken` + `appname` headers.
enum HelioZeppAuthFetcher {
    nonisolated static func fetchDevices(
        userId: String,
        appToken: String,
        preferredRegionHost: String? = nil
    ) async -> [ZeppDiscoveredDevice] {
        let session = AppSecurityGuard.makeSecureEphemeralSession(
            timeout: 7.0,
            resourceTimeout: 12.0,
            validateRedirects: true
        )
        defer { session.invalidateAndCancel() }

        let hosts = HelioZeppAuthParser.prioritizedHosts(preferredRegionHost: preferredRegionHost)
        // 1. Try the preferred region host first (fast path ~300 ms when `id-dns` cookie is present)
        if let primary = hosts.first, preferredRegionHost != nil {
            let fast = await probeHost(primary, userId: userId, appToken: appToken, session: session)
            if !fast.isEmpty { return fast }
        }

        // 2. Probe remaining regional hosts concurrently with TaskGroup, cancelling siblings on first hit!
        let remaining = preferredRegionHost != nil ? Array(hosts.dropFirst()) : hosts
        return await withTaskGroup(of: [ZeppDiscoveredDevice].self) { group in
            for host in remaining {
                group.addTask {
                    await probeHost(host, userId: userId, appToken: appToken, session: session)
                }
            }
            for await result in group {
                if !result.isEmpty {
                    group.cancelAll()
                    return result
                }
            }
            return []
        }
    }

    nonisolated private static func probeHost(
        _ host: String,
        userId: String,
        appToken: String,
        session: URLSession
    ) async -> [ZeppDiscoveredDevice] {
        // Note: URLComponents.path auto-percent-encodes; sanitize userId strictly to digits/alphanumerics to avoid double-encoding
        let safeUid = userId.filter { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }
        guard !safeUid.isEmpty else { return [] }

        for appName in HelioZeppAuthParser.appNamespaces {
            guard !Task.isCancelled else { return [] }
            var comps = URLComponents()
            comps.scheme = "https"
            comps.host = host
            comps.path = "/users/\(safeUid)/devices"
            comps.queryItems = [
                URLQueryItem(name: "enableMultiDevice", value: "true"),
                URLQueryItem(name: "appname", value: appName),
                URLQueryItem(name: "device_type", value: "android_phone"),
                URLQueryItem(name: "v", value: "string")
            ]
            guard let url = comps.url else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.setValue(appToken, forHTTPHeaderField: "apptoken")
            req.setValue(appName, forHTTPHeaderField: "appname")
            req.setValue("application/json", forHTTPHeaderField: "Accept")

            do {
                let (data, http) = try await AppSecurityGuard.fetchBoundedData(
                    request: req,
                    session: session,
                    maxBytes: 512 * 1024
                )
                if http.statusCode == 200 {
                    let found = HelioZeppAuthParser.parseDevicesResponse(data: data)
                    if !found.isEmpty { return found }
                } else if http.statusCode == 401 || http.statusCode == 403 {
                    // Wrong region for this token — skip remaining namespaces on this host immediately
                    return []
                }
            } catch {
                // DNS / TLS / network error on this host — skip remaining namespaces
                return []
            }
        }
        return []
    }
}

/// Holds a single non-persistent `WKWebsiteDataStore` instance per sheet presentation (prevents re-allocations on SwiftUI body re-eval).
@MainActor
private final class EphemeralZeppWebSessionHolder: ObservableObject {
    let dataStore: WKWebsiteDataStore = .nonPersistent()

    func wipeAllData() {
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        dataStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast) {}
    }
}

/// In-app 1-step Zepp login assistant (`WKWebsiteDataStore.nonPersistent()`).
/// Works with Email/Password, Sign in with Apple, and Sign in with Google (supporting OAuth popups + SPA cookie changes)
/// without requiring a PC or browser console.
struct HelioZeppLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAuthKeyExtracted: (String, String) -> Void

    @StateObject private var sessionHolder = EphemeralZeppWebSessionHolder()
    @State private var statusText: String = "Inicia sesión en tu cuenta de Zepp (la misma que usas con la Helio Strap)."
    @State private var isChecking: Bool = false
    @State private var discoveredDevices: [ZeppDiscoveredDevice] = []
    @State private var errorMessage: String? = nil
    @State private var triggerManualCheckToken: Int = 0
    @State private var activeFetchTask: Task<Void, Never>? = nil

    private var foundBannerTitle: String {
        if discoveredDevices.contains(where: \.isLikelyHelio) {
            return "HELIO STRAP ENCONTRADA"
        }
        return "DISPOSITIVO ZEPP ENCONTRADO"
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Privacy & live state banner
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: discoveredDevices.isEmpty ? "lock.shield.fill" : "checkmark.shield.fill")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(discoveredDevices.isEmpty ? BevelColors.skyBlue : BevelColors.emeraldEnd)
                        Text(discoveredDevices.isEmpty ? "CONEXIÓN SEGURA · SESIÓN TEMPORAL" : foundBannerTitle)
                            .font(ImprovingFont.microLabel(9.5))
                            .foregroundColor(discoveredDevices.isEmpty ? BevelColors.skyBlue : BevelColors.emeraldEnd)
                        Spacer()
                        if isChecking {
                            ProgressView().scaleEffect(0.75)
                        }
                    }
                    Text(statusText)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if let err = errorMessage {
                        Text(err)
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.coralHigh)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(BevelColors.card)

                Divider()

                if !discoveredDevices.isEmpty {
                    // Device picker / 1-tap confirmation
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Selecciona tu pulsera para guardar la Auth Key cifrada en el Keychain de este iPhone y borrar la sesión web temporal:")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textSecondary)

                            ForEach(discoveredDevices) { dev in
                                Button {
                                    AppHaptics.success()
                                    let hex = dev.authKeyHex
                                    let label = dev.displayName
                                    activeFetchTask?.cancel()
                                    discoveredDevices = []
                                    sessionHolder.wipeAllData()
                                    onAuthKeyExtracted(hex, label)
                                    dismiss()
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: dev.isLikelyHelio ? "waveform.path.ecg.rectangle.fill" : "applewatch.radiowaves.left.and.right")
                                            .font(.system(size: 20, weight: .semibold))
                                            .foregroundColor(dev.isActive ? BevelColors.emeraldEnd : BevelColors.skyBlue)
                                            .frame(width: 36, height: 36)
                                            .background(Circle().fill((dev.isActive ? BevelColors.emeraldEnd : BevelColors.skyBlue).opacity(0.14)))

                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(dev.displayName)
                                                    .font(ImprovingFont.body(14))
                                                    .fontWeight(.bold)
                                                    .foregroundColor(BevelColors.textPrimary)
                                                if dev.isActive {
                                                    Text("Activa")
                                                        .font(ImprovingFont.microLabel(9))
                                                        .foregroundColor(BevelColors.emeraldEnd)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(Capsule().fill(BevelColors.greenSoftBg))
                                                }
                                            }
                                            Text("MAC \(dev.macAddress) · Clave \(dev.maskedKey)")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundColor(BevelColors.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .bold))
                                            .foregroundColor(BevelColors.emeraldEnd)
                                    }
                                    .padding(14)
                                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(BevelColors.card))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(dev.isActive ? BevelColors.emeraldEnd.opacity(0.45) : BevelColors.cardBorder, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }

                            Text("Tu contraseña de Zepp nunca se guarda ni sale de los servidores oficiales de Zepp. Al pulsar tu pulsera, toda la sesión web temporal se borra automáticamente.")
                                .font(ImprovingFont.caption(10.5))
                                .foregroundColor(BevelColors.textMuted)
                                .padding(.top, 4)
                        }
                        .padding(16)
                    }
                    .background(BevelColors.canvas)
                } else {
                    ZeppLoginWebView(
                        dataStore: sessionHolder.dataStore,
                        manualCheckToken: triggerManualCheckToken,
                        onSessionCredentialsDetected: { creds in
                            guard !isChecking, discoveredDevices.isEmpty else { return }
                            isChecking = true
                            errorMessage = nil
                            statusText = "Sesión detectada (ID \(creds.userId)). Consultando servidores de Zepp…"
                            activeFetchTask?.cancel()
                            activeFetchTask = Task {
                                let devices = await HelioZeppAuthFetcher.fetchDevices(
                                    userId: creds.userId,
                                    appToken: creds.appToken,
                                    preferredRegionHost: creds.preferredRegionHost
                                )
                                guard !Task.isCancelled else { return }
                                await MainActor.run {
                                    isChecking = false
                                    if !devices.isEmpty {
                                        discoveredDevices = devices
                                        statusText = "Dispositivo encontrado. Toca abajo para guardarlo en Keychain y conectar."
                                    } else {
                                        errorMessage = "Sesión abierta (ID \(creds.userId)), pero Zepp devolvió 0 dispositivos. Comprueba que es la misma cuenta/ID que usas en la app Zepp del iPhone."
                                        statusText = "Puedes cerrar sesión dentro de la web o pulsar «Reintentar»."
                                    }
                                }
                            }
                        },
                        onManualCheckMissingCookies: {
                            errorMessage = "Todavía no se detecta una sesión iniciada en watchface.zepp.com. Completa el inicio de sesión arriba y vuelve a pulsar."
                        }
                    )

                    // Bottom bar with manual retry trigger
                    HStack(spacing: 10) {
                        Button {
                            AppHaptics.lightImpact()
                            errorMessage = nil
                            triggerManualCheckToken += 1
                        } label: {
                            Label(isChecking ? "Buscando clave…" : "Ya inicié sesión · Extraer clave", systemImage: "key.fill")
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 11)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.skyBlue))
                        }
                        .buttonStyle(.plain)
                        .disabled(isChecking)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(BevelColors.card)
                }
            }
            .navigationTitle("Conectar cuenta Zepp")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") {
                        activeFetchTask?.cancel()
                        discoveredDevices = []
                        sessionHolder.wipeAllData()
                        dismiss()
                    }
                }
            }
            .onDisappear {
                activeFetchTask?.cancel()
                discoveredDevices = []
                sessionHolder.wipeAllData()
            }
        }
    }
}

private struct ZeppLoginWebView: UIViewRepresentable {
    let dataStore: WKWebsiteDataStore
    let manualCheckToken: Int
    let onSessionCredentialsDetected: (ZeppCookieCredentials) -> Void
    let onManualCheckMissingCookies: () -> Void

    private static let safariCompatibleUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    func makeCoordinator() -> Coordinator {
        Coordinator(
            dataStore: dataStore,
            onSessionCredentialsDetected: onSessionCredentialsDetected,
            onManualCheckMissingCookies: onManualCheckMissingCookies
        )
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        config.preferences.javaScriptCanOpenWindowsAutomatically = true
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.customUserAgent = Self.safariCompatibleUserAgent
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.attach(webView: webView)
        if let url = URL(string: "https://watchface.zepp.com/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        context.coordinator.onSessionCredentialsDetected = onSessionCredentialsDetected
        context.coordinator.onManualCheckMissingCookies = onManualCheckMissingCookies
        if context.coordinator.lastManualCheckToken != manualCheckToken {
            context.coordinator.lastManualCheckToken = manualCheckToken
            context.coordinator.inspectCookies(in: uiView, isManualTrigger: true)
        }
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.teardown()
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKHTTPCookieStoreObserver {
        let dataStore: WKWebsiteDataStore
        var onSessionCredentialsDetected: (ZeppCookieCredentials) -> Void
        var onManualCheckMissingCookies: () -> Void
        weak var webView: WKWebView?
        private weak var popupWebView: WKWebView?
        var lastManualCheckToken: Int = 0
        private var lastDispatchedUid: String? = nil
        private var pollTask: Task<Void, Never>? = nil

        init(
            dataStore: WKWebsiteDataStore,
            onSessionCredentialsDetected: @escaping (ZeppCookieCredentials) -> Void,
            onManualCheckMissingCookies: @escaping () -> Void
        ) {
            self.dataStore = dataStore
            self.onSessionCredentialsDetected = onSessionCredentialsDetected
            self.onManualCheckMissingCookies = onManualCheckMissingCookies
        }

        func attach(webView: WKWebView) {
            self.webView = webView
            dataStore.httpCookieStore.add(self)
            pollTask?.cancel()
            pollTask = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_500_000_000)
                    guard let self, let wv = self.webView, !Task.isCancelled else { break }
                    self.inspectCookies(in: wv, isManualTrigger: false)
                }
            }
        }

        func teardown() {
            pollTask?.cancel()
            pollTask = nil
            dataStore.httpCookieStore.remove(self)
            popupWebView?.removeFromSuperview()
            popupWebView = nil
        }

        // MARK: WKHTTPCookieStoreObserver (Catches SPA XHR / modal logins immediately without full page reload!)

        nonisolated func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            Task { @MainActor [weak self] in
                guard let self, let wv = self.webView else { return }
                self.inspectCookies(in: wv, isManualTrigger: false)
            }
        }

        // MARK: WKNavigationDelegate

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            if let url = navigationAction.request.url, !HelioZeppAuthParser.isAllowedLoginURL(url) {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            inspectCookies(in: webView, isManualTrigger: false)
        }

        // MARK: WKUIDelegate (Supports Apple / Google / Facebook OAuth popups preserving `window.opener`)

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url, !HelioZeppAuthParser.isAllowedLoginURL(url) {
                return nil
            }
            popupWebView?.removeFromSuperview()
            let popup = WKWebView(frame: webView.bounds, configuration: configuration)
            popup.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            popup.customUserAgent = ZeppLoginWebView.safariCompatibleUserAgent
            popup.navigationDelegate = self
            popup.uiDelegate = self
            webView.addSubview(popup)
            popupWebView = popup
            return popup
        }

        func webViewDidClose(_ webView: WKWebView) {
            if webView === popupWebView {
                webView.removeFromSuperview()
                popupWebView = nil
                if let main = self.webView {
                    inspectCookies(in: main, isManualTrigger: false)
                }
            }
        }

        func inspectCookies(in webView: WKWebView, isManualTrigger: Bool) {
            dataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    var map: [String: String] = [:]
                    for c in cookies where HelioZeppAuthParser.isTrustedZeppCookieDomain(c.domain) {
                        let val = c.value.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !val.isEmpty else { continue }
                        map[c.name] = val
                    }
                    if let creds = HelioZeppAuthParser.parseCookieCredentials(cookies: map) {
                        if isManualTrigger || self.lastDispatchedUid != creds.userId {
                            self.lastDispatchedUid = creds.userId
                            self.onSessionCredentialsDetected(creds)
                        }
                    } else if isManualTrigger {
                        self.onManualCheckMissingCookies()
                    }
                }
            }
        }
    }
}
