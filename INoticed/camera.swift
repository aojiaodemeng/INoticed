import SwiftUI

enum HomeDestination: CaseIterable, Hashable {
    case companion
    case albums
    case profile

    var title: LocalizedStringKey {
        switch self {
        case .companion: "陪聊"
        case .albums: "图册"
        case .profile: "个人"
        }
    }

    var icon: Image {
        switch self {
        case .companion: Image("TabAI")
        case .albums: Image("TabGallery")
        case .profile: Image("TabPerson")
        }
    }
}

struct ContentView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var homeTransition

    var body: some View {
        #if os(iOS)
        GeometryReader { window in
            navigation(homeTopInset: window.safeAreaInsets.top)
        }
        #else
        navigation(homeTopInset: 0)
        #endif
    }

    private func navigation(homeTopInset: CGFloat) -> some View {
        NavigationStack {
            DiscoverView(homeTransition: homeTransition, topInset: homeTopInset)
                .navigationTitle("首页")
                #if os(iOS)
                // Keep the bar's height stable while a child zooms in from the home screen.
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                .toolbarBackground(.hidden, for: .navigationBar)
                .toolbar {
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
                        page(for: destination)
                            .navigationTransition(.zoom(sourceID: destination, in: homeTransition))
                    } else {
                        page(for: destination)
                    }
                    #else
                    page(for: destination)
                    #endif
                }
        }
        .tint(DiscoverView.accent)
    }

    @ViewBuilder
    private func page(for destination: HomeDestination) -> some View {
        switch destination {
        case .companion:
            StickerPeelDemoView()
                .navigationTitle(destination.title)
                #if os(iOS)
                .toolbar(.visible, for: .navigationBar)
                #endif
        case .albums:
            AlbumsView()
        case .profile:
            ProfileView()
                .navigationTitle(destination.title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar(.visible, for: .navigationBar)
                #endif
        }
    }
}
