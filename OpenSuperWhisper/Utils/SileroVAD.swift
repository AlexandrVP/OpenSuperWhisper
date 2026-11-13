import AVFoundation
import Foundation

/// The bundled Silero model is shared by Whisper and both Parakeet versions.
/// Each engine owns its context; no extra model download is required.
final class SileroVAD {
    static let modelPath = Bundle(for: SileroVAD.self)
        .path(forResource: "ggml-silero-v5.1.2", ofType: "bin")
    private let context: MyWhisperVadContext
    private static let sampleRate = 16_000

    init(modelPath: String? = SileroVAD.modelPath) throws {
        guard let modelPath, let context = MyWhisperVadContext(modelPath: modelPath) else {
            throw TranscriptionError.contextInitializationFailed
        }
        self.context = context
    }

    func speechSegments(in samples: [Float]) throws -> [WhisperVadSegment] {
        guard !samples.isEmpty else { return [] }
        guard let segments = context.speechSegments(in: samples) else {
            throw TranscriptionError.processingFailed
        }
        return segments
    }

    /// Keep a further 100 ms around Silero's padded boundaries and merge overlaps
    /// before copying. Short pauses are preserved; long pauses become 100 ms.
    static func speechRanges(sampleCount: Int, segments: [WhisperVadSegment]) -> [Range<Int>] {
        let limitCs = Int64(sampleCount / 160 + 1)
        let ranges = segments.compactMap { segment -> Range<Int>? in
            guard segment.endCs > segment.startCs else { return nil }
            let start = max(0, Int(max(0, min(limitCs, segment.startCs))) * 160 - 1600)
            let end = min(sampleCount, Int(max(0, min(limitCs, segment.endCs))) * 160 + 1600)
            return start < end ? start..<end : nil
        }.sorted { $0.lowerBound < $1.lowerBound }
        var merged: [Range<Int>] = []
        for range in ranges {
            if let last = merged.last, range.lowerBound <= last.upperBound + 1600 {
                merged[merged.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
            } else {
                merged.append(range)
            }
        }
        return merged
    }

    static func speechOnlySamples(from samples: [Float], segments: [WhisperVadSegment]) -> [Float] {
        var result: [Float] = []
        for range in speechRanges(sampleCount: samples.count, segments: segments) {
            if !result.isEmpty { result.append(contentsOf: repeatElement(0, count: 1600)) }
            result.append(contentsOf: samples[range])
        }
        return result
    }

    struct PreparedAudio {
        let url: URL
        let hasSpeech: Bool
        fileprivate let directory: URL
        func remove() { try? FileManager.default.removeItem(at: directory) }
    }

    /// Disk-backed preprocessing keeps long imported files out of RAM. A 30 s
    /// core has 1 s of context on either side; only the core is written, so speech
    /// crossing a window boundary is neither duplicated nor cut at that boundary.
    func prepareAudioFile(at url: URL, checkCancellation: @escaping () throws -> Void) throws -> PreparedAudio {
        try checkCancellation()
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("OpenSuperWhisper-VAD-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        do {
            return try autoreleasepool {
                let normalized = directory.appendingPathComponent("input.wav")
                try Self.convertToPCM(url, destination: normalized, checkCancellation: checkCancellation)
                let input = try AVAudioFile(forReading: normalized)
                let outputURL = directory.appendingPathComponent("speech.wav")
                let output = try AVAudioFile(forWriting: outputURL, settings: input.processingFormat.settings)
                defer { if #available(macOS 15.0, *) { output.close() } }
                let coreSize = Self.sampleRate * 30
                let contextSize = Self.sampleRate
                var coreStart = 0
                var lastWrittenEnd: Int?
                let length = Int(input.length)
                while coreStart < length {
                    try autoreleasepool {
                        try checkCancellation()
                        let coreEnd = min(length, coreStart + coreSize)
                        let windowStart = max(0, coreStart - contextSize)
                        let windowEnd = min(length, coreEnd + contextSize)
                        input.framePosition = AVAudioFramePosition(windowStart)
                        var samples: [Float] = []
                        samples.reserveCapacity(windowEnd - windowStart)
                        while samples.count < windowEnd - windowStart {
                            try checkCancellation()
                            let remaining = windowEnd - windowStart - samples.count
                            guard let buffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat,
                                                               frameCapacity: AVAudioFrameCount(min(4096, remaining))) else {
                                throw TranscriptionError.audioConversionFailed
                            }
                            try input.read(into: buffer)
                            guard let channel = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
                                throw TranscriptionError.audioConversionFailed
                            }
                            samples.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
                        }
                        let segments = try speechSegments(in: samples)
                        try checkCancellation()
                        for range in Self.speechRanges(sampleCount: samples.count, segments: segments) {
                            let start = max(coreStart, windowStart + range.lowerBound)
                            let end = min(coreEnd, windowStart + range.upperBound)
                            guard start < end else { continue }
                            if let previous = lastWrittenEnd, start > previous {
                                try Self.write([Float](repeating: 0, count: min(1600, start - previous)), to: output)
                            }
                            try Self.write(Array(samples[(start - windowStart)..<(end - windowStart)]), to: output)
                            lastWrittenEnd = end
                        }
                        coreStart = coreEnd
                    }
                }
                try checkCancellation()
                // Drain AVAudioFile autoreleases so headers and pending samples are
                // flushed before ASR opens this WAV (also on pre-15 macOS builds).
                return PreparedAudio(url: outputURL, hasSpeech: lastWrittenEnd != nil, directory: directory)
            }
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private static func write(_ samples: [Float], to file: AVAudioFile) throws {
        guard !samples.isEmpty else { return }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0] else {
            throw TranscriptionError.audioConversionFailed
        }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: $0.count) }
        try file.write(from: buffer)
    }

    private static func convertToPCM(_ source: URL, destination: URL,
                                     checkCancellation: @escaping () throws -> Void) throws {
        try autoreleasepool {
            let input = try AVAudioFile(forReading: source)
            guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate),
                                             channels: 1, interleaved: false),
                  let converter = AVAudioConverter(from: input.processingFormat, to: format),
                  let inputBuffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 4096),
                  let outputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000) else {
                throw TranscriptionError.audioConversionFailed
            }
            let output = try AVAudioFile(forWriting: destination, settings: format.settings)
            defer { if #available(macOS 15.0, *) { output.close() } }
            var reachedEnd = false
            while true {
                try checkCancellation()
                var conversionError: NSError?
                var readError: Error?
                let status = converter.convert(to: outputBuffer, error: &conversionError) { requested, inputStatus in
                    if reachedEnd || input.framePosition >= input.length {
                        inputStatus.pointee = .endOfStream
                        return nil
                    }
                    do {
                        try checkCancellation()
                        try input.read(into: inputBuffer, frameCount: min(requested, inputBuffer.frameCapacity, AVAudioFrameCount(min(Int64(inputBuffer.frameCapacity), input.length - input.framePosition))))
                        if inputBuffer.frameLength == 0 {
                            reachedEnd = true
                            inputStatus.pointee = .endOfStream
                            return nil
                        }
                        inputStatus.pointee = .haveData
                        return inputBuffer
                    } catch {
                        readError = error
                        inputStatus.pointee = .endOfStream
                        return nil
                    }
                }
                if let readError { throw readError }
                if let conversionError { throw conversionError }
                if status == .error { throw TranscriptionError.audioConversionFailed }
                if outputBuffer.frameLength > 0 { try output.write(from: outputBuffer) }
                if status == .endOfStream { return }
                guard outputBuffer.frameLength > 0 else { throw TranscriptionError.audioConversionFailed }
            }
        }
    }
}
