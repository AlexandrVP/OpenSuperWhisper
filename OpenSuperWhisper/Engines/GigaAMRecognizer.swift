import Accelerate
import AVFoundation
import CoreML
import Foundation

/// All three exports use 16 kHz audio, 320-sample analysis windows and a 160-sample hop.
final class GigaAMRecognizer {
    private let encoder: MLModel
    private let window: [Float]
    private let filters: [Float]
    private let tokens: [String]
    private let subwordTokens: Bool
    private let lengthInput: String
    private let maxFrames: Int
    private let fft: vDSP_DFT_Setup

    init(model: GigaAMModel, directory: URL) throws {
        subwordTokens = model == .v3
        func table(_ v3Name: String, _ multilingualName: String) throws -> [Float] {
            let url: URL
            if model == .v3 {
                url = directory.appendingPathComponent(v3Name).appendingPathExtension("f32")
            } else if let bundled = Bundle(for: GigaAMRecognizer.self).url(forResource: multilingualName, withExtension: "f32") {
                url = bundled
            } else {
                throw GigaAMError("Missing GigaAM audio table \(multilingualName).")
            }
            let data = try Data(contentsOf: url)
            guard data.count.isMultiple(of: 4) else { throw GigaAMError("Invalid GigaAM audio table.") }
            return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        window = try table("gigaam-window", "gigaam-multilingual-window")
        let bank = try table("gigaam-melfb", "gigaam-multilingual-fb")
        guard window.count == 320, bank.count == 161 * 64 else { throw GigaAMError("Invalid GigaAM filterbank.") }
        filters = (0..<64).flatMap { bin in (0..<161).map { frequency in bank[frequency * 64 + bin] } }
        let vocab = directory.appendingPathComponent(model.vocabularyFile)
        if subwordTokens {
            tokens = try String(contentsOf: vocab, encoding: .utf8).split(whereSeparator: \.isNewline).map(String.init)
        } else {
            tokens = try JSONDecoder().decode([String].self, from: Data(contentsOf: vocab))
        }
        guard tokens.count == (subwordTokens ? 256 : 70) else { throw GigaAMError("Invalid GigaAM vocabulary.") }

        encoder = try MLModel(contentsOf: directory.appendingPathComponent("encoder.mlmodelc"))
        let inputs = encoder.modelDescription.inputDescriptionsByName
        guard let shape = inputs["features"]?.multiArrayConstraint?.shape, shape.count == 3,
              shape[0] == 1, shape[1] == 64, (2499...2999).contains(shape[2].intValue),
              let length = inputs.keys.first(where: { $0 != "features" }),
              let setup = vDSP_DFT_zop_CreateSetup(nil, 320, .FORWARD) else {
            throw GigaAMError("Unsupported GigaAM encoder inputs.")
        }
        lengthInput = length
        maxFrames = shape[2].intValue
        fft = setup
    }

    deinit { vDSP_DFT_DestroySetup(fft) }

    func recognize(file: AVAudioFile, check: () throws -> Void, progress: (Float) -> Void) throws -> String {
        let capacity = AVAudioFrameCount(25 * 16_000)
        guard file.processingFormat.sampleRate == 16_000, file.processingFormat.channelCount == 1,
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: capacity) else {
            throw GigaAMError("GigaAM requires mono 16 kHz audio.")
        }
        var parts: [String] = []
        while file.framePosition < file.length {
            try check()
            let start = file.framePosition
            try file.read(into: buffer, frameCount: min(capacity, AVAudioFrameCount(clamping: file.length - start)))
            guard let audio = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
                throw GigaAMError("Could not read audio for GigaAM.")
            }
            var count = Int(buffer.frameLength)
            if file.framePosition < file.length, count > 32_000 {
                // Split near a quiet point; unread samples start the next window.
                var lowestEnergy = Float.infinity
                for offset in stride(from: max(0, count - 32_000), through: count - 400, by: 400) {
                    var energy: Float = 0
                    vDSP_svesq(audio + offset, 1, &energy, 400)
                    if energy < lowestEnergy {
                        lowestEnergy = energy
                        count = offset + 200
                    }
                }
                file.framePosition = start + Int64(count)
            }
            let text = try autoreleasepool { try decode(audio, count: count, check: check) }
            if !text.isEmpty { parts.append(text) }
            progress(Float(file.framePosition) / Float(file.length))
        }
        return parts.joined(separator: " ")
    }

    private func decode(_ audio: UnsafePointer<Float>, count: Int, check: () throws -> Void) throws -> String {
        guard count >= 320 else { return "" }
        let frames = (count - 320) / 160 + 1
        var gain: Float = 1
        if !subwordTokens {
            var peak: Float = 0
            vDSP_maxmgv(audio, 1, &peak, vDSP_Length(count))
            if peak > 0, peak < 0.05 { gain = min(32, 0.1 / peak) }
        }
        let zeros = [Float](repeating: 0, count: 320)
        var frame = zeros, real = zeros, imaginary = zeros
        var power = [Float](repeating: 0, count: frames * 161)
        for t in 0..<frames {
            if t.isMultiple(of: 64) { try check() }
            vDSP_vmul(audio + t * 160, 1, window, 1, &frame, 1, 320)
            vDSP_DFT_Execute(fft, frame, zeros, &real, &imaginary)
            for j in 0..<161 {
                power[t * 161 + j] = (real[j] * real[j] + imaginary[j] * imaginary[j]) * gain * gain
            }
        }
        var mel = [Float](repeating: 0, count: 64 * frames)
        cblas_sgemm(CblasRowMajor, CblasNoTrans, CblasTrans, 64, Int32(frames), 161,
                    1, filters, 161, power, 161, 0, &mel, Int32(frames))
        let features = try MLMultiArray(shape: [1, 64, NSNumber(value: maxFrames)], dataType: .float32)
        let values = features.dataPointer.assumingMemoryBound(to: Float.self)
        values.update(repeating: 0, count: features.count)
        for bin in 0..<64 {
            for t in 0..<frames {
                values[bin * maxFrames + t] = logf(min(1e9, max(1e-9, mel[bin * frames + t])))
            }
        }
        let length = try MLMultiArray(shape: [1], dataType: .int32)
        length[0] = NSNumber(value: frames)
        try check()
        let input = try MLDictionaryFeatureProvider(dictionary: ["features": features, lengthInput: length])
        let output = try encoder.prediction(from: input)
        try check()
        let arrays = output.featureNames.compactMap { output.featureValue(for: $0)?.multiArrayValue }
        let valid = arrays.first { $0.count == 1 }?[0].intValue ?? ((frames - 1) / 4 + 1)
        guard let scores = arrays.first(where: { $0.shape.count == 3 }),
              scores.shape[0] == 1, scores.shape[2].intValue == tokens.count + 1,
              (0...scores.shape[1].intValue).contains(valid) else {
            throw GigaAMError("Unsupported GigaAM encoder output.")
        }
        func greedy<T: BinaryFloatingPoint>(_ type: T.Type) -> String {
            let pointer = scores.dataPointer.assumingMemoryBound(to: T.self)
            let step = scores.strides[1].intValue, stride = scores.strides[2].intValue
            var previous = -1, text = ""
            for t in 0..<valid {
                let row = pointer + t * step
                var best = 0
                for index in 1...tokens.count where row[index * stride] > row[best * stride] { best = index }
                if best != previous, best < tokens.count, !(subwordTokens && best == 0) { text += tokens[best] }
                previous = best
            }
            return text.replacingOccurrences(of: "▁", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        switch scores.dataType {
        case .float16: return greedy(Float16.self)
        case .float32: return greedy(Float.self)
        case .double: return greedy(Double.self)
        default: throw GigaAMError("Unsupported GigaAM score precision.")
        }
    }
}
