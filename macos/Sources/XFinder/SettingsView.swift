import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum SettingsSection: String, CaseIterable, Identifiable {
    case general
    case appearance
    case view
    case tools
    case shortcuts
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return L("通用", "General")
        case .appearance: return L("外观与主题", "Appearance")
        case .view: return L("视图", "View")
        case .tools: return L("工具与集成", "Tools")
        case .shortcuts: return L("快捷键", "Shortcuts")
        case .system: return L("系统与备份", "System")
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape.fill"
        case .appearance: return "paintpalette.fill"
        case .view: return "rectangle.grid.2x2.fill"
        case .tools: return "wrench.and.screwdriver.fill"
        case .shortcuts: return "keyboard.fill"
        case .system: return "externaldrive.badge.checkmark"
        }
    }

    var badgeColor: Color {
        switch self {
        case .general: return .gray
        case .appearance: return .purple
        case .view: return .blue
        case .tools: return .orange
        case .shortcuts: return .teal
        case .system: return .green
        }
    }

    var searchKeywords: [String] {
        switch self {
        case .general:
            return ["general", "startup", "home", "desktop", "downloads", "language", "english", "chinese", "sound", "trash", "update", "version", "通用", "启动", "语言", "音效", "废纸篓", "更新", "版本"]
        case .appearance:
            return ["appearance", "theme", "dark", "light", "system", "bluerange", "dracula", "commander", "sand", "polar", "nord", "warm", "paper", "tokyo", "color", "alternating", "rows", "外观", "主题", "深色", "浅色", "交替行"]
        case .view:
            return ["view", "icon", "list", "column", "gallery", "compact", "hidden", "dotfiles", "folder", "size", "视图", "图标", "列表", "分栏", "画廊", "紧凑", "隐藏文件", "文件夹大小"]
        case .tools:
            return ["tools", "terminal", "iterm", "warp", "ghostty", "editor", "vscode", "cursor", "antigravity", "zed", "sublime", "xcode", "word", "wrap", "zip", "ds_store", "工具", "终端", "编辑器", "自动换行", "压缩"]
        case .shortcuts:
            return ["shortcuts", "keyboard", "hotkey", "keybinding", "快捷键", "键盘"]
        case .system:
            return ["system", "disk", "access", "permission", "fda", "tags", "export", "import", "json", "backup", "reset", "defaults", "系统", "磁盘访问", "权限", "标签", "导出", "导入", "备份", "重置"]
        }
    }
}

@MainActor
struct SettingsView: View {
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var localization = AppLocalization.shared
    @ObservedObject private var updater = UpdateManager.shared
    @AppStorage(PreferredTerminalApp.defaultsKey) private var preferredTerminal = PreferredTerminalApp.terminal.rawValue

    @State private var selectedSection: SettingsSection = .general
    @State private var searchQuery = ""
    @State private var hasFullDiskAccess = FileService.hasFullDiskAccessForFinderTags()
    @State private var backupMessage: String?
    @State private var backupIsError = false
    @State private var showResetConfirm = false
    @State private var newIgnoredAppName = ""
    @State private var clipboardCacheSizeText = ""

    private var matchingSections: [SettingsSection] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return SettingsSection.allCases }
        return SettingsSection.allCases.filter { section in
            section.title.lowercased().contains(q)
                || section.searchKeywords.contains(where: { $0.contains(q) })
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            detailContent
        }
        .frame(width: 780, height: 540)
        .id(localization.language)
        .onChange(of: searchQuery) { _ in
            if !matchingSections.contains(selectedSection), let first = matchingSections.first {
                selectedSection = first
            }
        }
        .onAppear {
            hasFullDiskAccess = FileService.hasFullDiskAccessForFinderTags()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                TextField(L("搜索设置…", "Search settings…"), text: $searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                if !searchQuery.isEmpty {
                    Button {
                        searchQuery = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .strokeBorder(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.75)
            )
            .padding(.horizontal, 12)
            .padding(.top, 14)

            ScrollView {
                VStack(spacing: 3) {
                    if matchingSections.isEmpty {
                        Text(L("未找到匹配项", "No matching settings"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 24)
                    } else {
                        ForEach(matchingSections) { section in
                            sidebarRow(section)
                        }
                    }
                }
                .padding(.horizontal, 10)
            }

            Spacer(minLength: 0)

            HStack(spacing: 6) {
                Text("xfinder")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("v\(updater.currentVersion) (\(updater.currentBuild))")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 12)
        }
        .frame(width: 210)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.65))
    }

    private func sidebarRow(_ section: SettingsSection) -> some View {
        let isSelected = selectedSection == section
        return Button {
            selectedSection = section
        } label: {
            HStack(spacing: 9) {
                Image(systemName: section.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 22, height: 22)
                    .background(section.badgeColor.gradient, in: RoundedRectangle(cornerRadius: 6, style: .continuous))

                Text(section.title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .foregroundStyle(isSelected ? .primary : .secondary)

                Spacer()

                if section == .general, case .available = updater.state {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 7, height: 7)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detailContent: some View {
        if selectedSection == .shortcuts {
            VStack(alignment: .leading, spacing: 0) {
                sectionHeader(
                    title: L("快捷键", "Keyboard Shortcuts"),
                    subtitle: L("快速检索 xfinder 内置的所有键盘快捷键", "Search all built-in keyboard shortcuts in xfinder")
                )
                .padding(.horizontal, 22)
                .padding(.top, 18)
                .padding(.bottom, 10)
                Divider()
                ShortcutsSheet(embedded: true)
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch selectedSection {
                    case .general:
                        generalSection
                    case .appearance:
                        appearanceSection
                    case .view:
                        viewSection
                    case .tools:
                        toolsSection
                    case .shortcuts:
                        EmptyView()
                    case .system:
                        systemSection
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - General

    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                title: L("通用", "General"),
                subtitle: L("启动行为、界面语言、提示音与软件更新", "Startup behavior, language, sound effects, and software updates")
            )

            settingsCard {
                settingsRow(
                    title: L("启动与新标签页位置", "Startup & New Tab Location"),
                    subtitle: L("新建窗口或标签页时默认打开的目录", "Default folder when opening a new window or tab")
                ) {
                    Picker("", selection: $prefs.startupLocation) {
                        ForEach(StartupLocationMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }

                if prefs.startupLocation == .custom {
                    Divider().padding(.vertical, 2)
                    HStack(spacing: 8) {
                        Text(prefs.customStartupPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(L("选择目录…", "Choose…")) {
                            chooseCustomStartupFolder()
                        }
                        .controlSize(.small)
                    }
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("界面语言", "Interface Language"),
                    subtitle: L("可跟随系统语言或手动指定中英文", "Follow macOS language or choose Chinese / English")
                ) {
                    Picker("", selection: $localization.language) {
                        ForEach(AppLanguage.allCases) { lang in
                            Text(lang.menuTitle).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 180)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("移到废纸篓提示音", "Trash Sound Effects"),
                    subtitle: L("删除或清空废纸篓时播放系统原生音效", "Play native Finder sound when moving items to Trash")
                ) {
                    Toggle("", isOn: $prefs.playTrashSound)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }

            updateCard
        }
    }

    private var updateCard: some View {
        settingsCard {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "arrow.down.app.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.accentColor)

                VStack(alignment: .leading, spacing: 2) {
                    Text(L("软件更新", "Software Update"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(L("当前版本：v\(updater.currentVersion) (Build \(updater.currentBuild))", "Current version: v\(updater.currentVersion) (Build \(updater.currentBuild))"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button(L("检查更新", "Check Now")) {
                    Task { await updater.checkForUpdates(silent: false) }
                }
                .disabled(updater.isBusy)
            }

            Divider().padding(.vertical, 2)

            settingsRow(
                title: L("启动时自动检查更新", "Automatically Check on Launch"),
                subtitle: L("在后台静默检查 GitHub 最新正式版本", "Silently check GitHub Releases for new versions at startup")
            ) {
                Toggle("", isOn: $prefs.autoCheckUpdates)
                    .labelsHidden()
                    .toggleStyle(.switch)
            }

            updateStatusBanner
        }
    }

    @ViewBuilder
    private var updateStatusBanner: some View {
        switch updater.state {
        case .idle:
            EmptyView()
        case .checking:
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("正在检查最新版本…", "Checking for updates…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .upToDate(let current, let latest):
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text(L("已是最新版本（当前 v\(current)，最新 \(latest)）", "You're up to date (v\(current), latest \(latest))."))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .available(let release, _):
            Divider().padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label(L("发现新版本 \(release.tagName)", "New version available: \(release.tagName)"), systemImage: "sparkles")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                    Spacer()
                    Button(L("查看 Release", "Release Notes")) {
                        NSWorkspace.shared.open(release.htmlURL)
                    }
                    .controlSize(.small)

                    Button(L("一键更新并重启", "Update & Restart")) {
                        Task { await updater.downloadAndInstall(release) }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                if let notes = release.body?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                    ScrollView {
                        Text(notes)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 96)
                    .padding(8)
                    .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 6))
                }
            }
        case .downloading(let progress, let release):
            Divider().padding(.vertical, 2)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L("正在下载 \(release.tagName)…", "Downloading \(release.tagName)…"))
                        .font(.system(size: 12, weight: .medium))
                    Spacer()
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
                ProgressView(value: progress)
                    .progressViewStyle(.linear)
            }
        case .verifying(let release):
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("正在解压并校验 \(release.tagName) 代码签名…", "Extracting and verifying \(release.tagName) signature…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .installing(let release):
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(L("正在安装 \(release.tagName) 并重启 xfinder…", "Installing \(release.tagName) and relaunching xfinder…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .fallbackRevealed(_, let message):
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                Image(systemName: "folder.badge.checkmark")
                    .foregroundStyle(.blue)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Divider().padding(.vertical, 2)
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(message)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Appearance & Themes

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                title: L("外观与主题", "Appearance & Themes"),
                subtitle: L("参考 ForkLift 风格，切换浅色/深色外观与精选视觉主题", "Customize light/dark mode and ForkLift-inspired color themes")
            )

            settingsCard {
                settingsRow(
                    title: L("外观模式", "Appearance Mode"),
                    subtitle: prefs.theme.forcedAppearance != nil
                        ? L("当前主题自带推荐明暗模式，切换为「原生液态玻璃」可自由选择", "Current theme sets its own brightness; choose System Native to override")
                        : L("控制窗口整体浅色或深色外观", "Controls overall light or dark window appearance")
                ) {
                    Picker("", selection: $prefs.appearanceMode) {
                        ForEach(AppAppearanceMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                    .disabled(prefs.theme.forcedAppearance != nil)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("列表交替行背景", "Alternating Row Backgrounds"),
                    subtitle: L("在列表视图中显示斑马纹隔行底色，提升长列表可读性", "Show subtle zebra striping in List View for easier scanning")
                ) {
                    Toggle("", isOn: $prefs.alternatingRows)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(L("主题配色", "Color Themes"))
                    .font(.system(size: 13, weight: .semibold))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(AppTheme.allCases) { theme in
                        themeCard(theme)
                    }
                }
            }

            if prefs.theme != .system {
                settingsCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L("主题颜色深浅", "Theme Color Depth"))
                                    .font(.system(size: 13, weight: .medium))
                                Text(L("拖动滑块实时调节主窗口与列表底色的浓郁程度", "Adjust the warmth and depth of the main window background live"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(Int(round(prefs.themeIntensity * 100)))%")
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 42, alignment: .trailing)
                        }

                        HStack(spacing: 10) {
                            Text(L("浅", "Light"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            Slider(value: $prefs.themeIntensity, in: 0...1)
                            Text(L("深", "Rich"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func themeCard(_ theme: AppTheme) -> some View {
        let isSelected = prefs.theme == theme
        let swatches = theme.previewSwatches
        return Button {
            prefs.theme = theme
        } label: {
            VStack(alignment: .leading, spacing: 8) {
                // Mini preview bar
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(swatches.count > 2 ? swatches[2] : .secondary)
                        .frame(width: 44)
                        .padding(4)
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill((swatches.count > 1 ? swatches[1] : Color.accentColor).opacity(0.85))
                            .frame(width: 68, height: 6)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.18))
                            .frame(width: 104, height: 5)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.12))
                            .frame(width: 82, height: 5)
                    }
                    .padding(.vertical, 8)
                    Spacer()
                }
                .frame(height: 46)
                .background(
                    (isSelected ? theme.resolvedPaneNSColor(intensity: prefs.themeIntensity).map(Color.init(nsColor:)) : nil)
                        ?? swatches.first
                        ?? Color(nsColor: .windowBackgroundColor)
                )
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                )

                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(theme.title)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(theme.subtitle)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 15))
                            .foregroundStyle(Color.accentColor)
                    }
                }
            }
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.55), lineWidth: isSelected ? 1.8 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - View

    private var viewSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                title: L("视图默认值", "View Defaults"),
                subtitle: L("新建目录栏与标签页的默认浏览样式", "Default browsing layout for new panes and tabs")
            )

            settingsCard {
                settingsRow(
                    title: L("默认视图模式", "Default View Mode"),
                    subtitle: L("新打开目录栏时使用的视图", "View style used for newly created panes")
                ) {
                    Picker("", selection: $prefs.defaultView) {
                        Text(L("图标", "Icons")).tag("icon")
                        Text(L("列表", "List")).tag("list")
                        Text(L("分栏", "Columns")).tag("column")
                        Text(L("画廊", "Gallery")).tag("gallery")
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("紧凑行高", "Compact Rows"),
                    subtitle: L("减小列表行距，一屏展示更多文件", "Tighter row spacing to display more files at once")
                ) {
                    Toggle("", isOn: $prefs.defaultCompactRows)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("默认显示隐藏文件", "Show Hidden Files by Default"),
                    subtitle: L("新目录栏默认显示以 . 开头的隐藏文件（也可按 ⇧⌘. 随时切换）", "Show dotfiles in new panes by default (toggle anytime with ⇧⌘.)")
                ) {
                    Toggle("", isOn: $prefs.defaultShowHidden)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("默认计算文件夹大小", "Calculate Folder Sizes by Default"),
                    subtitle: L("在列表视图中异步统计文件夹总占用空间", "Asynchronously compute folder sizes in List View")
                ) {
                    Toggle("", isOn: $prefs.defaultCalculateFolderSizes)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }
        }
    }

    // MARK: - Tools

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                title: L("工具与集成", "Tools & Integrations"),
                subtitle: L("配置外部终端、代码编辑器、预览与压缩行为", "Configure external terminal, code editor, preview, and archive options")
            )

            settingsCard {
                settingsRow(
                    title: L("默认外部终端", "External Terminal"),
                    subtitle: L("用于「在终端中打开」(⌃⌘T)", "Used by 'Open in Terminal' (⌃⌘T)")
                ) {
                    Picker("", selection: $preferredTerminal) {
                        ForEach(PreferredTerminalApp.allCases) { app in
                            HStack {
                                Text(app.displayName + (app.isInstalled ? "" : L("（未安装）", " (Not Installed)")))
                            }
                            .tag(app.rawValue)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("底部抽屉默认模块", "Default Bottom Drawer Module"),
                    subtitle: L("点击工具栏底部抽屉图标或按 ⌃` 时默认打开的面板", "Default panel opened by the Bottom Drawer button or ⌃`")
                ) {
                    Picker("", selection: $prefs.defaultBottomDrawerModule) {
                        ForEach(BottomDrawerModule.allCases) { module in
                            Text(module.title).tag(module)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("内置终端字号", "Built-in Terminal Font Size"),
                    subtitle: L("也支持在终端内按 ⌘+ / ⌘- / ⌘0 实时缩放", "Also zoom live inside the terminal with ⌘+ / ⌘- / ⌘0")
                ) {
                    HStack(spacing: 8) {
                        Slider(value: $prefs.terminalFontSize, in: 9.0...26.0, step: 0.5)
                            .frame(width: 135)
                        Text(String(format: "%.1f pt", prefs.terminalFontSize))
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 50, alignment: .trailing)
                    }
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("终端选中文字自动复制（iTerm 风格）", "Terminal Copy on Select (iTerm-style)"),
                    subtitle: L("在内置终端中拖选或双击选中文本后，松手即自动复制到剪贴板", "Automatically copy selected text in the built-in terminal on mouse release")
                ) {
                    Toggle("", isOn: $prefs.terminalCopyOnSelect)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                if prefs.terminalCopyOnSelect {
                    Divider().padding(.vertical, 2)

                    settingsRow(
                        title: L("自动复制时显示轻提示", "Show Toast on Terminal Auto-Copy"),
                        subtitle: L("选中自动复制时在终端右下角短暂提示已复制字符数，也可直接点「不再提示」关闭", "Briefly show copied character count in the terminal corner; can also dismiss permanently")
                    ) {
                        Toggle("", isOn: $prefs.terminalCopyOnSelectToast)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("默认代码编辑器", "Preferred Code Editor"),
                    subtitle: L("右键文件或文件夹时显示「用此编辑器打开」", "Adds 'Open in <Editor>' to file & folder context menus")
                ) {
                    Picker("", selection: $prefs.preferredEditor) {
                        ForEach(PreferredEditorApp.allCases) { app in
                            Text(app.displayName + (app.isInstalled ? "" : L("（未安装）", " (Not Installed)")))
                                .tag(app)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 190)
                }

                HStack(spacing: 6) {
                    let installed = prefs.preferredEditor.isInstalled
                    Image(systemName: installed ? "checkmark.circle.fill" : "info.circle")
                        .font(.system(size: 11))
                        .foregroundStyle(installed ? .green : .orange)
                    Text(installed
                         ? L("已检测到 \(prefs.preferredEditor.displayName)", "\(prefs.preferredEditor.displayName) detected on this Mac")
                         : L("未检测到 \(prefs.preferredEditor.displayName)，打开时将回退到系统默认应用", "\(prefs.preferredEditor.displayName) not found; will fall back to default app"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 2)
            }

            settingsCard {
                settingsRow(
                    title: L("检查器代码预览默认自动换行", "Inspector Preview Word Wrap"),
                    subtitle: L("打开文本或代码文件预览时默认开启自动换行", "Wrap long lines by default in Inspector text/code preview")
                ) {
                    Toggle("", isOn: $prefs.inspectorWordWrap)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("压缩 ZIP 时排除 .DS_Store", "Exclude .DS_Store in ZIP Archives"),
                    subtitle: L("打包 ZIP 时自动忽略 macOS 隐藏元数据（.DS_Store 与 __MACOSX）", "Automatically omit .DS_Store and __MACOSX when creating ZIPs")
                ) {
                    Toggle("", isOn: $prefs.zipIgnoreMacMetadata)
                        .labelsHidden()
                        .toggleStyle(.switch)
                }
            }

            settingsCard {
                settingsRow(
                    title: L("剪贴板历史保留上限", "Clipboard History Limit"),
                    subtitle: L("超出上限时自动淘汰最早的未固定记录，已固定项不受影响", "Oldest unpinned items are trimmed automatically; pinned items stay")
                ) {
                    Picker("", selection: $prefs.clipboardMaxItems) {
                        Text(L("50 条", "50 items")).tag(50)
                        Text(L("100 条", "100 items")).tag(100)
                        Text(L("300 条", "300 items")).tag(300)
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }

                Divider().padding(.vertical, 2)

                VStack(alignment: .leading, spacing: 6) {
                    Text(L("忽略以下应用的剪贴板内容（隐私保护）", "Ignore Clipboard From These Apps (Privacy)"))
                        .font(.system(size: 12.5, weight: .medium))
                    Text(L("系统已自动跳过密码管理器的隐藏剪贴板类型，也可在此手动排除特定应用名称。", "Concealed password types are skipped automatically; add app names below to exclude them too."))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 6) {
                        TextField(L("应用名称（如 WeChat、1Password）", "App name (e.g. 1Password, WeChat)"), text: $newIgnoredAppName)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        Button(L("添加", "Add")) {
                            let trimmed = newIgnoredAppName.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !trimmed.isEmpty else { return }
                            if !prefs.clipboardIgnoredApps.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                                prefs.clipboardIgnoredApps.append(trimmed)
                            }
                            newIgnoredAppName = ""
                        }
                        .controlSize(.small)
                        .disabled(newIgnoredAppName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }

                    if !prefs.clipboardIgnoredApps.isEmpty {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 115), spacing: 6)], alignment: .leading, spacing: 6) {
                            ForEach(prefs.clipboardIgnoredApps, id: \.self) { app in
                                HStack(spacing: 4) {
                                    Text(app)
                                        .font(.system(size: 11))
                                        .lineLimit(1)
                                    Button {
                                        prefs.clipboardIgnoredApps.removeAll { $0 == app }
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 8.5, weight: .semibold))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                        .padding(.top, 2)
                    }
                }

                Divider().padding(.vertical, 2)

                settingsRow(
                    title: L("本地剪贴板缓存占用", "Local Clipboard Cache Size"),
                    subtitle: clipboardCacheSizeText.isEmpty
                        ? L("本地存储剪贴板历史与图片缩略图", "Local history and image cache on disk")
                        : L("当前占用：\(clipboardCacheSizeText)", "Currently using: \(clipboardCacheSizeText)")
                ) {
                    Button(L("清空未固定缓存", "Clear Unpinned")) {
                        ClipboardHistoryStore.shared.clearUnpinned()
                        refreshClipboardCacheSize()
                    }
                    .controlSize(.small)
                }
                .onAppear { refreshClipboardCacheSize() }
            }
        }
    }

    private func refreshClipboardCacheSize() {
        let bytes = ClipboardHistoryStore.shared.cacheDiskUsageBytes()
        clipboardCacheSizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    // MARK: - System

    private var systemSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader(
                title: L("系统与配置备份", "System & Backup"),
                subtitle: L("权限诊断、JSON 配置导入导出与恢复默认设置", "Permissions check, JSON config backup, and reset")
            )

            settingsCard {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: hasFullDiskAccess ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                        .font(.system(size: 22))
                        .foregroundStyle(hasFullDiskAccess ? .green : .orange)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(L("完全磁盘访问权限", "Full Disk Access"))
                                .font(.system(size: 13, weight: .semibold))
                            Text(hasFullDiskAccess ? L("已授权", "Granted") : L("未授权", "Not Granted"))
                                .font(.system(size: 10.5, weight: .semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background((hasFullDiskAccess ? Color.green : Color.orange).opacity(0.16), in: Capsule())
                                .foregroundStyle(hasFullDiskAccess ? .green : .orange)
                        }
                        Text(L("用于读取 macOS Finder 全部标签库（All Tags）与受保护目录。", "Enables full macOS Finder Tags library sync and protected folders."))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Button(L("刷新", "Refresh")) {
                        hasFullDiskAccess = FileService.hasFullDiskAccessForFinderTags()
                    }
                    .controlSize(.small)

                    Button(L("前往系统设置…", "Open Settings…")) {
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .controlSize(.small)
                }
            }

            settingsCard {
                settingsRow(
                    title: L("备份与迁移设置 (JSON)", "Backup & Transfer Settings (JSON)"),
                    subtitle: L("导出或导入主题、视图偏好、终端/编辑器与侧边栏设置", "Export or import themes, view defaults, tools, and sidebar preferences")
                ) {
                    HStack(spacing: 8) {
                        Button(L("导出…", "Export…")) { exportSettings() }
                            .controlSize(.small)
                        Button(L("导入…", "Import…")) { importSettings() }
                            .controlSize(.small)
                    }
                }

                if let backupMessage {
                    Divider().padding(.vertical, 2)
                    HStack(spacing: 6) {
                        Image(systemName: backupIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(backupIsError ? .orange : .green)
                        Text(backupMessage)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }

            settingsCard {
                settingsRow(
                    title: L("恢复所有默认设置", "Reset All Settings"),
                    subtitle: L("将外观、视图、工具与语言恢复为初始默认值（不影响收藏夹与文件）", "Restore appearance, view, tools, and language to defaults (favorites untouched)")
                ) {
                    Button(L("恢复默认…", "Reset…"), role: .destructive) {
                        showResetConfirm = true
                    }
                    .controlSize(.small)
                }
            }
            .confirmationDialog(
                L("确定要恢复所有默认设置吗？", "Reset all settings to defaults?"),
                isPresented: $showResetConfirm,
                titleVisibility: .visible
            ) {
                Button(L("恢复默认", "Reset to Defaults"), role: .destructive) {
                    prefs.resetAll()
                    backupIsError = false
                    backupMessage = L("已恢复所有默认设置。", "All settings have been reset to defaults.")
                }
                Button(L("取消", "Cancel"), role: .cancel) {}
            }
        }
    }

    // MARK: - Helpers

    private func sectionHeader(title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
            Text(subtitle)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
    }

    private func settingsCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 0.75)
        )
    }

    private func settingsRow<Control: View>(
        title: String,
        subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13, weight: .medium))
                Text(subtitle)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            control()
        }
    }

    private func chooseCustomStartupFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = prefs.resolvedStartupURL()
        if panel.runModal() == .OK, let url = panel.url {
            prefs.customStartupPath = url.path
        }
    }

    private func exportSettings() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "xfinder-settings.json"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try prefs.exportJSON()
                try data.write(to: url, options: .atomic)
                backupIsError = false
                backupMessage = L("已导出配置到 \(url.lastPathComponent)", "Exported settings to \(url.lastPathComponent)")
            } catch {
                backupIsError = true
                backupMessage = L("导出失败：\(error.localizedDescription)", "Export failed: \(error.localizedDescription)")
            }
        }
    }

    private func importSettings() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                try prefs.importJSON(data)
                backupIsError = false
                backupMessage = L("已从 \(url.lastPathComponent) 导入配置", "Imported settings from \(url.lastPathComponent)")
            } catch {
                backupIsError = true
                backupMessage = L("导入失败：\(error.localizedDescription)", "Import failed: \(error.localizedDescription)")
            }
        }
    }
}
