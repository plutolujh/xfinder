# xfinder for macOS

[English] · [简体中文](README.zh-CN.md)

xfinder is a zero-dependency, native macOS file workspace built with SwiftUI and AppKit. Combining Finder's native browsing ergonomics with ForkLift-class multi-pane power tools, it lets you work across multiple panes and tabs with real-time Git status, disk space analysis, archive inspection, and batch workflows.

## Screenshots

![xfinder multi-pane workspace](https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/xfinder_panel.png)

## Key Features

- **Multi-Pane & Per-Pane Tabs**: Unlimited side-by-side (`HSplitView`) or stacked (`VSplitView`) panes, per-pane tabs (`⌘T` / `⇧⌘W` / `⌃Tab`), right-click **Open in New Tab** across all views and the sidebar, and **Named Workspace Presets** for one-click layout switching.
- **Four Native View Modes**:
  - **Icon (`⌘1`)** with `QLThumbnailGenerator` previews and spring-loaded folder drag-and-drop.
  - **List (`⌘2`)** backed by virtualized AppKit `NSOutlineView` with inline folder expansion, customizable columns, and async `.app` bundle size calculation.
  - **Column (`⌘3`)** Miller-column browser with an integrated preview column.
  - **Gallery (`⌘4`)** high-resolution preview stage with a synchronized horizontal filmstrip.
- **Power Workflows**:
  - **Sync Browsing (`⇧⌘S`)**: Mirror navigation across two panes automatically.
  - **Drop Stack (`⌥⌘D`)**: Persistent staging tray to gather files from different directories, then copy, move, or ZIP in one step.
  - **Quick Open (`⌘K` / `⇧⌘O`)**: Fuzzy-search favorites, recents, open tabs, workspace presets, and commands.
  - **Activity Log (`⌥⌘A`)**: Live operation history for transfers, syncs, renames, archives, and deletions.
  - **Directory Space Analyzer (`⇧⌘U`)**: Interactive drill-down disk usage breakdown with proportional bars, jump-to-folder, and direct Move to Trash.
  - **Archive Browser**: Read-only browsing and safe single-file extraction (no silent overwrites, Zip-Slip protected) for `.zip`, `.tar`, `.tgz`, `.tar.gz`, `.tar.bz2`, and `.tar.xz`.
- **Safe File Operations & Developer Tools**:
  - **Undo / Redo (`⌘Z` / `⇧⌘Z`)** for rename, batch rename, move, create, duplicate, symlink, and Trash (plus Put Back & Empty Trash banner in `~/.Trash`).
  - **Batch Rename**: Replace/Regex, Add Text, and Numbered Format with live conflict preview and collision-safe two-phase execution.
  - **Directory Comparison & Sync**: Compare two panes by size, timestamp, or SHA-256 content hash, with Left→Right, Right→Left, and Bidirectional sync.
  - **Live Git Status Pill**: Automatic branch, ahead/behind, and staged/unstaged/untracked status in the status bar with quick actions.
  - **Spotlight Scoped Search (`mdfind -onlyin`)**: Filename and content search with local fallback, plus type-ahead jump.
  - **Native macOS Integration**: Finder tags with color swatches, `/Applications` + `/System/Applications` virtual merge, Quick Look (`Space`), Inspector (`⌘I` with folder metrics, POSIX permissions, lock toggle, SHA-256), and drag-reorderable sidebar favorites & groups.

## 📖 Book

**《Swift 入门与最佳实践 —— 以 xfinder 为例》** — a hands-on Swift book that uses this codebase as its running example.

18 chapters covering the Swift language, concurrency, SwiftUI/AppKit interop, and engineering practice. Every code excerpt is quoted from this repository with an exact `file:line` reference, and every "anti-pattern" is a real, verified defect in this codebase.

Read it online: **[book/README.md](book/README.md)** (中文)

## Requirements

- macOS 13 or later
- Xcode 15 or Command Line Tools with Swift 5.9 or later

## Build

```bash
cd macos
bash scripts/make-app.sh
```

The script builds Release and packages `macos/xfinder.app` with an ad-hoc signature. Pass `--bump-version` to increment `CFBundleVersion` for a new build. On first launch, Control-click the app and choose **Open** if macOS asks for confirmation.

See [macos/README.md](macos/README.md) for detailed usage and the full keyboard shortcut reference.

## Tests

```bash
cd macos
swift test
```

## License

xfinder is available under the [MIT License](LICENSE).
