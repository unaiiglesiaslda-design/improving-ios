import SwiftUI
import UIKit
import PhotosUI
import ImageIO

// MARK: - Meal Photo Storage Helper (Downscaled JPEG in Application Support)

enum MealPhotoStorage {
    private static let imageCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 48
        c.totalCostLimit = 32 * 1024 * 1024
        return c
    }()

    private static let thumbCache: NSCache<NSString, UIImage> = {
        let c = NSCache<NSString, UIImage>()
        c.countLimit = 120
        c.totalCostLimit = 12 * 1024 * 1024
        return c
    }()

    static func clearCache() {
        imageCache.removeAllObjects()
        thumbCache.removeAllObjects()
    }

    static func cachedThumbnail(filename: String?, maxPixelSize: Int) -> UIImage? {
        guard let filename, !filename.isEmpty else { return nil }
        let thumbKey = "\(filename)#\(maxPixelSize)" as NSString
        if let hit = thumbCache.object(forKey: thumbKey) {
            return hit
        }
        return imageCache.object(forKey: filename as NSString)
    }

    static func loadThumbnailAsync(filename: String?, maxPixelSize: Int) async -> UIImage? {
        guard let rawName = filename,
              let safeName = AppSecurityGuard.sanitizedSafeFilename(rawName) else { return nil }
        let thumbKey = "\(safeName)#\(maxPixelSize)" as NSString
        if let hit = thumbCache.object(forKey: thumbKey) {
            return hit
        }
        let url = folderURL.appendingPathComponent(safeName)
        let targetPixelSide = max(48, maxPixelSize)
        let img: UIImage? = await Task.detached(priority: .utility) {
            // Downsample directly from JPEG/HEIC on disk via ImageIO without decoding full-resolution RGBA bitmaps into RAM!
            let sourceOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
            if let source = CGImageSourceCreateWithURL(url as CFURL, sourceOpts as CFDictionary) {
                let thumbOpts: [CFString: Any] = [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceShouldCacheImmediately: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: targetPixelSide
                ]
                if let cgThumb = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOpts as CFDictionary) {
                    return UIImage(cgImage: cgThumb)
                }
            }
            // Fallback for non-standard encodings
            guard let data = try? Data(contentsOf: url), let raw = UIImage(data: data) else { return nil }
            let sz = raw.size
            guard sz.width > 0, sz.height > 0 else { return raw }
            let scale = min(1.0, CGFloat(targetPixelSide) / max(sz.width, sz.height))
            let thumbSize = CGSize(width: max(1, floor(sz.width * scale)), height: max(1, floor(sz.height * scale)))
            return raw.preparingThumbnail(of: thumbSize) ?? raw
        }.value
        if let img {
            let approxCost = Int(img.size.width * img.size.height * img.scale * img.scale * 4)
            thumbCache.setObject(img, forKey: thumbKey, cost: max(1024, approxCost))
        }
        return img
    }

    private static var folderURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = base.appendingPathComponent("MealPhotos", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func prepareJpegData(from image: UIImage, maxDimension: CGFloat = 1024, quality: CGFloat = 0.78) -> Data? {
        let sz = image.size
        guard sz.width > 1, sz.height > 1 else { return image.jpegData(compressionQuality: quality) }
        let maxSide = max(sz.width, sz.height)
        let targetImage: UIImage
        if maxSide > maxDimension {
            let ratio = maxDimension / maxSide
            let newSize = CGSize(width: floor(sz.width * ratio), height: floor(sz.height * ratio))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
            targetImage = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: newSize))
            }
        } else {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            format.opaque = true
            let renderer = UIGraphicsImageRenderer(size: sz, format: format)
            targetImage = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: sz))
            }
        }
        return targetImage.jpegData(compressionQuality: quality)
    }

    static func savePhotoData(_ data: Data, existingFilename: String? = nil) -> String? {
        let name: String = {
            if let existingFilename, let safe = AppSecurityGuard.sanitizedSafeFilename(existingFilename) {
                return safe
            }
            return "meal_\(UUID().uuidString).jpg"
        }()
        let url = folderURL.appendingPathComponent(name)
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            if let img = UIImage(data: data) {
                imageCache.setObject(img, forKey: name as NSString, cost: data.count)
            } else {
                imageCache.removeObject(forKey: name as NSString)
            }
            return name
        } catch {
            return nil
        }
    }

    static func loadPhotoData(filename: String?) -> Data? {
        guard let rawName = filename,
              let safeName = AppSecurityGuard.sanitizedSafeFilename(rawName) else { return nil }
        let url = folderURL.appendingPathComponent(safeName)
        return try? Data(contentsOf: url)
    }

    static func loadImage(filename: String?) -> UIImage? {
        guard let rawName = filename,
              let safeName = AppSecurityGuard.sanitizedSafeFilename(rawName) else { return nil }
        let key = safeName as NSString
        if let cached = imageCache.object(forKey: key) {
            return cached
        }
        let url = folderURL.appendingPathComponent(safeName)
        guard let data = try? Data(contentsOf: url), let img = UIImage(data: data) else { return nil }
        imageCache.setObject(img, forKey: key, cost: data.count)
        return img
    }

    static func deletePhoto(filename: String?) {
        guard let rawName = filename,
              let safeName = AppSecurityGuard.sanitizedSafeFilename(rawName) else { return }
        imageCache.removeObject(forKey: safeName as NSString)
        thumbCache.removeAllObjects()
        let url = folderURL.appendingPathComponent(safeName)
        try? FileManager.default.removeItem(at: url)
    }

    static func storageUsage(
        referencedFilenames: Set<String>,
        minOrphanAgeSeconds: TimeInterval = 3600
    ) -> (totalBytes: Int64, fileCount: Int, orphanCount: Int, orphanBytes: Int64) {
        let fm = FileManager.default
        let dir = folderURL
        guard let files = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0, 0, 0)
        }
        let now = Date()
        var totalBytes: Int64 = 0
        var count = 0
        var orphanCount = 0
        var orphanBytes: Int64 = 0
        for file in files {
            let ext = file.pathExtension.lowercased()
            guard ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "heic" else { continue }
            let vals = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = Int64(vals?.fileSize ?? 0)
            totalBytes += sz
            count += 1
            if !referencedFilenames.contains(file.lastPathComponent) {
                let mtime = vals?.contentModificationDate ?? .distantPast
                if now.timeIntervalSince(mtime) >= minOrphanAgeSeconds {
                    orphanCount += 1
                    orphanBytes += sz
                }
            }
        }
        return (totalBytes, count, orphanCount, orphanBytes)
    }

    @discardableResult
    static func pruneOrphanPhotos(
        referencedFilenames: Set<String>,
        minOrphanAgeSeconds: TimeInterval = 3600
    ) -> (removedCount: Int, freedBytes: Int64) {
        let fm = FileManager.default
        let dir = folderURL
        guard let files = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return (0, 0)
        }
        let now = Date()
        var removedCount = 0
        var freedBytes: Int64 = 0
        for file in files {
            let ext = file.pathExtension.lowercased()
            guard ext == "jpg" || ext == "jpeg" || ext == "png" || ext == "heic" else { continue }
            guard !referencedFilenames.contains(file.lastPathComponent) else { continue }
            let vals = try? file.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let mtime = vals?.contentModificationDate ?? .distantPast
            guard now.timeIntervalSince(mtime) >= minOrphanAgeSeconds else { continue }
            let sz = Int64(vals?.fileSize ?? 0)
            if (try? fm.removeItem(at: file)) != nil {
                imageCache.removeObject(forKey: file.lastPathComponent as NSString)
                removedCount += 1
                freedBytes += sz
            }
        }
        return (removedCount, freedBytes)
    }
}

/// Zero-jank async downsampled photo renderer: hits `NSCache` synchronously with 0 flicker,
/// and decodes/downsamples cache misses off `@MainActor` via `preparingThumbnail(of:)`.
struct AsyncCachedMealPhotoView<Fallback: View>: View {
    let filename: String?
    let maxPixelSize: Int
    @ViewBuilder let fallback: () -> Fallback

    @State private var loadedImage: UIImage? = nil

    var body: some View {
        let cached = MealPhotoStorage.cachedThumbnail(filename: filename, maxPixelSize: maxPixelSize)
        Group {
            if let img = cached ?? loadedImage {
                Image(uiImage: img)
                    .resizable()
                    .scaledToFill()
            } else {
                fallback()
            }
        }
        .task(id: filename) {
            guard let name = filename, !name.isEmpty else {
                loadedImage = nil
                return
            }
            if let hit = MealPhotoStorage.cachedThumbnail(filename: name, maxPixelSize: maxPixelSize) {
                loadedImage = hit
                return
            }
            loadedImage = await MealPhotoStorage.loadThumbnailAsync(filename: name, maxPixelSize: maxPixelSize)
        }
    }
}

// MARK: - Main Nutrition Screen (Exact Match to Screenshots 2–7 + Multimodal Gemini AI Scanner!)

private enum NutritionActiveSheet: Identifiable {
    case share
    case info
    case goals
    case myFoods
    case recipeBuilder
    case fullTimeline
    case mealComposer(existing: NutritionMealItem?, mode: NutritionComposerInitialMode)
    case factorInfo(FoodQualityFactorKind)

    var id: String {
        switch self {
        case .share: return "share"
        case .info: return "info"
        case .goals: return "goals"
        case .myFoods: return "myFoods"
        case .recipeBuilder: return "recipeBuilder"
        case .fullTimeline: return "fullTimeline"
        case .mealComposer(let m, let mode): return "composer_\(m?.id ?? "new")_\(mode)"
        case .factorInfo(let f): return "factor_\(f.id)"
        }
    }
}

struct NutricionScreen: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    let onBack: () -> Void
    let onOpenNutrient: (String) -> Void
    var onOpenTrends: ((NutritionTrendTab) -> Void)? = nil

    @State private var activeSheet: NutritionActiveSheet? = nil
    @State private var macroDetailsInPercent: Bool = false
    @State private var factorsExpanded: Bool = false

    private func formatThousands(_ value: Int) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.locale = Locale(identifier: "es_ES")
        return nf.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private func scoreSemanticColor(_ score: Int?) -> Color {
        guard let s = score else { return AiRedesignPalette.textMuted }
        if s >= 75 { return DetailSemanticColors.recoveryGreen }
        if s >= 50 { return DetailSemanticColors.strainWarm }
        return DetailSemanticColors.hrCoral
    }

    var body: some View {
        let _ = colorScheme
        let goals = store.effectiveNutritionGoals
        let todayTotals = store.nutritionDayTotals(for: store.selectedDateIso)
        let netInfo = store.netEnergyKcal(for: store.selectedDateIso)
        let scoreOpt = todayTotals.score
        let scoreStatus = store.nutritionScoreStatus(for: scoreOpt)
        let scoreColor = scoreSemanticColor(scoreOpt)
        let meals = store.mealsToday
        let libCounts = store.savedFoodsCounts
        let dailyFactors = store.dailyFoodQualityFactors(for: store.selectedDateIso)

        let remainingKcal = goals.kcal - todayTotals.kcal
        let remainingFat = goals.fatG - Int(todayTotals.fatG.rounded())
        let remainingCarbs = goals.carbsG - Int(todayTotals.carbsG.rounded())
        let remainingProt = goals.proteinG - Int(todayTotals.proteinG.rounded())

        let fatKcal = todayTotals.fatG * 9.0
        let carbsKcal = todayTotals.carbsG * 4.0
        let protKcal = todayTotals.proteinG * 4.0
        let totalMacroKcal = max(fatKcal + carbsKcal + protKcal, 0.001)
        let hasAnyMacro = (fatKcal + carbsKcal + protKcal) > 0.5
        let fatPct = hasAnyMacro ? Int((fatKcal / totalMacroKcal * 100.0).rounded()) : 0
        let carbsPct = hasAnyMacro ? Int((carbsKcal / totalMacroKcal * 100.0).rounded()) : 0
        let protPct = hasAnyMacro ? max(0, 100 - fatPct - carbsPct) : 0

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                // 1. Top Navigation Bar (<  |  Nutrición + Date  |  [ Share Info ... ])
                nutritionTopBar

                // 2. Hero Score Dial + Consumidas / Objetivo diario Card
                nutritionHeroCard(
                    score: scoreOpt,
                    statusLabel: scoreStatus.label,
                    scoreColor: scoreColor,
                    consumedKcal: todayTotals.kcal,
                    goalKcal: goals.kcal
                )

                // 3. Mis alimentos Card
                Button {
                    AppHaptics.selection()
                    activeSheet = .myFoods
                } label: {
                    AiSurfaceCard(cornerRadius: 20) {
                        HStack(spacing: 12) {
                            Image(systemName: "fork.knife")
                                .font(.system(size: 14, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .frame(width: 36, height: 36)
                                .background(Circle().fill(AiRedesignPalette.bluePillBg))

                            VStack(alignment: .leading, spacing: 2) {
                                Text("Mis alimentos")
                                    .font(.system(size: 15, weight: .bold, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Text("\(libCounts.favorites) favoritos · \(libCounts.recipes) recetas · \(libCounts.meals) comidas")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(AiRedesignPalette.textSecondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textMuted)
                        }
                        .padding(14)
                    }
                }
                .buttonStyle(.plain)

                // 4. Objetivos Card (Calorías Bar + 3 Nested Macro Ring Tiles)
                nutritionGoalsCard(
                    consumedKcal: todayTotals.kcal,
                    goalKcal: goals.kcal,
                    remainingKcal: remainingKcal,
                    remainingFat: remainingFat,
                    remainingCarbs: remainingCarbs,
                    remainingProt: remainingProt,
                    todayTotals: todayTotals,
                    goals: goals
                )

                // 5. Dynamic Carb Cycling Card
                DynamicCarbCyclingCard(store: store)

                // 6. Detalles de nutrición Card ([g | %] + 3 Macro Tiles)
                nutritionDetailsCard(
                    todayTotals: todayTotals,
                    goals: goals,
                    fatPct: fatPct,
                    carbsPct: carbsPct,
                    protPct: protPct
                )

                // 7. Energía neta Card
                netEnergyHeroCard(netInfo: netInfo)

                // 8. Calidad de los alimentos Unified Card
                foodQualityUnifiedCard(dailyFactors: dailyFactors)

                // 9. Cronología nutricional Unified Card
                nutritionTimelineCard(meals: meals)

                // 10. Ventana y Ayuno + Micronutrientes
                FastingAndMicronutrientsSection(store: store)

                // 11. Tendencias Section (1 Full-Width + 2-Col Split)
                nutritionTrendsSection(
                    scoreOpt: scoreOpt,
                    totalMacroG: Int((todayTotals.fatG + todayTotals.carbsG + todayTotals.proteinG).rounded()),
                    netKcal: netInfo.net
                )
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 150)
        }
        .background(AiRedesignPalette.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .onAppear {
            if let pending = store.pendingNutritionLaunchMode {
                store.pendingNutritionLaunchMode = nil
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    activeSheet = .mealComposer(existing: nil, mode: pending)
                }
            }
        }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .share:
                ShareSummaryCardSheet(store: store, kind: .nutrition, onClose: { activeSheet = nil })
            case .info:
                NutritionInfoSheet(onClose: { activeSheet = nil })
            case .goals:
                NutritionGoalsSheet(store: store, onClose: { activeSheet = nil })
            case .myFoods:
                MisAlimentosSheet(store: store, onClose: { activeSheet = nil })
            case .recipeBuilder:
                MultiIngredientRecipeBuilderSheet(store: store, onClose: { activeSheet = nil })
            case .fullTimeline:
                FullNutritionTimelineSheet(
                    store: store,
                    onEditMeal: { m in
                        activeSheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                            activeSheet = .mealComposer(existing: m, mode: .standard)
                        }
                    },
                    onAddMeal: {
                        activeSheet = nil
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
                            activeSheet = .mealComposer(existing: nil, mode: .standard)
                        }
                    },
                    onClose: { activeSheet = nil }
                )
            case .mealComposer(let existing, let mode):
                MealComposerSheet(
                    store: store,
                    existingMeal: existing,
                    initialMode: mode,
                    onClose: { activeSheet = nil }
                )
            case .factorInfo(let factor):
                FactorBreakdownSheet(
                    store: store,
                    factor: factor,
                    dailyValue: dailyFactors.value(for: factor),
                    onClose: { activeSheet = nil }
                )
            }
        }
    }

    // MARK: - Modular Subviews for NutricionScreen

    private var nutritionTopBar: some View {
        ZStack {
            VStack(spacing: 1) {
                Text("Nutrición")
                    .font(.system(size: 17, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)

                CalendarAnchorButton(store: store, preferredTab: .nutrition) {
                    HStack(spacing: 4) {
                        Text(store.fullDateLabel)
                            .font(ImprovingFont.caption(12))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
            }

            HStack {
                AiCircleIconButton(
                    systemName: "chevron.left",
                    size: 38,
                    iconSize: 14,
                    foreground: AiRedesignPalette.textPrimary,
                    action: onBack
                )
                Spacer()
                HStack(spacing: 13) {
                    Button {
                        AppHaptics.selection()
                        activeSheet = .share
                    } label: {
                        Image(systemName: "square.and.arrow.up")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    .buttonStyle(.plain)

                    Button {
                        AppHaptics.selection()
                        activeSheet = .info
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    .buttonStyle(.plain)

                    Menu {
                        Button {
                            activeSheet = .mealComposer(existing: nil, mode: .standard)
                        } label: {
                            Label(store.isAIEnabled ? "Registrar comida con IA (foto/texto)" : "Registrar comida", systemImage: store.isAIEnabled ? "camera.viewfinder" : "fork.knife")
                        }
                        Button {
                            activeSheet = .mealComposer(existing: nil, mode: .barcode)
                        } label: {
                            Label("Escanear código de barras (OpenFoodFacts)", systemImage: "barcode.viewfinder")
                        }
                        Button { activeSheet = .goals } label: {
                            Label("Editar objetivos diarios", systemImage: "target")
                        }
                        Divider()
                        Button { onOpenNutrient("Hidratación") } label: {
                            Label("Hidratación (\(Int(store.totalHydrationTodayMl.rounded())) ml)", systemImage: "drop.fill")
                        }
                        Button { onOpenNutrient("Cafeína") } label: {
                            Label("Cafeína (\(Int(store.totalCaffeineTodayMg.rounded())) mg)", systemImage: "cup.and.saucer.fill")
                        }
                        Button { onOpenNutrient("Alcohol") } label: {
                            Label("Alcohol", systemImage: "wineglass.fill")
                        }
                        Button { onOpenNutrient("Calcio") } label: {
                            Label("Calcio (\(Int(store.totalCalciumTodayMg.rounded())) mg)", systemImage: "capsule.fill")
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                }
                .padding(.horizontal, 13)
                .frame(height: 38)
                .background(
                    Capsule()
                        .fill(AiRedesignPalette.card)
                        .shadow(color: AiRedesignPalette.cardShadow, radius: 5, y: 2)
                )
                .overlay(Capsule().strokeBorder(AiRedesignPalette.cardBorder, lineWidth: 0.9))
            }
        }
        .padding(.top, 6)
    }

    private func nutritionHeroCard(
        score: Int?,
        statusLabel: String,
        scoreColor: Color,
        consumedKcal: Int,
        goalKcal: Int
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            HStack(spacing: 16) {
                segmentedScoreDial(score: score, statusLabel: statusLabel, accent: scoreColor)
                    .frame(width: 122, height: 122)

                VStack(spacing: 9) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Consumidas")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Text("\(formatThousands(consumedKcal)) kcal")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.textPrimary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Objetivo diario")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Text("\(formatThousands(goalKcal)) kcal")
                            .font(.system(size: 17, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 10)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                }
            }
            .padding(16)
        }
    }

    private func segmentedScoreDial(score: Int?, statusLabel: String, accent: Color) -> some View {
        let clampedFrac: Double = score.map { min(max(Double($0) / 100.0, 0.0), 1.0) } ?? 0.0
        let tickCount = 40
        let litCount = score != nil ? max(1, Int((clampedFrac * Double(tickCount)).rounded())) : 0
        let inactiveCol = AiRedesignPalette.isDark ? Color.white.opacity(0.11) : Color.black.opacity(0.10)

        return ZStack {
            Canvas { ctx, sz in
                let center = CGPoint(x: sz.width * 0.5, y: sz.height * 0.5)
                let outerR = min(sz.width, sz.height) * 0.48
                let innerR = outerR - 11.5
                let startDeg = 135.0
                let sweepDeg = 270.0

                for i in 0..<tickCount {
                    let frac = Double(i) / Double(max(tickCount - 1, 1))
                    let deg = startDeg + sweepDeg * frac
                    let rad = deg * .pi / 180.0
                    let c = CGFloat(cos(rad))
                    let s = CGFloat(sin(rad))
                    let p1 = CGPoint(x: center.x + innerR * c, y: center.y + innerR * s)
                    let p2 = CGPoint(x: center.x + outerR * c, y: center.y + outerR * s)

                    var tick = Path()
                    tick.move(to: p1)
                    tick.addLine(to: p2)

                    let isLit = i < litCount
                    ctx.stroke(
                        tick,
                        with: .color(isLit ? accent : inactiveCol),
                        style: StrokeStyle(lineWidth: 2.6, lineCap: .round)
                    )
                }

                if litCount > 0 {
                    let endFrac = Double(litCount - 1) / Double(max(tickCount - 1, 1))
                    let endRad = (startDeg + sweepDeg * endFrac) * .pi / 180.0
                    let midR = (innerR + outerR) * 0.5
                    let dotPt = CGPoint(x: center.x + midR * CGFloat(cos(endRad)), y: center.y + midR * CGFloat(sin(endRad)))
                    let r = CGRect(x: dotPt.x - 4.2, y: dotPt.y - 4.2, width: 8.4, height: 8.4)
                    ctx.fill(Path(ellipseIn: r), with: .color(AiRedesignPalette.primaryAccent))
                    ctx.stroke(Path(ellipseIn: r), with: .color(AiRedesignPalette.card), lineWidth: 1.5)
                }
            }

            VStack(spacing: 1) {
                Text(score.map { "\($0)" } ?? "--")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundColor(score != nil ? AiRedesignPalette.textPrimary : AiRedesignPalette.textMuted)
                Text(statusLabel)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .foregroundColor(accent)
                    .lineLimit(1)
            }
        }
    }

    private func nutritionGoalsCard(
        consumedKcal: Int,
        goalKcal: Int,
        remainingKcal: Int,
        remainingFat: Int,
        remainingCarbs: Int,
        remainingProt: Int,
        todayTotals: (kcal: Int, fatG: Double, carbsG: Double, proteinG: Double, score: Int?, mealCount: Int),
        goals: (kcal: Int, fatG: Int, carbsG: Int, proteinG: Int)
    ) -> some View {
        let kcalFrac = min(max(Double(consumedKcal) / Double(max(goalKcal, 1)), 0.0), 1.0)
        let kcalBarColor: Color = remainingKcal < 0 ? DetailSemanticColors.hrCoral : AiRedesignPalette.primaryAccent

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text("Objetivos")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        activeSheet = .goals
                    } label: {
                        HStack(spacing: 4) {
                            Text("Ajustar")
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10.5, weight: .semibold))
                        }
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                    }
                    .buttonStyle(.plain)
                }

                // Calorías Nested Tile
                Button {
                    AppHaptics.selection()
                    activeSheet = .goals
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Calorías")
                                .font(.system(size: 14, weight: .semibold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Spacer()
                            Text(remainingKcal >= 0
                                 ? "Faltan \(formatThousands(remainingKcal)) / \(formatThousands(goalKcal)) kcal"
                                 : "Superado +\(formatThousands(abs(remainingKcal))) / \(formatThousands(goalKcal)) kcal")
                                .font(ImprovingFont.caption(11.5))
                                .monospacedDigit()
                                .foregroundColor(remainingKcal < 0 ? DetailSemanticColors.hrCoral : AiRedesignPalette.textSecondary)
                        }

                        GeometryReader { geo in
                            let w = max(geo.size.width, 1)
                            ZStack(alignment: .leading) {
                                Capsule().fill(AiRedesignPalette.trackFill).frame(height: 6.5)
                                if consumedKcal > 0 {
                                    Capsule()
                                        .fill(kcalBarColor)
                                        .frame(width: max(8, w * CGFloat(kcalFrac)), height: 6.5)
                                }
                            }
                        }
                        .frame(height: 6.5)
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
                    .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                }
                .buttonStyle(.plain)

                // 3 Bottom Macro Ring Tiles
                HStack(spacing: 8) {
                    goalMacroRingTile(
                        title: "Grasas",
                        remainingG: remainingFat,
                        progress: todayTotals.fatG / Double(max(goals.fatG, 1)),
                        color: DetailSemanticColors.sleepBlue
                    ) { onOpenNutrient("Grasas") }

                    goalMacroRingTile(
                        title: "Carbos",
                        remainingG: remainingCarbs,
                        progress: todayTotals.carbsG / Double(max(goals.carbsG, 1)),
                        color: DetailSemanticColors.strainWarm
                    ) { onOpenNutrient("Carbohidratos") }

                    goalMacroRingTile(
                        title: "Proteína",
                        remainingG: remainingProt,
                        progress: todayTotals.proteinG / Double(max(goals.proteinG, 1)),
                        color: DetailSemanticColors.hrCoral
                    ) { onOpenNutrient("Proteína") }
                }
            }
            .padding(15)
        }
    }

    private func goalMacroRingTile(
        title: String,
        remainingG: Int,
        progress: Double,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        let clamped = min(max(progress, 0.0), 1.0)
        return Button {
            AppHaptics.selection()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 4) {
                    Text(title)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    ZStack {
                        Circle()
                            .stroke(AiRedesignPalette.trackFill, lineWidth: 2.8)
                            .frame(width: 18, height: 18)
                        if clamped > 0.01 {
                            Circle()
                                .trim(from: 0, to: CGFloat(clamped))
                                .stroke(color, style: StrokeStyle(lineWidth: 2.8, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .frame(width: 18, height: 18)
                        }
                    }
                }

                Text(remainingG >= 0 ? "Faltan \(remainingG) g" : "+\(abs(remainingG)) g")
                    .font(ImprovingFont.caption(11.5))
                    .monospacedDigit()
                    .foregroundColor(remainingG < 0 ? DetailSemanticColors.hrCoral : AiRedesignPalette.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    private func nutritionDetailsCard(
        todayTotals: (kcal: Int, fatG: Double, carbsG: Double, proteinG: Double, score: Int?, mealCount: Int),
        goals: (kcal: Int, fatG: Int, carbsG: Int, proteinG: Int),
        fatPct: Int,
        carbsPct: Int,
        protPct: Int
    ) -> some View {
        AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Detalles de nutrición")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    HStack(spacing: 2) {
                        Button {
                            AppHaptics.selection()
                            macroDetailsInPercent = false
                        } label: {
                            Text("g")
                                .font(.system(size: 12, weight: !macroDetailsInPercent ? .bold : .medium, design: .rounded))
                                .foregroundColor(!macroDetailsInPercent ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                .frame(width: 28, height: 24)
                                .background(Capsule().fill(!macroDetailsInPercent ? AiRedesignPalette.card : .clear))
                                .overlay(Capsule().strokeBorder(!macroDetailsInPercent ? AiRedesignPalette.cardBorder : .clear, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            macroDetailsInPercent = true
                        } label: {
                            Text("%")
                                .font(.system(size: 12, weight: macroDetailsInPercent ? .bold : .medium, design: .rounded))
                                .foregroundColor(macroDetailsInPercent ? AiRedesignPalette.textPrimary : AiRedesignPalette.textSecondary)
                                .frame(width: 28, height: 24)
                                .background(Capsule().fill(macroDetailsInPercent ? AiRedesignPalette.card : .clear))
                                .overlay(Capsule().strokeBorder(macroDetailsInPercent ? AiRedesignPalette.cardBorder : .clear, lineWidth: 0.7))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(3)
                    .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                }

                HStack(spacing: 8) {
                    macroDetailTile(
                        label: "Grasas",
                        valueText: macroDetailsInPercent ? "\(fatPct)%" : String(format: "%.1f g", locale: Locale(identifier: "es_ES"), todayTotals.fatG),
                        fraction: macroDetailsInPercent ? Double(fatPct) / 100.0 : todayTotals.fatG / Double(max(goals.fatG, 1)),
                        color: DetailSemanticColors.sleepBlue
                    ) { onOpenNutrient("Grasas") }

                    macroDetailTile(
                        label: "Carbos",
                        valueText: macroDetailsInPercent ? "\(carbsPct)%" : String(format: "%.1f g", locale: Locale(identifier: "es_ES"), todayTotals.carbsG),
                        fraction: macroDetailsInPercent ? Double(carbsPct) / 100.0 : todayTotals.carbsG / Double(max(goals.carbsG, 1)),
                        color: DetailSemanticColors.strainWarm
                    ) { onOpenNutrient("Carbohidratos") }

                    macroDetailTile(
                        label: "Proteína",
                        valueText: macroDetailsInPercent ? "\(protPct)%" : String(format: "%.1f g", locale: Locale(identifier: "es_ES"), todayTotals.proteinG),
                        fraction: macroDetailsInPercent ? Double(protPct) / 100.0 : todayTotals.proteinG / Double(max(goals.proteinG, 1)),
                        color: DetailSemanticColors.hrCoral
                    ) { onOpenNutrient("Proteína") }
                }
            }
            .padding(15)
        }
    }

    private func macroDetailTile(
        label: String,
        valueText: String,
        fraction: Double,
        color: Color,
        action: @escaping () -> Void
    ) -> some View {
        let clamped = min(max(fraction, 0.0), 1.0)
        return Button {
            AppHaptics.selection()
            action()
        } label: {
            VStack(alignment: .leading, spacing: 9) {
                GeometryReader { geo in
                    let w = max(geo.size.width, 1)
                    ZStack(alignment: .leading) {
                        Capsule().fill(AiRedesignPalette.trackFill).frame(height: 4.5)
                        if clamped > 0.01 {
                            Capsule().fill(color).frame(width: max(8, w * CGFloat(clamped)), height: 4.5)
                        }
                    }
                }
                .frame(height: 4.5)

                VStack(alignment: .leading, spacing: 2) {
                    Text(valueText)
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textPrimary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    Text(label)
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundColor(color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(AiRedesignPalette.nestedTile))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
        }
        .buttonStyle(.plain)
    }

    private func netEnergyHeroCard(netInfo: (net: Int, consumed: Int, burned: Int)) -> some View {
        let cap = max(2000, Int((Double(max(abs(netInfo.net), 1000)) / 500.0).rounded(.up) * 500.0))
        let halfCap = cap / 2
        let normPos = min(max((Double(netInfo.net) + Double(cap)) / Double(cap * 2), 0.03), 0.97)
        let formatAxis: (Int) -> String = { v in
            if v == 0 { return "0" }
            let k = Double(abs(v)) / 1000.0
            let s = String(format: "%.1fK", locale: Locale(identifier: "es_ES"), k).replacingOccurrences(of: ",0K", with: "K")
            return v < 0 ? "-\(s)" : s
        }

        return Button {
            AppHaptics.selection()
            onOpenTrends?(.netEnergy)
        } label: {
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(netInfo.net > 0 ? "+\(formatThousands(netInfo.net)) kcal" : "\(formatThousands(netInfo.net)) kcal")
                                .font(.system(size: 21, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text("Energía neta")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                        }
                        Spacer()
                        HStack(spacing: 12) {
                            HStack(spacing: 4) {
                                Image(systemName: "flame")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(DetailSemanticColors.hrCoral)
                                Text(formatThousands(netInfo.burned))
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(DetailSemanticColors.hrCoral)
                            }
                            HStack(spacing: 4) {
                                Image(systemName: "fork.knife")
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                                Text(formatThousands(netInfo.consumed))
                                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .foregroundColor(AiRedesignPalette.primaryAccent)
                            }
                        }
                    }

                    VStack(spacing: 6) {
                        GeometryReader { geo in
                            let w = max(geo.size.width, 1)
                            let markerX = w * CGFloat(normPos)
                            ZStack(alignment: .leading) {
                                Capsule()
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                DetailSemanticColors.hrCoral,
                                                DetailSemanticColors.strainWarm,
                                                AiRedesignPalette.primaryAccent
                                            ],
                                            startPoint: .leading,
                                            endPoint: .trailing
                                        )
                                    )
                                    .frame(height: 8.5)

                                Circle()
                                    .fill(AiRedesignPalette.card)
                                    .frame(width: 14, height: 14)
                                    .overlay(Circle().strokeBorder(DetailSemanticColors.hrCoral, lineWidth: 2.5))
                                    .offset(x: min(max(markerX - 7, 2), w - 16))
                            }
                            .frame(maxHeight: .infinity)
                        }
                        .frame(height: 16)

                        HStack {
                            Text(formatAxis(-cap))
                            Spacer()
                            Text(formatAxis(-halfCap))
                            Spacer()
                            Text("0")
                            Spacer()
                            Text(formatAxis(halfCap))
                            Spacer()
                            Text(formatAxis(cap))
                        }
                        .font(ImprovingFont.caption(10.5))
                        .monospacedDigit()
                        .foregroundColor(AiRedesignPalette.textMuted)
                    }
                }
                .padding(15)
            }
        }
        .buttonStyle(.plain)
    }

    private func foodQualityUnifiedCard(dailyFactors: NutritionQualityFactors) -> some View {
        let visibleFactors = factorsExpanded
            ? FoodQualityFactorKind.allCases
            : Array(FoodQualityFactorKind.allCases.prefix(6))

        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Calidad de los alimentos")
                        .font(.system(size: 16.5, weight: .bold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.textPrimary)
                    Spacer()
                    Button {
                        AppHaptics.selection()
                        activeSheet = .info
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(AiRedesignPalette.textMuted)
                            .frame(width: 30, height: 30)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 15)
                .padding(.top, 15)
                .padding(.bottom, 8)

                ForEach(Array(visibleFactors.enumerated()), id: \.element.id) { idx, factor in
                    let val = dailyFactors.value(for: factor)
                    let absVal = abs(val)
                    let isActive = absVal >= 0.05
                    let numStr: String = {
                        if !isActive { return factor.isPositive ? "+0" : "-0" }
                        let isWhole = abs(absVal - absVal.rounded()) < 0.05
                        let s = isWhole ? "\(Int(absVal.rounded()))" : String(format: "%.1f", locale: Locale(identifier: "es_ES"), absVal)
                        return factor.isPositive ? "+\(s)" : "-\(s)"
                    }()
                    let valCol: Color = !isActive
                        ? AiRedesignPalette.textMuted
                        : (factor.isPositive ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral)

                    Button {
                        AppHaptics.selection()
                        activeSheet = .factorInfo(factor)
                    } label: {
                        HStack(spacing: 11) {
                            Text(factor.emoji)
                                .font(.system(size: 15))
                                .frame(width: 22)
                            Text(factor.title)
                                .font(.system(size: 14, weight: .medium, design: .rounded))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                            Spacer()
                            Text(numStr)
                                .font(.system(size: 13.5, weight: isActive ? .bold : .medium, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(valCol)
                        }
                        .padding(.horizontal, 15)
                        .padding(.vertical, 11)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < visibleFactors.count - 1 {
                        Divider().background(AiRedesignPalette.divider).padding(.horizontal, 15)
                    }
                }

                Divider().background(AiRedesignPalette.divider).padding(.horizontal, 15)

                Button {
                    AppHaptics.selection()
                    withAnimation(.easeInOut(duration: 0.22)) {
                        factorsExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 5) {
                        Text(factorsExpanded ? "Ver menos" : "Ver los \(FoodQualityFactorKind.allCases.count) factores")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        Image(systemName: factorsExpanded ? "chevron.up" : "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                    }
                    .foregroundColor(AiRedesignPalette.primaryAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func nutritionTimelineCard(meals: [NutritionMealItem]) -> some View {
        let yestCount = store.yesterdayMealsForSelectedDate.count
        return AiSurfaceCard(cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Cronología nutricional")
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .lineLimit(2)
                        Text("\(meals.count) evento\(meals.count == 1 ? "" : "s") registrado\(meals.count == 1 ? "" : "s")")
                            .font(ImprovingFont.caption(11.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                    }
                    Spacer(minLength: 4)
                    HStack(spacing: 6) {
                        Button {
                            AppHaptics.selection()
                            activeSheet = .recipeBuilder
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "book")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("Recetas")
                                    .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            }
                            .foregroundColor(AiRedesignPalette.textPrimary)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background(Capsule().fill(AiRedesignPalette.nestedTile))
                            .overlay(Capsule().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            activeSheet = .mealComposer(existing: nil, mode: .barcode)
                        } label: {
                            Image(systemName: "barcode.viewfinder")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(AiRedesignPalette.nestedTile))
                                .overlay(Circle().strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
                        }
                        .buttonStyle(.plain)

                        Button {
                            AppHaptics.selection()
                            activeSheet = .mealComposer(existing: nil, mode: .standard)
                        } label: {
                            Image(systemName: "plus")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(AiRedesignPalette.bluePillFg)
                                .frame(width: 32, height: 32)
                                .background(Circle().fill(AiRedesignPalette.bluePillBg))
                        }
                        .buttonStyle(.plain)
                    }
                }

                if yestCount > 0 && meals.isEmpty {
                    Button {
                        AppHaptics.selection()
                        _ = store.repeatYesterdayMeals()
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.counterclockwise")
                                .font(.system(size: 11.5, weight: .bold))
                            Text("Repetir comidas de ayer (\(yestCount))")
                                .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        }
                        .foregroundColor(AiRedesignPalette.bluePillFg)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(AiRedesignPalette.bluePillBg))
                    }
                    .buttonStyle(.plain)
                }

                if meals.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Sin eventos nutricionales registrados este día.")
                            .font(ImprovingFont.body(13.5))
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Button {
                            AppHaptics.selection()
                            activeSheet = .mealComposer(existing: nil, mode: .standard)
                        } label: {
                            Label(store.isAIEnabled ? "Escanear plato con IA o registrar manual" : "Registrar comida o código de barras", systemImage: store.isAIEnabled ? "camera.viewfinder" : "plus.circle.fill")
                                .font(.system(size: 13.5, weight: .bold, design: .rounded))
                                .foregroundColor(AiRedesignPalette.primaryAccentOnSolid)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 12)
                                .background(Capsule().fill(AiRedesignPalette.primaryAccent))
                        }
                        .buttonStyle(.plain)
                    }
                } else {
                    VStack(spacing: 8) {
                        ForEach(meals) { meal in
                            Button {
                                AppHaptics.selection()
                                activeSheet = .mealComposer(existing: meal, mode: .standard)
                            } label: {
                                timelineMealRow(meal: meal)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Button {
                        AppHaptics.selection()
                        activeSheet = .fullTimeline
                    } label: {
                        Text("Ver cronología completa")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.primaryAccent)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9.5)
                            .background(Capsule().fill(AiRedesignPalette.nestedTile))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(15)
        }
    }

    private func timelineMealRow(meal: NutritionMealItem) -> some View {
        HStack(spacing: 12) {
            AsyncCachedMealPhotoView(filename: meal.photoFilename, maxPixelSize: 126) {
                Text(meal.emoji ?? GeminiCoachService.inferEmoji(forTitle: meal.title))
                    .font(.system(size: 20))
                    .frame(width: 42, height: 42)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(AiRedesignPalette.bluePillBg))
            }
            .frame(width: 42, height: 42)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))

            VStack(alignment: .leading, spacing: 2.5) {
                Text(meal.timeLabel)
                    .font(ImprovingFont.caption(11))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textMuted)
                Text(meal.title)
                    .font(.system(size: 14.5, weight: .bold, design: .rounded))
                    .foregroundColor(AiRedesignPalette.textPrimary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text("\(meal.kcal) kcal · G \(meal.fatG) g · C \(meal.carbsG) g · P \(meal.proteinG) g")
                    .font(ImprovingFont.caption(11.5))
                    .monospacedDigit()
                    .foregroundColor(AiRedesignPalette.textSecondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundColor(AiRedesignPalette.textMuted)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 15, style: .continuous).fill(AiRedesignPalette.nestedTile))
        .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(AiRedesignPalette.nestedBorder, lineWidth: 0.75))
    }

    private func nutritionTrendsSection(scoreOpt: Int?, totalMacroG: Int, netKcal: Int) -> some View {
        let cal = Calendar.current
        let anchor = cal.startOfDay(for: store.selectedDate)
        let scorePts: [Double?] = (0..<10).reversed().map { back in
            guard let d = cal.date(byAdding: .day, value: -back, to: anchor) else { return nil }
            return store.nutritionScore(for: store.isoFormatter.string(from: d)).map { Double($0) }
        }
        let scoreStatusText: String = {
            guard let s = scoreOpt else { return "Sin datos suficientes" }
            if s < 55 { return "Debajo de lo normal" }
            if s >= 78 { return "Encima de lo normal" }
            return "Rango normal"
        }()
        let scoreStatusColor: Color = {
            guard let s = scoreOpt else { return AiRedesignPalette.textMuted }
            if s < 55 { return DetailSemanticColors.hrCoral }
            if s >= 78 { return DetailSemanticColors.recoveryGreen }
            return AiRedesignPalette.primaryAccent
        }()
        let netStatusLabel = netKcal < -150 ? "Déficit" : (netKcal > 150 ? "Superávit" : "Equilibrio")
        let netStatusColor = netKcal < -150 ? DetailSemanticColors.hrCoral : (netKcal > 150 ? AiRedesignPalette.primaryAccent : DetailSemanticColors.recoveryGreen)

        return VStack(alignment: .leading, spacing: 11) {
            Text("Tendencias")
                .font(.system(size: 17.5, weight: .bold, design: .rounded))
                .foregroundColor(AiRedesignPalette.textPrimary)
                .padding(.top, 4)

            // Full-width Score Trend Card
            Button {
                AppHaptics.selection()
                onOpenTrends?(.score)
            } label: {
                AiSurfaceCard(cornerRadius: 20) {
                    HStack(alignment: .center) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Puntuación de nutrición")
                                .font(ImprovingFont.caption(12.5))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text(scoreOpt.map { "\($0)" } ?? "--")
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            Text(scoreStatusText)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(scoreStatusColor)
                        }
                        Spacer()
                        TrendSparklineWithBand(
                            optionalPoints: scorePts,
                            lineColor: AiRedesignPalette.primaryAccent,
                            fillUnder: false,
                            showGlowDot: true
                        )
                        .frame(width: 82, height: 34)
                    }
                    .padding(15)
                }
            }
            .buttonStyle(.plain)

            // 2-Column Equilibrio macro + Energía neta
            HStack(spacing: 12) {
                Button {
                    AppHaptics.selection()
                    onOpenTrends?(.macroBalance)
                } label: {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Equilibrio macro")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text("\(totalMacroG) g")
                                .font(.system(size: 22, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                            HStack(alignment: .bottom, spacing: 4) {
                                Capsule().fill(DetailSemanticColors.sleepBlue).frame(width: 6, height: 14)
                                Capsule().fill(DetailSemanticColors.strainWarm).frame(width: 6, height: 22)
                                Capsule().fill(DetailSemanticColors.hrCoral).frame(width: 6, height: 12)
                                Spacer()
                            }
                            .frame(height: 22)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
                        .padding(14)
                    }
                }
                .buttonStyle(.plain)

                Button {
                    AppHaptics.selection()
                    onOpenTrends?(.netEnergy)
                } label: {
                    AiSurfaceCard(cornerRadius: 20) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Energía neta")
                                .font(ImprovingFont.caption(12))
                                .foregroundColor(AiRedesignPalette.textSecondary)
                            Text(netKcal > 0 ? "+\(formatThousands(netKcal)) kcal" : "\(formatThousands(netKcal)) kcal")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                            Spacer(minLength: 2)
                            Text(netStatusLabel)
                                .font(.system(size: 12, weight: .semibold, design: .rounded))
                                .foregroundColor(netStatusColor)
                        }
                        .frame(maxWidth: .infinity, minHeight: 96, alignment: .leading)
                        .padding(14)
                    }
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Fasting Window, Meal-to-Bedtime Gap & Quantified Micronutrients (v1.19.0 Redesign)

struct FastingAndMicronutrientsSection: View {
    @Environment(\.colorScheme) private var colorScheme
    var store: ImprovingStore
    @State private var showAllMicros: Bool = false

    var body: some View {
        let _ = colorScheme
        let timing = store.caffeineAndMealTimingToday
        let micros = store.dailyMicronutrientsSnapshot
        let visibleMicros = showAllMicros ? micros : Array(micros.prefix(4))

        VStack(alignment: .leading, spacing: 14) {
            // 1. VENTANA Y AYUNO Card
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 7) {
                        Image(systemName: "clock")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(DetailSemanticColors.recoveryGreen)
                        Text("VENTANA Y AYUNO")
                            .font(.system(size: 10.5, weight: .bold, design: .rounded))
                            .tracking(0.5)
                            .foregroundColor(AiRedesignPalette.textSecondary)
                        Spacer()
                        if let fast = timing.fastingHours, let win = timing.eatingWindowHours {
                            Text("Ayuno \(Int(fast.rounded())):\(Int(win.rounded()))")
                                .font(.system(size: 11, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(fast >= 13.5 ? AiRedesignPalette.emeraldPillFg : AiRedesignPalette.bluePillFg)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(fast >= 13.5 ? AiRedesignPalette.emeraldPillBg : AiRedesignPalette.bluePillBg))
                        }
                    }

                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Primera")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Text(timing.firstMealTimeLabel ?? "--:--")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        Spacer()
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Última")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Text(timing.lastMealTimeLabel ?? "--:--")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor(AiRedesignPalette.textPrimary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            Text("Margen sueño")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(AiRedesignPalette.textMuted)
                            Text(timing.hoursFromLastMealToBedtime.map { String(format: "%.1f h", locale: Locale(identifier: "es_ES"), $0) } ?? "--")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundColor((timing.hoursFromLastMealToBedtime ?? 3.0) >= 2.8 ? DetailSemanticColors.recoveryGreen : DetailSemanticColors.hrCoral)
                        }
                    }
                }
                .padding(15)
            }

            // 2. Micronutrientes Unified Card
            AiSurfaceCard(cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text("Micronutrientes")
                            .font(.system(size: 16.5, weight: .bold, design: .rounded))
                            .foregroundColor(AiRedesignPalette.textPrimary)
                        Spacer()
                        Button(showAllMicros ? "Ver menos" : "Ver los \(micros.count)") {
                            AppHaptics.selection()
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showAllMicros.toggle()
                            }
                        }
                        .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                        .foregroundColor(AiRedesignPalette.primaryAccent)
                        .buttonStyle(.plain)
                    }

                    ForEach(visibleMicros) { item in
                        let col = DetailSemanticColors.harmonizedTrendLineColor(hex: item.accentHex)
                        let overUpper = item.isUpperLimit && item.currentValue > item.targetValue
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(item.name)
                                    .font(.system(size: 13.5, weight: .medium, design: .rounded))
                                    .foregroundColor(AiRedesignPalette.textPrimary)
                                Spacer()
                                Text("\(String(format: item.currentValue >= 100 ? "%.0f" : "%.1f", locale: Locale(identifier: "es_ES"), item.currentValue)) / \(String(format: item.targetValue >= 100 ? "%.0f" : "%.1f", locale: Locale(identifier: "es_ES"), item.targetValue)) \(item.unit)")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.semibold)
                                    .monospacedDigit()
                                    .foregroundColor(overUpper ? DetailSemanticColors.hrCoral : AiRedesignPalette.textSecondary)
                            }
                            GeometryReader { geo in
                                let w = max(geo.size.width, 1)
                                let frac = min(item.progressFraction, 1.0)
                                ZStack(alignment: .leading) {
                                    Capsule().fill(AiRedesignPalette.trackFill).frame(height: 5.5)
                                    if item.currentValue > 0 {
                                        Capsule()
                                            .fill(overUpper ? DetailSemanticColors.hrCoral : col)
                                            .frame(width: max(6, w * CGFloat(frac)), height: 5.5)
                                    }
                                }
                            }
                            .frame(height: 5.5)
                        }
                    }
                }
                .padding(15)
            }
        }
    }
}

struct MultiIngredientRecipeBuilderSheet: View {
    var store: ImprovingStore
    let onClose: () -> Void

    @State private var draftRecipeId: String = UUID().uuidString
    @State private var recipeTitle: String = "Bowl proteico post-entreno"
    @State private var recipeEmoji: String = "🍲"
    @State private var servings: Int = 2
    @State private var ingredients: [NutritionRecipeIngredient] = [
        NutritionRecipeIngredient(id: "i1", name: "Pechuga de pollo / Tofu", grams: 300, kcal: 495, proteinG: 93, carbsG: 0, fatG: 11, fiberG: 0),
        NutritionRecipeIngredient(id: "i2", name: "Arroz integral cocido", grams: 250, kcal: 280, proteinG: 6, carbsG: 58, fatG: 2, fiberG: 4.5),
        NutritionRecipeIngredient(id: "i3", name: "Aguacate y verduras", grams: 150, kcal: 190, proteinG: 3, carbsG: 10, fatG: 16, fiberG: 6.5)
    ]
    @State private var ingName: String = ""
    @State private var ingGrams: Int = 100
    @State private var ingKcal: Int = 150
    @State private var ingProt: Int = 12
    @State private var ingCarbs: Int = 15
    @State private var ingFat: Int = 5
    @State private var ingFiberG: Double = 0.0
    @State private var recipeSavedToast: String? = nil

    var body: some View {
        let draftTemplate = NutritionRecipeTemplate(
            id: draftRecipeId,
            title: recipeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Receta casera" : recipeTitle,
            emoji: recipeEmoji,
            servings: max(servings, 1),
            ingredients: ingredients
        )
        let canSaveDraft = !ingredients.isEmpty && (draftTemplate.kcalPerServing > 0 || draftTemplate.proteinPerServing > 0 || draftTemplate.carbsPerServing > 0 || draftTemplate.fatPerServing > 0)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("CREAR RECETA MULTI-INGREDIENTE")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            HStack(spacing: 8) {
                                TextField("🍲", text: $recipeEmoji)
                                    .frame(width: 44)
                                    .multilineTextAlignment(.center)
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                                TextField("Nombre de la receta", text: $recipeTitle)
                                    .font(ImprovingFont.cardTitle(14.5))
                                    .foregroundColor(BevelColors.textPrimary)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                            }
                            Stepper("Raciones totales: \(servings)", value: $servings, in: 1...12)
                                .font(ImprovingFont.caption(13))
                                .foregroundColor(BevelColors.textPrimary)

                            HStack {
                                Text("Por ración (1/\(servings)):")
                                    .font(ImprovingFont.caption(12))
                                    .foregroundColor(BevelColors.textSecondary)
                                Spacer()
                                Text("\(draftTemplate.kcalPerServing) kcal · \(draftTemplate.proteinPerServing)g P · \(draftTemplate.carbsPerServing)g C · \(draftTemplate.fatPerServing)g G")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                                    .monospacedDigit()
                                    .foregroundColor(BevelColors.greenPrimary)
                            }
                        }
                        .padding(14)
                    }

                    // Add Ingredient Card
                    BevelCard(cornerRadius: 18) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("AÑADIR INGREDIENTE")
                                .font(ImprovingFont.microLabel(10))
                                .foregroundColor(BevelColors.textMuted)
                            TextField("Ingrediente (ej. Avena, Huevos, Salmón…)", text: $ingName)
                                .font(ImprovingFont.body(13.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .padding(9)
                                .background(RoundedRectangle(cornerRadius: 10).fill(BevelColors.cardSubtle))
                            Stepper("Peso: \(ingGrams) g", value: $ingGrams, in: 5...2000, step: 10)
                                .font(ImprovingFont.caption(12))
                            Stepper("Calorías: \(ingKcal) kcal", value: $ingKcal, in: 0...1500, step: 25)
                                .font(ImprovingFont.caption(12))
                            VStack(spacing: 6) {
                                Stepper("Proteína: \(ingProt) g", value: $ingProt, in: 0...150, step: 2)
                                Stepper("Carbohidratos: \(ingCarbs) g", value: $ingCarbs, in: 0...200, step: 5)
                                Stepper("Grasas: \(ingFat) g", value: $ingFat, in: 0...100, step: 2)
                            }
                            .font(ImprovingFont.caption(12))
                            Stepper(String(format: "Fibra: %.1f g", locale: Locale(identifier: "es_ES"), ingFiberG), value: $ingFiberG, in: 0...60, step: 0.5)
                                .font(ImprovingFont.caption(11.5))

                            Button {
                                let clean = ingName.trimmingCharacters(in: .whitespacesAndNewlines)
                                ingredients.append(NutritionRecipeIngredient(
                                    id: UUID().uuidString,
                                    name: clean.isEmpty ? "Ingrediente" : clean,
                                    grams: ingGrams,
                                    kcal: ingKcal,
                                    proteinG: ingProt,
                                    carbsG: ingCarbs,
                                    fatG: ingFat,
                                    fiberG: ingFiberG
                                ))
                                ingName = ""
                                ingFiberG = 0.0
                                AppHaptics.selection()
                            } label: {
                                Text("+ Añadir ingrediente a la receta")
                                    .font(ImprovingFont.caption(12))
                                    .fontWeight(.bold)
                                    .foregroundColor(BevelColors.skyBlue)
                            }
                        }
                        .padding(14)
                    }

                    ForEach(ingredients) { ing in
                        BevelCard(cornerRadius: 14) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(ing.name).font(ImprovingFont.cardTitle(13.5)).foregroundColor(BevelColors.textPrimary)
                                    Text("\(ing.kcal) kcal · \(ing.proteinG)g P · \(ing.carbsG)g C · \(ing.fatG)g G")
                                        .font(ImprovingFont.caption(11.5))
                                        .foregroundColor(BevelColors.textSecondary)
                                }
                                Spacer()
                                Button {
                                    ingredients.removeAll { $0.id == ing.id }
                                } label: {
                                    Image(systemName: "trash").font(.system(size: 12.5)).foregroundColor(BevelColors.coralHigh)
                                }
                            }
                            .padding(12)
                        }
                    }

                    if let toast = recipeSavedToast {
                        Text(toast)
                            .font(ImprovingFont.caption(12))
                            .fontWeight(.semibold)
                            .foregroundColor(BevelColors.greenPrimary)
                    }

                    HStack(spacing: 10) {
                        Button {
                            guard canSaveDraft else { return }
                            store.saveNutritionRecipe(draftTemplate)
                            recipeSavedToast = "✓ Receta guardada en «Mis recetas»."
                            AppHaptics.success()
                        } label: {
                            Text("Guardar en Recetas")
                                .font(ImprovingFont.cardTitle(13.5))
                                .foregroundColor(BevelColors.textPrimary)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.card))
                        }
                        .disabled(!canSaveDraft)
                        .opacity(canSaveDraft ? 1.0 : 0.45)

                        Button {
                            guard canSaveDraft else { return }
                            store.saveNutritionRecipe(draftTemplate)
                            store.logRecipeServing(draftTemplate, servingsCount: 1.0)
                            AppHaptics.success()
                            onClose()
                        } label: {
                            Text(store.dayOffset == 0 ? "Registrar 1 ración hoy" : "Registrar 1 ración")
                                .font(ImprovingFont.cardTitle(13.5))
                                .foregroundColor(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(RoundedRectangle(cornerRadius: 14).fill(BevelColors.emeraldEnd))
                        }
                        .disabled(!canSaveDraft)
                        .opacity(canSaveDraft ? 1.0 : 0.45)
                    }

                    if !store.nutritionRecipes.isEmpty {
                        Text("Mis recetas guardadas (\(store.nutritionRecipes.count))")
                            .font(ImprovingFont.sectionTitle(16))
                            .foregroundColor(BevelColors.textPrimary)
                            .padding(.top, 6)

                        ForEach(store.nutritionRecipes) { rec in
                            BevelCard(cornerRadius: 16) {
                                HStack {
                                    Text(rec.emoji).font(.system(size: 20))
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rec.title).font(ImprovingFont.cardTitle(14)).foregroundColor(BevelColors.textPrimary)
                                        Text("1/\(rec.safeServings) rac: \(rec.kcalPerServing) kcal · \(rec.proteinPerServing)g P · \(rec.carbsPerServing)g C · \(rec.fatPerServing)g G")
                                            .font(ImprovingFont.caption(11.5))
                                            .foregroundColor(BevelColors.textSecondary)
                                    }
                                    Spacer()
                                    Button("+ 1 rac.") {
                                        store.logRecipeServing(rec, servingsCount: 1.0)
                                        AppHaptics.success()
                                        onClose()
                                    }
                                    .font(ImprovingFont.caption(11.5))
                                    .fontWeight(.bold)
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Capsule().fill(BevelColors.indigoEnd))

                                    Button {
                                        AppHaptics.selection()
                                        store.deleteNutritionRecipe(id: rec.id)
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 13))
                                            .foregroundColor(BevelColors.coralHigh)
                                            .frame(width: 32, height: 32)
                                    }
                                    .accessibilityLabel("Eliminar receta")
                                }
                                .padding(12)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .background(BevelColors.canvas)
            .navigationTitle("Constructor de Recetas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cerrar", action: onClose)
                }
            }
        }
    }
}
