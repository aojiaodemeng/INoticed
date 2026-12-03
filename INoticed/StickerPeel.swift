import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

struct StickerPeelDrag {
    private let outward: CGVector
    private var detachTranslation: CGSize?

    let angle: CGFloat
    private(set) var curl: CGFloat = 0
    private(set) var offset: CGSize = .zero
    var isDetached: Bool { detachTranslation != nil }

    init?(translation: CGSize) {
        let distance = hypot(translation.width, translation.height)
        guard distance > 0 else { return nil }
        outward = CGVector(dx: -translation.width / distance, dy: -translation.height / distance)
        angle = atan2(outward.dy, -outward.dx)
    }

    mutating func update(translation: CGSize, stickerSize: CGSize) {
        if detachTranslation == nil {
            let peelDistance = max(1, hypot(stickerSize.width * outward.dx, stickerSize.height * outward.dy) * 0.55)
            let inward = -(translation.width * outward.dx + translation.height * outward.dy)
            let progress = min(1, max(0, inward / peelDistance))
            curl = 0.18 + 0.34 * progress
            guard inward >= peelDistance else { return }
            let fraction = peelDistance / inward
            detachTranslation = CGSize(width: translation.width * fraction, height: translation.height * fraction)
        }

        if let detachTranslation {
            offset = CGSize(width: translation.width - detachTranslation.width,
                            height: translation.height - detachTranslation.height)
        }
    }
}

struct StickerPeelArtwork {
    private static let context = CIContext(options: [.cacheIntermediates: false])

    static func clearCaches() {
        context.clearCaches()
    }

    private let original: CGImage
    private let image: CIImage
    private let clear: CIImage
    private let back: CIImage
    private let bounds: CGRect

    init(image: CGImage, bounds: CGRect) {
        let front = CIImage(cgImage: image)
        let clear = CIImage(color: .clear).cropped(to: front.extent)
        self.original = image
        self.image = front
        self.clear = clear
        self.bounds = bounds
        back = CIImage(color: CIColor(red: 0.80, green: 0.77, blue: 0.72))
            .cropped(to: front.extent)
            .applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: front])
    }

    init(thumbnail: CGImage) {
        let sticker = CIImage(cgImage: thumbnail)
        let padding = ceil(max(sticker.extent.width, sticker.extent.height) * 0.12)
        let translated = sticker.transformed(by: CGAffineTransform(translationX: padding, y: padding))
        let canvas = translated.extent.insetBy(dx: -padding, dy: -padding)
        let padded = translated.composited(over: CIImage(color: .clear).cropped(to: canvas))
        if let image = Self.context.createCGImage(padded, from: canvas) {
            self.init(image: image, bounds: translated.extent)
        } else {
            self.init(image: thumbnail, bounds: sticker.extent)
        }
    }

    func stickerSize(fitting side: CGFloat) -> CGSize {
        let scale = side / max(image.extent.width, image.extent.height)
        return CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }

    func frame(curl: CGFloat, angle: CGFloat) -> CGImage {
        guard curl > 0 else { return original }
        let filter = CIFilter.pageCurlWithShadowTransition()
        filter.inputImage = image
        filter.targetImage = clear
        filter.backsideImage = back
        filter.extent = bounds
        filter.angle = Float(angle)
        filter.time = Float(curl)
        filter.radius = Float(max(image.extent.width, image.extent.height) * 25 / 320)
        // Draw the shadow from the result's alpha to avoid exposing the rectangular filter extent.
        filter.shadowAmount = 0
        guard let output = filter.outputImage else { return original }
        return Self.context.createCGImage(output, from: image.extent) ?? original
    }
}

struct StickerPeelImage: View, Animatable {
    let artwork: StickerPeelArtwork
    var curl: CGFloat
    let angle: CGFloat

    var animatableData: CGFloat {
        get { curl }
        set { curl = newValue }
    }

    var body: some View {
        Image(decorative: artwork.frame(curl: curl, angle: angle), scale: 1)
            .resizable()
            .scaledToFit()
    }
}
