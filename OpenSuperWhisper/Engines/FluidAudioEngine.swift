import Foundation
import AVFoundation
import FluidAudio

class FluidAudioEngine: TranscriptionEngine {
    var engineName: String { "FluidAudio" }
    
    private var asrManager: AsrManager?
    private var asrModels: AsrModels?
    private var vad: SileroVAD?
    private var isCancelled = false
    private var transcriptionTask: Task<String, Error>?
    private var progressTask: Task<Void, Never>?
    
    var onProgressUpdate: ((Float) -> Void)?
    
    var isModelLoaded: Bool {
        asrManager != nil
    }
    
    private let versionString: String

    init(modelVersion: String? = nil) {
        versionString = modelVersion ?? AppPreferences.shared.fluidAudioModelVersion
    }

    func initialize() async throws {
        let version: AsrModelVersion = versionString == "v2" ? .v2 : .v3
        
        let models = try await AsrModels.downloadAndLoad(version: version)
        let manager = AsrManager(config: .default)
        try await manager.loadModels(models)
        
        asrManager = manager
        asrModels = models
    }
    
    func transcribeAudio(url: URL, settings: Settings) async throws -> String {
        guard let asrManager = asrManager else {
            throw TranscriptionError.contextInitializationFailed
        }
        
        isCancelled = false
        
        // Notify start
        onProgressUpdate?(0.02)
        
        guard !isCancelled else {
            throw CancellationError()
        }
        
        try Task.checkCancellation()
        var preparedAudio: SileroVAD.PreparedAudio?
        defer { preparedAudio?.remove() }
        if settings.enableVAD {
            if vad == nil { vad = try SileroVAD() }
            preparedAudio = try vad!.prepareAudioFile(at: url) {
                try Task.checkCancellation()
                if self.isCancelled { throw CancellationError() }
            }
            if preparedAudio?.hasSpeech == false {
                onProgressUpdate?(1.0)
                return ""
            }
        }
        try Task.checkCancellation()
        if isCancelled { throw CancellationError() }

        // Start progress monitoring task using FluidAudio's transcriptionProgressStream
        let onProgress = onProgressUpdate
        progressTask?.cancel()
        progressTask = Task { [weak self] in
            guard let self = self else { return }
            
            do {
                // Get the real progress stream from FluidAudio
                let progressStream = await asrManager.transcriptionProgressStream
                
                for try await progress in progressStream {
                    guard !Task.isCancelled, !self.isCancelled else { break }
                    
                    // FluidAudio reports 0.0-1.0, we map to 0.05-0.95
                    let scaledProgress = 0.05 + Float(progress) * 0.90
                    
                    await MainActor.run {
                        onProgress?(scaledProgress)
                    }
                }
            } catch {
                // Stream finished or error
            }
        }
        
        defer {
            progressTask?.cancel()
            progressTask = nil
        }
        
        // Perform actual transcription - FluidAudio will emit progress automatically
        // FluidAudio 0.15.x requires an explicit decoder state per transcription.
        var decoderState = try TdtDecoderState(decoderLayers: await asrManager.decoderLayerCount)
        let result = try await asrManager.transcribe(preparedAudio?.url ?? url, decoderState: &decoderState)
        try Task.checkCancellation()
        
        guard !isCancelled else {
            throw CancellationError()
        }
        
        // Finalize
        onProgressUpdate?(0.95)
        
        // Both Parakeet versions share the same saved phrase lists and switch
        // as Whisper. Filter decoder text before trimming and autocorrection.
        var processedText = WhisperHallucinationFilter.filterSegments(
            [result.text],
            enabled: settings.filterWhisperHallucinations,
            phrases: settings.whisperFilterPhrases
        ).joined().trimmingCharacters(in: .whitespacesAndNewlines)
        
        if settings.shouldApplyAsianAutocorrect && !processedText.isEmpty {
            processedText = AutocorrectWrapper.format(processedText)
        }
        
        onProgressUpdate?(1.0)
        
        return processedText
    }
    
    func cancelTranscription() {
        isCancelled = true
        progressTask?.cancel()
        progressTask = nil
        transcriptionTask?.cancel()
        transcriptionTask = nil
    }
    
    func getSupportedLanguages() -> [String] {
        LanguageUtil.supportedLanguages(
            engine: "fluidaudio",
            fluidAudioModelVersion: AppPreferences.shared.fluidAudioModelVersion
        )
    }
}

