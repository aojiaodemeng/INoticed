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
    @Namespace private var photoTransition
    @State private var presentedPhotos: PhotoRoute?

    static let paper = Color(red: 244.0 / 255, green: 244.0 / 255, blue: 243.0 / 255)
    private let card = Color(red: 231.0 / 255, green: 231.0 / 255, blue: 228.0 / 255)
    private let ink = Color(red: 32.0 / 255, green: 32.0 / 255, blue: 31.0 / 255)
    private let mutedInk = Color(red: 92.0 / 255, green: 92.0 / 255, blue: 89.0 / 255)

    var body: some View {
        ZStack {
            ScrollView {
                content
            }
            .allowsHitTesting(presentedPhotos == nil)
            .accessibilityHidden(presentedPhotos != nil)

            if let presentedPhotos {
                inPlacePhotoPage(presentedPhotos)
                    .transition(.opacity)
                    .zIndex(1)
            }
        }
        .background(Self.paper.ignoresSafeArea())
        .foregroundStyle(ink)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(presentedPhotos == nil ? .visible : .hidden, for: .navigationBar)
        #endif
    }

    private var content: some View {
        let hasPhotos = !library.subjects.isEmpty
        let categorized = library.subjects.filter { $0.category != nil }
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

                    if hasPhotos {
                        photoLink(.all) {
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
                Text(hasPhotos ? "已存入图片，可在「全部」查看。" : "拍下的图片会按场景整理到这里。")
                    .font(.subheadline)
                    .foregroundStyle(mutedInk)
            } else {
                ForEach(populatedAlbums) { album in
                    photoLink(.album(album.title)) {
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

    private enum PhotoRoute: Hashable {
        case all
        case album(String)

        var category: String? {
            switch self {
            case .all: nil
            case .album(let category): category
            }
        }

        var title: String { category ?? "全部" }
    }

    @ViewBuilder
    private func photoLink<Label: View>(
        _ route: PhotoRoute,
        @ViewBuilder label: () -> Label
    ) -> some View {
        #if os(iOS)
        if #available(iOS 18.0, *), !reduceMotion {
            NavigationLink {
                PhotoGridView(category: route.category)
                    .navigationTitle(route.title)
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.visible, for: .navigationBar)
                    .navigationTransition(.zoom(sourceID: route, in: photoTransition))
            } label: {
                label()
                    .matchedTransitionSource(id: route, in: photoTransition)
            }
            .buttonStyle(.plain)
        } else {
            inPlacePhotoButton(route, label: label)
        }
        #else
        inPlacePhotoButton(route, label: label)
        #endif
    }

    private func inPlacePhotoButton<Label: View>(
        _ route: PhotoRoute,
        @ViewBuilder label: () -> Label
    ) -> some View {
        Button {
            showPhotos(route)
        } label: {
            if reduceMotion {
                label()
            } else if presentedPhotos == route {
                // 展开时保留原入口的布局，返回时缩回同一位置。
                label().hidden()
            } else {
                label()
                    .matchedGeometryEffect(id: route, in: photoTransition)
            }
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func inPlacePhotoPage(_ route: PhotoRoute) -> some View {
        let page = VStack(spacing: 0) {
            HStack {
                Button {
                    showPhotos(nil)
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

            PhotoGridView(category: route.category)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Self.paper.ignoresSafeArea())

        if reduceMotion {
            page
        } else {
            page.matchedGeometryEffect(id: route, in: photoTransition)
        }
    }

    private func showPhotos(_ route: PhotoRoute?) {
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.94)) {
            presentedPhotos = route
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
