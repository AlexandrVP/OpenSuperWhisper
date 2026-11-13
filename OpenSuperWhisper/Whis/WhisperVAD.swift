import Foundation

// MARK: - VAD (Silero)

/// Speech segment detected by VAD, in centiseconds of the original audio.
public struct WhisperVadSegment {
    public let startCs: Int64
    public let endCs: Int64
    
    public init(startCs: Int64, endCs: Int64) {
        self.startCs = startCs
        self.endCs = endCs
    }
}

public class MyWhisperVadContext {
    private var vctx: OpaquePointer?
    
    public init?(modelPath: String) {
        var params = whisper_vad_default_context_params()
        params.n_threads = 1
        vctx = modelPath.withCString { whisper_vad_init_from_file_with_params($0, params) }
        guard vctx != nil else { return nil }
    }
    
    deinit {
        if let vctx = vctx {
            whisper_vad_free(vctx)
        }
    }
    
    public func speechSegments(in samples: [Float]) -> [WhisperVadSegment]? {
        guard let vctx = vctx else { return nil }
        
        let segmentsPtr = samples.withUnsafeBufferPointer { buffer in
            whisper_vad_segments_from_samples(vctx, whisper_vad_default_params(), buffer.baseAddress, Int32(buffer.count))
        }
        guard let segmentsPtr = segmentsPtr else { return nil }
        defer { whisper_vad_free_segments(segmentsPtr) }
        
        let count = Int(whisper_vad_segments_n_segments(segmentsPtr))
        var result: [WhisperVadSegment] = []
        result.reserveCapacity(count)
        for i in 0..<count {
            result.append(WhisperVadSegment(
                startCs: Int64(whisper_vad_segments_get_segment_t0(segmentsPtr, Int32(i))),
                endCs: Int64(whisper_vad_segments_get_segment_t1(segmentsPtr, Int32(i)))
            ))
        }
        return result
    }
}

