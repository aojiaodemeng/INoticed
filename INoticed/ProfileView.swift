import SwiftUI

struct ProfileView: View {
    let selectLanguage: (ProfileLanguagePreference) -> Void

    @AppStorage("profile.nickname") private var nickname = ""
    @AppStorage("profile.avatar") private var avatarData = Data()
    private var languages = ProfileLanguages()
    @EnvironmentObject private var album: SubjectAlbumStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var confirmationID: UUID?
    @State private var menuNotice: MenuNotice?
    @State private var isClearConfirmationPresented = false

    private struct MenuNotice: Identifiable {
        let id = UUID()
        let title: LocalizedStringKey
        let message: LocalizedStringKey
    }

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { isDark ? Color(red: 0.96, green: 0.96, blue: 0.97) : Color(red: 0.12, green: 0.13, blue: 0.15) }
    private var mutedInk: Color { isDark ? Color(red: 0.73, green: 0.75, blue: 0.79) : Color(red: 0.38, green: 0.39, blue: 0.42) }
    private var surface: Color { isDark ? Color(red: 0.16, green: 0.18, blue: 0.21) : .white }
    private var softSurface: Color { isDark ? Color(red: 0.23, green: 0.25, blue: 0.28) : Color(red: 0.95, green: 0.96, blue: 0.97) }
    private var citrus: Color { isDark ? Color(red: 0.87, green: 0.91, blue: 0.50) : Color(red: 0.94, green: 0.95, blue: 0.64) }
    private let citrusInk = Color(red: 0.16, green: 0.18, blue: 0.09)

    init(selectLanguage: @escaping (ProfileLanguagePreference) -> Void) {
        self.selectLanguage = selectLanguage
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                identity
                languagePreferences
                    .padding(.bottom, 24)
                menu
            }
            .frame(maxWidth: 480)
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity)
        }
        .background(paper.ignoresSafeArea())
        .foregroundStyle(ink)
        .alert(item: $menuNotice) { notice in
            Alert(title: Text(notice.title), message: Text(notice.message), dismissButton: .default(Text("好")))
        }
        .task(id: confirmationID) {
            guard confirmationID != nil else { return }
            do {
                try await Task.sleep(for: .seconds(2.5))
                confirmationID = nil
            } catch {
                // A newer confirmation or navigating away cancels this timer.
            }
        }
    }

    private var paper: some View {
        LinearGradient(
            stops: [
                .init(color: isDark ? Color(red: 0.14, green: 0.15, blue: 0.17) : Color(red: 0.99, green: 0.98, blue: 0.97), location: 0),
                .init(color: isDark ? Color(red: 0.11, green: 0.12, blue: 0.14) : Color(red: 0.97, green: 0.96, blue: 0.95), location: 0.61)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var identity: some View {
        VStack(spacing: 8) {
            ProfileAvatar(name: nickname, data: avatarData, size: 160, animatesPlaceholder: true)
                .overlay(alignment: .topTrailing) {
                    NavigationLink {
                        editor
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(citrusInk)
                            .frame(width: 28, height: 28)
                            .background(citrus, in: Circle())
                            .overlay { Circle().strokeBorder(surface, lineWidth: 2) }
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("编辑头像和昵称")
                }

            Text(nickname.isEmpty ? "访客" : nickname)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, 22)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 36)
        .padding(.bottom, 28)
        .overlay(alignment: .top) {
            if confirmationID != nil {
                Label("资料已更新", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(mutedInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(surface, in: Capsule())
                    .padding(.top, 8)
                    .allowsHitTesting(false)
            }
        }
    }

    private var languagePreferences: some View {
        HStack(spacing: 0) {
            ForEach(ProfileLanguagePreference.allCases, id: \.self) { preference in
                Button {
                    selectLanguage(preference)
                } label: {
                    VStack(spacing: 3) {
                        Text(preference.title)
                            .font(.body.weight(.semibold))
                        Text(languages[preference].title)
                            .font(.footnote)
                            .foregroundStyle(mutedInk)
                    }
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 11)
                    .frame(maxWidth: .infinity, minHeight: 107)
                    .contentShape(Rectangle())
                }
            }
        }
        .buttonStyle(.plain)
        .overlay {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(mutedInk)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .background {
            RoundedRectangle(cornerRadius: 21)
                .fill(surface)
                .shadow(color: .black.opacity(isDark ? 0.22 : 0.07), radius: 12, y: 7)
        }
    }

    private var menu: some View {
        VStack(spacing: 20) {
            menuGroup("通用") {
                Button {
                    isClearConfirmationPresented = true
                } label: {
                    menuRow(album.isClearing ? "正在清除…" : "清除缓存", icon: "trash")
                }
                .disabled(album.isClearing)
                .confirmationDialog("清除本机照片结果？", isPresented: $isClearConfirmationPresented,
                                    titleVisibility: .visible) {
                    Button("清除照片结果", role: .destructive) {
                        Task { await clearPhotoResults() }
                    }
                    Button("取消", role: .cancel) {}
                } message: {
                    Text("会删除 App 内拍照和选图保存的照片、贴纸和识词记录。清除后无法恢复。")
                }
            }

            menuGroup("支持") {
                NavigationLink {
                    help
                } label: {
                    menuRow("帮助与客服", icon: "questionmark.circle", showsChevron: true)
                }
                NavigationLink {
                    about
                } label: {
                    menuRow("关于我们", icon: "info.circle", showsChevron: true)
                }
            }

            menuGroup("账号") {
                Button {
                    menuNotice = MenuNotice(title: "退出登录", message: "当前以访客身份使用，没有可退出的登录会话。")
                } label: {
                    menuRow("退出登录", icon: "rectangle.portrait.and.arrow.right")
                }
                Button {
                    menuNotice = MenuNotice(title: "注销账号", message: "当前以访客身份使用，没有可注销的账号。")
                } label: {
                    menuRow("注销账号", icon: "person.crop.circle.badge.minus")
                        .foregroundStyle(.red)
                }
            }
        }
    }

    private func clearPhotoResults() async {
        guard !album.isClearing else { return }
        do {
            try await album.removeAllSubjects()
            URLCache.shared.removeAllCachedResponses()
            StickerPeelArtwork.clearCaches()
            menuNotice = MenuNotice(title: "照片结果已清除", message: "本机图册和贴纸桶已清空。")
        } catch {
            menuNotice = MenuNotice(title: "清除未完成", message: "部分数据可能仍在本机，请重试。")
        }
    }

    private func menuGroup(_ title: LocalizedStringKey, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.caption)
                .foregroundStyle(mutedInk)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0, content: content)
                .buttonStyle(.plain)
                .padding(.vertical, 4)
                .background(surface, in: .rect(cornerRadius: 21))
        }
    }

    private func menuRow(_ title: LocalizedStringKey, icon: String, showsChevron: Bool = false) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 39, height: 39)
                .background(softSurface, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)

            Text(title)
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .leading)

            if showsChevron { chevron }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }

    private var editor: some View {
        ProfileEditorView(nickname: nickname, avatarData: avatarData) { name, image in
            nickname = name
            avatarData = image
            confirmationID = UUID()
        }
    }

    private var help: some View {
        detailPage("帮助与客服") {
            Text("在首页拍照或从相册选图，识别结果会保存到图册。")
            Text("无法打开相机时，可在系统设置里检查相机权限，或从首页选图。")
            Text("人工客服暂未接入。")
                .font(.footnote)
                .foregroundStyle(mutedInk)
        }
    }

    private var about: some View {
        detailPage("关于我们") {
            Text("I Noticed")
                .font(.title2.bold())
                .accessibilityAddTraits(.isHeader)
            Text("拍下身边的事物，学习它们的英文名称和发音。")
            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                Text("版本 \(version)")
                    .font(.footnote)
                    .foregroundStyle(mutedInk)
            }
        }
    }

    private func detailPage<Content: View>(
        _ title: LocalizedStringKey,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12, content: content)
                .frame(maxWidth: 480, alignment: .leading)
                .padding(16)
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(ink)
        .background(paper.ignoresSafeArea())
        .navigationTitle(title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        #endif
    }

    private var chevron: some View {
        Image(systemName: "chevron.forward")
            .font(.system(size: 12, weight: .semibold))
            .accessibilityHidden(true)
    }
}
