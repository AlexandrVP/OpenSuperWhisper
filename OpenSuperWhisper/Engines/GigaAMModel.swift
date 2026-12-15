import CoreML
import CryptoKit
import Foundation

enum GigaAMModel: String, CaseIterable, Identifiable {
    case v3 = "v3_e2e_ctc"
    case multilingual = "multilingual_ctc"
    case large = "multilingual_large_ctc"

    var id: Self { self }

    var name: String {
        switch self {
        case .v3: return "GigaAM v3 E2E CTC"
        case .multilingual: return "GigaAM Multilingual 220M"
        case .large: return "GigaAM Large 600M"
        }
    }

    var details: String {
        switch self {
        case .v3: return "Russian with punctuation · 442 MB"
        case .multilingual: return "Russian, English, Kazakh, Kyrgyz, Uzbek · 442 MB · macOS 15+"
        case .large: return "Multilingual CTC · 2.34 GB · macOS 26+"
        }
    }

    var vocabularyFile: String {
        switch self {
        case .v3: return "gigaam-vocab.txt"
        case .multilingual: return "tokens.json"
        case .large: return "vocabulary.json"
        }
    }

    var unavailableReason: String? {
        #if arch(arm64)
        if self == .large, #unavailable(macOS 26) { return "Requires macOS 26 or later." }
        if self == .multilingual, #unavailable(macOS 15) { return "Requires macOS 15 or later." }
        return nil
        #else
        return "Requires an Apple silicon Mac."
        #endif
    }

    var language: String { self == .v3 ? "ru" : "auto" }

    var assets: GigaAMManifest? { GigaAMManifest.catalog[rawValue] }

    var directory: URL { GigaAMModelStore.modelsDirectory.appendingPathComponent(rawValue) }

    func isInstalled(at directory: URL) -> Bool {
        guard let revision = assets?.revision,
              (try? String(contentsOf: directory.appendingPathComponent("revision"), encoding: .utf8)) == revision else { return false }
        var paths = ["encoder.mlmodelc", vocabularyFile]
        if self == .v3 { paths += ["gigaam-window.f32", "gigaam-melfb.f32"] }
        return paths.allSatisfy { FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path) }
    }

    var isInstalled: Bool { isInstalled(at: directory) }
}

struct GigaAMManifest: Decodable {
    struct File: Decodable {
        let path: String
        let bytes: Int64
        let sha256: String
    }
    let repository: String
    let revision: String
    let package: String
    let files: [File]

    static let catalog: [String: Self] = {
        guard let url = Bundle(for: GigaAMModelStore.self).url(forResource: "gigaam-models", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let models = try? JSONDecoder().decode([String: Self].self, from: data) else { return [:] }
        return models
    }()
}

struct GigaAMError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

private final class GigaAMDownloadProgress: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    let received: @Sendable (Int64) -> Void

    init(received: @escaping @Sendable (Int64) -> Void) { self.received = received }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        received(totalBytesWritten)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

actor GigaAMModelStore {
    static let shared = GigaAMModelStore()
    static let modelsDirectory = URL.applicationSupportDirectory
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "OpenSuperWhisper")
        .appendingPathComponent("gigaam-models")

    private var installing: Set<GigaAMModel> = []
    private let session: URLSession
    private let root: URL
    private let host: URL

    init(root: URL = modelsDirectory, host: URL = URL(string: "https://huggingface.co")!) {
        self.root = root
        self.host = host
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 120
        config.timeoutIntervalForResource = 6 * 3600
        session = URLSession(configuration: config)
    }

    func install(_ model: GigaAMModel, progress: @escaping @Sendable (Double) -> Void) async throws {
        if let reason = model.unavailableReason { throw GigaAMError(reason) }
        guard let manifest = model.assets else { throw GigaAMError("Missing bundled GigaAM model catalog.") }
        let destination = root.appendingPathComponent(model.rawValue)
        if model.isInstalled(at: destination) { progress(1); return }
        guard installing.insert(model).inserted else { throw GigaAMError("This model is already downloading.") }
        defer { installing.remove(model) }
        try DiskSpaceUtil.ensureEnoughFreeSpaceForModelDownload()
        let manager = FileManager.default
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        // The OS can reclaim abandoned staging files if the app quits during a download.
        let temporary = try manager.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                        appropriateFor: root, create: true)
        defer { try? manager.removeItem(at: temporary) }
        let staging = temporary.appendingPathComponent(model.rawValue)
        try manager.createDirectory(at: staging, withIntermediateDirectories: false)

        let base = host.appendingPathComponent(manifest.repository).appendingPathComponent("resolve")
            .appendingPathComponent(manifest.revision)
        let total = Double(manifest.files.reduce(Int64(0)) { $0 + $1.bytes })
        var completed: Int64 = 0
        for file in manifest.files {
            try Task.checkCancellation()
            let previous = completed
            let target = staging.appendingPathComponent(file.path)
            try manager.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await download(file, from: base.appendingPathComponent(file.path), to: target) { bytes in
                progress(0.94 * Double(previous + bytes) / total)
            }
            try Self.verify(target, expected: file)
            completed += file.bytes
            progress(0.94 * Double(completed) / total)
        }

        try Task.checkCancellation()
        let package = staging.appendingPathComponent(manifest.package)
        let compiled = try await MLModel.compileModel(at: package)
        defer { try? manager.removeItem(at: compiled) }
        try Task.checkCancellation()
        try manager.moveItem(at: compiled, to: staging.appendingPathComponent("encoder.mlmodelc"))
        try manager.removeItem(at: package)
        try manifest.revision.write(to: staging.appendingPathComponent("revision"), atomically: true, encoding: .utf8)
        try Task.checkCancellation()
        guard model.isInstalled(at: staging) else { throw GigaAMError("The compiled GigaAM model is incomplete.") }
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: staging)
        } else {
            try manager.moveItem(at: staging, to: destination)
        }
        progress(1)
    }

    /// Download large HF/Xet assets in ranges. Retrying a dropped transfer repeats only its current range.
    private func download(_ file: GigaAMManifest.File, from url: URL, to target: URL,
                          received: @escaping @Sendable (Int64) -> Void) async throws {
        let manager = FileManager.default
        let chunkSize: Int64 = 16 << 20
        let ranged = file.bytes > chunkSize
        guard manager.createFile(atPath: target.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
        let output = try FileHandle(forWritingTo: target)
        defer { try? output.close() }
        var offset: Int64 = 0
        while offset < file.bytes {
            let start = offset
            let end = min(start + chunkSize, file.bytes) - 1
            let address = ranged ? url.appending(queryItems: [URLQueryItem(name: "chunk", value: String(start))]) : url
            var request = URLRequest(url: address)
            if ranged { request.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range") }
            let delegate = GigaAMDownloadProgress { received(min(file.bytes, start + $0)) }
            let (part, response) = try await fetch(request, delegate: delegate)
            defer { try? manager.removeItem(at: part) }
            try Task.checkCancellation()
            let size = try part.resourceValues(forKeys: [.fileSizeKey]).fileSize.map(Int64.init)
            if response.statusCode == 200, size == file.bytes {
                // A mirror may ignore Range and return the complete file.
                try output.truncate(atOffset: 0)
                try output.seek(toOffset: 0)
                offset = file.bytes
            } else if ranged, response.statusCode == 206, size == end - start + 1,
                      response.value(forHTTPHeaderField: "Content-Range") == "bytes \(start)-\(end)/\(file.bytes)" {
                offset = end + 1
            } else {
                throw GigaAMError("Incomplete download for \(file.path). Please try again.")
            }
            let input = try FileHandle(forReadingFrom: part)
            defer { try? input.close() }
            while let block = try input.read(upToCount: 1 << 20), !block.isEmpty {
                try Task.checkCancellation()
                try output.write(contentsOf: block)
            }
            received(offset)
        }
    }

    private func fetch(_ request: URLRequest, delegate: GigaAMDownloadProgress) async throws -> (URL, HTTPURLResponse) {
        for attempt in 0...2 {
            try Task.checkCancellation()
            do {
                let (url, response) = try await session.download(for: request, delegate: delegate)
                guard let http = response as? HTTPURLResponse else {
                    try? FileManager.default.removeItem(at: url)
                    throw URLError(.badServerResponse)
                }
                if (200..<300).contains(http.statusCode) { return (url, http) }
                try? FileManager.default.removeItem(at: url)
                if attempt == 2 || (http.statusCode != 429 && !(500..<600).contains(http.statusCode)) {
                    throw GigaAMError("Download failed (HTTP \(http.statusCode)) for \(request.url?.lastPathComponent ?? "model").")
                }
            } catch let error as URLError {
                try Task.checkCancellation()
                guard attempt < 2, [.timedOut, .networkConnectionLost, .cannotConnectToHost].contains(error.code) else { throw error }
            }
            try await Task.sleep(nanoseconds: UInt64(attempt + 1) * 1_000_000_000)
        }
        throw URLError(.cannotLoadFromNetwork)
    }


    private static func verify(_ url: URL, expected: GigaAMManifest.File) throws {
        let stream = try FileHandle(forReadingFrom: url)
        defer { try? stream.close() }
        var hash = SHA256()
        var bytes: Int64 = 0
        while let data = try stream.read(upToCount: 1 << 20), !data.isEmpty {
            try Task.checkCancellation()
            bytes += Int64(data.count)
            hash.update(data: data)
        }
        let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard bytes == expected.bytes, digest == expected.sha256 else {
            throw GigaAMError("Integrity check failed for \(expected.path). Please download the model again.")
        }
    }
}
