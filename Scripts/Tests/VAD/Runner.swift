import AVFoundation
import Foundation

@main
enum VADChecks {
    static var count = 0
    static func check(_ condition: @autoclosure () -> Bool, _ name: String) {
        count += 1
        guard condition() else { fatalError("FAIL: \(name)") }
    }
    static func write(_ samples: [Float], to url: URL, rate: Double = 16000, channels: AVAudioChannelCount = 1) throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: channels, interleaved: false)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for channel in 0..<Int(channels) {
            samples.withUnsafeBufferPointer { buffer.floatChannelData![channel].update(from: $0.baseAddress!, count: samples.count) }
        }
        try file.write(from: buffer)
        if #available(macOS 15.0, *) { file.close() }
    }
    static func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        var samples: [Float] = []
        while file.framePosition < file.length {
            let count = AVAudioFrameCount(min(4096, file.length - file.framePosition))
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count)!
            try file.read(into: buffer)
            precondition(buffer.frameLength > 0)
            samples.append(contentsOf: UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
        }
        return samples
    }
    static func main() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("VADChecks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let vad = try SileroVAD(modelPath: "test")
        check(SileroVAD.speechRanges(sampleCount: 16000, segments: []).isEmpty, "empty ranges")
        check(SileroVAD.speechRanges(sampleCount: 16000, segments: [.init(startCs: -50, endCs: 999)]) == [0..<16000], "clamp to audio")
        check(SileroVAD.speechRanges(sampleCount: 16000, segments: [.init(startCs: 80, endCs: 90), .init(startCs: 10, endCs: 70)]) == [0..<16000], "sort and merge padded ranges")
        check(SileroVAD.speechRanges(sampleCount: 16000, segments: [.init(startCs: 90, endCs: 10)]).isEmpty, "invalid range ignored")
        let source = dir.appendingPathComponent("source.wav")
        let silence = [Float](repeating: 0, count: 16000 * 3)
        try write(silence, to: source)
        let silent = try vad.prepareAudioFile(at: source, checkCancellation: {})
        check(!silent.hasSpeech, "silence skips ASR")
        silent.remove()
        check(!FileManager.default.fileExists(atPath: silent.url.path), "temporary files removed")

        // Speech straddles the 30 s and 60 s core boundaries. Sample values
        // identify each word so duplicated or lost sections cannot pass.
        var long = [Float](repeating: 0, count: 16000 * 66)
        for second in [1, 29, 30, 59, 60, 64] {
            long.replaceSubrange((second * 16000)..<((second + 1) * 16000), with: repeatElement(Float(second) / 100, count: 16000))
        }
        try write(long, to: source)
        let original = try Data(contentsOf: source)
        let prepared = try vad.prepareAudioFile(at: source, checkCancellation: {})
        let trimmed = try read(prepared.url)
        check(prepared.hasSpeech, "speech detected")
        check(trimmed.count < 16000 * 10, "long pauses trimmed")
        for second in [1, 29, 30, 59, 60, 64] {
            let value = Float(second) / 100
            check(trimmed.filter { abs($0 - value) < 0.00001 }.count == 16000, "word \(second) kept exactly once")
        }
        let unchanged = try Data(contentsOf: source)
        check(unchanged == original, "source unchanged")
        prepared.remove()

        let stereo = dir.appendingPathComponent("stereo.wav")
        try write([Float](repeating: 0.25, count: 44100 * 2), to: stereo, rate: 44100, channels: 2)
        let resampled = try vad.prepareAudioFile(at: stereo, checkCancellation: {})
        let output = try AVAudioFile(forReading: resampled.url)
        check(output.processingFormat.sampleRate == 16000 && output.processingFormat.channelCount == 1, "44.1 kHz stereo conversion")
        check(abs(output.length - 32000) < 64, "conversion duration preserved")
        resampled.remove()

        let compressedURL = dir.appendingPathComponent("speech.m4a")
        try autoreleasepool {
            let file = try AVAudioFile(forWriting: compressedURL, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44100,
                AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64000
            ])
            let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 88200)!
            buffer.frameLength = buffer.frameCapacity
            for i in 0..<Int(buffer.frameLength) { buffer.floatChannelData![0][i] = 0.25 * sin(Float(i) * 0.1) }
            try file.write(from: buffer)
            if #available(macOS 15.0, *) { file.close() }
        }
        let compressed = try vad.prepareAudioFile(at: compressedURL, checkCancellation: {})
        check(compressed.hasSpeech, "AAC import conversion")
        let compressedSamples = try read(compressed.url)
        check(abs(compressedSamples.count - 32000) < 2000, "AAC duration preserved")
        compressed.remove()

        let before = Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path).filter { $0.hasPrefix("OpenSuperWhisper-VAD-") })
        var calls = 0
        do {
            _ = try vad.prepareAudioFile(at: source) {
                calls += 1
                if calls == 5 { throw CancellationError() }
            }
            fatalError("cancellation ignored")
        } catch is CancellationError { count += 1 }
        do {
            _ = try vad.prepareAudioFile(at: dir.appendingPathComponent("missing.wav"), checkCancellation: {})
            fatalError("missing file accepted")
        } catch { count += 1 }
        let after = Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path).filter { $0.hasPrefix("OpenSuperWhisper-VAD-") })
        check(before == after, "no temporary files after error or cancellation")
        print("VAD audio plumbing: \(count) checks passed (deterministic detector)")
    }
}
