import SwiftUI

struct PhotoWallView: View {
    let photos: [SavedSubject]
    @State private var selectedPhoto: SavedSubject?

    private let columns = [
        GridItem(.flexible(), spacing: 30),
        GridItem(.flexible())
    ]

    var body: some View {
        ScrollView {
            wall
        }
        .background(AlbumsView.paper.ignoresSafeArea())
        #if os(iOS)
        .sheet(item: $selectedPhoto) { photo in
            SubjectDetailView(id: photo.id)
        }
        #endif
    }

    private var wall: some View {
        LazyVGrid(columns: columns, alignment: .center, spacing: 24) {
            ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                #if os(iOS)
                Button {
                    selectedPhoto = photo
                } label: {
                    wallPhoto(photo, index: index)
                }
                .buttonStyle(.plain)
                #else
                wallPhoto(photo, index: index)
                #endif
            }
        }
        .frame(maxWidth: 510)
        .padding(.horizontal, 25)
        .padding(.vertical, 22)
        .frame(maxWidth: .infinity)
    }

    private func wallPhoto(_ photo: SavedSubject, index: Int) -> some View {
        Color.clear
            .aspectRatio(4.0 / 5.0, contentMode: .fit)
            .overlay {
                StoredSubjectImage(id: photo.id, thumbnail: true)
                    .scaledToFit()
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(DiscoverView.paper)
            .clipShape(.rect(cornerRadius: 13))
            .overlay {
                RoundedRectangle(cornerRadius: 13)
                    .strokeBorder(.white, lineWidth: 3)
            }
            .rotationEffect(.degrees(tilt(for: photo.id.uuidString)))
            .shadow(color: .black.opacity(0.11), radius: 5, y: 3)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(photo.word ?? "第 \(index + 1) 张图片")
            .accessibilityAddTraits(.isImage)
    }

    private func tilt(for id: String) -> Double {
        // 用图片标识生成稳定的倾角，滚动和重新布局时保持原位。
        let seed = id.utf8.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1) }
        let magnitude = 3 + Double(seed % 46) / 10
        return ((seed >> 5) & 1) == 0 ? -magnitude : magnitude
    }
}
