#if os(iOS)
import AVFoundation
import SwiftUI

struct SubjectDetailView: View {
    let id: UUID

    @EnvironmentObject private var album: SubjectAlbumStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let record = album.subject(id)
        let sticker = CombinedSubjectSticker(id: id, word: record?.recognizedWord)
        NavigationStack {
            SubjectDetailContent(word: sticker.word) {
                CombinedSubjectStickerImage(sticker: sticker, resolution: .detail)
            } details: {
                SubjectRecognitionDetails(record: record, retry: { album.recognize(id) })
            }
            .background(DiscoverView.paper.ignoresSafeArea())
            .navigationTitle("图片详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }
                    .tint(.black)
                    .accessibilityLabel("关闭")
                }
            }
        }
    }
}

struct SubjectDetailContent<Artwork: View, Details: View>: View {
    let word: String?
    @ViewBuilder let artwork: () -> Artwork
    @ViewBuilder let details: () -> Details

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                artwork()
                    .scaledToFit()
                    .frame(maxWidth: 300, maxHeight: 275)
                    .padding(.horizontal, 44)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(word.map { Text(verbatim: $0) } ?? Text("提取出的主体"))
                    .accessibilityAddTraits(.isImage)

                details()
            }
            .frame(maxWidth: 520)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
    }
}

struct SubjectRecognitionDetails: View {
    let record: SavedSubject?
    let retry: () -> Void

    @State private var speech = AVSpeechSynthesizer()

    private let ink = Color(red: 0.19, green: 0.14, blue: 0.11)

    var body: some View {
        VStack(spacing: 10) {
            if let record, let word = record.recognizedWord {
                HStack(spacing: 8) {
                    pronunciationButton(for: word)
                    if let meaning = record.meaning {
                        Text(meaning)
                            .font(.title3.weight(.medium))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else if let record, record.recognition != .pending {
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
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .foregroundStyle(ink)
        .onDisappear { speech.stopSpeaking(at: .immediate) }
    }

    private func pronunciationButton(for word: String) -> some View {
        Button {
            speak(word)
        } label: {
            Image(systemName: "speaker.wave.2")
                .font(.subheadline.weight(.semibold))
                .frame(width: 44, height: 44)
                .background(DiscoverView.paper, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("播放英文发音")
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
