import AppKit
import SwiftTerm
import SwiftUI
import UniformTypeIdentifiers

enum BottomDrawerModule: String, CaseIterable, Identifiable, Codable, Sendable {
    case terminal
    case dropStack
    case activityLog

    var id: String { rawValue }

    var title: String {
        switch self {
        case .terminal: return L("终端", "Terminal")
        case .dropStack: return L("暂存篮", "Drop Stack")
        case .activityLog: return L("活动日志", "Activity Log")
        }
    }

    var symbol: String {
        switch self {
        case .terminal: return "terminal"
        case .dropStack: return "tray.and.arrow.down"
        case .activityLog: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
final class TerminalSession: Identifiable, ObservableObject, LocalProcessTerminalViewDelegate {
    let id = UUID()
    let terminalView: LocalProcessTerminalView

    @Published var title: String
    @Published var currentDirectory: URL
    @Published var isRunning = false

    private var lastSyncedPath: String?
    private var lastAppliedThemeKey = ""
    private var hasStartedShell = false
    var onTerminated: ((UUID) -> Void)?

    init(initialDirectory: URL) {
        self.currentDirectory = initialDirectory.standardizedFileURL
        self.title = initialDirectory.lastPathComponent.isEmpty ? "/" : initialDirectory.lastPathComponent
        self.terminalView = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 220))
        self.terminalView.processDelegate = self
        applyTheme(AppPreferences.shared)
        DispatchQueue.main.async { [weak self] in
            guard let self, !self.hasStartedShell else { return }
            self.startShell(at: initialDirectory)
        }
    }

    func startShell(at directory: URL) {
        hasStartedShell = true
        let dir = directory.standardizedFileURL
        currentDirectory = dir
        lastSyncedPath = dir.path
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let shellName = (shell as NSString).lastPathComponent

        var envDict = ProcessInfo.processInfo.environment
        envDict["TERM"] = "xterm-256color"
        envDict["COLORTERM"] = "truecolor"
        if envDict["LANG"] == nil {
            envDict["LANG"] = "en_US.UTF-8"
        }
        if shellName == "zsh", let zdotdir = Self.prepareZshInitDirectory() {
            envDict["XFINDER_ORIG_ZDOTDIR"] = envDict["ZDOTDIR"] ?? ""
            envDict["ZDOTDIR"] = zdotdir.path
        }
        let env = envDict.map { "\($0.key)=\($0.value)" }

        isRunning = true
        terminalView.startProcess(
            executable: shell,
            args: ["-l"],
            environment: env,
            execName: "-\(shellName)",
            currentDirectory: dir.path
        )
    }

    func applyTheme(_ prefs: AppPreferences) {
        let key = "\(prefs.theme.rawValue)-\(Int(round(prefs.themeIntensity * 100)))-\(prefs.appearanceMode.rawValue)"
        guard key != lastAppliedThemeKey else { return }
        lastAppliedThemeKey = key
        terminalView.font = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        let bg = prefs.resolvedPaneNSColor ?? NSColor.textBackgroundColor
        let fg: NSColor
        if let forced = prefs.theme.forcedAppearance {
            fg = forced == .dark
                ? NSColor(srgbRed: 0.91, green: 0.93, blue: 0.96, alpha: 1.0)
                : NSColor(srgbRed: 0.16, green: 0.15, blue: 0.14, alpha: 1.0)
        } else {
            fg = .labelColor
        }
        terminalView.nativeBackgroundColor = bg
        terminalView.nativeForegroundColor = fg
        if let accent = prefs.theme.accentOverride {
            terminalView.caretColor = NSColor(accent)
        } else {
            terminalView.caretColor = .controlAccentColor
        }
    }

    func changeDirectory(to url: URL) {
        let target = url.standardizedFileURL
        guard isRunning else {
            startShell(at: target)
            return
        }
        guard lastSyncedPath != target.path else { return }
        lastSyncedPath = target.path
        currentDirectory = target
        title = target.lastPathComponent.isEmpty ? "/" : target.lastPathComponent
        let escaped = Self.shellSingleQuoted(target.path)
        terminalView.send(txt: "cd \(escaped)\r")
    }

    func forceChangeDirectory(to url: URL) {
        lastSyncedPath = nil
        changeDirectory(to: url)
        focus()
    }

    func clearScreen() {
        guard isRunning else { return }
        terminalView.send(txt: "\u{0C}")
        focus()
    }

    func focus() {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.terminalView.window?.makeFirstResponder(self.terminalView)
        }
    }

    func terminate() {
        guard isRunning else { return }
        isRunning = false
        terminalView.terminate()
    }

    nonisolated static func shellSingleQuoted(_ path: String) -> String {
        "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    nonisolated static func shellEscapedForPaste(_ path: String) -> String {
        let meta = CharacterSet(charactersIn: " \t\n\r'\"\\()[]{}|&;<>?*$!#`~=")
        if path.isEmpty || path.unicodeScalars.contains(where: { meta.contains($0) }) {
            return shellSingleQuoted(path)
        }
        return path
    }

    nonisolated static func formattedPathsForPaste(_ urls: [URL]) -> String {
        urls.map { shellEscapedForPaste($0.path) }.joined(separator: " ")
    }

    nonisolated static func prepareZshInitDirectory() -> URL? {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("xfinder-zsh-init", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let zshenv = """
            if [[ -n "$XFINDER_ORIG_ZDOTDIR" && -f "$XFINDER_ORIG_ZDOTDIR/.zshenv" ]]; then
              source "$XFINDER_ORIG_ZDOTDIR/.zshenv"
            elif [[ -f "$HOME/.zshenv" ]]; then
              source "$HOME/.zshenv"
            fi
            """
            let zprofile = """
            if [[ -n "$XFINDER_ORIG_ZDOTDIR" && -f "$XFINDER_ORIG_ZDOTDIR/.zprofile" ]]; then
              source "$XFINDER_ORIG_ZDOTDIR/.zprofile"
            elif [[ -f "$HOME/.zprofile" ]]; then
              source "$HOME/.zprofile"
            fi
            """
            let zshrc = """
            if [[ -n "$XFINDER_ORIG_ZDOTDIR" ]]; then
              export ZDOTDIR="$XFINDER_ORIG_ZDOTDIR"
            else
              unset ZDOTDIR
            fi
            unset XFINDER_ORIG_ZDOTDIR
            [[ -f "${ZDOTDIR:-$HOME}/.zshrc" ]] && source "${ZDOTDIR:-$HOME}/.zshrc"

            # Rich case-insensitive Tab completion & arrow-key menu selection
            autoload -Uz compinit
            compinit -C -d "${TMPDIR:-/tmp}/.zcompdump-xfinder" 2>/dev/null
            zstyle ':completion:*' menu select
            zstyle ':completion:*' matcher-list 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=*'
            setopt COMPLETE_IN_WORD ALWAYS_TO_END AUTO_MENU

            # Prefix history search with Up/Down arrows
            autoload -Uz up-line-or-beginning-search down-line-or-beginning-search
            zle -N up-line-or-beginning-search
            zle -N down-line-or-beginning-search
            bindkey '^[[A' up-line-or-beginning-search
            bindkey '^[[B' down-line-or-beginning-search
            bindkey '^[OA' up-line-or-beginning-search
            bindkey '^[OB' down-line-or-beginning-search

            # Inline ghost-text history autosuggestions (Right Arrow / Ctrl+E to accept)
            if (( ! $+functions[_zsh_autosuggest_start] )); then
              if [[ -r /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
                source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
              elif [[ -r /usr/local/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
                source /usr/local/share/zsh-autosuggestions/zsh-autosuggestions.zsh
              else
                _xf_update_suggestion() {
                  POSTDISPLAY=""
                  region_highlight=()
                  [[ -z "$BUFFER" || "$CURSOR" -ne "${#BUFFER}" ]] && return
                  local match="${history[(r)${(b)BUFFER}*]%%$'\n'*}"
                  if [[ -n "$match" && "$match" != "$BUFFER" ]]; then
                    POSTDISPLAY="${match#$BUFFER}"
                    region_highlight=("${#BUFFER} $((${#BUFFER} + ${#POSTDISPLAY})) fg=8")
                  fi
                }
                _xf_self_insert() { zle .self-insert; _xf_update_suggestion; }
                _xf_backward_delete() { zle .backward-delete-char; _xf_update_suggestion; }
                _xf_accept_or_right() {
                  if [[ -n "$POSTDISPLAY" && "$CURSOR" -eq "${#BUFFER}" ]]; then
                    BUFFER+="$POSTDISPLAY"
                    CURSOR=${#BUFFER}
                    POSTDISPLAY=""
                    region_highlight=()
                  else
                    zle .forward-char
                  fi
                }
                _xf_clear_suggestion() { POSTDISPLAY=""; region_highlight=(); }
                zle -N self-insert _xf_self_insert
                zle -N backward-delete-char _xf_backward_delete
                zle -N _xf_accept_or_right
                zle -N zle-line-finish _xf_clear_suggestion
                bindkey '^[[C' _xf_accept_or_right
                bindkey '^[OC' _xf_accept_or_right
                bindkey '^E' _xf_accept_or_right
              fi
            fi
            """
            try zshenv.write(to: dir.appendingPathComponent(".zshenv"), atomically: true, encoding: .utf8)
            try zprofile.write(to: dir.appendingPathComponent(".zprofile"), atomically: true, encoding: .utf8)
            try zshrc.write(to: dir.appendingPathComponent(".zshrc"), atomically: true, encoding: .utf8)
            return dir
        } catch {
            return nil
        }
    }

    // MARK: - LocalProcessTerminalViewDelegate

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            self.title = trimmed
        }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {
        guard let directory, let parsed = URL(string: directory) ?? Optional(URL(fileURLWithPath: directory)) else { return }
        let fileURL = parsed.isFileURL ? parsed.standardizedFileURL : URL(fileURLWithPath: directory).standardizedFileURL
        currentDirectory = fileURL
        lastSyncedPath = fileURL.path
        let leaf = fileURL.lastPathComponent
        if !leaf.isEmpty {
            title = leaf
        }
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        isRunning = false
        onTerminated?(id)
    }
}

@MainActor
final class TerminalDrawerStore: ObservableObject {
    @Published var sessions: [TerminalSession] = []
    @Published var activeSessionID: UUID?
    @Published var splitSessionID: UUID?
    @Published var autoFollowActivePane = false
    var onAllSessionsClosed: (() -> Void)?

    var activeSession: TerminalSession? {
        sessions.first(where: { $0.id == activeSessionID }) ?? sessions.first
    }

    var splitSession: TerminalSession? {
        guard let splitSessionID, splitSessionID != activeSessionID else { return nil }
        return sessions.first(where: { $0.id == splitSessionID })
    }

    func ensureInitialSession(at url: URL) {
        if sessions.isEmpty {
            addSession(at: url)
        }
    }

    @discardableResult
    func addSession(at url: URL, asSplit: Bool = false) -> TerminalSession {
        let session = TerminalSession(initialDirectory: url)
        session.onTerminated = { [weak self] terminatedID in
            self?.handleSessionTerminated(terminatedID)
        }
        sessions.append(session)
        if asSplit, activeSessionID != nil {
            splitSessionID = session.id
        } else {
            activeSessionID = session.id
        }
        session.focus()
        return session
    }

    private func handleSessionTerminated(_ id: UUID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        closeSession(id)
        if sessions.isEmpty {
            onAllSessionsClosed?()
        }
    }

    func selectSession(_ id: UUID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        if splitSessionID == id {
            splitSessionID = activeSessionID
        }
        activeSessionID = id
        activeSession?.focus()
    }

    func toggleSplit(at url: URL) {
        if splitSessionID != nil {
            splitSessionID = nil
            return
        }
        if let other = sessions.first(where: { $0.id != activeSessionID }) {
            splitSessionID = other.id
        } else {
            addSession(at: url, asSplit: true)
        }
    }

    func closeSession(_ id: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        let removed = sessions.remove(at: idx)
        removed.terminate()

        if splitSessionID == id {
            splitSessionID = nil
        }
        if activeSessionID == id {
            activeSessionID = sessions.indices.contains(idx) ? sessions[idx].id : sessions.last?.id
            if activeSessionID == splitSessionID {
                splitSessionID = nil
            }
        }
    }

    func syncActiveSession(to url: URL, force: Bool = false) {
        guard let session = activeSession else { return }
        if force {
            session.forceChangeDirectory(to: url)
        } else {
            session.changeDirectory(to: url)
        }
    }

    func applyTheme(_ prefs: AppPreferences) {
        for session in sessions {
            session.applyTheme(prefs)
        }
    }

    func terminateAll() {
        for session in sessions {
            session.terminate()
        }
        sessions.removeAll()
        activeSessionID = nil
        splitSessionID = nil
    }
}

struct SwiftTermHostView: NSViewRepresentable {
    let session: TerminalSession
    let themeSignature: String

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        let term = session.terminalView
        if term.superview !== container {
            term.removeFromSuperview()
            term.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(term)
            NSLayoutConstraint.activate([
                term.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                term.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                term.topAnchor.constraint(equalTo: container.topAnchor),
                term.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        session.applyTheme(AppPreferences.shared)
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        let term = session.terminalView
        if term.superview !== container {
            container.subviews.forEach { $0.removeFromSuperview() }
            term.removeFromSuperview()
            term.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(term)
            NSLayoutConstraint.activate([
                term.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                term.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                term.topAnchor.constraint(equalTo: container.topAnchor),
                term.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        session.applyTheme(AppPreferences.shared)
    }
}

@MainActor
struct BottomDrawerView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @ObservedObject var activePane: PaneModel
    @ObservedObject var terminalStore: TerminalDrawerStore
    @Binding var isMaximized: Bool
    @ObservedObject private var prefs = AppPreferences.shared
    @ObservedObject private var activityLog = ActivityLogStore.shared

    private var themeSignature: String {
        "\(prefs.theme.rawValue)-\(Int(round(prefs.themeIntensity * 100)))-\(prefs.appearanceMode.rawValue)"
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            headerBar
            Divider()
            moduleContent
        }
        .background(prefs.resolvedPaneColor ?? Color(nsColor: .textBackgroundColor))
        .onAppear {
            let workspace = model
            terminalStore.onAllSessionsClosed = { [weak workspace] in
                guard let workspace, workspace.bottomDrawerModule == .terminal else { return }
                workspace.showBottomDrawer = false
                workspace.save()
            }
            if model.bottomDrawerModule == .terminal {
                terminalStore.ensureInitialSession(at: activePane.url)
                terminalStore.activeSession?.focus()
            }
            terminalStore.applyTheme(prefs)
        }
        .onChange(of: model.bottomDrawerModule) { module in
            if module == .terminal {
                terminalStore.ensureInitialSession(at: activePane.url)
                terminalStore.activeSession?.focus()
            }
        }
        .onChange(of: themeSignature) { _ in
            terminalStore.applyTheme(prefs)
        }
        .onChange(of: activePane.url) { newURL in
            if model.showBottomDrawer, model.bottomDrawerModule == .terminal, terminalStore.autoFollowActivePane {
                terminalStore.syncActiveSession(to: newURL, force: false)
            }
        }
        .onChange(of: model.active) { _ in
            if model.showBottomDrawer, model.bottomDrawerModule == .terminal, terminalStore.autoFollowActivePane {
                terminalStore.syncActiveSession(to: model.current.url, force: false)
            }
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            // Left: VS Code-style module switcher tabs
            HStack(spacing: 2) {
                ForEach(BottomDrawerModule.allCases) { module in
                    let isSelected = model.bottomDrawerModule == module
                    Button {
                        model.bottomDrawerModule = module
                        model.save()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: module.symbol)
                                .font(.system(size: 10.5))
                            Text(module.title)
                                .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                            if module == .dropStack && !model.dropStack.items.isEmpty {
                                Text("\(model.dropStack.items.count)")
                                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.accentColor.opacity(0.18), in: Capsule())
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .foregroundStyle(isSelected ? .primary : .secondary)
                        .overlay(alignment: .bottom) {
                            if isSelected {
                                Rectangle()
                                    .fill(Color.accentColor)
                                    .frame(height: 2)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            if model.bottomDrawerModule == .terminal {
                Divider().frame(height: 14)

                // Middle: VS Code-style multi-terminal tabs
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(Array(terminalStore.sessions.enumerated()), id: \.element.id) { idx, session in
                            terminalTabChip(session: session, index: idx + 1)
                        }
                    }
                }
            } else {
                Spacer(minLength: 0)
            }

            // Right: Terminal & Drawer actions
            HStack(spacing: 3) {
                if model.bottomDrawerModule == .terminal {
                    drawerIconButton(
                        symbol: "plus",
                        weight: .semibold,
                        tooltip: L("新建终端标签页", "New Terminal Tab")
                    ) {
                        terminalStore.addSession(at: activePane.url)
                    }

                    drawerIconButton(
                        symbol: "rectangle.split.2x1",
                        tint: terminalStore.splitSessionID != nil ? Color.accentColor : Color.secondary,
                        tooltip: terminalStore.splitSessionID != nil
                            ? L("取消并排拆分终端", "Unsplit Terminal")
                            : L("并排拆分终端", "Split Terminal Side by Side")
                    ) {
                        terminalStore.toggleSplit(at: activePane.url)
                    }

                    drawerIconButton(
                        symbol: "eraser",
                        tint: .secondary,
                        disabled: terminalStore.activeSession == nil,
                        tooltip: L("清空当前终端屏幕 (Ctrl+L)", "Clear Active Terminal (Ctrl+L)")
                    ) {
                        terminalStore.activeSession?.clearScreen()
                    }

                    drawerIconButton(
                        symbol: "trash",
                        tint: .secondary,
                        disabled: terminalStore.activeSession == nil,
                        tooltip: L("关闭当前终端会话", "Kill Active Terminal Session")
                    ) {
                        if let active = terminalStore.activeSession {
                            terminalStore.closeSession(active.id)
                            if terminalStore.sessions.isEmpty {
                                model.showBottomDrawer = false
                                model.save()
                            }
                        }
                    }

                    Divider().frame(height: 12).padding(.horizontal, 2)

                    drawerIconButton(
                        symbol: "arrow.triangle.2.circlepath",
                        tooltip: L("同步目录：立即 cd 到当前激活栏", "Sync Folder: cd to Active Pane")
                    ) {
                        terminalStore.syncActiveSession(to: activePane.url, force: true)
                    }

                    drawerIconButton(
                        symbol: terminalStore.autoFollowActivePane ? "link.circle.fill" : "link.circle",
                        size: 11.5,
                        tint: terminalStore.autoFollowActivePane ? Color.accentColor : Color.secondary,
                        tooltip: terminalStore.autoFollowActivePane
                            ? L("自动跟随已开启：切换目录时终端自动 cd", "Auto-Follow ON: Terminal follows active folder")
                            : L("开启自动跟随：切换目录时终端自动 cd", "Enable Auto-Follow Active Folder")
                    ) {
                        terminalStore.autoFollowActivePane.toggle()
                        if terminalStore.autoFollowActivePane {
                            terminalStore.syncActiveSession(to: activePane.url, force: false)
                        }
                    }

                    drawerIconButton(
                        symbol: "arrow.up.forward.app",
                        tooltip: L("在外部终端中打开 (\(PreferredTerminalApp.current.displayName))", "Open in External Terminal (\(PreferredTerminalApp.current.displayName))")
                    ) {
                        model.openTerminal(at: activePane.url)
                    }

                    Divider().frame(height: 12).padding(.horizontal, 2)
                }

                drawerIconButton(
                    symbol: isMaximized ? "chevron.down" : "chevron.up",
                    size: 10.5,
                    weight: .semibold,
                    tint: .secondary,
                    tooltip: isMaximized ? L("恢复底部面板高度", "Restore Drawer Height") : L("最大化底部面板", "Maximize Drawer Height")
                ) {
                    isMaximized.toggle()
                }

                drawerIconButton(
                    symbol: "xmark",
                    size: 10.5,
                    weight: .semibold,
                    tint: .secondary,
                    tooltip: L("隐藏底部抽屉 (⌃`)", "Hide Bottom Drawer (⌃`)")
                ) {
                    isMaximized = false
                    model.showBottomDrawer = false
                    model.save()
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
    }

    private func drawerIconButton(
        symbol: String,
        size: CGFloat = 11,
        weight: Font.Weight = .regular,
        tint: SwiftUI.Color = .primary,
        disabled: Bool = false,
        tooltip: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(tint)
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(tooltip)
        .overlay(NativeTooltipOverlay(text: tooltip).allowsHitTesting(false))
    }

    private func terminalTabChip(session: TerminalSession, index: Int) -> some View {
        let isActive = terminalStore.activeSessionID == session.id
        let isSplit = terminalStore.splitSessionID == session.id
        return HStack(spacing: 5) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 9.5))
                .foregroundStyle(isActive ? Color.accentColor : (isSplit ? .orange : .secondary))
            Text("\(index): \(session.title)")
                .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 130)
            if terminalStore.sessions.count > 1 {
                Button {
                    terminalStore.closeSession(session.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 8.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(isActive ? Color.accentColor.opacity(0.16) : (isSplit ? Color.orange.opacity(0.12) : Color.primary.opacity(0.05)))
        )
        .contentShape(Rectangle())
        .onTapGesture {
            terminalStore.selectSession(session.id)
        }
    }

    @ViewBuilder
    private var moduleContent: some View {
        switch model.bottomDrawerModule {
        case .terminal:
            terminalBody
        case .dropStack:
            DropStackDrawerView(store: model.dropStack)
        case .activityLog:
            activityLogBody
        }
    }

    @ViewBuilder
    private var terminalBody: some View {
        if let primary = terminalStore.activeSession {
            if let secondary = terminalStore.splitSession {
                HSplitView {
                    terminalPane(for: primary)
                        .frame(minWidth: 200, maxWidth: .infinity, maxHeight: .infinity)
                    terminalPane(for: secondary)
                        .frame(minWidth: 200, maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                terminalPane(for: primary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            VStack(spacing: 8) {
                Text(L("没有运行中的终端会话", "No active terminal sessions"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(L("新建终端", "New Terminal")) {
                    terminalStore.addSession(at: model.current.url)
                }
                .controlSize(.small)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func terminalPane(for session: TerminalSession) -> some View {
        ZStack(alignment: .bottomTrailing) {
            SwiftTermHostView(session: session, themeSignature: themeSignature)
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .onDrop(
                    of: [.fileURL, WorkspaceModel.fileDrag, WorkspaceModel.directoryProxy],
                    isTargeted: nil
                ) { providers in
                    handleFileDrop(providers, into: session)
                }

            if !session.isRunning {
                HStack(spacing: 8) {
                    Text(L("终端会话已结束", "Terminal session ended"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button(L("重新启动", "Restart")) {
                        session.startShell(at: model.current.url)
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                .padding(10)
            }
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider], into session: TerminalSession) -> Bool {
        let valid = providers.filter {
            $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                || $0.hasItemConformingToTypeIdentifier(WorkspaceModel.fileDrag.identifier)
                || $0.hasItemConformingToTypeIdentifier(WorkspaceModel.directoryProxy.identifier)
        }
        guard !valid.isEmpty else { return false }

        let group = DispatchGroup()
        let collector = TerminalDropCollector()

        for provider in valid {
            if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.fileDrag.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.fileDrag.identifier) { data, _ in
                    defer { group.leave() }
                    if let data, let decoded = try? JSONDecoder().decode([URL].self, from: data) {
                        collector.append(decoded)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(WorkspaceModel.directoryProxy.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: WorkspaceModel.directoryProxy.identifier) { data, _ in
                    defer { group.leave() }
                    if let data, let decoded = try? JSONDecoder().decode([URL].self, from: data) {
                        collector.append(decoded)
                    }
                }
            } else if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                group.enter()
                provider.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                    defer { group.leave() }
                    if let data, let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                        collector.append([url])
                    }
                }
            }
        }

        group.notify(queue: .main) {
            let urls = collector.urls
            guard !urls.isEmpty else { return }
            let text = TerminalSession.formattedPathsForPaste(urls) + " "
            session.terminalView.send(txt: text)
            session.focus()
        }
        return true
    }

    private var activityLogBody: some View {
        Group {
            if activityLog.entries.isEmpty {
                Text(L("暂无操作记录", "No activity yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(activityLog.entries.prefix(50)) { entry in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(entry.status == .failed ? Color.red : Color.green)
                                    .frame(width: 6, height: 6)
                                Text(entry.title)
                                    .font(.system(size: 11.5, weight: .medium))
                                    .lineLimit(1)
                                if !entry.detail.isEmpty {
                                    Text(entry.detail)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Text(entry.timestamp, style: .time)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 4)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }
}

private struct NativeTooltipOverlay: NSViewRepresentable {
    let text: String

    func makeNSView(context: Context) -> TooltipPassThroughView {
        let view = TooltipPassThroughView()
        view.toolTip = text
        return view
    }

    func updateNSView(_ nsView: TooltipPassThroughView, context: Context) {
        if nsView.toolTip != text {
            nsView.toolTip = text
        }
    }

    final class TooltipPassThroughView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

private final class TerminalDropCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [URL] = []

    func append(_ newURLs: [URL]) {
        lock.lock()
        storage.append(contentsOf: newURLs)
        lock.unlock()
    }

    var urls: [URL] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }
}
