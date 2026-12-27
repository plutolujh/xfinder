import AppKit
import SwiftUI

enum AppAppearanceMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("跟随系统", "System")
        case .light: return L("浅色", "Light")
        case .dark: return L("深色", "Dark")
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum AppTheme: String, CaseIterable, Identifiable, Codable, Sendable {
    case system
    case bluerange
    case dracula
    case commander
    case sand
    case warmPaper
    case nord
    case tokyoNight

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return L("原生液态玻璃", "System Native")
        case .bluerange: return "Bluerange"
        case .dracula: return "Dracula"
        case .commander: return "Commander"
        case .sand: return "Sand"
        case .warmPaper: return L("暖纸护眼", "Warm Paper")
        case .nord: return "Polar Night"
        case .tokyoNight: return "Tokyo Night"
        }
    }

    var subtitle: String {
        switch self {
        case .system: return L("跟随 macOS 原生外观与强调色", "Native macOS Liquid Glass & system accent")
        case .bluerange: return L("深邃蓝灰搭配暖橙高亮，经典双栏配色", "Deep slate blue with warm tangerine accents")
        case .dracula: return L("经典吸血鬼暗色，高辨识度紫粉高亮", "Classic Dracula dark with vibrant purple & green")
        case .commander: return L("经典海军深蓝，复刻双栏文件管理器质感", "Classic deep royal navy commander palette")
        case .sand: return L("柔和暖沙浅底配森林绿，长时间浏览不刺眼", "Calm warm sand with soft forest green accents")
        case .warmPaper: return L("温暖米纸浅色，适合白天阅读与整理", "Warm ivory paper tint for comfortable reading")
        case .nord: return L("北欧极夜冷蓝，低饱和柔和护眼", "Cool Arctic Polar Night slate palette")
        case .tokyoNight: return L("深邃蓝紫暗色，夜间专注首选", "Deep indigo dark theme for night focus")
        }
    }

    var forcedAppearance: AppAppearanceMode? {
        switch self {
        case .system: return nil
        case .sand, .warmPaper: return .light
        case .bluerange, .dracula, .commander, .nord, .tokyoNight: return .dark
        }
    }

    func resolvedPaneNSColor(intensity: Double) -> NSColor? {
        let t = min(max(intensity, 0), 1)
        switch self {
        case .system:
            return nil
        case .bluerange:
            // ForkLift Bluerange: cool slate-navy (#21303E at default 0.65)
            let r = 0.18 - 0.075 * t
            let g = 0.24 - 0.080 * t
            let b = 0.30 - 0.085 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .dracula:
            // Official Dracula background (#282A36 at 0.65)
            let r = 0.21 - 0.080 * t
            let g = 0.22 - 0.082 * t
            let b = 0.27 - 0.088 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .commander:
            // Classic Commander royal navy (#122B5C at 0.65)
            let r = 0.11 - 0.055 * t
            let g = 0.22 - 0.080 * t
            let b = 0.43 - 0.105 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .sand:
            // ForkLift Sand: calm muted warm stone/sand (#ECE7DC at 0.65)
            let r = 0.968 - 0.068 * t
            let g = 0.955 - 0.078 * t
            let b = 0.922 - 0.095 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .warmPaper:
            // Light ivory (0.0) -> classic warm paper (0.65) -> rich sepia parchment (1.0)
            let r = 0.992 - 0.072 * t
            let g = 0.976 - 0.116 * t
            let b = 0.945 - 0.185 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .nord:
            let r = 0.24 - 0.09 * t
            let g = 0.27 - 0.10 * t
            let b = 0.33 - 0.11 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .tokyoNight:
            let r = 0.16 - 0.08 * t
            let g = 0.17 - 0.08 * t
            let b = 0.24 - 0.11 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        }
    }

    func resolvedBarNSColor(intensity: Double) -> NSColor? {
        let t = min(max(intensity, 0), 1)
        switch self {
        case .system:
            return nil
        case .bluerange:
            let r = 0.15 - 0.065 * t
            let g = 0.205 - 0.070 * t
            let b = 0.26 - 0.075 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .dracula:
            let r = 0.175 - 0.068 * t
            let g = 0.182 - 0.070 * t
            let b = 0.23 - 0.078 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .commander:
            let r = 0.085 - 0.045 * t
            let g = 0.18 - 0.068 * t
            let b = 0.365 - 0.095 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .sand:
            let r = 0.942 - 0.075 * t
            let g = 0.925 - 0.085 * t
            let b = 0.885 - 0.102 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .warmPaper:
            let r = 0.975 - 0.085 * t
            let g = 0.948 - 0.128 * t
            let b = 0.902 - 0.192 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .nord:
            let r = 0.21 - 0.08 * t
            let g = 0.24 - 0.09 * t
            let b = 0.30 - 0.10 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .tokyoNight:
            let r = 0.13 - 0.06 * t
            let g = 0.14 - 0.06 * t
            let b = 0.20 - 0.09 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        }
    }

    func resolvedSidebarNSColor(intensity: Double) -> NSColor? {
        // Sidebar slightly deeper than pane for clean visual hierarchy (just like ForkLift)
        resolvedBarNSColor(intensity: min(1.0, intensity + 0.08))
    }

    func resolvedAlternatingRowNSColor(intensity: Double) -> NSColor? {
        let t = min(max(intensity, 0), 1)
        switch self {
        case .system:
            return nil
        case .bluerange:
            let r = 0.205 - 0.075 * t
            let g = 0.268 - 0.080 * t
            let b = 0.332 - 0.085 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .dracula:
            let r = 0.238 - 0.080 * t
            let g = 0.250 - 0.082 * t
            let b = 0.308 - 0.088 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .commander:
            let r = 0.135 - 0.055 * t
            let g = 0.252 - 0.080 * t
            let b = 0.472 - 0.105 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .sand:
            let r = 0.946 - 0.068 * t
            let g = 0.930 - 0.078 * t
            let b = 0.892 - 0.095 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .warmPaper:
            let r = 0.968 - 0.072 * t
            let g = 0.944 - 0.116 * t
            let b = 0.902 - 0.185 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .nord:
            let r = 0.265 - 0.09 * t
            let g = 0.295 - 0.10 * t
            let b = 0.358 - 0.11 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        case .tokyoNight:
            let r = 0.185 - 0.08 * t
            let g = 0.195 - 0.08 * t
            let b = 0.268 - 0.11 * t
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
        }
    }

    var paneTint: Color? {
        resolvedPaneNSColor(intensity: 0.65).map(Color.init(nsColor:))
    }

    var accentOverride: Color? {
        switch self {
        case .system: return nil
        case .bluerange: return Color(red: 0.90, green: 0.49, blue: 0.13)
        case .dracula: return Color(red: 0.74, green: 0.58, blue: 0.98)
        case .commander: return Color(red: 0.22, green: 0.74, blue: 0.97)
        case .sand: return Color(red: 0.25, green: 0.49, blue: 0.34)
        case .warmPaper: return Color(red: 0.76, green: 0.44, blue: 0.18)
        case .nord: return Color(red: 0.53, green: 0.75, blue: 0.82)
        case .tokyoNight: return Color(red: 0.48, green: 0.64, blue: 0.97)
        }
    }

    var previewSwatches: [Color] {
        switch self {
        case .system: return [Color(nsColor: .windowBackgroundColor), .accentColor, Color(nsColor: .controlBackgroundColor)]
        case .bluerange: return [Color(red: 0.13, green: 0.19, blue: 0.24), Color(red: 0.90, green: 0.49, blue: 0.13), Color(red: 0.10, green: 0.15, blue: 0.20)]
        case .dracula: return [Color(red: 0.16, green: 0.16, blue: 0.21), Color(red: 0.31, green: 0.98, blue: 0.48), Color(red: 1.00, green: 0.47, blue: 0.78)]
        case .commander: return [Color(red: 0.07, green: 0.17, blue: 0.36), Color(red: 0.22, green: 0.74, blue: 0.97), Color(red: 0.10, green: 0.25, blue: 0.52)]
        case .sand: return [Color(red: 0.92, green: 0.90, blue: 0.86), Color(red: 0.25, green: 0.49, blue: 0.34), Color(red: 0.86, green: 0.83, blue: 0.78)]
        case .warmPaper: return [Color(red: 0.97, green: 0.95, blue: 0.91), Color(red: 0.76, green: 0.44, blue: 0.18), Color(red: 0.92, green: 0.89, blue: 0.82)]
        case .nord: return [Color(red: 0.18, green: 0.20, blue: 0.25), Color(red: 0.53, green: 0.75, blue: 0.82), Color(red: 0.26, green: 0.30, blue: 0.37)]
        case .tokyoNight: return [Color(red: 0.10, green: 0.11, blue: 0.15), Color(red: 0.48, green: 0.64, blue: 0.97), Color(red: 0.16, green: 0.18, blue: 0.26)]
        }
    }
}

enum StartupLocationMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case restoreLast
    case home
    case desktop
    case downloads
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .restoreLast: return L("恢复上次位置", "Restore Last Session")
        case .home: return L("家目录", "Home")
        case .desktop: return L("桌面", "Desktop")
        case .downloads: return L("下载", "Downloads")
        case .custom: return L("自定义目录…", "Custom Folder…")
        }
    }
}

enum PreferredEditorApp: String, CaseIterable, Identifiable, Codable, Sendable {
    case vscode
    case cursor
    case antigravity
    case zed
    case sublime
    case xcode
    case textEdit

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .vscode: return "VS Code"
        case .cursor: return "Cursor"
        case .antigravity: return "Antigravity"
        case .zed: return "Zed"
        case .sublime: return "Sublime Text"
        case .xcode: return "Xcode"
        case .textEdit: return "TextEdit"
        }
    }

    var bundleIdentifiers: [String] {
        switch self {
        case .vscode: return ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders"]
        case .cursor: return ["com.todesktop.230313mzl4w4u92"]
        case .antigravity: return ["com.google.antigravity", "com.google.Antigravity"]
        case .zed: return ["dev.zed.Zed"]
        case .sublime: return ["com.sublimetext.4", "com.sublimetext.3"]
        case .xcode: return ["com.apple.dt.Xcode"]
        case .textEdit: return ["com.apple.TextEdit"]
        }
    }

    var installedAppURL: URL? {
        for bundleID in bundleIdentifiers {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
                return url
            }
        }
        return nil
    }

    var isInstalled: Bool { installedAppURL != nil }
}

struct TerminalSnippet: Identifiable, Codable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var command: String
    var autoExecute: Bool = true

    static let defaults: [TerminalSnippet] = [
        TerminalSnippet(title: "Git Status", command: "git status", autoExecute: true),
        TerminalSnippet(title: "Git Log (10)", command: "git log --oneline -n 10", autoExecute: true),
        TerminalSnippet(title: "Folder Sizes", command: "du -sh * | sort -h", autoExecute: true),
        TerminalSnippet(title: "Listening Ports", command: "lsof -iTCP -sTCP:LISTEN -P -n", autoExecute: true),
        TerminalSnippet(title: "HTTP Server (:8000)", command: "python3 -m http.server 8000", autoExecute: false),
    ]
}

enum TerminalToolbarAction: String, CaseIterable, Identifiable, Codable, Sendable {
    case split
    case insertPaths
    case snippets
    case search
    case clear
    case kill
    case syncToPane
    case revealInPane
    case autoFollow
    case externalTerminal

    var id: String { rawValue }

    var menuTitle: String {
        switch self {
        case .split: return L("并排拆分终端", "Split Terminal Side by Side")
        case .insertPaths: return L("插入上方选中文件路径 (⇧⌘I)", "Insert Selected Paths (⇧⌘I)")
        case .snippets: return L("快捷命令片段", "Command Snippets")
        case .search: return L("在终端中查找 (⌘F)", "Find in Terminal (⌘F)")
        case .clear: return L("清空终端屏幕 (⌘K)", "Clear Terminal (⌘K)")
        case .kill: return L("关闭当前终端会话", "Kill Active Session")
        case .syncToPane: return L("同步目录：cd 到当前栏", "Sync: cd to Active Pane")
        case .revealInPane: return L("反向同步：在上方栏打开", "Reverse Sync: Open in Pane")
        case .autoFollow: return L("双向自动跟随目录", "Bidirectional Auto-Follow")
        case .externalTerminal: return L("在外部终端中打开", "Open in External Terminal")
        }
    }

    static let defaultPinned: [TerminalToolbarAction] = [
        .split, .snippets, .search, .syncToPane, .autoFollow
    ]
}

struct XFinderSettingsBackup: Codable, Sendable {
    var version: Int = 1
    var exportedAt: Date = Date()
    var appearanceMode: AppAppearanceMode
    var theme: AppTheme
    var themeIntensity: Double?
    var alternatingRows: Bool
    var startupLocation: StartupLocationMode
    var customStartupPath: String
    var playTrashSound: Bool
    var autoCheckUpdates: Bool
    var defaultView: String
    var defaultCompactRows: Bool
    var defaultShowHidden: Bool
    var defaultCalculateFolderSizes: Bool
    var preferredTerminal: String
    var preferredEditor: PreferredEditorApp
    var defaultBottomDrawerModule: BottomDrawerModule?
    var terminalFontSize: Double?
    var terminalCopyOnSelect: Bool?
    var terminalCopyOnSelectToast: Bool?
    var terminalSnippets: [TerminalSnippet]?
    var pinnedTerminalActions: [TerminalToolbarAction]?
    var clipboardMaxItems: Int?
    var clipboardIgnoredApps: [String]?
    var rightPanelTabOrder: [RightPanelModule]?
    var inspectorWordWrap: Bool
    var zipIgnoreMacMetadata: Bool
    var language: String
    var sidebarPreferences: SidebarPreferences?
}

@MainActor
final class AppPreferences: ObservableObject {
    static let shared = AppPreferences()

    private let defaults: UserDefaults

    @Published var appearanceMode: AppAppearanceMode {
        didSet {
            defaults.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
            applyAppearance()
        }
    }
    @Published var theme: AppTheme {
        didSet {
            defaults.set(theme.rawValue, forKey: Keys.theme)
            applyAppearance()
        }
    }
    @Published var themeIntensity: Double {
        didSet {
            let clamped = min(max(themeIntensity, 0), 1)
            if clamped != themeIntensity {
                themeIntensity = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.themeIntensity)
            applyWindowTheme()
        }
    }
    @Published var alternatingRows: Bool {
        didSet { defaults.set(alternatingRows, forKey: Keys.alternatingRows) }
    }
    @Published var startupLocation: StartupLocationMode {
        didSet { defaults.set(startupLocation.rawValue, forKey: Keys.startupLocation) }
    }
    @Published var customStartupPath: String {
        didSet { defaults.set(customStartupPath, forKey: Keys.customStartupPath) }
    }
    @Published var playTrashSound: Bool {
        didSet { defaults.set(playTrashSound, forKey: Keys.playTrashSound) }
    }
    @Published var autoCheckUpdates: Bool {
        didSet { defaults.set(autoCheckUpdates, forKey: Keys.autoCheckUpdates) }
    }
    @Published var defaultView: String {
        didSet { defaults.set(defaultView, forKey: "xfinder.defaultView") }
    }
    @Published var defaultCompactRows: Bool {
        didSet { defaults.set(defaultCompactRows, forKey: "xfinder.defaultCompactRows") }
    }
    @Published var defaultShowHidden: Bool {
        didSet { defaults.set(defaultShowHidden, forKey: Keys.defaultShowHidden) }
    }
    @Published var defaultCalculateFolderSizes: Bool {
        didSet { defaults.set(defaultCalculateFolderSizes, forKey: "xfinder.defaultCalculateFolderSizes") }
    }
    @Published var preferredEditor: PreferredEditorApp {
        didSet { defaults.set(preferredEditor.rawValue, forKey: Keys.preferredEditor) }
    }
    @Published var defaultBottomDrawerModule: BottomDrawerModule {
        didSet { defaults.set(defaultBottomDrawerModule.rawValue, forKey: Keys.defaultBottomDrawerModule) }
    }
    @Published var terminalFontSize: Double {
        didSet {
            let clamped = min(max(terminalFontSize, 9.0), 26.0)
            if clamped != terminalFontSize {
                terminalFontSize = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.terminalFontSize)
        }
    }
    @Published var terminalCopyOnSelect: Bool {
        didSet { defaults.set(terminalCopyOnSelect, forKey: Keys.terminalCopyOnSelect) }
    }
    @Published var terminalCopyOnSelectToast: Bool {
        didSet { defaults.set(terminalCopyOnSelectToast, forKey: Keys.terminalCopyOnSelectToast) }
    }
    @Published var terminalSnippets: [TerminalSnippet] {
        didSet {
            if let encoded = try? JSONEncoder().encode(terminalSnippets) {
                defaults.set(encoded, forKey: Keys.terminalSnippets)
            }
        }
    }
    @Published var pinnedTerminalActions: Set<TerminalToolbarAction> {
        didSet {
            let ordered = TerminalToolbarAction.allCases.filter { pinnedTerminalActions.contains($0) }
            if let encoded = try? JSONEncoder().encode(ordered) {
                defaults.set(encoded, forKey: Keys.pinnedTerminalActions)
            }
        }
    }
    @Published var clipboardMaxItems: Int {
        didSet {
            let clamped = min(max(clipboardMaxItems, 20), 500)
            if clamped != clipboardMaxItems {
                clipboardMaxItems = clamped
                return
            }
            defaults.set(clamped, forKey: Keys.clipboardMaxItems)
        }
    }
    @Published var clipboardIgnoredApps: [String] {
        didSet {
            if let encoded = try? JSONEncoder().encode(clipboardIgnoredApps) {
                defaults.set(encoded, forKey: Keys.clipboardIgnoredApps)
            }
        }
    }
    @Published var rightPanelTabOrder: [RightPanelModule] {
        didSet {
            let normalized = Self.normalizedRightPanelTabOrder(rightPanelTabOrder)
            if normalized != rightPanelTabOrder {
                rightPanelTabOrder = normalized
                return
            }
            if let encoded = try? JSONEncoder().encode(normalized) {
                defaults.set(encoded, forKey: Keys.rightPanelTabOrder)
            }
        }
    }
    @Published var inspectorWordWrap: Bool {
        didSet { defaults.set(inspectorWordWrap, forKey: Keys.inspectorWordWrap) }
    }
    @Published var zipIgnoreMacMetadata: Bool {
        didSet { defaults.set(zipIgnoreMacMetadata, forKey: Keys.zipIgnoreMacMetadata) }
    }

    var resolvedPaneNSColor: NSColor? {
        theme.resolvedPaneNSColor(intensity: themeIntensity)
    }

    var resolvedAlternatingRowNSColor: NSColor? {
        theme.resolvedAlternatingRowNSColor(intensity: themeIntensity)
    }

    var resolvedPaneColor: Color? {
        resolvedPaneNSColor.map(Color.init(nsColor:))
    }

    var resolvedBarColor: Color? {
        theme.resolvedBarNSColor(intensity: themeIntensity).map(Color.init(nsColor:))
    }

    var resolvedSidebarColor: Color? {
        theme.resolvedSidebarNSColor(intensity: themeIntensity).map(Color.init(nsColor:))
    }

    private enum Keys {
        static let appearanceMode = "xfinder.appearanceMode"
        static let theme = "xfinder.theme"
        static let themeIntensity = "xfinder.themeIntensity"
        static let alternatingRows = "xfinder.alternatingRows"
        static let startupLocation = "xfinder.startupLocation"
        static let customStartupPath = "xfinder.customStartupPath"
        static let playTrashSound = "xfinder.playTrashSound"
        static let autoCheckUpdates = "xfinder.autoCheckUpdates"
        static let defaultShowHidden = "xfinder.defaultShowHidden"
        static let preferredEditor = "xfinder.preferredEditor"
        static let defaultBottomDrawerModule = "xfinder.defaultBottomDrawerModule"
        static let terminalFontSize = "xfinder.terminalFontSize"
        static let terminalCopyOnSelect = "xfinder.terminalCopyOnSelect"
        static let terminalCopyOnSelectToast = "xfinder.terminalCopyOnSelectToast"
        static let terminalSnippets = "xfinder.terminalSnippets"
        static let pinnedTerminalActions = "xfinder.pinnedTerminalActions"
        static let clipboardMaxItems = "xfinder.clipboardMaxItems"
        static let clipboardIgnoredApps = "xfinder.clipboardIgnoredApps"
        static let rightPanelTabOrder = "xfinder.rightPanelTabOrder"
        static let inspectorWordWrap = "xfinder.inspectorWordWrap"
        static let zipIgnoreMacMetadata = "xfinder.zipIgnoreMacMetadata"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.appearanceMode = defaults.string(forKey: Keys.appearanceMode).flatMap(AppAppearanceMode.init(rawValue:)) ?? .system
        self.theme = defaults.string(forKey: Keys.theme).flatMap(AppTheme.init(rawValue:)) ?? .system
        self.themeIntensity = defaults.object(forKey: Keys.themeIntensity) as? Double ?? 0.65
        self.alternatingRows = defaults.object(forKey: Keys.alternatingRows) as? Bool ?? true
        self.startupLocation = defaults.string(forKey: Keys.startupLocation).flatMap(StartupLocationMode.init(rawValue:)) ?? .restoreLast
        self.customStartupPath = defaults.string(forKey: Keys.customStartupPath) ?? FileService.home.path
        self.playTrashSound = defaults.object(forKey: Keys.playTrashSound) as? Bool ?? true
        self.autoCheckUpdates = defaults.object(forKey: Keys.autoCheckUpdates) as? Bool ?? true
        self.defaultView = defaults.string(forKey: "xfinder.defaultView") ?? "list"
        self.defaultCompactRows = defaults.bool(forKey: "xfinder.defaultCompactRows")
        self.defaultShowHidden = defaults.bool(forKey: Keys.defaultShowHidden)
        self.defaultCalculateFolderSizes = defaults.bool(forKey: "xfinder.defaultCalculateFolderSizes")
        self.preferredEditor = defaults.string(forKey: Keys.preferredEditor).flatMap(PreferredEditorApp.init(rawValue:))
            ?? PreferredEditorApp.allCases.first(where: \.isInstalled)
            ?? .textEdit
        self.defaultBottomDrawerModule = defaults.string(forKey: Keys.defaultBottomDrawerModule).flatMap(BottomDrawerModule.init(rawValue:)) ?? .terminal
        let savedFontSize = defaults.object(forKey: Keys.terminalFontSize) as? Double ?? 12.5
        self.terminalFontSize = min(max(savedFontSize, 9.0), 26.0)
        self.terminalCopyOnSelect = defaults.object(forKey: Keys.terminalCopyOnSelect) as? Bool ?? true
        self.terminalCopyOnSelectToast = defaults.object(forKey: Keys.terminalCopyOnSelectToast) as? Bool ?? true
        if let data = defaults.data(forKey: Keys.terminalSnippets),
           let decoded = try? JSONDecoder().decode([TerminalSnippet].self, from: data) {
            self.terminalSnippets = decoded
        } else {
            self.terminalSnippets = TerminalSnippet.defaults
        }
        if let data = defaults.data(forKey: Keys.pinnedTerminalActions),
           let decoded = try? JSONDecoder().decode([TerminalToolbarAction].self, from: data) {
            self.pinnedTerminalActions = Set(decoded)
        } else {
            self.pinnedTerminalActions = Set(TerminalToolbarAction.defaultPinned)
        }
        let savedClipMax = defaults.object(forKey: Keys.clipboardMaxItems) as? Int ?? 100
        self.clipboardMaxItems = min(max(savedClipMax, 20), 500)
        if let data = defaults.data(forKey: Keys.clipboardIgnoredApps),
           let decoded = try? JSONDecoder().decode([String].self, from: data) {
            self.clipboardIgnoredApps = decoded
        } else {
            self.clipboardIgnoredApps = Self.defaultClipboardIgnoredApps
        }
        if let data = defaults.data(forKey: Keys.rightPanelTabOrder),
           let decoded = try? JSONDecoder().decode([RightPanelModule].self, from: data) {
            self.rightPanelTabOrder = Self.normalizedRightPanelTabOrder(decoded)
        } else {
            self.rightPanelTabOrder = RightPanelModule.allCases
        }
        self.inspectorWordWrap = defaults.object(forKey: Keys.inspectorWordWrap) as? Bool ?? true
        self.zipIgnoreMacMetadata = defaults.object(forKey: Keys.zipIgnoreMacMetadata) as? Bool ?? true
    }

    static let defaultClipboardIgnoredApps: [String] = [
        "Keychain Access",
        "1Password",
        "Bitwarden",
        "KeePassXC"
    ]

    static func normalizedRightPanelTabOrder(_ order: [RightPanelModule]) -> [RightPanelModule] {
        var result: [RightPanelModule] = []
        for item in order where !result.contains(item) {
            result.append(item)
        }
        for item in RightPanelModule.allCases where !result.contains(item) {
            result.append(item)
        }
        return result
    }

    func moveRightPanelTab(from source: RightPanelModule, to target: RightPanelModule) {
        guard source != target,
              let fromIndex = rightPanelTabOrder.firstIndex(of: source),
              let toIndex = rightPanelTabOrder.firstIndex(of: target) else { return }
        var updated = rightPanelTabOrder
        let moved = updated.remove(at: fromIndex)
        updated.insert(moved, at: toIndex)
        rightPanelTabOrder = updated
    }

    func zoomInTerminalFont() {
        terminalFontSize = min(26.0, (terminalFontSize * 2).rounded() / 2 + 1.0)
    }

    func zoomOutTerminalFont() {
        terminalFontSize = max(9.0, (terminalFontSize * 2).rounded() / 2 - 1.0)
    }

    func resetTerminalFontSize() {
        terminalFontSize = 12.5
    }

    func applyAppearance() {
        let effective = theme.forcedAppearance ?? appearanceMode
        NSApp?.appearance = effective.nsAppearance
        applyWindowTheme()
    }

    func applyWindowTheme() {
        for window in XFinderAppDelegate.activeWorkspaceWindows {
            applyWindowTheme(to: window)
        }
    }

    func applyWindowTheme(to window: NSWindow) {
        if let barColor = theme.resolvedBarNSColor(intensity: themeIntensity) {
            window.titlebarAppearsTransparent = true
            window.backgroundColor = barColor
        } else {
            window.titlebarAppearsTransparent = false
            window.backgroundColor = .windowBackgroundColor
        }
    }

    func resolvedStartupURL() -> URL {
        switch startupLocation {
        case .restoreLast, .home:
            return FileService.home
        case .desktop:
            return FileService.home.appendingPathComponent("Desktop")
        case .downloads:
            return FileService.home.appendingPathComponent("Downloads")
        case .custom:
            let url = URL(fileURLWithPath: (customStartupPath as NSString).expandingTildeInPath)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                return url
            }
            return FileService.home
        }
    }

    func exportJSON() throws -> Data {
        var sidebar: SidebarPreferences?
        if let data = defaults.data(forKey: "xfinder.sidebar.preferences") {
            sidebar = try? JSONDecoder().decode(SidebarPreferences.self, from: data)
        }
        let backup = XFinderSettingsBackup(
            appearanceMode: appearanceMode,
            theme: theme,
            themeIntensity: themeIntensity,
            alternatingRows: alternatingRows,
            startupLocation: startupLocation,
            customStartupPath: customStartupPath,
            playTrashSound: playTrashSound,
            autoCheckUpdates: autoCheckUpdates,
            defaultView: defaultView,
            defaultCompactRows: defaultCompactRows,
            defaultShowHidden: defaultShowHidden,
            defaultCalculateFolderSizes: defaultCalculateFolderSizes,
            preferredTerminal: PreferredTerminalApp.current.rawValue,
            preferredEditor: preferredEditor,
            defaultBottomDrawerModule: defaultBottomDrawerModule,
            terminalFontSize: terminalFontSize,
            terminalCopyOnSelect: terminalCopyOnSelect,
            terminalCopyOnSelectToast: terminalCopyOnSelectToast,
            terminalSnippets: terminalSnippets,
            pinnedTerminalActions: TerminalToolbarAction.allCases.filter { pinnedTerminalActions.contains($0) },
            clipboardMaxItems: clipboardMaxItems,
            clipboardIgnoredApps: clipboardIgnoredApps,
            rightPanelTabOrder: rightPanelTabOrder,
            inspectorWordWrap: inspectorWordWrap,
            zipIgnoreMacMetadata: zipIgnoreMacMetadata,
            language: AppLocalization.shared.language.rawValue,
            sidebarPreferences: sidebar
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(backup)
    }

    func importJSON(_ data: Data) throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let backup = try decoder.decode(XFinderSettingsBackup.self, from: data)
        appearanceMode = backup.appearanceMode
        theme = backup.theme
        themeIntensity = backup.themeIntensity ?? 0.65
        alternatingRows = backup.alternatingRows
        startupLocation = backup.startupLocation
        customStartupPath = backup.customStartupPath
        playTrashSound = backup.playTrashSound
        autoCheckUpdates = backup.autoCheckUpdates
        defaultView = backup.defaultView
        defaultCompactRows = backup.defaultCompactRows
        defaultShowHidden = backup.defaultShowHidden
        defaultCalculateFolderSizes = backup.defaultCalculateFolderSizes
        if let term = PreferredTerminalApp(rawValue: backup.preferredTerminal) {
            PreferredTerminalApp.current = term
        }
        preferredEditor = backup.preferredEditor
        defaultBottomDrawerModule = backup.defaultBottomDrawerModule ?? .terminal
        if let fontSize = backup.terminalFontSize {
            terminalFontSize = min(max(fontSize, 9.0), 26.0)
        }
        if let copyOnSelect = backup.terminalCopyOnSelect {
            terminalCopyOnSelect = copyOnSelect
        }
        if let copyToast = backup.terminalCopyOnSelectToast {
            terminalCopyOnSelectToast = copyToast
        }
        if let snippets = backup.terminalSnippets {
            terminalSnippets = snippets
        }
        if let pinned = backup.pinnedTerminalActions {
            pinnedTerminalActions = Set(pinned)
        }
        if let clipMax = backup.clipboardMaxItems {
            clipboardMaxItems = min(max(clipMax, 20), 500)
        }
        if let ignored = backup.clipboardIgnoredApps {
            clipboardIgnoredApps = ignored
        }
        if let tabOrder = backup.rightPanelTabOrder {
            rightPanelTabOrder = Self.normalizedRightPanelTabOrder(tabOrder)
        }
        inspectorWordWrap = backup.inspectorWordWrap
        zipIgnoreMacMetadata = backup.zipIgnoreMacMetadata
        if let lang = AppLanguage(rawValue: backup.language) {
            AppLocalization.shared.language = lang
        }
        if let sidebar = backup.sidebarPreferences,
           let encoded = try? JSONEncoder().encode(sidebar) {
            defaults.set(encoded, forKey: "xfinder.sidebar.preferences")
        }
        applyAppearance()
    }

    func resetAll() {
        appearanceMode = .system
        theme = .system
        themeIntensity = 0.65
        alternatingRows = true
        startupLocation = .restoreLast
        customStartupPath = FileService.home.path
        playTrashSound = true
        autoCheckUpdates = true
        defaultView = "list"
        defaultCompactRows = false
        defaultShowHidden = false
        defaultCalculateFolderSizes = false
        preferredEditor = PreferredEditorApp.allCases.first(where: \.isInstalled) ?? .textEdit
        defaultBottomDrawerModule = .terminal
        terminalFontSize = 12.5
        terminalCopyOnSelect = true
        terminalCopyOnSelectToast = true
        terminalSnippets = TerminalSnippet.defaults
        pinnedTerminalActions = Set(TerminalToolbarAction.defaultPinned)
        clipboardMaxItems = 100
        clipboardIgnoredApps = Self.defaultClipboardIgnoredApps
        rightPanelTabOrder = RightPanelModule.allCases
        inspectorWordWrap = true
        zipIgnoreMacMetadata = true
        PreferredTerminalApp.current = .terminal
        AppLocalization.shared.language = .system
        applyAppearance()
    }
}
