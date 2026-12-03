import CoreImage
import CoreImage.CIFilterBuiltins
import SwiftUI

struct StickerPeelDemoView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isTouching = false
    @State private var sample = PeelSample.round
    @State private var touch: PeelTouch?
    @State private var curl: CGFloat = 0
    @State private var angle: CGFloat = -.pi * 0.72
    @State private var offset: CGSize = .zero
    @State private var dragOffset: CGSize = .zero

    private struct PeelTouch {
        let start: CGPoint
        let outward: CGVector
        var didHold = false
        var detachTranslation: CGSize?
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("贴纸卷边")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("按住贴纸边缘，向中心滑动揭起。揭下后拖到新位置，松手贴回。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                paper
                    .aspectRatio(0.94, contentMode: .fit)

                HStack {
                    Picker("贴纸形状", selection: $sample) {
                        ForEach(PeelSample.allCases, id: \.self) { sample in
                            Text(sample.title).tag(sample)
                        }
                    }
                    .pickerStyle(.segmented)

                    Button("复位", action: reset)
                        .font(.subheadline.weight(.semibold))
                        .padding(.leading, 8)
                        .frame(minWidth: 44, minHeight: 44)
                }
            }
            .padding(22)
            .frame(maxWidth: 460)
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("AI 陪练")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .onChange(of: sample) { clear() }
        .onChange(of: isTouching) {
            if !isTouching && touch != nil {
                finishDrag()
            }
        }
        .onDisappear { finishDrag() }
        .task(id: touch?.start) {
            guard let start = touch?.start else { return }
            do {
                try await Task.sleep(for: .milliseconds(250))
            } catch {
                return
            }
            guard let currentTouch = touch, currentTouch.start == start else { return }
            touch?.didHold = true
            angle = atan2(currentTouch.outward.dy, -currentTouch.outward.dx)
            withAnimation(motion) {
                curl = 0.18
            }
        }
    }

    private var paper: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let side = min(size.width, size.height) * 0.65
            let restingCenter = center(in: size, side: side, translation: .zero)
            let lift = touch?.detachTranslation != nil

            ZStack {
                RoundedRectangle(cornerRadius: 22)
                    .fill(Color(red: 0.94, green: 0.93, blue: 0.91))
                RoundedRectangle(cornerRadius: 22)
                    .strokeBorder(.black.opacity(0.07))

                PeelFrame(sample: sample, curl: curl, angle: angle)
                    .shadow(color: .black.opacity(lift ? 0.19 : 0.12),
                            radius: lift ? 10 : 3, x: 0, y: lift ? 8 : 2)
                    .frame(width: side, height: side)
                    .scaleEffect(lift ? 1.03 : 1)
                    .animation(motion, value: lift)
                    .contentShape(PeelOutline(sample: sample), eoFill: true)
                    .gesture(peelGesture(center: restingCenter, side: side, size: size))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(sample.title)贴纸")
                    .accessibilityAction(named: Text("预览卷边")) {
                        angle = -.pi * 0.72
                        withAnimation(motion) {
                            curl = curl > 0 ? 0 : 0.36
                        }
                    }
                    .position(center(in: size, side: side, translation: dragOffset))
            }
            .coordinateSpace(name: "stickerPaper")
            .clipShape(RoundedRectangle(cornerRadius: 22))
        }
    }

    private var motion: Animation? {
        reduceMotion ? nil : .easeOut(duration: 0.22)
    }

    private func center(in size: CGSize, side: CGFloat, translation: CGSize) -> CGPoint {
        let inset = side * 0.43
        return CGPoint(
            x: min(max(inset, size.width / 2 + offset.width + translation.width), size.width - inset),
            y: min(max(inset, size.height / 2 + offset.height + translation.height), size.height - inset)
        )
    }

    private func peelGesture(center: CGPoint, side: CGFloat, size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .named("stickerPaper"))
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                let translation = value.translation
                if touch == nil {
                    guard hypot(translation.width, translation.height) < 10 else { return }
                    let dx = value.startLocation.x - center.x
                    let dy = value.startLocation.y - center.y
                    let distance = hypot(dx, dy)
                    let outward = distance > 12
                        ? CGVector(dx: dx / distance, dy: dy / distance)
                        : CGVector(dx: 0.6, dy: -0.8)
                    touch = PeelTouch(start: value.startLocation, outward: outward)
                }
                guard let touch else { return }
                guard touch.didHold else {
                    if hypot(translation.width, translation.height) >= 10 {
                        self.touch = nil
                    }
                    return
                }
                advancePeel(touch, translation: translation, side: side)
            }
            .onEnded { value in
                if let touch, touch.didHold {
                    advancePeel(touch, translation: value.translation, side: side)
                    if self.touch?.detachTranslation != nil {
                        let destination = self.center(in: size, side: side, translation: dragOffset)
                        offset = CGSize(width: destination.x - size.width / 2, height: destination.y - size.height / 2)
                    }
                }
                finishDrag()
            }
    }

    private func advancePeel(_ touch: PeelTouch, translation: CGSize, side: CGFloat) {
        let detach: CGSize
        if let previousDetach = touch.detachTranslation {
            detach = previousDetach
        } else {
            let bounds = sample.bounds(in: CGRect(x: 0, y: 0, width: side, height: side))
            let peelDistance = hypot(bounds.width * touch.outward.dx, bounds.height * touch.outward.dy) * 0.55
            let inward = -(translation.width * touch.outward.dx + translation.height * touch.outward.dy)
            guard inward >= peelDistance else {
                curl = 0.18 + 0.34 * max(0, inward / peelDistance)
                return
            }
            let fraction = peelDistance / inward
            detach = CGSize(width: translation.width * fraction, height: translation.height * fraction)
            self.touch?.detachTranslation = detach
            curl = 0
        }
        dragOffset = CGSize(width: translation.width - detach.width, height: translation.height - detach.height)
    }

    private func finishDrag() {
        touch = nil
        dragOffset = .zero
        withAnimation(motion) { curl = 0 }
    }

    private func clear() {
        touch = nil
        curl = 0
        offset = .zero
        dragOffset = .zero
    }

    private func reset() {
        withAnimation(motion) { clear() }
    }
}

nonisolated private enum PeelSample: CaseIterable {
    case round
    case capsule
    case ring

    var title: String {
        switch self {
        case .round: "圆形"
        case .capsule: "细长"
        case .ring: "镂空"
        }
    }

    var paper: Color {
        switch self {
        case .round: Color(red: 0.96, green: 0.94, blue: 0.91)
        case .capsule: Color(red: 0.87, green: 0.91, blue: 0.85)
        case .ring: Color(red: 0.96, green: 0.88, blue: 0.76)
        }
    }

    func bounds(in rect: CGRect) -> CGRect {
        rect.insetBy(dx: rect.width * 0.1, dy: rect.height * (self == .capsule ? 0.31 : 0.1))
    }
}

private struct PeelOutline: Shape {
    let sample: PeelSample

    func path(in rect: CGRect) -> Path {
        let bounds = sample.bounds(in: rect)
        var path = Path()
        if sample == .capsule {
            path.addRoundedRect(in: bounds, cornerSize: CGSize(width: bounds.height / 2, height: bounds.height / 2))
        } else {
            path.addEllipse(in: bounds)
            if sample == .ring {
                path.addEllipse(in: bounds.insetBy(dx: bounds.width * 0.27, dy: bounds.height * 0.27))
            }
        }
        return path
    }
}

private struct PeelFrame: View, Animatable {
    let sample: PeelSample
    var curl: CGFloat
    let angle: CGFloat

    var animatableData: CGFloat {
        get { curl }
        set { curl = newValue }
    }

    var body: some View {
        if let image = PeelArtwork.samples[sample]?.frame(curl: curl, angle: angle) {
            Image(decorative: image, scale: 1)
                .resizable()
                .scaledToFit()
        } else {
            PeelOutline(sample: sample)
                .fill(sample.paper, style: FillStyle(eoFill: true))
        }
    }
}

private struct PeelArtwork {
    private static let canvas = CGRect(x: 0, y: 0, width: 320, height: 320)
    private static let context = CIContext(options: [.cacheIntermediates: false])
    private static let transparent = CIImage(color: .clear).cropped(to: canvas)
    static let samples = Dictionary(uniqueKeysWithValues: PeelSample.allCases.compactMap { sample in
        PeelArtwork(sample).map { (sample, $0) }
    })

    private let original: CGImage
    private let image: CIImage
    private let back: CIImage
    private let bounds: CGRect

    private init?(_ sample: PeelSample) {
        let renderer = ImageRenderer(content: Self.front(sample))
        guard let original = renderer.cgImage else { return nil }
        self.original = original
        image = CIImage(cgImage: original)
        bounds = sample.bounds(in: Self.canvas)
        back = CIImage(color: CIColor(red: 0.80, green: 0.77, blue: 0.72))
            .cropped(to: Self.canvas)
            .applyingFilter("CISourceInCompositing", parameters: [kCIInputBackgroundImageKey: image])
    }

    func frame(curl: CGFloat, angle: CGFloat) -> CGImage {
        guard curl > 0 else { return original }
        let filter = CIFilter.pageCurlWithShadowTransition()
        filter.inputImage = image
        filter.targetImage = Self.transparent
        filter.backsideImage = back
        filter.extent = bounds
        filter.angle = Float(angle)
        filter.time = Float(curl)
        filter.radius = 25
        // The filter casts a rectangular shadow. The view shadows the rendered alpha instead.
        filter.shadowAmount = 0
        guard let output = filter.outputImage else { return original }
        return Self.context.createCGImage(output, from: Self.canvas) ?? original
    }

    static func front(_ sample: PeelSample) -> some View {
        let outline = PeelOutline(sample: sample)
        return ZStack {
            outline.fill(sample.paper, style: FillStyle(eoFill: true))
            outline.stroke(.white, lineWidth: 21)
                .mask { outline.fill(style: FillStyle(eoFill: true)) }
            if sample != .ring {
                Canvas { context, size in
                    let origin = CGPoint(x: size.width / 2, y: size.height / 2)
                    let ink = Color(red: 0.67, green: 0.54, blue: 0.43)
                    for x in [-20.0, 20.0] {
                        let eye = CGRect(x: origin.x + x - 5.5, y: origin.y - 10, width: 11, height: 11)
                        context.fill(Path(ellipseIn: eye), with: .color(ink))
                    }
                    let smile = Path { path in
                        path.move(to: CGPoint(x: origin.x - 11, y: origin.y + 10))
                        path.addQuadCurve(to: CGPoint(x: origin.x + 11, y: origin.y + 10),
                                          control: CGPoint(x: origin.x, y: origin.y + 25))
                    }
                    context.stroke(smile, with: .color(ink), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                }
            }
        }
        .frame(width: canvas.width, height: canvas.height)
    }
}
