<div align="center">

<img src="ImprovingApp/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-1024.png" width="108" alt="Improving iOS" />

# Improving — iOS & watchOS

**Plataforma nativa de biometría, rendimiento fisiológico, sueño, nutrición e inteligencia personal para iPhone y Apple Watch.**

[![Version](https://img.shields.io/badge/version-1.16.4-0A84FF?style=flat-square)](project.yml)
[![Platform](https://img.shields.io/badge/platform-iOS%2017%2B%20%7C%20watchOS%2010%2B-1C1C1E?style=flat-square)](project.yml)
[![Swift](https://img.shields.io/badge/Swift-5.9-F05138?style=flat-square&logo=swift&logoColor=white)](project.yml)
[![Tests](https://img.shields.io/badge/tests-222%20unit%20tests-30D158?style=flat-square)](ImprovingTests)
[![Dependencies](https://img.shields.io/badge/external%20deps-0%20(100%25%20native)-5E5CE6?style=flat-square)](project.yml)

</div>

---

## Descripción general

**Improving** es una aplicación nativa en SwiftUI para **iOS 17+** y **watchOS 10+** diseñada con arquitectura *local-first* y cero dependencias externas. Unifica en un único motor fisiológico los datos en bruto de **WHOOP 4.0 / 5.0 (BLE directo)**, **Apple Watch (HealthKit + app nativa watchOS)** y **Amazfit Helio Strap (BLE cifrado nativo + Zepp)** mediante reconciliación multi-sensor no destructiva.

El proyecto comprende **299 archivos Swift (~204k LOC)** distribuidos en **5 targets** (`Improving`, `ImprovingWidgets`, `ImprovingWatch`, `ImprovingWatchWidgets`, `ImprovingTests`) y **3 Swift Packages locales** (`WhoopProtocol`, `WhoopBLE`, `AppleWatchReader`).

---

## Arquitectura del sistema

```mermaid
flowchart TB
    subgraph Sensors["Capa de Sensores y Protocolos"]
        W["WHOOP 4.0 / 5.0<br/>WhoopProtocol + WhoopBLE (CoreBluetooth)"]
        AW["Apple Watch & Salud<br/>AppleWatchReader (HealthKit) + ImprovingWatch"]
        HS["Amazfit Helio Strap<br/>HelioProtocol (ECDH B-163 / AES-128 + GDSP)"]
    end

    subgraph Reconciler["Motor de Fusión y Fisiología"]
        RAW["Capas Inmutables por Sensor<br/>WatchRawDaySnapshot · WhoopBleDailySensorCache"]
        FUS["DualSensorFusionEngine<br/>Reconciler conmutativo y líneas base causales"]
        PHY["Motores Fisiológicos<br/>SleepStagerV2 · CircadianTwin · AutonomicInsights · VBT 100 Hz"]
    end

    subgraph Storage["Persistencia y Seguridad"]
        SQL["ImprovingSQLiteStore (WAL + Migración atómica)"]
        KC["KeychainSecretStore + AppBiometricLockManager (Face ID)"]
        IC["ImprovingCloudBackupService + AppBackupService (cifrado)"]
    end

    subgraph Experience["Experiencia iOS & watchOS"]
        APP["ImprovingApp (SwiftUI)<br/>Hoy · Monitor · Sueño · Fitness · Biología · Nutrición · Diario · IA"]
        WID["ImprovingWidgets + Live Activities (Dynamic Island)"]
        WAT["ImprovingWatch + Complicaciones watchOS"]
    end

    W --> RAW
    AW --> RAW
    HS --> RAW
    RAW --> FUS --> PHY
    PHY --> SQL
    SQL --> APP
    SQL --> WID
    SQL --> WAT
    KC -.-> APP
    IC -.-> SQL
```

---

## Soporte de wearables y fusión multi-sensor

| Dispositivo | Conexión | Capacidades principales |
| :--- | :--- | :--- |
| **WHOOP 4.0 / 5.0** | BLE directo (`WhoopProtocol` + `WhoopBLE`) | Descarga histórica 1 Hz / bins de 5 min, RMSSD beat-to-beat, RSA FR, temperatura de piel, estadificación de sueño PSG (`WhoopSleepStagerV2`), alarmas hápticas nativas, broadcast FC, control hardware y detección de fuera de muñeca. |
| **Apple Watch** | HealthKit (`AppleWatchReader`) + App `ImprovingWatch` | Fases de sueño, HRV (RMSSD desde series de latidos + SDNN), SpO₂, FR, temperatura de muñeca, VO₂max, entrenos, alarmas inteligentes de sueño ligero, captura 100 Hz para fuerza VBT y complicaciones watchOS. |
| **Amazfit Helio Strap** | BLE cifrado nativo (`HelioProtocol`) + HealthKit / Importador Zepp | Autenticación ECDH B-163 / AES-128 (login Zepp en 1 paso con guardado en Keychain), descarga GDSP (sueño, RMSSD/SDNN, SpO₂, FR, temperatura de piel Type 46, FCR, estrés, actividad 1 Hz), vibración/alarmas, entrenos en vivo y exportación a Apple Salud. |
| **Modo Fusión Dual** | `DualSensorFusionEngine` | Modos `Auto (Lo mejor de ambos)`, `WHOOP prioritario` y `Apple Watch prioritario` con **aislamiento estricto de líneas base por sensor** (nunca mezcla escalas distintas de HRV, FCR ni temperatura entre dispositivos). |

---

## Módulos y funcionalidades clave

### Fisiología, Sueño y Recuperación
- **Límites fisiológicos Noche / Día anclados al sueño real**: las curvas continuas de VFC, SpO₂ y frecuencia respiratoria en Monitor de salud no se cortan artificialmente a las `00:00`; la **Noche** abarca estrictamente `[inicio_sueño, fin_sueño]` y el **Día** continúa desde el despertar hasta el inicio del siguiente sueño cruzando medianoche de forma natural.
- **Zonas de tendencia dinámicas (`RollingTrendBandEngine`)**: bandas personales curvas basadas en histórico rodante en Monitor de salud, Tendencias, Biología y sparklines de Inicio.
- **Estadificación de sueño `WhoopSleepStagerV2` y detección de siestas (`NapDetectionEngine`)**: fases Vigilia / REM / Esencial / Profundo con rangos recomendados, gráfico interactivo y cálculo automático de deuda y necesidad de sueño.
- **Gemelo circadiano y batería corporal (`CircadianDigitalTwinEngine`, `AutonomicDeepInsightsEngine`)**: estrés físico y mental diferenciado, batería energética continua cada 5 min, ventana óptima de cafeína y morfología nocturna de FC.

### Entrenamiento, Fuerza VBT y Cardiometría
- **Gráfico de FC diurna (estilo Zepp)** en Inicio y detalle de entrenos con scrubbing táctil y coherencia exacta 1:1 entre la curva y los indicadores **Mín. / Media / Máx.** en todos los modos.
- **Recuperación de frecuencia cardíaca (HRR) anclada al pico real** (independiente de cuándo pulses detener el entreno), zonas Karvonen Z0–Z5, carga cardiovascular vs. muscular (ACWR) y esfuerzo calibrado por sexo/fisiología.
- **Fuerza VBT 100 Hz en directo (`LiveStrengthVbtScreen`, `StrengthVbtMotionEngine`)**: seguimiento en tiempo real de velocidad de ejecución, series, repeticiones, 1RM estimado y Live Activities en la Dynamic Island.

### Nutrición, Diario e Inteligencia Personal
- **Nutrición completa**: base de datos española (`SpanishNutritionDatabase`), escáner OpenFoodFacts, estimación espacial por cámara de profundidad (`MealDepthCameraView`, `MealSpatialGeometryEngine`) y desglose de micronutrientes.
- **Diario inteligente con auto-registro**: correlación de hábitos con recuperación/sueño y detección automática de señales biométricas y de contexto (clima con `WeatherContextService` y agenda con `CalendarContextEngine`).
- **Coach IA multimodal y llamada de voz en directo**: soporte híbrido para **Apple Intelligence on-device (`FoundationModels`)** y **Gemini API (`GeminiCoachService`, `LiveVoiceCallController`)** con memoria consciente (`CoachConsciousnessEngine`) y contexto completo de tus métricas.

### Seguridad y Privacidad (*Local-First*)
- **Persistencia local SQLite en modo WAL** (`ImprovingSQLiteStore`) con copias de seguridad cifradas (`AppBackupService`, `ImprovingCloudBackupService`).
- **Protección de secretos y acceso**: claves y tokens exclusivamente en **iOS Keychain** (`KeychainSecretStore`, `HelioKeychainStore`), bloqueo biométrico con **Face ID / Touch ID** (`AppBiometricLockManager`) y salvaguardas de integridad en tiempo de ejecución (`AppSecurityGuard`).
- **Declaraciones de privacidad** (`PrivacyInfo.xcprivacy`) en todos los targets (app, widgets iOS, app watchOS y complicaciones).

---

## Estructura del repositorio

```text
improving-ios/
├── project.yml                         # Definición XcodeGen (5 targets + 3 SPM locales)
├── ImprovingApp/
│   ├── Sources/
│   │   ├── Screens/                    # 34 vistas SwiftUI (Hoy, Sueño, Fitness, Biología, Nutrición, Diario, IA, Ajustes)
│   │   ├── Components/                 # Gráficos biométricos interactivos, tarjetas Bevel, sparklines
│   │   ├── Services/                   # Motores fisiológicos, IA, SQLite, seguridad, importadores y HelioProtocol/
│   │   ├── State/                      # ImprovingStore modularizado por dominio
│   │   ├── Models/                     # Modelos biométricos, nutrición, diario y masterplan
│   │   └── Theme/                      # Sistema visual, tipografía y tokens de color
│   └── Resources/                      # Assets, AppIcon, fuentes, sonidos, Info.plist y PrivacyInfo.xcprivacy
├── ImprovingWatch/                     # App nativa watchOS 10+ (anillos, entrenos, alarma inteligente, registro rápido)
├── ImprovingWidgets/                   # Widgets iOS + Live Activities (Dynamic Island)
├── ImprovingWatchWidgets/              # Complicaciones nativas para esferas de Apple Watch
├── SharedWatchContract/                # Contrato compartido iOS ↔ watchOS y detector de fase de sueño ligero
├── Packages/
│   ├── WhoopProtocol/                  # Decodificador/codificador binario del protocolo WHOOP 4.0 / 5.0
│   ├── WhoopBLE/                       # Cliente CoreBluetooth, reconexión, bond y descarga histórica WHOOP
│   └── AppleWatchReader/               # Lector HealthKit de alta precisión (HRV, sueño, vitales, entrenos, HRR)
├── ImprovingTests/                     # 10 suites con 222 tests unitarios y benchmarks
├── Shortcuts/                          # Atajos de iOS para sincronización auxiliar
└── .github/workflows/                  # CI de compilación, firma de Shortcuts y despliegue a TestFlight
```

---

## Requisitos y compilación local

### Prerrequisitos
- **macOS** con **Xcode 16.0+** (SDK iOS 17+ y watchOS 10+)
- **[XcodeGen](https://github.com/yonaskolb/XcodeGen)** (`brew install xcodegen`)

### Generar proyecto y abrir en Xcode

```bash
git clone https://github.com/unaiiglesiaslda-design/improving-ios.git
cd improving-ios
xcodegen generate
open Improving.xcodeproj
```

### Ejecutar la suite de tests (222 tests)

```bash
xcodebuild test \
  -project Improving.xcodeproj \
  -scheme Improving \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

Las 10 suites en [`ImprovingTests/`](ImprovingTests) cubren:
- `MasterplanM1ToM4Tests` — reconciliación multi-sensor, estrés, batería corporal y circadiano.
- `P3ServicesAndIntegrationTests` — protocolos WHOOP/Helio, límites Noche/Día, bandas de tendencia, gráficos de FC y temperatura.
- `AppleHealthExportImporterTests` — importación masiva y normalización de Apple Salud.
- `HrrFusionAndCoachContextTests` — HRR anclado al pico y serialización de contexto IA.
- `LiveStrengthVbtTests` — cinemática VBT a 100 Hz y fusión de entrenos de fuerza.
- `WhoopBleSyncLoopTests` — ciclos de sincronización y deduplicación BLE WHOOP.
- `CalendarContextEngineTests` — correlación biométrica con eventos de calendario.
- `PersistenceOptimizationParityTests` — paridad y migraciones SQLite.
- `PerformanceAndSecurityBenchmarksTests` & `SecurityHardeningTests` — benchmarks de rendimiento y endurecimiento de seguridad.

---

## CI/CD y TestFlight

El repositorio incluye 3 workflows en [`.github/workflows/`](.github/workflows):

| Workflow | Disparador | Función |
| :--- | :--- | :--- |
| `ios-testflight.yml` | Push a `main` / manual (`workflow_dispatch`) | Genera el proyecto con XcodeGen, compila el archivo firmado `.ipa` (iOS + watchOS + Widgets) con build incremental automático y sube la compilación a **TestFlight**. |
| `ios-build.yml` | Manual / PR | Verificación de compilación y generación del proyecto sin subida a App Store Connect. |
| `sign-shortcuts.yml` | Manual | Firma de atajos `.shortcut` auxiliares incluidos en el repositorio. |

---

## Aviso

Improving es una herramienta personal de seguimiento biométrico y rendimiento deportivo. Los cálculos fisiológicos, alertas y recomendaciones del coach IA tienen fines informativos y **no sustituyen diagnóstico ni consejo médico profesional**.
