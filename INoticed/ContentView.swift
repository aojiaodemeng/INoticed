import SwiftUI

struct ContentView: View {
    private enum Tab: CaseIterable {
        case discover
        case albums
        case companion
        case profile

        var title: LocalizedStringKey {
            switch self {
            case .discover: "发现"
            case .albums: "图册"
            case .companion: "陪练"
            case .profile: "我的"
            }
        }

        var icon: Image {
            switch self {
            case .discover: Image(systemName: "camera")
            case .albums: Image("TabGallery")
            case .companion: Image("TabAI")
            case .profile: Image("TabPerson")
            }
        }
    }

    @State private var selectedTab: Tab = .discover

    var body: some View {
        Group {
            if #available(iOS 18.0, macOS 15.0, visionOS 2.0, *) {
                TabView(selection: $selectedTab) {
                    ForEach(Tab.allCases, id: \.self) { tab in
                        SwiftUI.Tab(value: tab) {
                            page(for: tab)
                        } label: {
                            tab.icon
                        }
                        .accessibilityLabel(tab.title)
                    }
                }
            } else {
                TabView(selection: $selectedTab) {
                    ForEach(Tab.allCases, id: \.self) { tab in
                        page(for: tab)
                            .tabItem {
                                tab.icon
                                    .accessibilityLabel(tab.title)
                            }
                            .tag(tab)
                    }
                }
            }
        }
        .tint(Color(red: 71.0 / 255, green: 105.0 / 255, blue: 85.0 / 255))
    }

    private func page(for tab: Tab) -> some View {
        NavigationStack {
            switch tab {
            case .discover:
                DiscoverView(isSelected: selectedTab == .discover)
                    #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                    #endif
            case .albums:
                AlbumsView()
                    #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                    #endif
            case .companion:
                Text("AI 陪练")
                    .navigationTitle("AI 陪练")
            case .profile:
                ProfileView()
                    #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                    #endif
            }
        }
        .tint(DiscoverView.accent)
    }
}
