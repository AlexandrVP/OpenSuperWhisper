import AVFoundation
import Foundation

final class GigaAMEngine: TranscriptionEngine {
    let model: GigaAMModel
    private let directory: URL
    private var recognizer: GigaAMRecognizer?
    private var vad: SileroVAD?
    var onProgressUpdate: ((Float) -> Void)?
    var engineName: String { "GigaAM" }
    var isModelLoaded: Bool { recognizer != nil }

    init(model: GigaAMModel, directory: URL? = nil) {
        self.model = model
        self.directory = directory ?? model.directory
    }

    func initialize() async throws {
        if let reason = model.unavailableReason { throw GigaAMError(reason) }
        guard model.isInstalled(at: directory) else { throw GigaAMError("Download \(model.name) in Model settings first.") }
        try Task.checkCancellation()
        recognizer = try GigaAMRecognizer(model: model, directory: directory)
        try Task.checkCancellation()
    }

    func transcribeAudio(url: URL, settings: Settings) async throws -> String {
        guard let recognizer else { throw TranscriptionError.contextInitializationFailed }
        try Task.checkCancellation()
        var input = url
        var prepared: SileroVAD.PreparedAudio?
        var normalized: URL?
        defer {
            prepared?.remove()
            if let normalized { try? FileManager.default.removeItem(at: normalized) }
        }
        onProgressUpdate?(0.02)
        if settings.enableVAD {
            let detector = try vad ?? SileroVAD()
            vad = detector
            let speech = try detector.prepareAudioFile(at: url) { try Task.checkCancellation() }
            prepared = speech
            guard speech.hasSpeech else {
                onProgressUpdate?(1)
                return ""
            }
            input = speech.url
        } else {
            let format = try AVAudioFile(forReading: url).processingFormat
            if format.channelCount != 1 || format.sampleRate != 16_000 {
                let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
                normalized = temp
                try SileroVAD.convertToPCM(url, destination: temp) { try Task.checkCancellation() }
                input = temp
            }
        }

        let file = try AVAudioFile(forReading: input, commonFormat: .pcmFormatFloat32, interleaved: false)
        let text = try recognizer.recognize(file: file, check: { try Task.checkCancellation() }) { fraction in
            self.onProgressUpdate?(0.05 + fraction * 0.9)
        }
        try Task.checkCancellation()
        let filtered = WhisperHallucinationFilter.filterSegments(
            [text], enabled: settings.filterWhisperHallucinations, phrases: settings.whisperFilterPhrases
        ).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        onProgressUpdate?(1)
        return settings.shouldApplyAsianAutocorrect && !filtered.isEmpty ? AutocorrectWrapper.format(filtered) : filtered
    }

    // The service cancels the owning task and waits for an in-flight Core ML prediction to return.
    func cancelTranscription() {}
    func getSupportedLanguages() -> [String] { [model.language] }
}
