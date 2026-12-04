import SwiftUI

enum HomeDestination: CaseIterable, Hashable {
    case companion
    case stickerBucket
    case albums
    case profile

    var title: LocalizedStringKey {
        switch self {
        case .companion: "陪聊"
        case .stickerBucket:
            #if os(iOS)
            "贴纸桶"
            #else
            "全部图片"
            #endif
        case .albums: "图册"
        case .profile: "个人"
        }
    }

    var icon: Image {
        switch self {
        case .companion: Image("TabAI")
        case .stickerBucket: Image(systemName: "basket")
        case .albums: Image("TabGallery")
        case .profile: Image("TabPerson")
        }
    }
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("home.decoration") private var homeDecoration = HomeDecoration.original
    @Namespace private var homeTransition
    @State private var isDecorationPanelPresented = false
    @State private var editingLanguage: ProfileLanguagePreference?
    @State private var languageSheetOffset: CGFloat = 0

    var body: some View {
        navigationContainer
            .allowsHitTesting(editingLanguage == nil)
            .accessibilityHidden(editingLanguage != nil)
            .overlay {
                if editingLanguage != nil {
                    Color.black.opacity(0.3 * (1 - min(languageSheetOffset / 220, 0.85)))
                        .ignoresSafeArea()
                        .onTapGesture(perform: dismissLanguageSheet)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
            .overlay(alignment: .bottom) {
                if let editingLanguage {
                    ProfileLanguageSheet(
                        preference: editingLanguage,
                        dragOffset: $languageSheetOffset,
                        onDismiss: dismissLanguageSheet
                    )
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
    }

    private func presentLanguageSheet(_ preference: ProfileLanguagePreference) {
        languageSheetOffset = 0
        withAnimation(reduceMotion ? .easeOut(duration: 0.16) : .spring(duration: 0.44, bounce: 0.04)) {
            editingLanguage = preference
        }
    }

    private func dismissLanguageSheet() {
        withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.24)) {
            editingLanguage = nil
        }
    }

    private var navigationContainer: some View {
        GeometryReader { window in
            navigation(homeTopInset: window.safeAreaInsets.top)
                .allowsHitTesting(!isDecorationPanelPresented)
                .accessibilityHidden(isDecorationPanelPresented)
                .overlay {
                    decorationOverlay(
                        topInset: window.safeAreaInsets.top,
                        height: (window.size.height + window.safeAreaInsets.top + window.safeAreaInsets.bottom) / 2
                    )
                }
        }
    }

    private func decorationOverlay(topInset: CGFloat, height: CGFloat) -> some View {
        ZStack(alignment: .top) {
            if isDecorationPanelPresented {
                Color.black.opacity(0.24)
                    .onTapGesture { setDecorationPanelPresented(false) }
                    .accessibilityHidden(true)
                    .transition(.opacity)

                HomeDecorationPanel(selection: $homeDecoration) {
                    setDecorationPanelPresented(false)
                }
                .padding(.top, topInset)
                .frame(height: height, alignment: .top)
                .frame(maxWidth: .infinity)
                .background {
                    UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26)
                        .fill(HomeDecorationPanel.surface)
                        .shadow(color: .black.opacity(0.12), radius: 16, y: 5)
                }
                .contentShape(Rectangle())
                .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .ignoresSafeArea(.container)
    }

    private func setDecorationPanelPresented(_ presented: Bool) {
        withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.28)) {
            isDecorationPanelPresented = presented
        }
    }

    private func navigation(homeTopInset: CGFloat) -> some View {
        NavigationStack {
            DiscoverView(homeTransition: homeTransition, topInset: homeTopInset, backgroundColor: homeDecoration.color)
                #if !os(iOS)
                .overlay(alignment: .topLeading) {
                    decorationButton.padding(16)
                }
                #endif
                .navigationTitle("首页")
                #if os(iOS)
                // Keep the bar's height stable while a child zooms in from the home screen.
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
                    if #available(iOS 26.0, *) {
                        ToolbarItem(placement: .topBarLeading) {
                            decorationButton
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarLeading) {
                            decorationButton
                        }
                    }
                    ToolbarItem(placement: .principal) {
                        Color.clear
                            .frame(width: 1, height: 1)
                            .accessibilityHidden(true)
                    }
                }
                #endif
                .navigationDestination(for: HomeDestination.self) { destination in
                    #if os(iOS) || os(visionOS)
                    if #available(iOS 18.0, visionOS 2.0, *), !reduceMotion {
                        page(for: destination, statusBarInset: homeTopInset)
                            .navigationTransition(.zoom(sourceID: destination, in: homeTransition))
                    } else {
                        page(for: destination, statusBarInset: homeTopInset)
                    }
                    #else
                    page(for: destination, statusBarInset: homeTopInset)
                    #endif
                }
        }
        .tint(DiscoverView.accent)
    }

    private var decorationButton: some View {
        Button {
            setDecorationPanelPresented(true)
        } label: {
            DiscoverView.controlSurface(DiscoverView.controlIcon(Image(systemName: "paintpalette")), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("装扮中心")
    }

    @ViewBuilder
    private func page(for destination: HomeDestination, statusBarInset: CGFloat) -> some View {
        switch destination {
        case .companion:
            AvatarRotationDemoView()
                .navigationTitle("3D 角色演示")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                #endif
        case .stickerBucket:
            #if os(iOS)
            AlbumStickerPileView(statusBarInset: statusBarInset)
                .navigationTitle(destination.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
            #else
            PhotoGridView(category: nil)
                .navigationTitle(destination.title)
            #endif
        case .albums:
            AlbumsView()
        case .profile:
            ProfileView(selectLanguage: presentLanguageSheet)
                .navigationTitle(destination.title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                #endif
        }
    }
}
