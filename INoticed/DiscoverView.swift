import SwiftUI

struct DiscoverView: View {
    struct Scene: Identifiable {
        let title: String
        let symbol: String
        let count: Int

        var id: String { title }
    }

    static let accent = Color(red: 167.0 / 255, green: 73.0 / 255, blue: 50.0 / 255)

    // 静态样式稿只展示一个已有词汇的场景。
    static let sampleScenes = [
        Scene(title: "家居家具", symbol: "chair.lounge", count: 1)
    ]

    let scenes: [Scene]

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var wordmarkSize = 58.0

    private let paper = Color(red: 250.0 / 255, green: 243.0 / 255, blue: 233.0 / 255)
    private let surface = Color(red: 1, green: 249.0 / 255, blue: 242.0 / 255)
    private let ink = Color(red: 48.0 / 255, green: 36.0 / 255, blue: 28.0 / 255)
    private let mutedInk = Color(red: 107.0 / 255, green: 86.0 / 255, blue: 74.0 / 255)

    var body: some View {
        ScrollView {
            content
        }
        .background(paper.ignoresSafeArea())
        .foregroundStyle(ink)
    }

    private var content: some View {
        let populatedScenes = scenes.filter { $0.count > 0 }

        return VStack(alignment: .leading, spacing: 0) {
            masthead
                .padding(.bottom, 24)

            VStack(spacing: 12) {
                cover
                captureActions
            }

            if !populatedScenes.isEmpty {
                sceneDirectory(populatedScenes)
                    .padding(.top, 35)
            }
        }
        .frame(maxWidth: 510)
        .padding(.horizontal, 24)
        .padding(.top, 18)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity)
    }

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("I Noticed")
                .font(.system(size: wordmarkSize, weight: .regular, design: .serif))
                .italic()
                .tracking(-2.4)
                .accessibilityAddTraits(.isHeader)

            Text("所见即所学")
                .font(.subheadline)
                .tracking(2.3)
                .foregroundStyle(mutedInk)
                .padding(.top, 3)
        }
    }

    private var cover: some View {
        Color.clear
            .aspectRatio(1.82, contentMode: .fit)
            .background {
                GeometryReader { geometry in
                    Image("DiscoverCover")
                        .resizable()
                        .scaledToFill()
                        .frame(
                            width: geometry.size.width,
                            height: geometry.size.height,
                            alignment: .bottom
                        )
                        .clipped()
                }
                .accessibilityHidden(true)
            }
            .overlay {
                SubjectCorners()
                    .stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.25, lineCap: .round))
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("armchair")
                        .font(.system(.callout, design: .serif, weight: .semibold))
                    Text("扶手椅")
                        .font(.caption2)
                        .foregroundStyle(mutedInk)
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(paper, in: RoundedRectangle(cornerRadius: 8))
                .padding(12)
                .accessibilityElement(children: .combine)
            }
            .clipShape(.rect(cornerRadius: 14))
            .accessibilityElement(children: .contain)
    }

    private var captureActions: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 10))

        return layout {
            Label("拍照学英语", systemImage: "camera.fill")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .padding(.vertical, 15)
                .frame(maxWidth: .infinity, minHeight: 51)
                .background(Self.accent, in: RoundedRectangle(cornerRadius: 12))

            Label("从相册选", systemImage: "photo")
                .font(.subheadline.weight(.medium))
                .padding(.horizontal, 13)
                .padding(.vertical, 15)
                .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 51)
                .background(surface, in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(ink.opacity(0.10))
                }
        }
    }

    private func sceneDirectory(_ scenes: [Scene]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("场景分类")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(mutedInk)
                .accessibilityAddTraits(.isHeader)

            ForEach(scenes) { scene in
                sceneCard(scene)
            }
        }
    }

    private func sceneCard(_ scene: Scene) -> some View {
        HStack(spacing: 9) {
            Image(systemName: scene.symbol)
                .font(.body.weight(.medium))
                .foregroundStyle(Self.accent)
                .frame(width: 32, height: 32)
                .background(Self.accent.opacity(0.09), in: Circle())
                .accessibilityHidden(true)

            Text(scene.title)
                .font(.subheadline.weight(.semibold))

            Text("\(scene.count) 个词")
                .font(.caption.monospacedDigit())
                .foregroundStyle(mutedInk)
                .padding(.leading, 8)
        }
        .padding(.leading, 8)
        .padding(.trailing, 16)
        .padding(.vertical, 8)
        .background(Self.accent.opacity(0.065), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(scene.title)，\(scene.count) 个词")
    }
}

private struct SubjectCorners: Shape {
    func path(in rect: CGRect) -> Path {
        let left = rect.width * 0.36
        let right = rect.width * 0.89
        let top = rect.height * 0.075
        let bottom = rect.height * 0.91
        let length: CGFloat = 12

        return Path { path in
            for (x, horizontal) in [(left, length), (right, -length)] {
                for (y, vertical) in [(top, length), (bottom, -length)] {
                    path.move(to: CGPoint(x: x, y: y + vertical))
                    path.addLine(to: CGPoint(x: x, y: y))
                    path.addLine(to: CGPoint(x: x + horizontal, y: y))
                }
            }
        }
    }
}
