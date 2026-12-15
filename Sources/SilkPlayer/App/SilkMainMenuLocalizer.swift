import AppKit

/// Synchronizes AppKit-managed top-level host menus and standard system items
/// with SilkPlayer's active in-app language across all 6 supported locales.
@MainActor
public enum SilkMainMenuLocalizer {
    private static var didInstallTrackingObserver = false

    private enum TopLevelMenuKind: CaseIterable {
        case app
        case file
        case edit
        case view
        case playback
        case audio
        case subtitle
        case video
        case window
        case help

        var localizationKey: String? {
            switch self {
            case .app: return nil
            case .file: return "silk.menu.top.file"
            case .edit: return "silk.menu.top.edit"
            case .view: return "silk.menu.top.view"
            case .playback: return "silk.menu.top.playback"
            case .audio: return "silk.menu.top.audio"
            case .subtitle: return "silk.menu.top.subtitle"
            case .video: return "silk.menu.top.video"
            case .window: return "silk.menu.top.window"
            case .help: return "silk.menu.top.help"
            }
        }

        var defaultTitle: String {
            switch self {
            case .app: return ""
            case .file: return "File"
            case .edit: return "Edit"
            case .view: return "View"
            case .playback: return "Playback"
            case .audio: return "Audio"
            case .subtitle: return "Subtitle"
            case .video: return "Video"
            case .window: return "Window"
            case .help: return "Help"
            }
        }
    }

    private struct ItemSpec {
        let key: String
        let defaultTitle: String
    }

    private static let knownItemSpecs: [ItemSpec] = [
        ItemSpec(key: "silk.menu.item.about", defaultTitle: "About SilkPlayer"),
        ItemSpec(key: "silk.menu.item.settings_ellipsis", defaultTitle: "Settings…"),
        ItemSpec(key: "silk.menu.item.settings_dots", defaultTitle: "Settings..."),
        ItemSpec(key: "silk.menu.item.preferences_ellipsis", defaultTitle: "Preferences…"),
        ItemSpec(key: "silk.menu.item.preferences_dots", defaultTitle: "Preferences..."),
        ItemSpec(key: "silk.menu.item.services", defaultTitle: "Services"),
        ItemSpec(key: "silk.menu.item.hide_app", defaultTitle: "Hide SilkPlayer"),
        ItemSpec(key: "silk.menu.item.hide_others", defaultTitle: "Hide Others"),
        ItemSpec(key: "silk.menu.item.show_all", defaultTitle: "Show All"),
        ItemSpec(key: "silk.menu.item.quit", defaultTitle: "Quit SilkPlayer"),
        ItemSpec(key: "silk.menu.item.new_window", defaultTitle: "New Window"),
        ItemSpec(key: "silk.menu.item.open_file_ellipsis", defaultTitle: "Open File…"),
        ItemSpec(key: "silk.menu.item.open_file_dots", defaultTitle: "Open File..."),
        ItemSpec(key: "silk.menu.item.open_recent", defaultTitle: "Open Recent"),
        ItemSpec(key: "silk.menu.item.clear_menu", defaultTitle: "Clear Menu"),
        ItemSpec(key: "silk.menu.item.close", defaultTitle: "Close"),
        ItemSpec(key: "silk.menu.item.close_all", defaultTitle: "Close All"),
        ItemSpec(key: "silk.menu.item.close_media", defaultTitle: "Close Media"),
        ItemSpec(key: "silk.menu.item.close_window", defaultTitle: "Close Window"),
        ItemSpec(key: "silk.menu.item.undo", defaultTitle: "Undo"),
        ItemSpec(key: "silk.menu.item.redo", defaultTitle: "Redo"),
        ItemSpec(key: "silk.menu.item.cut", defaultTitle: "Cut"),
        ItemSpec(key: "silk.menu.item.copy", defaultTitle: "Copy"),
        ItemSpec(key: "silk.menu.item.paste", defaultTitle: "Paste"),
        ItemSpec(key: "silk.menu.item.paste_match_style", defaultTitle: "Paste and Match Style"),
        ItemSpec(key: "silk.menu.item.delete", defaultTitle: "Delete"),
        ItemSpec(key: "silk.menu.item.select_all", defaultTitle: "Select All"),
        ItemSpec(key: "silk.menu.item.autofill", defaultTitle: "AutoFill"),
        ItemSpec(key: "silk.menu.item.writing_tools", defaultTitle: "Writing Tools"),
        ItemSpec(key: "silk.menu.item.find", defaultTitle: "Find"),
        ItemSpec(key: "silk.menu.item.find_ellipsis", defaultTitle: "Find…"),
        ItemSpec(key: "silk.menu.item.find_dots", defaultTitle: "Find..."),
        ItemSpec(key: "silk.menu.item.find_replace_ellipsis", defaultTitle: "Find and Replace…"),
        ItemSpec(key: "silk.menu.item.find_replace_dots", defaultTitle: "Find and Replace..."),
        ItemSpec(key: "silk.menu.item.find_next", defaultTitle: "Find Next"),
        ItemSpec(key: "silk.menu.item.find_prev", defaultTitle: "Find Previous"),
        ItemSpec(key: "silk.menu.item.use_selection_find", defaultTitle: "Use Selection for Find"),
        ItemSpec(key: "silk.menu.item.jump_to_selection", defaultTitle: "Jump to Selection"),
        ItemSpec(key: "silk.menu.item.spelling_grammar", defaultTitle: "Spelling and Grammar"),
        ItemSpec(key: "silk.menu.item.show_spelling_grammar", defaultTitle: "Show Spelling and Grammar"),
        ItemSpec(key: "silk.menu.item.check_document_now", defaultTitle: "Check Document Now"),
        ItemSpec(key: "silk.menu.item.check_spelling_typing", defaultTitle: "Check Spelling While Typing"),
        ItemSpec(key: "silk.menu.item.check_grammar_spelling", defaultTitle: "Check Grammar With Spelling"),
        ItemSpec(key: "silk.menu.item.correct_spelling_auto", defaultTitle: "Correct Spelling Automatically"),
        ItemSpec(key: "silk.menu.item.substitutions", defaultTitle: "Substitutions"),
        ItemSpec(key: "silk.menu.item.show_substitutions", defaultTitle: "Show Substitutions"),
        ItemSpec(key: "silk.menu.item.smart_copy_paste", defaultTitle: "Smart Copy/Paste"),
        ItemSpec(key: "silk.menu.item.smart_quotes", defaultTitle: "Smart Quotes"),
        ItemSpec(key: "silk.menu.item.smart_dashes", defaultTitle: "Smart Dashes"),
        ItemSpec(key: "silk.menu.item.smart_links", defaultTitle: "Smart Links"),
        ItemSpec(key: "silk.menu.item.data_detectors", defaultTitle: "Data Detectors"),
        ItemSpec(key: "silk.menu.item.text_replacement", defaultTitle: "Text Replacement"),
        ItemSpec(key: "silk.menu.item.transformations", defaultTitle: "Transformations"),
        ItemSpec(key: "silk.menu.item.make_upper_case", defaultTitle: "Make Upper Case"),
        ItemSpec(key: "silk.menu.item.make_lower_case", defaultTitle: "Make Lower Case"),
        ItemSpec(key: "silk.menu.item.capitalize", defaultTitle: "Capitalize"),
        ItemSpec(key: "silk.menu.item.speech", defaultTitle: "Speech"),
        ItemSpec(key: "silk.menu.item.start_speaking", defaultTitle: "Start Speaking"),
        ItemSpec(key: "silk.menu.item.stop_speaking", defaultTitle: "Stop Speaking"),
        ItemSpec(key: "silk.menu.item.start_dictation_ellipsis", defaultTitle: "Start Dictation…"),
        ItemSpec(key: "silk.menu.item.start_dictation_dots", defaultTitle: "Start Dictation..."),
        ItemSpec(key: "silk.menu.item.emoji_symbols", defaultTitle: "Emoji & Symbols"),
        ItemSpec(key: "silk.menu.item.show_toolbar", defaultTitle: "Show Toolbar"),
        ItemSpec(key: "silk.menu.item.hide_toolbar", defaultTitle: "Hide Toolbar"),
        ItemSpec(key: "silk.menu.item.customize_toolbar_ellipsis", defaultTitle: "Customize Toolbar…"),
        ItemSpec(key: "silk.menu.item.customize_toolbar_dots", defaultTitle: "Customize Toolbar..."),
        ItemSpec(key: "silk.menu.item.show_sidebar", defaultTitle: "Show Sidebar"),
        ItemSpec(key: "silk.menu.item.hide_sidebar", defaultTitle: "Hide Sidebar"),
        ItemSpec(key: "silk.menu.item.enter_full_screen", defaultTitle: "Enter Full Screen"),
        ItemSpec(key: "silk.menu.item.exit_full_screen", defaultTitle: "Exit Full Screen"),
        ItemSpec(key: "silk.menu.item.show_tab_bar", defaultTitle: "Show Tab Bar"),
        ItemSpec(key: "silk.menu.item.hide_tab_bar", defaultTitle: "Hide Tab Bar"),
        ItemSpec(key: "silk.menu.item.show_all_tabs", defaultTitle: "Show All Tabs"),
        ItemSpec(key: "silk.menu.item.show_next_tab", defaultTitle: "Show Next Tab"),
        ItemSpec(key: "silk.menu.item.show_prev_tab", defaultTitle: "Show Previous Tab"),
        ItemSpec(key: "silk.menu.item.move_tab_new_window", defaultTitle: "Move Tab to New Window"),
        ItemSpec(key: "silk.menu.item.merge_all_windows", defaultTitle: "Merge All Windows"),
        ItemSpec(key: "silk.menu.item.minimize", defaultTitle: "Minimize"),
        ItemSpec(key: "silk.menu.item.minimize_all", defaultTitle: "Minimize All"),
        ItemSpec(key: "silk.menu.item.zoom", defaultTitle: "Zoom"),
        ItemSpec(key: "silk.menu.item.fill", defaultTitle: "Fill"),
        ItemSpec(key: "silk.menu.item.center", defaultTitle: "Center"),
        ItemSpec(key: "silk.menu.item.move_resize", defaultTitle: "Move & Resize"),
        ItemSpec(key: "silk.menu.item.full_screen_tile", defaultTitle: "Full Screen Tile"),
        ItemSpec(key: "silk.menu.item.left", defaultTitle: "Left"),
        ItemSpec(key: "silk.menu.item.right", defaultTitle: "Right"),
        ItemSpec(key: "silk.menu.item.top", defaultTitle: "Top"),
        ItemSpec(key: "silk.menu.item.bottom", defaultTitle: "Bottom"),
        ItemSpec(key: "silk.menu.item.halves", defaultTitle: "Halves"),
        ItemSpec(key: "silk.menu.item.quarters", defaultTitle: "Quarters"),
        ItemSpec(key: "silk.menu.item.arrange", defaultTitle: "Arrange"),
        ItemSpec(key: "silk.menu.item.left_right", defaultTitle: "Left & Right"),
        ItemSpec(key: "silk.menu.item.right_left", defaultTitle: "Right & Left"),
        ItemSpec(key: "silk.menu.item.top_bottom", defaultTitle: "Top & Bottom"),
        ItemSpec(key: "silk.menu.item.bottom_top", defaultTitle: "Bottom & Top"),
        ItemSpec(key: "silk.menu.item.return_previous_size", defaultTitle: "Return to Previous Size"),
        ItemSpec(key: "silk.menu.item.tile_left", defaultTitle: "Tile Window to Left of Screen"),
        ItemSpec(key: "silk.menu.item.tile_right", defaultTitle: "Tile Window to Right of Screen"),
        ItemSpec(key: "silk.menu.item.replace_tiled_window", defaultTitle: "Replace Tiled Window"),
        ItemSpec(key: "silk.menu.item.remove_from_set", defaultTitle: "Remove Window from Set"),
        ItemSpec(key: "silk.menu.item.bring_all_front", defaultTitle: "Bring All to Front"),
        ItemSpec(key: "silk.menu.item.media_properties", defaultTitle: "Media Properties"),
        ItemSpec(key: "silk.menu.item.playlist", defaultTitle: "Playlist"),
        ItemSpec(key: "silk.menu.item.expand_music_queue", defaultTitle: "Expand Music Queue"),
        ItemSpec(key: "silk.menu.item.collapse_music_queue", defaultTitle: "Collapse Music Queue"),
        ItemSpec(key: "silk.menu.item.float_on_top", defaultTitle: "Float on Top"),
        ItemSpec(key: "silk.menu.item.shortcuts_dots", defaultTitle: "Keyboard Shortcuts Cheatsheet..."),
        ItemSpec(key: "silk.menu.item.shortcuts_ellipsis", defaultTitle: "Keyboard Shortcuts Cheatsheet…"),
        ItemSpec(key: "silk.menu.item.silkplayer_help", defaultTitle: "SilkPlayer Help")
    ]

    private static let topLevelTitleLookup: [String: TopLevelMenuKind] = {
        var map: [String: TopLevelMenuKind] = [
            "视图": .view
        ]
        for kind in TopLevelMenuKind.allCases {
            guard let key = kind.localizationKey else { continue }
            map[kind.defaultTitle] = kind
            for lang in AppLanguage.allCases {
                let localized = L10n.localized(key, defaultValue: kind.defaultTitle, language: lang)
                map[localized] = kind
            }
        }
        return map
    }()

    private static let exactTitleToSpecLookup: [String: ItemSpec] = {
        var map: [String: ItemSpec] = [:]
        for spec in knownItemSpecs {
            map[spec.defaultTitle] = spec
            for lang in AppLanguage.allCases {
                let localized = L10n.localized(spec.key, defaultValue: spec.defaultTitle, language: lang)
                if map[localized] == nil {
                    map[localized] = spec
                }
            }
        }
        return map
    }()

    private static let movePrefixKeys: [(key: String, defaultFormat: String)] = [
        ("silk.menu.prefix.move_window_to", "Move Window to %@"),
        ("silk.menu.prefix.move_to", "Move to %@")
    ]

    private static let movePrefixAffixes: [(key: String, defaultFormat: String, head: String, tail: String)] = {
        var rules: [(key: String, defaultFormat: String, head: String, tail: String)] = []
        for entry in movePrefixKeys {
            for lang in AppLanguage.allCases {
                let fmt = L10n.localized(entry.key, defaultValue: entry.defaultFormat, language: lang)
                let parts = fmt.components(separatedBy: "%@")
                if parts.count == 2 {
                    rules.append((entry.key, entry.defaultFormat, parts[0], parts[1]))
                }
            }
        }
        // Check longer prefixes first so "Move Window to " wins over "Move to ".
        return rules.sorted { ($0.head.count + $0.tail.count) > ($1.head.count + $1.tail.count) }
    }()

    public static func installTrackingObserverIfNeeded() {
        guard !didInstallTrackingObserver else { return }
        didInstallTrackingObserver = true
        NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                synchronizeMainMenu()
            }
        }
    }

    public static func synchronizeMainMenu(
        _ menu: NSMenu? = NSApp?.mainMenu,
        language: AppLanguage = L10n.currentLanguage
    ) {
        guard let menu else { return }
        for (index, topItem) in menu.items.enumerated() {
            if let kind = classifyTopLevelMenu(topItem, index: index),
               let title = localizedTitle(for: kind, language: language) {
                topItem.title = title
                topItem.submenu?.title = title
            }
            if let submenu = topItem.submenu {
                synchronizeSubmenu(submenu, language: language)
            }
        }
    }

    public static func synchronizeMainMenu(
        _ menu: NSMenu? = NSApp?.mainMenu,
        isChinese: Bool
    ) {
        synchronizeMainMenu(menu, language: isChinese ? .zhHans : .en)
    }

    private static func classifyTopLevelMenu(_ item: NSMenuItem, index: Int) -> TopLevelMenuKind? {
        let submenu = item.submenu
        if let app = NSApp {
            if let windowsMenu = app.windowsMenu, submenu === windowsMenu {
                return .window
            }
            if let helpMenu = app.helpMenu, submenu === helpMenu {
                return .help
            }
        }
        if index == 0 || containsSelector(in: submenu, names: ["terminate:", "hide:"]) {
            return .app
        }
        if containsSelector(in: submenu, names: ["performMiniaturize:", "performZoom:", "arrangeInFront:"]) {
            return .window
        }
        if containsSelector(in: submenu, names: ["showHelp:"]) {
            return .help
        }
        if containsSelector(in: submenu, names: ["toggleFullScreen:", "toggleToolbarShown:"]) {
            return .view
        }
        if containsSelector(in: submenu, names: ["copy:", "paste:", "undo:"]) {
            return .edit
        }
        if containsSelector(in: submenu, names: ["performClose:"]) {
            return .file
        }

        switch item.identifier?.rawValue {
        case "silk.menu.file": return .file
        case "silk.menu.edit": return .edit
        case "silk.menu.view": return .view
        case "silk.menu.playback": return .playback
        case "silk.menu.audio": return .audio
        case "silk.menu.subtitle": return .subtitle
        case "silk.menu.video": return .video
        case "silk.menu.window": return .window
        case "silk.menu.help": return .help
        default: break
        }

        if let mapped = topLevelTitleLookup[item.title] {
            return mapped
        }

        if containsKeyEquivalent(in: submenu, char: "/", modifiers: .command) {
            return .help
        }
        if containsKeyEquivalent(in: submenu, char: "o", modifiers: .command)
            || containsKeyEquivalent(in: submenu, char: "n", modifiers: .command) {
            return .file
        }
        if containsKeyEquivalent(in: submenu, char: "f", modifiers: .command) {
            return .video
        }
        if containsKeyEquivalent(in: submenu, char: "m", modifiers: []) {
            return .audio
        }
        if containsKeyEquivalent(in: submenu, char: "s", modifiers: []) {
            return .subtitle
        }
        return nil
    }

    private static func localizedTitle(for kind: TopLevelMenuKind, language: AppLanguage) -> String? {
        guard let key = kind.localizationKey else { return nil }
        return L10n.localized(key, defaultValue: kind.defaultTitle, language: language)
    }

    private static func synchronizeSubmenu(_ menu: NSMenu, language: AppLanguage) {
        for item in menu.items {
            guard !item.isSeparatorItem, item.view == nil else { continue }
            if let localized = localizedItemTitle(for: item, language: language) {
                item.title = localized
                item.submenu?.title = localized
            }
            if let childMenu = item.submenu {
                synchronizeSubmenu(childMenu, language: language)
            }
        }
    }

    private static func localizedItemTitle(for item: NSMenuItem, language: AppLanguage) -> String? {
        if let app = NSApp, let servicesMenu = app.servicesMenu, item.submenu === servicesMenu {
            return L10n.localized("silk.menu.item.services", defaultValue: "Services", language: language)
        }

        if let actionName = item.action.map(NSStringFromSelector) {
            if let bySelector = localizedTitleBySelector(actionName, item: item, language: language) {
                return bySelector
            }
        }

        if let spec = exactTitleToSpecLookup[item.title] {
            return L10n.localized(spec.key, defaultValue: spec.defaultTitle, language: language)
        }

        return localizedPrefixTitle(item.title, language: language)
    }

    private static func localizedTitleBySelector(
        _ selectorName: String,
        item: NSMenuItem,
        language: AppLanguage
    ) -> String? {
        switch selectorName {
        case "orderFrontStandardAboutPanel:":
            return L10n.localized("silk.menu.item.about", defaultValue: "About SilkPlayer", language: language)
        case "hide:":
            return L10n.localized("silk.menu.item.hide_app", defaultValue: "Hide SilkPlayer", language: language)
        case "hideOtherApplications:":
            return L10n.localized("silk.menu.item.hide_others", defaultValue: "Hide Others", language: language)
        case "unhideAllApplications:":
            return L10n.localized("silk.menu.item.show_all", defaultValue: "Show All", language: language)
        case "terminate:":
            return L10n.localized("silk.menu.item.quit", defaultValue: "Quit SilkPlayer", language: language)
        case "performClose:":
            return L10n.localized("silk.menu.item.close", defaultValue: "Close", language: language)
        case "clearRecentDocuments:":
            return L10n.localized("silk.menu.item.clear_menu", defaultValue: "Clear Menu", language: language)
        case "undo:":
            return L10n.localized("silk.menu.item.undo", defaultValue: "Undo", language: language)
        case "redo:":
            return L10n.localized("silk.menu.item.redo", defaultValue: "Redo", language: language)
        case "cut:":
            return L10n.localized("silk.menu.item.cut", defaultValue: "Cut", language: language)
        case "copy:":
            return L10n.localized("silk.menu.item.copy", defaultValue: "Copy", language: language)
        case "paste:":
            return L10n.localized("silk.menu.item.paste", defaultValue: "Paste", language: language)
        case "pasteAsPlainText:":
            return L10n.localized("silk.menu.item.paste_match_style", defaultValue: "Paste and Match Style", language: language)
        case "delete:":
            return L10n.localized("silk.menu.item.delete", defaultValue: "Delete", language: language)
        case "selectAll:":
            return L10n.localized("silk.menu.item.select_all", defaultValue: "Select All", language: language)
        case "startDictation:":
            return L10n.localized("silk.menu.item.start_dictation_ellipsis", defaultValue: "Start Dictation…", language: language)
        case "orderFrontCharacterPalette:":
            return L10n.localized("silk.menu.item.emoji_symbols", defaultValue: "Emoji & Symbols", language: language)
        case "performMiniaturize:":
            return L10n.localized("silk.menu.item.minimize", defaultValue: "Minimize", language: language)
        case "miniaturizeAll:":
            return L10n.localized("silk.menu.item.minimize_all", defaultValue: "Minimize All", language: language)
        case "performZoom:":
            return L10n.localized("silk.menu.item.zoom", defaultValue: "Zoom", language: language)
        case "arrangeInFront:":
            return L10n.localized("silk.menu.item.bring_all_front", defaultValue: "Bring All to Front", language: language)
        case "selectNextTab:":
            return L10n.localized("silk.menu.item.show_next_tab", defaultValue: "Show Next Tab", language: language)
        case "selectPreviousTab:":
            return L10n.localized("silk.menu.item.show_prev_tab", defaultValue: "Show Previous Tab", language: language)
        case "moveTabToNewWindow:":
            return L10n.localized("silk.menu.item.move_tab_new_window", defaultValue: "Move Tab to New Window", language: language)
        case "mergeAllWindows:":
            return L10n.localized("silk.menu.item.merge_all_windows", defaultValue: "Merge All Windows", language: language)
        case "showHelp:":
            return L10n.localized("silk.menu.item.silkplayer_help", defaultValue: "SilkPlayer Help", language: language)
        case "toggleFullScreen:":
            let isFullScreen = (NSApp?.keyWindow?.styleMask.contains(.fullScreen) == true)
                || item.state == .on
                || exactTitleToSpecLookup[item.title]?.key == "silk.menu.item.exit_full_screen"
            return isFullScreen
                ? L10n.localized("silk.menu.item.exit_full_screen", defaultValue: "Exit Full Screen", language: language)
                : L10n.localized("silk.menu.item.enter_full_screen", defaultValue: "Enter Full Screen", language: language)
        case "toggleToolbarShown:":
            let isToolbarVisible = (NSApp?.keyWindow?.toolbar?.isVisible == true)
                || item.state == .on
                || exactTitleToSpecLookup[item.title]?.key == "silk.menu.item.hide_toolbar"
            return isToolbarVisible
                ? L10n.localized("silk.menu.item.hide_toolbar", defaultValue: "Hide Toolbar", language: language)
                : L10n.localized("silk.menu.item.show_toolbar", defaultValue: "Show Toolbar", language: language)
        case "runToolbarCustomizationPalette:":
            return L10n.localized("silk.menu.item.customize_toolbar_ellipsis", defaultValue: "Customize Toolbar…", language: language)
        case "toggleSidebar:":
            let isSidebarVisible = item.state == .on
                || exactTitleToSpecLookup[item.title]?.key == "silk.menu.item.hide_sidebar"
            return isSidebarVisible
                ? L10n.localized("silk.menu.item.hide_sidebar", defaultValue: "Hide Sidebar", language: language)
                : L10n.localized("silk.menu.item.show_sidebar", defaultValue: "Show Sidebar", language: language)
        case "toggleTabBar:":
            let isTabBarVisible = (NSApp?.keyWindow?.tabGroup?.isTabBarVisible == true)
                || item.state == .on
                || exactTitleToSpecLookup[item.title]?.key == "silk.menu.item.hide_tab_bar"
            return isTabBarVisible
                ? L10n.localized("silk.menu.item.hide_tab_bar", defaultValue: "Hide Tab Bar", language: language)
                : L10n.localized("silk.menu.item.show_tab_bar", defaultValue: "Show Tab Bar", language: language)
        default:
            return nil
        }
    }

    private static func localizedPrefixTitle(_ title: String, language: AppLanguage) -> String? {
        for rule in movePrefixAffixes {
            guard title.hasPrefix(rule.head), title.hasSuffix(rule.tail) else { continue }
            let start = title.index(title.startIndex, offsetBy: rule.head.count)
            let end = title.index(title.endIndex, offsetBy: -rule.tail.count)
            guard start <= end else { continue }
            let screenName = String(title[start..<end]).trimmingCharacters(in: .whitespaces)
            return L10n.localizedFormat(rule.key, defaultFormat: rule.defaultFormat, language: language, screenName)
        }
        return nil
    }

    private static func containsSelector(in menu: NSMenu?, names: [String]) -> Bool {
        guard let menu else { return false }
        let targetSet = Set(names)
        return menu.items.contains { item in
            guard let action = item.action else { return false }
            return targetSet.contains(NSStringFromSelector(action))
        }
    }

    private static func containsKeyEquivalent(
        in menu: NSMenu?,
        char: String,
        modifiers: NSEvent.ModifierFlags
    ) -> Bool {
        guard let menu else { return false }
        return menu.items.contains { item in
            item.keyEquivalent == char && item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift]) == modifiers
        }
    }
}
