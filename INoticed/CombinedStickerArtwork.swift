import CoreGraphics
import CoreText
import Foundation
import ImageIO

#if os(macOS)
import AppKit
private typealias StickerFont = NSFont
#else
import UIKit
private typealias StickerFont = UIFont
#endif

nonisolated enum CombinedStickerArtwork {
    enum Resolution: Sendable {
        case thumbnail
        case detail

        var scale: Int { self == .detail ? 2 : 1 }
    }

    static func render(data: Data, word: String?, resolution: Resolution = .thumbnail) -> CGImage? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 400 * resolution.scale
        ] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let subject = CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        else { return nil }

        return word.map { render(subject: subject, word: $0, resolution: resolution) } ?? subject
    }

    static func render(subject: CGImage, word: String, resolution: Resolution) -> CGImage {
        let scale = CGFloat(resolution.scale)
        let fit = min(352 / CGFloat(subject.width), 306 / CGFloat(subject.height))
        let subjectSize = CGSize(width: max(1, (CGFloat(subject.width) * fit).rounded()) * scale,
                                 height: max(1, (CGFloat(subject.height) * fit).rounded()) * scale)
        guard let label = wordImage(word, subjectSize: subjectSize, scale: scale),
              let combined = join(subject, subjectSize: subjectSize, label: label, scale: resolution.scale)
        else { return subject }
        return combined
    }

    private static func wordImage(_ word: String, subjectSize: CGSize, scale: CGFloat) -> CGImage? {
        let longSide = max(subjectSize.width, subjectSize.height)
        let shortSide = min(subjectSize.width, subjectSize.height)
        let maxWidth = max(subjectSize.width * 0.76, subjectSize.height * 0.48)
        let baseSize = floor(min(60 * scale, max(42 * scale, longSide * 0.125 + shortSide * 0.07)) / scale) * scale
        var font = serifFont(size: baseSize)
        let ink = CGColor(red: 0.19, green: 0.14, blue: 0.11, alpha: 1)
        let colorKey = NSAttributedString.Key(kCTForegroundColorAttributeName as String)

        func width(of line: String) -> CGFloat {
            let text = NSAttributedString(string: line, attributes: [.font: font])
            return CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(text), nil, nil, nil))
        }

        let words = word.split(whereSeparator: \.isWhitespace)
        let singleLine = words.joined(separator: " ")
        var lines = [singleLine]
        var widestLine = width(of: singleLine)
        if widestLine * 0.76 > maxWidth, words.count > 1 {
            for index in 1..<words.count {
                let first = words[..<index].joined(separator: " ")
                let second = words[index...].joined(separator: " ")
                let candidate = max(width(of: first), width(of: second))
                if candidate < widestLine {
                    lines = [first, second]
                    widestLine = candidate
                }
            }
        }

        var pointSize = baseSize
        if lines.count > 1 {
            pointSize = floor(baseSize * 0.86 / scale) * scale
            font = serifFont(size: pointSize)
            widestLine = lines.map { width(of: $0) }.max() ?? 0
        }
        while widestLine > maxWidth, pointSize > scale {
            pointSize = floor(min(pointSize - scale, pointSize * maxWidth / widestLine) / scale) * scale
            font = serifFont(size: max(scale, pointSize))
            widestLine = lines.map { width(of: $0) }.max() ?? 0
        }
        guard pointSize >= scale else { return nil }
        // The saved subject already has a white outline scaled with its long side.
        let border = min(longSide * 0.019, max(4.5 * scale, pointSize * 0.16))
        let inset = border + 4 * scale
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let text = NSAttributedString(string: lines.joined(separator: "\n"), attributes: [
            .font: font, colorKey: ink, .paragraphStyle: paragraph
        ])
        let framesetter = CTFramesetterCreateWithAttributedString(text)
        // Leave room for glyph overhang and round joins at the edge of the contour.
        let textWidth = ceil(widestLine + 8 * scale)
        let measured = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: 0), nil,
            CGSize(width: textWidth, height: .greatestFiniteMagnitude), nil
        )
        let width = Int(ceil(textWidth + inset * 2))
        let height = Int(ceil(measured.height + inset * 2 + 2 * scale))
        guard let context = bitmap(width: width, height: height) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        let frame = CTFramesetterCreateFrame(
            framesetter, CFRange(location: 0, length: 0),
            CGPath(rect: bounds.insetBy(dx: inset, dy: inset), transform: nil), nil
        )
        guard let contour = StickerWordContour.path(for: frame, size: bounds.size, sampleWidth: 3 * Int(scale))
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        context.setLineWidth(border * 2)
        context.setLineJoin(.round)
        context.addPath(contour)
        context.drawPath(using: .fillStroke)
        CTFrameDraw(frame, context)
        guard let bounds = alphaBounds(columns(in: context), height: height, padding: 2 * scale) else { return nil }
        return context.makeImage()?.cropping(to: bounds)
    }

    private static func serifFont(size: CGFloat) -> StickerFont {
        let base = StickerFont.systemFont(ofSize: size, weight: .semibold)
        guard let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
        #if os(macOS)
        return NSFont(descriptor: descriptor, size: size) ?? base
        #else
        return UIFont(descriptor: descriptor, size: size)
        #endif
    }

    private static func join(_ subject: CGImage, subjectSize: CGSize, label: CGImage, scale: Int) -> CGImage? {
        let width = Int(subjectSize.width)
        let height = Int(subjectSize.height)
        let subjectBounds = CGRect(origin: .zero, size: subjectSize)
        guard let subjectMask = bitmap(width: width, height: height),
              let labelMask = bitmap(width: label.width, height: label.height) else { return nil }
        subjectMask.draw(subject, in: subjectBounds)
        labelMask.draw(label, in: CGRect(x: 0, y: 0, width: label.width, height: label.height))
        let subjectColumns = columns(in: subjectMask)
        let labelColumns = columns(in: labelMask)
        let center = width / 2
        let lowest = subjectColumns.compactMap { $0?.upperBound }.max() ?? 0
        guard let anchor = subjectColumns.indices
            .filter({ (subjectColumns[$0]?.upperBound ?? -1) >= lowest - height / 5 })
            .min(by: { abs($0 - center) < abs($1 - center) }) else { return nil }

        // Follow the opaque edges, including subjects whose bottom sits off center.
        let labelX = min(max(center, anchor - label.width / 4), anchor + label.width / 4) - label.width / 2
        let contacts = labelColumns.indices.compactMap { x -> Int? in
            let subjectX = x + labelX
            guard subjectColumns.indices.contains(subjectX),
                  let bottom = subjectColumns[subjectX]?.upperBound,
                  let top = labelColumns[x]?.lowerBound else { return nil }
            return bottom - top
        }.sorted()
        guard let deepestContact = contacts.last else { return nil }
        let contact = max(contacts[(contacts.count - 1) * 9 / 10], deepestContact - 8 * scale)
        let labelY = max(0, contact - min(18 * scale, max(6 * scale, label.height / 5)))

        let padding = 8 * scale
        let left = min(0, labelX)
        let canvasWidth = max(width, labelX + label.width) - left + padding * 2
        let canvasHeight = max(height, labelY + label.height) + padding * 2
        guard let context = bitmap(width: canvasWidth, height: canvasHeight) else { return nil }

        context.interpolationQuality = .high
        context.draw(subject, in: subjectBounds.offsetBy(dx: CGFloat(padding - left),
                                                       dy: CGFloat(canvasHeight - padding - height)))
        let labelRect = CGRect(x: padding + labelX - left, y: canvasHeight - padding - labelY - label.height,
                               width: label.width, height: label.height)
        context.saveGState()
        context.clip(to: CGRect(x: 0, y: 0, width: CGFloat(canvasWidth), height: labelRect.midY))
        let shadowSize = CGFloat(3 * scale)
        context.setShadow(offset: CGSize(width: 0, height: -shadowSize), blur: shadowSize,
                          color: CGColor(gray: 0, alpha: 0.15))
        context.draw(label, in: labelRect)
        context.restoreGState()
        context.draw(label, in: labelRect)
        return context.makeImage()
    }

    private static func bitmap(width: Int, height: Int) -> CGContext? {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)
    }

    private static func columns(in context: CGContext) -> [ClosedRange<Int>?] {
        guard let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return [] }
        return (0..<context.width).map { x in
            let offset = x * 4 + 3
            let rows = 0..<context.height
            let isOpaque = { (row: Int) in pixels[row * context.bytesPerRow + offset] >= 64 }
            guard let top = rows.first(where: isOpaque), let bottom = rows.last(where: isOpaque) else { return nil }
            return top...bottom
        }
    }

    private static func alphaBounds(_ columns: [ClosedRange<Int>?], height: Int, padding: CGFloat) -> CGRect? {
        guard let left = columns.firstIndex(where: { $0 != nil }),
              let right = columns.lastIndex(where: { $0 != nil }),
              let top = columns.compactMap({ $0?.lowerBound }).min(),
              let bottom = columns.compactMap({ $0?.upperBound }).max() else { return nil }
        let rect = CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)
        return rect.insetBy(dx: -padding, dy: -padding)
            .intersection(CGRect(x: 0, y: 0, width: columns.count, height: height))
    }
}
