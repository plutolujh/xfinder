# xfinder for macOS

[English] · [简体中文](README.zh-CN.md)

xfinder is a native macOS file workspace built with SwiftUI and AppKit. Browse multiple directories side by side, compare folder contents, manage files, and preview documents with Quick Look.

## Screenshots

![xfinder multi-pane workspace](https://raw.githubusercontent.com/plutolujh/xfinder/main/assets/xfinder_panel.png)

## Requirements

- macOS 13 or later
- Xcode 15 or Command Line Tools with Swift 5.9 or later

## Build

```bash
cd macos
bash scripts/make-app.sh
```

The script creates `macos/xfinder.app` and increments the app build number for each packaged update. On first launch, Control-click the app and choose **Open** if macOS asks for confirmation.

See [macos/README.md](macos/README.md) for usage and keyboard shortcuts.

## Tests

```bash
cd macos
swift test --filter PerformanceTests
swift test --filter ClickTimingTests
```

## License

xfinder is available under the [MIT License](LICENSE).
