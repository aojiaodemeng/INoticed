#if os(iOS)
import AVFoundation
import CoreText
import SwiftUI
import UIKit

struct SubjectDetailView: View {
    let id: UUID

    @EnvironmentObject private var album: SubjectAlbumStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    StoredSubjectImage(id: id, thumbnail: false)
                        .scaledToFit()
                        .frame(maxWidth: 300, maxHeight: 275)
                        .padding(.horizontal, 44)
                        .accessibilityLabel("提取出的主体")

                    SubjectWordCard(record: album.subject(id), retry: { album.recognize(id) })
                }
                .frame(maxWidth: 520)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(DiscoverView.paper.ignoresSafeArea())
            .navigationTitle("图片详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(.black)
                    .accessibilityLabel("关闭")
                }
            }
        }
    }
}

struct SubjectWordCard: View {
    let record: SavedSubject?
    let retry: () -> Void

    @State private var speech = AVSpeechSynthesizer()

    private let ink = Color(red: 0.19, green: 0.14, blue: 0.11)

    var body: some View {
        VStack(spacing: 10) {
            if let record, record.recognition == .recognized, let word = record.word {
                SubjectWordSticker(word: word, ink: UIColor(ink))
                    .padding(.horizontal, 4)

                HStack(spacing: 8) {
                    pronunciationButton(for: word)
                    if let meaning = record.meaning {
                        Text(meaning)
                            .font(.title3.weight(.medium))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if record?.recognition == .unrecognized {
                Text("暂未识别到英文词")
                    .font(.headline)
                Button("重新识别", action: retry)
                    .buttonStyle(.bordered)
            } else if record != nil {
                ProgressView("正在识别")
                    .font(.subheadline)
            } else {
                ProgressView("正在存入图册")
                    .font(.subheadline)
            }

            if record != nil {
                Label(record?.category.map { "已归入 · \($0)" } ?? "已存入图册", systemImage: "checkmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.28, green: 0.41, blue: 0.33))
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .foregroundStyle(ink)
        .onDisappear { speech.stopSpeaking(at: .immediate) }
    }

    private func pronunciationButton(for word: String) -> some View {
        Button {
            speak(word)
        } label: {
            Image(systemName: "speaker.wave.2")
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(DiscoverView.paper, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("播放英文发音")
    }

    private func speak(_ word: String) {
        speech.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: word)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.42
        speech.speak(utterance)
    }
}

private struct SubjectWordSticker: UIViewRepresentable {
    let word: String
    let ink: UIColor

    @ScaledMetric(relativeTo: .largeTitle) private var pointSize: CGFloat = 42

    func makeUIView(context: Context) -> StickerWordView {
        let view = StickerWordView()
        view.isOpaque = false
        view.contentMode = .redraw
        view.isAccessibilityElement = true
        view.accessibilityTraits.insert(.header)
        view.accessibilityLanguage = "en-US"
        return view
    }

    func updateUIView(_ view: StickerWordView, context: Context) {
        let systemFont = UIFont.systemFont(ofSize: pointSize, weight: .semibold)
        let font = systemFont.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: pointSize) } ?? systemFont
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        paragraph.lineBreakMode = .byWordWrapping
        let text = NSAttributedString(string: word, attributes: [
            .font: font,
            .foregroundColor: ink,
            .paragraphStyle: paragraph
        ])
        view.update(text, border: max(7, min(13, pointSize * 0.18)))
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: StickerWordView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0 else { return nil }
        return uiView.measuredSize(width: width)
    }
}

private final class StickerWordView: UIView {
    private var framesetter: CTFramesetter?
    private var border: CGFloat = 7
    private var inset: CGFloat { border + 4 }

    func update(_ text: NSAttributedString, border: CGFloat) {
        framesetter = CTFramesetterCreateWithAttributedString(text)
        self.border = border
        accessibilityLabel = text.string
        setNeedsDisplay()
    }

    func measuredSize(width: CGFloat) -> CGSize {
        guard let framesetter, width > inset * 2 else { return CGSize(width: width, height: 0) }
        let size = CTFramesetterSuggestFrameSizeWithConstraints(
            framesetter, CFRange(location: 0, length: 0), nil,
            CGSize(width: width - inset * 2, height: .greatestFiniteMagnitude), nil
        )
        return CGSize(width: width, height: ceil(size.height) + inset * 2 + 1)
    }

    override func draw(_ rect: CGRect) {
        guard let framesetter, let context = UIGraphicsGetCurrentContext() else { return }
        let textBounds = bounds.insetBy(dx: inset, dy: inset)
        guard textBounds.width > 0, textBounds.height > 0 else { return }
        let frame = CTFramesetterCreateFrame(
            framesetter, CFRange(location: 0, length: 0),
            CGPath(rect: textBounds, transform: nil), nil
        )

        context.saveGState()
        context.translateBy(x: 0, y: bounds.height)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity

        if let path = stickerPath(for: frame, size: bounds.size) {
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -0.5), blur: 1.8,
                              color: UIColor.black.withAlphaComponent(0.13).cgColor)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            context.setFillColor(UIColor.white.cgColor)
            context.setStrokeColor(UIColor.white.cgColor)
            context.setLineWidth(border * 2)
            context.setLineJoin(.round)
            context.addPath(path)
            context.drawPath(using: .fillStroke)
            context.endTransparencyLayer()
            context.restoreGState()
        }

        CTFrameDraw(frame, context)
        context.restoreGState()
    }

    private func stickerPath(for frame: CTFrame, size: CGSize) -> CGPath? {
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
        let sampleWidth = 3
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

    private func addCurve(through points: [CGPoint], to path: CGMutablePath) {
        for (control, next) in zip(points.dropFirst(), points.dropFirst(2)) {
            let midpoint = CGPoint(x: (control.x + next.x) / 2, y: (control.y + next.y) / 2)
            path.addQuadCurve(to: midpoint, control: control)
        }
        if let last = points.last { path.addLine(to: last) }
    }
}
#endif
