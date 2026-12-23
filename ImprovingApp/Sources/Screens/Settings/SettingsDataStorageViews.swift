import SwiftUI
import UIKit
import UniformTypeIdentifiers

private enum DataStorageImportMode: Equatable {
    case healthExport
    case backupRestore
    case iCloudFolder
}

// MARK: - Almacenamiento, Copias e iCloud Screen

struct SettingsDataStorageScreen: View {
    var store: ImprovingStore
    let onBack: () -> Void

    @State private var activeFileImportMode: DataStorageImportMode? = nil
    @State private var exportedBackupURL: URL? = nil
    @State private var isExportingBackup: Bool = false
    @State private var pendingBackupRestoreURL: URL? = nil
    @State private var backupStatusToast: (ok: Bool, text: String)? = nil

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailSheetHeader(title: "Almacenamiento y Copias", onBack: onBack)

                // 1. NEW Storage Health Breakdown & 1-Tap Optimizer Card
                StorageHealthBreakdownCard(store: store)
                    .padding(.horizontal, 16)

                // 2. Native SQLite3 WAL + AES-256-GCM Encrypted iCloud Sync Card
                SQLiteAndICloudSyncCard(
                    store: store,
                    onPickICloudFolder: { activeFileImportMode = .iCloudFolder }
                )
                .padding(.horizontal, 16)

                // 3. Full Portable Backup (.improvingbak) + Direct Apple Health Archive Importer
                manualBackupAndImportCard()
            }
            .padding(.bottom, 120)
        }
        .background(BevelColors.canvas)
        .onAppear {
            store.refreshStorageAndCloudStatus()
        }
        .fileImporter(
            isPresented: Binding(
                get: { activeFileImportMode != nil },
                set: { if !$0 { activeFileImportMode = nil } }
            ),
            allowedContentTypes: {
                switch activeFileImportMode {
                case .healthExport: return [.zip, .xml, .json, .plainText, .commaSeparatedText, .data]
                case .backupRestore: return [.data, .json]
                case .iCloudFolder: return [.folder]
                case nil: return [.data]
                }
            }(),
            allowsMultipleSelection: activeFileImportMode == .healthExport
        ) { result in
            let mode = activeFileImportMode
            activeFileImportMode = nil
            switch mode {
            case .healthExport:
                if case .success(let urls) = result {
                    store.importExportFiles(urls: urls)
                }
            case .backupRestore:
                switch result {
                case .success(let urls):
                    if let first = urls.first {
                        pendingBackupRestoreURL = first
                    }
                case .failure(let err):
                    backupStatusToast = (false, err.localizedDescription)
                }
            case .iCloudFolder:
                switch result {
                case .success(let urls):
                    if let folderURL = urls.first {
                        switch store.linkICloudDriveFolder(url: folderURL) {
                        case .success(let msg):
                            backupStatusToast = (true, "✓ \(msg)")
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                        case .failure(let err):
                            backupStatusToast = (false, err.localizedDescription)
                        }
                    }
                case .failure(let err):
                    backupStatusToast = (false, err.localizedDescription)
                }
            case nil:
                break
            }
        }
        .alert(
            "¿Restaurar copia de seguridad?",
            isPresented: Binding(
                get: { pendingBackupRestoreURL != nil },
                set: { if !$0 { pendingBackupRestoreURL = nil } }
            )
        ) {
            Button("Restaurar y reemplazar", role: .destructive) {
                guard let url = pendingBackupRestoreURL else { return }
                pendingBackupRestoreURL = nil
                switch store.restoreFullBackup(from: url) {
                case .success(let msg):
                    backupStatusToast = (true, "✓ \(msg)")
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                case .failure(let err):
                    backupStatusToast = (false, err.localizedDescription)
                }
            }
            Button("Cancelar", role: .cancel) {
                pendingBackupRestoreURL = nil
            }
        } message: {
            Text("Esta acción reemplazará todo tu historial actual, comidas, diario, analíticas, rutinas y chats por los datos de «\(pendingBackupRestoreURL?.lastPathComponent ?? "la copia")».")
        }
    }

    @ViewBuilder
    private func manualBackupAndImportCard() -> some View {
        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "externaldrive.badge.checkmark")
                        .font(.system(size: 16))
                        .foregroundColor(BevelColors.skyBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("COPIA DE SEGURIDAD (.IMPROVINGBAK) E IMPORTACIÓN")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.skyBlue)
                        Text("Exporta o restaura todo tu historial, comidas, diario, analíticas, rutinas, chats y fotos (sin incluir tu API Key).")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                if let recoveryNotice = store.persistenceRecoveryNotice {
                    Text(recoveryNotice)
                        .font(ImprovingFont.caption(11.5))
                        .foregroundColor(BevelColors.amberStart)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.amberSoftBg))
                }

                HStack(spacing: 10) {
                    Button {
                        guard !isExportingBackup else { return }
                        isExportingBackup = true
                        let snap = store.buildPersistedSnapshot()
                        Task {
                            let res: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                                do {
                                    let data = try JSONEncoder().encode(snap)
                                    let url = try AppBackupService.createBackupFile(snapshotData: data)
                                    return .success(url)
                                } catch {
                                    return .failure(error)
                                }
                            }.value
                            await MainActor.run {
                                isExportingBackup = false
                                switch res {
                                case .success(let url):
                                    exportedBackupURL = url
                                    backupStatusToast = (true, "✓ Copia lista para guardar en Archivos o iCloud Drive.")
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                case .failure(let error):
                                    backupStatusToast = (false, "Error al generar la copia: \(error.localizedDescription)")
                                }
                            }
                        }
                    } label: {
                        Label(isExportingBackup ? "Generando…" : "Generar copia", systemImage: "square.and.arrow.up")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Capsule().fill(BevelColors.emeraldEnd))
                    }
                    .disabled(isExportingBackup)

                    Button {
                        activeFileImportMode = .backupRestore
                    } label: {
                        Label("Restaurar copia", systemImage: "square.and.arrow.down")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.bold)
                            .foregroundColor(BevelColors.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Capsule().fill(BevelColors.cardSubtle))
                            .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                    }
                }

                if let shareURL = exportedBackupURL {
                    ShareLink(item: shareURL) {
                        Label("Guardar / Compartir \(shareURL.lastPathComponent)", systemImage: "folder.badge.plus")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Capsule().fill(BevelColors.indigoEnd))
                    }
                }

                Divider().background(BevelColors.divider)

                Button {
                    activeFileImportMode = .healthExport
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "doc.zipper")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(BevelColors.redAlert)
                        Text(store.importStatus.isImporting ? "Importando exportar.zip…" : "Importar historial de Apple Salud (.zip / .xml)")
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(BevelColors.textMuted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 11).fill(BevelColors.cardSubtle))
                }
                .buttonStyle(.plain)

                if let toast = backupStatusToast {
                    Text(toast.text)
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(toast.ok ? BevelColors.greenPrimary : BevelColors.coralHigh)
                }
            }
            .padding(16)
        }
        .padding(.horizontal, 16)
    }
}

// MARK: - Storage Health & 1-Tap Optimizer Card

struct StorageHealthBreakdownCard: View {
    var store: ImprovingStore

    @State private var maintenanceSummaryText: String? = nil

    var body: some View {
        let bd = store.storageBreakdown
        let total = max(bd.totalAppDataBytes, 1)

        let segments: [(label: String, detail: String, bytes: Int64, color: Color)] = [
            ("Biometría diaria", "\(bd.biometricDaysCount) días", bd.biometricDaysBytes, BevelColors.emeraldEnd),
            ("Caché sensores (WHOOP / Watch)", "\(bd.whoopSensorDaysCount)d / \(bd.watchRawDaysCount)d", bd.sensorsCacheBytes, BevelColors.skyBlue),
            ("Fotos de comidas y perfil", "\(bd.mealPhotosCount) fotos", bd.mediaPhotosBytes, BevelColors.amberStart),
            ("Registros, diario y analíticas", "\(bd.mealsDaysCount)d comidas · \(bd.journalDaysCount)d diario", bd.logsAndLibraryBytes, BevelColors.indigoEnd),
            ("Coach IA y cachés", "\(bd.coachThreadsCount) chats", bd.aiAndChatsBytes, Color(hex: 0xA855F7)),
            ("Copias locales (.bak)", "Recuperación automática", bd.backupFilesBytes, BevelColors.textMuted)
        ]

        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "internaldrive.fill")
                        .font(.system(size: 16))
                        .foregroundColor(BevelColors.emeraldEnd)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SALUD DE DATOS Y ALMACENAMIENTO")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.emeraldEnd)
                        Text("Desglose real en este iPhone · limpieza segura sin borrar datos biométricos")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                    Spacer()
                    Text(SQLiteStorageBreakdown.formatBytes(bd.totalAppDataBytes))
                        .font(ImprovingFont.cardTitle(14))
                        .monospacedDigit()
                        .foregroundColor(BevelColors.textPrimary)
                }

                // Proportional Visual Storage Bar
                GeometryReader { geo in
                    let barW = max(geo.size.width, 1)
                    let segTotal = max(segments.reduce(Int64(0)) { $0 + $1.bytes }, total)
                    HStack(spacing: 2) {
                        ForEach(segments.indices, id: \.self) { idx in
                            let item = segments[idx]
                            if item.bytes > 0 {
                                let frac = CGFloat(item.bytes) / CGFloat(segTotal)
                                RoundedRectangle(cornerRadius: 3, style: .continuous)
                                    .fill(item.color)
                                    .frame(width: max(4, barW * frac))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 10)
                .padding(3)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(BevelColors.cardSubtle))

                // Breakdown Rows
                VStack(spacing: 7) {
                    ForEach(segments.indices, id: \.self) { idx in
                        let seg = segments[idx]
                        HStack(spacing: 8) {
                            Circle()
                                .fill(seg.color)
                                .frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(seg.label)
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.textPrimary)
                                Text(seg.detail)
                                    .font(ImprovingFont.caption(10.5))
                                    .foregroundColor(BevelColors.textMuted)
                            }
                            Spacer()
                            Text(SQLiteStorageBreakdown.formatBytes(seg.bytes))
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.semibold)
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textSecondary)
                        }
                    }
                }
                .padding(11)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(BevelColors.cardSubtle))

                if bd.orphanMealPhotosCount > 0 {
                    HStack(spacing: 6) {
                        Image(systemName: "photo.badge.exclamationmark")
                            .font(.system(size: 12))
                            .foregroundColor(BevelColors.amberStart)
                        Text("\(bd.orphanMealPhotosCount) fotos huérfanas detectadas (\(SQLiteStorageBreakdown.formatBytes(bd.orphanMealPhotosBytes))) listas para limpiar.")
                            .font(ImprovingFont.caption(11))
                            .foregroundColor(BevelColors.amberStart)
                    }
                }

                // 1-Tap Safe Optimize & Compact Button
                Button {
                    guard !store.isRunningStorageMaintenance else { return }
                    AppHaptics.lightImpact()
                    Task {
                        let report = await store.runStorageMaintenanceAndOptimization()
                        let freedStr = SQLiteStorageBreakdown.formatBytes(report.freedBytes)
                        var parts: [String] = []
                        if report.freedBytes > 0 { parts.append("liberados \(freedStr)") }
                        if report.prunedAiCachesCount > 0 { parts.append("\(report.prunedAiCachesCount) cachés IA") }
                        if report.prunedWatchRawDaysCount + report.prunedWhoopCacheDaysCount > 0 {
                            parts.append("\(report.prunedWatchRawDaysCount + report.prunedWhoopCacheDaysCount)d caché sensores")
                        }
                        if report.removedOrphanPhotosCount > 0 { parts.append("\(report.removedOrphanPhotosCount) fotos huérfanas") }
                        if report.vacuumSucceeded { parts.append("SQLite compactada (VACUUM)") }
                        maintenanceSummaryText = "✓ " + (parts.isEmpty ? "Base de datos ya optimizada." : parts.joined(separator: " · "))
                        AppHaptics.success()
                    }
                } label: {
                    HStack(spacing: 7) {
                        if store.isRunningStorageMaintenance {
                            ProgressView()
                                .scaleEffect(0.8)
                                .tint(.white)
                        } else {
                            Image(systemName: "wand.and.stars")
                        }
                        Text(store.isRunningStorageMaintenance ? "Optimizando base de datos…" : "Limpiar cachés y optimizar SQLite")
                    }
                    .font(ImprovingFont.caption(12.5))
                    .fontWeight(.bold)
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Capsule().fill(BevelColors.emeraldEnd))
                }
                .disabled(store.isRunningStorageMaintenance)

                Text("Poda cachés de IA > 45 d, capas crudas de Watch > 120 d, borra fotos huérfanas y ejecuta SQLite VACUUM. Nunca borra tus resúmenes diarios, entrenos, comidas ni diario.")
                    .font(ImprovingFont.caption(10.5))
                    .foregroundColor(BevelColors.textMuted)
                    .fixedSize(horizontal: false, vertical: true)

                if let msg = maintenanceSummaryText {
                    Text(msg)
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(BevelColors.greenPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.greenSoftBg))
                }
            }
            .padding(16)
        }
    }
}

// MARK: - SQLite WAL & AES-256-GCM Encrypted iCloud Sync Card

struct SQLiteAndICloudSyncCard: View {
    var store: ImprovingStore
    let onPickICloudFolder: () -> Void

    @State private var cloudActionToast: (ok: Bool, text: String)? = nil

    var body: some View {
        let stats = store.sqliteStats
        let cloud = store.cloudSyncStatus

        BevelCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "cylinder.split.1x2.fill")
                        .font(.system(size: 16))
                        .foregroundColor(BevelColors.skyBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SQLITE WAL Y COPIA CIFRADA EN ICLOUD")
                            .font(ImprovingFont.microLabel(11))
                            .foregroundColor(BevelColors.skyBlue)
                        Text("Almacenamiento incremental por día en SQLite3 WAL + bóveda cifrada AES-256-GCM en iCloud (clave en tu Llavero de iCloud).")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(BevelColors.textSecondary)
                    }
                }

                // Native SQLite3 WAL Telemetry Strip
                HStack(spacing: 8) {
                    sqliteStatChip(
                        title: "MOTOR",
                        value: stats.isWALModeActive ? "SQLite WAL" : "SQLite3",
                        accent: BevelColors.emeraldEnd
                    )
                    sqliteStatChip(
                        title: "DÍAS",
                        value: "\(stats.biometricDaysCount)",
                        accent: BevelColors.skyBlue
                    )
                    sqliteStatChip(
                        title: "WHOOP",
                        value: "\(stats.whoopCachedDaysCount)d",
                        accent: BevelColors.indigoEnd
                    )
                    sqliteStatChip(
                        title: "SQLITE",
                        value: stats.formattedSize,
                        accent: BevelColors.textPrimary
                    )
                }

                // Encrypted iCloud Sync Status Row
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: cloud.mode.isConfigured ? "icloud.and.arrow.up.fill" : "icloud.slash")
                            .font(.system(size: 13))
                            .foregroundColor(cloud.mode.isConfigured ? BevelColors.skyBlue : BevelColors.textMuted)
                        Text(cloud.mode.badgeText)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.textPrimary)
                        Spacer()
                        if cloud.isSyncing {
                            ProgressView()
                                .scaleEffect(0.75)
                        } else if let syncedAt = cloud.lastSyncedAt {
                            Text(AppFormatters.shortDateTimeEs.string(from: syncedAt))
                                .font(ImprovingFont.caption(10.5))
                                .monospacedDigit()
                                .foregroundColor(BevelColors.textMuted)
                        }
                    }

                    Text(cloud.statusMessage)
                        .font(ImprovingFont.caption(11))
                        .foregroundColor(BevelColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))

                if cloud.mode.isConfigured {
                    HStack(spacing: 10) {
                        Button {
                            cloudActionToast = nil
                            store.syncEncryptedCloudBackupNow(force: true)
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            Label("Sincronizar ahora", systemImage: "arrow.triangle.2.circlepath.icloud")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(BevelColors.skyBlue))
                        }
                        .disabled(cloud.isSyncing)

                        Button {
                            cloudActionToast = nil
                            store.restoreAndMergeFromEncryptedCloudNow { res in
                                switch res {
                                case .success(let msg):
                                    cloudActionToast = (true, "✓ \(msg)")
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                case .failure(let err):
                                    cloudActionToast = (false, err.localizedDescription)
                                }
                            }
                        } label: {
                            Label("Restaurar / Fusionar", systemImage: "icloud.and.arrow.down")
                                .font(ImprovingFont.caption(12))
                                .fontWeight(.bold)
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(BevelColors.cardSubtle))
                                .overlay(Capsule().strokeBorder(BevelColors.cardBorder, lineWidth: 0.8))
                        }
                        .disabled(cloud.isSyncing)
                    }

                    if case .linkedICloudDriveFolder = cloud.mode {
                        HStack(spacing: 12) {
                            Button {
                                onPickICloudFolder()
                            } label: {
                                Text("Cambiar carpeta iCloud Drive")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                                    .foregroundColor(BevelColors.skyBlue)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                store.unlinkICloudDriveFolder()
                                cloudActionToast = nil
                            } label: {
                                Text("Desvincular")
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.semibold)
                            }
                        }
                    }
                } else {
                    Button {
                        onPickICloudFolder()
                    } label: {
                        Label("Vincular carpeta de iCloud Drive", systemImage: "folder.badge.gearshape")
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 11)
                            .background(Capsule().fill(BevelColors.skyBlue))
                    }
                }

                if let toast = cloudActionToast {
                    Text(toast.text)
                        .font(ImprovingFont.caption(11.5))
                        .fontWeight(.semibold)
                        .foregroundColor(toast.ok ? BevelColors.greenPrimary : BevelColors.coralHigh)
                }
            }
            .padding(16)
        }
    }

    @ViewBuilder
    private func sqliteStatChip(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(ImprovingFont.microLabel(9))
                .foregroundColor(BevelColors.textMuted)
            Text(value)
                .font(ImprovingFont.caption(11.5))
                .fontWeight(.bold)
                .monospacedDigit()
                .foregroundColor(accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9).fill(BevelColors.cardSubtle))
    }
}
