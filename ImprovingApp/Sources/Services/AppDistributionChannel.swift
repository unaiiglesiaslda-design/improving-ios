import Foundation
import AppleWatchReader

/// Compile-time distribution flavor separating:
/// - **Public App Store (`-DAPP_STORE`)**: 100 % Apple Intelligence on-device + local physiology engines,
///   Apple Health + standard Bluetooth Heart Rate (`0x180D`), zero Gemini/cloud AI keys, zero TestFlight updater,
///   zero third-party reverse-engineered hardware protocols or competitor trademarks.
/// - **Private TestFlight Lab (default)**: Full suite including WHOOP BLE, Amazfit Helio Strap direct BLE (`0xFEE0`),
///   Zepp Auth helper, Gemini cloud/Live AI, and automatic TestFlight update checker.
enum AppDistributionChannel {
    #if APP_STORE
    nonisolated static let isAppStoreBuild: Bool = true
    #else
    nonisolated static let isAppStoreBuild: Bool = false
    #endif

    /// Whether cloud Gemini / BYOK API key configuration is exposed in this build.
    nonisolated static var supportsCloudGemini: Bool { !isAppStoreBuild }

    /// Whether proprietary reverse-engineered wearable BLE protocols (WHOOP 4/5 & Helio 0xFEE0 / Zepp login) are exposed.
    nonisolated static var supportsProprietaryWearableProtocols: Bool { !isAppStoreBuild }

    /// Whether the GitHub Releases -> TestFlight in-app update banner is active.
    nonisolated static var supportsTestFlightUpdater: Bool { !isAppStoreBuild }

    /// Public support, privacy policy, and terms URLs (hosted cleanly on GitHub Pages / repo docs).
    nonisolated static let privacyPolicyURLString: String = "https://unaiiglesiaslda-design.github.io/improving-ios/privacy"
    nonisolated static let termsOfUseURLString: String = "https://unaiiglesiaslda-design.github.io/improving-ios/terms"
    nonisolated static let supportEmail: String = "unai.iglesiaslda@gmail.com"

    /// Copyright-free, intuitive display name for HRV calculation protocols (unified across all builds).
    nonisolated static func displayName(for method: HRVCalculationMethod) -> String {
        method.displayName
    }

    nonisolated static func shortLabel(for method: HRVCalculationMethod) -> String {
        method.shortLabel
    }

    nonisolated static func subtitle(for method: HRVCalculationMethod) -> String {
        method.technicalSubtitle
    }

    /// Standard medical & wellness disclaimer required by App Store Review Guideline 1.4.1.
    nonisolated static let medicalDisclaimerShort: String =
        "Improving tiene fines exclusivamente informativos y de bienestar deportivo. No es un dispositivo médico ni sustituye el diagnóstico o tratamiento de un profesional sanitario."

    /// Scientific literature references backing physiology calculations (App Store Review Guideline 1.4.1).
    nonisolated static let scientificReferences: [(title: String, detail: String)] = [
        ("HRV (RMSSD / SDNN) y recuperación", "Shaffer & Ginsberg (2017), Frontiers in Public Health; Nunan et al. (2010), PACE — normas de variabilidad cardíaca por edad y sexo."),
        ("Eliminación de artefactos latido a latido", "Lipponen & Tarvainen (2019), Journal of Medical Engineering & Technology — filtrado adaptativo robusto para series R-R."),
        ("Carga cardiovascular (TRIMP / Banister)", "Morton, Fitz-Clarke & Banister (1990), J. Applied Physiology; Tanaka et al. (2001), JACC (FC máx. = 208 − 0,7 × edad)."),
        ("Arquitectura y necesidad de sueño", "Hirshkowitz et al. (2015), National Sleep Foundation; Ohayon et al. (2004), Sleep — metas de sueño y fases por edad."),
        ("Edad Biológica y Biomarcadores", "Levine et al. (2018), Aging (PhenoAge); ACSM / FRIEND Registry — referencias poblacionales de VO₂ máx. y biomarcadores cardiometabólicos.")
    ]
}
