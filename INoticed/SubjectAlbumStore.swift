import Foundation
import Combine

nonisolated struct SavedSubject: Codable, Sendable, Identifiable {
    enum RecognitionState: String, Codable, Sendable {
        case pending
        case recognized
        case unrecognized
    }

    let id: UUID
    let capturedAt: Date
    var recognition: RecognitionState = .pending
    var word: String?
    var meaning: String?
    var category: String?
}

@MainActor
final class SubjectAlbumStore: ObservableObject {
    @Published private(set) var subjects: [SavedSubject] = []

    private let disk = SubjectAlbumDisk()
    private var loaded = false
    private var recognitionInProgress: Set<UUID> = []

    func load() async {
        guard !loaded else { return }
        loaded = true
        let stored = await disk.load()
        let existingIDs = Set(subjects.map(\.id))
        subjects.append(contentsOf: stored.filter { !existingIDs.contains($0.id) })

        for subject in subjects where subject.recognition == .pending {
            recognize(subject.id)
        }
    }

    func subject(_ id: UUID) -> SavedSubject? {
        subjects.first { $0.id == id }
    }

    func imageData(for id: UUID, thumbnail: Bool = false) async -> Data? {
        await disk.imageData(for: id, thumbnail: thumbnail)
    }

    func save(id: UUID, image: Data, thumbnail: Data) async throws {
        let entry = SavedSubject(id: id, capturedAt: Date())
        let saved = try await disk.save(entry, image: image, thumbnail: thumbnail)
        update(saved)
        if saved.recognition == .pending {
            recognize(id)
        }
    }

    func recognize(_ id: UUID) {
        #if os(iOS)
        guard var record = subject(id), recognitionInProgress.insert(id).inserted else { return }
        record.recognition = .pending
        update(record)

        Task {
            defer { recognitionInProgress.remove(id) }
            if let data = await disk.imageData(for: id, thumbnail: false),
               let result = await SubjectImageProcessing.recognize(data) {
                record.recognition = .recognized
                record.word = result.word
                record.meaning = result.meaning
                record.category = result.category
            } else {
                record.recognition = .unrecognized
            }

            do {
                try await disk.update(record)
            } catch {
                record.recognition = .unrecognized
                record.word = nil
                record.meaning = nil
                record.category = nil
            }
            update(record)
        }
        #endif
    }

    private func update(_ record: SavedSubject) {
        if let index = subjects.firstIndex(where: { $0.id == record.id }) {
            subjects[index] = record
        } else {
            subjects.append(record)
        }
    }
}

actor SubjectAlbumDisk {
    private func root() throws -> URL {
        let support = try FileManager.default.url(
            for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
        )
        let directory = support.appendingPathComponent("INoticedSubjects", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func directory(for id: UUID) throws -> URL {
        try root().appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func load() -> [SavedSubject] {
        guard let root = try? root(),
              let folders = try? FileManager.default.contentsOfDirectory(
                at: root, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
              ) else { return [] }

        return folders.compactMap { folder in
            guard UUID(uuidString: folder.lastPathComponent) != nil,
                  FileManager.default.fileExists(atPath: folder.appendingPathComponent("subject.png").path)
            else { return nil }
            return readRecord(in: folder)
        }
    }

    func save(_ entry: SavedSubject, image: Data, thumbnail: Data) throws -> SavedSubject {
        let destination = try directory(for: entry.id)
        if let existing = readRecord(in: destination) { return existing }

        // 图像与元数据先写到同一个临时目录，再一次性提交给图册。
        let staging = destination.deletingLastPathComponent()
            .appendingPathComponent("." + UUID().uuidString, isDirectory: true)
        let manager = FileManager.default
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? manager.removeItem(at: staging) }

        try image.write(to: staging.appendingPathComponent("subject.png"))
        try thumbnail.write(to: staging.appendingPathComponent("thumbnail.png"))
        try JSONEncoder().encode(entry).write(to: staging.appendingPathComponent("record.json"))
        try manager.moveItem(at: staging, to: destination)
        return entry
    }

    func update(_ entry: SavedSubject) throws {
        let url = try directory(for: entry.id).appendingPathComponent("record.json")
        try JSONEncoder().encode(entry).write(to: url, options: .atomic)
    }

    func imageData(for id: UUID, thumbnail: Bool) -> Data? {
        guard let folder = try? directory(for: id) else { return nil }
        let image = folder.appendingPathComponent(thumbnail ? "thumbnail.png" : "subject.png")
        return try? Data(contentsOf: image)
    }

    private func readRecord(in folder: URL) -> SavedSubject? {
        guard let bytes = try? Data(contentsOf: folder.appendingPathComponent("record.json")) else { return nil }
        return try? JSONDecoder().decode(SavedSubject.self, from: bytes)
    }
}
