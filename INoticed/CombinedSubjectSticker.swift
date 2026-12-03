import SwiftUI

nonisolated struct CombinedSubjectSticker: Hashable, Sendable {
    let id: UUID
    let word: String?

    init(_ photo: SavedSubject) {
        self.init(id: photo.id, word: photo.recognizedWord)
    }

    init(id: UUID, word: String?) {
        self.id = id
        self.word = word
    }

    @MainActor
    func image(from album: SubjectAlbumStore, resolution: CombinedStickerArtwork.Resolution = .thumbnail) async -> CGImage? {
        let prefersThumbnail = resolution == .thumbnail
        for thumbnail in [prefersThumbnail, !prefersThumbnail] {
            guard !Task.isCancelled else { return nil }
            guard let data = await album.imageData(for: id, thumbnail: thumbnail) else { continue }
            guard !Task.isCancelled else { return nil }
            let image = await Task.detached(priority: .userInitiated) {
                CombinedStickerArtwork.render(data: data, word: word, resolution: resolution)
            }.value
            if let image { return Task.isCancelled ? nil : image }
        }
        return nil
    }
}

struct CombinedSubjectStickerImage: View {
    let sticker: CombinedSubjectSticker
    let resolution: CombinedStickerArtwork.Resolution

    @EnvironmentObject private var album: SubjectAlbumStore
    @State private var artwork: CGImage?

    init(_ photo: SavedSubject) {
        self.init(sticker: CombinedSubjectSticker(photo), resolution: .thumbnail)
    }

    init(sticker: CombinedSubjectSticker, resolution: CombinedStickerArtwork.Resolution) {
        self.sticker = sticker
        self.resolution = resolution
    }

    var body: some View {
        Group {
            if let artwork {
                Image(decorative: artwork, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Color.clear
            }
        }
        .task(id: sticker) {
            let image = await sticker.image(from: album, resolution: resolution)
            guard !Task.isCancelled else { return }
            artwork = image
        }
        .accessibilityHidden(resolution == .thumbnail)
    }
}
