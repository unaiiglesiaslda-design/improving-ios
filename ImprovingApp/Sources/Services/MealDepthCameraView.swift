import Foundation
import SwiftUI
import UIKit
import AVFoundation
import CoreMotion
import ImageIO
import Vision

// MARK: - 1. Optical & LiDAR / Dual-Camera Depth Metrics

struct MealDepthMetrics: Codable, Equatable, Sendable {
    var source: String // "LiDAR", "Profundidad Dual", "EXIF Óptico"
    var hasTrueDepth: Bool
    var cameraToFoodDistanceCm: Double?
    var cameraToTableDistanceCm: Double?
    var estimatedFoodHeightCm: Double?
    var plateDiameterCm: Double?
    var estimatedVolumeMl: Double?
    /// Physical millimeters per 1/1000th of image width at food distance (directly scales Gemini `box_2d` 0...1000 -> cm!)
    var mmPerUnit1000X: Double?
    var mmPerUnit1000Y: Double?
    var tiltAngleDeg: Double? // 0° = flat top-down cenital, 45° = angled 3D perspective
    var focalLength35mm: Double?

    var summaryBadge: String {
        var parts: [String] = []
        if hasTrueDepth {
            parts.append(source)
            if let dist = cameraToFoodDistanceCm {
                parts.append("\(Int(dist.rounded())) cm")
            }
            if let diam = plateDiameterCm {
                parts.append("plato ~\(Int(diam.rounded())) cm")
            }
            if let vol = estimatedVolumeMl, vol >= 30 {
                parts.append("vol. ~\(Int(vol.rounded())) ml")
            }
        } else {
            if let f = focalLength35mm {
                parts.append("Óptica \(Int(f.rounded()))mm")
            }
            if let tilt = tiltAngleDeg {
                parts.append(tilt <= 16 ? "Cenital (\(Int(tilt.rounded()))°)" : "Ángulo \(Int(tilt.rounded()))°")
            }
        }
        return parts.isEmpty ? "Cámara 2D" : parts.joined(separator: " · ")
    }

    var promptBlock: String {
        var lines: [String] = ["MEDICIÓN ÓPTICA / PROFUNDIDAD DEL IPHONE (\(source)):"]
        if let dist = cameraToFoodDistanceCm {
            lines.append(String(format: "- Distancia real cámara → comida: %.1f cm", dist))
        }
        if let tableDist = cameraToTableDistanceCm {
            lines.append(String(format: "- Distancia real cámara → mesa/borde: %.1f cm", tableDist))
        }
        if let h = estimatedFoodHeightCm, h >= 0.4 {
            lines.append(String(format: "- Altura física medida de la comida sobre el plato/mesa: %.1f cm", h))
        }
        if let diam = plateDiameterCm {
            lines.append(String(format: "- Diámetro físico estimado del plato/recipiente: %.1f cm", diam))
        }
        if let vol = estimatedVolumeMl, vol >= 25 {
            lines.append(String(format: "- Volumen 3D LiDAR integrado del montículo de comida: ~%d ml (cm³)", Int(vol.rounded())))
        }
        if let mmX = mmPerUnit1000X {
            lines.append(String(format: "- Escala óptica exacta: %.2f cm por cada 100 unidades de ancho en imagen (escala 0–1000)", mmX * 10.0))
        }
        if let tilt = tiltAngleDeg {
            let desc = tilt <= 16 ? "vista cenital plana" : (tilt <= 60 ? "perspectiva inclinada \(Int(tilt.rounded()))°" : "vista lateral \(Int(tilt.rounded()))°")
            lines.append("- Ángulo del teléfono al disparar: \(desc)")
        }
        return lines.joined(separator: "\n")
    }
}

enum MealDepthExtractor {
    /// Extracts metric depth, food height, plate diameter, integrated volume (ml), and optical mm/pixel scale from an AVCapturePhoto.
    static func extract(from photo: AVCapturePhoto, tiltAngleDeg: Double?, isLiDARDevice: Bool) -> MealDepthMetrics? {
        let focal35 = extractFocal35mm(fromMetadata: photo.metadata)
        if let depthData = photo.depthData {
            return computeMetrics(
                from: depthData,
                source: isLiDARDevice ? "LiDAR" : "Profundidad Dual",
                tiltAngleDeg: tiltAngleDeg,
                focalLength35mm: focal35
            )
        }
        if focal35 != nil || tiltAngleDeg != nil {
            return MealDepthMetrics(
                source: "EXIF Óptico",
                hasTrueDepth: false,
                cameraToFoodDistanceCm: nil,
                cameraToTableDistanceCm: nil,
                estimatedFoodHeightCm: nil,
                plateDiameterCm: nil,
                estimatedVolumeMl: nil,
                mmPerUnit1000X: nil,
                mmPerUnit1000Y: nil,
                tiltAngleDeg: tiltAngleDeg,
                focalLength35mm: focal35
            )
        }
        return nil
    }

    /// Also extracts embedded Portrait/LiDAR auxiliary depth data & EXIF focal length from PhotosPicker HEIC/JPEG files!
    static func extractFromPhotoData(_ data: Data) -> MealDepthMetrics? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
        let focal35 = extractFocal35mm(fromMetadata: props ?? [:])

        let auxTypes: [CFString] = [kCGImageAuxiliaryDataTypeDepth, kCGImageAuxiliaryDataTypeDisparity]
        for auxType in auxTypes {
            if let auxDict = CGImageSourceCopyAuxiliaryDataInfoAtIndex(source, 0, auxType) as? [AnyHashable: Any],
               let depthData = try? AVDepthData(fromDictionaryRepresentation: auxDict) {
                return computeMetrics(
                    from: depthData,
                    source: auxType == kCGImageAuxiliaryDataTypeDepth ? "LiDAR / Depth" : "Profundidad Retrato",
                    tiltAngleDeg: nil,
                    focalLength35mm: focal35
                )
            }
        }

        if let focal35 {
            return MealDepthMetrics(
                source: "EXIF Óptico",
                hasTrueDepth: false,
                cameraToFoodDistanceCm: nil,
                cameraToTableDistanceCm: nil,
                estimatedFoodHeightCm: nil,
                plateDiameterCm: nil,
                estimatedVolumeMl: nil,
                mmPerUnit1000X: nil,
                mmPerUnit1000Y: nil,
                tiltAngleDeg: nil,
                focalLength35mm: focal35
            )
        }
        return nil
    }

    private static func extractFocal35mm(fromMetadata meta: [String: Any]) -> Double? {
        if let exif = meta[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            if let n = exif[kCGImagePropertyExifFocalLenIn35mmFilm as String] as? NSNumber {
                return n.doubleValue
            }
        }
        return nil
    }

    /// Pure metric depth computation over Float32 depth map (meters) + AVCameraCalibrationData optical intrinsics.
    static func computeMetrics(
        from rawDepthData: AVDepthData,
        source: String,
        tiltAngleDeg: Double?,
        focalLength35mm: Double?
    ) -> MealDepthMetrics? {
        let converted = rawDepthData.depthDataType == kCVPixelFormatType_DepthFloat32
            ? rawDepthData
            : rawDepthData.converting(toDepthDataType: kCVPixelFormatType_DepthFloat32)

        let map = converted.depthDataMap
        let width = CVPixelBufferGetWidth(map)
        let height = CVPixelBufferGetHeight(map)
        guard width >= 16, height >= 16 else { return nil }

        CVPixelBufferLockBaseAddress(map, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(map, .readOnly) }
        guard let baseAddr = CVPixelBufferGetBaseAddress(map) else { return nil }

        let bytesPerRow = CVPixelBufferGetBytesPerRow(map)
        let floatsPerRow = bytesPerRow / MemoryLayout<Float32>.stride
        let ptr = baseAddr.assumingMemoryBound(to: Float32.self)

        let cx = Double(width) / 2.0
        let cy = Double(height) / 2.0
        let minDim = Double(min(width, height))
        let strideStep = max(1, min(width, height) / 64)

        var centerDepths: [Double] = []
        var outerDepths: [Double] = []

        for y in stride(from: 0, to: height, by: strideStep) {
            let rowOffset = y * floatsPerRow
            for x in stride(from: 0, to: width, by: strideStep) {
                let d = Double(ptr[rowOffset + x])
                guard d.isFinite, d >= 0.14, d <= 1.35 else { continue }
                let distNorm = hypot(Double(x) - cx, Double(y) - cy) / (minDim * 0.5)
                if distNorm <= 0.44 {
                    centerDepths.append(d)
                } else if distNorm >= 0.72 && distNorm <= 0.96 {
                    outerDepths.append(d)
                }
            }
        }

        guard centerDepths.count >= 12 else { return nil }
        let foodDistM = median(centerDepths)
        let tableDistM = outerDepths.count >= 12 ? percentile(outerDepths, p: 0.65) : (foodDistM + 0.022)

        // Cosine correction if phone was tilted relative to flat table
        let cosTilt = tiltAngleDeg.map { max(cos($0 * .pi / 180.0), 0.45) } ?? 1.0
        let foodHeightCm = max(0.0, min((tableDistM - foodDistM) * 100.0 * cosTilt, 14.0))

        // Optical scale from AVCameraCalibrationData intrinsics (fx, fy, referenceDimensions)
        var mmPerUnit1000X: Double? = nil
        var mmPerUnit1000Y: Double? = nil
        var pixelAreaCm2AtStride: Double? = nil

        if let calib = converted.cameraCalibrationData {
            let fx = Double(calib.intrinsicMatrix.columns.0.x)
            let fy = Double(calib.intrinsicMatrix.columns.1.y)
            let refW = Double(calib.intrinsicMatrixReferenceDimensions.width)
            let refH = Double(calib.intrinsicMatrixReferenceDimensions.height)
            if fx > 10 && fy > 10 && refW > 10 && refH > 10 {
                let distanceMm = foodDistM * 1000.0
                let fullWidthMm = (refW / fx) * distanceMm
                let fullHeightMm = (refH / fy) * distanceMm
                mmPerUnit1000X = fullWidthMm / 1000.0
                mmPerUnit1000Y = fullHeightMm / 1000.0

                let cmPerDepthPxX = (fullWidthMm / 10.0) / Double(width)
                let cmPerDepthPxY = (fullHeightMm / 10.0) / Double(height)
                pixelAreaCm2AtStride = cmPerDepthPxX * cmPerDepthPxY * Double(strideStep * strideStep)
            }
        } else {
            // Fallback optical scale using 35mm equivalent focal length (default 26mm iPhone main camera)
            let f35 = focalLength35mm ?? 26.0
            let fullWidthMm = (36.0 / max(f35, 14.0)) * (foodDistM * 1000.0)
            mmPerUnit1000X = fullWidthMm / 1000.0
            mmPerUnit1000Y = (fullWidthMm * Double(height) / Double(width)) / 1000.0
            let cmPerDepthPx = (fullWidthMm / 10.0) / Double(width)
            pixelAreaCm2AtStride = cmPerDepthPx * cmPerDepthPx * Double(strideStep * strideStep)
        }

        // Integrate physical elevated footprint & volume in cm³ (ml)
        var elevatedMinX = width
        var elevatedMaxX = 0
        var elevatedMinY = height
        var elevatedMaxY = 0
        var elevatedCount = 0
        var volumeMl = 0.0

        if let pxAreaCm2 = pixelAreaCm2AtStride, tableDistM > foodDistM + 0.005 {
            for y in stride(from: 0, to: height, by: strideStep) {
                let rowOffset = y * floatsPerRow
                for x in stride(from: 0, to: width, by: strideStep) {
                    let distNorm = hypot(Double(x) - cx, Double(y) - cy) / (minDim * 0.5)
                    guard distNorm <= 0.80 else { continue }
                    let d = Double(ptr[rowOffset + x])
                    guard d.isFinite, d >= 0.14, d <= 1.35 else { continue }
                    let hCm = (tableDistM - d) * 100.0 * cosTilt
                    if hCm >= 0.6 && hCm <= 14.0 {
                        elevatedCount += 1
                        if x < elevatedMinX { elevatedMinX = x }
                        if x > elevatedMaxX { elevatedMaxX = x }
                        if y < elevatedMinY { elevatedMinY = y }
                        if y > elevatedMaxY { elevatedMaxY = y }
                        volumeMl += hCm * pxAreaCm2
                    }
                }
            }
        }

        var plateDiameterCm: Double? = nil
        if elevatedCount >= 10, let mmX = mmPerUnit1000X, let mmY = mmPerUnit1000Y {
            let spanXFrac = Double(max(elevatedMaxX - elevatedMinX, 1)) / Double(width)
            let spanYFrac = Double(max(elevatedMaxY - elevatedMinY, 1)) / Double(height)
            let diamXCm = spanXFrac * 1000.0 * mmX / 10.0
            let diamYCm = spanYFrac * 1000.0 * mmY / 10.0
            let candidate = (diamXCm + diamYCm) * 0.5
            if (10.0...36.0).contains(candidate) {
                plateDiameterCm = candidate
            }
        }

        return MealDepthMetrics(
            source: source,
            hasTrueDepth: true,
            cameraToFoodDistanceCm: (foodDistM * 100.0 * 10).rounded() / 10,
            cameraToTableDistanceCm: (tableDistM * 100.0 * 10).rounded() / 10,
            estimatedFoodHeightCm: foodHeightCm >= 0.4 ? (foodHeightCm * 10).rounded() / 10 : nil,
            plateDiameterCm: plateDiameterCm.map { ($0 * 10).rounded() / 10 },
            estimatedVolumeMl: (volumeMl >= 25 && volumeMl <= 1800) ? volumeMl.rounded() : nil,
            mmPerUnit1000X: mmPerUnit1000X,
            mmPerUnit1000Y: mmPerUnit1000Y,
            tiltAngleDeg: tiltAngleDeg,
            focalLength35mm: focalLength35mm
        )
    }

    static func computeOpticalMmPerUnit1000(distanceCm: Double, focalLength35mm: Double) -> Double {
        let distanceMm = max(distanceCm, 10.0) * 10.0
        let fullWidthMm = (36.0 / max(focalLength35mm, 14.0)) * distanceMm
        return fullWidthMm / 1000.0
    }

    private static func median(_ arr: [Double]) -> Double {
        percentile(arr, p: 0.5)
    }

    private static func percentile(_ arr: [Double], p: Double) -> Double {
        guard !arr.isEmpty else { return 0 }
        let s = arr.sorted()
        let idx = min(max(Int((Double(s.count - 1) * p).rounded()), 0), s.count - 1)
        return s[idx]
    }
}

// MARK: - 2. Personal Dishware Recognition via Apple Vision (`VNFeaturePrintObservation`)

struct SavedDishwareProfile: Identifiable, Codable, Equatable, Sendable {
    let id: String
    var label: String
    var containerType: String // "plato_llano", "plato_hondo", "bol", "taza"
    var diameterCm: Double
    var volumeMl: Double?
    var featurePrintData: Data
}

enum DishwareCalibrationStore {
    private static let storageKey = "com.improving.dishwareProfiles.v1"

    static func loadProfiles() -> [SavedDishwareProfile] {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode([SavedDishwareProfile].self, from: data) else {
            return []
        }
        return decoded
    }

    static func saveProfiles(_ list: [SavedDishwareProfile]) {
        if let encoded = try? JSONEncoder().encode(Array(list.prefix(12))) {
            UserDefaults.standard.set(encoded, forKey: storageKey)
        }
    }

    static func removeProfile(id: String) {
        var list = loadProfiles()
        list.removeAll { $0.id == id }
        saveProfiles(list)
    }

    static func registerDishware(
        from image: UIImage,
        label: String,
        diameterCm: Double,
        volumeMl: Double?,
        containerType: String
    ) async -> SavedDishwareProfile? {
        guard let printData = await extractFeaturePrintData(from: image) else { return nil }
        let cleanLabel = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let profile = SavedDishwareProfile(
            id: UUID().uuidString,
            label: cleanLabel.isEmpty ? "Plato \(Int(diameterCm.rounded())) cm" : cleanLabel,
            containerType: containerType,
            diameterCm: min(max(diameterCm, 7.0), 36.0),
            volumeMl: volumeMl,
            featurePrintData: printData
        )
        var all = loadProfiles()
        all.insert(profile, at: 0)
        saveProfiles(all)
        return profile
    }

    static func matchDishware(in images: [UIImage]) async -> (profile: SavedDishwareProfile, distance: Float)? {
        let profiles = loadProfiles()
        guard !profiles.isEmpty, !images.isEmpty else { return nil }

        return await Task.detached(priority: .userInitiated) {
            var bestMatch: (SavedDishwareProfile, Float)? = nil
            for img in images.prefix(2) {
                guard let currentObs = extractFeaturePrintObservation(from: img) else { continue }
                for prof in profiles {
                    guard let savedObs = try? NSKeyedUnarchiver.unarchivedObject(ofClass: VNFeaturePrintObservation.self, from: prof.featurePrintData) else { continue }
                    var dist: Float = .greatestFiniteMagnitude
                    if (try? currentObs.computeDistance(&dist, to: savedObs)) != nil, dist < 0.62 {
                        if bestMatch == nil || dist < bestMatch!.1 {
                            bestMatch = (prof, dist)
                        }
                    }
                }
            }
            return bestMatch
        }.value
    }

    private static func extractFeaturePrintData(from image: UIImage) async -> Data? {
        await Task.detached(priority: .userInitiated) {
            guard let obs = extractFeaturePrintObservation(from: image) else { return nil }
            return try? NSKeyedArchiver.archivedData(withRootObject: obs, requiringSecureCoding: true)
        }.value
    }

    private static func extractFeaturePrintObservation(from image: UIImage) -> VNFeaturePrintObservation? {
        guard let cg = image.cgImage ?? renderCGImage(from: image) else { return nil }
        let req = VNGenerateImageFeaturePrintRequest()
        let handler = VNImageRequestHandler(cgImage: cg, options: [:])
        do {
            try handler.perform([req])
            return req.results?.first as? VNFeaturePrintObservation
        } catch {
            return nil
        }
    }

    private static func renderCGImage(from image: UIImage) -> CGImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: image.size, format: format)
        return renderer.image { _ in image.draw(in: CGRect(origin: .zero, size: image.size)) }.cgImage
    }
}

// MARK: - 3. Guided Native Depth / LiDAR Camera Capture Sheet (1-Shot or 45° + Cenital 2-Shot)

struct CapturedDepthPhoto {
    let image: UIImage
    let depth: MealDepthMetrics?
}

private final class DeviceTiltMonitor: ObservableObject {
    @Published var tiltDeg: Double = 0
    private let manager = CMMotionManager()

    func start() {
        guard manager.isDeviceMotionAvailable, !manager.isDeviceMotionActive else { return }
        manager.deviceMotionUpdateInterval = 0.12
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let g = motion?.gravity else { return }
            let clampedZ = min(max(abs(g.z), 0.0), 1.0)
            self?.tiltDeg = acos(clampedZ) * 180.0 / .pi
        }
    }

    func stop() {
        if manager.isDeviceMotionActive {
            manager.stopDeviceMotionUpdates()
        }
    }

    deinit {
        manager.stopDeviceMotionUpdates()
    }
}

struct MealDepthCameraSheet: View {
    let startInDualAngleMode: Bool
    let onFinish: ([CapturedDepthPhoto]) -> Void
    let onCancel: () -> Void

    @StateObject private var tiltMonitor = DeviceTiltMonitor()
    @State private var dualMode: Bool = false
    @State private var isTorchOn: Bool = false
    @State private var isDepthCapable: Bool = false
    @State private var isLiDARDevice: Bool = false
    @State private var cameraError: String? = nil
    @State private var captureTrigger: Int = 0
    @State private var isCapturing: Bool = false
    @State private var capturedShots: [CapturedDepthPhoto] = []

    private var currentTiltDeg: Double { tiltMonitor.tiltDeg }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            if let err = cameraError {
                VStack(spacing: 16) {
                    Image(systemName: "camera.metering.unknown")
                        .font(.system(size: 42))
                        .foregroundColor(.white.opacity(0.8))
                    Text(err)
                        .font(ImprovingFont.body(14.5))
                        .foregroundColor(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 28)
                    Button("Cerrar", action: onCancel)
                        .font(ImprovingFont.cardTitle(15))
                        .foregroundColor(.white)
                        .padding(.horizontal, 28)
                        .padding(.vertical, 12)
                        .background(Capsule().fill(BevelColors.indigoEnd))
                }
            } else {
                DepthCameraPreviewRepresentable(
                    isTorchOn: isTorchOn,
                    captureTrigger: captureTrigger,
                    currentTiltDeg: currentTiltDeg,
                    onCapabilitiesReady: { hasDepth, hasLiDAR in
                        isDepthCapable = hasDepth
                        isLiDARDevice = hasLiDAR
                    },
                    onPhotoCaptured: { shot in
                        isCapturing = false
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        capturedShots.append(shot)
                        if !dualMode || capturedShots.count >= 2 {
                            onFinish(capturedShots)
                        }
                    },
                    onError: { msg in
                        isCapturing = false
                        cameraError = msg
                    }
                )
                .ignoresSafeArea()

                // Guided Framing Reticle (Helps keep full plate + cutlery inside optical depth field)
                Circle()
                    .strokeBorder(angleFeedbackColor.opacity(0.75), style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
                    .frame(width: 264, height: 264)
                    .allowsHitTesting(false)

                // Top HUD: Close, Sensor Badge (LiDAR / Depth), Tilt Guide, Torch
                VStack {
                    HStack(spacing: 10) {
                        Button(action: onCancel) {
                            Image(systemName: "xmark")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(Color.black.opacity(0.55)))
                        }

                        Spacer()

                        HStack(spacing: 6) {
                            Image(systemName: isLiDARDevice ? "camera.metering.matrix" : (isDepthCapable ? "cube.transparent" : "camera.viewfinder"))
                                .font(.system(size: 12, weight: .bold))
                            Text(isLiDARDevice ? "LiDAR 3D activo" : (isDepthCapable ? "Profundidad 3D" : "Guía óptica"))
                                .font(ImprovingFont.caption(11.5))
                                .fontWeight(.bold)
                        }
                        .foregroundColor(isDepthCapable ? BevelColors.greenPrimary : .white)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.black.opacity(0.62)))

                        Spacer()

                        Button { isTorchOn.toggle() } label: {
                            Image(systemName: isTorchOn ? "bolt.fill" : "bolt.slash.fill")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundColor(isTorchOn ? .black : .white)
                                .frame(width: 40, height: 40)
                                .background(Circle().fill(isTorchOn ? BevelColors.amberStart : Color.black.opacity(0.55)))
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 14)

                    // Live Angle Guidance Banner
                    VStack(spacing: 5) {
                        Text(stepInstructionText)
                            .font(ImprovingFont.caption(12.5))
                            .fontWeight(.bold)
                            .foregroundColor(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Capsule().fill(angleFeedbackColor.opacity(0.85)))

                        if let first = capturedShots.first, let d = first.depth {
                            Text("Foto 1 guardada · \(d.summaryBadge)")
                                .font(ImprovingFont.caption(11))
                                .foregroundColor(.white.opacity(0.9))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Capsule().fill(Color.black.opacity(0.6)))
                        }
                    }
                    .padding(.top, 8)

                    Spacer()

                    // Bottom Controls: 1-Shot / 2-Shot Mode Picker + Shutter
                    VStack(spacing: 14) {
                        HStack(spacing: 8) {
                            modePill(title: "1 foto (Cenital)", active: !dualMode) {
                                dualMode = false
                                capturedShots = []
                            }
                            modePill(title: "2 fotos (45° + Cenital)", active: dualMode) {
                                dualMode = true
                                capturedShots = []
                            }
                        }

                        HStack {
                            if !capturedShots.isEmpty {
                                Button("Usar 1 foto") {
                                    onFinish(capturedShots)
                                }
                                .font(ImprovingFont.caption(12.5))
                                .fontWeight(.bold)
                                .foregroundColor(.white)
                                .padding(.horizontal, 14)
                                .padding(.vertical, 10)
                                .background(Capsule().fill(BevelColors.emeraldEnd))
                            } else {
                                Color.clear.frame(width: 90, height: 40)
                            }

                            Spacer()

                            Button {
                                guard !isCapturing else { return }
                                isCapturing = true
                                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                                captureTrigger += 1
                            } label: {
                                ZStack {
                                    Circle()
                                        .strokeBorder(Color.white, lineWidth: 4)
                                        .frame(width: 74, height: 74)
                                    Circle()
                                        .fill(isCapturing ? Color.gray : Color.white)
                                        .frame(width: 60, height: 60)
                                    if isCapturing {
                                        ProgressView().tint(.black)
                                    }
                                }
                            }
                            .disabled(isCapturing)

                            Spacer()
                            Color.clear.frame(width: 90, height: 40)
                        }
                        .padding(.horizontal, 22)
                    }
                    .padding(.bottom, 26)
                }
            }
        }
        .onAppear {
            dualMode = startInDualAngleMode
            tiltMonitor.start()
        }
        .onDisappear {
            tiltMonitor.stop()
        }
    }

    private var wants45AngleNow: Bool {
        dualMode && capturedShots.isEmpty
    }

    private var angleFeedbackColor: Color {
        if wants45AngleNow {
            return (30...58).contains(currentTiltDeg) ? BevelColors.skyBlue : Color.black.opacity(0.65)
        }
        return currentTiltDeg <= 15 ? BevelColors.emeraldEnd : Color.black.opacity(0.65)
    }

    private var stepInstructionText: String {
        if wants45AngleNow {
            if (30...58).contains(currentTiltDeg) {
                return "Paso 1/2 · Ángulo 45° perfecto (\(Int(currentTiltDeg.rounded()))°) — Dispara"
            }
            return "Paso 1/2 · Inclina a ~45° para medir altura (\(Int(currentTiltDeg.rounded()))°)"
        }
        if dualMode && capturedShots.count == 1 {
            return currentTiltDeg <= 15
                ? "Paso 2/2 · Cenital perfecto (\(Int(currentTiltDeg.rounded()))°) — Dispara"
                : "Paso 2/2 · Ponte cenital encima del plato (\(Int(currentTiltDeg.rounded()))°)"
        }
        return currentTiltDeg <= 15
            ? "Cenital perfecto (\(Int(currentTiltDeg.rounded()))°) · Encuadra todo el plato"
            : "Inclina plano sobre el plato (\(Int(currentTiltDeg.rounded()))°) para escala exacta"
    }

    private func modePill(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(ImprovingFont.caption(11.5))
                .fontWeight(.bold)
                .foregroundColor(active ? .black : .white)
                .padding(.horizontal, 13)
                .padding(.vertical, 7)
                .background(Capsule().fill(active ? Color.white : Color.black.opacity(0.55)))
        }
    }
}

// MARK: - AVFoundation Depth Photo Capture Controller

private struct DepthCameraPreviewRepresentable: UIViewControllerRepresentable {
    let isTorchOn: Bool
    let captureTrigger: Int
    let currentTiltDeg: Double
    let onCapabilitiesReady: (Bool, Bool) -> Void
    let onPhotoCaptured: (CapturedDepthPhoto) -> Void
    let onError: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> DepthCameraController {
        let vc = DepthCameraController()
        vc.onCapabilitiesReady = onCapabilitiesReady
        vc.onPhotoCaptured = onPhotoCaptured
        vc.onError = onError
        return vc
    }

    func updateUIViewController(_ uiViewController: DepthCameraController, context: Context) {
        uiViewController.setTorch(enabled: isTorchOn)
        if context.coordinator.lastTrigger != captureTrigger {
            context.coordinator.lastTrigger = captureTrigger
            uiViewController.capturePhoto(tiltAngleDeg: currentTiltDeg)
        }
    }

    final class Coordinator {
        var lastTrigger: Int = 0
    }
}

private final class DepthCameraController: UIViewController, AVCapturePhotoCaptureDelegate {
    var onCapabilitiesReady: ((Bool, Bool) -> Void)?
    var onPhotoCaptured: ((CapturedDepthPhoto) -> Void)?
    var onError: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let photoOutput = AVCapturePhotoOutput()
    private let sessionQueue = DispatchQueue(label: "com.improving.depth.camera")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var activeDevice: AVCaptureDevice?
    private var isLiDARDevice: Bool = false
    private var configured: Bool = false
    private var lastTorch: Bool? = nil
    private var pendingTiltDeg: Double = 0

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        checkPermissionAndSetup()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        sessionQueue.async { [weak self] in
            guard let self, self.configured, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        setTorch(enabled: false)
        sessionQueue.async { [weak self] in
            guard let self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }

    func setTorch(enabled: Bool) {
        if lastTorch == enabled { return }
        lastTorch = enabled
        sessionQueue.async { [weak self] in
            guard let dev = self?.activeDevice, dev.hasTorch else { return }
            do {
                try dev.lockForConfiguration()
                dev.torchMode = enabled ? .on : .off
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    func capturePhoto(tiltAngleDeg: Double) {
        pendingTiltDeg = tiltAngleDeg
        sessionQueue.async { [weak self] in
            guard let self, self.configured else { return }
            let settings = AVCapturePhotoSettings()
            if self.photoOutput.isDepthDataDeliverySupported && self.photoOutput.isDepthDataDeliveryEnabled {
                settings.isDepthDataDeliveryEnabled = true
            }
            self.photoOutput.capturePhoto(with: settings, delegate: self)
        }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            DispatchQueue.main.async { self.onError?("Error al capturar foto: \(error.localizedDescription)") }
            return
        }
        guard let data = photo.fileDataRepresentation(), let uiImage = UIImage(data: data) else {
            DispatchQueue.main.async { self.onError?("No se pudo procesar la imagen capturada.") }
            return
        }
        let depth = MealDepthExtractor.extract(from: photo, tiltAngleDeg: pendingTiltDeg, isLiDARDevice: isLiDARDevice)
        DispatchQueue.main.async {
            self.onPhotoCaptured?(CapturedDepthPhoto(image: uiImage, depth: depth))
        }
    }

    private func checkPermissionAndSetup() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.configureSession()
                    } else {
                        self?.onError?("Activa el permiso de Cámara en Ajustes para escanear platos.")
                    }
                }
            }
        default:
            DispatchQueue.main.async {
                self.onError?("Permiso de cámara denegado. Actívalo en Ajustes o usa la Fototeca.")
            }
        }
    }

    private func configureSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            // Prioritize LiDAR depth camera (iPhone Pro) -> Dual/Triple Depth -> Standard Wide
            let preferredTypes: [AVCaptureDevice.DeviceType] = [
                .builtInLiDARDepthCamera,
                .builtInDualWideCamera,
                .builtInDualCamera,
                .builtInTripleCamera,
                .builtInWideAngleCamera
            ]
            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: preferredTypes,
                mediaType: .video,
                position: .back
            )
            guard let device = preferredTypes.compactMap({ t in discovery.devices.first(where: { $0.deviceType == t }) }).first,
                  let input = try? AVCaptureDeviceInput(device: device) else {
                DispatchQueue.main.async {
                    self.onError?("Cámara no disponible en este dispositivo. Usa el botón Fototeca.")
                }
                return
            }

            self.activeDevice = device
            self.isLiDARDevice = (device.deviceType == .builtInLiDARDepthCamera)

            self.session.beginConfiguration()
            self.session.sessionPreset = .photo
            if self.session.canAddInput(input) {
                self.session.addInput(input)
            }
            if self.session.canAddOutput(self.photoOutput) {
                self.session.addOutput(self.photoOutput)
                if self.photoOutput.isDepthDataDeliverySupported {
                    self.photoOutput.isDepthDataDeliveryEnabled = true
                }
            }
            self.session.commitConfiguration()
            self.configured = true

            let depthReady = self.photoOutput.isDepthDataDeliveryEnabled
            let lidarReady = self.isLiDARDevice && depthReady

            DispatchQueue.main.async {
                let layer = AVCaptureVideoPreviewLayer(session: self.session)
                layer.videoGravity = .resizeAspectFill
                layer.frame = self.view.bounds
                self.view.layer.insertSublayer(layer, at: 0)
                self.previewLayer = layer
                self.onCapabilitiesReady?(depthReady, lidarReady)
            }

            self.session.startRunning()
        }
    }
}
