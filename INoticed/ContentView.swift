import SwiftUI

struct ContentView: View {
    var body: some View {
        TabView {
            NavigationStack {
                DiscoverView(scenes: DiscoverView.sampleScenes)
                    #if os(iOS)
                    .toolbar(.hidden, for: .navigationBar)
                    #endif
            }
            .tabItem {
                Label("发现", systemImage: "camera")
            }

            NavigationStack {
                Text("AI 陪练")
                    .navigationTitle("AI 陪练")
            }
            .tabItem {
                Label("陪练", systemImage: "bubble.left.and.bubble.right")
            }

            NavigationStack {
                Text("关于 I Noticed")
                    .navigationTitle("我的")
            }
            .tabItem {
                Label("我的", systemImage: "person.crop.circle")
            }
        }
        .tint(DiscoverView.accent)
    }
}
