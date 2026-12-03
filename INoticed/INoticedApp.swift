//
//  INoticedApp.swift
//  INoticed
//
//  Created by 陈欣伊 on 2026/12/2.
//

import SwiftUI

@main
struct INoticedApp: App {
    @StateObject private var album = SubjectAlbumStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(album)
                .task { await album.load() }
        }
    }
}
