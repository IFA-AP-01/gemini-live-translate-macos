import Combine
import Foundation

/// Downloads TinyASR packs when the user asks for them and keeps them in Application Support.
final class LocalModelStore: ObservableObject {
    @Published private(set) var installedPackIDs: Set<String> = []
    @Published private(set) var downloads: [String: Progress] = [:]
    @Published private(set) var errors: [String: String] = [:]

    let directory: URL
    var vadURL: URL { directory.appendingPathComponent(LocalSpeechPack.vadFileName) }

    init(directory: URL) {
        self.directory = directory
        refresh()
    }

    func modelURL(for pack: LocalSpeechPack) -> URL {
        directory.appendingPathComponent(pack.fileName)
    }

    func isInstalled(languageCode: String) -> Bool {
        LocalSpeechPack.pack(for: languageCode).map { installedPackIDs.contains($0.id) } ?? false
    }

    func download(_ pack: LocalSpeechPack) async {
        guard downloads[pack.id] == nil else { return }
        let needsVAD = !fileExists(vadURL)
        let progress = Progress(totalUnitCount: pack.downloadSize + (needsVAD ? LocalSpeechPack.vadDownloadSize : 0))
        downloads[pack.id] = progress
        errors[pack.id] = nil
        defer {
            downloads[pack.id] = nil
            refresh()
        }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            if needsVAD {
                let remote = LocalSpeechPack.remoteURL(for: LocalSpeechPack.vadFileName)
                try await Self.fetch(remote, to: vadURL, progress: progress, units: LocalSpeechPack.vadDownloadSize)
            }
            try await Self.fetch(pack.remoteURL, to: modelURL(for: pack), progress: progress, units: pack.downloadSize)
        } catch {
            if !progress.isCancelled { errors[pack.id] = error.localizedDescription }
        }
    }

    func cancelDownload(_ pack: LocalSpeechPack) {
        downloads[pack.id]?.cancel()
    }

    func delete(_ pack: LocalSpeechPack) {
        do {
            try FileManager.default.removeItem(at: modelURL(for: pack))
        } catch {
            errors[pack.id] = error.localizedDescription
        }
        refresh()
    }

    private func refresh() {
        let hasVAD = fileExists(vadURL)
        installedPackIDs = Set(LocalSpeechPack.all.filter { hasVAD && fileExists(modelURL(for: $0)) }.map(\.id))
    }

    private func fileExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    @concurrent
    private nonisolated static func fetch(_ remote: URL, to destination: URL, progress: Progress, units: Int64) async throws {
        guard !progress.isCancelled else { throw CancellationError() }
        let archive: URL = try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.downloadTask(with: remote) { url, response, error in
                continuation.resume(with: Result {
                    if let error { throw error }
                    guard let url, (response as? HTTPURLResponse)?.statusCode == 200 else { throw LocalModelError.badResponse }
                    // The system deletes `url` when this handler returns.
                    let kept = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    try FileManager.default.moveItem(at: url, to: kept)
                    return kept
                })
            }
            progress.addChild(task.progress, withPendingUnitCount: units)
            task.resume()
        }
        defer { try? FileManager.default.removeItem(at: archive) }
        try gunzip(Data(contentsOf: archive)).write(to: destination, options: .atomic)
    }

    /// Foundation inflates raw deflate data only, so the gzip header and trailer are removed here.
    nonisolated static func gunzip(_ data: Data) throws -> Data {
        let bytes = [UInt8](data.prefix(512))
        guard data.count > 18, bytes[0] == 0x1f, bytes[1] == 0x8b, bytes[2] == 8 else { throw LocalModelError.damagedFile }
        var headerSize = 10
        switch bytes[3] {
        case 0: break
        case 8:
            guard let nameEnd = bytes[10...].firstIndex(of: 0) else { throw LocalModelError.damagedFile }
            headerSize = nameEnd + 1
        default: throw LocalModelError.damagedFile
        }
        guard data.count > headerSize + 8 else { throw LocalModelError.damagedFile }
        let expectedSize = data.suffix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
        let body = Data(data.dropFirst(headerSize).dropLast(8))
        let output = try (body as NSData).decompressed(using: .zlib) as Data
        guard output.count == expectedSize else { throw LocalModelError.damagedFile }
        return output
    }
}

nonisolated enum LocalModelError: LocalizedError {
    case badResponse
    case damagedFile
    case notInstalled
    case engine(String)

    var errorDescription: String? {
        switch self {
        case .badResponse: "The model server did not return the file. Try again later."
        case .damagedFile: "The downloaded model is damaged. Download it again."
        case .notInstalled: "Download the speech model for this language first"
        case .engine(let message): "TinyASR: \(message)"
        }
    }
}
