import SwiftUI

struct PhotoGridView: View {
    let category: String?

    @EnvironmentObject private var library: SubjectAlbumStore
    #if os(iOS)
    @State private var selectedPhoto: SavedSubject?
    #endif

    private let columns = [
        GridItem(.flexible(), spacing: 16),
        GridItem(.flexible())
    ]

    private var photos: [SavedSubject] {
        library.subjects
            .filter { category == nil || $0.category == category }
            .sorted {
                if $0.capturedAt == $1.capturedAt { return $0.id.uuidString < $1.id.uuidString }
                return $0.capturedAt > $1.capturedAt
            }
    }

    var body: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 16) {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    #if os(iOS)
                    Button {
                        selectedPhoto = photo
                    } label: {
                        thumbnail(photo, index: index)
                    }
                    .buttonStyle(.plain)
                    #else
                    thumbnail(photo, index: index)
                    #endif
                }
            }
            .frame(maxWidth: 510)
            .padding(22)
            .frame(maxWidth: .infinity)
        }
        .background(AlbumsView.paper.ignoresSafeArea())
        #if os(iOS)
        .sheet(item: $selectedPhoto) { photo in
            SubjectDetailView(id: photo.id)
        }
        #endif
    }

    private func thumbnail(_ photo: SavedSubject, index: Int) -> some View {
        RoundedRectangle(cornerRadius: 12)
            .fill(.white.opacity(0.7))
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                StoredSubjectImage(id: photo.id, thumbnail: true)
                    .scaledToFit()
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .contentShape(RoundedRectangle(cornerRadius: 12))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(photo.word ?? "第 \(index + 1) 张图片")
            .accessibilityAddTraits(.isImage)
    }
}
