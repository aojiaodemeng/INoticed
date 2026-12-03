import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ProfileEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var nickname: String
    @State private var avatarData: Data
    @State private var photoItem: PhotosPickerItem?
    @State private var showsPhotoError = false

    let onSave: (String, Data) -> Void

    init(nickname: String, avatarData: Data, onSave: @escaping (String, Data) -> Void) {
        _nickname = State(initialValue: nickname)
        _avatarData = State(initialValue: avatarData)
        self.onSave = onSave
    }

    private var trimmedName: String { nickname.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 14) {
                    ProfileAvatar(name: trimmedName, data: avatarData, size: 56)

                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Text("更换头像")
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.borderless)

                    if photoItem != nil {
                        ProgressView()
                            .accessibilityLabel("正在载入头像")
                    }
                }
                if !avatarData.isEmpty {
                    Button("移除头像", role: .destructive) {
                        photoItem = nil
                        avatarData = Data()
                    }
                }
            }

            Section("昵称") {
                TextField("输入昵称", text: $nickname)
                    .accessibilityLabel("昵称")
                if trimmedName.count > 20 {
                    Text("昵称最多可输入 20 个字符。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("编辑资料")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("保存") {
                    onSave(trimmedName, avatarData)
                    dismiss()
                }
                .disabled(trimmedName.count > 20 || photoItem != nil)
            }
        }
        .task(id: photoItem) {
            await loadAvatar()
        }
        .alert("无法打开图片", isPresented: $showsPhotoError) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请从相册重新选择一张图片。")
        }
    }

    private func loadAvatar() async {
        guard let item = photoItem else { return }
        let data = try? await item.loadTransferable(type: Data.self)
        guard !Task.isCancelled, photoItem == item else { return }

        let thumbnail = await Task.detached(priority: .userInitiated) {
            data.flatMap(Self.makeAvatarThumbnail)
        }.value
        guard !Task.isCancelled, photoItem == item else { return }

        photoItem = nil
        if let thumbnail {
            avatarData = thumbnail
        } else {
            showsPhotoError = true
        }
    }

    private nonisolated static func makeAvatarThumbnail(_ data: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 672
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { return nil }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }

        let properties = [kCGImageDestinationLossyCompressionQuality: 0.82] as CFDictionary
        CGImageDestinationAddImage(destination, image, properties)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}

struct ProfileAvatar: View {
    let name: String
    let data: Data
    let size: CGFloat
    var animatesPlaceholder = false

    private var photo: CGImage? {
        guard !data.isEmpty, let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    var body: some View {
        let photo = photo
        return Group {
            if let photo {
                Image(decorative: photo, scale: 1)
                    .resizable()
                    .scaledToFill()
            } else if animatesPlaceholder {
                AnimatedProfileAvatar()
            } else {
                Color(red: 0.07, green: 0.51, blue: 0.55)
                    .overlay {
                        Text(name.first.map(String.init) ?? "我")
                            .font(.system(size: size * 0.42, weight: .bold))
                            .foregroundStyle(.white)
                    }
            }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: photo == nil && animatesPlaceholder ? 0 : size * 0.33))
        .accessibilityHidden(true)
    }
}
