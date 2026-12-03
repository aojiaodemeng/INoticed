import SwiftUI

struct AnimatedProfileAvatar: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var start = Date.now

    var body: some View {
        let isAnimating = !reduceMotion && scenePhase == .active

        TimelineView(.animation(paused: !isAnimating)) { timeline in
            let elapsed = isAnimating ? max(0, timeline.date.timeIntervalSince(start)) : 0
            AvatarFace(elapsed: elapsed)
        }
    }
}

private struct AvatarFace: View {
    let elapsed: TimeInterval

    private static let palette: [SIMD3<Double>] = [
        .init(233, 161, 108), .init(235, 198, 111), .init(167, 198, 144),
        .init(159, 189, 212), .init(197, 169, 212), .init(232, 166, 160)
    ]
    // Each silhouette has nine corresponding points in clockwise order.
    private static let outlines: [[SIMD2<Double>]] = [
        [.init(48, 7), .init(76, 13), .init(91, 41), .init(85, 72), .init(64, 92),
         .init(35, 91), .init(12, 73), .init(8, 40), .init(24, 15)],
        [.init(48, 8), .init(69, 17), .init(83, 39), .init(91, 69), .init(63, 89),
         .init(33, 90), .init(9, 77), .init(16, 48), .init(31, 24)],
        [.init(56, 8), .init(79, 22), .init(92, 45), .init(84, 72), .init(57, 91),
         .init(29, 86), .init(10, 67), .init(9, 42), .init(26, 22)],
        [.init(45, 10), .init(65, 22), .init(87, 29), .init(93, 60), .init(74, 86),
         .init(41, 92), .init(13, 75), .init(9, 44), .init(23, 28)],
        [.init(36, 10), .init(65, 15), .init(72, 35), .init(89, 62), .init(74, 87),
         .init(42, 91), .init(16, 72), .init(9, 42), .init(17, 24)]
    ]
    private static let eyeInk = Color(red: 29.0 / 255, green: 23.0 / 255, blue: 21.0 / 255)

    var body: some View {
        Canvas { context, size in
            var drawing = context
            drawing.scaleBy(x: size.width / 100, y: size.height / 100)
            drawing.fill(outline, with: .color(fill))

            let opening = eyeOpening
            for x: CGFloat in [41, 58] {
                if opening <= 0.12 {
                    let eyelid = Path { path in
                        path.move(to: CGPoint(x: x - 3.3, y: 49.5))
                        path.addQuadCurve(to: CGPoint(x: x + 3.3, y: 49.5),
                                          control: CGPoint(x: x, y: 53.5))
                    }
                    drawing.stroke(eyelid, with: .color(Self.eyeInk),
                                   style: StrokeStyle(lineWidth: 2.15, lineCap: .round))
                } else {
                    let height = 2 * max(1.05, 4.1 * opening)
                    let eye = Path(ellipseIn: CGRect(x: x - 3.15, y: 50 - height / 2,
                                                    width: 6.3, height: height))
                    drawing.fill(eye, with: .color(Self.eyeInk))
                }
            }
        }
    }

    private var fill: Color {
        let segment = AvatarCycleSegment(position: elapsed / 1.45, count: Self.palette.count)
        let rgb = segment.interpolate { Self.palette[$0] } / 255
        return Color(red: rgb.x, green: rgb.y, blue: rgb.z)
    }

    private var outline: Path {
        let segment = AvatarCycleSegment(position: elapsed / 1.8, count: Self.outlines.count)
        let points = Self.outlines[0].indices.map { point in
            segment.interpolate { Self.outlines[$0][point] }
        }

        func point(_ index: Int) -> SIMD2<Double> {
            points[(index + points.count) % points.count]
        }

        func position(_ point: SIMD2<Double>) -> CGPoint {
            CGPoint(x: point.x, y: point.y)
        }

        return Path { path in
            path.move(to: position(point(0)))
            for index in points.indices {
                let previous = point(index - 1)
                let start = point(index)
                let end = point(index + 1)
                let next = point(index + 2)
                path.addCurve(to: position(end),
                              control1: position(start + (end - previous) / 6),
                              control2: position(end - (next - start) / 6))
            }
            path.closeSubpath()
        }
    }

    private var eyeOpening: CGFloat {
        let interval = 5.1
        guard elapsed >= interval else { return 1 }

        let time = elapsed.truncatingRemainder(dividingBy: interval)
        switch time {
        case ..<0.075: return 1 - smoothStep(time / 0.075)
        case ..<0.100: return 0
        case ..<0.225: return smoothStep((time - 0.100) / 0.125)
        default: return 1
        }
    }

    private func smoothStep(_ progress: Double) -> CGFloat {
        CGFloat(progress * progress * (3 - 2 * progress))
    }
}

private struct AvatarCycleSegment {
    private let index: Int
    private let count: Int
    private let weights: SIMD4<Double>

    init(position: Double, count: Int) {
        self.index = Int(position) % count
        self.count = count
        let t = position - position.rounded(.down)
        let square = t * t
        let cube = square * t
        // Catmull–Rom weights carry velocity across changes and the loop boundary.
        weights = SIMD4(-t + 2 * square - cube, 2 - 5 * square + 3 * cube,
                        t + 4 * square - 3 * cube, -square + cube) * 0.5
    }

    func interpolate<Vector: SIMD>(_ sample: (Int) -> Vector) -> Vector where Vector.Scalar == Double {
        let a = sample((index + count - 1) % count) * weights.x
        let b = sample(index) * weights.y
        let c = sample((index + 1) % count) * weights.z
        let d = sample((index + 2) % count) * weights.w
        return (a + b) + (c + d)
    }
}
