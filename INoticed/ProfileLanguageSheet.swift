import SwiftUI

enum ProfileLanguagePreference: CaseIterable, Hashable {
    case native
    case learning

    var title: LocalizedStringKey {
        switch self {
        case .native: "母语"
        case .learning: "学习语言"
        }
    }
}

enum ProfileLanguage: String, CaseIterable {
    case simplifiedChinese = "zh-Hans"
    case english = "en"

    var title: LocalizedStringKey {
        switch self {
        case .simplifiedChinese: "简体中文"
        case .english: "英文"
        }
    }
}

struct ProfileLanguages: DynamicProperty {
    @AppStorage("profile.nativeLanguage") private var native = ProfileLanguage.simplifiedChinese
    @AppStorage("profile.learningLanguage") private var learning = ProfileLanguage.english

    subscript(preference: ProfileLanguagePreference) -> ProfileLanguage {
        get {
            switch preference {
            case .native: native
            case .learning: learning
            }
        }
        nonmutating set {
            switch preference {
            case .native: native = newValue
            case .learning: learning = newValue
            }
        }
    }
}

struct ProfileLanguageSheet: View {
    let preference: ProfileLanguagePreference
    @Binding var dragOffset: CGFloat
    let onDismiss: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState private var titleIsFocused: Bool
    private var languages = ProfileLanguages()

    init(preference: ProfileLanguagePreference, dragOffset: Binding<CGFloat>, onDismiss: @escaping () -> Void) {
        self.preference = preference
        self._dragOffset = dragOffset
        self.onDismiss = onDismiss
    }

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 36, height: 5)
                .padding(.top, 10)
                .padding(.bottom, 14)
                .accessibilityHidden(true)

            ViewThatFits(in: .vertical) {
                options
                ScrollView { options }
            }
        }
        .padding(.bottom, 16)
        .frame(maxWidth: 560)
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                .fill(colorScheme == .dark ? Color(red: 0.16, green: 0.18, blue: 0.21) : .white)
                .shadow(color: .black.opacity(0.12), radius: 16, y: -4)
                .ignoresSafeArea(edges: .bottom)
        }
        .contentShape(Rectangle())
        .offset(y: dragOffset)
        .simultaneousGesture(dismissDrag)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, onDismiss)
        #if os(macOS)
        .onExitCommand(perform: onDismiss)
        #endif
        .onAppear { titleIsFocused = true }
    }

    private var options: some View {
        VStack(spacing: 0) {
            Text(preference.title)
                .font(.headline)
                .padding(.bottom, 10)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleIsFocused)

            option(.simplifiedChinese)
            Divider()
                .padding(.horizontal, 20)
            option(.english)
        }
    }

    private func option(_ language: ProfileLanguage) -> some View {
        let isSelected = languages[preference] == language

        return Button {
            languages[preference] = language
            onDismiss()
        } label: {
            HStack(spacing: 12) {
                Text(language.title)
                    .font(.body)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)

                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(isSelected ? DiscoverView.accent : Color.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 12, coordinateSpace: .global)
            .onChanged { value in
                guard !reduceMotion else { return }
                let distance = value.translation.height
                dragOffset = distance > abs(value.translation.width) ? distance : 0
            }
            .onEnded { value in
                let distance = value.translation.height
                let isDownward = distance > abs(value.translation.width)
                let crossedThreshold = distance > 72 || (distance > 20 && value.predictedEndTranslation.height > 120)
                if isDownward && crossedThreshold {
                    onDismiss()
                } else {
                    withAnimation(.spring(duration: 0.34, bounce: 0.05)) {
                        dragOffset = 0
                    }
                }
            }
    }
}
