import Foundation

enum TranscriptionError: Error {
    case contextInitializationFailed, audioConversionFailed, processingFailed
}
