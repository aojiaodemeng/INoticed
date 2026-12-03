#if os(iOS)
import SwiftUI
import UIKit

struct StickerWallView: UIViewRepresentable {
    let photos: [SavedSubject]
    let arrangement: StickerWallArrangement
    let library: SubjectAlbumStore
    let onOpen: (SavedSubject) -> Void
    let onMove: (UUID, Double, Double) -> Void

    func makeUIView(context: Context) -> StickerWallSurface {
        StickerWallSurface()
    }

    func updateUIView(_ view: StickerWallSurface, context: Context) {
        view.update(photos: photos, arrangement: arrangement, library: library, onOpen: onOpen, onMove: onMove)
    }

    static func dismantleUIView(_ view: StickerWallSurface, coordinator: ()) {
        view.finishDrag()
    }
}

final class StickerWallSurface: UIView, UICollectionViewDataSource, UICollectionViewDelegate, UIGestureRecognizerDelegate {
    private struct LiftedSticker {
        let id: UUID
        let preview: UIView
        let grabOffset: CGPoint
        var finger: CGPoint
    }

    private let wall = StickerWallLayout()
    private let collection: UICollectionView
    private let stickerReuseIdentifier = "Sticker"
    private var photos: [SavedSubject] = []
    private var library: SubjectAlbumStore?
    private var onOpen: ((SavedSubject) -> Void)?
    private var onMove: ((UUID, Double, Double) -> Void)?
    private var lifted: LiftedSticker?
    private var edgeScroll: CADisplayLink?

    init() {
        collection = UICollectionView(frame: .zero, collectionViewLayout: wall)
        super.init(frame: .zero)
        collection.backgroundColor = .clear
        collection.contentInsetAdjustmentBehavior = .never
        collection.alwaysBounceVertical = true
        collection.register(UICollectionViewCell.self, forCellWithReuseIdentifier: stickerReuseIdentifier)
        collection.dataSource = self
        collection.delegate = self
        addSubview(collection)

        let press = UILongPressGestureRecognizer(target: self, action: #selector(handlePress(_:)))
        press.minimumPressDuration = 0.3
        press.allowableMovement = 10
        press.delegate = self
        collection.addGestureRecognizer(press)
        collection.panGestureRecognizer.require(toFail: press)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        collection.frame = bounds
        updateLiftedPreview()
    }

    func update(
        photos: [SavedSubject],
        arrangement: StickerWallArrangement,
        library: SubjectAlbumStore,
        onOpen: @escaping (SavedSubject) -> Void,
        onMove: @escaping (UUID, Double, Double) -> Void
    ) {
        self.photos = photos
        self.library = library
        self.onOpen = onOpen
        self.onMove = onMove

        let ids = photos.map(\.id)
        let itemsChanged = wall.ids != ids
        if itemsChanged { finishDrag() }
        if itemsChanged || wall.arrangement != arrangement {
            wall.ids = ids
            wall.arrangement = arrangement
            wall.invalidateLayout()
            if itemsChanged { collection.reloadData() }
        }

        for path in collection.indexPathsForVisibleItems {
            if let cell = collection.cellForItem(at: path), photos.indices.contains(path.item) {
                describe(cell, at: path.item)
            }
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        photos.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt path: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: stickerReuseIdentifier, for: path)
        guard let library else {
            cell.contentConfiguration = nil
            return cell
        }

        let id = photos[path.item].id
        let seed = Double(id.uuid.0)
        let angle = (seed.truncatingRemainder(dividingBy: 2) == 0 ? -1.0 : 1.0) * (3 + seed / 64)
        cell.contentConfiguration = UIHostingConfiguration {
            StoredSubjectImage(id: id, thumbnail: true)
                .scaledToFit()
                .padding(8)
                .rotationEffect(.degrees(angle))
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
                .accessibilityHidden(true)
                .environmentObject(library)
        }
        .margins(.all, 0)
        cell.isAccessibilityElement = true
        cell.accessibilityTraits = [.image, .button]
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, willDisplay cell: UICollectionViewCell, forItemAt path: IndexPath) {
        cell.alpha = lifted?.id == photos[path.item].id ? 0 : 1
        describe(cell, at: path.item)
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt path: IndexPath) {
        collectionView.deselectItem(at: path, animated: false)
        guard lifted == nil else { return }
        onOpen?(photos[path.item])
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        topSticker(at: touch.location(in: collection)) != nil
    }

    private func describe(_ cell: UICollectionViewCell, at index: Int) {
        let photo = photos[index]
        cell.accessibilityLabel = photo.word ?? "第 \(index + 1) 张贴纸"
        cell.accessibilityHint = "打开图片详情"
        cell.accessibilityCustomActions = [
            moveAction("向左移动", id: photo.id, dx: -44, dy: 0),
            moveAction("向右移动", id: photo.id, dx: 44, dy: 0),
            moveAction("向上移动", id: photo.id, dx: 0, dy: -44),
            moveAction("向下移动", id: photo.id, dx: 0, dy: 44)
        ]
    }

    private func moveAction(_ title: String, id: UUID, dx: CGFloat, dy: CGFloat) -> UIAccessibilityCustomAction {
        UIAccessibilityCustomAction(name: title) { [weak self] _ in
            guard let self, let position = wall.arrangement.positions[id] else { return false }
            let center = wall.center(for: position)
            let target = wall.constrained(CGPoint(x: center.x + dx, y: center.y + dy))
            place(id, at: target)
            return true
        }
    }

    @objc private func handlePress(_ press: UILongPressGestureRecognizer) {
        let finger = press.location(in: self)
        switch press.state {
        case .began:
            lift(at: finger)
        case .changed:
            guard lifted != nil else { return }
            lifted?.finger = finger
            updateLiftedPreview()
            startEdgeScroll()
        case .ended:
            lifted?.finger = finger
            finishDrag(shouldPlace: true)
        case .cancelled, .failed:
            finishDrag()
        default:
            break
        }
    }

    private func lift(at finger: CGPoint) {
        let point = convert(finger, to: collection)
        guard let hit = topSticker(at: point),
              let cell = collection.cellForItem(at: hit.indexPath),
              let preview = cell.snapshotView(afterScreenUpdates: false) else { return }

        let center = collection.convert(cell.center, to: self)
        preview.frame = CGRect(origin: .zero, size: cell.bounds.size)
        preview.center = center
        preview.isUserInteractionEnabled = false
        preview.accessibilityElementsHidden = true
        addSubview(preview)

        lifted = LiftedSticker(
            id: photos[hit.indexPath.item].id,
            preview: preview,
            grabOffset: CGPoint(x: center.x - finger.x, y: center.y - finger.y),
            finger: finger
        )
        cell.alpha = 0
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        if !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.17) {
                preview.transform = CGAffineTransform(scaleX: 1.09, y: 1.09).rotated(by: -0.04)
            }
        }
    }

    private func topSticker(at point: CGPoint) -> UICollectionViewLayoutAttributes? {
        collection.indexPathsForVisibleItems
            .compactMap { wall.layoutAttributesForItem(at: $0) }
            .filter { $0.frame.contains(point) }
            .max { $0.zIndex < $1.zIndex }
    }

    func finishDrag(shouldPlace: Bool = false) {
        edgeScroll?.invalidate()
        edgeScroll = nil
        guard let lifted else { return }

        if shouldPlace { place(lifted.id, at: targetCenter(for: lifted)) }
        self.lifted = nil
        lifted.preview.removeFromSuperview()
        for cell in collection.visibleCells { cell.alpha = 1 }
    }

    private func place(_ id: UUID, at center: CGPoint) {
        guard let previous = wall.arrangement.positions[id],
              wall.wallFrame.width > 0 else { return }
        let start = wall.center(for: previous)
        guard hypot(center.x - start.x, center.y - start.y) >= 2 else { return }

        let x = Double((center.x - wall.wallFrame.minX) / wall.wallFrame.width)
        let y = Double(center.y)
        wall.arrangement.positions[id] = .init(x: x, y: y, layer: wall.arrangement.frontLayer + 1)
        wall.invalidateLayout()
        collection.layoutIfNeeded()
        onMove?(id, x, y)
    }

    private func targetCenter(for lifted: LiftedSticker) -> CGPoint {
        let point = CGPoint(x: lifted.finger.x + lifted.grabOffset.x, y: lifted.finger.y + lifted.grabOffset.y)
        return wall.constrained(convert(point, to: collection))
    }

    private func updateLiftedPreview() {
        guard let lifted else { return }
        lifted.preview.center = collection.convert(targetCenter(for: lifted), to: self)
    }

    private func startEdgeScroll() {
        guard edgeScroll == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(scrollAtEdge(_:)))
        link.add(to: .main, forMode: .common)
        edgeScroll = link
    }

    @objc private func scrollAtEdge(_ link: CADisplayLink) {
        guard let lifted else { return }
        let band = min(72, bounds.height / 3)
        guard band > 0 else { return }
        let top = max(0, band - lifted.finger.y)
        let bottom = max(0, lifted.finger.y - (bounds.height - band))
        let speed = min(1, max(-1, (bottom - top) / band)) * 360
        guard speed != 0 else { return }

        let duration = link.targetTimestamp - link.timestamp
        let current = collection.contentOffset.y
        let limit = max(0, collection.contentSize.height - collection.bounds.height)
        let next = min(limit, max(0, current + speed * duration))
        guard next != current else { return }
        collection.setContentOffset(CGPoint(x: 0, y: next), animated: false)
        updateLiftedPreview()
    }
}

private final class StickerWallLayout: UICollectionViewLayout {
    var ids: [UUID] = []
    var arrangement = StickerWallArrangement()
    private var attributes: [IndexPath: UICollectionViewLayoutAttributes] = [:]
    private(set) var wallFrame = CGRect.zero
    private var stickerSide: CGFloat = 0
    private var scrollSize = CGSize.zero

    override func prepare() {
        super.prepare()
        guard let bounds = collectionView?.bounds, bounds.width > 0 else { return }
        let width = min(bounds.width, 540)
        wallFrame = CGRect(x: (bounds.width - width) / 2, y: 0, width: width, height: bounds.height)
        stickerSide = min(134, width * 0.39)

        let lowest = ids.compactMap { arrangement.positions[$0]?.y }.max() ?? 0
        scrollSize = CGSize(width: bounds.width, height: max(bounds.height, lowest + 220))
        attributes.removeAll(keepingCapacity: true)
        for (index, id) in ids.enumerated() {
            guard let position = arrangement.positions[id] else { continue }
            let path = IndexPath(item: index, section: 0)
            let item = UICollectionViewLayoutAttributes(forCellWith: path)
            item.size = CGSize(width: stickerSide, height: stickerSide)
            item.center = center(for: position)
            item.zIndex = position.layer
            attributes[path] = item
        }
    }

    override var collectionViewContentSize: CGSize { scrollSize }

    override func shouldInvalidateLayout(forBoundsChange newBounds: CGRect) -> Bool {
        newBounds.size != collectionView?.bounds.size
    }

    override func layoutAttributesForElements(in rect: CGRect) -> [UICollectionViewLayoutAttributes]? {
        attributes.values.filter { $0.frame.intersects(rect) }
    }

    override func layoutAttributesForItem(at indexPath: IndexPath) -> UICollectionViewLayoutAttributes? {
        attributes[indexPath]
    }

    func center(for position: StickerWallArrangement.Position) -> CGPoint {
        constrained(CGPoint(x: wallFrame.minX + position.x * wallFrame.width, y: position.y))
    }

    func constrained(_ point: CGPoint) -> CGPoint {
        let margin = stickerSide / 2 + 8
        return CGPoint(
            x: min(wallFrame.maxX - margin, max(wallFrame.minX + margin, point.x)),
            y: min(scrollSize.height - margin, max(margin, point.y))
        )
    }
}
#endif
