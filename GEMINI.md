# Reglas de Proyecto — Improving iOS

## 1. Versionado Automático Conservador (`MARKETING_VERSION`)

Antes de crear un commit con cambios en `Improving` (`C:\Users\aitor\Documents\improving-ios`), evalúa el impacto real del cambio y decide automáticamente si actualizar `MARKETING_VERSION` en `project.yml` (replicándolo también en `C:\Users\aitor\Documents\noop-main\IOS\project.yml`, nunca en `noop-main\project.yml`).

### Criterios de salto (`MAJOR.MINOR.PATCH`)

1. **Sin cambio (`+0.0.0` — mantener `X.Y.Z`)**
   - Cambios minúsculos o sin impacto directo perceptible para el usuario: typos, textos menores, ajustes de CI/workflows, documentación, reglas, tests, refactors internos pequeños o correcciones de compilación de un commit inmediatamente anterior.
   - *(TestFlight sigue incrementando `CURRENT_PROJECT_VERSION` automáticamente en cada build.)*

2. **Patch (`+0.0.1`, ej. `1.0.5 → 1.0.6`, `1.0.9 → 1.0.10`)** — *progreso habitual*
   - Correcciones de bugs reales (BLE/WHOOP, HealthKit, cálculos biométricos, persistencia, UI rota), mejoras de estabilidad/rendimiento, pulido visual apreciable o pequeñas mejoras sobre funciones existentes.
   - **No** saltar a `MINOR` automáticamente al pasar de `.9`: `1.0.10`, `1.0.11`, etc. son completamente válidos mientras sean parches/mejoras incrementales.

3. **Minor (`+0.1.0`, resetea `PATCH` a `0`, ej. `1.0.12 → 1.1.0`)** — *exige nueva capacidad real*
   - Solo cuando la entrega añade una **funcionalidad nueva importante** visible para el usuario (una nueva pantalla, un motor/capacidad nueva de peso como VBT 100 Hz, Memoria IA consciente, detección de siestas, nuevo sensor/dispositivo) o un paquete consolidado de múltiples mejoras mayores.
   - **No** saltar a `MAJOR` automáticamente al pasar de `1.9.x`: `1.10.0`, `1.11.0`, etc. son válidos; la versión `2.0.0` nunca se regala por acumulación de minors.

4. **Major (`+1.0.0`, ej. `1.x.y → 2.0.0`, `3.0.0`)** — *barrera muy alta*
   - Reservado exclusivamente para hitos generacionales: rediseño completo de toda la app, re-arquitectura profunda multi-pilar o cambio radical de generación de producto.
   - **Regla de freno**: **NUNCA** subir `MAJOR` (`2.0.0`, `3.0.0`, …) unilateralmente; propónselo antes al usuario y espera confirmación explícita.

### Invariantes obligatorios
- **Monotonía**: jamás reducir `MARKETING_VERSION` (TestFlight / App Store Connect exige versión `>=` a la anterior).
- **Una sola subida por entrega**: si un cambio necesita un commit de fix inmediato (p. ej. error de compilación en Xcode CI), no volver a subir la versión.
- **Transparencia**: indicar siempre en la respuesta final si la versión se mantuvo o subió (ej. `Versión: 1.0.5 → 1.0.6 (patch)` o `Versión: 1.0.5 (sin cambio)`) junto al motivo en una frase.
- **Espejo limpio**: al replicar cambios de `improving-ios` a `noop-main`, copiar `project.yml` solo a `noop-main\IOS\project.yml` (nunca tocar `noop-main\project.yml` ni `noop-main\android`).
