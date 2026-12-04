#if os(iOS)
import SpriteKit
import UIKit

final class AlbumStickerPileScene: SKScene, SKPhysicsContactDelegate {
    struct Sticker {
        let id: UUID
        let texture: SKTexture?
        let collisionShape: CollisionShape?
    }

    nonisolated struct CollisionShape: Sendable {
        let center: CGPoint
        let size: CGSize

        static func measure(from image: CGImage) -> Self? {
            let scale = min(1, 36.0 / Double(max(image.width, image.height)))
            let width = max(1, Int((Double(image.width) * scale).rounded()))
            let height = max(1, Int((Double(image.height) * scale).rounded()))
            guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                                            | CGImageAlphaInfo.premultipliedLast.rawValue),
                  let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

            var left = width, right = -1, top = height, bottom = -1
            var count = 0, sumX = 0, sumY = 0
            for y in 0..<height {
                for x in 0..<width where pixels[y * context.bytesPerRow + x * 4 + 3] >= 77 {
                    left = min(left, x)
                    right = max(right, x)
                    top = min(top, y)
                    bottom = max(bottom, y)
                    count += 1
                    sumX += x
                    sumY += y
                }
            }
            guard count > 0 else { return nil }

            let opaqueWidth = CGFloat(right - left + 1)
            let opaqueHeight = CGFloat(bottom - top + 1)
            let fill = CGFloat(count) / (opaqueWidth * opaqueHeight)
            // Leave room for thin stickers to overlap, even when their silhouettes are irregular.
            let fit = min(0.94, sqrt(fill * 0.72 / 0.707))
            let center = CGPoint(x: (CGFloat(sumX) / CGFloat(count) + 0.5) / CGFloat(width) - 0.5,
                                 y: 0.5 - (CGFloat(sumY) / CGFloat(count) + 0.5) / CGFloat(height))
            return Self(center: center,
                        size: CGSize(width: opaqueWidth * fit / CGFloat(width),
                                     height: opaqueHeight * fit / CGFloat(height)))
        }

        @MainActor
        func physicsBody(scaledTo spriteSize: CGSize) -> SKPhysicsBody {
            let x = max(2, size.width * spriteSize.width / 2)
            let y = max(2, size.height * spriteSize.height / 2)
            let cx = center.x * spriteSize.width
            let cy = center.y * spriteSize.height
            let diagonal: CGFloat = 0.707
            let path = CGMutablePath()
            path.addLines(between: [
                CGPoint(x: cx + x, y: cy),
                CGPoint(x: cx + x * diagonal, y: cy + y * diagonal),
                CGPoint(x: cx, y: cy + y),
                CGPoint(x: cx - x * diagonal, y: cy + y * diagonal),
                CGPoint(x: cx - x, y: cy),
                CGPoint(x: cx - x * diagonal, y: cy - y * diagonal),
                CGPoint(x: cx, y: cy - y),
                CGPoint(x: cx + x * diagonal, y: cy - y * diagonal)
            ])
            path.closeSubpath()
            return SKPhysicsBody(polygonFrom: path)
        }
    }

    private struct Drop {
        let fraction: CGFloat
        let scale: CGFloat
        let angle: CGFloat
        let drift: CGFloat
        let spin: CGFloat
        var delay: TimeInterval
    }

    private enum PhysicsCategory {
        static let sticker: UInt32 = 1 << 0
        static let enclosure: UInt32 = 1 << 1
        static let liftedSticker: UInt32 = 1 << 2
        static let pile = sticker | enclosure
    }

    private struct Lift {
        let layer: CGFloat
        let earliestLanding: TimeInterval
        let latestLanding: TimeInterval
    }

    // Only the initial release is specified. Collisions resolve each sticker's final position.
    private static let drops: [Drop] = [
        .init(fraction: 0.38, scale: 1.03, angle: 0.31, drift: 0.24, spin: -1.50, delay: 0.00),
        .init(fraction: 0.56, scale: 0.92, angle: -0.22, drift: -0.17, spin: 1.62, delay: 0.30),
        .init(fraction: 0.64, scale: 0.81, angle: 0.13, drift: 0.17, spin: -1.08, delay: 0.57),
        .init(fraction: 0.48, scale: 1.14, angle: -0.30, drift: 0.21, spin: 1.68, delay: 0.85),
        .init(fraction: 0.27, scale: 1.03, angle: 0.31, drift: -0.14, spin: -1.50, delay: 1.11),
        .init(fraction: 0.50, scale: 0.88, angle: -0.19, drift: -0.26, spin: 1.44, delay: 1.39),
        .init(fraction: 0.72, scale: 1.02, angle: 0.38, drift: 0.06, spin: -1.98, delay: 1.67),
        .init(fraction: 0.36, scale: 1.12, angle: -0.36, drift: -0.12, spin: 1.86, delay: 1.93),
        .init(fraction: 0.59, scale: 0.78, angle: 0.26, drift: 0.19, spin: -1.86, delay: 2.21),
        .init(fraction: 0.46, scale: 0.75, angle: -0.29, drift: -0.21, spin: 1.80, delay: 2.50),
        .init(fraction: 0.63, scale: 0.84, angle: 0.36, drift: 0.10, spin: -1.62, delay: 2.82),
        .init(fraction: 0.34, scale: 0.87, angle: -0.28, drift: -0.20, spin: 1.62, delay: 3.15)
    ]

    private static let gravityStrength: CGFloat = 5.8
    private let floorHeight: CGFloat = 5
    private lazy var landingFeedback = UIImpactFeedbackGenerator(style: .soft)
    private var stickers: [Sticker] = []
    private var landedStickers: Set<ObjectIdentifier> = []
    private var hasLandingThisFrame = false
    private var shakeFeedbackDeadline: TimeInterval = 0
    private var shakeImpacts = ShakeImpactFeedback()
    private var pendingShake: DeviceShake?
    private var shakeOrigins: [ObjectIdentifier: CGPoint] = [:]
    private var resistedLastShake: Set<ObjectIdentifier> = []
    private var shakeCheckTime: TimeInterval?
    private var lastShakeCheckTime: TimeInterval = -.infinity
    private var liftedStickers: [ObjectIdentifier: Lift] = [:]
    private var targetGravity = CGVector(dx: 0, dy: -AlbumStickerPileScene.gravityStrength)
    private var hasGravitySample = false
    private var gravityWaitDeadline: TimeInterval = 0.28
    private var enclosure: SKNode?
    private var usesStillPile = false
    private var nextSticker = 0
    private var releaseElapsed: TimeInterval = 0
    private var elapsed: TimeInterval = 0
    private var previousTime: TimeInterval?

    private var stickerSide: CGFloat { min(135, size.width * 0.32, size.height * 0.24) }

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = .clear
        physicsWorld.gravity = targetGravity
        physicsWorld.contactDelegate = self
    }

    required init?(coder: NSCoder) { nil }

    func setStickers(_ stickers: [Sticker]) {
        self.stickers = stickers
        resetPile()
    }

    func setReduceMotion(_ enabled: Bool) {
        guard usesStillPile != enabled else { return }
        usesStillPile = enabled
        resetPile()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        let oldBounds = bucketBounds(for: oldSize)
        let bounds = bucketBounds(for: size)
        guard !usesStillPile, enclosure != nil, oldBounds.width > 18, oldBounds.height > 15,
              bounds.width > 18, bounds.height > 15 else {
            resetPile()
            return
        }

        placeEnclosure()
        resetShakeTracking()
        for node in children where node.name != nil {
            let frame = node.frame
            let centerBounds = bounds.insetBy(dx: min(frame.width / 2, bounds.width / 2),
                                              dy: min(frame.height / 2, bounds.height / 2))
            let x = bounds.minX + (node.position.x - oldBounds.minX) / oldBounds.width * bounds.width
            let y = bounds.minY + (node.position.y - oldBounds.minY) / oldBounds.height * bounds.height
            node.position = CGPoint(x: min(centerBounds.maxX, max(centerBounds.minX, x)),
                                    y: min(centerBounds.maxY, max(centerBounds.minY, y)))
            node.physicsBody?.isResting = false
        }
    }

    private func resetPile() {
        removeAllChildren()
        enclosure = nil
        landedStickers.removeAll()
        hasLandingThisFrame = false
        cancelShakeFeedback()
        pendingShake = nil
        resetShakeTracking()
        liftedStickers.removeAll()
        nextSticker = 0
        releaseElapsed = 0
        elapsed = 0
        gravityWaitDeadline = 0.28
        previousTime = nil
        guard size.width > 30, size.height > floorHeight + 25, !stickers.isEmpty else {
            isPaused = true
            return
        }

        placeEnclosure()
        if usesStillPile { placeStillPile() }
        isPaused = false
    }

    override func update(_ currentTime: TimeInterval) {
        guard !usesStillPile, !stickers.isEmpty else { return }
        updateGravity()
        let delta = previousTime.map { min(1.0 / 20, max(0, currentTime - $0)) } ?? 0
        elapsed += delta
        previousTime = currentTime

        if hasGravitySample || elapsed >= gravityWaitDeadline {
            releaseElapsed += delta
            while nextSticker < stickers.count {
                let drop = drop(for: nextSticker)
                guard releaseElapsed >= drop.delay else { break }
                releaseSticker(at: nextSticker, drop: drop)
                nextSticker += 1
            }
        }

        lowerLiftedStickers()
        checkShakeDisplacement()
        if let shake = pendingShake {
            pendingShake = nil
            moveStickers(for: shake)
        }
    }

    func invalidateGravitySample() {
        hasGravitySample = false
        gravityWaitDeadline = elapsed + 0.28
    }

    func cancelShakeFeedback() {
        shakeFeedbackDeadline = 0
        shakeImpacts = ShakeImpactFeedback()
    }

    func setGravityProjection(_ projection: CGVector) {
        hasGravitySample = true
        let length = hypot(projection.dx, projection.dy)
        let deadZone: CGFloat = 0.04
        guard length > deadZone else {
            targetGravity = .zero
            return
        }
        let strength = min(1, (length - deadZone) / (1 - deadZone))
        let scale = Self.gravityStrength * strength / length
        targetGravity = CGVector(dx: projection.dx * scale, dy: projection.dy * scale)
    }

    private var dropDirection: CGVector {
        let length = hypot(targetGravity.dx, targetGravity.dy)
        guard length >= 0.24 else { return CGVector(dx: 0, dy: -1) }
        return CGVector(dx: targetGravity.dx / length, dy: targetGravity.dy / length)
    }

    private func updateGravity() {
        let gravity = physicsWorld.gravity
        let difference = hypot(gravity.dx - targetGravity.dx, gravity.dy - targetGravity.dy)
        guard difference >= 0.18 || (targetGravity == .zero && difference > 0) else { return }
        physicsWorld.gravity = targetGravity
        for node in children where node.name != nil {
            node.physicsBody?.isResting = false
        }
    }

    func applyShake(_ shake: DeviceShake) {
        guard !stickers.isEmpty else { return }
        if usesStillPile {
            let pulse = SKAction.sequence([.fadeAlpha(to: 0.78, duration: 0.10),
                                           .fadeAlpha(to: 1, duration: 0.20)])
            for node in children where node.name != nil {
                node.run(pulse, withKey: "shake")
            }
            return
        }
        // Keep the scene updating while SpriteKit puts individual bodies to sleep.
        // Apply the queued impulse from update(_:) before the next physics step.
        pendingShake = shake
    }

    private func moveStickers(for shake: DeviceShake) {
        var movedSticker = false
        let trackNewShake = shakeCheckTime == nil
        let bucket = bucketBounds(for: size)
        let down = dropDirection
        let sideways = CGVector(dx: -down.dy, dy: down.dx)
        let roomAlongGravity = (abs(down.dx) * bucket.width + abs(down.dy) * bucket.height) / 2
        let roomAcrossGravity = (abs(sideways.dx) * bucket.width + abs(sideways.dy) * bucket.height) / 2
        for node in children where node.name != nil {
            guard let body = node.physicsBody, body.categoryBitMask == PhysicsCategory.sticker else { continue }
            if trackNewShake { shakeOrigins[ObjectIdentifier(node)] = node.position }
            let x = node.position.x - bucket.midX
            let y = node.position.y - bucket.midY
            let frame = node.frame
            let extent = (abs(down.dx) * frame.width + abs(down.dy) * frame.height) / 2
            let clearance = roomAlongGravity - (x * down.dx + y * down.dy) - extent
            let height = min(1, max(0, clearance / (stickerSide * 0.75)))
            let spread = min(1, max(-1, (x * sideways.dx + y * sideways.dy) / roomAcrossGravity))
            let variation = 0.8 + CGFloat(Int(node.zPosition) % 5) * 0.09
            let velocity = shake.velocity(from: body.velocity, side: stickerSide, height: height,
                                          spread: spread, variation: variation, down: down, sideways: sideways)
            body.isResting = false
            body.velocity = reboundVelocity(velocity, frame: frame, in: bucket)
            let spin = shake.spinChange(height: height, spread: spread, sideways: sideways)
            body.angularVelocity = min(4, max(-4, body.angularVelocity + spin))
            movedSticker = true
        }
        guard movedSticker else { return }

        if trackNewShake { shakeCheckTime = elapsed + 0.17 }
        if elapsed >= shakeFeedbackDeadline { landingFeedback.prepare() }
        shakeFeedbackDeadline = elapsed + 1.4
    }

    private func reboundVelocity(_ velocity: CGVector, frame: CGRect, in bucket: CGRect) -> CGVector {
        let edge = stickerSide * 0.08
        var speed = velocity
        // A shake that presses a sticker into a wall sends a smaller kick back into the bucket.
        if (frame.minX <= bucket.minX + edge && speed.dx < 0)
            || (frame.maxX >= bucket.maxX - edge && speed.dx > 0) {
            speed.dx *= -0.52
        }
        if (frame.minY <= bucket.minY + edge && speed.dy < 0)
            || (frame.maxY >= bucket.maxY - edge && speed.dy > 0) {
            speed.dy *= -0.52
        }
        return speed
    }

    private func resetShakeTracking() {
        shakeOrigins.removeAll()
        resistedLastShake.removeAll()
        shakeCheckTime = nil
        lastShakeCheckTime = -.infinity
    }

    private func checkShakeDisplacement() {
        guard let deadline = shakeCheckTime else { return }
        let threshold = stickerSide * 0.05
        for node in children where node.name != nil {
            let id = ObjectIdentifier(node)
            guard let origin = shakeOrigins[id] else { continue }
            if hypot(node.position.x - origin.x, node.position.y - origin.y) >= threshold {
                shakeOrigins[id] = nil
            }
        }
        guard elapsed >= deadline else { return }

        let resisted = Set(shakeOrigins.keys)
        if elapsed - lastShakeCheckTime < 1.8 {
            let wedged = resisted.intersection(resistedLastShake)
            for node in children where wedged.contains(ObjectIdentifier(node)) {
                releaseWedgedSticker(node)
            }
        }
        resistedLastShake = resisted
        lastShakeCheckTime = elapsed
        shakeOrigins.removeAll()
        shakeCheckTime = nil
    }

    private func releaseWedgedSticker(_ node: SKNode) {
        guard let body = node.physicsBody, body.categoryBitMask == PhysicsCategory.sticker else { return }
        let bucket = bucketBounds(for: size)
        let gravity = physicsWorld.gravity
        let magnitude = hypot(gravity.dx, gravity.dy)
        let up = magnitude > 0.25 ? CGVector(dx: -gravity.dx / magnitude, dy: -gravity.dy / magnitude)
                                  : CGVector(dx: 0, dy: 1)
        let tangent = CGVector(dx: -up.dy, dy: up.dx)
        let towardCenter = (bucket.midX - node.position.x) * tangent.dx + (bucket.midY - node.position.y) * tangent.dy
        let turn: CGFloat = towardCenter >= 0 ? 1 : -1
        var direction = CGVector(dx: up.dx + tangent.dx * turn * 0.72, dy: up.dy + tangent.dy * turn * 0.72)
        let frame = node.frame
        let edgeBuffer = stickerSide * 0.1
        if frame.minX <= bucket.minX + edgeBuffer { direction.dx = max(0.5, direction.dx) }
        if frame.maxX >= bucket.maxX - edgeBuffer { direction.dx = min(-0.5, direction.dx) }
        if frame.minY <= bucket.minY + edgeBuffer { direction.dy = max(0.5, direction.dy) }
        if frame.maxY >= bucket.maxY - edgeBuffer { direction.dy = min(-0.5, direction.dy) }

        let id = ObjectIdentifier(node)
        liftedStickers[id] = Lift(layer: node.zPosition, earliestLanding: elapsed + 0.16, latestLanding: elapsed + 0.42)
        node.zPosition += CGFloat(stickers.count)
        setCollisionLayer(of: body, lifted: true)
        let speed = stickerSide * 2.65 / hypot(direction.dx, direction.dy)
        body.isResting = false
        body.velocity = CGVector(dx: direction.dx * speed, dy: direction.dy * speed)
        body.angularVelocity = turn * 3.4
    }

    private func lowerLiftedStickers() {
        guard !liftedStickers.isEmpty else { return }
        for node in children {
            let id = ObjectIdentifier(node)
            guard let lift = liftedStickers[id], elapsed >= lift.earliestLanding, let body = node.physicsBody else { continue }
            // Contact reporting continues while lifted so it can rejoin where there is space.
            let overlapsPile = body.allContactedBodies().contains { $0.categoryBitMask == PhysicsCategory.sticker }
            guard !overlapsPile || elapsed >= lift.latestLanding else { continue }
            liftedStickers[id] = nil
            node.zPosition = lift.layer
            setCollisionLayer(of: body, lifted: false)
            body.isResting = false
        }
    }

    private func setCollisionLayer(of body: SKPhysicsBody, lifted: Bool) {
        body.categoryBitMask = lifted ? PhysicsCategory.liftedSticker : PhysicsCategory.sticker
        body.collisionBitMask = lifted ? PhysicsCategory.enclosure : PhysicsCategory.pile
        body.contactTestBitMask = PhysicsCategory.pile
    }

    func didBegin(_ contact: SKPhysicsContact) {
        guard !usesStillPile, contact.contactPoint.y <= size.height,
              let first = contact.bodyA.node, let second = contact.bodyB.node else { return }
        let isShaking = elapsed < shakeFeedbackDeadline
        let firstCategory = contact.bodyA.categoryBitMask
        let secondCategory = contact.bodyB.categoryBitMask
        let firstIsSticker = firstCategory == PhysicsCategory.sticker
        let secondIsSticker = secondCategory == PhysicsCategory.sticker
        if isShaking {
            let hitBucket = (firstCategory == PhysicsCategory.enclosure
                             && (secondIsSticker || secondCategory == PhysicsCategory.liftedSticker))
                         || (secondCategory == PhysicsCategory.enclosure
                             && (firstIsSticker || firstCategory == PhysicsCategory.liftedSticker))
            if hitBucket || (firstIsSticker && secondIsSticker) {
                let firstInverseMass = contact.bodyA.isDynamic ? 1 / contact.bodyA.mass : 0
                let secondInverseMass = contact.bodyB.isDynamic ? 1 / contact.bodyB.mass : 0
                let normal = contact.contactNormal
                let firstVelocity = contact.bodyA.velocity
                let secondVelocity = contact.bodyB.velocity
                let normalSpeed = abs((firstVelocity.dx - secondVelocity.dx) * normal.dx
                                      + (firstVelocity.dy - secondVelocity.dy) * normal.dy)
                let sizeScale = 120 / max(60, stickerSide)
                let speedChange = contact.collisionImpulse * (firstInverseMass + secondInverseMass) * sizeScale
                shakeImpacts.record(speedChange: speedChange, normalSpeed: normalSpeed * sizeScale, at: elapsed)
            }
        }

        let down = dropDirection
        let normal = contact.contactNormal
        guard abs(normal.dx * down.dx + normal.dy * down.dy)
                > abs(normal.dx * down.dy - normal.dy * down.dx) * 0.5 else { return }

        let landingSticker: SKNode
        if firstIsSticker && secondIsSticker {
            let difference = (first.position.x - second.position.x) * down.dx
                             + (first.position.y - second.position.y) * down.dy
            guard abs(difference) > 1 else { return }
            landingSticker = difference < 0 ? first : second
        } else {
            let otherCategory = firstIsSticker ? secondCategory : firstCategory
            guard (firstIsSticker || secondIsSticker), otherCategory == PhysicsCategory.enclosure,
                  isLowerBoundary(contact.contactPoint, along: down) else { return }
            landingSticker = firstIsSticker ? first : second
        }

        if landedStickers.insert(ObjectIdentifier(landingSticker)).inserted && !isShaking {
            hasLandingThisFrame = true
        }
    }

    private func isLowerBoundary(_ point: CGPoint, along down: CGVector) -> Bool {
        let bounds = bucketBounds(for: size)
        let tolerance: CGFloat = 4
        return (down.dx > 0.45 && point.x >= bounds.maxX - tolerance)
            || (down.dx < -0.45 && point.x <= bounds.minX + tolerance)
            || (down.dy > 0.45 && point.y >= bounds.maxY - tolerance)
            || (down.dy < -0.45 && point.y <= bounds.minY + tolerance)
    }

    override func didSimulatePhysics() {
        if !usesStillPile { containEscapedStickers() }
        if let intensity = shakeImpacts.takeReadyIntensity(at: elapsed) {
            landingFeedback.impactOccurred(intensity: intensity)
            if elapsed < shakeFeedbackDeadline { landingFeedback.prepare() }
        } else if hasLandingThisFrame && !shakeImpacts.hasPendingImpact {
            landingFeedback.impactOccurred()
        }
        hasLandingThisFrame = false
    }

    private func containEscapedStickers() {
        let bounds = bucketBounds(for: size)
        for node in children where node.name != nil && !bounds.contains(node.position) {
            guard let body = node.physicsBody else { continue }
            let frame = node.frame
            let centers = bounds.insetBy(dx: min(frame.width / 2, bounds.width / 2),
                                         dy: min(frame.height / 2, bounds.height / 2))
            if node.position.x < bounds.minX || node.position.x > bounds.maxX {
                node.position.x = min(centers.maxX, max(centers.minX, node.position.x))
            }
            if node.position.y < bounds.minY || node.position.y > bounds.maxY {
                node.position.y = min(centers.maxY, max(centers.minY, node.position.y))
            }
            body.isResting = false
            body.velocity = reboundVelocity(body.velocity, frame: frame, in: bounds)
        }
    }

    func sticker(at viewPoint: CGPoint) -> UUID? {
        let point = convertPoint(fromView: viewPoint)
        var hit: SKNode?
        physicsWorld.enumerateBodies(at: point) { body, _ in
            guard let node = body.node, node.name != nil,
                  hit.map({ $0.zPosition < node.zPosition }) ?? true else { return }
            hit = node
        }
        let node = hit ?? nodes(at: point).filter { $0.name != nil }.max { $0.zPosition < $1.zPosition }
        return node?.name.flatMap(UUID.init(uuidString:))
    }

    private func bucketBounds(for size: CGSize) -> CGRect {
        CGRect(x: 6, y: floorHeight, width: size.width - 12, height: size.height - floorHeight - 5)
    }

    private func placeEnclosure() {
        enclosure?.removeFromParent()
        let edges = SKNode()
        let bounds = bucketBounds(for: size)
        let thickness = max(80, stickerSide)
        let sideSize = CGSize(width: thickness, height: bounds.height + thickness * 2)
        let endSize = CGSize(width: bounds.width, height: thickness)
        let body = SKPhysicsBody(bodies: [
            SKPhysicsBody(rectangleOf: sideSize, center: CGPoint(x: bounds.minX - thickness / 2, y: bounds.midY)),
            SKPhysicsBody(rectangleOf: sideSize, center: CGPoint(x: bounds.maxX + thickness / 2, y: bounds.midY)),
            SKPhysicsBody(rectangleOf: endSize, center: CGPoint(x: bounds.midX, y: bounds.minY - thickness / 2)),
            SKPhysicsBody(rectangleOf: endSize, center: CGPoint(x: bounds.midX, y: bounds.maxY + thickness / 2))
        ])
        body.isDynamic = false
        body.categoryBitMask = PhysicsCategory.enclosure
        body.friction = 0.43
        body.restitution = 0.17
        edges.physicsBody = body
        addChild(edges)
        enclosure = edges
    }

    private func drop(for index: Int) -> Drop {
        var drop = Self.drops[index % Self.drops.count]
        let patternDuration = (Self.drops.last?.delay ?? 0) + 0.28
        drop.delay += Double(index / Self.drops.count) * patternDuration
        return drop
    }

    private func releaseSticker(at index: Int, drop: Drop) {
        let node = makeSticker(at: index, drop: drop)
        let bodySize = CGSize(width: node.size.width * 0.87, height: node.size.height * 0.87)
        let body = stickers[index].collisionShape?.physicsBody(scaledTo: node.size) ?? SKPhysicsBody(rectangleOf: bodySize)
        node.physicsBody = body
        setCollisionLayer(of: body, lifted: false)
        body.friction = 0.43
        body.restitution = 0.23
        body.linearDamping = 0.25
        body.angularDamping = 0.32
        let direction = dropDirection
        node.position = entrance(for: node.frame.size, fraction: drop.fraction, along: direction)
        node.alpha = 0
        addChild(node)
        node.run(.fadeIn(withDuration: 0.12))
        body.velocity = CGVector(dx: (direction.dx * 0.65 - direction.dy * drop.drift) * stickerSide,
                                 dy: (direction.dy * 0.65 + direction.dx * drop.drift) * stickerSide)
        body.angularVelocity = drop.spin
        landingFeedback.prepare()
    }

    private func entrance(for frame: CGSize, fraction: CGFloat, along direction: CGVector) -> CGPoint {
        let bounds = bucketBounds(for: size)
        let centers = bounds.insetBy(dx: min(frame.width / 2 + 2, bounds.width / 2),
                                     dy: min(frame.height / 2 + 2, bounds.height / 2))
        if abs(direction.dy) >= abs(direction.dx) {
            let x = min(centers.maxX, max(centers.minX, bounds.minX + bounds.width * fraction))
            return CGPoint(x: x, y: direction.dy < 0 ? centers.maxY : centers.minY)
        }
        let y = min(centers.maxY, max(centers.minY, bounds.minY + bounds.height * fraction))
        return CGPoint(x: direction.dx > 0 ? centers.minX : centers.maxX, y: y)
    }

    private func placeStillPile() {
        let columns = min(4, max(1, Int(size.width / (stickerSide * 0.9))))
        for index in stickers.indices {
            let node = makeSticker(at: index, drop: drop(for: index))
            let row = index / columns
            let entriesInRow = min(columns, stickers.count - row * columns)
            let spacing = min(stickerSide, (size.width - 20) / CGFloat(entriesInRow))
            let column = CGFloat(index % columns) - CGFloat(entriesInRow - 1) / 2
            let base = abs(cos(node.zRotation)) * node.size.height + abs(sin(node.zRotation)) * node.size.width
            node.position = CGPoint(x: size.width / 2 + column * spacing,
                                    y: floorHeight + base / 2 + CGFloat(row) * stickerSide * 0.74)
            addChild(node)
        }
    }

    private func makeSticker(at index: Int, drop: Drop) -> SKSpriteNode {
        let sticker = stickers[index]
        let textureSize = sticker.texture?.size() ?? CGSize(width: 1, height: 1)
        let scale = stickerSide * drop.scale / max(textureSize.width, textureSize.height)
        let size = CGSize(width: textureSize.width * scale, height: textureSize.height * scale)
        let node = SKSpriteNode(texture: sticker.texture, color: .white, size: size)
        if sticker.texture == nil {
            let label = SKLabelNode(text: "照片")
            label.fontSize = 12
            label.fontColor = .secondaryLabel
            label.verticalAlignmentMode = .center
            node.addChild(label)
        }
        node.name = sticker.id.uuidString
        node.zPosition = CGFloat(index + 1)
        node.zRotation = drop.angle
        return node
    }
}

private extension DeviceShake {
    func velocity(from previous: CGVector, side: CGFloat, height: CGFloat, spread: CGFloat,
                  variation: CGFloat, down: CGVector, sideways: CGVector) -> CGVector {
        let depth = max(0, 1 - hypot(direction.dx, direction.dy))
        let lateralDirection = direction.dx * sideways.dx + direction.dy * sideways.dy
        let upwardDirection = -(direction.dx * down.dx + direction.dy * down.dy)
        let slide = (lateralDirection * (1.15 + strength * 2.25) + spread * (0.16 + strength * 0.42)) * side * variation
        let lift = ((0.9 + strength * 1.35) * (0.58 + height * 0.42) * (0.85 + upwardDirection * 0.15)
                    + depth * (0.65 + strength * 0.4)) * side * variation
        let horizontalLimit = side * 3.6
        let horizontal = min(horizontalLimit, max(-horizontalLimit, previous.dx * sideways.dx + previous.dy * sideways.dy + slide))
        let vertical = min(side * 2.9, -(previous.dx * down.dx + previous.dy * down.dy) + lift)
        return CGVector(dx: sideways.dx * horizontal - down.dx * vertical,
                        dy: sideways.dy * horizontal - down.dy * vertical)
    }

    func spinChange(height: CGFloat, spread: CGFloat, sideways: CGVector) -> CGFloat {
        let lateralDirection = direction.dx * sideways.dx + direction.dy * sideways.dy
        return (lateralDirection * 1.5 + spread * 1.8) * strength * (0.4 + height * 0.6)
    }
}

private nonisolated struct ShakeImpactFeedback {
    private let window: TimeInterval = 0.16
    private let minimumSpeedChange: CGFloat = 115
    private let fullIntensitySpeedChange: CGFloat = 560
    private var deadline: TimeInterval?
    private var strongestSpeedChange: CGFloat = 0

    var hasPendingImpact: Bool { deadline != nil }

    mutating func record(speedChange: CGFloat, normalSpeed: CGFloat, at time: TimeInterval) {
        // Relative speed rejects small scrapes. A large impulse still counts if the bodies stop on contact.
        guard speedChange.isFinite, speedChange >= minimumSpeedChange,
              normalSpeed >= 32 || speedChange >= 280 else { return }
        if deadline == nil { deadline = time + window }
        strongestSpeedChange = max(strongestSpeedChange, speedChange)
    }

    mutating func takeReadyIntensity(at time: TimeInterval) -> CGFloat? {
        guard let deadline, time >= deadline else { return nil }
        let range = fullIntensitySpeedChange - minimumSpeedChange
        let fraction = min(1, (strongestSpeedChange - minimumSpeedChange) / range)
        self.deadline = nil
        strongestSpeedChange = 0
        return 0.38 + fraction * 0.57
    }
}
#endif
