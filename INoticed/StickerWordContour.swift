import CoreGraphics
import CoreText

nonisolated enum StickerWordContour {
    static func path(for frame: CTFrame, size: CGSize, sampleWidth: Int) -> CGPath? {
        let width = Int(ceil(size.width))
        let height = Int(ceil(size.height))
        let rowBytes = width * 4
        var pixels = [UInt8](repeating: 0, count: rowBytes * height)
        let didDraw = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let mask = CGContext(
                data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: rowBytes, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            CTFrameDraw(frame, mask)
            return true
        }
        guard didDraw else { return nil }

        // 沿实际字形采样上下边缘，曲线跨过空格，形成一张连续的贴纸。
        var upper: [CGPoint] = []
        var lower: [CGPoint] = []
        for start in stride(from: 0, to: width, by: sampleWidth) {
            let end = min(start + sampleWidth, width)
            var top = height
            var bottom = -1
            for row in 0..<height {
                let offset = row * rowBytes
                guard (start..<end).contains(where: { pixels[offset + $0 * 4 + 3] >= 64 }) else { continue }
                top = min(top, row)
                bottom = row
            }
            guard bottom >= 0 else { continue }
            let x = CGFloat(start + end) / 2
            upper.append(CGPoint(x: x, y: CGFloat(height - top)))
            lower.append(CGPoint(x: x, y: CGFloat(height - bottom - 1)))
        }
        guard let first = upper.first, let last = lower.last else { return nil }

        let path = CGMutablePath()
        path.move(to: first)
        addCurve(through: upper, to: path)
        path.addLine(to: last)
        addCurve(through: Array(lower.reversed()), to: path)
        path.closeSubpath()
        return path
    }

    private static func addCurve(through points: [CGPoint], to path: CGMutablePath) {
        for (control, next) in zip(points.dropFirst(), points.dropFirst(2)) {
            let midpoint = CGPoint(x: (control.x + next.x) / 2, y: (control.y + next.y) / 2)
            path.addQuadCurve(to: midpoint, control: control)
        }
        if let last = points.last { path.addLine(to: last) }
    }
}
