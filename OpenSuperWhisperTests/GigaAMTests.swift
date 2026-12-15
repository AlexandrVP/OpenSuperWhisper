import XCTest
@testable import OpenSuperWhisper

final class GigaAMTests: XCTestCase {
    func testOnboardingIncludesEveryGigaAMVariantOnceWithIndependentAssets() throws {
        let rows = OnboardingUnifiedModels.availableModels.compactMap { row -> GigaAMModel? in
            if case .gigaAM(let model) = row.type { return model }
            return nil
        }
        XCTAssertEqual(rows, GigaAMModel.allCases)
        XCTAssertEqual(Set(rows.map(\.directory)).count, rows.count)
        for model in rows {
            let manifest = try XCTUnwrap(model.assets)
            XCTAssertEqual(manifest.revision.count, 40)
            XCTAssertTrue(manifest.files.contains { $0.path == model.vocabularyFile })
            XCTAssertTrue(manifest.files.contains { $0.path == manifest.package + "/Manifest.json" })
            XCTAssertTrue(manifest.files.allSatisfy { $0.sha256.count == 64 && $0.bytes > 0 })
        }
    }

    func testPartialInstallationIsNotSelectable() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("encoder.mlmodelc"),
                                                withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        for model in GigaAMModel.allCases { XCTAssertFalse(model.isInstalled(at: directory)) }
    }

    func testGigaAMUsesItsOwnLanguageWithoutOverwritingWhisper() {
        let prefs = AppPreferences.shared
        let oldEngine = prefs.selectedEngine
        let oldVariant = prefs.gigaAMModelVersion
        prefs.selectedEngine = "whisper"
        let oldLanguage = prefs.whisperLanguage
        defer {
            prefs.selectedEngine = "whisper"
            prefs.whisperLanguage = oldLanguage
            prefs.gigaAMModelVersion = oldVariant
            prefs.selectedEngine = oldEngine
        }
        prefs.whisperLanguage = "de"
        prefs.selectedEngine = "gigaam"
        for model in GigaAMModel.allCases {
            prefs.gigaAMModelVersion = model.rawValue
            XCTAssertEqual(prefs.whisperLanguage, model.language)
            prefs.whisperLanguage = "ja"
            XCTAssertEqual(LanguageUtil.supportedLanguages(engine: "gigaam", fluidAudioModelVersion: "v2"), [model.language])
        }
        prefs.selectedEngine = "whisper"
        XCTAssertEqual(prefs.whisperLanguage, "de")
    }
}
