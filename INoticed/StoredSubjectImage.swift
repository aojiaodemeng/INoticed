import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

struct StoredSubjectImage: View {
    let id: UUID
    let thumbnail: Bool

    @EnvironmentObject private var album: SubjectAlbumStore
    @State private var image: Image?

    var body: some View {
        Group {
            if let image {
                image.resizable().interpolation(.high)
            } else {
                Color.clear
            }
        }
        .task(id: id) {
            image = nil
            guard let data = await album.imageData(for: id, thumbnail: thumbnail),
                  !Task.isCancelled else { return }
            #if os(macOS)
            image = NSImage(data: data).map { Image(nsImage: $0) }
            #else
            image = UIImage(data: data).map { Image(uiImage: $0) }
            #endif
        }
    }
}
