<div align="center">

# xfinder

**The lightweight, native macOS file workspace built to surpass Finder, ForkLift, and Path Finder.**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)](https://github.com/plutolujh/xfinder/releases)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Compact Native Binary](https://img.shields.io/badge/Download-~3.1%20MB-2EA043)](https://github.com/plutolujh/xfinder/releases/latest)
[![Latest Release](https://img.shields.io/github/v/release/plutolujh/xfinder?color=0969DA)](https://github.com/plutolujh/xfinder/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**English** · [简体中文](README.zh-CN.md)

[Download Latest](https://github.com/plutolujh/xfinder/releases/latest) · [Why xfinder?](#why-xfinder) · [Features](#features) · [Shortcuts](#keyboard-shortcuts) · [Architecture](#architecture) · [Build](#installation--build)

</div>

---

<p align="center">
  <img src="https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/xfinder_panel.png" alt="xfinder multi-pane macOS workspace" width="100%" />
</p>

> **xfinder** pairs the native speed and muscle memory of macOS **Finder** with the multi-pane power workflows of **ForkLift 4** and the bottom terminal drawer of **Path Finder / VS Code** — written in **SwiftUI + AppKit** (~3.1 MB zipped, ~7.2 MB app bundle) with `SwiftTerm` as its sole lightweight MIT dependency.

---

## Why xfinder?

| Capability | xfinder | macOS Finder | ForkLift 4 |
|---|:---:|:---:|:---:|
| Native SwiftUI `NavigationSplitView` + virtualized AppKit `NSOutlineView` | **Yes** | Yes | Yes |
| Unlimited Multi-Pane (Horizontal / Vertical Split) & Per-Pane Tabs | **Yes** | Tabs only | Dual pane |
| **VS Code / Path Finder Style Bottom Drawer (`⌃\``)** (Multi-tab & split PTY Terminal, Drop Stack, Activity Log) | **Yes** | No | No |
| **8 ForkLift-Style Themes + Live Color Depth Slider** (`Bluerange`, `Dracula`, `Commander`, `Sand`, `Warm Paper`, `Polar Night`, `Tokyo Night`, `System Native`) | **Yes** | No | Yes |
| **Settings Window (`⌘,`) with Live Search, JSON Backup & One-Click Auto-Update** | **Yes** | Basic | Yes |
| **Finder Tags Full Sync & Inline All Tags Manager** (Master–Detail + Spotlight) | **Yes** | Yes | Partial |
| **Live Inspector Preview & Quick-Edit** (Code/Edit `⌘S`, Image px, `PDFKit`, `AVKit`) | **Yes** | Basic thumbnail | Yes |
| **Magic Clipboard Paste (`⌘V`)** (Save copied screenshots/JSON/text as files; paste file paths into Terminal) | **Yes** | No | No |
| **3-Stage Duplicate File Finder** (Size → 4 KB Hash → Full SHA-256) | **Yes** | No | No |
| **Multi-Dimensional Quick Filter Chips** & **Wildcard Search (`*`, `?`)** | **Yes** | Partial | Text only |
| **Directory Space Analyzer** (`⇧⌘U`) with Interactive Ring Chart & Trash | **Yes** | No | No |
| **Archive Browser & Password-Protected ZIP** (`.zip` / `.tar.*`, optional `.DS_Store` exclusion) | **Yes** | Unencrypted only | Yes |
| **Preferred Code Editor & External Terminal Integration** (VS Code / Cursor / Antigravity / Zed / Ghostty / Warp / iTerm2) | **Yes** | No | Partial |
| **Directory Comparison & Sync** (Size / Mtime / SHA-256) & **Batch Rename** | **Yes** | Basic | Yes |
| **Finder-Parity Ergonomics** (`⌥⌘V`, List View subfolder `⌘V`, `→`/`←`, `⌘W`, `⌘⌫`, Drag to WeChat) | **Yes** | Yes | Partial |
| Bilingual UI (English / 简体中文) & Open Source (MIT) | **Yes** | Built-in | Paid |

---

## Features

### 1. Multi-Pane Workspace, Native Toolbar & Four Views
- **Flexible Panes & Tabs**: Unlimited side-by-side (`HSplitView`) or stacked (`VSplitView`) panes, per-pane tabs (`⌘T` / `⌘W` / `⌃Tab`) with **Reopen Closed Tab (`⇧⌘T`)**, right-click **Open in New Tab** everywhere, and **Named Workspace Presets** for one-click layout recall.
- **Native macOS `NavigationSplitView` & Customizable Toolbar**: Full-height Liquid Glass sidebar, unified single-row customizable toolbar (*Customize Toolbar…*, *Icon & Text*, *Icon Only*), shared `< >` navigation controls, and native titlebar double-click to zoom/minimize.
- **Four Native View Modes**:
  - **Icon (`⌘1`)** — `QLThumbnailGenerator` previews, `24–256 pt` continuous zoom, and spring-loaded folder drag-and-drop.
  - **List (`⌘2`)** — Virtualized AppKit `NSOutlineView` with `14–48 pt` real-time icon scaling, inline `→`/`←` folder expansion, subfolder-aware `⌘V` / `⌥⌘V` paste, customizable columns, async `.app` bundle sizes, and **Calculate All Folder Sizes** (`⌘J`).
  - **Column (`⌘3`)** — Miller-column browser with an integrated preview column.
  - **Gallery (`⌘4`)** — High-resolution preview stage synced with a horizontal filmstrip.
- **Dynamic Breadcrumb Path Bar (`>`)**: Dynamically collapses leading segments only when space runs out, offers searchable sibling-folder popovers on every `>`, and supports keyboard-navigable (`↑` / `↓` / `Tab` / `Return`) path autocomplete.

### 2. VS Code & Path Finder Style Bottom Drawer (`⌃\``)
- **Built-in Full PTY Terminal (`SwiftTerm`)**: Runs your real login shell (`/bin/zsh`) with full VT100/xterm-256 support (`vim`, `htop`, `less`, true color).
- **Multi-Tab & Split Sessions**: Open multiple terminal tabs (`+`), split two terminals side-by-side inside the drawer, auto-focus on open/new tab, and auto-close tabs (or the drawer on the last session) when you type `exit`.
- **Smart Completion & Autosuggestions**: Case-insensitive `Tab` completion with arrow-key menu selection, `↑`/`↓` prefix history search, and inline gray history ghost suggestions (`→` / `Ctrl+E` to accept) — without modifying your `~/.zshrc`.
- **Pane Sync & File Path Paste**: One-click `cd` sync to the active pane, optional **Auto-Follow Active Folder**, `⌘V` to paste shell-escaped paths of copied files/folders, drag-and-drop files onto the terminal, and **Open in External Terminal**.
- **Switchable Modules**: Switch the bottom drawer between **Terminal**, **Drop Stack**, and **Activity Log**, and configure the default module in **Settings → Tools**.

### 3. Settings (`⌘,`), Themes & One-Click Auto-Update
- **Modern Settings Window (`⌘,`)**: Left category rail with live search across 6 sections — **General**, **Appearance**, **View**, **Tools**, **Shortcuts**, and **System**.
- **8 ForkLift-Inspired Themes + Color Depth Slider**: **System Native (Liquid Glass)**, **Bluerange**, **Dracula**, **Commander**, **Sand**, **Warm Paper**, **Polar Night**, and **Tokyo Night** — with a live **Theme Color Depth** slider that tints the toolbar, sidebar, path bar, list rows (including themed alternating stripes), column/gallery views, inspector, drop stack, status bar, and embedded terminal.
- **One-Click In-App Auto-Updater**: Checks GitHub Releases (silently at launch or manually), streams download progress, extracts with `ditto`, verifies Bundle ID & strict `codesign`, atomically replaces `xfinder.app` with `.bak` rollback safety, and relaunches automatically.
- **Backup & Diagnostics**: Export/import all preferences as JSON, inspect live **Full Disk Access** status with one-click System Settings jump, and reset to defaults.

### 4. Built-in Pro Tools & Finder Parity
- **Finder Tags Full Sync & Inline All Tags Manager**: Syncs with macOS Finder's tag library (via Full Disk Access + Spotlight), renders crisp 2x Retina color dots in rows and context menus, and provides an inline **All Tags** Master–Detail view with sortable/resizable columns.
- **Magic Clipboard Paste (`⌘V`)**: Paste screenshots/images directly as timestamped `.png` files, or copied text as auto-detected `.json`, `.md`, or `.txt` files (all undoable with `⌘Z`).
- **Live Inspector Preview, Quick-Edit & Checksum Verifier (`⌘I`)**: Inline preview & editing (`⌘S`) for text/code/JSON/Markdown (with configurable default word wrap), image dimensions, `PDFKit`, `AVKit`, and `MD5`/`SHA-1`/`SHA-256`/`SHA-512` hash verification.
- **3-Stage Duplicate File Finder (`⌥⌘F`)** & **Directory Space Analyzer (`⇧⌘U`)**: Fast exact duplicate detection (Size → 4 KB Hash → SHA-256) and interactive ring-chart disk usage drill-down.
- **Archive Browser & Encrypted ZIP**: Inspect `.zip` / `.tar.*` with Zip-Slip-safe single-file extraction, create password-protected ZIPs, and optionally exclude `.DS_Store` / `__MACOSX`.
- **Developer Integrations**: Right-click **Open in `<Editor>`** (VS Code, Cursor, Antigravity, Zed, Sublime Text, Xcode, TextEdit), external terminal (`⌃⌘T`: Terminal, iTerm2, Warp, Ghostty), live **Git Status Pill**, **Wildcard Spotlight Search** (`*.mp3`, `a?c`), **Sync Browsing (`⇧⌘S`)**, **Directory Comparison**, **Batch Rename**, and **Full Undo / Redo (`⌘Z` / `⇧⌘Z`)**.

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
| **Views & Tools** | `⌘1` `⌘2` `⌘3` `⌘4` · `⌘I` · `⌘J` | Icon / List / Column / Gallery · Inspector · View Options |
| | `⌃\`` · `⌃⌘T` · `⌘,` | Toggle Bottom Drawer (Terminal) · External Terminal · Settings |
| | `⇧⌘U` · `⌥⌘F` · `⌥⌘D` · `⌥⌘A` | Disk Usage · Duplicate Finder · Drop Stack · Activity Log |

> Full searchable reference available in-app via **Settings → Shortcuts (`⌘,`)** or **Help → xfinder Shortcuts**.

---

## Architecture

- **Native SwiftUI + AppKit Hybrid**: SwiftUI drives declarative workspace chrome, `NavigationSplitView`, Settings, sheets, and inspector previews; AppKit `NSOutlineView` powers virtualized 60fps list browsing and native drag-and-drop.
- **Minimal Dependency Footprint**: Built on Apple system frameworks (`SwiftUI`, `AppKit`, `QuickLookThumbnailing`, `QuickLookUI`, `PDFKit`, `AVKit`, `ImageIO`, `CryptoKit`, `UniformTypeIdentifiers`, `SQLite3`) plus MIT-licensed [`SwiftTerm`](https://github.com/migueldeicaza/SwiftTerm) for full VT100/xterm-256 terminal emulation, dead-stripped & symbol-stripped down to a ~7.2 MB app bundle (~3.1 MB zipped).
- **Responsive Concurrency**: Directory enumeration, folder size calculation, Spotlight queries, Git status, and 3-stage duplicate hashing run off the main actor with structured task cancellation.
- **Verified Engineering**: **88 XCTest unit tests across 12 test suites** covering file transfers, undo/redo, batch rename, path-bar layout, Finder parity, Finder tags sync, preferences JSON backup, auto-updater decoding, terminal quoting, archive safety, duplicate scanning, and localization.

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
