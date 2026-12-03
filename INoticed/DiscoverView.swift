import SwiftUI

#if os(iOS)
import AVFoundation
import PhotosUI
import UIKit
#endif

struct DiscoverView: View {
    static let accent = Color(red: 167.0 / 255, green: 73.0 / 255, blue: 50.0 / 255)
    static let paper = Color(red: 250.0 / 255, green: 243.0 / 255, blue: 233.0 / 255)

    private static let roomPaper = Color(.sRGB, red: 246.0 / 255, green: 238.0 / 255, blue: 232.0 / 255)
    private static let roomInk = Color(red: 51.0 / 255, green: 40.0 / 255, blue: 33.0 / 255)
    private static let roomAccent = Color(red: 137.0 / 255, green: 68.0 / 255, blue: 48.0 / 255)
    private static let cardPaper = Color(red: 1, green: 252.0 / 255, blue: 248.0 / 255)

    let isSelected: Bool

    @EnvironmentObject private var album: SubjectAlbumStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var roomIsVisible = false

    #if os(iOS)
    @Environment(\.openURL) private var openURL
    @State private var cameraRequestInProgress = false
    @State private var albumItem: PhotosPickerItem?
    @State private var captureSource: SubjectCaptureView.Source?
    @State private var selectedPhoto: SavedSubject?
    @State private var mediaError: MediaError?
    #endif

    var body: some View {
        VStack(spacing: 0) {
            Text("I Noticed")
                .font(.system(.title, design: .serif, weight: .semibold))
                .foregroundStyle(Self.roomInk)
                .accessibilityAddTraits(.isHeader)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .padding(.top, 8)

            room

            #if os(iOS)
            captureEntries
            #endif
        }
        .frame(maxWidth: 440)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.roomPaper.ignoresSafeArea())
        .onAppear { roomIsVisible = true }
        .onDisappear { roomIsVisible = false }
        #if os(iOS)
        .toolbarBackground(Self.roomPaper, for: .tabBar)
        .sheet(item: $selectedPhoto) { photo in
            SubjectDetailView(id: photo.id)
        }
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
            let size = geometry.size
            ZStack {
                Image("DiscoverRoomCharacter")
                    .resizable()
                    .scaledToFit()
                    .frame(width: size.width * 0.97, height: size.height * 0.61, alignment: .bottom)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, size.height * 0.04)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)

                photoWall(width: min(size.width * 0.45, size.height * 0.38))
                    .padding(.top, size.height * 0.15)
                    .padding(.trailing, size.width * 0.12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel("照片墙")
            }
        }
    }

    private var wallPhotos: [SavedSubject] {
        let recognized = album.subjects.filter { $0.recognition == .recognized && $0.word?.isEmpty == false }
        return Array(recognized.sorted {
            if $0.capturedAt == $1.capturedAt { return $0.id.uuidString < $1.id.uuidString }
            return $0.capturedAt > $1.capturedAt
        }.prefix(3))
    }

    private func photoWall(width: CGFloat) -> some View {
        let photos = wallPhotos
        let printWidth = max(0, (width - 12) / 2)
        return ZStack(alignment: .topLeading) {
            if photos.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "photo")
                        .accessibilityHidden(true)
                    Text("拍下一件身边的东西，贴上你的第一张照片。")
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .font(.footnote)
                .foregroundStyle(Self.roomInk.opacity(0.78))
                .padding(10)
                .frame(width: width, alignment: .center)
                .frame(minHeight: 120)
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(Self.roomAccent.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                }
                .rotationEffect(.degrees(-3))
                .transition(.opacity)
            } else {
                ForEach(Array(photos.enumerated()), id: \.element.id) { index, photo in
                    let placement = photoPlacement(index: index, printWidth: printWidth)
                    wallPhoto(photo, width: printWidth, taped: index == 0)
                        .rotationEffect(.degrees(placement.tilt))
                        .offset(x: placement.x, y: placement.y)
                        .transition(.opacity)
                }
            }
        }
        .frame(width: width, height: max(120, printWidth * 2 + 72), alignment: .topLeading)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: photos.map(\.id))
    }

    private func photoPlacement(index: Int, printWidth: CGFloat) -> (x: CGFloat, y: CGFloat, tilt: Double) {
        switch index {
        case 0: (0, 0, -5)
        case 1: (printWidth + 12, 12, 5)
        default: (printWidth + 6, printWidth + 47, -2)
        }
    }

    @ViewBuilder
    private func wallPhoto(_ photo: SavedSubject, width: CGFloat, taped: Bool) -> some View {
        #if os(iOS)
        Button {
            selectedPhoto = photo
        } label: {
            photoPrint(photo, width: width, taped: taped)
        }
        .buttonStyle(.plain)
        .accessibilityHint("打开词卡")
        #else
        photoPrint(photo, width: width, taped: taped)
        #endif
    }

    private func photoPrint(_ photo: SavedSubject, width: CGFloat, taped: Bool) -> some View {
        let imageWidth = max(0, width - 8)
        return VStack(alignment: .leading, spacing: 4) {
            StoredSubjectImage(id: photo.id, thumbnail: true)
                .scaledToFit()
                .padding(4)
                .frame(width: imageWidth, height: imageWidth)
                .background(Self.roomPaper)
                .accessibilityHidden(true)

            Text(photo.word ?? "")
                .font(.system(.caption, design: .serif, weight: .semibold))
                .foregroundStyle(Self.roomInk)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 4)
        .padding(.top, 4)
        .padding(.bottom, 6)
        .frame(width: width, alignment: .leading)
        .background(Self.cardPaper, in: RoundedRectangle(cornerRadius: 2))
        .overlay {
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(Self.roomInk.opacity(0.1), lineWidth: 1)
        }
        .shadow(color: Self.roomInk.opacity(0.16), radius: 5, x: 1, y: 4)
        .overlay(alignment: .top) {
            if taped {
                Rectangle()
                    .fill(Color(red: 0.84, green: 0.73, blue: 0.58).opacity(0.7))
                    .frame(width: 27, height: 10)
                    .rotationEffect(.degrees(8))
                    .offset(y: -5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityLabel([photo.word, photo.meaning].compactMap { $0 }.joined(separator: "，"))
    }

    #if os(iOS)
    private var captureEntries: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 9) {
                albumButton
                cameraButton
            }
            VStack(alignment: .trailing, spacing: 9) {
                albumButton
                cameraButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .padding(.horizontal, 19)
        .padding(.bottom, 16)
    }

    private var albumButton: some View {
        PhotosPicker(selection: $albumItem, matching: .images) {
            captureLabel("相册选图", systemImage: "photo", primary: false)
        }
        .buttonStyle(.plain)
    }

    private var cameraButton: some View {
        Button(action: openCamera) {
            captureLabel("拍照识词", systemImage: "camera", primary: true)
        }
        .buttonStyle(.plain)
    }

    private func captureLabel(_ title: LocalizedStringKey, systemImage: String, primary: Bool) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(primary ? Self.cardPaper : Self.roomAccent)
            .padding(.horizontal, 14)
            .frame(minHeight: 46)
            .background(primary ? Self.roomAccent : Self.cardPaper, in: Capsule())
            .overlay {
                Capsule().strokeBorder(Self.roomAccent.opacity(primary ? 1 : 0.16), lineWidth: 1)
            }
            .shadow(color: Self.roomInk.opacity(0.12), radius: 7, x: 0, y: 4)
            .contentShape(Capsule())
    }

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
