import XCTest
import AppKit
import SilkCoreKit
@testable import SilkPlayer

@MainActor
final class LocalizationMilestone2Tests: XCTestCase {

    private var priorLanguage: AppLanguage = .en

    private var isCIMockEnvironment: Bool {
        ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"
    }

    override func setUp() async throws {
        priorLanguage = AppSettings.shared.appLanguage
    }

    override func tearDown() async throws {
        AppSettings.shared.appLanguage = priorLanguage
        L10n.invalidateLanguageCache()
    }

    func testAllSixLanguagesResolveStringsAndLiveSwitch() {
        let expectedOpen: [AppLanguage: String] = [
            .en: "Open",
            .zhHans: "打开",
            .zhHant: "開啟",
            .es: "Abrir",
            .fr: "Ouvrir",
            .de: "Öffnen"
        ]
        let expectedGreeting: [AppLanguage: String] = [
            .en: "SilkPlayer ready",
            .zhHans: "SilkPlayer 已就绪",
            .zhHant: "SilkPlayer 已就緒",
            .es: "SilkPlayer listo",
            .fr: "SilkPlayer prêt",
            .de: "SilkPlayer bereit"
        ]

        for lang in AppLanguage.allCases {
            AppSettings.shared.appLanguage = lang
            L10n.invalidateLanguageCache()
            XCTAssertEqual(L10n.currentLanguage, lang)
            XCTAssertEqual(L10n.open, expectedOpen[lang], "Failed L10n.open for \(lang.rawValue)")
            XCTAssertEqual(
                L10n.localized("silk.app.poc.greeting", defaultValue: "SilkPlayer ready"),
                expectedGreeting[lang],
                "Failed greeting for \(lang.rawValue)"
            )
            XCTAssertEqual(
                L10n.localized("silk.about.copyright", language: lang),
                expectedCopyright(for: lang)
            )
        }
    }

    func testCLDRPluralizationAcrossAllSixLanguages() {
        let cases: [(lang: AppLanguage, zero: String, one: String, two: String)] = [
            (.en, "0 items", "1 item", "2 items"),
            (.zhHans, "0 部影片", "1 部影片", "2 部影片"),
            (.zhHant, "0 部影片", "1 部影片", "2 部影片"),
            (.es, "0 elementos", "1 elemento", "2 elementos"),
            (.fr, "0 élément", "1 élément", "2 éléments"),
            (.de, "0 Medien", "1 Medium", "2 Medien")
        ]

        for entry in cases {
            XCTAssertEqual(
                L10n.localizedFormat("silk.app.poc.item_count", defaultFormat: "%lld items", language: entry.lang, 0),
                entry.zero,
                "0 plural failed for \(entry.lang.rawValue)"
            )
            XCTAssertEqual(
                L10n.localizedFormat("silk.app.poc.item_count", defaultFormat: "%lld items", language: entry.lang, 1),
                entry.one,
                "1 plural failed for \(entry.lang.rawValue)"
            )
            XCTAssertEqual(
                L10n.localizedFormat("silk.app.poc.item_count", defaultFormat: "%lld items", language: entry.lang, 2),
                entry.two,
                "2 plural failed for \(entry.lang.rawValue)"
            )
        }
    }

    func testLocaleAwareFormattingRespectsAppLanguage() {
        XCTAssertEqual(L10n.formatDecimal(18.0, fractionDigits: 1, language: .en), "18.0")
        XCTAssertEqual(L10n.formatDecimal(18.0, fractionDigits: 1, language: .de), "18,0")
        XCTAssertEqual(L10n.formatDecimal(18.0, fractionDigits: 1, language: .fr), "18,0")
        XCTAssertEqual(L10n.formatDecimal(18.0, fractionDigits: 1, language: .es), "18,0")

        AppSettings.shared.appLanguage = .en
        L10n.invalidateLanguageCache()
        XCTAssertEqual(SilkMediaFormatHelper.formatByteCount(18 * 1024 * 1024), "18.0 MB")

        AppSettings.shared.appLanguage = .fr
        L10n.invalidateLanguageCache()
        XCTAssertEqual(SilkMediaFormatHelper.formatByteCount(18 * 1024 * 1024), "18,0 MB")

        let durEn = L10n.formatDuration(5400, style: .short, language: .en)
        let durZh = L10n.formatDuration(5400, style: .short, language: .zhHans)
        let durDe = L10n.formatDuration(5400, style: .short, language: .de)
        XCTAssertFalse(durEn.isEmpty)
        XCTAssertFalse(durZh.isEmpty)
        XCTAssertFalse(durDe.isEmpty)
        XCTAssertNotEqual(durEn, durZh)
    }

    func testTMDBLanguageMappingAndUpdateNotesSelectionAllSixLanguages() {
        let expectedTMDB: [AppLanguage: String] = [
            .en: "en-US",
            .zhHans: "zh-CN",
            .zhHant: "zh-TW",
            .es: "es-ES",
            .fr: "fr-FR",
            .de: "de-DE"
        ]
        for (lang, expected) in expectedTMDB {
            XCTAssertEqual(
                SilkMetadataScraperService.tmdbLanguageCode(for: lang.rawValue),
                expected,
                "TMDB mapping mismatch for \(lang.rawValue)"
            )
        }

        let payload: [String: Any] = [
            "notes_en": "English release notes",
            "notes_zh_hans": "简体中文更新说明",
            "notes_zh_hant": "繁體中文更新說明",
            "notes_es": "Notas de la versión",
            "notes_fr": "Notes de version",
            "notes_de": "Versionshinweise"
        ]
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: payload, language: .en), "English release notes")
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: payload, language: .zhHans), "简体中文更新说明")
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: payload, language: .zhHant), "繁體中文更新說明")
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: payload, language: .es), "Notas de la versión")
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: payload, language: .fr), "Notes de version")
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: payload, language: .de), "Versionshinweise")

        // Fallback chain when regional translation is absent
        let fallbackPayload: [String: Any] = [
            "notes_en": "Fallback English",
            "notes_zh": "旧版通用中文"
        ]
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: fallbackPayload, language: .fr), "Fallback English")
        XCTAssertEqual(UpdateService.selectLocalizedNotes(from: fallbackPayload, language: .zhHant), "旧版通用中文")
    }

    func testEastAsianScriptDetectionForPosterBuilderAndTraditionalChineseHelper() {
        XCTAssertEqual(SilkLanguageHelper.localizedLanguageName(for: "cht"), "繁體中文")
        XCTAssertEqual(SilkLanguageHelper.localizedLanguageName(for: "chs"), "简体中文")

        XCTAssertTrue(SilkPosterScreenshotBuilder.containsCJKOrEastAsianScript("千与千寻"))
        XCTAssertTrue(SilkPosterScreenshotBuilder.containsCJKOrEastAsianScript("君の名は。"))
        XCTAssertTrue(SilkPosterScreenshotBuilder.containsCJKOrEastAsianScript("エヴァンゲリオン"))
        XCTAssertTrue(SilkPosterScreenshotBuilder.containsCJKOrEastAsianScript("기생충"))
        XCTAssertFalse(SilkPosterScreenshotBuilder.containsCJKOrEastAsianScript("Interstellar"))
        XCTAssertFalse(SilkPosterScreenshotBuilder.containsCJKOrEastAsianScript("Le Fabuleux Destin d'Amélie"))

        // Render smoke test with Japanese title in French locale (verifies watermark key & font selection)
        AppSettings.shared.appLanguage = .fr
        L10n.invalidateLanguageCache()
        if let cgImg = makeTinyTestCGImage() {
            let poster = SilkPosterScreenshotBuilder.renderGalleryPoster(
                hero: cgImg,
                triptych: [cgImg, cgImg, cgImg],
                metadata: SilkPosterMetadata(
                    title: "君の名は。",
                    resolutionText: "4K UHD",
                    formatSummary: "HEVC · HDR10",
                    captureTimestampText: "00:42:10"
                )
            )
            XCTAssertNotNil(poster)
        }
    }

    func testCoreKitEngineErrorsAndLiveLocalizationWhenNotMock() {
        guard !isCIMockEnvironment else { return }

        AppSettings.shared.appLanguage = .de
        XCTAssertEqual(
            SilkPlayerEngineError.networkReadTimeout.localizedDescription,
            "Zeitüberschreitung beim Lesen des Netzwerkmediums."
        )
        XCTAssertEqual(
            SilkPlayerEngineError.openFormatFailed(detail: "Invalid header").localizedDescription,
            "Medienformat konnte nicht geöffnet werden: Invalid header"
        )

        AppSettings.shared.appLanguage = .fr
        XCTAssertEqual(
            SilkPlayerEngineError.liveStreamInterrupted.localizedDescription,
            "Connexion du flux en direct interrompue"
        )

        AppSettings.shared.appLanguage = .es
        XCTAssertEqual(
            SilkLiveStreamRoute(
                channelId: "c1",
                sourceId: "s1",
                url: "https://example.invalid/live.m3u8",
                label: "线路 2 · 4K"
            ).localizedLabel,
            "Ruta 2 · 4K"
        )
        XCTAssertEqual(
            SilkLiveChannel(
                sourceId: "s1",
                canonicalKey: "news",
                name: "News",
                groupName: "新闻"
            ).localizedGroupName,
            "Noticias"
        )
    }

    private func expectedCopyright(for lang: AppLanguage) -> String {
        switch lang {
        case .en: return "Copyright © 2026 SilkPlayer. All rights reserved."
        case .zhHans: return "Copyright © 2026 SilkPlayer. 保留所有权利。"
        case .zhHant: return "Copyright © 2026 SilkPlayer. 保留一切權利。"
        case .es: return "Copyright © 2026 SilkPlayer. Todos los derechos reservados."
        case .fr: return "Copyright © 2026 SilkPlayer. Tous droits réservés."
        case .de: return "Copyright © 2026 SilkPlayer. Alle Rechte vorbehalten."
        }
    }

    private func makeTinyTestCGImage() -> CGImage? {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: 320,
            height: 180,
            bitsPerComponent: 8,
            bytesPerRow: 320 * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.setFillColor(red: 0.15, green: 0.25, blue: 0.4, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: 320, height: 180))
        return ctx.makeImage()
    }
}
