import CoreImage
import CoreML
import CoreVideo
import Foundation

struct Detection {
    let x1: CGFloat
    let y1: CGFloat
    let x2: CGFloat
    let y2: CGFloat
    let score: Float
}

final class PotholeDetector {
    private let model: MLModel
    private let inputName: String
    private let inputSize: Int
    private let ciContext = CIContext(options: [.cacheIntermediates: false])
    private let grayBg: CIImage
    private let letterboxBuffer: CVPixelBuffer

    private let confThreshold: Float = 0.45
    private let iouThreshold: Float = 0.45
    private let numChannels = 37

    init() throws {
        guard let url = Bundle.main.url(forResource: "best", withExtension: "mlmodelc") else {
            throw NSError(domain: "PotholeDetector", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "best.mlmodelc not found in bundle"
            ])
        }
        let config = MLModelConfiguration()
        config.computeUnits = .all
        model = try MLModel(contentsOf: url, configuration: config)

        let imageInput = model.modelDescription.inputDescriptionsByName.first {
            $0.value.type == .image
        }
        inputName = imageInput?.key ?? "image"
        inputSize = imageInput?.value.imageConstraint?.pixelsWide ?? 640

        let rect = CGRect(x: 0, y: 0, width: inputSize, height: inputSize)
        grayBg = CIImage(color: CIColor(red: 114.0 / 255.0, green: 114.0 / 255.0, blue: 114.0 / 255.0))
            .cropped(to: rect)

        var pb: CVPixelBuffer?
        let attrs: [CFString: Any] = [
            kCVPixelBufferCGImageCompatibilityKey: true,
            kCVPixelBufferCGBitmapContextCompatibilityKey: true,
            kCVPixelBufferIOSurfacePropertiesKey: [:]
        ]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            inputSize,
            inputSize,
            kCVPixelFormatType_32BGRA,
            attrs as CFDictionary,
            &pb
        )
        guard status == kCVReturnSuccess, let buffer = pb else {
            throw NSError(domain: "PotholeDetector", code: 2, userInfo: [
                NSLocalizedDescriptionKey: "Failed to allocate letterbox CVPixelBuffer"
            ])
        }
        letterboxBuffer = buffer
    }

    func detect(pixelBuffer: CVPixelBuffer) -> [Detection] {
        let srcW = CGFloat(CVPixelBufferGetWidth(pixelBuffer))
        let srcH = CGFloat(CVPixelBufferGetHeight(pixelBuffer))
        guard srcW > 0, srcH > 0 else { return [] }

        let sizeF = CGFloat(inputSize)
        let scale = min(sizeF / srcW, sizeF / srcH)
        let scaledW = srcW * scale
        let scaledH = srcH * scale
        let padX = (sizeF - scaledW) * 0.5
        let padY = (sizeF - scaledH) * 0.5

        let composited = CIImage(cvPixelBuffer: pixelBuffer)
            .transformed(by: CGAffineTransform(scaleX: scale, y: scale))
            .transformed(by: CGAffineTransform(translationX: padX, y: padY))
            .composited(over: grayBg)
        ciContext.render(composited, to: letterboxBuffer)

        guard let input = try? MLDictionaryFeatureProvider(dictionary: [
            inputName: MLFeatureValue(pixelBuffer: letterboxBuffer)
        ]),
        let output = try? model.prediction(from: input) else {
            return []
        }

        // Locate [1, 37, numAnchors] detection head, ignoring [1, 32, 160, 160] mask proto output
        var detArray: MLMultiArray?
        for name in output.featureNames {
            if let arr = output.featureValue(for: name)?.multiArrayValue,
               arr.shape.count == 3,
               arr.shape[1].intValue == numChannels {
                detArray = arr
                break
            }
        }
        guard let arr = detArray else { return [] }

        return decodeAndNms(
            arr: arr,
            padX: padX,
            padY: padY,
            scaledW: scaledW,
            scaledH: scaledH
        )
    }

    private func decodeAndNms(
        arr: MLMultiArray,
        padX: CGFloat,
        padY: CGFloat,
        scaledW: CGFloat,
        scaledH: CGFloat
    ) -> [Detection] {
        let numAnchors = arr.shape[2].intValue
        let s1 = arr.strides[1].intValue
        let s2 = arr.strides[2].intValue

        let read: (Int, Int) -> Float
        switch arr.dataType {
        case .float32:
            let ptr = arr.dataPointer.assumingMemoryBound(to: Float.self)
            read = { row, col in ptr[row * s1 + col * s2] }
        #if arch(arm64)
        case .float16:
            let ptr = arr.dataPointer.assumingMemoryBound(to: Float16.self)
            read = { row, col in Float(ptr[row * s1 + col * s2]) }
        #endif
        default:
            read = { row, col in arr[[0, NSNumber(value: row), NSNumber(value: col)]].floatValue }
        }

        var candidates: [Detection] = []
        candidates.reserveCapacity(16)

        for i in 0..<numAnchors {
            let score = read(4, i)
            if score < confThreshold { continue }

            let cx = CGFloat(read(0, i))
            let cy = CGFloat(read(1, i))
            let w = CGFloat(read(2, i))
            let h = CGFloat(read(3, i))

            let x1 = max(0, min(1, (cx - w * 0.5 - padX) / scaledW))
            let y1 = max(0, min(1, (cy - h * 0.5 - padY) / scaledH))
            let x2 = max(0, min(1, (cx + w * 0.5 - padX) / scaledW))
            let y2 = max(0, min(1, (cy + h * 0.5 - padY) / scaledH))

            if x2 > x1 && y2 > y1 {
                candidates.append(Detection(x1: x1, y1: y1, x2: x2, y2: y2, score: score))
            }
        }

        if candidates.count <= 1 { return candidates }

        candidates.sort { $0.score > $1.score }
        var kept: [Detection] = []
        kept.reserveCapacity(candidates.count)
        var suppressed = Array(repeating: false, count: candidates.count)

        for i in 0..<candidates.count {
            if suppressed[i] { continue }
            let a = candidates[i]
            kept.append(a)
            for j in (i + 1)..<candidates.count {
                if !suppressed[j] && iou(a, candidates[j]) > iouThreshold {
                    suppressed[j] = true
                }
            }
        }
        return kept
    }

    private func iou(_ a: Detection, _ b: Detection) -> Float {
        let ix1 = max(a.x1, b.x1)
        let iy1 = max(a.y1, b.y1)
        let ix2 = min(a.x2, b.x2)
        let iy2 = min(a.y2, b.y2)
        let iw = max(0, ix2 - ix1)
        let ih = max(0, iy2 - iy1)
        let inter = iw * ih
        if inter <= 0 { return 0 }
        let areaA = (a.x2 - a.x1) * (a.y2 - a.y1)
        let areaB = (b.x2 - b.x1) * (b.y2 - b.y1)
        return Float(inter / (areaA + areaB - inter))
    }
}
