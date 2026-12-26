import SwiftUI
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

    var isActive: Bool { activeStatus == 1 }

    var isLikelyHelio: Bool {
        let joined = [productName, hardwareVersion]
            .compactMap { $0?.lowercased() }
            .joined(separator: " ")
        return joined.contains("helio") || joined.contains("a2445") || joined.contains("strap")
    }

    var displayName: String {
        if let p = productName, !p.isEmpty { return p }
        if let hw = hardwareVersion, !hw.isEmpty { return "Amazfit / Zepp (\(hw))" }
        return "Amazfit Helio Strap"
    }

    var maskedKey: String {
        guard let data = HelioKeychainStore.parseHexAuthKey(authKeyHex) else { return "••••" }
        return HelioKeychainStore.maskedFingerprint(for: data)
    }
}

/// Pure, unit-testable Zepp web cookie + `/users/{uid}/devices` JSON parser & host allowlist.
enum HelioZeppAuthParser {

    nonisolated static let regionalHosts: [String] = [
        "api-mifit-de2.zepp.com",
        "api-mifit-us2.zepp.com",
        "api-mifit-us3.zepp.com",
        "api-mifit.zepp.com",
        "api-mifit-sg2.zepp.com"
    ]

    nonisolated static let appNamespaces: [String] = [
        "com.huami.midong",
        "com.huami.watch",
        "com.xiaomi.hm.health"
    ]

    /// Strict HTTPS domain allowlist for the ephemeral Zepp sign-in WebView (covers Zepp/Huami + Apple/Google SSO).
    nonisolated static func isAllowedLoginURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "about" else {
            return false
        }
        if scheme == "about" { return true }
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let allowedSuffixes = [
            "zepp.com",
            "huami.com",
            "xiaomi.com",
            "mi.com",
            "apple.com",
            "icloud.com",
            "google.com",
            "googleusercontent.com",
            "gstatic.com",
            "googleapis.com",
            "recaptcha.net",
            "cloudflare.com"
        ]
        return allowedSuffixes.contains { host == $0 || host.hasSuffix(".\($0)") }
    }

    /// Extracts `(userId, appToken)` from the active `watchface.zepp.com` cookies (zero credential persistence).
    nonisolated static func parseCookieCredentials(cookies: [String: String]) -> (userId: String, appToken: String)? {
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
                if !uid.isEmpty && !tok.isEmpty {
                    return (uid, tok)
                }
            }
        }
        let uid = (cookies["userid"]?.removingPercentEncoding ?? cookies["userid"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let tok = (cookies["apptoken"]?.removingPercentEncoding ?? cookies["apptoken"] ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !uid.isEmpty && !tok.isEmpty {
            return (uid, tok)
        }
        return nil
    }

    /// Parses Zepp `/users/{uid}/devices` JSON payload, keeping only devices with a valid 16-byte (32-hex) `auth_key`.
    nonisolated static func parseDevicesResponse(data: Data) -> [ZeppDiscoveredDevice] {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = root["items"] as? [[String: Any]] else {
            return []
        }
        var out: [ZeppDiscoveredDevice] = []
        var seenMacs = Set<String>()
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
            let hw = (addInfo["hardwareVersion"] as? String) ?? (addInfo["hardware_version"] as? String)
            let prod = (addInfo["productName"] as? String)
                ?? (addInfo["deviceName"] as? String)
                ?? (item["deviceName"] as? String)
            let dedupeKey = mac.isEmpty ? cleanHex : mac
            guard !seenMacs.contains(dedupeKey) else { continue }
            seenMacs.insert(dedupeKey)

            out.append(ZeppDiscoveredDevice(
                id: dedupeKey,
                macAddress: mac.isEmpty ? "BLE" : mac,
                deviceSource: src,
                activeStatus: active,
                hardwareVersion: hw,
                productName: prod,
                authKeyHex: cleanHex
            ))
        }
        // Sort: active Helio first -> active devices -> remaining
        return out.sorted { a, b in
            if a.isActive != b.isActive { return a.isActive && !b.isActive }
            if a.isLikelyHelio != b.isLikelyHelio { return a.isLikelyHelio && !b.isLikelyHelio }
            return a.macAddress < b.macAddress
        }
    }

    nonisolated private static func stringifyId(_ val: Any?) -> String {
        if let s = val as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = val as? NSNumber { return n.stringValue }
        return ""
    }
}

/// Ephemeral network fetcher querying the user's Zepp regional servers (`de2`/`us2`/`us3`/global/`sg2`)
/// using the exact verified `apptoken` + `appname` header handshake.
enum HelioZeppAuthFetcher {
    nonisolated static func fetchDevices(userId: String, appToken: String) async -> [ZeppDiscoveredDevice] {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8.0
        cfg.timeoutIntervalForResource = 12.0
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        let session = URLSession(configuration: cfg)
        defer { session.invalidateAndCancel() }

        let encodedUid = userId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? userId
        for host in HelioZeppAuthParser.regionalHosts {
            for appName in HelioZeppAuthParser.appNamespaces {
                guard !Task.isCancelled else { return [] }
                var comps = URLComponents()
                comps.scheme = "https"
                comps.host = host
                comps.path = "/users/\(encodedUid)/devices"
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
                    let (data, response) = try await session.data(for: req)
                    guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { continue }
                    let found = HelioZeppAuthParser.parseDevicesResponse(data: data)
                    if !found.isEmpty {
                        return found
                    }
                } catch {
                    continue
                }
            }
        }
        return []
    }
}

/// In-app 1-step Zepp login assistant (`WKWebsiteDataStore.nonPersistent()`).
/// Works with Email/Password, Sign in with Apple, and Sign in with Google without requiring a PC or browser console.
struct HelioZeppLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onAuthKeyExtracted: (String, String) -> Void

    @State private var statusText: String = "Inicia sesión en tu cuenta de Zepp (la misma que usas con la Helio Strap)."
    @State private var isChecking: Bool = false
    @State private var discoveredDevices: [ZeppDiscoveredDevice] = []
    @State private var errorMessage: String? = nil
    @State private var triggerManualCheckToken: Int = 0
    @State private var webDataStore: WKWebsiteDataStore = .nonPersistent()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Privacy & live state banner
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 7) {
                        Image(systemName: discoveredDevices.isEmpty ? "lock.shield.fill" : "checkmark.shield.fill")
                            .font(.system(size: 13.5, weight: .bold))
                            .foregroundColor(discoveredDevices.isEmpty ? BevelColors.skyBlue : BevelColors.emeraldEnd)
                        Text(discoveredDevices.isEmpty ? "CONEXIÓN SEGURA · SESIÓN TEMPORAL" : "HELIO STRAP ENCONTRADA")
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
                            Text("Selecciona tu pulsera para guardar la Auth Key cifrada en el Keychain de este iPhone y cerrar la sesión web:")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(BevelColors.textSecondary)

                            ForEach(discoveredDevices) { dev in
                                Button {
                                    AppHaptics.success()
                                    let hex = dev.authKeyHex
                                    let label = dev.displayName
                                    wipeEphemeralSession()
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
                        dataStore: webDataStore,
                        manualCheckToken: triggerManualCheckToken,
                        onSessionCredentialsDetected: { uid, tok in
                            guard !isChecking, discoveredDevices.isEmpty else { return }
                            isChecking = true
                            errorMessage = nil
                            statusText = "Sesión detectada (ID \(uid)). Buscando tu Helio Strap en los servidores de Zepp…"
                            Task {
                                let devices = await HelioZeppAuthFetcher.fetchDevices(userId: uid, appToken: tok)
                                await MainActor.run {
                                    isChecking = false
                                    if !devices.isEmpty {
                                        discoveredDevices = devices
                                        statusText = "Pulsera encontrada. Toca abajo para guardarla en Keychain y conectar."
                                    } else {
                                        errorMessage = "Sesión abierta (ID \(uid)), pero Zepp devolvió 0 dispositivos. Comprueba que es la misma cuenta/ID que usas en la app Zepp del iPhone."
                                        statusText = "Puedes cerrar sesión dentro de la web o pulsar «Reintentar»."
                                    }
                                }
                            }
                        }
                    )

                    // Bottom bar with manual retry trigger
                    HStack(spacing: 10) {
                        Button {
                            AppHaptics.lightImpact()
                            errorMessage = nil
                            triggerManualCheckToken += 1
                        } label: {
                            Label("Ya inicié sesión · Extraer clave", systemImage: "key.fill")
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
                        wipeEphemeralSession()
                        dismiss()
                    }
                }
            }
            .onDisappear {
                wipeEphemeralSession()
            }
        }
    }

    private func wipeEphemeralSession() {
        let allTypes = WKWebsiteDataStore.allWebsiteDataTypes()
        webDataStore.removeData(ofTypes: allTypes, modifiedSince: .distantPast) {}
    }
}

private struct ZeppLoginWebView: UIViewRepresentable {
    let dataStore: WKWebsiteDataStore
    let manualCheckToken: Int
    let onSessionCredentialsDetected: (String, String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onSessionCredentialsDetected: onSessionCredentialsDetected)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = dataStore
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = true
        context.coordinator.webView = webView
        if let url = URL(string: "https://watchface.zepp.com/") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        if context.coordinator.lastManualCheckToken != manualCheckToken {
            context.coordinator.lastManualCheckToken = manualCheckToken
            context.coordinator.inspectCookies(in: uiView)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onSessionCredentialsDetected: (String, String) -> Void
        weak var webView: WKWebView?
        var lastManualCheckToken: Int = 0
        private var lastDispatchedUid: String? = nil

        init(onSessionCredentialsDetected: @escaping (String, String) -> Void) {
            self.onSessionCredentialsDetected = onSessionCredentialsDetected
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            if let url = navigationAction.request.url, !HelioZeppAuthParser.isAllowedLoginURL(url) {
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            inspectCookies(in: webView)
        }

        func inspectCookies(in webView: WKWebView) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self else { return }
                var map: [String: String] = [:]
                for c in cookies where c.domain.lowercased().contains("zepp.com") || c.domain.lowercased().contains("huami.com") {
                    map[c.name] = c.value
                }
                if let creds = HelioZeppAuthParser.parseCookieCredentials(cookies: map) {
                    if self.lastDispatchedUid != creds.userId || self.lastManualCheckToken > 0 {
                        self.lastDispatchedUid = creds.userId
                        Task { @MainActor in
                            self.onSessionCredentialsDetected(creds.userId, creds.appToken)
                        }
                    }
                }
            }
        }
    }
}
