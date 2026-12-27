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

enum TerminalLinkTarget: Equatable, Sendable {
    case localPath(URL)
    case webURL(URL)
}

@MainActor
final class XFinderTerminalView: LocalProcessTerminalView {
    var onOpenLinkTarget: ((TerminalLinkTarget) -> Void)?
    var onBuildContextMenu: (() -> NSMenu)?
    var onAutoCopied: ((Int) -> Void)?
    var onFocused: (() -> Void)?
    var currentDirectoryProvider: (() -> URL)?

    override func mouseDown(with event: NSEvent) {
        onFocused?()
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        onFocused?()
        super.rightMouseDown(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        super.mouseUp(with: event)
        guard AppPreferences.shared.terminalCopyOnSelect else { return }
        if let selected = getSelection(), !selected.isEmpty {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(selected, forType: .string)
            onAutoCopied?(selected.count)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        if let menu = onBuildContextMenu?() {
            return menu
        }
        return super.menu(for: event)
    }

    override func requestOpenLink(source: TerminalView, request: TerminalLinkRequest) {
        let baseDir = currentDirectoryProvider?()
        if let target = TerminalSession.resolveLinkTarget(request.link, baseDirectory: baseDir) {
            onOpenLinkTarget?(target)
            return
        }
        super.requestOpenLink(source: source, request: request)
    }
}

@MainActor
final class TerminalSession: Identifiable, ObservableObject, LocalProcessTerminalViewDelegate {
    let id = UUID()
    let terminalView: XFinderTerminalView

    @Published var title: String
    @Published var customTitle: String?
    @Published var currentDirectory: URL
    @Published var isRunning = false

    var displayTitle: String {
        if let customTitle, !customTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return customTitle
        }
        return title
    }

    private var lastSyncedPath: String?
    private var lastAppliedThemeKey = ""
    private var hasStartedShell = false
    var onTerminated: ((UUID) -> Void)?
    var onDirectoryChanged: ((UUID, URL) -> Void)?

    init(initialDirectory: URL) {
        self.currentDirectory = initialDirectory.standardizedFileURL
        self.title = initialDirectory.lastPathComponent.isEmpty ? "/" : initialDirectory.lastPathComponent
        self.terminalView = XFinderTerminalView(frame: NSRect(x: 0, y: 0, width: 640, height: 220))
        self.terminalView.processDelegate = self
        self.terminalView.resolvesLinksAgainstShellDirectory = true
        self.terminalView.highlightsAllSearchMatches = true
        self.terminalView.currentDirectoryProvider = { [weak self] in
            self?.currentDirectory ?? FileService.home
        }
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
        let fontTenths = Int(round(prefs.terminalFontSize * 10))
        let key = "\(prefs.theme.rawValue)-\(Int(round(prefs.themeIntensity * 100)))-\(prefs.appearanceMode.rawValue)-\(fontTenths)"
        guard key != lastAppliedThemeKey else { return }
        lastAppliedThemeKey = key
        terminalView.font = NSFont.monospacedSystemFont(ofSize: CGFloat(prefs.terminalFontSize), weight: .regular)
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

    func sendSnippet(_ snippet: TerminalSnippet) {
        guard isRunning else { return }
        let suffix = snippet.autoExecute ? "\r" : ""
        terminalView.send(txt: snippet.command + suffix)
        focus()
    }

    func insertPaths(_ urls: [URL]) {
        guard isRunning, !urls.isEmpty else { return }
        let text = Self.formattedPathsForPaste(urls) + " "
        terminalView.send(txt: text)
        focus()
    }

    func find(_ query: String, forward: Bool, caseSensitive: Bool, regex: Bool) -> Bool {
        let trimmed = query.trimmingCharacters(in: .newlines)
        guard !trimmed.isEmpty else {
            terminalView.clearSearch()
            return true
        }
        let options = SearchOptions(caseSensitive: caseSensitive, regex: regex)
        return forward
            ? terminalView.findNext(trimmed, options: options, scrollToResult: true)
            : terminalView.findPrevious(trimmed, options: options, scrollToResult: true)
    }

    func clearSearch() {
        terminalView.clearSearch()
    }

    nonisolated static func resolveLinkTarget(_ rawLink: String, baseDirectory: URL?) -> TerminalLinkTarget? {
        let trimmed = rawLink.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let parsed = URL(string: trimmed), let scheme = parsed.scheme?.lowercased() {
            if scheme == "http" || scheme == "https" {
                return .webURL(parsed)
            }
            if scheme == "file", parsed.isFileURL {
                let candidate = parsed.standardizedFileURL
                if FileManager.default.fileExists(atPath: candidate.path) {
                    return .localPath(candidate)
                }
            }
        }

        var pathText = trimmed
        if let range = pathText.range(of: #":\d+(?::\d+)?$"#, options: .regularExpression) {
            pathText.removeSubrange(range)
        }
        pathText = pathText.trimmingCharacters(in: CharacterSet(charactersIn: "'\"()[]<>,;"))
        guard !pathText.isEmpty else { return nil }

        let expanded = (pathText as NSString).expandingTildeInPath
        let resolved: URL
        if expanded.hasPrefix("/") {
            resolved = URL(fileURLWithPath: expanded).standardizedFileURL
        } else if let baseDirectory {
            resolved = baseDirectory.appendingPathComponent(expanded).standardizedFileURL
        } else {
            return nil
        }

        if FileManager.default.fileExists(atPath: resolved.path) {
            return .localPath(resolved)
        }
        return nil
    }

    func focus() {
        if let window = terminalView.window {
            window.makeFirstResponder(terminalView)
        } else {
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.terminalView.window?.makeFirstResponder(self.terminalView)
            }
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

            # Report current working directory via OSC 7 so xfinder stays in sync
            _xf_report_cwd() {
              local p="$PWD"
              p="${p//\\%/%25}"
              p="${p// /%20}"
              p="${p//\\#/%23}"
              p="${p//\\?/%3F}"
              printf '\\e]7;file://%s%s\\a' "${HOST:-localhost}" "$p"
            }
            autoload -Uz add-zsh-hook
            add-zsh-hook chpwd _xf_report_cwd
            _xf_report_cwd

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
            # Filters out commands that failed (non-zero exit code) in this session and
            # typos in ~/.zsh_history whose first command word does not exist.
            if (( ! $+functions[_zsh_autosuggest_start] )); then
              if [[ -r /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
                source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
              elif [[ -r /usr/local/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
                source /usr/local/share/zsh-autosuggestions/zsh-autosuggestions.zsh
              else
                typeset -gA _xf_bad_cmds
                typeset -g _xf_pending_cmd=""
                _xf_preexec_track() {
                  _xf_pending_cmd="${1%%$'\n'*}"
                }
                _xf_precmd_track() {
                  local ec=$?
                  if [[ -n "$_xf_pending_cmd" ]]; then
                    if (( ec != 0 )); then
                      _xf_bad_cmds[$_xf_pending_cmd]=1
                    else
                      unset "_xf_bad_cmds[$_xf_pending_cmd]"
                    fi
                    _xf_pending_cmd=""
                  fi
                }
                add-zsh-hook preexec _xf_preexec_track
                add-zsh-hook precmd _xf_precmd_track

                _xf_is_valid_cmd() {
                  local line="$1"
                  [[ -z "$line" || -n "${_xf_bad_cmds[$line]}" ]] && return 1
                  local -a words
                  words=(${=line})
                  local w=""
                  for w in "${words[@]}"; do
                    [[ "$w" == [A-Za-z_][A-Za-z0-9_]#=* ]] && continue
                    break
                  done
                  [[ -z "$w" ]] && return 1
                  [[ "$w" == /* || "$w" == ./* || "$w" == ../* || "$w" == ~* ]] && return 0
                  (( $+commands[$w] || $+builtins[$w] || $+functions[$w] || $+aliases[$w] || $+reswords[$w] ))
                }

                _xf_update_suggestion() {
                  POSTDISPLAY=""
                  region_highlight=()
                  [[ -z "$BUFFER" || "$CURSOR" -ne "${#BUFFER}" ]] && return
                  local match="${history[(r)${(b)BUFFER}*]%%$'\n'*}"
                  if [[ -n "$match" && "$match" != "$BUFFER" ]] && _xf_is_valid_cmd "$match"; then
                    POSTDISPLAY="${match#$BUFFER}"
                    region_highlight=("${#BUFFER} $((${#BUFFER} + ${#POSTDISPLAY})) fg=8")
                    return
                  fi
                  # Fast bounded fallback scan (up to 120 recent entries) if top match failed/typo
                  local scanned=0 k v cand
                  for k in ${(Onk)history}; do
                    (( ++scanned > 120 )) && break
                    v="${history[$k]%%$'\n'*}"
                    if [[ "$v" == "${BUFFER}"* && "$v" != "$BUFFER" ]] && _xf_is_valid_cmd "$v"; then
                      POSTDISPLAY="${v#$BUFFER}"
                      region_highlight=("${#BUFFER} $((${#BUFFER} + ${#POSTDISPLAY})) fg=8")
                      return
                    fi
                  done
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
                _xf_pre_redraw() {
                  if [[ "$LASTWIDGET" != self-insert && "$LASTWIDGET" != backward-delete-char ]]; then
                    POSTDISPLAY=""
                    region_highlight=()
                  fi
                }
                zle -N self-insert _xf_self_insert
                zle -N backward-delete-char _xf_backward_delete
                zle -N _xf_accept_or_right
                zle -N zle-line-pre-redraw _xf_pre_redraw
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
        guard let directory else { return }
        let fileURL: URL
        if let parsed = URL(string: directory), parsed.isFileURL {
            fileURL = parsed.standardizedFileURL
        } else {
            fileURL = URL(fileURLWithPath: directory).standardizedFileURL
        }
        let changed = lastSyncedPath != fileURL.path
        currentDirectory = fileURL
        lastSyncedPath = fileURL.path
        let leaf = fileURL.lastPathComponent
        title = leaf.isEmpty ? "/" : leaf
        if changed {
            onDirectoryChanged?(id, fileURL)
        }
    }

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        isRunning = false
        onTerminated?(id)
    }
}

struct SavedTerminalSession: Codable, Equatable, Sendable {
    var directoryPath: String
    var customTitle: String?
}

struct SavedTerminalDrawerState: Codable, Equatable, Sendable {
    var sessions: [SavedTerminalSession]
    var activeIndex: Int
    var splitIndex: Int?
    var splitIndices: [Int]? = nil
    var autoFollowActivePane: Bool
}

@MainActor
final class TerminalDrawerStore: ObservableObject {
    static let savedStateKey = "xfinder.terminal.savedState"
    static let maxSplitPanes = 8

    @Published var sessions: [TerminalSession] = []
    @Published var activeSessionID: UUID?
    @Published var splitSessionIDs: [UUID] = []
    @Published var focusedSessionID: UUID?
    @Published var autoFollowActivePane = false {
        didSet {
            if !isRestoring { saveState() }
        }
    }
    @Published var isSearchVisible = false
    var onAllSessionsClosed: (() -> Void)?
    var onTerminalDirectoryChanged: ((URL) -> Void)?

    private let defaults: UserDefaults
    private var isRestoring = false

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var activeSession: TerminalSession? {
        sessions.first(where: { $0.id == activeSessionID }) ?? sessions.first
    }

    var focusedSession: TerminalSession? {
        if let focusedSessionID, let match = sessions.first(where: { $0.id == focusedSessionID }) {
            return match
        }
        return activeSession
    }

    /// All terminal sessions currently displayed side-by-side (1...maxSplitPanes).
    var visibleSessions: [TerminalSession] {
        guard let primary = activeSession else { return [] }
        var list: [TerminalSession] = [primary]
        for id in splitSessionIDs where id != primary.id {
            if let match = sessions.first(where: { $0.id == id }),
               !list.contains(where: { $0.id == match.id }) {
                list.append(match)
            }
        }
        return list
    }

    var isSplit: Bool { visibleSessions.count > 1 }
    var canAddSplit: Bool { visibleSessions.count < Self.maxSplitPanes }

    func ensureInitialSession(at url: URL) {
        guard sessions.isEmpty else { return }
        if !restoreSavedState(fallbackURL: url) {
            addSession(at: url)
        }
    }

    func snapshotState() -> SavedTerminalDrawerState {
        let items = sessions.map { session in
            SavedTerminalSession(
                directoryPath: session.currentDirectory.path,
                customTitle: session.customTitle
            )
        }
        let activeIdx = activeSessionID.flatMap { id in sessions.firstIndex(where: { $0.id == id }) } ?? 0
        let splitIdxs = splitSessionIDs.compactMap { id in
            sessions.firstIndex(where: { $0.id == id })
        }.filter { $0 != activeIdx }
        return SavedTerminalDrawerState(
            sessions: items,
            activeIndex: activeIdx,
            splitIndex: splitIdxs.first,
            splitIndices: splitIdxs.isEmpty ? nil : splitIdxs,
            autoFollowActivePane: autoFollowActivePane
        )
    }

    func saveState() {
        let state = snapshotState()
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(data, forKey: Self.savedStateKey)
        }
    }

    @discardableResult
    func restoreSavedState(fallbackURL: URL) -> Bool {
        guard let data = defaults.data(forKey: Self.savedStateKey),
              let saved = try? JSONDecoder().decode(SavedTerminalDrawerState.self, from: data),
              !saved.sessions.isEmpty else {
            return false
        }
        isRestoring = true
        defer { isRestoring = false }

        autoFollowActivePane = saved.autoFollowActivePane
        for item in saved.sessions {
            var isDir: ObjCBool = false
            let dirURL: URL
            if FileManager.default.fileExists(atPath: item.directoryPath, isDirectory: &isDir), isDir.boolValue {
                dirURL = URL(fileURLWithPath: item.directoryPath).standardizedFileURL
            } else {
                dirURL = fallbackURL.standardizedFileURL
            }
            let session = makeSession(at: dirURL, customTitle: item.customTitle)
            sessions.append(session)
        }
        let safeActiveIdx = sessions.indices.contains(saved.activeIndex) ? saved.activeIndex : 0
        activeSessionID = sessions[safeActiveIdx].id
        let restoredIndices = saved.splitIndices ?? saved.splitIndex.map { [$0] } ?? []
        var seen: Set<UUID> = [sessions[safeActiveIdx].id]
        var restoredSplits: [UUID] = []
        for idx in restoredIndices where sessions.indices.contains(idx) {
            let sid = sessions[idx].id
            if seen.insert(sid).inserted, restoredSplits.count + 1 < Self.maxSplitPanes {
                restoredSplits.append(sid)
            }
        }
        splitSessionIDs = restoredSplits
        focusedSessionID = activeSessionID
        activeSession?.focus()
        return true
    }

    private func makeSession(at url: URL, customTitle: String? = nil) -> TerminalSession {
        let session = TerminalSession(initialDirectory: url)
        session.customTitle = customTitle
        session.onTerminated = { [weak self] terminatedID in
            self?.handleSessionTerminated(terminatedID)
        }
        session.onDirectoryChanged = { [weak self] sessionID, newURL in
            guard let self else { return }
            if self.focusedSession?.id == sessionID {
                self.objectWillChange.send()
            }
            if self.autoFollowActivePane, self.focusedSession?.id == sessionID {
                self.onTerminalDirectoryChanged?(newURL)
            }
            if !self.isRestoring {
                self.saveState()
            }
        }
        return session
    }

    @discardableResult
    func addSession(at url: URL, asSplit: Bool = false) -> TerminalSession {
        let session = makeSession(at: url)
        sessions.append(session)
        if asSplit, activeSessionID != nil, canAddSplit {
            splitSessionIDs.append(session.id)
        } else {
            activeSessionID = session.id
        }
        focusedSessionID = session.id
        if !isRestoring { saveState() }
        session.focus()
        return session
    }

    func markFocused(_ id: UUID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        if focusedSessionID != id {
            focusedSessionID = id
        }
    }

    private func handleSessionTerminated(_ id: UUID) {
        guard sessions.contains(where: { $0.id == id }) else { return }
        closeSession(id)
        if sessions.isEmpty {
            onAllSessionsClosed?()
        }
    }

    func selectSession(_ id: UUID) {
        guard let target = sessions.first(where: { $0.id == id }) else { return }
        if visibleSessions.contains(where: { $0.id == id }) {
            focusedSessionID = id
            target.focus()
            return
        }
        splitSessionIDs.removeAll { $0 == id }
        activeSessionID = id
        focusedSessionID = id
        if !isRestoring { saveState() }
        target.focus()
    }

    /// VS Code-style: split a new terminal pane to the right (up to maxSplitPanes).
    func splitAddSession(at fallbackURL: URL) {
        guard canAddSplit else { return }
        let dir = focusedSession?.currentDirectory ?? fallbackURL
        addSession(at: dir, asSplit: true)
    }

    /// Collapse all split panes back to a single view, keeping the currently focused session active.
    func unsplitAll() {
        guard isSplit else { return }
        if let focused = focusedSession {
            activeSessionID = focused.id
        }
        splitSessionIDs.removeAll()
        if !isRestoring { saveState() }
        activeSession?.focus()
    }

    func closeSession(_ id: UUID) {
        guard let idx = sessions.firstIndex(where: { $0.id == id }) else { return }
        let removed = sessions.remove(at: idx)
        removed.terminate()

        splitSessionIDs.removeAll { $0 == id }
        if activeSessionID == id {
            if !splitSessionIDs.isEmpty {
                activeSessionID = splitSessionIDs.removeFirst()
            } else {
                activeSessionID = sessions.indices.contains(idx) ? sessions[idx].id : sessions.last?.id
            }
        }
        if focusedSessionID == id {
            focusedSessionID = activeSessionID
            activeSession?.focus()
        }
        if !isRestoring { saveState() }
    }

    func moveSession(from sourceID: UUID, to targetID: UUID) {
        guard sourceID != targetID,
              let fromIndex = sessions.firstIndex(where: { $0.id == sourceID }),
              let toIndex = sessions.firstIndex(where: { $0.id == targetID }) else { return }
        let moved = sessions.remove(at: fromIndex)
        sessions.insert(moved, at: toIndex)
        if !isRestoring { saveState() }
    }

    func renameSession(_ id: UUID, customTitle: String?) {
        guard let session = sessions.first(where: { $0.id == id }) else { return }
        let trimmed = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        session.customTitle = trimmed.isEmpty ? nil : trimmed
        if !isRestoring { saveState() }
    }

    func syncActiveSession(to url: URL, force: Bool = false) {
        guard let session = focusedSession else { return }
        if force {
            session.forceChangeDirectory(to: url)
        } else {
            session.changeDirectory(to: url)
        }
        if !isRestoring { saveState() }
        objectWillChange.send()
    }

    func applyTheme(_ prefs: AppPreferences) {
        for session in sessions {
            session.applyTheme(prefs)
        }
    }

    func terminateAll() {
        if !sessions.isEmpty {
            saveState()
        }
        for session in sessions {
            session.terminate()
        }
        sessions.removeAll()
        activeSessionID = nil
        splitSessionIDs.removeAll()
        focusedSessionID = nil
    }
}

struct SwiftTermHostView: NSViewRepresentable {
    let session: TerminalSession
    let themeSignature: String
    let onOpenLinkTarget: (TerminalLinkTarget) -> Void
    let onBuildContextMenu: () -> NSMenu
    let onAutoCopied: (Int) -> Void
    let onFocused: () -> Void

    final class Coordinator {
        var lastThemeSignature: String = ""
        var lastSessionID: UUID?
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        let term = session.terminalView
        term.onOpenLinkTarget = onOpenLinkTarget
        term.onBuildContextMenu = onBuildContextMenu
        term.onAutoCopied = onAutoCopied
        term.onFocused = onFocused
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
        context.coordinator.lastThemeSignature = themeSignature
        context.coordinator.lastSessionID = session.id
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        let term = session.terminalView
        term.onOpenLinkTarget = onOpenLinkTarget
        term.onBuildContextMenu = onBuildContextMenu
        term.onAutoCopied = onAutoCopied
        term.onFocused = onFocused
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
        if context.coordinator.lastThemeSignature != themeSignature || context.coordinator.lastSessionID != session.id {
            session.applyTheme(AppPreferences.shared)
            context.coordinator.lastThemeSignature = themeSignature
            context.coordinator.lastSessionID = session.id
        }
    }
}

@MainActor
private final class TerminalMenuActionBox: NSObject {
    private let handler: () -> Void
    init(_ handler: @escaping () -> Void) { self.handler = handler }
    @objc func invoke(_ sender: Any?) { handler() }
}

private var terminalMenuAssociatedKey: UInt8 = 0

private extension NSMenuItem {
    @MainActor
    func bindAction(_ handler: @escaping () -> Void) {
        let box = TerminalMenuActionBox(handler)
        target = box
        action = #selector(TerminalMenuActionBox.invoke(_:))
        objc_setAssociatedObject(self, &terminalMenuAssociatedKey, box, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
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

    @State private var renamingSessionID: UUID?
    @State private var renameDraft = ""
    @State private var draggingSessionID: UUID?
    @State private var showSnippetsPopover = false
    @State private var searchQuery = ""
    @State private var searchCaseSensitive = false
    @State private var searchRegex = false
    @State private var searchNotFound = false
    @State private var autoCopyToastChars: Int?
    @State private var autoCopyToastTask: Task<Void, Never>?
    @FocusState private var searchFieldFocused: Bool

    private var themeSignature: String {
        "\(prefs.theme.rawValue)-\(Int(round(prefs.themeIntensity * 100)))-\(prefs.appearanceMode.rawValue)-\(Int(round(prefs.terminalFontSize * 10)))"
    }

    private var isTerminalSyncedWithActivePane: Bool {
        guard let termDir = terminalStore.focusedSession?.currentDirectory else { return true }
        let a = termDir.resolvingSymlinksInPath().standardizedFileURL.path
        let b = activePane.url.resolvingSymlinksInPath().standardizedFileURL.path
        return a == b
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            headerBar
            Divider()
            if model.bottomDrawerModule == .terminal, terminalStore.isSearchVisible {
                terminalSearchBar
                Divider()
            }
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
            terminalStore.onTerminalDirectoryChanged = { [weak workspace] newURL in
                guard let workspace else { return }
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: newURL.path, isDirectory: &isDir), isDir.boolValue else { return }
                if !FileService.sameDirectory(workspace.current.url, newURL) {
                    workspace.current.navigate(newURL)
                }
            }
            if model.bottomDrawerModule == .terminal {
                terminalStore.ensureInitialSession(at: activePane.url)
                terminalStore.focusedSession?.focus()
            }
            terminalStore.applyTheme(prefs)
        }
        .onChange(of: model.bottomDrawerModule) { module in
            if module == .terminal {
                terminalStore.ensureInitialSession(at: activePane.url)
                terminalStore.focusedSession?.focus()
            }
        }
        .onChange(of: terminalStore.isSearchVisible) { visible in
            if visible {
                searchNotFound = false
                DispatchQueue.main.async { searchFieldFocused = true }
            } else {
                terminalStore.focusedSession?.clearSearch()
                searchNotFound = false
                terminalStore.focusedSession?.focus()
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

    private func insertSelectedPathsIntoTerminal(_ session: TerminalSession? = nil) {
        guard let target = session ?? terminalStore.focusedSession else { return }
        let selected = model.current.selectedEntries.map(\.url)
        let urls = selected.isEmpty ? [model.current.url] : selected
        target.insertPaths(urls)
    }

    private func revealTerminalDirectoryInPane(_ session: TerminalSession? = nil) {
        guard let target = session ?? terminalStore.focusedSession else { return }
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: target.currentDirectory.path, isDirectory: &isDir), isDir.boolValue else { return }
        model.current.navigate(target.currentDirectory)
    }

    private func handleLinkTarget(_ target: TerminalLinkTarget) {
        switch target {
        case .webURL(let url):
            NSWorkspace.shared.open(url)
        case .localPath(let url):
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
            if isDir.boolValue {
                model.current.navigate(url)
            } else {
                let parent = url.deletingLastPathComponent()
                if !FileService.sameDirectory(model.current.url, parent) {
                    model.current.navigate(parent)
                }
                let standardized = url.standardizedFileURL
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    model.current.selection = [standardized]
                    model.current.scrollTarget = standardized
                }
            }
        }
    }

    private func buildContextMenu(for session: TerminalSession) -> NSMenu {
        let menu = NSMenu()
        let copyItem = NSMenuItem(title: L("复制", "Copy"), action: #selector(TerminalView.copy(_:)), keyEquivalent: "")
        copyItem.target = session.terminalView
        menu.addItem(copyItem)

        let pasteItem = NSMenuItem(title: L("粘贴（支持文件路径）", "Paste (Supports File Paths)"), action: nil, keyEquivalent: "")
        pasteItem.bindAction {
            let pb = NSPasteboard.general
            let fileURLs = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?
                .compactMap { ($0 as? NSURL).map { $0 as URL } } ?? []
            if !fileURLs.isEmpty {
                session.insertPaths(fileURLs)
            } else {
                session.terminalView.paste(self)
            }
        }
        menu.addItem(pasteItem)

        let insertSelectedItem = NSMenuItem(title: L("插入上方选中文件路径", "Insert Selected File Paths"), action: nil, keyEquivalent: "")
        insertSelectedItem.bindAction { [weak session] in
            self.insertSelectedPathsIntoTerminal(session)
        }
        menu.addItem(insertSelectedItem)

        menu.addItem(.separator())

        let findItem = NSMenuItem(title: L("在终端中查找…", "Find in Terminal…"), action: nil, keyEquivalent: "")
        findItem.bindAction {
            terminalStore.isSearchVisible = true
        }
        menu.addItem(findItem)

        let clearItem = NSMenuItem(title: L("清屏", "Clear Screen"), action: nil, keyEquivalent: "")
        clearItem.bindAction { [weak session] in
            session?.clearScreen()
        }
        menu.addItem(clearItem)

        menu.addItem(.separator())

        let revealItem = NSMenuItem(title: L("在上方栏中打开终端当前目录", "Open Terminal Folder in Active Pane"), action: nil, keyEquivalent: "")
        revealItem.bindAction { [weak session] in
            self.revealTerminalDirectoryInPane(session)
        }
        menu.addItem(revealItem)

        let cdItem = NSMenuItem(title: L("切换终端到上方当前目录", "cd to Active Pane Folder"), action: nil, keyEquivalent: "")
        cdItem.bindAction { [weak session] in
            session?.forceChangeDirectory(to: model.current.url)
        }
        menu.addItem(cdItem)

        menu.addItem(.separator())

        let newTabItem = NSMenuItem(title: L("新建终端标签页", "New Terminal Tab"), action: nil, keyEquivalent: "")
        newTabItem.bindAction {
            terminalStore.addSession(at: model.current.url)
        }
        menu.addItem(newTabItem)

        let splitItem = NSMenuItem(
            title: L("向右拆分终端", "Split Terminal Right"),
            action: nil,
            keyEquivalent: ""
        )
        splitItem.isEnabled = terminalStore.canAddSplit
        splitItem.bindAction {
            terminalStore.splitAddSession(at: model.current.url)
        }
        menu.addItem(splitItem)

        if terminalStore.isSplit {
            let unsplitItem = NSMenuItem(
                title: L("合并为单屏", "Unsplit All Terminals"),
                action: nil,
                keyEquivalent: ""
            )
            unsplitItem.bindAction {
                terminalStore.unsplitAll()
            }
            menu.addItem(unsplitItem)
        }

        if terminalStore.sessions.count > 1 {
            let closeItem = NSMenuItem(
                title: L("关闭此终端", "Close This Terminal"),
                action: nil,
                keyEquivalent: ""
            )
            closeItem.bindAction { [weak session] in
                guard let session else { return }
                terminalStore.closeSession(session.id)
            }
            menu.addItem(closeItem)
        }

        return menu
    }

    private var terminalSearchBar: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            TextField(L("在终端输出中查找…", "Find in terminal output…"), text: $searchQuery)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .focused($searchFieldFocused)
                .onSubmit {
                    runSearch(forward: true)
                }
                .onChange(of: searchQuery) { newVal in
                    if newVal.isEmpty {
                        terminalStore.focusedSession?.clearSearch()
                        searchNotFound = false
                    } else {
                        runSearch(forward: true)
                    }
                }
                .onExitCommand {
                    terminalStore.isSearchVisible = false
                }

            if searchNotFound && !searchQuery.isEmpty {
                Text(L("无匹配", "No matches"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Button {
                searchCaseSensitive.toggle()
                if !searchQuery.isEmpty { runSearch(forward: true) }
            } label: {
                Text("Aa")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(searchCaseSensitive ? Color.accentColor.opacity(0.22) : Color.clear)
                    )
                    .foregroundStyle(searchCaseSensitive ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(L("区分大小写", "Match Case"))

            Button {
                searchRegex.toggle()
                if !searchQuery.isEmpty { runSearch(forward: true) }
            } label: {
                Text(".*")
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4)
                            .fill(searchRegex ? Color.accentColor.opacity(0.22) : Color.clear)
                    )
                    .foregroundStyle(searchRegex ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(L("使用正则表达式", "Use Regular Expression"))

            Divider().frame(height: 12)

            drawerIconButton(symbol: "chevron.up", size: 10.5, weight: .semibold, tint: .secondary, disabled: searchQuery.isEmpty, tooltip: L("上一个匹配", "Previous Match")) {
                runSearch(forward: false)
            }
            drawerIconButton(symbol: "chevron.down", size: 10.5, weight: .semibold, tint: .secondary, disabled: searchQuery.isEmpty, tooltip: L("下一个匹配", "Next Match")) {
                runSearch(forward: true)
            }
            drawerIconButton(symbol: "xmark", size: 10, weight: .semibold, tint: .secondary, tooltip: L("关闭查找 (Esc)", "Close Find (Esc)")) {
                terminalStore.isSearchVisible = false
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
    }

    private func runSearch(forward: Bool) {
        guard let session = terminalStore.focusedSession else { return }
        let found = session.find(searchQuery, forward: forward, caseSensitive: searchCaseSensitive, regex: searchRegex)
        searchNotFound = !found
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

                    if prefs.pinnedTerminalActions.contains(.split) {
                        drawerIconButton(
                            symbol: "rectangle.split.2x1",
                            tint: terminalStore.isSplit ? Color.accentColor : Color.primary,
                            disabled: !terminalStore.canAddSplit,
                            tooltip: terminalStore.canAddSplit
                                ? L("向右拆分终端 (\(terminalStore.visibleSessions.count)/\(TerminalDrawerStore.maxSplitPanes))", "Split Terminal Right (\(terminalStore.visibleSessions.count)/\(TerminalDrawerStore.maxSplitPanes))")
                                : L("已达到最大并排拆分数量 (\(TerminalDrawerStore.maxSplitPanes))", "Maximum split panes reached (\(TerminalDrawerStore.maxSplitPanes))")
                        ) {
                            terminalStore.splitAddSession(at: activePane.url)
                        }

                        if terminalStore.isSplit {
                            drawerIconButton(
                                symbol: "rectangle",
                                size: 10.5,
                                tint: .secondary,
                                tooltip: L("合并为单屏（保留当前聚焦终端）", "Unsplit All (Keep Focused Terminal)")
                            ) {
                                terminalStore.unsplitAll()
                            }
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.insertPaths) {
                        drawerIconButton(
                            symbol: "text.insert",
                            disabled: terminalStore.activeSession == nil,
                            tooltip: L("插入上方选中文件路径 (⇧⌘I)", "Insert Selected File Paths (⇧⌘I)")
                        ) {
                            insertSelectedPathsIntoTerminal()
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.snippets) {
                        Button {
                            showSnippetsPopover.toggle()
                        } label: {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 10.5))
                                .foregroundStyle(showSnippetsPopover ? Color.accentColor : Color.primary)
                                .frame(width: 22, height: 20)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .disabled(terminalStore.activeSession == nil)
                        .help(L("快捷命令片段", "Command Snippets"))
                        .overlay(NativeTooltipOverlay(text: L("快捷命令片段", "Command Snippets")).allowsHitTesting(false))
                        .popover(isPresented: $showSnippetsPopover, arrowEdge: .top) {
                            TerminalSnippetsPopover(
                                prefs: prefs,
                                onRun: { snippet in
                                    terminalStore.focusedSession?.sendSnippet(snippet)
                                    showSnippetsPopover = false
                                }
                            )
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.search) {
                        drawerIconButton(
                            symbol: "magnifyingglass",
                            tint: terminalStore.isSearchVisible ? Color.accentColor : Color.primary,
                            disabled: terminalStore.activeSession == nil,
                            tooltip: L("在终端中查找 (⌘F)", "Find in Terminal (⌘F)")
                        ) {
                            terminalStore.isSearchVisible.toggle()
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.clear) {
                        drawerIconButton(
                            symbol: "eraser",
                            disabled: terminalStore.activeSession == nil,
                            tooltip: L("清空当前终端屏幕 (⌘K / Ctrl+L)", "Clear Active Terminal (⌘K / Ctrl+L)")
                        ) {
                            terminalStore.focusedSession?.clearScreen()
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.kill) {
                        drawerIconButton(
                            symbol: "trash",
                            disabled: terminalStore.activeSession == nil,
                            tooltip: L("关闭当前终端会话", "Kill Active Terminal Session")
                        ) {
                            killActiveTerminalSession()
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.syncToPane) {
                        drawerIconButton(
                            symbol: "arrow.triangle.2.circlepath",
                            tint: isTerminalSyncedWithActivePane ? .secondary : .primary,
                            disabled: terminalStore.activeSession == nil || isTerminalSyncedWithActivePane,
                            tooltip: isTerminalSyncedWithActivePane
                                ? L("终端与当前栏目录一致", "Terminal and active pane are already in the same folder")
                                : L("同步目录：立即 cd 到当前激活栏", "Sync Folder: cd to Active Pane")
                        ) {
                            terminalStore.syncActiveSession(to: activePane.url, force: true)
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.revealInPane) {
                        drawerIconButton(
                            symbol: "arrow.up.to.line",
                            tint: isTerminalSyncedWithActivePane ? .secondary : .primary,
                            disabled: terminalStore.activeSession == nil || isTerminalSyncedWithActivePane,
                            tooltip: isTerminalSyncedWithActivePane
                                ? L("终端与当前栏目录一致", "Terminal and active pane are already in the same folder")
                                : L("反向同步：在上方栏中打开终端当前目录", "Reverse Sync: Open Terminal Folder in Active Pane")
                        ) {
                            revealTerminalDirectoryInPane()
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.autoFollow) {
                        drawerIconButton(
                            symbol: terminalStore.autoFollowActivePane ? "link.circle.fill" : "link.circle",
                            size: 11.5,
                            tint: terminalStore.autoFollowActivePane ? Color.accentColor : Color.primary,
                            tooltip: terminalStore.autoFollowActivePane
                                ? L("双向自动跟随已开启：面板与终端目录实时同步", "Bidirectional Auto-Follow ON: Pane & Terminal stay in sync")
                                : L("开启双向自动跟随：面板与终端目录实时同步", "Enable Bidirectional Auto-Follow")
                        ) {
                            terminalStore.autoFollowActivePane.toggle()
                            if terminalStore.autoFollowActivePane {
                                terminalStore.syncActiveSession(to: activePane.url, force: false)
                            }
                        }
                    }

                    if prefs.pinnedTerminalActions.contains(.externalTerminal) {
                        drawerIconButton(
                            symbol: "arrow.up.forward.app",
                            tooltip: L("在外部终端中打开 (\(PreferredTerminalApp.current.displayName))", "Open in External Terminal (\(PreferredTerminalApp.current.displayName))")
                        ) {
                            model.openTerminal(at: activePane.url)
                        }
                    }

                    terminalOverflowMenu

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

    private func killActiveTerminalSession() {
        guard let active = terminalStore.focusedSession else { return }
        terminalStore.closeSession(active.id)
        if terminalStore.sessions.isEmpty {
            model.showBottomDrawer = false
            model.save()
        }
    }

    private var terminalOverflowMenu: some View {
        let unpinned = TerminalToolbarAction.allCases.filter { !prefs.pinnedTerminalActions.contains($0) }
        return Menu {
            if !unpinned.isEmpty {
                ForEach(unpinned) { action in
                    overflowActionButton(for: action)
                }
                Divider()
            }
            Menu(L("自定义固定按钮", "Customize Pinned Buttons")) {
                ForEach(TerminalToolbarAction.allCases) { action in
                    Toggle(
                        action.menuTitle,
                        isOn: Binding(
                            get: { prefs.pinnedTerminalActions.contains(action) },
                            set: { pinned in
                                if pinned {
                                    prefs.pinnedTerminalActions.insert(action)
                                } else {
                                    prefs.pinnedTerminalActions.remove(action)
                                }
                            }
                        )
                    )
                }
                Divider()
                Button(L("恢复默认按钮", "Reset Default Buttons")) {
                    prefs.pinnedTerminalActions = Set(TerminalToolbarAction.defaultPinned)
                }
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.primary)
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help(L("更多终端操作与自定义按钮", "More Terminal Actions & Customize Buttons"))
        .overlay(NativeTooltipOverlay(text: L("更多终端操作与自定义按钮", "More Terminal Actions & Customize Buttons")).allowsHitTesting(false))
        .popover(
            isPresented: Binding(
                get: { showSnippetsPopover && !prefs.pinnedTerminalActions.contains(.snippets) },
                set: { showSnippetsPopover = $0 }
            ),
            arrowEdge: .top
        ) {
            TerminalSnippetsPopover(
                prefs: prefs,
                onRun: { snippet in
                    terminalStore.focusedSession?.sendSnippet(snippet)
                    showSnippetsPopover = false
                }
            )
        }
    }

    @ViewBuilder
    private func overflowActionButton(for action: TerminalToolbarAction) -> some View {
        switch action {
        case .split:
            Button(L("向右拆分终端", "Split Terminal Right")) {
                terminalStore.splitAddSession(at: activePane.url)
            }
            .disabled(!terminalStore.canAddSplit)
            if terminalStore.isSplit {
                Button(L("合并为单屏", "Unsplit All Terminals")) {
                    terminalStore.unsplitAll()
                }
            }
        case .insertPaths:
            Button(action.menuTitle) {
                insertSelectedPathsIntoTerminal()
            }
            .disabled(terminalStore.activeSession == nil)
        case .snippets:
            Button(action.menuTitle) {
                showSnippetsPopover = true
            }
            .disabled(terminalStore.activeSession == nil)
        case .search:
            Button(action.menuTitle) {
                terminalStore.isSearchVisible.toggle()
            }
            .disabled(terminalStore.activeSession == nil)
        case .clear:
            Button(action.menuTitle) {
                terminalStore.focusedSession?.clearScreen()
            }
            .disabled(terminalStore.activeSession == nil)
        case .kill:
            Button(action.menuTitle) {
                killActiveTerminalSession()
            }
            .disabled(terminalStore.activeSession == nil)
        case .syncToPane:
            Button(action.menuTitle) {
                terminalStore.syncActiveSession(to: activePane.url, force: true)
            }
            .disabled(terminalStore.activeSession == nil || isTerminalSyncedWithActivePane)
        case .revealInPane:
            Button(action.menuTitle) {
                revealTerminalDirectoryInPane()
            }
            .disabled(terminalStore.activeSession == nil || isTerminalSyncedWithActivePane)
        case .autoFollow:
            Toggle(
                action.menuTitle,
                isOn: Binding(
                    get: { terminalStore.autoFollowActivePane },
                    set: { enabled in
                        terminalStore.autoFollowActivePane = enabled
                        if enabled {
                            terminalStore.syncActiveSession(to: activePane.url, force: false)
                        }
                    }
                )
            )
        case .externalTerminal:
            Button(L("在外部终端中打开 (\(PreferredTerminalApp.current.displayName))", "Open in External Terminal (\(PreferredTerminalApp.current.displayName))")) {
                model.openTerminal(at: activePane.url)
            }
        }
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
                .foregroundStyle(disabled ? SwiftUI.Color.secondary.opacity(0.42) : tint)
                .frame(width: 22, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .help(tooltip)
        .overlay(NativeTooltipOverlay(text: tooltip).allowsHitTesting(false))
    }

    private func terminalTabChip(session: TerminalSession, index: Int) -> some View {
        let visibleIDs = Set(terminalStore.visibleSessions.map(\.id))
        let isFocusedChip = (terminalStore.focusedSession?.id ?? terminalStore.activeSessionID) == session.id
        return TerminalTabChipView(
            session: session,
            index: index,
            isActive: isFocusedChip,
            isSplit: terminalStore.isSplit && visibleIDs.contains(session.id),
            canClose: terminalStore.sessions.count > 1,
            isRenaming: renamingSessionID == session.id,
            renameDraft: $renameDraft,
            onSelect: { terminalStore.selectSession(session.id) },
            onBeginRename: {
                renameDraft = session.displayTitle
                renamingSessionID = session.id
            },
            onCommitRename: {
                terminalStore.renameSession(session.id, customTitle: renameDraft)
                renamingSessionID = nil
                session.focus()
            },
            onCancelRename: {
                renamingSessionID = nil
                session.focus()
            },
            onClose: { terminalStore.closeSession(session.id) }
        )
        .onDrag {
            draggingSessionID = session.id
            return NSItemProvider(object: session.id.uuidString as NSString)
        }
        .onDrop(
            of: [.plainText],
            delegate: TerminalTabReorderDelegate(
                targetID: session.id,
                draggingID: $draggingSessionID,
                onMove: { fromID, toID in
                    withAnimation(.easeInOut(duration: 0.15)) {
                        terminalStore.moveSession(from: fromID, to: toID)
                    }
                }
            )
        )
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
        let visible = terminalStore.visibleSessions
        if visible.count > 1 {
            let focusedID = terminalStore.focusedSession?.id ?? visible[0].id
            HSplitView {
                ForEach(visible) { session in
                    terminalPane(for: session, isSplitMode: true, isFocused: focusedID == session.id)
                        .frame(minWidth: 40, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        } else if let primary = visible.first {
            terminalPane(for: primary, isSplitMode: false, isFocused: true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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

    private func showAutoCopyToast(charCount: Int) {
        guard prefs.terminalCopyOnSelectToast else { return }
        autoCopyToastTask?.cancel()
        autoCopyToastChars = charCount
        autoCopyToastTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 3_200_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) {
                autoCopyToastChars = nil
            }
        }
    }

    private func terminalPane(for session: TerminalSession, isSplitMode: Bool, isFocused: Bool) -> some View {
        ZStack(alignment: .bottomTrailing) {
            SwiftTermHostView(
                session: session,
                themeSignature: themeSignature,
                onOpenLinkTarget: { target in
                    handleLinkTarget(target)
                },
                onBuildContextMenu: {
                    buildContextMenu(for: session)
                },
                onAutoCopied: { count in
                    showAutoCopyToast(charCount: count)
                },
                onFocused: {
                    terminalStore.markFocused(session.id)
                }
            )
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .overlay(alignment: .top) {
                if isSplitMode {
                    Rectangle()
                        .fill(isFocused ? Color.accentColor : Color.clear)
                        .frame(height: 2)
                }
            }
            .onDrop(
                of: [.fileURL, WorkspaceModel.fileDrag, WorkspaceModel.directoryProxy],
                isTargeted: nil
            ) { providers in
                handleFileDrop(providers, into: session)
            }

            if let count = autoCopyToastChars, prefs.terminalCopyOnSelectToast {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.clipboard")
                        .font(.system(size: 10.5))
                        .foregroundStyle(Color.accentColor)
                    Text(L("已复制 \(count) 字符到剪贴板（可在设置-工具中关闭）", "Copied \(count) chars to clipboard (turn off in Settings → Tools)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Button(L("不再提示", "Don't show again")) {
                        autoCopyToastTask?.cancel()
                        autoCopyToastChars = nil
                        prefs.terminalCopyOnSelectToast = false
                    }
                    .buttonStyle(.borderless)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                )
                .padding(10)
                .transition(.opacity)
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

private struct TerminalTabChipView: View {
    @ObservedObject var session: TerminalSession
    let index: Int
    let isActive: Bool
    let isSplit: Bool
    let canClose: Bool
    let isRenaming: Bool
    @Binding var renameDraft: String
    let onSelect: () -> Void
    let onBeginRename: () -> Void
    let onCommitRename: () -> Void
    let onCancelRename: () -> Void
    let onClose: () -> Void
    @FocusState private var renameFocused: Bool
    @State private var lastTapTime: TimeInterval = 0

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "terminal.fill")
                .font(.system(size: 9.5))
                .foregroundStyle(isActive ? Color.accentColor : (isSplit ? .orange : .secondary))
            if isRenaming {
                TextField("", text: $renameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 96)
                    .focused($renameFocused)
                    .onSubmit(onCommitRename)
                    .onExitCommand(perform: onCancelRename)
                    .onAppear {
                        DispatchQueue.main.async { renameFocused = true }
                    }
            } else {
                Text(session.displayTitle)
                    .font(.system(size: 11, weight: isActive ? .semibold : .regular))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 130)
            }
            if canClose && !isRenaming {
                Button(action: onClose) {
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
        .help(
            "\(session.currentDirectory.path)\n"
            + (index <= 9 ? "⌥⌘\(index) · " : "")
            + L("双击重命名 · 拖动调整顺序", "Double-click to rename · Drag to reorder")
        )
        .onTapGesture {
            guard !isRenaming else { return }
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastTapTime <= NSEvent.doubleClickInterval {
                lastTapTime = 0
                onSelect()
                onBeginRename()
            } else {
                lastTapTime = now
                onSelect()
            }
        }
    }
}

@MainActor
private struct TerminalSnippetsPopover: View {
    @ObservedObject var prefs: AppPreferences
    let onRun: (TerminalSnippet) -> Void

    @State private var addingNew = false
    @State private var newTitle = ""
    @State private var newCommand = ""
    @State private var newAutoExecute = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L("快捷命令片段", "Command Snippets"))
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                Button {
                    addingNew.toggle()
                } label: {
                    Image(systemName: addingNew ? "minus.circle" : "plus.circle")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help(L("添加自定义命令", "Add Custom Snippet"))
            }

            if addingNew {
                VStack(alignment: .leading, spacing: 6) {
                    TextField(L("名称（如：启动服务）", "Title (e.g. Start Dev)"), text: $newTitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5))
                    TextField(L("命令（如：npm run dev）", "Command (e.g. npm run dev)"), text: $newCommand)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.5, design: .monospaced))
                    HStack {
                        Toggle(L("点击后立即回车执行", "Auto-run on click"), isOn: $newAutoExecute)
                            .toggleStyle(.checkbox)
                            .font(.system(size: 11))
                        Spacer()
                        Button(L("保存", "Save")) {
                            let cmd = newCommand.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard !cmd.isEmpty else { return }
                            let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            prefs.terminalSnippets.append(
                                TerminalSnippet(
                                    title: title.isEmpty ? cmd : title,
                                    command: cmd,
                                    autoExecute: newAutoExecute
                                )
                            )
                            newTitle = ""
                            newCommand = ""
                            addingNew = false
                        }
                        .controlSize(.small)
                        .buttonStyle(.borderedProminent)
                        .disabled(newCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(8)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
            }

            Divider()

            if prefs.terminalSnippets.isEmpty {
                Text(L("暂无快捷命令", "No snippets yet"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(prefs.terminalSnippets) { snippet in
                            HStack(spacing: 6) {
                                Button {
                                    onRun(snippet)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 4) {
                                            Text(snippet.title)
                                                .font(.system(size: 11.5, weight: .medium))
                                                .foregroundStyle(.primary)
                                            if !snippet.autoExecute {
                                                Text(L("仅输入", "Insert"))
                                                    .font(.system(size: 9))
                                                    .padding(.horizontal, 4)
                                                    .padding(.vertical, 1)
                                                    .background(Color.secondary.opacity(0.15), in: Capsule())
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Text(snippet.command)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                                    .padding(.horizontal, 6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                Button {
                                    prefs.terminalSnippets.removeAll { $0.id == snippet.id }
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.borderless)
                                .help(L("删除", "Delete"))
                            }
                            .background(Color.primary.opacity(0.03), in: RoundedRectangle(cornerRadius: 5))
                        }
                    }
                }
                .frame(maxHeight: 220)
            }

            Divider()
            HStack {
                Button(L("恢复默认命令", "Reset Defaults")) {
                    prefs.terminalSnippets = TerminalSnippet.defaults
                }
                .buttonStyle(.borderless)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                Spacer()
                Text(L("点击即发送至当前终端", "Click to send to active terminal"))
                    .font(.system(size: 10))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(10)
        .frame(width: 320)
    }
}

private struct TerminalTabReorderDelegate: DropDelegate {
    let targetID: UUID
    @Binding var draggingID: UUID?
    let onMove: (UUID, UUID) -> Void

    func dropEntered(info: DropInfo) {
        guard let sourceID = draggingID, sourceID != targetID else { return }
        onMove(sourceID, targetID)
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        draggingID = nil
        return true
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
