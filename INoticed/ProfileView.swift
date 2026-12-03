import SwiftUI

struct ProfileView: View {
    @AppStorage("profile.nickname") private var nickname = ""
    @AppStorage("profile.avatar") private var avatarData = Data()
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var confirmationID: UUID?

    private var isDark: Bool { colorScheme == .dark }
    private var ink: Color { isDark ? Color(red: 0.96, green: 0.96, blue: 0.97) : Color(red: 0.12, green: 0.13, blue: 0.15) }
    private var mutedInk: Color { isDark ? Color(red: 0.73, green: 0.75, blue: 0.79) : Color(red: 0.38, green: 0.39, blue: 0.42) }
    private var surface: Color { isDark ? Color(red: 0.16, green: 0.18, blue: 0.21) : .white }
    private var softSurface: Color { isDark ? Color(red: 0.23, green: 0.25, blue: 0.28) : Color(red: 0.95, green: 0.96, blue: 0.97) }
    private var citrus: Color { isDark ? Color(red: 0.87, green: 0.91, blue: 0.50) : Color(red: 0.94, green: 0.95, blue: 0.64) }
    private let citrusInk = Color(red: 0.16, green: 0.18, blue: 0.09)

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                identity
                languageBanner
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
            ProfileAvatar(name: nickname, data: avatarData, size: 67)
                .rotationEffect(.degrees(-5))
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
                    .offset(x: 12, y: -10)
                }
                .padding(.bottom, 5)

            Text(nickname.isEmpty ? "访客" : nickname)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            Text("本机资料")
                .font(.caption.weight(.semibold))
                .foregroundStyle(citrusInk)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(citrus, in: Capsule())
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 22)
        .padding(.top, 49)
        .padding(.bottom, 41)
        .overlay(alignment: .top) {
            if confirmationID != nil {
                Label("资料已更新", systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(mutedInk)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(surface, in: Capsule())
                    .padding(.top, 12)
                    .allowsHitTesting(false)
            }
        }
    }

    private var languageBanner: some View {
        NavigationLink {
            preferences
        } label: {
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("我在学英语")
                        .font(.title3.bold())
                    Text("语言偏好")
                        .font(.subheadline)
                        .foregroundStyle(mutedInk)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if !dynamicTypeSize.isAccessibilitySize {
                    languageCollage
                }
            }
            .padding(.leading, 19)
            .padding(.trailing, 11)
            .frame(minHeight: 107)
            .background(alignment: .trailing) {
                if !dynamicTypeSize.isAccessibilitySize {
                    ZStack(alignment: .trailing) {
                        RoundedRectangle(cornerRadius: 20)
                            .fill(isDark ? Color(red: 0.27, green: 0.28, blue: 0.19) : Color(red: 0.97, green: 0.96, blue: 0.83))
                            .frame(width: 163, height: 153)
                            .rotationEffect(.degrees(21))
                            .offset(x: 14, y: 4)
                        Rectangle()
                            .fill(isDark ? Color(red: 0.35, green: 0.40, blue: 0.24) : Color(red: 0.86, green: 0.91, blue: 0.58))
                            .frame(width: 122, height: 88)
                            .rotationEffect(.degrees(-30))
                            .offset(x: 20, y: 35)
                    }
                }
            }
            .background(surface)
            .clipShape(.rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
            .shadow(color: .black.opacity(isDark ? 0.22 : 0.07), radius: 12, y: 7)
        }
        .buttonStyle(.plain)
    }

    private var languageCollage: some View {
        ZStack {
            collagePhoto("AlbumBookshelf", size: 64)
                .offset(x: 22, y: 5)
            collagePhoto("AlbumSideboard", size: 40)
                .offset(x: -27, y: -18)
        }
        .frame(width: 122, height: 77)
        .accessibilityHidden(true)
    }

    private func collagePhoto(_ name: String, size: CGFloat) -> some View {
        Image(name)
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .clipShape(Circle())
            .overlay { Circle().strokeBorder(surface, lineWidth: 2) }
            .shadow(color: .black.opacity(0.10), radius: 4, y: 2)
    }

    private var menu: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("通用")
                .font(.caption)
                .foregroundStyle(mutedInk)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                NavigationLink {
                    account
                } label: {
                    menuRow("账号管理", subtitle: "管理本机个人资料", icon: "key.fill")
                }
                NavigationLink {
                    preferences
                } label: {
                    menuRow("偏好设置", subtitle: "查看母语和学习语言", icon: "slider.horizontal.3")
                }
                NavigationLink {
                    privacy
                } label: {
                    menuRow("隐私与数据", subtitle: "了解照片和识词记录的存储方式", icon: "shield")
                }
            }
            .buttonStyle(.plain)
            .padding(.vertical, 4)
            .background(surface, in: .rect(cornerRadius: 21))
        }
    }

    private func menuRow(_ title: LocalizedStringKey, subtitle: LocalizedStringKey, icon: String) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .medium))
                .frame(width: 39, height: 39)
                .background(softSurface, in: .rect(cornerRadius: 12))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(subtitle).font(.footnote).foregroundStyle(mutedInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            chevron
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .frame(minHeight: 68)
        .contentShape(Rectangle())
    }

    private var account: some View {
        detailPage("账号管理") {
            NavigationLink {
                editor
            } label: {
                HStack {
                    Text("编辑头像和昵称")
                    Spacer()
                    chevron
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(surface, in: .rect(cornerRadius: 21))

            Text("头像和昵称保存在本机。")
                .font(.footnote)
                .foregroundStyle(mutedInk)
        }
    }

    private var editor: some View {
        ProfileEditorView(nickname: nickname, avatarData: avatarData) { name, image in
            nickname = name
            avatarData = image
            confirmationID = UUID()
        }
    }

    private var preferences: some View {
        detailPage("偏好设置") {
            Text("语言偏好")
                .font(.caption)
                .foregroundStyle(mutedInk)
                .accessibilityAddTraits(.isHeader)

            VStack(spacing: 0) {
                LabeledContent("母语", value: "简体中文")
                    .frame(minHeight: 44)
                LabeledContent("学习语言", value: "英语")
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 14)
            .background(surface, in: .rect(cornerRadius: 21))

            Text("当前版本使用简体中文显示释义，并提供英语词卡和发音。")
                .font(.footnote)
                .foregroundStyle(mutedInk)

            NavigationLink {
                detailPage("使用帮助") {
                    Text("无法打开相机时，可在系统设置中检查相机权限，或从「发现」打开系统相册选图。")
                }
            } label: {
                HStack {
                    Text("使用帮助")
                    Spacer()
                    chevron
                }
                .frame(minHeight: 44)
                .padding(.horizontal, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .background(surface, in: .rect(cornerRadius: 21))
        }
    }

    private var privacy: some View {
        detailPage("隐私与数据") {
            Text("主体照片、缩略图、识词记录和个人资料都保存在本机。可以在「图册」中回看已保存的照片和词卡。")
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
