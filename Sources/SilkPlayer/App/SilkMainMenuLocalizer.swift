import AppKit

/// Synchronizes AppKit-managed top-level host menus and standard system items
/// with SilkPlayer's in-app language (`L10n.isChinese`), preventing mixed-language
/// menus when macOS system language differs from `appLanguage` or after live switches.
@MainActor
public enum SilkMainMenuLocalizer {
    private static var didInstallTrackingObserver = false

    private enum TopLevelMenuKind {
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
    }

    private struct BilingualPair {
        let en: String
        let zh: String
    }

    private static let exactPairs: [BilingualPair] = [
        BilingualPair(en: "About SilkPlayer", zh: "关于 SilkPlayer"),
        BilingualPair(en: "Settings...", zh: "设置..."),
        BilingualPair(en: "Settings…", zh: "设置…"),
        BilingualPair(en: "Preferences...", zh: "偏好设置..."),
        BilingualPair(en: "Preferences…", zh: "偏好设置…"),
        BilingualPair(en: "Services", zh: "服务"),
        BilingualPair(en: "Hide SilkPlayer", zh: "隐藏 SilkPlayer"),
        BilingualPair(en: "Hide Others", zh: "隐藏其他"),
        BilingualPair(en: "Show All", zh: "全部显示"),
        BilingualPair(en: "Quit SilkPlayer", zh: "退出 SilkPlayer"),
        BilingualPair(en: "New Window", zh: "新建窗口"),
        BilingualPair(en: "Open File...", zh: "打开文件..."),
        BilingualPair(en: "Open File…", zh: "打开文件…"),
        BilingualPair(en: "Open Recent", zh: "打开最近使用的文稿"),
        BilingualPair(en: "Clear Menu", zh: "清除菜单"),
        BilingualPair(en: "Close", zh: "关闭"),
        BilingualPair(en: "Close All", zh: "全部关闭"),
        BilingualPair(en: "Close Media", zh: "关闭当前媒体"),
        BilingualPair(en: "Close Window", zh: "关闭窗口"),
        BilingualPair(en: "Undo", zh: "撤销"),
        BilingualPair(en: "Redo", zh: "重做"),
        BilingualPair(en: "Cut", zh: "剪切"),
        BilingualPair(en: "Copy", zh: "拷贝"),
        BilingualPair(en: "Paste", zh: "粘贴"),
        BilingualPair(en: "Paste and Match Style", zh: "粘贴并匹配样式"),
        BilingualPair(en: "Delete", zh: "删除"),
        BilingualPair(en: "Select All", zh: "全选"),
        BilingualPair(en: "AutoFill", zh: "自动填充"),
        BilingualPair(en: "Writing Tools", zh: "写作工具"),
        BilingualPair(en: "Find", zh: "查找"),
        BilingualPair(en: "Find...", zh: "查找..."),
        BilingualPair(en: "Find…", zh: "查找…"),
        BilingualPair(en: "Find and Replace...", zh: "查找和替换..."),
        BilingualPair(en: "Find and Replace…", zh: "查找和替换…"),
        BilingualPair(en: "Find Next", zh: "查找下一个"),
        BilingualPair(en: "Find Previous", zh: "查找上一个"),
        BilingualPair(en: "Use Selection for Find", zh: "查找所选内容"),
        BilingualPair(en: "Jump to Selection", zh: "跳到所选内容"),
        BilingualPair(en: "Spelling and Grammar", zh: "拼写和语法"),
        BilingualPair(en: "Show Spelling and Grammar", zh: "显示拼写和语法"),
        BilingualPair(en: "Check Document Now", zh: "立即检查文稿"),
        BilingualPair(en: "Check Spelling While Typing", zh: "键入时检查拼写"),
        BilingualPair(en: "Check Grammar With Spelling", zh: "检查拼写和语法"),
        BilingualPair(en: "Correct Spelling Automatically", zh: "自动纠正拼写"),
        BilingualPair(en: "Substitutions", zh: "替换"),
        BilingualPair(en: "Show Substitutions", zh: "显示替换"),
        BilingualPair(en: "Smart Copy/Paste", zh: "智能拷贝/粘贴"),
        BilingualPair(en: "Smart Quotes", zh: "智能引号"),
        BilingualPair(en: "Smart Dashes", zh: "智能破折号"),
        BilingualPair(en: "Smart Links", zh: "智能链接"),
        BilingualPair(en: "Data Detectors", zh: "数据检测器"),
        BilingualPair(en: "Text Replacement", zh: "文本替换"),
        BilingualPair(en: "Transformations", zh: "转换"),
        BilingualPair(en: "Make Upper Case", zh: "变为大写"),
        BilingualPair(en: "Make Lower Case", zh: "变为小写"),
        BilingualPair(en: "Capitalize", zh: "首字母大写"),
        BilingualPair(en: "Speech", zh: "语音"),
        BilingualPair(en: "Start Speaking", zh: "开始朗读"),
        BilingualPair(en: "Stop Speaking", zh: "停止朗读"),
        BilingualPair(en: "Start Dictation...", zh: "开始听写..."),
        BilingualPair(en: "Start Dictation…", zh: "开始听写…"),
        BilingualPair(en: "Emoji & Symbols", zh: "表情与符号"),
        BilingualPair(en: "Show Toolbar", zh: "显示工具栏"),
        BilingualPair(en: "Hide Toolbar", zh: "隐藏工具栏"),
        BilingualPair(en: "Customize Toolbar...", zh: "自定工具栏..."),
        BilingualPair(en: "Customize Toolbar…", zh: "自定工具栏…"),
        BilingualPair(en: "Show Sidebar", zh: "显示边栏"),
        BilingualPair(en: "Hide Sidebar", zh: "隐藏边栏"),
        BilingualPair(en: "Enter Full Screen", zh: "进入全屏幕"),
        BilingualPair(en: "Exit Full Screen", zh: "退出全屏幕"),
        BilingualPair(en: "Show Tab Bar", zh: "显示标签页栏"),
        BilingualPair(en: "Hide Tab Bar", zh: "隐藏标签页栏"),
        BilingualPair(en: "Show All Tabs", zh: "显示所有标签页"),
        BilingualPair(en: "Show Next Tab", zh: "显示下一个标签页"),
        BilingualPair(en: "Show Previous Tab", zh: "显示上一个标签页"),
        BilingualPair(en: "Move Tab to New Window", zh: "将标签页移到新窗口"),
        BilingualPair(en: "Merge All Windows", zh: "合并所有窗口"),
        BilingualPair(en: "Minimize", zh: "最小化"),
        BilingualPair(en: "Minimize All", zh: "全部最小化"),
        BilingualPair(en: "Zoom", zh: "缩放"),
        BilingualPair(en: "Fill", zh: "填充"),
        BilingualPair(en: "Center", zh: "居中"),
        BilingualPair(en: "Move & Resize", zh: "移动与调整大小"),
        BilingualPair(en: "Full Screen Tile", zh: "全屏幕平铺"),
        BilingualPair(en: "Left", zh: "左侧"),
        BilingualPair(en: "Right", zh: "右侧"),
        BilingualPair(en: "Top", zh: "顶部"),
        BilingualPair(en: "Bottom", zh: "底部"),
        BilingualPair(en: "Halves", zh: "二分屏"),
        BilingualPair(en: "Quarters", zh: "四分屏"),
        BilingualPair(en: "Arrange", zh: "排列"),
        BilingualPair(en: "Left & Right", zh: "左右排列"),
        BilingualPair(en: "Right & Left", zh: "右左排列"),
        BilingualPair(en: "Top & Bottom", zh: "上下排列"),
        BilingualPair(en: "Bottom & Top", zh: "下上排列"),
        BilingualPair(en: "Return to Previous Size", zh: "恢复上一大小"),
        BilingualPair(en: "Tile Window to Left of Screen", zh: "将窗口拼贴到屏幕左侧"),
        BilingualPair(en: "Tile Window to Right of Screen", zh: "将窗口拼贴到屏幕右侧"),
        BilingualPair(en: "Replace Tiled Window", zh: "替换拼贴窗口"),
        BilingualPair(en: "Remove Window from Set", zh: "从窗口集中移除"),
        BilingualPair(en: "Bring All to Front", zh: "前置全部窗口"),
        BilingualPair(en: "Media Properties", zh: "媒体属性"),
        BilingualPair(en: "Playlist", zh: "播放列表"),
        BilingualPair(en: "Expand Music Queue", zh: "展开音乐列表"),
        BilingualPair(en: "Collapse Music Queue", zh: "收起音乐列表"),
        BilingualPair(en: "Float on Top", zh: "置顶浮动"),
        BilingualPair(en: "Keyboard Shortcuts Cheatsheet...", zh: "键盘快捷键速查表..."),
        BilingualPair(en: "Keyboard Shortcuts Cheatsheet…", zh: "键盘快捷键速查表…"),
        BilingualPair(en: "SilkPlayer Help", zh: "SilkPlayer 帮助")
    ]

    private static let exactTitleLookup: [String: BilingualPair] = {
        var map: [String: BilingualPair] = [:]
        for pair in exactPairs {
            map[pair.en] = pair
            map[pair.zh] = pair
        }
        return map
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
        isChinese: Bool = L10n.isChinese
    ) {
        guard let menu else { return }
        for (index, topItem) in menu.items.enumerated() {
            if let kind = classifyTopLevelMenu(topItem, index: index) {
                if let title = localizedTitle(for: kind, isChinese: isChinese) {
                    topItem.title = title
                    topItem.submenu?.title = title
                }
            }
            if let submenu = topItem.submenu {
                synchronizeSubmenu(submenu, isChinese: isChinese)
            }
        }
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

        switch item.title {
        case "File", "文件": return .file
        case "Edit", "编辑": return .edit
        case "View", "显示", "视图": return .view
        case "Playback", "播放": return .playback
        case "Audio", "音频": return .audio
        case "Subtitle", "字幕": return .subtitle
        case "Video", "视频": return .video
        case "Window", "窗口": return .window
        case "Help", "帮助": return .help
        default: break
        }

        if containsSelector(in: submenu, names: ["performMiniaturize:", "performZoom:", "arrangeInFront:"]) {
            return .window
        }
        if containsSelector(in: submenu, names: ["showHelp:"]) ||
            containsTitle(in: submenu, titles: ["Keyboard Shortcuts Cheatsheet...", "键盘快捷键速查表..."]) {
            return .help
        }
        if containsSelector(in: submenu, names: ["toggleFullScreen:", "toggleToolbarShown:"]) {
            return .view
        }
        if containsSelector(in: submenu, names: ["copy:", "paste:", "undo:"]) {
            return .edit
        }
        if containsSelector(in: submenu, names: ["performClose:"]) ||
            containsTitle(in: submenu, titles: ["Open File...", "打开文件...", "New Window", "新建窗口"]) {
            return .file
        }
        return nil
    }

    private static func localizedTitle(for kind: TopLevelMenuKind, isChinese: Bool) -> String? {
        switch kind {
        case .app: return nil
        case .file: return isChinese ? "文件" : "File"
        case .edit: return isChinese ? "编辑" : "Edit"
        case .view: return isChinese ? "显示" : "View"
        case .playback: return isChinese ? "播放" : "Playback"
        case .audio: return isChinese ? "音频" : "Audio"
        case .subtitle: return isChinese ? "字幕" : "Subtitle"
        case .video: return isChinese ? "视频" : "Video"
        case .window: return isChinese ? "窗口" : "Window"
        case .help: return isChinese ? "帮助" : "Help"
        }
    }

    private static func synchronizeSubmenu(_ menu: NSMenu, isChinese: Bool) {
        for item in menu.items {
            guard !item.isSeparatorItem, item.view == nil else { continue }
            if let localized = localizedItemTitle(for: item, isChinese: isChinese) {
                item.title = localized
                item.submenu?.title = localized
            }
            if let childMenu = item.submenu {
                synchronizeSubmenu(childMenu, isChinese: isChinese)
            }
        }
    }

    private static func localizedItemTitle(for item: NSMenuItem, isChinese: Bool) -> String? {
        if let app = NSApp, let servicesMenu = app.servicesMenu, item.submenu === servicesMenu {
            return isChinese ? "服务" : "Services"
        }

        if let actionName = item.action.map(NSStringFromSelector) {
            if let bySelector = localizedTitleBySelector(actionName, currentTitle: item.title, isChinese: isChinese) {
                return bySelector
            }
        }

        let hasCheckSuffix = item.title.hasSuffix(" ✓")
        let baseTitle = hasCheckSuffix ? String(item.title.dropLast(2)) : item.title

        if let pair = exactTitleLookup[baseTitle] {
            let localized = isChinese ? pair.zh : pair.en
            return hasCheckSuffix ? localized + " ✓" : localized
        }

        return localizedPrefixTitle(baseTitle, isChinese: isChinese)
    }

    private static func localizedTitleBySelector(
        _ selectorName: String,
        currentTitle: String,
        isChinese: Bool
    ) -> String? {
        switch selectorName {
        case "orderFrontStandardAboutPanel:": return isChinese ? "关于 SilkPlayer" : "About SilkPlayer"
        case "hide:": return isChinese ? "隐藏 SilkPlayer" : "Hide SilkPlayer"
        case "hideOtherApplications:": return isChinese ? "隐藏其他" : "Hide Others"
        case "unhideAllApplications:": return isChinese ? "全部显示" : "Show All"
        case "terminate:": return isChinese ? "退出 SilkPlayer" : "Quit SilkPlayer"
        case "performClose:": return isChinese ? "关闭" : "Close"
        case "clearRecentDocuments:": return isChinese ? "清除菜单" : "Clear Menu"
        case "undo:": return isChinese ? "撤销" : "Undo"
        case "redo:": return isChinese ? "重做" : "Redo"
        case "cut:": return isChinese ? "剪切" : "Cut"
        case "copy:": return isChinese ? "拷贝" : "Copy"
        case "paste:": return isChinese ? "粘贴" : "Paste"
        case "pasteAsPlainText:": return isChinese ? "粘贴并匹配样式" : "Paste and Match Style"
        case "delete:": return isChinese ? "删除" : "Delete"
        case "selectAll:": return isChinese ? "全选" : "Select All"
        case "startDictation:": return isChinese ? "开始听写…" : "Start Dictation…"
        case "orderFrontCharacterPalette:": return isChinese ? "表情与符号" : "Emoji & Symbols"
        case "performMiniaturize:": return isChinese ? "最小化" : "Minimize"
        case "miniaturizeAll:": return isChinese ? "全部最小化" : "Minimize All"
        case "performZoom:": return isChinese ? "缩放" : "Zoom"
        case "arrangeInFront:": return isChinese ? "前置全部窗口" : "Bring All to Front"
        case "selectNextTab:": return isChinese ? "显示下一个标签页" : "Show Next Tab"
        case "selectPreviousTab:": return isChinese ? "显示上一个标签页" : "Show Previous Tab"
        case "moveTabToNewWindow:": return isChinese ? "将标签页移到新窗口" : "Move Tab to New Window"
        case "mergeAllWindows:": return isChinese ? "合并所有窗口" : "Merge All Windows"
        case "showHelp:": return isChinese ? "SilkPlayer 帮助" : "SilkPlayer Help"
        case "toggleFullScreen:":
            let isExit = currentTitle.contains("Exit") || currentTitle.contains("退出")
            return isExit ? (isChinese ? "退出全屏幕" : "Exit Full Screen") : (isChinese ? "进入全屏幕" : "Enter Full Screen")
        case "toggleToolbarShown:":
            let isHide = currentTitle.contains("Hide") || currentTitle.contains("隐藏")
            return isHide ? (isChinese ? "隐藏工具栏" : "Hide Toolbar") : (isChinese ? "显示工具栏" : "Show Toolbar")
        case "runToolbarCustomizationPalette:":
            return isChinese ? "自定工具栏…" : "Customize Toolbar…"
        case "toggleSidebar:":
            let isHide = currentTitle.contains("Hide") || currentTitle.contains("隐藏")
            return isHide ? (isChinese ? "隐藏边栏" : "Hide Sidebar") : (isChinese ? "显示边栏" : "Show Sidebar")
        case "toggleTabBar:":
            let isHide = currentTitle.contains("Hide") || currentTitle.contains("隐藏")
            return isHide ? (isChinese ? "隐藏标签页栏" : "Hide Tab Bar") : (isChinese ? "显示标签页栏" : "Show Tab Bar")
        default:
            return nil
        }
    }

    private static func localizedPrefixTitle(_ title: String, isChinese: Bool) -> String? {
        let prefixRules: [(en: String, zh: String)] = [
            ("Move Window to ", "将窗口移到"),
            ("Move to ", "移到")
        ]
        for rule in prefixRules {
            if title.hasPrefix(rule.en) {
                let suffix = String(title.dropFirst(rule.en.count)).trimmingCharacters(in: .whitespaces)
                return isChinese ? (rule.zh + (suffix.isEmpty ? "" : " \(suffix)")) : title
            }
            if title.hasPrefix(rule.zh) {
                let suffix = String(title.dropFirst(rule.zh.count)).trimmingCharacters(in: .whitespaces)
                return isChinese ? title : (rule.en + (suffix.isEmpty ? "" : suffix))
            }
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

    private static func containsTitle(in menu: NSMenu?, titles: [String]) -> Bool {
        guard let menu else { return false }
        let targetSet = Set(titles)
        return menu.items.contains { targetSet.contains($0.title) }
    }
}
