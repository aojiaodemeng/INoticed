#if os(iOS)
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers
import Vision

nonisolated struct SubjectArtwork: @unchecked Sendable {
    let image: CGImage
    let outline: CGImage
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

        let extent = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        let bitmap = try observation.generateScaledMaskForImage(forInstances: IndexSet(integer: selected.label), from: handler)
        let mask = CIImage(cvPixelBuffer: bitmap)
        let context = CIContext()
        let radius = max(2, Double(max(source.width, source.height)) * 0.0035)

        let silhouette = CIFilter.morphologyMaximum()
        silhouette.inputImage = mask.clampedToExtent()
        silhouette.radius = Float(radius)

        let outside = CIImage(color: .clear).cropped(to: extent)
        let subject = CIFilter.blendWithMask()
        subject.inputImage = CIImage(cgImage: source)
        subject.backgroundImage = outside
        subject.maskImage = mask

        let border = CIFilter.blendWithMask()
        border.inputImage = CIImage(color: .white).cropped(to: extent)
        border.backgroundImage = outside
        border.maskImage = silhouette.outputImage?.cropped(to: extent)

        let bounds = CGRect(
            x: selected.bounds.minX * extent.width,
            y: selected.bounds.minY * extent.height,
            width: selected.bounds.width * extent.width,
            height: selected.bounds.height * extent.height
        ).insetBy(dx: -radius * 3, dy: -radius * 3).integral.intersection(extent)
        let renderBounds = CGRect(x: bounds.minX, y: extent.height - bounds.maxY, width: bounds.width, height: bounds.height)

        guard let cutout = subject.outputImage,
              let white = border.outputImage,
              let image = context.createCGImage(cutout, from: renderBounds),
              let outline = context.createCGImage(cutout.composited(over: white), from: renderBounds),
              let png = pngData(image),
              let thumbnail = thumbnail(from: png, maxSize: 360).flatMap(pngData)
        else { throw Failure.renderingFailed }

        return SubjectArtwork(
            image: image,
            outline: outline,
            sourceBounds: CGRect(
                x: bounds.minX / extent.width, y: bounds.minY / extent.height,
                width: bounds.width / extent.width, height: bounds.height / extent.height
            ),
            png: png,
            thumbnail: thumbnail
        )
    }

    private struct Instance {
        var centerWeight = 0.0
        var minX = Int.max
        var minY = Int.max
        var maxX = 0
        var maxY = 0

        mutating func add(x: Int, y: Int, weight: Double) {
            centerWeight += weight
            minX = min(minX, x)
            minY = min(minY, y)
            maxX = max(maxX, x)
            maxY = max(maxY, y)
        }
    }

    private static func mainInstance(
        in observation: VNInstanceMaskObservation,
        visibleArea: CGRect
    ) -> (label: Int, bounds: CGRect)? {
        let mask = observation.instanceMask
        guard CVPixelBufferGetPixelFormatType(mask) == kCVPixelFormatType_OneComponent8,
              CVPixelBufferLockBaseAddress(mask, .readOnly) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }

        let width = CVPixelBufferGetWidth(mask)
        let height = CVPixelBufferGetHeight(mask)
        let stride = CVPixelBufferGetBytesPerRow(mask)
        guard width > 0, height > 0, let address = CVPixelBufferGetBaseAddress(mask) else { return nil }
        let pixels = address.assumingMemoryBound(to: UInt8.self)
        var instances = Array(repeating: Instance(), count: 256)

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
                    instances[label].add(x: x, y: y, weight: weight)
                }
            }
        }

        guard let label = observation.allInstances.filter({ instances.indices.contains($0) })
            .max(by: { instances[$0].centerWeight < instances[$1].centerWeight }),
              instances[label].centerWeight > 0 else { return nil }
        let hit = instances[label]
        return (label, CGRect(
            x: Double(hit.minX) / Double(width),
            y: Double(hit.minY) / Double(height),
            width: Double(hit.maxX - hit.minX + 1) / Double(width),
            height: Double(hit.maxY - hit.minY + 1) / Double(height)
        ))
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
