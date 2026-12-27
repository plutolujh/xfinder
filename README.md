<div align="center">

# xfinder

**A 3.1 MB native macOS file workspace built to rival Finder, ForkLift 4, and Path Finder — open source & free.**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)](https://github.com/plutolujh/xfinder/releases)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Download ~3.1 MB](https://img.shields.io/badge/Download-~3.1%20MB-2EA043)](https://github.com/plutolujh/xfinder/releases/latest)
[![Tests 98/98](https://img.shields.io/badge/Tests-98%20passing-2EA043)](macos/Tests)
[![Latest Release](https://img.shields.io/github/v/release/plutolujh/xfinder?color=0969DA)](https://github.com/plutolujh/xfinder/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**English** · [简体中文](README.zh-CN.md)

[Download Latest](https://github.com/plutolujh/xfinder/releases/latest) · [Highlights](#highlights) · [Comparison](#why-xfinder) · [All Features](#features) · [Shortcuts](#keyboard-shortcuts) · [Install](#installation--build)

</div>

---

<p align="center">
  <img src="https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/main_layout.png" alt="xfinder multi-pane macOS workspace with Warm Paper theme, Column View, Inspector, and Bottom Terminal Drawer" width="100%" />
</p>

> **xfinder** brings together the native speed and muscle memory of **macOS Finder**, the multi-pane themes and file-power workflows of **ForkLift 4**, and the integrated bottom terminal drawer of **Path Finder & VS Code** — crafted in native **SwiftUI + AppKit** (~3.1 MB zipped, ~7.3 MB app bundle).

---

## Highlights

### 1. Unlimited Multi-Pane Workspace + Native macOS Ergonomics
- Open as many **side-by-side** or **stacked** panes as you need, each with independent tabs (`⌘T` / `⌘W` / `⇧⌘T` Reopen Closed Tab) and **Named Workspace Presets**.
- Built on native **`NavigationSplitView`** (full-height Liquid Glass sidebar) + **customizable single-row toolbar** + virtualized AppKit **`NSOutlineView`** for 60fps scrolling.
- True Finder muscle memory: `⌘↓`/`⌘O` enter folder, `⌘↑` parent, `→`/`←` inline expand, `⌘C` + `⌥⌘V` Move Item Here, List View subfolder `⌘V` paste, native Trash sound effects, and drag-and-drop straight into WeChat / Slack / Mail.

### 2. VS Code & Path Finder Style Bottom Drawer (`⌃\``)
- Toggle a resizable bottom drawer directly from the toolbar or with **`⌃\``** — switchable between **Built-in PTY Terminal**, **Full-Area Drop Stack**, and **Activity Log**.
- **Real Full PTY Terminal (`SwiftTerm`)**: Runs your login shell (`/bin/zsh`) with full VT100/xterm-256 support (`vim`, `htop`, `less`, true color), **multi-tab & side-by-side split terminals**, auto-focus, auto-close on `exit`, and persistent maximize/restore height.
- **Zero-Config Smart Completion**: Case-insensitive `Tab` menu completion, `↑`/`↓` prefix history search, and instant C-speed inline gray history ghost autosuggestions (`→` / `Ctrl+E` to accept) — without touching your `~/.zshrc`.
- **Tight File-Workspace Sync**: One-click `cd` to the active pane, optional **Auto-Follow Active Folder**, **`⌘V` file path paste**, and **drag-and-drop files onto the terminal** to insert safely escaped POSIX paths.

### 3. 8 ForkLift-Inspired Themes + Live Color Depth Slider (`⌘,`)
- Modern macOS **Settings (`⌘,`)** with live search across 6 sections (*General, Appearance, View, Tools, Shortcuts, System*).
- Switch live between **System Native (Liquid Glass)**, **Bluerange**, **Dracula**, **Commander**, **Sand**, **Warm Paper**, **Polar Night**, and **Tokyo Night**, and fine-tune warmth/depth with a real-time **Theme Color Depth** slider covering the toolbar, sidebar, path bar, list rows, inspector, drop stack, status bar, and embedded terminal.

### 4. APFS-Accurate Disk Usage Analyzer (`⇧⌘U`) & 3-Stage Duplicate Finder (`⌥⌘F`)

<p align="center">
  <img src="https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/diskusageanalyzer.png" alt="xfinder Disk Usage Analyzer with interactive ring chart" width="88%" />
</p>

- **Disk Usage Analyzer (`⇧⌘U`)**: Interactive SwiftUI donut/ring chart + proportional breakdown with drill-down, reveal, and direct Move to Trash. Accurately handles macOS APFS by skipping virtual loopback mounts (`/.nofollow`, `/System/Volumes`, `/Volumes`), deduplicating hard links, and using `min(allocated, logical)` so un-downloaded iCloud files and sparse Docker/VM images never inflate totals.
- **3-Stage Duplicate Finder (`⌥⌘F`)**: Finds exact duplicates in seconds (size buckets → 4 KB partial hash → full SHA-256) with one-click **Keep Newest / Keep Oldest** and undoable Move to Trash.

### 5. Magic Clipboard Paste, Live Inspector & Developer Integrations
- **Magic Clipboard Paste (`⌘V`)**: Paste a copied screenshot directly as a timestamped `.png`, or paste clipboard text auto-detected as `.json`, `.md`, or `.txt` (undoable with `⌘Z`).
- **Live Inspector Preview & Quick-Edit (`⌘I`)**: Instant code/text preview with inline **`⌘S` editing**, image pixel dimensions, `PDFKit`, `AVKit`, and an `MD5` / `SHA-1` / `SHA-256` / `SHA-512` checksum verifier.
- **Code Editor & Terminal Integration**: Right-click **Open in VS Code / Cursor / Antigravity / Zed / Sublime / Xcode**, external terminal (`⌃⌘T`: Terminal / iTerm2 / Warp / Ghostty), live **Git Status Pill**, and **Wildcard Spotlight Search** (`*.mp3`, `a?c`).

### 6. One-Click In-App Auto-Update & JSON Config Backup
- Check for updates manually or silently on launch; click **Update & Restart** to stream the GitHub Release `.zip`, verify Bundle ID & strict `codesign`, atomically swap `xfinder.app` with rollback protection, and relaunch.
- Export/import all preferences as JSON and inspect live **Full Disk Access** status right inside **Settings → System**.

---

## Why xfinder?

| Capability | xfinder | macOS Finder | ForkLift 4 | Path Finder |
|---|:---:|:---:|:---:|:---:|
| Native SwiftUI + virtualized AppKit `NSOutlineView` | **Yes** | Yes | Yes | Yes |
| Unlimited Multi-Pane (Horizontal / Vertical) & Per-Pane Tabs | **Yes** | Tabs only | Dual pane | Dual pane |
| **VS Code Style Bottom Drawer (`⌃\``)** (Multi-Tab/Split PTY Terminal + Full Drop Stack) | **Yes** | No | No | Single |
| **8 ForkLift-Style Themes + Live Color Depth Slider** | **Yes** | No | Yes | Partial |
| **APFS-Accurate Disk Usage Ring Chart (`⇧⌘U`) & Duplicate Finder (`⌥⌘F`)** | **Yes** | No | No | No |
| **Magic Clipboard Paste (`⌘V`)** (Screenshot → `.png`, Text → `.json`/`.md`/`.txt`) | **Yes** | No | No | No |
| **Live Inspector Preview, Quick-Edit (`⌘S`) & Multi-Hash Verifier** | **Yes** | Basic | Yes | Yes |
| **Finder Tags Full Sync & Inline All Tags Manager** | **Yes** | Yes | Partial | Yes |
| **Archive Browser & Password-Protected ZIP** (`.zip` / `.tar.*`) | **Yes** | Unencrypted | Yes | Yes |
| **Code Editor & External Terminal Integration** + **Live Git Pill** | **Yes** | No | Partial | Partial |
| **One-Click In-App Auto-Update** & **JSON Settings Backup** | **Yes** | macOS | Yes | Yes |
| Bilingual UI (English / 简体中文) & Open Source (MIT) | **Free / MIT** | Built-in | Paid | Subscription |

---

## Features

### Multi-Pane Browsing & Four Native Views
- **Four Views**: **Icon (`⌘1`)** (`24–256 pt` zoom, `QLThumbnailGenerator`, spring-loaded drop), **List (`⌘2`)** (`NSOutlineView`, `14–48 pt` zoom, customizable columns, optional **Calculate All Folder Sizes** `⌘J`), **Column (`⌘3`)** (Miller columns + preview), and **Gallery (`⌘4`)** (high-res stage + filmstrip).
- **Dynamic Breadcrumb Path Bar**: Collapses leading segments only when narrow; click any `>` for a searchable sibling-folder popover; edit paths with `↑`/`↓`/`Tab`/`Return` keyboard autocomplete.
- **Sync Browsing (`⇧⌘S`) & Directory Comparison**: Mirror navigation across panes, or compare & sync folders by size, timestamp, or SHA-256 content hash.

### Pro File Tools
- **Full-Area Drop Stack**: Drag files from multiple folders into the bottom drawer's dashed Drop Stack canvas, then Copy, Move, or Compress together.
- **Multi-Dimensional Quick Filter Chips & Wildcard Search**: Combine type chips (*Folders, Images, Docs/PDF, Archives, Code/Text, Media*) with `> 100 MB` and *Last 7 Days*, or search with `*` / `?` wildcards (`*.mp3`, `img_0?.png`).
- **New File From Templates & Batch Rename**: Create `.md`, `.json`, `.txt`, executable `.sh` (`0755`), `.swift`, `.py` from templates; two-phase safe regex/prefix/suffix/numbered batch rename.
- **Full Undo / Redo (`⌘Z` / `⇧⌘Z`)**: Covers rename, batch rename, move, create, duplicate, symlink, and Trash (plus **Put Back** & **Empty Trash** inside `~/.Trash`).

---

## Keyboard Shortcuts

| Category | Shortcuts | Action |
|---|---|---|
| **Navigation** | `⌘K` / `⇧⌘O` · `⌘L` / `⇧⌘G` | Quick Open · Edit Path / Go to Folder |
| | `⌘↓` / `⌘O` · `⌘↑` · `⌘[` / `⌘]` · `→` / `←` | Enter Folder / Open · Enclosing Folder · Back / Forward · Expand / Collapse |
| | `⇧⌘H` · `⇧⌘D` · `⇧⌘A` · `⌥⌘L` | Go to Home · Desktop · Applications · Downloads |
| **Files** | `Space` · `Return` / `F2` | Quick Look · Rename (Batch Rename on multi-select) |
| | `⌘C` / `⌘V` / `⌥⌘V` · `⌘D` | Copy / Paste / Move Item Here · Duplicate |
| | `⌘Z` / `⇧⌘Z` · `⌘⌫` | Undo / Redo · Move to Trash |
| **Panes & Tabs** | `⌘T` / `⌘W` / `⇧⌘T` · `⌃Tab` | New / Close / Reopen Closed Tab · Next Tab |
| | `⌥⌘=` / `⌥⌘−` · `⌃⌘←` / `⌃⌘→` | Add / Close Pane · Focus Left / Right Pane |
| | `⇧⌘→` / `⌥⇧⌘→` · `⇧⌘S` | Copy / Move to Other Pane · Toggle Sync Browsing |
| **Views & Tools** | `⌘1` `⌘2` `⌘3` `⌘4` · `⌘I` · `⌘J` | Icon / List / Column / Gallery · Right Panel (Inspector / Clipboard / Drop Stack) · View Options |
| | `⌃⌘T` · `⌘,` · `⇧⌘U` · `⌥⌘F` | External Terminal · Settings · Disk Usage · Duplicate Finder |
| | `⌥⌘D` · `⌥⌘A` · `⇧⌘.` | Drop Stack · Activity Log · Toggle Hidden Files |
| **Terminal** | `⌃\`` · `⌥⌘1`–`⌥⌘9` | Toggle Bottom Terminal · Switch Terminal Tab 1–9 |
| | `⌘K` · `⌘F` · `⌘+` / `⌘-` / `⌘0` | Clear Terminal · Find in Terminal · Zoom Font In / Out / Reset |
| | `⇧⌘I` · `→` / `Ctrl+E` · `⌘+Click` | Insert Selected Paths · Accept History Hint · Open Path / URL |
| **Clipboard** | `⌃⌘V` · `↑` / `↓` · `Return` · `⌘S` | Open Clipboard & Search (incl. OCR) · Navigate · Copy · Save Card to Folder |

> Full searchable reference available in-app via **Settings → Shortcuts (`⌘,`)** or **Help → xfinder Shortcuts**.

---

## Architecture

- **Native SwiftUI + AppKit Hybrid**: SwiftUI drives declarative workspace chrome, `NavigationSplitView`, Settings, sheets, and inspector previews; AppKit `NSOutlineView` powers virtualized 60fps list browsing and native drag-and-drop.
- **Minimal Dependency Footprint**: Built on Apple system frameworks (`SwiftUI`, `AppKit`, `QuickLookThumbnailing`, `QuickLookUI`, `PDFKit`, `AVKit`, `ImageIO`, `CryptoKit`, `UniformTypeIdentifiers`, `SQLite3`) plus MIT-licensed [`SwiftTerm`](https://github.com/migueldeicaza/SwiftTerm) for full VT100/xterm-256 terminal emulation, dead-stripped & symbol-stripped down to a ~7.3 MB app bundle (~3.1 MB zipped).
- **Responsive Concurrency**: Directory enumeration, folder size calculation, Spotlight queries, Git status, and 3-stage duplicate hashing run off the main actor with structured task cancellation.
- **Verified Engineering**: **98 XCTest unit tests across 13 test suites** covering file transfers, undo/redo, batch rename, path-bar layout, Finder parity, Finder tags sync, APFS disk usage accuracy, preferences JSON backup, auto-updater decoding, terminal quoting & link resolution, clipboard history & privacy filtering, archive safety, duplicate scanning, and localization.

---

## Companion Book

**《Swift 入门与最佳实践 —— 以 xfinder 为例》** — an 18-chapter hands-on Swift engineering book built directly around this codebase. Every snippet cites an exact `file:line` in this repository, and every anti-pattern is a real defect discovered and fixed during development.

Read online (中文): **[book/README.md](book/README.md)**

---

## Installation & Build

### Download Prebuilt App
1. Download the latest `xfinder-*-macos-arm64.zip` from **[GitHub Releases](https://github.com/plutolujh/xfinder/releases/latest)** (Apple Silicon M1–M5, macOS 13+).
2. Unzip and drag `xfinder.app` into `/Applications`.
3. Future updates can be installed in one click via **Settings (`⌘,`) → General → Update & Restart**.

#### First-Launch & Installation Troubleshooting

- **"xfinder is damaged and can't be opened" or "Apple could not verify xfinder"**
  Because prebuilt releases are currently **ad-hoc signed** (not notarized with a paid Apple Developer ID), macOS Gatekeeper attaches a `com.apple.quarantine` flag to downloads from browsers or messengers. Fix it once with either option:
  - **Terminal (recommended, works on all macOS versions including macOS 15+ / 26+)**:
    ```bash
    xattr -cr /Applications/xfinder.app
    ```
    Then open `xfinder.app` normally.
  - **System Settings**: Double-click `xfinder.app` once (dismiss the warning), then open **System Settings → Privacy & Security**, scroll to the bottom, and click **Open Anyway** next to `xfinder`.
- **Full Finder Tags ("All Tags") not showing / Protected folders inaccessible**
  Open **Settings (`⌘,`) → System → Full Disk Access → Open Settings…** and enable `xfinder`. *(Note: after upgrading to a new ad-hoc signed build, toggle `xfinder` OFF and back ON in Full Disk Access to refresh macOS TCC permissions.)*
- **Using an Intel Mac (`x86_64`)?**
  Prebuilt zips target Apple Silicon (`arm64`). On Intel Macs, build natively from source using the steps below.

### Build from Source

Requires **macOS 13+** and **Xcode 15+ / Swift 5.9+**.

```bash
cd macos
bash scripts/make-app.sh
```

Pass `--bump-version` to increment `CFBundleVersion`.

### Run Tests

```bash
cd macos
swift test
```

---

## License

Released under the [MIT License](LICENSE).
