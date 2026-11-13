// Only the app collaborators required to compile the real FluidAudioEngine.
// Phrase storage and matching use the production WhisperHallucinationFilter.
import Foundation

struct Settings {
    var enableVAD = false
    var filterWhisperHallucinations = true
    var whisperFilterPhrases = WhisperPhraseList.standard
    var shouldApplyAsianAutocorrect = false
}
final class AppPreferences {
    static let shared = AppPreferences()
    var fluidAudioModelVersion = "v3"
}
enum TranscriptionError: Error { case contextInitializationFailed }
enum LanguageUtil {
    static func supportedLanguages(engine: String, fluidAudioModelVersion: String) -> [String] { ["en"] }
}
enum AutocorrectWrapper {
    static func format(_ text: String) -> String { "formatted:\(text)" }
}

// These phrase-only checks must never load or invoke VAD.
final class SileroVAD {
    struct PreparedAudio {
        let url: URL
        let hasSpeech: Bool
        func remove() {}
    }
    init() throws { throw CocoaError(.featureUnsupported) }
    func prepareAudioFile(at url: URL, checkCancellation: () throws -> Void) throws -> PreparedAudio {
        fatalError("Phrase-only tests unexpectedly invoked VAD")
    }
}
