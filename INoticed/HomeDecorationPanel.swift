import SwiftUI

enum HomeDecoration: String, CaseIterable {
    case original
    case rose
    case sage
    case mist

    var title: LocalizedStringKey {
        switch self {
        case .original: "奶油白"
        case .rose: "杏粉"
        case .sage: "鼠尾草绿"
        case .mist: "雾蓝"
        }
    }

    var color: Color {
        switch self {
        case .original: Color(.sRGB, red: 246.0 / 255, green: 238.0 / 255, blue: 232.0 / 255)
        case .rose: Color(.sRGB, red: 0.96, green: 0.87, blue: 0.84)
        case .sage: Color(.sRGB, red: 0.87, green: 0.91, blue: 0.85)
        case .mist: Color(.sRGB, red: 0.86, green: 0.90, blue: 0.94)
        }
    }
}

struct HomeDecorationPanel: View {
    static let surface = Color(.sRGB, red: 1, green: 0.98, blue: 0.96)
    static let ink = Color(.sRGB, red: 0.20, green: 0.16, blue: 0.13)

    @Binding var selection: HomeDecoration
    let onDismiss: () -> Void

    @AccessibilityFocusState private var titleIsFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header

                VStack(alignment: .leading, spacing: 12) {
                    Text("背景颜色")
                        .font(.subheadline.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 68), spacing: 10, alignment: .top)], spacing: 12) {
                        ForEach(HomeDecoration.allCases, id: \.self) { decoration in
                            swatch(decoration)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 24)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(Self.ink)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDismiss)
        #if os(macOS)
        .onExitCommand(perform: onDismiss)
        #endif
        .onAppear { titleIsFocused = true }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Text("装扮")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleIsFocused)

            Spacer()

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.system(size: 14, weight: .semibold))
                    .frame(width: 44, height: 44)
                    .background(Self.ink.opacity(0.06), in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("关闭装扮")
        }
    }

    private func swatch(_ decoration: HomeDecoration) -> some View {
        let isSelected = selection == decoration
        let shape = RoundedRectangle(cornerRadius: 14)

        return Button {
            selection = decoration
        } label: {
            VStack(spacing: 8) {
                shape
                    .fill(decoration.color)
                    .frame(height: 58)
                    .overlay {
                        shape.strokeBorder(
                            isSelected ? DiscoverView.accent : Self.ink.opacity(0.12),
                            lineWidth: isSelected ? 2 : 1
                        )
                    }
                    .overlay {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(DiscoverView.accent)
                        }
                    }
                    .accessibilityHidden(true)

                Text(decoration.title)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
