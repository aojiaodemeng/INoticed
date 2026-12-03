#if os(iOS)
import SwiftUI
import UIKit

struct HomeStickerWall<Foreground: View>: View {
    let photos: [SavedSubject]
    let onOpen: (SavedSubject) -> Void
    @ViewBuilder let foreground: () -> Foreground

    @AppStorage("home.stickerWall.positions") private var savedPositions = Data()
    @State private var activePhoto: UUID?
    @State private var lastMove: Move?

    private struct Position: Codable, Equatable {
        var x: CGFloat
        var y: CGFloat
        var layer: Int = 0

        func center(in wall: CGRect) -> CGPoint {
            CGPoint(x: wall.minX + x * wall.width, y: wall.minY + y * wall.height)
        }
    }

    private struct Move: Equatable {
        let id: UUID
        let previous: Position?
        let current: Position
    }

    private static var defaultPositions: [Position] {
        [Position(x: 0.63, y: 0.16), Position(x: 0.90, y: 0.19), Position(x: 0.79, y: 0.34)]
    }

    private var storedPositions: [UUID: Position] {
        (try? JSONDecoder().decode([UUID: Position].self, from: savedPositions)) ?? [:]
    }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let side = min(98, size.width * 0.24, size.height * 0.28)
            let wall = CGRect(origin: .zero, size: size).insetBy(dx: side / 2 + 6, dy: side / 2 + 6)
            let initialWall = wall.insetBy(dx: max(0, (size.width - 440) / 2), dy: 0)
            let positions = storedPositions
            let positionsByLayer = photos.enumerated().sorted {
                let first = positions[$0.element.id]?.layer ?? 0
                let second = positions[$1.element.id]?.layer ?? 0
                return first == second ? $0.offset < $1.offset : first < second
            }

            ZStack {
                if side > 16, wall.width > 0, wall.height > 0 {
                    ForEach(Array(positionsByLayer.enumerated()), id: \.element.element.id) { rank, entry in
                        let photo = entry.element
                        let defaultPosition = Self.defaultPositions[entry.offset % Self.defaultPositions.count]
                        let center = positions[photo.id]?.center(in: wall) ?? defaultPosition.center(in: initialWall)
                        HomePhotoSticker(photo: photo, side: side, center: center, wall: wall) {
                            onOpen(photo)
                        } onDrag: { isDragging in
                            if isDragging || activePhoto == photo.id {
                                activePhoto = isDragging ? photo.id : nil
                            }
                        } onMove: { center in
                            move(photo.id, to: center, in: wall)
                        }
                        .zIndex(activePhoto == photo.id ? Double(photos.count + 2) : Double(rank + 1))
                    }
                }

                foreground()
                    .zIndex(Double(photos.count + 1))
            }
            .frame(width: size.width, height: size.height)
            .coordinateSpace(name: "homeStickerWall")
            .accessibilityElement(children: .contain)
            .accessibilityLabel("照片墙")
            .overlay(alignment: .bottom) {
                if let lastMove {
                    Button {
                        var restored = storedPositions
                        restored[lastMove.id] = lastMove.previous
                        persist(restored)
                        self.lastMove = nil
                    } label: {
                        Label("撤销移动", systemImage: "arrow.uturn.backward")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(.regularMaterial, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.bottom, 4)
                }
            }
        }
        .task(id: lastMove) {
            guard lastMove != nil else { return }
            do {
                try await Task.sleep(for: .seconds(6))
                lastMove = nil
            } catch {
                // Leave a newer move's undo button in place.
            }
        }
    }

    private func move(_ id: UUID, to center: CGPoint, in wall: CGRect) {
        var positions = storedPositions
        let position = Position(x: (center.x - wall.minX) / wall.width,
                                y: (center.y - wall.minY) / wall.height,
                                layer: (positions.values.map(\.layer).max() ?? 0) + 1)
        let previous = positions.updateValue(position, forKey: id)
        persist(positions)
        lastMove = Move(id: id, previous: previous, current: position)
    }

    private func persist(_ positions: [UUID: Position]) {
        if let data = try? JSONEncoder().encode(positions) {
            savedPositions = data
        }
    }
}

private struct HomePhotoSticker: View {
    let photo: SavedSubject
    let side: CGFloat
    let center: CGPoint
    let wall: CGRect
    let onOpen: () -> Void
    let onDrag: (Bool) -> Void
    let onMove: (CGPoint) -> Void

    @EnvironmentObject private var album: SubjectAlbumStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var isTouching = false
    @State private var artwork: StickerPeelArtwork?
    @State private var drag: StickerPeelDrag?
    @State private var curl: CGFloat = 0
    @State private var angle: CGFloat = 0

    var body: some View {
        ZStack {
            Color.clear
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if let artwork {
                let lifted = drag?.isDetached == true
                VStack(spacing: 0) {
                    StickerPeelImage(artwork: artwork, curl: curl, angle: angle)
                        .frame(width: side, height: side - 16)
                        .shadow(color: .black.opacity(lifted ? 0.20 : 0.12),
                                radius: lifted ? 6 : 2, y: lifted ? 4 : 1)

                    Text(photo.word ?? "")
                        .font(.system(.caption, design: .serif, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .padding(.horizontal, 4)
                        .background(.thinMaterial, in: Capsule())
                        .opacity(curl > 0 ? 0 : 1)
                }
                .frame(width: side, height: side)
                .contentShape(Rectangle())
                .gesture(peelGesture(stickerSize: artwork.stickerSize(fitting: side - 16))
                    .exclusively(before: TapGesture().onEnded(onOpen)))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([photo.word, photo.meaning].compactMap { $0 }.joined(separator: "，"))
                .accessibilityHint("打开词卡")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { onOpen() }
                .accessibilityAction(named: Text("向左移动")) { place(offset: CGSize(width: -44, height: 0)) }
                .accessibilityAction(named: Text("向右移动")) { place(offset: CGSize(width: 44, height: 0)) }
                .accessibilityAction(named: Text("向上移动")) { place(offset: CGSize(width: 0, height: -44)) }
                .accessibilityAction(named: Text("向下移动")) { place(offset: CGSize(width: 0, height: 44)) }
                .position(destination(offset: drag?.offset ?? .zero))
            }
        }
        .task(id: photo.id) {
            guard let data = await album.imageData(for: photo.id, thumbnail: true),
                  !Task.isCancelled, let image = UIImage(data: data)?.cgImage else { return }
            artwork = StickerPeelArtwork(thumbnail: image)
        }
        .onChange(of: isTouching) {
            if !isTouching, drag != nil { finishDrag() }
        }
        .onDisappear { if drag != nil { finishDrag() } }
    }

    private func peelGesture(stickerSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("homeStickerWall"))
            .updating($isTouching) { _, state, _ in state = true }
            .onChanged { value in
                updateDrag(translation: value.translation, stickerSize: stickerSize)
            }
            .onEnded { value in
                updateDrag(translation: value.translation, stickerSize: stickerSize)
                if let drag, drag.isDetached { place(offset: drag.offset) }
                finishDrag()
            }
    }

    private func updateDrag(translation: CGSize, stickerSize: CGSize) {
        guard var updated = drag ?? StickerPeelDrag(translation: translation) else { return }
        if drag == nil { onDrag(true) }
        updated.update(translation: translation, stickerSize: stickerSize)
        drag = updated
        angle = updated.angle
        curl = updated.curl
    }

    private func finishDrag() {
        drag = nil
        onDrag(false)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) { curl = 0 }
    }

    private func destination(offset: CGSize) -> CGPoint {
        CGPoint(x: min(max(wall.minX, center.x + offset.width), wall.maxX),
                y: min(max(wall.minY, center.y + offset.height), wall.maxY))
    }

    private func place(offset: CGSize) {
        let target = destination(offset: offset)
        if hypot(target.x - center.x, target.y - center.y) >= 2 { onMove(target) }
    }
}
#endif
