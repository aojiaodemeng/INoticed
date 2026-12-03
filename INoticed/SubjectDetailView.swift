#if os(iOS)
import AVFoundation
import SwiftUI

struct SubjectDetailView: View {
    let id: UUID

    @EnvironmentObject private var album: SubjectAlbumStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    StoredSubjectImage(id: id, thumbnail: false)
                        .scaledToFit()
                        .frame(maxWidth: 420, minHeight: 200, maxHeight: 380)
                        .accessibilityLabel("提取出的主体")

                    SubjectWordCard(record: album.subject(id), retry: { album.recognize(id) })
                }
                .frame(maxWidth: 520)
                .padding(24)
                .frame(maxWidth: .infinity)
            }
            .background(DiscoverView.paper.ignoresSafeArea())
            .navigationTitle("图片详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
        }
    }
}

struct SubjectWordCard: View {
    let record: SavedSubject?
    let retry: () -> Void

    @State private var speech = AVSpeechSynthesizer()

    private let ink = Color(red: 0.19, green: 0.14, blue: 0.11)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let record, record.recognition == .recognized, let word = record.word {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(word)
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)

                    Button {
                        speak(word)
                    } label: {
                        Image(systemName: "speaker.wave.2")
                            .font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .background(DiscoverView.paper, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("播放英文发音")
                }
                if let meaning = record.meaning {
                    Text(meaning)
                        .font(.title3)
                }
            } else if record?.recognition == .unrecognized {
                Text("暂未识别到英文词")
                    .font(.headline)
                Button("重新识别", action: retry)
                    .buttonStyle(.bordered)
            } else if record != nil {
                ProgressView("正在识别")
                    .font(.subheadline)
            } else {
                ProgressView("正在存入图册")
                    .font(.subheadline)
            }

            if record != nil {
                Label(record?.category.map { "已归入 · \($0)" } ?? "已存入图册", systemImage: "checkmark.circle")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(red: 0.28, green: 0.41, blue: 0.33))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .background(.white.opacity(0.75), in: RoundedRectangle(cornerRadius: 22))
        .foregroundStyle(ink)
        .onDisappear { speech.stopSpeaking(at: .immediate) }
    }

    private func speak(_ word: String) {
        speech.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: word)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = 0.42
        speech.speak(utterance)
    }
}
#endif
