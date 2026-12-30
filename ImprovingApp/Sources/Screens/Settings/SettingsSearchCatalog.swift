import SwiftUI

// MARK: - Searchable Settings Catalog & Shared Settings UI Components

struct SettingsSearchItem: Identifiable, Hashable {
    let id: String
    let title: String
    let subtitle: String
    let sectionLabel: String
    let icon: String
    let iconHex: UInt64
    let keywords: [String]
    let route: OverlayRoute
}

enum SettingsSearchCatalog {
    static let allItems: [SettingsSearchItem] = [
        // Tú y tu Fisiología
        SettingsSearchItem(
            id: "profile_bio",
            title: "Perfil biométrico y foto",
            subtitle: "Nombre, fecha de nacimiento, sexo, altura y peso",
            sectionLabel: "Tú y tu Fisiología",
            icon: "person.crop.circle.fill",
            iconHex: 0x22C55E,
            keywords: ["perfil", "foto", "avatar", "nombre", "edad", "altura", "peso", "sexo", "imc", "tmb", "fc max"],
            route: .settingsProfile
        ),
        SettingsSearchItem(
            id: "physio_hrv_method",
            title: "Método de cálculo de VFC (HRV)",
            subtitle: AppDistributionChannel.isAppStoreBuild
                ? "Elegir motor Todo el sueño (RMSSD), Sueño profundo (SWS) o Apple Salud (SDNN)"
                : "Elegir motor Bevel (RMSSD), WHOOP o Apple Salud (SDNN)",
            sectionLabel: "Motor Fisiológico",
            icon: "waveform.path.ecg",
            iconHex: 0x10B981,
            keywords: AppDistributionChannel.isAppStoreBuild
                ? ["vfc", "hrv", "rmssd", "sdnn", "metodo", "fcr", "linea base", "calibracion", "ewma", "tanaka"]
                : ["vfc", "hrv", "rmssd", "sdnn", "bevel", "metodo", "fcr", "linea base", "calibracion", "ewma", "tanaka"],
            route: .settingsPhysiology
        ),
        SettingsSearchItem(
            id: "physio_mindful_hrv",
            title: "Mindfulness («Respirar») al despertar",
            subtitle: "Priorizar serie RMSSD limpia matinal",
            sectionLabel: "Motor Fisiológico",
            icon: "wind",
            iconHex: 0x10B981,
            keywords: ["mindfulness", "respirar", "vfc", "mañana", "despertar", "rmssd"],
            route: .settingsPhysiology
        ),
        SettingsSearchItem(
            id: "physio_fusion_diag",
            title: "Diagnóstico de fuente y fusión hoy",
            subtitle: "Ver fuente activa de VFC, FCR, ventana base y fusión dual",
            sectionLabel: "Motor Fisiológico",
            icon: "dial.high.fill",
            iconHex: 0x0EA5E9,
            keywords: ["fusion", "diagnostico", "fuente", "sensores hoy", "ventana base", "ancla fcr"],
            route: .settingsPhysiology
        ),

        // Dispositivos y Fuentes
        SettingsSearchItem(
            id: "sensors_hub",
            title: "Sensores y Apple Salud",
            subtitle: AppDistributionChannel.supportsProprietaryWearableProtocols
                ? "WHOOP BLE, Amazfit Helio Strap, Apple Health y Atajos"
                : "Apple Health, monitores cardíacos Bluetooth y Atajos",
            sectionLabel: "Dispositivos y Fuentes",
            icon: "sensor.tag.radiowaves.forward.fill",
            iconHex: 0xEF4444,
            keywords: ["sensores", "dispositivos", "pulsera", "reloj", "wearable", "bluetooth", "ble"],
            route: .settingsSensors
        ),
        SettingsSearchItem(
            id: "sensor_whoop",
            title: "WHOOP BLE (4.0 / 5.0 / MG)",
            subtitle: "Conexión directa, batería/pack, alarma, PPG 437 Hz, re-emisor FC y reinicio",
            sectionLabel: "Dispositivos y Fuentes",
            icon: "dot.radiowaves.left.and.right",
            iconHex: 0x22C55E,
            keywords: ["whoop", "ble", "bluetooth", "bateria", "pack", "voltaje", "ppg", "437", "haptico", "vibracion", "biceps", "muñeca", "offload", "broadcast", "zwift", "peloton", "cinta", "reemitir", "alarma", "reiniciar", "reboot", "cmd 29", "cmd 67", "cmd 98"],
            route: .settingsWhoop
        ),
        SettingsSearchItem(
            id: "sensor_helio",
            title: "Amazfit Helio Strap",
            subtitle: "Modo directo cifrado (Auth Key), VFC completa, sueño, alarma y BLE",
            sectionLabel: "Dispositivos y Fuentes",
            icon: "bolt.heart.fill",
            iconHex: 0x38BDF8,
            keywords: ["helio", "amazfit", "strap", "zepp", "a2445", "ble", "auth key", "authkey", "clave", "vfc completa", "fc", "frecuencia cardiaca", "alarma", "vibracion", "ancs", "bateria", "rr", "vfc", "rmssd", "biofeedback", "dlmo"],
            route: .settingsHelio
        ),
        SettingsSearchItem(
            id: "sensor_apple_health",
            title: "Apple Health (HealthKit en vivo)",
            subtitle: "Conectar permisos, sincronización rápida y re-sync 60 días",
            sectionLabel: "Dispositivos y Fuentes",
            icon: "heart.text.square.fill",
            iconHex: 0xEF4444,
            keywords: ["apple", "watch", "salud", "health", "healthkit", "sincronizar", "permisos", "gps"],
            route: .settingsAppleHealth
        ),
        SettingsSearchItem(
            id: "sensor_shortcuts",
            title: "Atajos de Apple · Sync automática",
            subtitle: "Configurar «Sync Improving», carpeta Archivos y guía rápida",
            sectionLabel: "Dispositivos y Fuentes",
            icon: "bolt.badge.automatic.fill",
            iconHex: 0x38BDF8,
            keywords: ["atajos", "shortcuts", "carpeta", "auto sync", "automatizacion", "archivos"],
            route: .settingsShortcuts
        ),

        // Experiencia e Integraciones
        SettingsSearchItem(
            id: "ai_engine",
            title: AppDistributionChannel.supportsCloudGemini ? "Motor de Inteligencia Artificial y Gemini" : "Apple Intelligence y Voz",
            subtitle: AppDistributionChannel.supportsCloudGemini
                ? "Gemini, Híbrido, Apple Intelligence, API Key y privacidad PII"
                : "Coach biométrico 100 % local en tu iPhone con Apple Intelligence",
            sectionLabel: "Inteligencia Artificial",
            icon: "sparkles",
            iconHex: 0x6366F1,
            keywords: AppDistributionChannel.supportsCloudGemini
                ? ["ia", "ai", "gemini", "apple intelligence", "api key", "clave", "modelo", "privacidad", "pii", "coach", "llamada", "voz"]
                : ["ia", "ai", "apple intelligence", "privacidad", "coach", "llamada", "voz"],
            route: .settingsAI
        ),
        SettingsSearchItem(
            id: "ai_hide_messages",
            title: "Ocultar mensajes de la IA",
            subtitle: "Esconder tarjetas automáticas en Inicio y detalle manteniendo Chat y Voz",
            sectionLabel: "Inteligencia Artificial",
            icon: "eye.slash.fill",
            iconHex: 0x6366F1,
            keywords: ["ocultar", "mensajes", "ia", "tarjetas", "esconder", "silenciar"],
            route: .settingsAI
        ),
        SettingsSearchItem(
            id: "ai_memory",
            title: "Conciencia y memoria del Coach IA",
            subtitle: "Gestionar recuerdos automáticos y hechos persistentes del Coach",
            sectionLabel: "Inteligencia Artificial",
            icon: "brain.head.profile",
            iconHex: 0x38BDF8,
            keywords: ["memoria", "conciencia", "recuerdos", "coach", "ia"],
            route: .settingsAI
        ),
        SettingsSearchItem(
            id: "notif_alarm",
            title: "Alarma inteligente y hora de dormir",
            subtitle: "Despertador inteligente, recordatorio de acostarse y Diario nocturno",
            sectionLabel: "Notificaciones y Sueño",
            icon: "alarm.fill",
            iconHex: 0xF59E0B,
            keywords: ["alarma", "despertar", "dormir", "sueño", "sueno", "recordatorio", "notificaciones", "avisos"],
            route: .settingsNotifications
        ),
        SettingsSearchItem(
            id: "notif_naps",
            title: "Detección automática de siestas y entrenos",
            subtitle: "Confirmación de siestas en 1 toque y resumen al terminar entreno",
            sectionLabel: "Notificaciones y Sueño",
            icon: "powersleep",
            iconHex: 0x22C55E,
            keywords: ["siesta", "siestas", "nap", "entreno", "resumen", "notificacion"],
            route: .settingsNotifications
        ),
        SettingsSearchItem(
            id: "int_calendar",
            title: "Apple Calendar y Google Calendar (.ics)",
            subtitle: "Sincronización de agenda, privacidad y carga cognitiva para el Coach",
            sectionLabel: "Calendario y Clima",
            icon: "calendar.badge.clock",
            iconHex: 0x38BDF8,
            keywords: ["calendario", "calendar", "google", "ics", "agenda", "eventos", "reuniones"],
            route: .settingsIntegrations
        ),
        SettingsSearchItem(
            id: "int_weather",
            title: "Clima fisiológico y estrés térmico",
            subtitle: "Ciudad, temperatura ambiental, humedad e impacto en entrenamiento",
            sectionLabel: "Calendario y Clima",
            icon: "cloud.sun.fill",
            iconHex: 0xF59E0B,
            keywords: ["clima", "tiempo", "ciudad", "calor", "humedad", "weather", "termico"],
            route: .settingsIntegrations
        ),
        SettingsSearchItem(
            id: "app_dark_mode",
            title: "Modo oscuro y pestañas visibles",
            subtitle: "Tema visual claro/oscuro y pestañas de la barra inferior",
            sectionLabel: "Apariencia y Widgets",
            icon: "moon.stars.fill",
            iconHex: 0x6366F1,
            keywords: ["oscuro", "claro", "tema", "dark", "apariencia", "pestañas", "tabs", "barra"],
            route: .settingsAppearance
        ),
        SettingsSearchItem(
            id: "app_widgets",
            title: "Widgets y presentación inicial",
            subtitle: "Diagnóstico App Group, forzar recarga de widgets y onboarding",
            sectionLabel: "Apariencia y Widgets",
            icon: "rectangle.grid.2x2.fill",
            iconHex: 0x38BDF8,
            keywords: ["widgets", "widget", "pantalla inicio", "bloqueo", "app group", "onboarding", "presentacion"],
            route: .settingsAppearance
        ),

        // Datos y Seguridad
        SettingsSearchItem(
            id: "data_security_shield",
            title: "Bloqueo Face ID y escudo de seguridad",
            subtitle: "Face ID / Touch ID, difuminado al cambiar de app, cifrado y anti-SSRF",
            sectionLabel: "Datos y Seguridad",
            icon: "lock.shield.fill",
            iconHex: 0x10B981,
            keywords: ["seguridad", "face id", "faceid", "touch id", "biometria", "bloqueo", "escudo", "privacidad", "ciberataque", "blur", "difuminar", "ocultar pantalla", "cifrado"],
            route: .settingsDataStorage
        ),
        SettingsSearchItem(
            id: "data_storage_health",
            title: "Desglose de espacio y optimizar SQLite",
            subtitle: "Ver MB por bloque, limpiar cachés/fotos huérfanas y compactar VACUUM",
            sectionLabel: "Datos y Seguridad",
            icon: "internaldrive.fill",
            iconHex: 0x10B981,
            keywords: ["espacio", "almacenamiento", "mb", "cache", "caché", "limpiar", "optimizar", "vacuum", "fotos", "huerfanas", "sqlite"],
            route: .settingsDataStorage
        ),
        SettingsSearchItem(
            id: "data_icloud",
            title: "SQLite WAL y bóveda cifrada en iCloud",
            subtitle: "Copia automática AES-256-GCM en iCloud Drive y fusión entre dispositivos",
            sectionLabel: "Datos y Seguridad",
            icon: "icloud.and.arrow.up.fill",
            iconHex: 0x38BDF8,
            keywords: ["icloud", "nube", "cifrado", "aes", "sincronizar", "boveda", "wal", "base de datos"],
            route: .settingsDataStorage
        ),
        SettingsSearchItem(
            id: "data_backup_import",
            title: "Copia .improvingbak e importar exportar.zip",
            subtitle: "Exportar o restaurar copia completa e importar historial de Apple Salud",
            sectionLabel: "Datos y Seguridad",
            icon: "externaldrive.badge.checkmark",
            iconHex: 0x6366F1,
            keywords: ["copia", "backup", "improvingbak", "restaurar", "exportar", "importar", "zip", "xml", "migracion"],
            route: .settingsDataStorage
        )
    ]

    static func normalize(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "es_ES"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func search(_ rawQuery: String) -> [SettingsSearchItem] {
        let norm = normalize(rawQuery)
        guard !norm.isEmpty else { return [] }
        let tokens = norm.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !tokens.isEmpty else { return [] }
        let visibleItems: [SettingsSearchItem] = AppDistributionChannel.supportsProprietaryWearableProtocols
            ? allItems
            : allItems.filter { $0.id != "sensor_whoop" && $0.id != "sensor_helio" }
        return visibleItems.filter { item in
            let haystack = normalize(
                "\(item.title) \(item.subtitle) \(item.sectionLabel) \(item.keywords.joined(separator: " "))"
            )
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }
}

struct SettingsSectionGroupCard<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(ImprovingFont.microLabel(10.5))
                .foregroundColor(BevelColors.textMuted)
                .padding(.horizontal, 22)

            BevelCard {
                VStack(spacing: 0) {
                    content()
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct SettingsMenuRowView: View {
    let icon: String
    let iconColor: Color
    let title: String
    let subtitle: String
    var badge: String? = nil
    var badgeColor: Color = BevelColors.emeraldEnd
    let action: () -> Void

    var body: some View {
        Button {
            AppHaptics.selection()
            action()
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 34, height: 34)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(iconColor))

                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(ImprovingFont.cardTitle(14.5))
                        .foregroundColor(BevelColors.textPrimary)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 6)

                if let badge {
                    Text(badge)
                        .font(ImprovingFont.microLabel(9.5))
                        .foregroundColor(badgeColor)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(badgeColor.opacity(0.14)))
                }

                Image(systemName: "chevron.right")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundColor(BevelColors.textMuted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
