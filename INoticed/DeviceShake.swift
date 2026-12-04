import CoreGraphics
import Foundation

nonisolated struct DeviceShake {
    let direction: CGVector
    let strength: CGFloat
}

nonisolated struct DeviceShakeDetector {
    private struct Sample {
        let acceleration: CGVector
        let magnitude: CGFloat
    }

    private let threshold: CGFloat = 0.33
    private var lastSampleTime = -TimeInterval.infinity
    private var lastShakeTime = -TimeInterval.infinity
    private var nextShakeTime = -TimeInterval.infinity
    private var peak: Sample?
    private var peakDeadline: TimeInterval = 0
    private var fallbackDirection: CGFloat = 1
    private var gravity: SIMD3<Double>?

    var gravityProjection: CGVector? {
        gravity.map { CGVector(dx: $0.x, dy: $0.y) }
    }

    mutating func accelerometer(_ reading: SIMD3<Double>, time: TimeInterval) -> DeviceShake? {
        guard time > lastSampleTime else { return nil }
        guard let baseline = gravity else {
            gravity = reading
            lastSampleTime = time
            return nil
        }

        // Gravity follows slow orientation changes. A short acceleration peak passes through.
        let interval = min(0.1, time - lastSampleTime)
        gravity = baseline + (reading - baseline) * (1 - exp(-interval / 0.22))
        let acceleration = reading - baseline
        return detect(acceleration: CGVector(dx: acceleration.x, dy: acceleration.y),
                      depth: acceleration.z, time: time)
    }

    mutating func detect(acceleration: CGVector, depth: CGFloat, time: TimeInterval) -> DeviceShake? {
        guard time > lastSampleTime else { return nil }
        lastSampleTime = time
        guard time >= nextShakeTime else { return nil }

        let magnitude = hypot(hypot(acceleration.dx, acceleration.dy), depth * 0.8)
        if let currentPeak = peak {
            if magnitude > currentPeak.magnitude {
                peak = Sample(acceleration: acceleration, magnitude: magnitude)
            }
        } else if magnitude >= threshold {
            peak = Sample(acceleration: acceleration, magnitude: magnitude)
            peakDeadline = time + 0.05
        }

        guard let peak, time >= peakDeadline else { return nil }
        self.peak = nil
        lastShakeTime = time
        nextShakeTime = time + 0.22
        let strength = min(1, max(0, (peak.magnitude - threshold) / (1.75 - threshold)))
        // A moving container makes loose objects lag in the opposite direction.
        let direction = CGVector(dx: -peak.acceleration.dx / peak.magnitude, dy: -peak.acceleration.dy / peak.magnitude)
        return DeviceShake(direction: direction, strength: strength)
    }

    mutating func systemShake(time: TimeInterval) -> DeviceShake? {
        guard time - lastShakeTime >= 0.55 else { return nil }
        lastShakeTime = time
        nextShakeTime = time + 0.30
        peak = nil
        fallbackDirection = -fallbackDirection
        return DeviceShake(direction: CGVector(dx: fallbackDirection, dy: 0.25), strength: 0.65)
    }
}

#if os(iOS)
import CoreMotion
import SpriteKit
import UIKit

final class StickerPileSKView: SKView {
    private let motion = CMMotionManager()
    private var detector = DeviceShakeDetector()
    private var lastOrientation: UIInterfaceOrientation?
    private var detectsShakes = false
    private var receivedDeviceGravity = false

    override var canBecomeFirstResponder: Bool { detectsShakes }

    func setDetectsShakes(_ enabled: Bool) {
        detectsShakes = enabled
        updateMotion()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        NotificationCenter.default.removeObserver(self, name: UIWindow.didBecomeKeyNotification, object: nil)
        if let window {
            NotificationCenter.default.addObserver(self, selector: #selector(windowBecameKey),
                                                   name: UIWindow.didBecomeKeyNotification, object: window)
        }
        updateMotion()
    }

    @objc private func windowBecameKey(_ notification: Notification) {
        updateMotion()
    }

    override func motionEnded(_ motion: UIEvent.EventSubtype, with event: UIEvent?) {
        guard motion == .motionShake, detectsShakes, window != nil else {
            super.motionEnded(motion, with: event)
            return
        }
        if let shake = detector.systemShake(time: event?.timestamp ?? ProcessInfo.processInfo.systemUptime) {
            (scene as? AlbumStickerPileScene)?.applyShake(shake)
        }
    }

    private func updateMotion() {
        guard detectsShakes, window != nil else {
            (scene as? AlbumStickerPileScene)?.cancelShakeFeedback()
            if motion.isAccelerometerActive || motion.isDeviceMotionActive {
                (scene as? AlbumStickerPileScene)?.invalidateGravitySample()
            }
            if motion.isAccelerometerActive { motion.stopAccelerometerUpdates() }
            if motion.isDeviceMotionActive { motion.stopDeviceMotionUpdates() }
            if isFirstResponder { resignFirstResponder() }
            detector = DeviceShakeDetector()
            lastOrientation = nil
            receivedDeviceGravity = false
            return
        }

        if !isFirstResponder, window?.isKeyWindow == true { becomeFirstResponder() }
        if motion.isAccelerometerAvailable, !motion.isAccelerometerActive {
            motion.accelerometerUpdateInterval = 1.0 / 60
            motion.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
                guard let data else { return }
                MainActor.assumeIsolated { self?.receive(data) }
            }
        }
        if motion.isDeviceMotionAvailable, !motion.isDeviceMotionActive {
            motion.deviceMotionUpdateInterval = 1.0 / 30
            motion.startDeviceMotionUpdates(to: .main) { [weak self] data, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let data {
                        self.receiveGravity(data.gravity)
                    } else if error != nil {
                        self.receivedDeviceGravity = false
                    }
                }
            }
        }
    }

    private func receive(_ data: CMAccelerometerData) {
        guard detectsShakes, window != nil, let scene = scene as? AlbumStickerPileScene else { return }
        let orientation = screenOrientation
        if orientation != lastOrientation {
            detector = DeviceShakeDetector()
            lastOrientation = orientation
        }
        let reading = screenVector(data.acceleration, orientation: orientation)
        if let shake = detector.accelerometer(reading, time: data.timestamp) {
            scene.applyShake(shake)
        }
        if !receivedDeviceGravity, let projection = detector.gravityProjection {
            scene.setGravityProjection(projection)
        }
    }

    private func receiveGravity(_ gravity: CMAcceleration) {
        guard detectsShakes, window != nil, let scene = scene as? AlbumStickerPileScene else { return }
        let vector = screenVector(gravity, orientation: screenOrientation)
        receivedDeviceGravity = true
        scene.setGravityProjection(CGVector(dx: vector.x, dy: vector.y))
    }

    private var screenOrientation: UIInterfaceOrientation? {
        let windowScene = window?.windowScene
        if #available(iOS 26.0, *) {
            return windowScene?.effectiveGeometry.interfaceOrientation
        } else {
            return windowScene?.interfaceOrientation
        }
    }

    private func screenVector(_ acceleration: CMAcceleration, orientation: UIInterfaceOrientation?) -> SIMD3<Double> {
        switch orientation {
        case .landscapeLeft: return SIMD3(acceleration.y, -acceleration.x, acceleration.z)
        case .landscapeRight: return SIMD3(-acceleration.y, acceleration.x, acceleration.z)
        case .portraitUpsideDown: return SIMD3(-acceleration.x, -acceleration.y, acceleration.z)
        default: return SIMD3(acceleration.x, acceleration.y, acceleration.z)
        }
    }
}
#endif
