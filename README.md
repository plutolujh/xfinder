<div align="center">

# xfinder

**The zero-dependency, native macOS file workspace built to surpass Finder and ForkLift.**

[![macOS 13+](https://img.shields.io/badge/macOS-13%2B-000000?logo=apple&logoColor=white)](https://github.com/plutolujh/xfinder/releases)
[![Swift 5.9](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)](https://swift.org)
[![Zero Dependencies](https://img.shields.io/badge/Dependencies-0-2EA043)](macos/Package.swift)
[![Latest Release](https://img.shields.io/github/v/release/plutolujh/xfinder?color=0969DA)](https://github.com/plutolujh/xfinder/releases/latest)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

**English** · [简体中文](README.zh-CN.md)

[Download Latest](https://github.com/plutolujh/xfinder/releases/latest) · [Why xfinder?](#why-xfinder) · [Features](#features) · [Shortcuts](#keyboard-shortcuts) · [Architecture](#architecture) · [Build](#build-from-source)

</div>

---

<p align="center">
  <img src="https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/xfinder_panel.png" alt="xfinder multi-pane macOS workspace" width="100%" />
</p>

> **xfinder** pairs the native speed and muscle memory of macOS **Finder** with the multi-pane power workflows of **ForkLift 4** — written from scratch in pure **SwiftUI + AppKit** using only public Apple frameworks, with **zero third-party dependencies** and a ~2 MB binary.

---

## Why xfinder?

| Capability | xfinder | macOS Finder | ForkLift 4 |
|---|:---:|:---:|:---:|
| Native SwiftUI + virtualized AppKit `NSOutlineView` | **Yes** | Yes | Yes |
| Unlimited Multi-Pane (Horizontal / Vertical Split) & Per-Pane Tabs | **Yes** | Tabs only | Dual pane |
| **Live Inspector Preview** (Code, Markdown, Image px, `PDFKit`, `AVKit`) | **Yes** | Basic thumbnail | Yes |
| **3-Stage Duplicate File Finder** (Size → 4 KB Hash → Full SHA-256) | **Yes** | No | No |
| **Multi-Dimensional Quick Filter Chips** (Type OR + Size/Date AND) | **Yes** | No | Text only |
| **Directory Space Analyzer** (`⇧⌘U`) with drill-down & Trash | **Yes** | No | No |
| **Archive Browser & Safe Single-File Extraction** (`.zip` / `.tar.*`) | **Yes** | Extract all only | Yes |
| **Live Git Status Pill** (Branch, Ahead/Behind, Staged/Modified) | **Yes** | No | No |
| **Directory Comparison & Sync** (Size / Mtime / SHA-256) | **Yes** | No | Yes |
| **Batch Rename** (Regex, Prefix/Suffix, Numbered, 2-phase safe) | **Yes** | Basic | Yes |
| **Finder-Parity Ergonomics** (`⌥⌘V`, `→`/`←`, `⌘W`, `⌘⌫`, Drag to WeChat) | **Yes** | Yes | Partial |
| Bilingual UI (English / 简体中文) & Zero Dependencies | **Yes** | Yes | Paid |
| Open Source & Free (MIT) | **Yes** | Built-in | Paid |

---

## Features

### 1. Multi-Pane Workspace & Four Native Views
- **Flexible Panes & Tabs**: Unlimited side-by-side (`HSplitView`) or stacked (`VSplitView`) panes, per-pane tabs (`⌘T` / `⌘W` / `⌃Tab`), right-click **Open in New Tab** everywhere, and **Named Workspace Presets** for one-click layout recall.
- **Four Native View Modes**:
  - **Icon (`⌘1`)** — `QLThumbnailGenerator` previews, `24–256 pt` continuous zoom, and spring-loaded folder drag-and-drop.
  - **List (`⌘2`)** — Virtualized AppKit `NSOutlineView` with `14–48 pt` real-time icon scaling, inline `→`/`←` folder expansion, customizable columns, async `.app` bundle sizes, and an optional **Calculate All Folder Sizes** toggle (`⌘J`).
  - **Column (`⌘3`)** — Miller-column browser with an integrated preview column.
  - **Gallery (`⌘4`)** — High-resolution preview stage synced with a horizontal filmstrip.
- **Redesigned Path Bar (`>`)**: Click any breadcrumb chevron to open a searchable sibling-folder popover with live icons, folder counts, and instant keyboard navigation.

### 2. Built-in Pro Tools (No Plugins Required)
- **Live Inspector Content Preview (`⌘I`)**: Zero-latency inline preview without toggling Quick Look — scrollable code/Markdown/JSON/log reader with line count & one-click copy, image preview with pixel dimensions, native `PDFKit` page scrolling, and `AVKit` audio/video playback.
- **3-Stage Duplicate File Finder (`⌥⌘F`)**: Finds exact duplicates across folders in seconds (size buckets → 4 KB partial SHA-256 → full SHA-256), estimates reclaimable space, and offers one-click **Keep Newest / Keep Oldest** auto-selection with undoable Move to Trash.
- **Multi-Dimensional Quick Filter Chips**: Instant in-memory filter bar next to the search field — combine *Folders, Images, Docs/PDF, Archives, Code/Text, Media* (OR) with `> 100 MB` and *Last 7 Days* (AND).
- **Directory Space Analyzer (`⇧⌘U`)**: Interactive proportional-bar breakdown with drill-down, reveal, and direct Move to Trash.
- **Read-Only Archive Browser**: Inspect `.zip`, `.tar`, `.tgz`, `.tar.gz`, `.tar.bz2`, and `.tar.xz` archives with safe single-file extraction (Zip-Slip protected, never silently overwrites).
- **Sync Browsing (`⇧⌘S`) & Directory Comparison**: Mirror navigation across two panes, or compare & sync directories by size, timestamp, or SHA-256 content hash.
- **Drop Stack (`⌥⌘D`)**: Persistent staging shelf to collect files from multiple locations, then copy, move, or compress them in one shot.

### 3. Finder-Grade Ergonomics & Developer Integration
- **True Finder Parity**: `⌘C` + `⌥⌘V` Move Item Here (plus `⌘X`+`⌘V`), `⌘⌫` Move to Trash (no accidental bare-Delete), silent in-place drags & auto-duplicating Option-drags, external drag-and-drop to WeChat / Slack / Mail (`NSURL` + `NSFilenamesPboardType`), and `⇧⌘H / D / A` + `⌥⌘L` Go-To shortcuts.
- **Full Undo / Redo (`⌘Z` / `⇧⌘Z`)**: Covers rename, batch rename, move, create, duplicate, symlink, and Trash — plus **Put Back** and **Empty Trash** inside `~/.Trash`.
- **Live Git Status Pill**: Automatically detects Git repositories and displays branch, ahead/behind counts, and staged/unstaged/untracked changes in the status bar.
- **Spotlight Scoped Search (`mdfind -onlyin`)**: Filename and content search with local traversal fallback, plus instant type-ahead file jumping.
- **Searchable Shortcuts Guide**: Open **Help → xfinder Shortcuts** for a 2-column, color-coded, searchable keycap reference in English or Simplified Chinese.

---

## Keyboard Shortcuts

| Category | Shortcuts | Action |
|---|---|---|
| **Navigation** | `⌘K` / `⇧⌘O` · `⌘L` / `⇧⌘G` | Quick Open · Edit Path / Go to Folder |
| | `⌘↑` · `⌘[` / `⌘]` · `→` / `←` | Enclosing Folder · Back / Forward · Expand / Collapse Folder |
| | `⇧⌘H` · `⇧⌘D` · `⇧⌘A` · `⌥⌘L` | Go to Home · Desktop · Applications · Downloads |
| **Files** | `Space` · `Return` / `F2` | Quick Look · Rename (Batch Rename on multi-select) |
| | `⌘C` / `⌘V` / `⌥⌘V` · `⌘D` | Copy / Paste / Move Item Here · Duplicate |
| | `⌘Z` / `⇧⌘Z` · `⌘⌫` | Undo / Redo · Move to Trash |
| **Panes & Tabs** | `⌘T` / `⌘W` · `⌃Tab` | New / Close Tab (closes window on last tab) · Next Tab |
| | `⌥⌘=` / `⌥⌘−` · `⌃⌘←` / `⌃⌘→` | Add / Close Pane · Focus Left / Right Pane |
| | `⇧⌘→` / `⌥⇧⌘→` · `⇧⌘S` | Copy / Move to Other Pane · Toggle Sync Browsing |
| **Views & Tools** | `⌘1` `⌘2` `⌘3` `⌘4` · `⌘I` · `⌘J` | Icon / List / Column / Gallery · Inspector · View Options |
| | `⇧⌘U` · `⌥⌘F` · `⌥⌘D` · `⌥⌘A` | Disk Usage · Duplicate Finder · Drop Stack · Activity Log |

> Full reference available in-app via **Help → xfinder Shortcuts** and in [macos/README.md](macos/README.md).

---

## Architecture

xfinder is engineered around strict native macOS principles:

- **Zero External Dependencies**: Built exclusively on Apple system frameworks (`SwiftUI`, `AppKit`, `QuickLookThumbnailing`, `QuickLookUI`, `PDFKit`, `AVKit`, `ImageIO`, `CryptoKit`, `UniformTypeIdentifiers`).
- **SwiftUI + AppKit Hybrid**: SwiftUI drives declarative workspace chrome, sheets, inspector previews, and toolbars; AppKit `NSOutlineView` powers virtualized, 60fps list browsing and native drag-and-drop.
- **Responsive Concurrency**: Directory enumeration, folder size calculation, Spotlight queries, Git status, and 3-stage duplicate hashing run off the main actor with structured task cancellation.
- **Verified Engineering**: Covered by XCTest suites spanning file transfers, undo/redo, batch rename, path-bar layout stability, Finder parity, archive safety, duplicate scanning, and localization.

---

## Companion Book

**《Swift 入门与最佳实践 —— 以 xfinder 为例》** — an 18-chapter hands-on Swift engineering book built directly around this codebase. Every snippet cites an exact `file:line` in this repository, and every anti-pattern is a real defect discovered and fixed during development.

Read online (中文): **[book/README.md](book/README.md)**

---

## Installation & Build

### Download Prebuilt App
1. Download the latest `xfinder-macos-*.zip` from **[GitHub Releases](https://github.com/plutolujh/xfinder/releases/latest)**.
2. Unzip and move `xfinder.app` to `/Applications` (or keep it anywhere).
3. On first launch (ad-hoc signed), Control-click `xfinder.app` → **Open** if macOS prompts.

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
