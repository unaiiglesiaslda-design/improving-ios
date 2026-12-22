import Foundation
import AppIntents

/// Native iOS Apple Shortcuts (`Atajos`) action — requires ZERO paid Apple Developer entitlements!
/// Runs silently in the background (`openAppWhenRun = false`) when triggered by an iOS Personal Automation
/// (e.g. every 4 hours, every morning, or when opening Improving) and delivers real Apple Health samples straight into Improving.
struct SyncAppleHealthShortcutIntent: AppIntent {
    static var title: LocalizedStringResource = "Sincronizar Salud en Improving"
    static var description: IntentDescription? = IntentDescription(
        "Envía automáticamente tus muestras reales de Salud (VFC, FC, FCR, Sueño, FR, SpO₂, Temperatura, Pasos y Calorías) a Improving."
    )
    static var openAppWhenRun: Bool = false

    @Parameter(title: "Valores de FC (ppm)", description: "Lista de valores de 'Buscar muestras de Salud' (Frecuencia cardíaca → Valor)")
    var hrValues: [String]?

    @Parameter(title: "Fechas de FC", description: "Fechas de 'Buscar muestras de Salud' (Frecuencia cardíaca → Fecha de inicio)")
    var hrDates: [String]?

    @Parameter(title: "Valores de VFC (ms)", description: "Valores de Variabilidad de la frecuencia cardíaca")
    var hrvValues: [String]?

    @Parameter(title: "Fechas de VFC", description: "Fechas de Variabilidad de la frecuencia cardíaca")
    var hrvDates: [String]?

    @Parameter(title: "Valores de FC en reposo", description: "Valores de Frecuencia cardíaca en reposo")
    var rhrValues: [String]?

    @Parameter(title: "Fechas de FC en reposo", description: "Fechas de Frecuencia cardíaca en reposo")
    var rhrDates: [String]?

    @Parameter(title: "Fases de Sueño", description: "Valores de Sueño (Profundo, REM, Esencial, Despierto, En cama)")
    var sleepValues: [String]?

    @Parameter(title: "Inicios de Sueño", description: "Fecha de inicio de cada muestra de Sueño")
    var sleepStarts: [String]?

    @Parameter(title: "Fines de Sueño", description: "Fecha de finalización de cada muestra de Sueño")
    var sleepEnds: [String]?

    @Parameter(title: "Valores de Frecuencia respiratoria", description: "Valores de Frecuencia respiratoria")
    var respValues: [String]?

    @Parameter(title: "Fechas de Frecuencia respiratoria")
    var respDates: [String]?

    @Parameter(title: "Valores de SpO₂ (%)", description: "Valores de Oxígeno en sangre")
    var spo2Values: [String]?

    @Parameter(title: "Fechas de SpO₂")
    var spo2Dates: [String]?

    @Parameter(title: "Temperatura muñeca (°C)", description: "Valores de Temperatura de la muñeca al dormir")
    var tempValues: [String]?

    @Parameter(title: "Fechas de Temperatura")
    var tempDates: [String]?

    @Parameter(title: "Fines de Temperatura", description: "Fecha de finalización de las muestras de temperatura al dormir")
    var tempEnds: [String]?

    @Parameter(title: "Valores de Pasos")
    var stepsValues: [String]?

    @Parameter(title: "Fechas de Pasos")
    var stepsDates: [String]?

    @Parameter(title: "Calorías activas (kcal)")
    var kcalValues: [String]?

    @Parameter(title: "Fechas de Calorías activas")
    var kcalDates: [String]?

    @Parameter(title: "VO₂ máx. (mL/kg·min)")
    var vo2Values: [String]?

    @Parameter(title: "Fechas de VO₂ máx.")
    var vo2Dates: [String]?

    @Parameter(title: "Recuperación de FC (ppm)")
    var hrrValues: [String]?

    @Parameter(title: "Fechas de Recuperación de FC")
    var hrrDates: [String]?

    @Parameter(title: "Distancia (km)")
    var distanceValues: [String]?

    @Parameter(title: "Fechas de Distancia")
    var distanceDates: [String]?

    @Parameter(title: "Distancia en bicicleta (km)")
    var cyclingDistanceValues: [String]?

    @Parameter(title: "Fechas de Distancia en bicicleta")
    var cyclingDistanceDates: [String]?

    @Parameter(title: "Distancia natación (m o km)")
    var swimmingDistanceValues: [String]?

    @Parameter(title: "Fechas de Distancia natación")
    var swimmingDistanceDates: [String]?

    @Parameter(title: "Pisos subidos (desnivel)")
    var flightsValues: [String]?

    @Parameter(title: "Fechas de Pisos subidos")
    var flightsDates: [String]?

    @Parameter(title: "Peso corporal (kg)")
    var weightValues: [String]?

    @Parameter(title: "Fechas de Peso")
    var weightDates: [String]?

    @Parameter(title: "Grasa corporal (%)")
    var bodyFatValues: [String]?

    @Parameter(title: "Fechas de Grasa corporal")
    var bodyFatDates: [String]?

    @Parameter(title: "Masa magra (kg)")
    var leanMassValues: [String]?

    @Parameter(title: "Fechas de Masa magra")
    var leanMassDates: [String]?

    @Parameter(title: "Glucosa en sangre")
    var glucoseValues: [String]?

    @Parameter(title: "Fechas de Glucosa")
    var glucoseDates: [String]?

    @Parameter(title: "Nombres de Entrenamientos")
    var workoutNames: [String]?

    @Parameter(title: "Inicios de Entrenamientos")
    var workoutStarts: [String]?

    @Parameter(title: "Fines de Entrenamientos")
    var workoutEnds: [String]?

    @Parameter(title: "Duraciones de Entrenamientos")
    var workoutDurations: [String]?

    @Parameter(title: "Calorías de Entrenamientos")
    var workoutKcals: [String]?

    @Parameter(title: "Distancias de Entrenamientos")
    var workoutDistances: [String]?

    @Parameter(title: "Líneas de Entrenamientos (opcional)")
    var workoutLines: [String]?

    @Parameter(title: "JSON o texto libre (opcional)", description: "Alternativa: pega aquí un Diccionario JSON o líneas tipo 'hrv|fecha|valor'")
    var rawTextOrJson: String?

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let envelope = ShortcutsSyncEnvelope(
            source: "Atajos de Apple",
            createdAtEpoch: Int64(Date().timeIntervalSince1970),
            hrValues: hrValues,
            hrDates: hrDates,
            hrvValues: hrvValues,
            hrvDates: hrvDates,
            rhrValues: rhrValues,
            rhrDates: rhrDates,
            respValues: respValues,
            respDates: respDates,
            spo2Values: spo2Values,
            spo2Dates: spo2Dates,
            tempValues: tempValues,
            tempDates: tempDates,
            tempEnds: tempEnds,
            stepsValues: stepsValues,
            stepsDates: stepsDates,
            kcalValues: kcalValues,
            kcalDates: kcalDates,
            vo2Values: vo2Values,
            vo2Dates: vo2Dates,
            hrrValues: hrrValues,
            hrrDates: hrrDates,
            distanceValues: distanceValues,
            distanceDates: distanceDates,
            cyclingDistanceValues: cyclingDistanceValues,
            cyclingDistanceDates: cyclingDistanceDates,
            swimmingDistanceValues: swimmingDistanceValues,
            swimmingDistanceDates: swimmingDistanceDates,
            flightsValues: flightsValues,
            flightsDates: flightsDates,
            weightValues: weightValues,
            weightDates: weightDates,
            bodyFatValues: bodyFatValues,
            bodyFatDates: bodyFatDates,
            leanMassValues: leanMassValues,
            leanMassDates: leanMassDates,
            glucoseValues: glucoseValues,
            glucoseDates: glucoseDates,
            sleepValues: sleepValues,
            sleepStarts: sleepStarts,
            sleepEnds: sleepEnds,
            workoutNames: workoutNames,
            workoutStarts: workoutStarts,
            workoutEnds: workoutEnds,
            workoutDurations: workoutDurations,
            workoutKcals: workoutKcals,
            workoutDistances: workoutDistances,
            workoutLines: workoutLines,
            rawTextOrJson: rawTextOrJson
        )

        guard ShortcutsHealthSyncImporter.envelopeHasAnyContent(envelope) else {
            return .result(value: "No se recibieron muestras. Ejecuta esta acción desde tu atajo «Sync Improving» en la app Atajos.")
        }
        guard ShortcutsHealthSyncImporter.saveEnvelopeToInbox(envelope, postNotification: false) != nil else {
            return .result(value: "No se pudo guardar la sincronización en Improving.")
        }
        // Immediately parse, merge into persisted store & refresh WidgetKit even when app is closed!
        let importedDays = await ShortcutsHealthSyncImporter.processPendingInboxInBackground()
        if importedDays > 0 {
            return .result(value: "✓ Datos de Apple Salud sincronizados en Improving (\(importedDays) días).")
        }
        return .result(value: "✓ Datos de Apple Salud enviados a Improving.")
    }
}

struct ImprovingAppShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: SyncAppleHealthShortcutIntent(),
            phrases: [
                "Sincronizar salud en \(.applicationName)",
                "Enviar datos de salud a \(.applicationName)"
            ],
            shortTitle: "Sincronizar Salud",
            systemImageName: "heart.text.square.fill"
        )
    }
}
