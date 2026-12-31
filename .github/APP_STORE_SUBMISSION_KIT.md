# Kit de Publicación App Store Connect — Improving

Guía lista para copiar y pegar al crear la ficha pública de **Improving** en App Store Connect manteniendo intacta tu app privada de TestFlight (`com.improving.health.ios`).

---

## 1. Coordenadas de las 2 apps (convivencia limpia)

| Entorno | Bundle ID principal | App Group | Workflow GitHub Actions |
| --- | --- | --- | --- |
| **TestFlight Lab Privado** (tuyo y testers) | `com.improving.health.ios` | `group.com.improving.health.ios` | `iOS TestFlight Release` (automático en `git push`) |
| **App Store Pública** (Apple Review / usuarios) | `com.improving.health.appstore` | `group.com.improving.health.appstore` | `iOS App Store Public Release` (manual `workflow_dispatch`, compila con `-DAPP_STORE`) |

---

## 2. Checklist de configuración (solo 1 vez, ~10 min)

### A. Activar GitHub Pages (1 clic)
1. Ve a tu repo en GitHub → **Settings** → **Pages**.
2. En **Source**, elige **Deploy from a branch** → Branch **`main`** → Folder **`/docs`** → **Save**.
3. En 1 minuto estarán vivas:
   - **Marketing / Inicio:** `https://unaiiglesiaslda-design.github.io/improving-ios/`
   - **Política de Privacidad:** `https://unaiiglesiaslda-design.github.io/improving-ios/privacy/`
   - **Términos y Normas:** `https://unaiiglesiaslda-design.github.io/improving-ios/terms/`
   - **URL de Soporte:** `https://unaiiglesiaslda-design.github.io/improving-ios/support/`

### B. Apple Developer Portal (`developer.apple.com → Identifiers`)
1. Crea el **App Group**: `group.com.improving.health.appstore` (`Improving App Store Group`).
2. Crea los **4 Bundle IDs** (tipo *App IDs → App*):
   - `com.improving.health.appstore` → marca **HealthKit**, **App Groups** (asigna `group.com.improving.health.appstore`) y **Sign in with Apple**.
   - `com.improving.health.appstore.widgets` → marca **App Groups** (asigna `group.com.improving.health.appstore`).
   - `com.improving.health.appstore.watchkitapp` → marca **HealthKit** y **App Groups** (asigna `group.com.improving.health.appstore`).
   - `com.improving.health.appstore.watchkitapp.widgets` → marca **App Groups** (asigna `group.com.improving.health.appstore`).

### C. Supabase (`Authentication → Providers → Apple`)
- En **Authorized Client IDs**, añade `com.improving.health.appstore` separado por coma junto al actual:
  ```
  com.improving.health.ios,com.improving.health.appstore
  ```

---

## 3. Textos listos para copiar en App Store Connect

### Español (España)
- **Nombre (máx. 30):** `Improving` *(o `Improving: Sueño y VFC` si `Improving` ya estuviera cogido)*
- **Subtítulo (máx. 30):** `Recuperación, sueño y fitness`
- **Texto promocional (máx. 170):**
  > Recuperación, sueño, esfuerzo, nutrición y biología sobre tus datos reales de Apple Salud, con Coach privado en tu iPhone mediante Apple Intelligence.
- **Palabras clave (máx. 100):**
  `vfc,hrv,sueño,recuperacion,esfuerzo,apple watch,fitness,nutricion,entrenamiento,salud,edad biologica`
- **Descripción:**
  > Improving analiza tus datos reales de Apple Salud, Apple Watch y monitores cardíacos Bluetooth estándar para mostrarte de un vistazo cómo recuperas, cómo duermes y cuánto puedes exigirle hoy a tu cuerpo — sin inventar métricas y con privacidad local por diseño.
  >
  > **RECUPERACIÓN Y MONITOR DE SALUD**
  > • Cálculo de VFC (RMSSD durante todo el sueño, sueño profundo o SDNN de Apple Salud) sobre tu propia línea base móvil.
  > • Frecuencia cardíaca en reposo, SpO₂, frecuencia respiratoria y variación de temperatura nocturna.
  > • Detección de tendencias y ritmo cardíaco diurno y nocturno.
  >
  > **SUEÑO, ESTRÉS Y BATERÍA CORPORAL**
  > • Arquitectura completa del sueño (Profundo, REM, Ligero), curva nocturna de pulso y necesidad real de descanso ajustada a tu edad.
  > • Separación entre estrés mental en reposo y carga física, más evolución continua de tu batería de energía.
  > • Alarma inteligente en Apple Watch para despertar en fase ligera.
  >
  > **FITNESS, FUERZA Y NUTRICIÓN**
  > • Carga cardiovascular (TRIMP), carga muscular, frescura por grupo muscular, VO₂ máx. y recuperación de frecuencia cardíaca.
  > • Escáner de códigos de barras, etiquetas nutricionales y base de datos de alimentos con macros, fibra, hidratación y ventana de cafeína.
  > • Registro de fuerza y rutinas personalizadas.
  >
  > **COACH CORE CON APPLE INTELLIGENCE (100 % EN TU IPHONE)**
  > • Conversa por texto o voz con tu copiloto biométrico local (compatible con Apple Intelligence en iOS 26 y motor fisiológico determinista local).
  > • Extrae biomarcadores de analíticas y analiza comidas en tu dispositivo sin enviar tu historial de salud a servidores de IA externos.
  >
  > **AMIGOS OPCIONAL Y PRIVACIDAD REAL**
  > • Comparte solo las métricas que elijas mediante invitación privada, compite en retos de 7 días o activa el Modo Sigilo en 1 toque.
  > • Tus datos de Apple Salud viven en tu iPhone; sin anuncios ni rastreadores.
  >
  > *Aviso de bienestar: Improving tiene fines exclusivamente informativos y de bienestar deportivo. No es un dispositivo médico ni sustituye el diagnóstico o consejo de un profesional sanitario.*

### English (Optional secondary localization)
- **Subtitle:** `Recovery, Sleep & HRV Coach`
- **Promotional Text:** `Turn real Apple Health & Apple Watch readings into clear Recovery, Sleep, Strain, Nutrition & Biology insights—powered locally on-device by Apple Intelligence.`

---

## 4. App Privacy (Privacy Nutrition Label en App Store Connect)

Marca exactamente estos valores (coinciden 1:1 con `ImprovingApp/Resources/PrivacyInfo.xcprivacy`):
- **Do you collect data from this app?** → **Yes** *(solo si el usuario decide crear cuenta voluntaria en la pestaña opcional Amigos)*
- **Tipos de datos:**
  1. **Contact Info → Email Address** → *App Functionality* · Linked to User: **Yes** · Tracking: **No**
  2. **Contact Info → Name** → *App Functionality* · Linked to User: **Yes** · Tracking: **No**
  3. **Identifiers → User ID** → *App Functionality* · Linked to User: **Yes** · Tracking: **No**
  4. **Health & Fitness → Health** → *App Functionality* · Linked to User: **Yes** · Tracking: **No**
  5. **Health & Fitness → Fitness** → *App Functionality* · Linked to User: **Yes** · Tracking: **No**
- **Data Used to Track You:** **None** (`NSPrivacyTracking = false`).

---

## 5. App Review Notes (Notas para el revisor de Apple — copiar y pegar)

> **App Review Notes:**
> - **HealthKit & Zero Fabricated Data:** Improving reads real Apple Health data locally on-device (sleep, HRV, heart rate, SpO₂, respiratory rate, workouts). No health data is ever used for ads or sold to third parties.
> - **No Account Required for Core Features:** All core tabs (Hoy, Fitness, Nutrición, Biología, Diario, Coach IA) work completely offline and locally with zero account creation.
> - **Optional Social Tab ("Amigos"):** Account creation (Email/Password or Sign in with Apple) is strictly optional and used only for private invite-code friend sharing. It includes mandatory Community Guidelines & Privacy acceptance at signup, instant user blocking (immediately hides all content from blocked users), content/user reporting, Stealth Mode, optional 2FA, and permanent in-app account deletion (*Amigos → Perfil y Seguridad → Eliminar cuenta*).
> - **On-Device AI:** AI features run strictly on-device via Apple Intelligence (`FoundationModels` on iOS 26 compatible devices) + Apple Vision OCR + local deterministic physiology engines. No external AI API key is needed or requested.
> - **Wellness Disclaimer & Sources:** Improving is strictly an informational sports wellness application, not a medical device. Scientific references and medical disclaimers are visible in-app under *Ajustes → Privacidad, Términos y Fuentes clínicas* and on the Biología and Coach screens.
> - **Standard Bluetooth Heart Rate (Optional):** Bluetooth access supports standard Bluetooth SIG Heart Rate Monitors (`0x180D`) during workouts and biofeedback; the app works fully without any Bluetooth peripheral.
