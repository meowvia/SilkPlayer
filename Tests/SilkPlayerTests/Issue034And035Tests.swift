import XCTest
import AppKit
import SwiftUI
@testable import SilkPlayer

final class Issue034And035Tests: XCTestCase {
    // MARK: - ISSUE-034: PlayerHUDView topBar collision-free layout

    func testTopBarBadgePriorityConvergenceForLongHDRLabels() {
        // 1. Wide desktop (1280pt) retains all 4 badges even with long Dolby Vision label
        let wideVis = HUDTopBarLayoutEngine.specVisibility(
            topBarWidth: 1232,
            tier: .expanded,
            isFullscreen: false,
            isVertical: false,
            isAudioOnly: false,
            hasTitle: true,
            hdrLabel: "Dolby Vision Profile 8.1 (HDR10)",
            hasResolution: true,
            hasCodec: true,
            showClockInTrailing: false
        )
        XCTAssertTrue(wideVis.showHDR)
        XCTAssertTrue(wideVis.showResolution)
        XCTAssertTrue(wideVis.showCodec)
        XCTAssertTrue(wideVis.showMetal)

        // 2. Default 960pt window with HDR10 (BT.2020) converges METAL first to keep center title clear
        let defaultVis = HUDTopBarLayoutEngine.specVisibility(
            topBarWidth: 912,
            tier: .expanded,
            isFullscreen: false,
            isVertical: false,
            isAudioOnly: false,
            hasTitle: true,
            hdrLabel: "HDR10 (BT.2020)",
            hasResolution: true,
            hasCodec: true,
            showClockInTrailing: false
        )
        XCTAssertTrue(defaultVis.showHDR)
        XCTAssertTrue(defaultVis.showResolution)
        XCTAssertTrue(defaultVis.showCodec)
        XCTAssertFalse(defaultVis.showMetal)

        // 3. Compact 660pt window with HDR10 (BT.2020) keeps primary HDR badge and drops secondary badges
        let standardVis = HUDTopBarLayoutEngine.specVisibility(
            topBarWidth: 612,
            tier: .standard,
            isFullscreen: false,
            isVertical: false,
            isAudioOnly: false,
            hasTitle: true,
            hdrLabel: "HDR10 (BT.2020)",
            hasResolution: true,
            hasCodec: true,
            showClockInTrailing: false
        )
        XCTAssertTrue(standardVis.showHDR)
        XCTAssertFalse(standardVis.showResolution)
        XCTAssertFalse(standardVis.showCodec)
        XCTAssertFalse(standardVis.showMetal)

        // 4. Vertical video suppresses spec badges
        let verticalVis = HUDTopBarLayoutEngine.specVisibility(
            topBarWidth: 420,
            tier: .minimal,
            isFullscreen: false,
            isVertical: true,
            isAudioOnly: false,
            hasTitle: false,
            hdrLabel: "HDR10 (BT.2020)",
            hasResolution: true,
            hasCodec: true,
            showClockInTrailing: false
        )
        XCTAssertFalse(verticalVis.showHDR)
        XCTAssertFalse(verticalVis.showResolution)
        XCTAssertFalse(verticalVis.showCodec)
        XCTAssertFalse(verticalVis.showMetal)
    }

    func testTopBarSolveFramesZeroOverlapInvariantAcrossWindowWidths() {
        let widths: [CGFloat] = [360, 480, 640, 660, 860, 960, 1280, 1920]
        let leadingSize = CGSize(width: 340, height: 26)
        let centerSize = CGSize(width: 420, height: 24)
        let trailingSize = CGSize(width: 150, height: 30)

        for width in widths {
            let bounds = CGRect(x: 0, y: 0, width: width, height: 36)
            let frames = HUDTopBarLayoutEngine.solveFrames(
                bounds: bounds,
                leadingNatural: leadingSize,
                centerNatural: centerSize,
                trailingNatural: trailingSize,
                maxCenterWidth: width >= 860 ? 460 : 280
            )

            XCTAssertLessThanOrEqual(frames.trailingFrame.maxX, bounds.maxX + 0.001)
            XCTAssertGreaterThanOrEqual(frames.trailingFrame.minX, bounds.minX - 0.001)

            if let leading = frames.leadingFrame {
                XCTAssertGreaterThanOrEqual(leading.minX, bounds.minX - 0.001)
                XCTAssertLessThanOrEqual(
                    leading.maxX + HUDTopBarLayoutEngine.minimumInterGroupSpacing,
                    frames.trailingFrame.minX + 0.001,
                    "Leading and trailing must never collide at width \(width)"
                )
            }

            if let center = frames.centerFrame {
                XCTAssertGreaterThanOrEqual(center.minX, bounds.minX - 0.001)
                XCTAssertLessThanOrEqual(
                    center.maxX + HUDTopBarLayoutEngine.minimumInterGroupSpacing,
                    frames.trailingFrame.minX + 0.001,
                    "Center title and trailing must never collide at width \(width)"
                )
                if let leading = frames.leadingFrame {
                    XCTAssertLessThanOrEqual(
                        leading.maxX + HUDTopBarLayoutEngine.minimumInterGroupSpacing,
                        center.minX + 0.001,
                        "Leading badges and center title must never overlap at width \(width)"
                    )
                }
            }
        }

        // Wide window keeps center title dead-center when space allows
        let wideBounds = CGRect(x: 0, y: 0, width: 1400, height: 36)
        let wideFrames = HUDTopBarLayoutEngine.solveFrames(
            bounds: wideBounds,
            leadingNatural: CGSize(width: 280, height: 26),
            centerNatural: CGSize(width: 260, height: 24),
            trailingNatural: CGSize(width: 150, height: 30),
            maxCenterWidth: 460
        )
        XCTAssertNotNil(wideFrames.centerFrame)
        XCTAssertEqual(wideFrames.centerFrame?.midX ?? 0, wideBounds.midX, accuracy: 0.5)
    }

    @MainActor
    func testHUDTopBarLayoutSwiftUIComposition() {
        let layoutHost = NSHostingView(
            rootView: HUDTopBarLayout(maxCenterWidth: 460) {
                Text("HDR10 (BT.2020) 4K UHD AV1")
                    .layoutValue(key: HUDTopBarSlotKey.self, value: .leading)
                Text("Very.Long.4K.HDR10.Demo.Movie.Title.2026")
                    .lineLimit(1)
                    .layoutValue(key: HUDTopBarSlotKey.self, value: .center)
                HStack(spacing: 8) {
                    Text("Pin")
                    Text("Info")
                    Text("Close")
                }
                .layoutValue(key: HUDTopBarSlotKey.self, value: .trailing)
            }
        )
        layoutHost.frame = NSRect(x: 0, y: 0, width: 860, height: 40)
        layoutHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(layoutHost.fittingSize.height, 0)
    }

    // MARK: - ISSUE-035: Bidirectional Menu Bar & Localization Consistency

    func testAppleLanguagesSyncCoversBothMixedOSAndAppLanguageDirections() throws {
        let suiteName = "com.silkplayer.tests.issue035.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // 1. OS English + App Chinese -> AppleLanguages pinned to ["zh-Hans"]
        defaults.set(AppLanguage.zhHans.rawValue, forKey: "appLanguage")
        AppSettings.syncProcessAppleLanguages(userDefaults: defaults, preferredLanguages: ["en-US"])
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["zh-Hans"])
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["en-US"]), .zhHans)

        // 2. OS Chinese + App English -> AppleLanguages pinned to ["en"]
        defaults.set(AppLanguage.en.rawValue, forKey: "appLanguage")
        AppSettings.syncProcessAppleLanguages(userDefaults: defaults, preferredLanguages: ["zh-Hans-CN"])
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["en"])
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["zh-Hans-CN"]), .en)

        // 3. Unset appLanguage on English OS clears per-app AppleLanguages override and follows English
        defaults.removeObject(forKey: "appLanguage")
        AppSettings.syncProcessAppleLanguages(userDefaults: defaults, preferredLanguages: ["en-US"])
        XCTAssertNil(defaults.persistentDomain(forName: suiteName)?["AppleLanguages"])
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["en-US"]), .en)

        // 4. Unset appLanguage on third-party OS (e.g. Japanese) pins fallback to ["en"] matching L10n
        AppSettings.syncProcessAppleLanguages(userDefaults: defaults, preferredLanguages: ["ja-JP"])
        XCTAssertEqual(defaults.stringArray(forKey: "AppleLanguages"), ["en"])
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["ja-JP"]), .en)

        // 5. Traditional Chinese variants resolve cleanly to .zhHant without collapsing into .zhHans
        defaults.removeObject(forKey: "appLanguage")
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["zh-Hant-TW"]), .zhHant)
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["zh-HK"]), .zhHant)
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["zh-Hans-CN"]), .zhHans)
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["es-ES"]), .es)
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["fr-FR"]), .fr)
        XCTAssertEqual(AppSettings.resolveEffectiveLanguage(userDefaults: defaults, preferredLanguages: ["de-DE"]), .de)
    }

    func testXcstringsBundlePocResolvesAllSixLanguages() {
        let expectedGreetings: [AppLanguage: String] = [
            .en: "SilkPlayer ready",
            .zhHans: "SilkPlayer 已就绪",
            .zhHant: "SilkPlayer 已就緒",
            .es: "SilkPlayer listo",
            .fr: "SilkPlayer prêt",
            .de: "SilkPlayer bereit"
        ]
        for (language, expected) in expectedGreetings {
            XCTAssertEqual(
                L10n.localized("silk.app.poc.greeting", language: language),
                expected,
                "Expected .xcstrings PoC greeting for \(language.rawValue)"
            )
        }
    }

    @MainActor
    func testRuntimeAppLanguageSwitchUpdatesCommandSyncTokenAndAppleLanguages() {
        let priorLang = AppSettings.shared.appLanguage
        let priorDefaultsLang = UserDefaults.standard.string(forKey: "appLanguage")
        let priorAppleLangs = UserDefaults.standard.object(forKey: "AppleLanguages")
        defer {
            if let priorDefaultsLang {
                UserDefaults.standard.set(priorDefaultsLang, forKey: "appLanguage")
            } else {
                UserDefaults.standard.removeObject(forKey: "appLanguage")
            }
            if let priorAppleLangs {
                UserDefaults.standard.set(priorAppleLangs, forKey: "AppleLanguages")
            } else {
                UserDefaults.standard.removeObject(forKey: "AppleLanguages")
            }
            AppSettings.shared.appLanguage = priorLang
        }

        AppSettings.shared.appLanguage = .en
        let tokenAfterEn = PlayerWindowManager.shared.commandSyncToken
        XCTAssertFalse(L10n.isChinese)
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "AppleLanguages"), ["en"])

        AppSettings.shared.appLanguage = .zhHans
        let tokenAfterZh = PlayerWindowManager.shared.commandSyncToken
        XCTAssertGreaterThan(tokenAfterZh, tokenAfterEn)
        XCTAssertTrue(L10n.isChinese)
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "AppleLanguages"), ["zh-Hans"])

        AppSettings.shared.appLanguage = .en
        XCTAssertGreaterThan(PlayerWindowManager.shared.commandSyncToken, tokenAfterZh)
        XCTAssertFalse(L10n.isChinese)
        XCTAssertEqual(UserDefaults.standard.stringArray(forKey: "AppleLanguages"), ["en"])
    }

    @MainActor
    func testMainMenuLocalizerBidirectionalAlignmentOSEnglishAppChineseAndViceVersa() throws {
        // Scenario 1: OS English + App Chinese (mixed menu before sync)
        let menu = makeMixedSystemMainMenu(systemIsChinese: false, customMenusAreChinese: true)
        SilkMainMenuLocalizer.synchronizeMainMenu(menu, isChinese: true)

        XCTAssertEqual(menu.items.map(\.title), ["SilkPlayer", "文件", "编辑", "显示", "播放", "音频", "字幕", "视频", "窗口", "帮助"])
        let appSubmenu = try XCTUnwrap(menu.items[0].submenu)
        XCTAssertEqual(appSubmenu.items.map(\.title), ["关于 SilkPlayer", "设置...", "服务", "隐藏 SilkPlayer", "隐藏其他", "全部显示", "退出 SilkPlayer"])

        let editSubmenu = try XCTUnwrap(menu.items[2].submenu)
        XCTAssertEqual(editSubmenu.items.map(\.title), ["撤销", "粘贴", "表情与符号"])

        let viewSubmenu = try XCTUnwrap(menu.items[3].submenu)
        XCTAssertEqual(viewSubmenu.items.map(\.title), ["进入全屏幕"])

        let windowSubmenu = try XCTUnwrap(menu.items[8].submenu)
        XCTAssertEqual(
            windowSubmenu.items.map(\.title),
            ["最小化", "缩放", "将窗口拼贴到屏幕左侧", "将窗口移到 INNOCN 40C1R", "媒体属性", "前置全部窗口"]
        )
        XCTAssertEqual(windowSubmenu.items[4].state, .on)
        XCTAssertFalse(windowSubmenu.items[4].title.contains("✓"))

        // Switch across Traditional Chinese, Spanish, French, German, then back to English
        SilkMainMenuLocalizer.synchronizeMainMenu(menu, language: .zhHant)
        XCTAssertEqual(menu.items.map(\.title), ["SilkPlayer", "檔案", "編輯", "顯示", "播放", "音訊", "字幕", "影片", "視窗", "輔助說明"])
        XCTAssertEqual(windowSubmenu.items[4].title, "媒體屬性")
        XCTAssertEqual(windowSubmenu.items[3].title, "將視窗移至 INNOCN 40C1R")

        SilkMainMenuLocalizer.synchronizeMainMenu(menu, language: .es)
        XCTAssertEqual(menu.items.map(\.title), ["SilkPlayer", "Archivo", "Edición", "Visualización", "Reproducción", "Audio", "Subtítulos", "Video", "Ventana", "Ayuda"])
        XCTAssertEqual(appSubmenu.items.last?.title, "Salir de SilkPlayer")

        SilkMainMenuLocalizer.synchronizeMainMenu(menu, language: .fr)
        XCTAssertEqual(menu.items.map(\.title), ["SilkPlayer", "Fichier", "Édition", "Présentation", "Lecture", "Audio", "Sous-titres", "Vidéo", "Fenêtre", "Aide"])
        XCTAssertEqual(windowSubmenu.items[4].title, "Propriétés du média")
        XCTAssertEqual(windowSubmenu.items[3].title, "Déplacer la fenêtre vers INNOCN 40C1R")

        SilkMainMenuLocalizer.synchronizeMainMenu(menu, language: .de)
        XCTAssertEqual(menu.items.map(\.title), ["SilkPlayer", "Ablage", "Bearbeiten", "Darstellung", "Wiedergabe", "Audio", "Untertitel", "Video", "Fenster", "Hilfe"])
        XCTAssertEqual(windowSubmenu.items[3].title, "Fenster auf INNOCN 40C1R bewegen")
        XCTAssertEqual(windowSubmenu.items[4].title, "Medieninfos")

        // Live toggle from German -> English on the same menu bar (verifies German suffix reordering round-trip)
        SilkMainMenuLocalizer.synchronizeMainMenu(menu, isChinese: false)
        XCTAssertEqual(menu.items.map(\.title), ["SilkPlayer", "File", "Edit", "View", "Playback", "Audio", "Subtitle", "Video", "Window", "Help"])
        XCTAssertEqual(appSubmenu.items.map(\.title), ["About SilkPlayer", "Settings...", "Services", "Hide SilkPlayer", "Hide Others", "Show All", "Quit SilkPlayer"])
        XCTAssertEqual(editSubmenu.items.map(\.title), ["Undo", "Paste", "Emoji & Symbols"])
        XCTAssertEqual(viewSubmenu.items.map(\.title), ["Enter Full Screen"])
        XCTAssertEqual(
            windowSubmenu.items.map(\.title),
            ["Minimize", "Zoom", "Tile Window to Left of Screen", "Move Window to INNOCN 40C1R", "Media Properties", "Bring All to Front"]
        )
        XCTAssertEqual(windowSubmenu.items[4].state, .on)

        // Scenario 2: OS Chinese + App English (mixed menu before sync)
        let reverseMenu = makeMixedSystemMainMenu(systemIsChinese: true, customMenusAreChinese: false)
        SilkMainMenuLocalizer.synchronizeMainMenu(reverseMenu, isChinese: false)
        XCTAssertEqual(reverseMenu.items.map(\.title), ["SilkPlayer", "File", "Edit", "View", "Playback", "Audio", "Subtitle", "Video", "Window", "Help"])
        let reverseWindowSubmenu = try XCTUnwrap(reverseMenu.items[8].submenu)
        XCTAssertEqual(
            reverseWindowSubmenu.items.map(\.title),
            ["Minimize", "Zoom", "Tile Window to Left of Screen", "Move Window to INNOCN 40C1R", "Media Properties", "Bring All to Front"]
        )
        XCTAssertEqual(reverseWindowSubmenu.items[4].state, .on)
    }

    @MainActor
    func testSilkLanguageHelperFallbackUsesAppLanguageLocale() {
        let priorLang = AppSettings.shared.appLanguage
        defer { AppSettings.shared.appLanguage = priorLang }

        AppSettings.shared.appLanguage = .zhHans
        let expectedZh = Locale(identifier: "zh-Hans").localizedString(forLanguageCode: "hin")
        XCTAssertEqual(SilkLanguageHelper.localizedLanguageName(for: "hin"), expectedZh)

        AppSettings.shared.appLanguage = .en
        let expectedEn = Locale(identifier: "en").localizedString(forLanguageCode: "hin")
        XCTAssertEqual(SilkLanguageHelper.localizedLanguageName(for: "hin"), expectedEn)
        XCTAssertNotEqual(expectedZh, expectedEn)
    }

    // MARK: - Helpers

    private func makeMixedSystemMainMenu(systemIsChinese: Bool, customMenusAreChinese: Bool) -> NSMenu {
        let mainMenu = NSMenu()

        func makeTop(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let sub = NSMenu(title: title)
            for child in items { sub.addItem(child) }
            item.submenu = sub
            return item
        }

        let appItems: [NSMenuItem] = [
            NSMenuItem(title: customMenusAreChinese ? "关于 SilkPlayer" : "About SilkPlayer", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""),
            NSMenuItem(title: customMenusAreChinese ? "设置..." : "Settings...", action: nil, keyEquivalent: ","),
            NSMenuItem(title: systemIsChinese ? "服务" : "Services", action: nil, keyEquivalent: ""),
            NSMenuItem(title: systemIsChinese ? "隐藏 SilkPlayer" : "Hide SilkPlayer", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h"),
            NSMenuItem(title: systemIsChinese ? "隐藏其他" : "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: ""),
            NSMenuItem(title: systemIsChinese ? "全部显示" : "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: ""),
            NSMenuItem(title: systemIsChinese ? "退出 SilkPlayer" : "Quit SilkPlayer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        ]

        let fileItems: [NSMenuItem] = [
            NSMenuItem(title: customMenusAreChinese ? "打开文件..." : "Open File...", action: nil, keyEquivalent: "o"),
            NSMenuItem(title: systemIsChinese ? "关闭" : "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        ]

        let editItems: [NSMenuItem] = [
            NSMenuItem(title: systemIsChinese ? "撤销" : "Undo", action: Selector(("undo:")), keyEquivalent: "z"),
            NSMenuItem(title: systemIsChinese ? "粘贴" : "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"),
            NSMenuItem(title: systemIsChinese ? "表情与符号" : "Emoji & Symbols", action: #selector(NSApplication.orderFrontCharacterPalette(_:)), keyEquivalent: "")
        ]

        let viewItems: [NSMenuItem] = [
            NSMenuItem(title: systemIsChinese ? "进入全屏幕" : "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "")
        ]

        let mediaPropItem = NSMenuItem(
            title: customMenusAreChinese ? "媒体属性" : "Media Properties",
            action: nil,
            keyEquivalent: "i"
        )
        mediaPropItem.state = .on

        let windowItems: [NSMenuItem] = [
            NSMenuItem(title: systemIsChinese ? "最小化" : "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"),
            NSMenuItem(title: systemIsChinese ? "缩放" : "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""),
            NSMenuItem(title: systemIsChinese ? "将窗口拼贴到屏幕左侧" : "Tile Window to Left of Screen", action: nil, keyEquivalent: ""),
            NSMenuItem(title: systemIsChinese ? "将窗口移到 INNOCN 40C1R" : "Move Window to INNOCN 40C1R", action: nil, keyEquivalent: ""),
            mediaPropItem,
            NSMenuItem(title: systemIsChinese ? "前置全部窗口" : "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        ]

        let helpItems: [NSMenuItem] = [
            NSMenuItem(title: customMenusAreChinese ? "键盘快捷键速查表..." : "Keyboard Shortcuts Cheatsheet...", action: nil, keyEquivalent: "/")
        ]

        mainMenu.addItem(makeTop("SilkPlayer", appItems))
        mainMenu.addItem(makeTop(systemIsChinese ? "文件" : "File", fileItems))
        mainMenu.addItem(makeTop(systemIsChinese ? "编辑" : "Edit", editItems))
        mainMenu.addItem(makeTop(systemIsChinese ? "显示" : "View", viewItems))
        mainMenu.addItem(makeTop(customMenusAreChinese ? "播放" : "Playback", []))
        mainMenu.addItem(makeTop(customMenusAreChinese ? "音频" : "Audio", []))
        mainMenu.addItem(makeTop(customMenusAreChinese ? "字幕" : "Subtitle", []))
        mainMenu.addItem(makeTop(customMenusAreChinese ? "视频" : "Video", []))
        mainMenu.addItem(makeTop(systemIsChinese ? "窗口" : "Window", windowItems))
        mainMenu.addItem(makeTop(systemIsChinese ? "帮助" : "Help", helpItems))

        return mainMenu
    }
}
