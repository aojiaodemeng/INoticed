#if os(iOS)
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

nonisolated struct SubjectArtwork: @unchecked Sendable {
    let image: CGImage
    let sourceBounds: CGRect
    let png: Data
    let thumbnail: Data
}

nonisolated enum SubjectImageProcessing {
    enum Failure: Error {
        case invalidImage
        case subjectMissing
        case renderingFailed

        var message: String {
            switch self {
            case .invalidImage: "无法打开这张图片"
            case .subjectMissing: "没有找到清晰的主体"
            case .renderingFailed: "主体提取失败，请重试"
            }
        }
    }

    static func decode(_ data: Data) async -> CGImage? {
        await Task.detached(priority: .userInitiated) {
            thumbnail(from: data, maxSize: 1440)
        }.value
    }

    static func extract(_ image: CGImage, visibleArea: CGRect) async throws -> SubjectArtwork {
        try await Task.detached(priority: .userInitiated) {
            try makeArtwork(image, visibleArea: visibleArea)
        }.value
    }

    private static func makeArtwork(_ source: CGImage, visibleArea: CGRect) throws -> SubjectArtwork {
        let handler = VNImageRequestHandler(cgImage: source, orientation: .up)
        let request = VNGenerateForegroundInstanceMaskRequest()
        try handler.perform([request])

        guard let observation = request.results?.first,
              let selected = mainInstance(in: observation, visibleArea: visibleArea) else { throw Failure.subjectMissing }

        let maskedBuffer = try observation.generateMaskedImage(
            ofInstances: IndexSet(integer: selected),
            from: handler,
            croppedToInstancesExtent: false
        )
        return try outlinedArtwork(CIImage(cvPixelBuffer: maskedBuffer))
    }

    private static func outlinedArtwork(_ matte: CIImage) throws -> SubjectArtwork {
        let context = CIContext()
        guard let source = context.createCGImage(matte, from: matte.extent) else { throw Failure.renderingFailed }
        guard let subjectBounds = alphaBounds(of: source, threshold: 8) else { throw Failure.subjectMissing }

        let sourceRect = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        // 从同一张透明主体图裁剪，保留插值产生的半透明边缘和在原图中的位置。
        let cutoutRect = subjectBounds.insetBy(dx: -1, dy: -1).intersection(sourceRect)
        guard let cutout = source.cropping(to: cutoutRect) else { throw Failure.renderingFailed }

        let subjectSize = max(subjectBounds.width, subjectBounds.height)
        let whiteRadius = max(3, min(22, ceil(subjectSize * 0.022)))
        let edgeRadius = whiteRadius + max(1, ceil(whiteRadius * 0.22))
        let smoothingRadius = max(0.7, min(2.8, subjectSize * 0.0022))
        let padding = max(32, edgeRadius + ceil(smoothingRadius * 3) + 2)
        let canvas = CGRect(
            x: 0, y: 0, width: cutoutRect.width + 2 * padding, height: cutoutRect.height + 2 * padding
        )
        let clear = CIImage(color: .clear).cropped(to: canvas)
        let subject = CIImage(cgImage: cutout)
            .transformed(by: CGAffineTransform(translationX: padding, y: padding))
            .composited(over: clear)
        let zero = CIVector(x: 0, y: 0, z: 0, w: 0)
        let alpha = subject.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": zero, "inputGVector": zero, "inputBVector": zero
        ])

        func stroke(_ color: CIColor, radius: CGFloat) -> CIImage {
            // 平滑膨胀蒙版的像素台阶，再收紧 Alpha 过渡，让描边保持实边。
            let mask = alpha
                .applyingFilter("CIMorphologyMaximum", parameters: [kCIInputRadiusKey: radius])
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: smoothingRadius])
                .applyingFilter("CIColorMatrix", parameters: [
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 2),
                    "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: -0.5)
                ])
                .applyingFilter("CIColorClamp")
                .cropped(to: canvas)
            return CIImage(color: color).cropped(to: canvas)
                .applyingFilter("CIBlendWithAlphaMask", parameters: [
                    kCIInputBackgroundImageKey: clear,
                    kCIInputMaskImageKey: mask
                ])
        }

        let white = stroke(.white, radius: whiteRadius)
        let outline = stroke(CIColor(red: 0.20, green: 0.24, blue: 0.28, alpha: 0.10), radius: edgeRadius)
        let result = subject.composited(over: white.composited(over: outline)).cropped(to: canvas)

        guard let rendered = context.createCGImage(result, from: canvas) else { throw Failure.renderingFailed }
        return try finishArtwork(rendered, sourceSize: sourceRect.size, cutoutRect: cutoutRect, padding: padding)
    }

    private static func finishArtwork(
        _ rendered: CGImage,
        sourceSize: CGSize,
        cutoutRect: CGRect,
        padding: CGFloat
    ) throws -> SubjectArtwork {
        guard let pixelBounds = alphaBounds(of: rendered),
              let image = rendered.cropping(to: pixelBounds),
              let png = pngData(image),
              let thumbnail = thumbnail(from: png, maxSize: 360).flatMap(pngData)
        else { throw Failure.renderingFailed }

        // 两次裁剪都以像素左上角为原点，直接映射回拍摄图的坐标。
        return SubjectArtwork(
            image: image,
            sourceBounds: CGRect(
                x: (cutoutRect.minX - padding + pixelBounds.minX) / sourceSize.width,
                y: (cutoutRect.minY - padding + pixelBounds.minY) / sourceSize.height,
                width: pixelBounds.width / sourceSize.width,
                height: pixelBounds.height / sourceSize.height
            ),
            png: png,
            thumbnail: thumbnail
        )
    }

    private static func alphaBounds(of image: CGImage, threshold: UInt8 = 0) -> CGRect? {
        let width = image.width
        let height = image.height
        let rowBytes = width * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * height)
        let didDraw = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let context = CGContext(
                data: bytes.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: rowBytes, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.setBlendMode(.copy)
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard didDraw else { return nil }

        var minX = width
        var minY = height
        var maxX = -1
        var maxY = -1
        for y in 0..<height {
            let row = y * rowBytes
            let start = row + 3
            let end = row + rowBytes - 1
            guard let first = stride(from: start, through: end, by: 4).first(where: { pixels[$0] > threshold }),
                  let last = stride(from: end, through: first, by: -4).first(where: { pixels[$0] > threshold })
            else { continue }
            minX = min(minX, (first - start) / 4)
            maxX = max(maxX, (last - start) / 4)
            minY = min(minY, y)
            maxY = y
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
    }

    private static func mainInstance(
        in observation: VNInstanceMaskObservation,
        visibleArea: CGRect
    ) -> Int? {
        let mask = observation.instanceMask
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }

        let width = CVPixelBufferGetWidth(mask)
        let height = CVPixelBufferGetHeight(mask)
        let stride = CVPixelBufferGetBytesPerRow(mask)
        guard width > 0, height > 0, let address = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let pixels = address.assumingMemoryBound(to: UInt8.self)
        var weights = Array(repeating: 0.0, count: 256)

        // 用面积和中心权重选出一个显著主体，背景标签为 0。
        let xWeights = (0..<width).map { x -> Double? in
            let position = (Double(x) + 0.5) / Double(width)
            guard position >= visibleArea.minX, position <= visibleArea.maxX else { return nil }
            return pow(position - visibleArea.midX, 2)
        }
        for y in 0..<height {
            let position = (Double(y) + 0.5) / Double(height)
            let yWeight = (visibleArea.minY...visibleArea.maxY).contains(position)
                ? pow(position - visibleArea.midY, 2) : nil
            for x in 0..<width {
                let label = Int(pixels[y * stride + x])
                if label > 0 {
                    let weight = if let xWeight = xWeights[x], let yWeight {
                        1 / (1 + 12 * (xWeight + yWeight))
                    } else {
                        0.0
                    }
                    weights[label] += weight
                }
            }
        }

        guard let label = observation.allInstances.filter({ weights.indices.contains($0) })
            .max(by: { weights[$0] < weights[$1] }), weights[label] > 0
        else { return nil }
        return label
    }

    private static func thumbnail(from data: Data, maxSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSize
        ] as CFDictionary)
    }

    private static func pngData(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    struct Vocabulary: Sendable {
        let word: String
        let meaning: String?
        let category: String
    }

    static func recognize(_ data: Data) async -> Vocabulary? {
        await Task.detached(priority: .utility) {
            guard let image = thumbnail(from: data, maxSize: 700) else { return nil }
            let request = VNClassifyImageRequest()
            let composition = CIImage(cgImage: image)
                .composited(over: CIImage(color: CIColor(red: 0.95, green: 0.94, blue: 0.91)))
                .cropped(to: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            guard (try? VNImageRequestHandler(ciImage: composition, orientation: .up).perform([request])) != nil,
                  let candidate = request.results?.first(where: { $0.confidence >= 0.25 })
            else { return nil }

            let labels = candidate.identifier.lowercased()
                .split(separator: ",")
                .map { $0.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces) }
            guard let word = labels.first, !word.isEmpty else { return nil }

            for label in labels {
                if let entry = everydayWords[label] {
                    return Vocabulary(word: entry.0, meaning: entry.1, category: entry.2)
                }
            }
            return Vocabulary(word: word, meaning: nil, category: "其他")
        }.value
    }

    private static let everydayWords: [String: (String, String, String)] = [
        "mug": ("mug", "马克杯", "厨房餐桌"),
        "coffee mug": ("mug", "马克杯", "厨房餐桌"),
        "cup": ("cup", "杯子", "厨房餐桌"),
        "coffee cup": ("cup", "咖啡杯", "厨房餐桌"),
        "bowl": ("bowl", "碗", "厨房餐桌"),
        "plate": ("plate", "盘子", "厨房餐桌"),
        "kettle": ("kettle", "水壶", "厨房餐桌"),
        "chair": ("chair", "椅子", "家居家具"),
        "armchair": ("armchair", "扶手椅", "家居家具"),
        "sofa": ("sofa", "沙发", "家居家具"),
        "couch": ("sofa", "沙发", "家居家具"),
        "table": ("table", "桌子", "家居家具"),
        "bookcase": ("bookcase", "书柜", "家居家具"),
        "bookshelf": ("bookshelf", "书架", "家居家具"),
        "lamp": ("lamp", "灯", "家居家具"),
        "apple": ("apple", "苹果", "食品饮料"),
        "banana": ("banana", "香蕉", "食品饮料"),
        "orange": ("orange", "橙子", "食品饮料"),
        "bread": ("bread", "面包", "食品饮料"),
        "backpack": ("backpack", "双肩包", "服饰配件"),
        "scarf": ("scarf", "围巾", "服饰配件"),
        "shoe": ("shoe", "鞋子", "服饰配件"),
        "toothbrush": ("toothbrush", "牙刷", "个人护理"),
        "book": ("book", "书", "办公学习"),
        "notebook": ("notebook", "笔记本", "办公学习"),
        "keyboard": ("keyboard", "键盘", "办公学习"),
        "pencil": ("pencil", "铅笔", "办公学习"),
        "pen": ("pen", "笔", "办公学习"),
        "bicycle": ("bicycle", "自行车", "户外出行"),
        "umbrella": ("umbrella", "雨伞", "户外出行")
    ]
}
#endif
