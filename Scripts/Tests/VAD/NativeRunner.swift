import AVFoundation
import Foundation

// Run with the actual Silero model plus 16 kHz mono speech WAV fixtures.
@main
enum NativeVADChecks {
    static func write(_ samples: [Float], to url: URL) throws {
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
        try file.write(from: buffer)
        if #available(macOS 15.0, *) { file.close() }
    }
    static func read(_ url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        precondition(file.processingFormat.sampleRate == 16000 && file.processingFormat.channelCount == 1)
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
        let args = CommandLine.arguments
        precondition(args.count >= 3, "Pass model path and 16 kHz mono speech WAV files")
        let vad = try SileroVAD(modelPath: args[1])
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("NativeVADChecks-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let silence = [Float](repeating: 0, count: 16000 * 3)
        let silentSegments = try vad.speechSegments(in: silence)
        precondition(silentSegments.isEmpty, "Silero classified silence as speech")
        let source = dir.appendingPathComponent("source.wav")
        try write(silence, to: source)
        let silent = try vad.prepareAudioFile(at: source, checkCancellation: {})
        precondition(!silent.hasSpeech)
        silent.remove()
        for path in args.dropFirst(2) {
            let fixture = URL(fileURLWithPath: path)
            let speech = try read(fixture)
            for leadingSeconds in [3, 28, 58] {
                let padded = [Float](repeating: 0, count: 16000 * leadingSeconds) + speech + silence + speech + silence
                try write(padded, to: source)
                let start = Date()
                let prepared = try vad.prepareAudioFile(at: source, checkCancellation: {})
                let trimmed = try read(prepared.url)
                precondition(prepared.hasSpeech, "Silero missed speech")
                precondition(trimmed.count < padded.count - 16000 * 4, "Silence was not trimmed")
                precondition(trimmed.count > speech.count, "Too much speech removed")
                let segments = try vad.speechSegments(in: trimmed)
                precondition(!segments.isEmpty, "Trimmed speech no longer detected")
                print("Native Silero: \(fixture.lastPathComponent), leading=\(leadingSeconds)s, input=\(Double(padded.count)/16000)s, output=\(Double(trimmed.count)/16000)s, processing=\(Date().timeIntervalSince(start))s")
                prepared.remove()
            }
        }
        print("Native Silero silence and speech smoke checks passed")
    }
}
