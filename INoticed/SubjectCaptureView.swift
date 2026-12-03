#if os(iOS)
import AVFoundation
import SwiftUI

struct SubjectCaptureView: View {
    struct Source: Identifiable {
        let id = UUID()
        var photo: Data?
    }

    private struct Capture: Identifiable {
        let id = UUID()
        let data: Data
    }

    let source: Source

    @EnvironmentObject private var album: SubjectAlbumStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var artworkTransition

    @State private var camera = RoomCameraSession()
    @State private var device: AVCaptureDevice?
    @State private var cameraRevision = 0
    @State private var isVisible = false
    @State private var takingPhoto = false
    @State private var viewport: CGSize = .zero
    @State private var capture: Capture?
    @State private var photo: CGImage?
    @State private var artwork: SubjectArtwork?
    @State private var combinedArtwork: (sticker: CombinedSubjectSticker, image: CGImage)?
    @State private var showsDetails = false
    @State private var showsExtractionProgress = false
    @State private var processingError: String?
    @State private var saveFailed = false
    @State private var saving = false

    private var usesCamera: Bool { source.photo == nil }

    private var needsCamera: Bool {
        usesCamera && isVisible && scenePhase == .active && photo == nil && !showsDetails
    }

    private var isExtracting: Bool {
        capture != nil && artwork == nil && processingError == nil
    }

    var body: some View {
        let record = capture.flatMap { album.subject($0.id) }
        let resultSticker = showsDetails ? record.map(CombinedSubjectSticker.init) : nil
        ZStack {
            GeometryReader { geometry in
                let size = geometry.size

                if usesCamera && photo == nil {
                    RoomCameraPreview(camera: camera, device: device)
                        .accessibilityHidden(true)
                }

                if let photo {
                    transitionArtwork(photo: photo, size: size)
                }
                Color.clear
                    .allowsHitTesting(false)
                    .onChange(of: size, initial: true) { _, size in viewport = size }
            }
            .background(.black)
            .ignoresSafeArea()

            VStack(spacing: 0) {
                topBar
                if showsDetails, let artwork {
                    let combinedImage = combinedArtwork?.sticker == resultSticker ? combinedArtwork?.image : nil
                    SubjectDetailContent(word: resultSticker?.word) {
                        subjectImage(combinedImage ?? artwork.image)
                    } details: {
                        resultCard(record: record)
                    }
                    .transition(.identity)

                    resultButton
                        .transition(.opacity)
                } else {
                    Spacer(minLength: 8)

                    if let processingError {
                        errorControls(processingError)
                    } else if showsExtractionProgress {
                        ProgressView("正在提取主体")
                            .font(.subheadline.weight(.medium))
                            .tint(.white)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 18)
                            .padding(.vertical, 12)
                            .background(.black.opacity(0.62), in: Capsule())
                            .padding(.bottom, 24)
                    } else if capture == nil && usesCamera {
                        shutter
                    }
                }
            }
        }
        .onAppear {
            isVisible = true
            if let photo = source.photo, capture == nil {
                capture = Capture(data: photo)
            }
        }
        .onDisappear {
            isVisible = false
            cameraRevision += 1
            camera.stop()
        }
        .onChange(of: needsCamera, initial: true) { _, active in
            configureCamera(active)
        }
        .task(id: capture?.id) {
            if let capture { await process(capture) }
        }
        .task(id: resultSticker) {
            guard let resultSticker, let word = resultSticker.word, let subject = artwork?.image else { return }
            let image = await Task.detached(priority: .userInitiated) {
                CombinedStickerArtwork.render(subject: subject, word: word, resolution: .detail)
            }.value
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                combinedArtwork = (resultSticker, image)
            }
        }
        .task(id: isExtracting) {
            showsExtractionProgress = false
            guard isExtracting else { return }
            try? await Task.sleep(for: .milliseconds(420))
            guard !Task.isCancelled else { return }
            showsExtractionProgress = true
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.body.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(showsDetails ? .white.opacity(0.72) : .black.opacity(0.48), in: Circle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(showsDetails ? Color(red: 0.19, green: 0.14, blue: 0.11) : .white)
            .accessibilityLabel("关闭")
            Spacer()
        }
        .padding(.horizontal, 20)
        .padding(.top, 6)
    }

    private var shutter: some View {
        Button(action: takePhoto) {
            ZStack {
                Circle()
                    .strokeBorder(.white.opacity(0.9), lineWidth: 3)
                    .frame(width: 72, height: 72)
                Circle()
                    .fill(.white)
                    .frame(width: 59, height: 59)
                    .opacity(device == nil ? 0.4 : 1)
                if takingPhoto {
                    ProgressView()
                        .tint(.black)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(takingPhoto || device == nil)
        .accessibilityLabel("拍摄")
        .padding(.bottom, 18)
    }

    private func errorControls(_ message: String) -> some View {
        VStack(spacing: 12) {
            Text(message)
                .font(.body.weight(.semibold))
            if usesCamera {
                Button("返回取景") { resetPhoto() }
                    .buttonStyle(.bordered)
            } else {
                Button("返回选择图片") { dismiss() }
                    .buttonStyle(.bordered)
            }
        }
        .foregroundStyle(.white)
        .tint(.white)
        .padding(16)
        .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 20))
        .padding(.bottom, 26)
    }

    @ViewBuilder
    private func resultCard(record: SavedSubject?) -> some View {
        if saveFailed {
            VStack(alignment: .leading, spacing: 8) {
                Text("主体尚未存入图册")
                    .font(.headline)
                Button("重试保存") {
                    guard let artwork, let capture else { return }
                    Task { await persist(artwork, for: capture.id) }
                }
                .buttonStyle(.bordered)
                .disabled(saving)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(18)
            .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 22))
            .foregroundStyle(.black)
        } else {
            SubjectRecognitionDetails(
                record: record,
                retry: {
                    if let capture { album.recognize(capture.id) }
                }
            )
        }
    }

    private var resultButton: some View {
        Button(usesCamera ? "继续拍" : "完成") {
            if usesCamera { resetPhoto() } else { dismiss() }
        }
        .font(.body.weight(.semibold))
        .buttonStyle(.borderedProminent)
        .tint(DiscoverView.accent)
        .disabled(saving)
        .padding(.bottom, 14)
    }

    private func transitionArtwork(photo: CGImage, size: CGSize) -> some View {
        let canvas = CGRect(origin: .zero, size: size)
        let photoPosition = fittedRect(sizeOf(photo), in: canvas, fill: usesCamera)

        return ZStack {
            DiscoverView.paper
            Color.black.opacity(showsDetails ? 0 : 1)

            image(photo, at: photoPosition)
                .opacity(showsDetails ? 0 : 1)

            Color.black.opacity(artwork != nil && !showsDetails ? 0.28 : 0)

            if let artwork, !showsDetails {
                let area = artwork.sourceBounds
                let origin = CGRect(
                    x: photoPosition.minX + area.minX * photoPosition.width,
                    y: photoPosition.minY + area.minY * photoPosition.height,
                    width: area.width * photoPosition.width,
                    height: area.height * photoPosition.height
                )
                subjectImage(artwork.image)
                    .frame(width: origin.width, height: origin.height)
                    .position(x: origin.midX, y: origin.midY)
                    .accessibilityHidden(true)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .allowsHitTesting(false)
    }

    private func subjectImage(_ image: CGImage) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .matchedGeometryEffect(id: "subject", in: artworkTransition)
            .transaction { if reduceMotion { $0.animation = nil } }
    }

    private func image(_ image: CGImage, at rect: CGRect) -> some View {
        Image(decorative: image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
    }

    private func sizeOf(_ image: CGImage) -> CGSize {
        CGSize(width: image.width, height: image.height)
    }

    private func fittedRect(_ image: CGSize, in bounds: CGRect, fill: Bool) -> CGRect {
        let horizontal = bounds.width / image.width
        let vertical = bounds.height / image.height
        let scale = fill ? max(horizontal, vertical) : min(horizontal, vertical)
        let size = CGSize(width: image.width * scale, height: image.height * scale)
        return CGRect(x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
                      width: size.width, height: size.height)
    }

    private func configureCamera(_ active: Bool) {
        cameraRevision += 1
        let revision = cameraRevision
        guard active else {
            device = nil
            takingPhoto = false
            camera.stop()
            return
        }

        camera.start { startedDevice in
            guard revision == cameraRevision, isVisible else { return }
            device = startedDevice
            if startedDevice == nil {
                processingError = "相机暂不可用"
            }
        }
    }

    private func takePhoto() {
        guard !takingPhoto, device != nil else { return }
        takingPhoto = true
        let revision = cameraRevision
        camera.takePhoto { data in
            guard revision == cameraRevision, isVisible else { return }
            takingPhoto = false
            if let data {
                capture = Capture(data: data)
            } else {
                processingError = "拍摄失败，请重试"
            }
        }
    }

    private func resetPhoto() {
        let hadLivePreview = needsCamera
        capture = nil
        artwork = nil
        combinedArtwork = nil
        showsDetails = false
        saveFailed = false
        processingError = nil
        photo = nil
        if hadLivePreview && needsCamera && device == nil {
            configureCamera(true)
        }
    }

    private func process(_ capture: Capture) async {
        guard let decoded = await SubjectImageProcessing.decode(capture.data) else {
            if !Task.isCancelled { processingError = SubjectImageProcessing.Failure.invalidImage.message }
            return
        }
        guard !Task.isCancelled else { return }
        photo = decoded

        do {
            let visibleArea = visibleSourceArea(for: decoded)
            let subject = try await SubjectImageProcessing.extract(decoded, visibleArea: visibleArea)
            try Task.checkCancellation()
            withAnimation(.easeOut(duration: 0.18)) {
                artwork = subject
            }

            async let saving: Void = persist(subject, for: capture.id)
            try await Task.sleep(for: .milliseconds(190))
            withAnimation(.easeInOut(duration: reduceMotion ? 0.13 : 0.36)) {
                showsDetails = true
            }
            await saving
        } catch is CancellationError {
            return
        } catch {
            if !Task.isCancelled {
                processingError = (error as? SubjectImageProcessing.Failure)?.message ?? "主体提取失败，请重试"
            }
        }
    }

    private func visibleSourceArea(for image: CGImage) -> CGRect {
        let fullImage = CGRect(x: 0, y: 0, width: 1, height: 1)
        guard usesCamera, viewport.width > 0, viewport.height > 0 else { return fullImage }
        let frame = fittedRect(sizeOf(image), in: CGRect(origin: .zero, size: viewport), fill: true)
        return CGRect(x: -frame.minX / frame.width, y: -frame.minY / frame.height,
                      width: viewport.width / frame.width, height: viewport.height / frame.height)
            .intersection(fullImage)
    }

    private func persist(_ artwork: SubjectArtwork, for id: UUID) async {
        saving = true
        defer { saving = false }

        do {
            try await album.save(id: id, image: artwork.png, thumbnail: artwork.thumbnail)
            saveFailed = false
        } catch {
            saveFailed = true
        }
    }
}
#endif
