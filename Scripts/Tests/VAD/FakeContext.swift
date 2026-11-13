import Foundation

struct WhisperVadSegment {
    let startCs: Int64
    let endCs: Int64
}
// Deterministic segmentation for audio plumbing tests, not an accuracy test.
// NativeRunner separately exercises the real bundled Silero weights.
final class MyWhisperVadContext {
    init?(modelPath: String) {}
    func speechSegments(in samples: [Float]) -> [WhisperVadSegment]? {
        var segments: [WhisperVadSegment] = []
        var start: Int?
        for index in stride(from: 0, to: samples.count, by: 160) {
            let active = samples[index..<min(index + 160, samples.count)].contains { abs($0) > 0.005 }
            if active && start == nil { start = index }
            if !active, let begin = start {
                segments.append(.init(startCs: Int64(begin / 160), endCs: Int64(index / 160)))
                start = nil
            }
        }
        if let start { segments.append(.init(startCs: Int64(start / 160), endCs: Int64(samples.count / 160))) }
        return segments
    }
}
