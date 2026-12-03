#if os(iOS)
import AVFoundation
import SwiftUI
import UIKit

nonisolated final class RoomCameraSession: @unchecked Sendable {
    let session = AVCaptureSession()

    private static let queue = DispatchQueue(label: "com.inoticed.camera")
    private let output = AVCapturePhotoOutput()
    private var device: AVCaptureDevice?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var receiver: PhotoReceiver?

    func start(_ ready: @escaping @MainActor @Sendable (AVCaptureDevice?) -> Void) {
        Self.queue.async {
            if self.device == nil {
                self.configure()
            }
            if let device = self.device {
                if !self.session.isRunning { self.session.startRunning() }
                let runningDevice = self.session.isRunning ? device : nil
                Task { @MainActor in ready(runningDevice) }
            } else {
                Task { @MainActor in ready(nil) }
            }
        }
    }

    func stop() {
        Self.queue.async {
            if self.session.isRunning { self.session.stopRunning() }
        }
    }

    func takePhoto(_ finish: @escaping @MainActor @Sendable (Data?) -> Void) {
        Self.queue.async {
            guard self.session.isRunning, self.receiver == nil else {
                Task { @MainActor in finish(nil) }
                return
            }

            if let connection = self.output.connection(with: .video),
               let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture,
               connection.isVideoRotationAngleSupported(angle) {
                connection.videoRotationAngle = angle
            }

            let receiver = PhotoReceiver { [weak self] data in
                self?.clearReceiver()
                Task { @MainActor in finish(data) }
            }
            self.receiver = receiver
            let settings = AVCapturePhotoSettings()
            settings.flashMode = .off
            self.output.capturePhoto(with: settings, delegate: receiver)
        }
    }

    private func clearReceiver() {
        Self.queue.async { self.receiver = nil }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back),
              let input = try? AVCaptureDeviceInput(device: device) else { return }

        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        guard session.canAddInput(input), session.canAddOutput(output) else { return }
        session.addInput(input)
        session.addOutput(output)
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        self.device = device
    }

    private final class PhotoReceiver: NSObject, AVCapturePhotoCaptureDelegate {
        private let finish: @Sendable (Data?) -> Void
        private var data: Data?

        init(finish: @escaping @Sendable (Data?) -> Void) {
            self.finish = finish
        }

        func photoOutput(
            _ output: AVCapturePhotoOutput,
            didFinishProcessingPhoto photo: AVCapturePhoto,
            error: Error?
        ) {
            if error == nil { data = photo.fileDataRepresentation() }
        }

        func photoOutput(
            _ output: AVCapturePhotoOutput,
            didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings,
            error: Error?
        ) {
            finish(error == nil ? data : nil)
        }
    }
}

struct RoomCameraPreview: UIViewRepresentable {
    let camera: RoomCameraSession
    let device: AVCaptureDevice?

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.videoGravity = .resizeAspectFill
        view.preview.session = camera.session
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        view.updateRotation(for: device)
    }

    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

        private var device: AVCaptureDevice?
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var angle: NSKeyValueObservation?

        func updateRotation(for device: AVCaptureDevice?) {
            guard self.device !== device else { return }
            self.device = device
            angle = nil
            rotation = nil
            guard let device else { return }
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
            rotation = coordinator
            angle = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
                [weak self] _, change in
                guard let degrees = change.newValue else { return }
                Task { @MainActor in
                    guard let connection = self?.preview.connection,
                          connection.isVideoRotationAngleSupported(degrees) else { return }
                    connection.videoRotationAngle = degrees
                }
            }
        }
    }
}
#endif
