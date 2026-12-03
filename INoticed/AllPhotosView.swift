#if os(iOS)
import SwiftUI

struct AllPhotosView: View {
    private enum Mode {
        case photos, stickers
    }

    @EnvironmentObject private var library: SubjectAlbumStore
    @AppStorage("album.stickerWall.arrangement") private var savedArrangement = Data()
    @State private var mode: Mode = .photos
    @State private var arrangement = StickerWallArrangement()
    @State private var selectedPhoto: SavedSubject?
    @State private var lastMove: StickerMove?

    private let paper = Color(red: 247.0 / 255, green: 245.0 / 255, blue: 242.0 / 255)

    var body: some View {
        let photos = library.subjects.sorted {
            if $0.capturedAt == $1.capturedAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.capturedAt > $1.capturedAt
        }

        VStack(spacing: 0) {
            Picker("查看方式", selection: $mode) {
                Text("全部图片").tag(Mode.photos)
                Text("贴纸墙").tag(Mode.stickers)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 464)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)

            if mode == .photos {
                PhotoWallView(photos: photos)
            } else {
                Text("长按揭起贴纸，拖动后松手贴下")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 8)

                StickerWallView(
                    photos: photos,
                    arrangement: arrangement,
                    library: library,
                    onOpen: { selectedPhoto = $0 },
                    onMove: move
                )
                .overlay(alignment: .bottom) {
                    if let lastMove {
                        Button {
                            arrangement.positions[lastMove.id] = lastMove.previous
                            persist()
                            self.lastMove = nil
                        } label: {
                            Label("撤销移动", systemImage: "arrow.uturn.backward")
                                .font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 16)
                                .frame(minHeight: 44)
                                .background(.regularMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .padding(.bottom, 12)
                    }
                }
            }
        }
        .background((mode == .stickers ? paper : AlbumsView.paper).ignoresSafeArea())
        .onChange(of: photos.map(\.id), initial: true) { _, ids in
            if let stored = try? JSONDecoder().decode(StickerWallArrangement.self, from: savedArrangement) {
                arrangement = stored
            }
            if arrangement.include(ids) { persist() }
        }
        .task(id: lastMove) {
            guard lastMove != nil else { return }
            do {
                try await Task.sleep(for: .seconds(6))
                lastMove = nil
            } catch {
                // A newer move or leaving the page cancels this timer.
            }
        }
        .sheet(item: $selectedPhoto) { photo in
            SubjectDetailView(id: photo.id)
        }
    }

    private func move(_ id: UUID, _ x: Double, _ y: Double) {
        guard let previous = arrangement.positions[id] else { return }
        let layer = arrangement.frontLayer + 1
        arrangement.positions[id] = .init(x: x, y: y, layer: layer)
        persist()
        lastMove = StickerMove(id: id, previous: previous)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(arrangement) {
            savedArrangement = data
        }
    }

    private struct StickerMove: Equatable {
        let id: UUID
        let previous: StickerWallArrangement.Position
    }
}

struct StickerWallArrangement: Codable, Equatable {
    struct Position: Codable, Equatable {
        var x: Double
        var y: Double
        var layer: Int
    }

    var positions: [UUID: Position] = [:]
    private var nextSlot = 0

    var frontLayer: Int { positions.values.map(\.layer).max() ?? 0 }

    mutating func include(_ ids: [UUID]) -> Bool {
        let missing = ids.filter { positions[$0] == nil }
        guard !missing.isEmpty else { return false }

        // Offer the next unoccupied space without moving stickers already on the wall.
        let moved = positions.values.filter { $0.layer > 0 }
        for id in missing {
            var position = nextPosition()
            while moved.contains(where: { abs($0.y - position.y) < 132 && abs($0.x - position.x) < 0.38 }) {
                position = nextPosition()
            }
            positions[id] = position
        }
        return true
    }

    private mutating func nextPosition() -> Position {
        let row = nextSlot / 2
        let left = nextSlot.isMultiple(of: 2)
        let stagger = row.isMultiple(of: 2) ? 0.025 : -0.025
        nextSlot += 1
        return Position(x: (left ? 0.27 : 0.73) + stagger,
                        y: Double(row) * 150 + (left ? 83 : 99),
                        layer: 0)
    }
}
#endif
