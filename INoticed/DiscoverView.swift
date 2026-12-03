import SwiftUI

#if os(iOS)
import AVFoundation
import PhotosUI
import UIKit
#endif

struct DiscoverView: View {
    static let accent = Color(red: 167.0 / 255, green: 73.0 / 255, blue: 50.0 / 255)
    static let paper = Color(red: 250.0 / 255, green: 243.0 / 255, blue: 233.0 / 255)

    let isSelected: Bool

    @State private var roomIsVisible = false

    #if os(iOS)
    @Environment(\.openURL) private var openURL
    @State private var cameraRequestInProgress = false
    @State private var albumItem: PhotosPickerItem?
    @State private var captureSource: SubjectCaptureView.Source?
    @State private var mediaError: MediaError?
    #endif

    var body: some View {
        room
            .ignoresSafeArea()
        .onAppear { roomIsVisible = true }
        .onDisappear { roomIsVisible = false }
        #if os(iOS)
        .toolbarBackground(.hidden, for: .tabBar)
        .fullScreenCover(item: $captureSource) { source in
            SubjectCaptureView(source: source)
        }
        .task(id: albumItem) {
            await loadAlbumItem()
        }
        .alert(item: $mediaError) { error in
            if error == .cameraDenied {
                Alert(
                    title: Text(error.title),
                    message: Text(error.message),
                    primaryButton: .default(Text("去设置")) {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            openURL(url)
                        }
                    },
                    secondaryButton: .cancel(Text("取消"))
                )
            } else {
                Alert(title: Text(error.title), message: Text(error.message))
            }
        }
        #endif
    }

    private var room: some View {
        GeometryReader { geometry in
            let layout = RoomLayout(viewport: geometry.size)

            ZStack {
                if layout.width < geometry.size.width {
                    roomImage
                        .scaledToFill()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .blur(radius: 26, opaque: true)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                ZStack {
                    roomBackground(layout)
                    captureEntries(layout)
                }
                .frame(width: layout.width, height: geometry.size.height)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .background(Self.paper)
    }

    private var roomImage: Image {
        Image("ReadingRoomStill").resizable()
    }

    private func roomBackground(_ layout: RoomLayout) -> some View {
        VStack(spacing: 0) {
            // 墙面和地毯吸收屏幕比例差，人物和桌面入口保留原图比例。
            roomImage
                .frame(width: layout.width, height: layout.wallHeight / RoomLayout.wallFraction)
                .frame(width: layout.width, height: layout.wallHeight, alignment: .top)
                .clipped()

            roomImage
                .frame(width: layout.width, height: layout.imageHeight)
                .frame(width: layout.width, height: layout.imageHeight - layout.wallImageHeight, alignment: .bottom)
                .frame(width: layout.width, height: layout.imageHeight - layout.wallImageHeight - layout.floorImageHeight, alignment: .top)
                .clipped()

            roomImage
                .frame(width: layout.width, height: layout.floorHeight / RoomLayout.floorFraction)
                .frame(width: layout.width, height: layout.floorHeight, alignment: .bottom)
                .clipped()
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func captureEntries(_ layout: RoomLayout) -> some View {
        #if os(iOS)
        Button(action: openCamera) {
            objectHitArea(width: layout.width * 0.23, height: layout.imageHeight * 0.115)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("拍照")
        .position(x: layout.width * 0.239, y: layout.y(0.76))

        PhotosPicker(selection: $albumItem, matching: .images) {
            objectHitArea(width: layout.width * 0.39, height: layout.imageHeight * 0.11)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("打开系统相册")
        .position(x: layout.width * 0.578, y: layout.y(0.768))
        #endif
    }

    private func objectHitArea(width: CGFloat, height: CGFloat) -> some View {
        Color.clear
            .frame(width: max(width, 44), height: max(height, 44))
            .contentShape(Rectangle())
    }

    private struct RoomLayout {
        static let imageAspect: CGFloat = 984.0 / 1599.0
        static let wallFraction: CGFloat = 0.32
        static let floorFraction: CGFloat = 0.16

        let width: CGFloat
        let imageHeight: CGFloat
        let wallHeight: CGFloat
        let floorHeight: CGFloat

        var wallImageHeight: CGFloat { imageHeight * Self.wallFraction }
        var floorImageHeight: CGFloat { imageHeight * Self.floorFraction }

        init(viewport: CGSize) {
            width = min(viewport.width * 1.16, viewport.height * Self.imageAspect)
            imageHeight = width / Self.imageAspect
            let extraHeight = max(0, viewport.height - imageHeight)
            wallHeight = imageHeight * Self.wallFraction + extraHeight * 0.45
            floorHeight = imageHeight * Self.floorFraction + extraHeight * 0.55
        }

        func y(_ imagePosition: CGFloat) -> CGFloat {
            wallHeight + imageHeight * imagePosition - wallImageHeight
        }
    }

    #if os(iOS)
    private enum MediaError: String, Identifiable {
        case cameraUnavailable
        case cameraDenied
        case albumReadFailed

        var id: String { rawValue }

        var title: String {
            switch self {
            case .cameraUnavailable: "相机不可用"
            case .cameraDenied: "需要相机权限"
            case .albumReadFailed: "无法打开图片"
            }
        }

        var message: String {
            switch self {
            case .cameraUnavailable: "你可以从相册选一张图片。"
            case .cameraDenied: "在系统设置中允许 I Noticed 使用相机，或从相册选图。"
            case .albumReadFailed: "请从相册重新选择一张图片。"
            }
        }
    }

    private func openCamera() {
        guard !cameraRequestInProgress else { return }

        guard AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil else {
            mediaError = .cameraUnavailable
            return
        }

        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            captureSource = SubjectCaptureView.Source(photo: nil)
        case .notDetermined:
            cameraRequestInProgress = true
            Task {
                let granted = await AVCaptureDevice.requestAccess(for: .video)
                cameraRequestInProgress = false
                guard roomIsVisible, isSelected else { return }

                if granted {
                    captureSource = SubjectCaptureView.Source(photo: nil)
                } else {
                    mediaError = .cameraDenied
                }
            }
        default:
            mediaError = .cameraDenied
        }
    }

    private func loadAlbumItem() async {
        guard let item = albumItem else { return }

        let data = try? await item.loadTransferable(type: Data.self)
        guard !Task.isCancelled, albumItem == item else { return }

        albumItem = nil
        guard roomIsVisible, isSelected else { return }
        if let data {
            captureSource = SubjectCaptureView.Source(photo: data)
        } else {
            mediaError = .albumReadFailed
        }
    }
    #endif
}
