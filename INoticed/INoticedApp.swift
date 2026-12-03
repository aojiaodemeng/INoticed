//
//  INoticedApp.swift
//  INoticed
//
//  Created by 陈欣伊 on 2026/12/2.
//

import SwiftUI

#if os(iOS)
import UIKit
#endif

@main
struct INoticedApp: App {
    @StateObject private var album = SubjectAlbumStore()

    #if os(iOS)
    init() {
        UITabBar.appearance().unselectedItemTintColor = .systemGray
    }
    #endif

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(album)
                .task { await album.load() }
        }
    }
}
