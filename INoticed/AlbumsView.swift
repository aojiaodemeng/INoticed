import SwiftUI

struct AlbumsView: View {
    struct Album: Identifiable {
        let title: String
        let photos: [SavedSubject]

        var id: String { title }

        var orderedPhotos: [SavedSubject] {
            photos.sorted { $0.capturedAt > $1.capturedAt }
        }
    }

    @EnvironmentObject private var library: SubjectAlbumStore
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var wallTransition
    @State private var presentedWall: WallRoute?

    static let paper = Color(red: 244.0 / 255, green: 244.0 / 255, blue: 243.0 / 255)
    private let card = Color(red: 231.0 / 255, green: 231.0 / 255, blue: 228.0 / 255)
    private let ink = Color(red: 32.0 / 255, green: 32.0 / 255, blue: 31.0 / 255)
    private let mutedInk = Color(red: 92.0 / 255, green: 92.0 / 255, blue: 89.0 / 255)

    var body: some View {
        ZStack {
            ScrollView {
                content
            }
            .allowsHitTesting(presentedWall == nil)
            .accessibilityHidden(presentedWall != nil)

            if let presentedWall {
                inPlaceWall(presentedWall)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .background(Self.paper.ignoresSafeArea())
        .foregroundStyle(ink)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(presentedWall == nil ? .visible : .hidden, for: .navigationBar)
        #endif
    }

    private var content: some View {
        let allPhotos = library.subjects.sorted { $0.capturedAt > $1.capturedAt }
        let categorized = allPhotos.filter { $0.category != nil }
        let populatedAlbums = Dictionary(grouping: categorized) { $0.category ?? "" }
            .map { Album(title: $0.key, photos: $0.value) }
            .sorted {
                ($0.photos.first?.capturedAt ?? .distantPast) > ($1.photos.first?.capturedAt ?? .distantPast)
            }

        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 12) {
                    Text("图册")
                        .font(.system(.largeTitle, weight: .bold))
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: 0)

                    if !allPhotos.isEmpty {
                        wallLink(WallRoute(source: .all, title: "全部", photos: allPhotos)) {
                            Text("查看全部")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(DiscoverView.accent)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                        }
                    }
                }

                if !populatedAlbums.isEmpty {
                    Text("\(populatedAlbums.count) 个场景")
                        .font(.subheadline)
                        .foregroundStyle(mutedInk)
                }
            }

            if populatedAlbums.isEmpty {
                Text(allPhotos.isEmpty ? "拍下的图片会按场景整理到这里。" : "已存入图片，可在「全部」查看。")
                    .font(.subheadline)
                    .foregroundStyle(mutedInk)
            } else {
                ForEach(populatedAlbums) { album in
                    wallLink(WallRoute(source: .album(album.id), title: album.title, photos: album.orderedPhotos)) {
                        albumCard(album)
                    }
                }
            }
        }
        .frame(maxWidth: 510, alignment: .leading)
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 28)
        .frame(maxWidth: .infinity)
    }

    private struct WallRoute {
        enum Source: Hashable {
            case all
            case album(String)
        }

        let source: Source
        let title: String
        let photos: [SavedSubject]
    }

    @ViewBuilder
    private func wallLink<Label: View>(
        _ route: WallRoute,
        @ViewBuilder label: () -> Label
    ) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), !reduceMotion {
            NavigationLink {
                wallPage(route)
                    .navigationTitle(route.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.visible, for: .navigationBar)
                    .navigationTransition(.zoom(sourceID: route.source, in: wallTransition))
            } label: {
                label()
                    .matchedTransitionSource(id: route.source, in: wallTransition)
            }
            .buttonStyle(.plain)
        } else {
            inPlaceWallButton(route, label: label)
        }
        #else
        inPlaceWallButton(route, label: label)
        #endif
    }

    private func inPlaceWallButton<Label: View>(
        _ route: WallRoute,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button {
            showWall(route)
        } label: {
            if reduceMotion {
                label()
            } else if presentedWall?.source == route.source {
                // 展开时保留原入口的布局，返回时缩回同一位置。
                label().hidden()
            } else {
                label()
                    .matchedGeometryEffect(id: route.source, in: wallTransition)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func inPlaceWall(_ route: WallRoute) -> some View {
        let wall = VStack(spacing: 0) {
            HStack {
                Button {
                    showWall(nil)
                } label: {
                    Image(systemName: "chevron.backward")
                        .font(.body.weight(.semibold))
                        .frame(width: 48, height: 44)
                        .contentShape(Rectangle())
                }
                .foregroundStyle(DiscoverView.accent)
                .buttonStyle(.plain)
                .accessibilityLabel("返回图册")

                Spacer()
            }
            .overlay {
                Text(route.title)
                    .font(.headline)
                    .lineLimit(1)
                    .padding(.horizontal, 48)
                    .allowsHitTesting(false)
                    .accessibilityAddTraits(.isHeader)
            }

            wallPage(route)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.paper.ignoresSafeArea())

        if reduceMotion {
            wall
        } else {
            wall.matchedGeometryEffect(id: route.source, in: wallTransition)
        }
    }

    @ViewBuilder
    private func wallPage(_ route: WallRoute) -> some View {
        switch route.source {
        case .all:
            #if os(iOS)
            AllPhotosView()
            #else
            PhotoWallView(photos: route.photos)
            #endif
        case .album:
            PhotoWallView(photos: route.photos)
        }
    }

    private func showWall(_ route: WallRoute?) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.94)) {
            presentedWall = route
        }
    }

    private func albumCard(_ album: Album) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(album.title)
                    .font(.title3.weight(.semibold))

                Spacer(minLength: 0)

                Text("\(album.photos.count) 张")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(mutedInk)
            }

            photoStack(Array(album.orderedPhotos.prefix(3)))
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 13)
        .background(card, in: RoundedRectangle(cornerRadius: 24))
        .overlay {
            RoundedRectangle(cornerRadius: 24)
                .strokeBorder(.white.opacity(0.65))
        }
        .contentShape(RoundedRectangle(cornerRadius: 24))
        .accessibilityElement(children: .combine)
    }

    private func photoStack(_ photos: [SavedSubject]) -> some View {
        GeometryReader { geometry in
            let width = min(geometry.size.width * 0.35, 124)
            let height = width * 1.24
            let center = Double(photos.count - 1) / 2

            ZStack {
                ForEach(photos.indices, id: \.self) { index in
                    let step = Double(index) - center

                    StoredSubjectImage(id: photos[index].id, thumbnail: true)
                        .scaledToFit()
                        .padding(8)
                        .frame(width: width, height: height)
                        .rotationEffect(.degrees(step * 8))
                        .offset(x: width * 0.77 * step, y: abs(step) * 8)
                        .shadow(color: .black.opacity(0.13), radius: 4, y: 2)
                        .zIndex(-abs(step))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 171)
    }
}
