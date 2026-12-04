#if os(iOS)
import SpriteKit
import SwiftUI

struct AlbumStickerPileView: View {
    let statusBarInset: CGFloat

    @EnvironmentObject private var library: SubjectAlbumStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var scene = AlbumStickerPileScene(size: CGSize(width: 1, height: 1))
    @State private var selectedPhoto: SavedSubject?
    @State private var loadedStickers: [CombinedSubjectSticker: AlbumStickerPileScene.Sticker] = [:]

    private var photos: [SavedSubject] {
        library.subjects.sorted {
            if $0.capturedAt == $1.capturedAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.capturedAt > $1.capturedAt
        }
    }

    var body: some View {
        let photos = photos
        let stickers = photos.map { CombinedSubjectSticker(id: $0.id, word: nil) }
        let isPaused = scenePhase != .active || selectedPhoto != nil
        let detectsShakes = !isPaused && !stickers.isEmpty

        GeometryReader { geometry in
            StickerPileCanvas(scene: scene, isPaused: isPaused, detectsShakes: detectsShakes)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .contentShape(Rectangle())
                .onTapGesture { location in
                    guard let id = scene.sticker(at: location) else { return }
                    selectedPhoto = library.subject(id)
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel("贴纸桶")
                .accessibilityAction(named: Text("摇动贴纸桶")) {
                    scene.applyShake(DeviceShake(direction: CGVector(dx: -1, dy: 0.25), strength: 0.65))
                }
                .accessibilityChildren {
                    ForEach(photos) { photo in
                        Button(photo.recognizedWord ?? "查看照片") { selectedPhoto = library.subject(photo.id) }
                    }
                }
        }
        .padding(.top, statusBarInset)
        .ignoresSafeArea(.container, edges: [.top, .bottom])
        .background {
            LinearGradient(colors: [Color(red: 0.97, green: 0.96, blue: 0.94),
                                    Color(red: 0.96, green: 0.94, blue: 0.91)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .overlay {
            if stickers.isEmpty {
                ContentUnavailableView("暂无图片", systemImage: "photo.on.rectangle")
            }
        }
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            if #available(iOS 26.0, *) {
                ToolbarItem(placement: .principal) { title }
                    .sharedBackgroundVisibility(.hidden)
            } else {
                ToolbarItem(placement: .principal) { title }
            }
        }
        .task(id: stickers) {
            await loadStickers(stickers)
        }
        .onChange(of: reduceMotion, initial: true) {
            scene.setReduceMotion(reduceMotion)
        }
        .sheet(item: $selectedPhoto) { photo in
            SubjectDetailView(id: photo.id)
        }
    }

    private var title: some View {
        Text(HomeDestination.stickerBucket.title)
            .font(.headline)
            .foregroundStyle(Color(red: 0.20, green: 0.17, blue: 0.14))
            .accessibilityAddTraits(.isHeader)
            .allowsHitTesting(false)
    }

    private func loadStickers(_ entries: [CombinedSubjectSticker]) async {
        var updatedStickers: [CombinedSubjectSticker: AlbumStickerPileScene.Sticker] = [:]
        var stickers: [AlbumStickerPileScene.Sticker] = []
        for entry in entries {
            let sticker: AlbumStickerPileScene.Sticker
            if let cached = loadedStickers[entry] {
                sticker = cached
            } else {
                sticker = await loadSticker(entry)
            }
            guard !Task.isCancelled else { return }
            if sticker.texture != nil { updatedStickers[entry] = sticker }
            stickers.append(sticker)
        }
        guard !Task.isCancelled else { return }
        loadedStickers = updatedStickers
        scene.setStickers(stickers)
    }

    private func loadSticker(_ entry: CombinedSubjectSticker) async -> AlbumStickerPileScene.Sticker {
        guard let image = await entry.image(from: library), !Task.isCancelled else {
            return .init(id: entry.id, texture: nil, collisionShape: nil)
        }
        let collisionShape = await Task.detached(priority: .userInitiated) {
            AlbumStickerPileScene.CollisionShape.measure(from: image)
        }.value
        return .init(id: entry.id, texture: SKTexture(cgImage: image), collisionShape: collisionShape)
    }
}

private struct StickerPileCanvas: UIViewRepresentable {
    let scene: AlbumStickerPileScene
    let isPaused: Bool
    let detectsShakes: Bool

    func makeUIView(context: Context) -> StickerPileSKView {
        let view = StickerPileSKView(frame: .zero)
        view.allowsTransparency = true
        view.backgroundColor = .clear
        view.presentScene(scene)
        return view
    }

    func updateUIView(_ view: StickerPileSKView, context: Context) {
        view.isPaused = isPaused
        view.setDetectsShakes(detectsShakes)
    }

    static func dismantleUIView(_ view: StickerPileSKView, coordinator: ()) {
        view.setDetectsShakes(false)
        view.presentScene(nil)
    }
}
#endif
