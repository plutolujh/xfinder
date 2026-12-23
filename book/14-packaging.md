# 第 14 章 打包与发布：构建、签名、自动更新

源码能运行只是第一步，把它打包成用户可以安装的 `.app`、给它签名、做自动更新检查，才是完成一份 macOS 软件交付的最后一步。

本章讲 xfinder 的打包流程：`make-app.sh` 构建脚本、`Info.plist` 的关键字段、代码签名、GitHub 自动更新，以及 `CFBundleVersion` 自动递增、版本号回滚等打包细节。

## 本章目标

读完这一章，你应该能够：

- 读懂 `make-app.sh` 的每一步：release 构建、CFBundleVersion 递增、拷贝资源、ad-hoc 签名
- 理解 `Info.plist` 里的关键字段：`CFBundleShortVersionString`、`CFBundleVersion`、`LSMinimumSystemVersion`、`NSAppleEventsUsageDescription`（缺失问题）
- 理解 `codesign --sign -` 的 ad-hoc 签名：什么是 ad-hoc，什么情况下够用，什么时候需要正式开发者 ID 签名
- 理解 `UpdateChecker` 如何通过 GitHub API 检查更新，以及版本比较的局限（预-release 标签会被误判为更新）
- 识别 `XFinderApp.showAboutPanel` / `checkForUpdates` 里 "0.2.0" 版本回滚与实际 "0.3.0" 不一致的问题（R29）
- 识别 `make-app.sh` 直接修改 tracked 的 `Info.plist` 的风险

## 前置知识

第 5 章：Swift 错误处理、`LocalizedError`；第 7 章：`@MainActor`；第 11 章：AppKit 桥接、`NSApp.orderFrontStandardAboutPanel`、`NSAlert`。

---

## 14.1 构建脚本：make-app.sh

`macos/scripts/make-app.sh` 是 xfinder 的打包入口，在装有 Xcode 或 Command Line Tools 的 Mac 上运行：

```bash
#!/bin/bash
# Build an unsigned xfinder.app. Run this on a Mac with Xcode or the Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ "$(uname -s)" != Darwin ]]; then
  echo "需要在装有 Xcode 或 Command Line Tools 的 Mac 上构建。"
  exit 1
fi

if ! command -v swift >/dev/null 2>&1; then
  echo "这台电脑没有 Swift。请先安装 Xcode 或 Command Line Tools：xcode-select --install"
  exit 1
fi

swift build -c release
BUILD_VERSION=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' Info.plist)
if [[ ! "$BUILD_VERSION" =~ ^[0-9]+$ ]]; then
  echo "CFBundleVersion 必须是整数，当前值：$BUILD_VERSION"
  exit 1
fi
NEXT_BUILD_VERSION=$((BUILD_VERSION + 1))
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $NEXT_BUILD_VERSION" Info.plist

BIN="$(swift build -c release --show-bin-path)/XFinder"
APP="xfinder.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/xfinder"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
chmod +x "$APP/Contents/MacOS/xfinder"

if command -v codesign >/dev/null 2>&1; then
  codesign --force --deep --sign - "$APP"
fi

echo "已生成 $(pwd)/$APP"
echo "第一次打开：在 Finder 里右键 xfinder.app，选「打开」。"
```

### 每一步的作用

1. `swift build -c release`：release 模式编译，优化后的二进制。
2. `PlistBuddy Print :CFBundleVersion`：读取 `Info.plist` 里的构建版本号（整数）。
3. 校验 `CFBundleVersion` 是整数，否则报错退出。
4. `PlistBuddy Set :CFBundleVersion $((BUILD_VERSION + 1))`：**自动递增构建版本号**，每次构建 +1。
5. `swift build --show-bin-path`：拿到 release 二进制路径。
6. `rm -rf "$APP"` + `mkdir -p`：清理旧的 `.app`，创建标准 macOS App Bundle 目录结构。
7. `cp 二进制 → Contents/MacOS/xfinder`：把编译出的可执行文件放进 App Bundle。
8. `cp Info.plist`：拷贝 `Info.plist` 进 bundle。
9. `cp Resources/AppIcon.icns`：拷贝应用图标。
10. `chmod +x`：给可执行文件加执行权限。
11. `codesign --force --deep --sign - "$APP"`：ad-hoc 签名（见 14.4 节）。
12. 提示用户第一次打开要在 Finder 里右键“打开”，因为 ad-hoc 签名的未公证应用会被 Gatekeeper 拦截。

### make-app.sh 的风险

**直接修改 tracked 的 `Info.plist`**：`PlistBuddy Set :CFBundleVersion` 会直接改写仓库里的 `Info.plist` 文件，把 `CFBundleVersion` 从 7 改成 8，以此类推。这意味着每次构建都会产生一个 git diff，构建副产品污染了源代码。更好的做法是：在拷贝到 `Contents/Info.plist` 后再修改副本，或者使用 `git stash` / 临时副本避免污染 tracked 文件。

---

## 14.2 Info.plist：关键字段

`macos/Info.plist` 是 App Bundle 的元数据，xfinder 当前的关键字段：

| 字段 | 值 | 作用 |
|---|---|---|
| `CFBundleExecutable` | `xfinder` | 可执行文件名 |
| `CFBundleIdentifier` | `app.xfinder.files` | 应用 bundle ID，唯一标识 |
| `CFBundleName` / `CFBundleDisplayName` | `xfinder` | 应用显示名称 |
| `CFBundlePackageType` | `APPL` | 应用包类型 |
| `CFBundleShortVersionString` | `0.3.0` | 向用户展示的版本号 |
| `CFBundleVersion` | `7` | 构建号（整数，每次构建自动递增） |
| `LSMinimumSystemVersion` | `13.0` | 最低支持 macOS 13 |
| `NSHighResolutionCapable` | `true` | 支持 Retina 高分屏 |
| `LSApplicationCategoryType` | `public.app-category.utilities` | 工具类应用 |
| `CFBundleIconFile` | `AppIcon` | 应用图标文件 |
| `UTExportedTypeDeclarations` | 4 个 UTType | 声明 xfinder 自己的拖放数据类型（directory-proxy、file-drag、sidebar-favorite、sidebar-section） |

### 缺失的字段：NSAppleEventsUsageDescription

xfinder 用 `NSAppleScript` 驱动 Terminal 打开目录（第 11 章），这需要向系统请求 Apple Events 权限。但在 `Info.plist` 里**缺少** `NSAppleEventsUsageDescription` 字段，第一次发送 Apple Event 时，系统弹出的权限对话框会没有说明文字，用户体验差，甚至可能被系统静默拒绝。

> **最佳实践**
>
> - 如果应用用 `NSAppleScript`、`osascript` 或 `NSWorkspace` 发送 Apple Event，必须在 `Info.plist` 加 `NSAppleEventsUsageDescription`，说明为什么需要这个权限。
> - `CFBundleShortVersionString` 是面向用户的版本（如 "0.3.0"），`CFBundleVersion` 是内部构建号（整数，递增），两者不要混淆。

---

## 14.3 代码签名：ad-hoc vs 开发者 ID

`make-app.sh` 里的签名步骤：

```bash
codesign --force --deep --sign - "$APP"
```

`--sign -` 表示**ad-hoc 签名**（用本地自签名的临时证书，`-` 代表 ad-hoc identity）。`--deep` 表示递归签名 bundle 里的所有内容（可执行文件、frameworks、helper 工具等）。

### ad-hoc 签名的特点

| 特点 | 说明 |
|---|---|
| 免费 | 不需要 Apple 开发者账号 |
| 本地可用 | 自己机器上可以运行 |
| 不可分发 | 其他用户下载后，Gatekeeper 会拦截，提示“未受理的开发者” |
| 第一次打开需右键“打开” | 用户需要在 Finder 里右键 xfinder.app，选「打开」绕过 Gatekeeper |

### 什么时候需要正式开发者 ID 签名

如果要把 xfinder 发布给其他用户（比如通过 GitHub Releases 发 `.zip`），需要用 Apple 开发者 ID 证书签名，并且最好过 **公证（Notarization）**，否则用户每次打开都要手动绕过 Gatekeeper。

流程大致是：
1. 加入 Apple Developer Program（$99/年）。
2. 用开发者 ID 证书 `codesign --sign "Developer ID Application: ..."`。
3. 提交 Apple 公证服务（`notarytool` 或 `altool`）。
4. 用 `stapler` 把公证票据订附到 `.app`。

xfinder 目前只做 ad-hoc 签名，适合个人使用或内部测试，不适合公开分发。

---

## 14.4 自动更新：UpdateChecker + GitHub API

xfinder 的自动更新基于 GitHub Releases API：

```swift
// macos/Sources/XFinder/UpdateChecker.swift:13-16
enum UpdateChecker {
    private static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/plutolujh/xfinder/releases/latest"
    )!

    static func latestRelease() async throws -> GitHubRelease {
        var request = URLRequest(url: latestReleaseURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 10

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse,
              response.statusCode == 200 else {
            throw UpdateCheckerError.invalidResponse
        }

        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        guard release.htmlURL.scheme == "https", release.htmlURL.host == "github.com" else {
            throw UpdateCheckerError.invalidRelease
        }
        return release
    }
}
```

### 工作流

1. `XFinderApp.checkForUpdates()`（XFinderApp.swift:264）调用 `UpdateChecker.latestRelease()`。
2. 请求 GitHub `repos/plutolujh/xfinder/releases/latest`，拿到最新正式 release 的 `tag_name` 和 `html_url`。
3. `isNewerVersion(_:than:)`（line 36-41）比较 release tag 与本地 `CFBundleShortVersionString`。
4. 如果有更新，用 `NSAlert` 弹出提示，用户点击后用 `NSWorkspace.shared.open(release.htmlURL)` 打开 GitHub Release 页面下载。

### 版本比较的局限（R28 问题）

```swift
// macos/Sources/XFinder/UpdateChecker.swift:36-41
static func isNewerVersion(_ latest: String, than current: String) -> Bool {
    normalizedVersion(latest).compare(
        normalizedVersion(current),
        options: [.numeric, .caseInsensitive]
    ) == .orderedDescending
}
```

`normalizedVersion` 只去掉前面的 `v`/`V`，然后用 `.numeric` 比较。这对 `0.3.0` vs `0.4.0` 这种简单语义版本号工作正常，但对预-release 标签有问题：

- `v0.4.0-beta1` vs `0.3.0`：numeric 比较 "0"=="0", "4">"3" → `0.4.0-beta1` 更大，正确。
- `v0.3.0-beta1` vs `0.3.0`：numeric 比较 "0"=="0", "3"=="3", "0"=="0", 然后 "beta1" vs ""（空）。在 `.numeric` 模式下，较短的字符串作为前缀时被认为更小，所以 `"0.3.0" < "0.3.0-beta1"`，**预-release 被误判为比正式版更新**。

好在 `latestRelease()` 用的是 GitHub `releases/latest` 接口，该接口**不返回预-release**，所以这个问题在实际中被缓解了。但如果以后改用 `releases`（包含预-release）的接口，就会暴露这个问题。

> **最佳实践**
>
> - 版本比较最好用专门的语义版本库（如 SwiftSemver），而不是手写字符串比较。
> - `releases/latest` 排除了预-release，适合稳定频道；如果要支持 TestFlight/beta 频道，需要单独处理预-release 标签。

---

## 14.5 版本回滚问题：XFinderApp 里的 "0.2.0"

`XFinderApp.showAboutPanel()`（XFinderApp.swift:223-262）和 `checkForUpdates()`（line 172）都有版本回滚：

```swift
// XFinderApp.swift:225
let version = info["CFBundleShortVersionString"] as? String ?? "0.2.0"

// XFinderApp.swift:265
let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.2.0"
```

`Info.plist` 里的 `CFBundleShortVersionString` 是 `"0.3.0"`，但 fallback 写的是 `"0.2.0"`。这意味着：如果 `Info.plist` 里缺少这个键（不太可能，但代码防御性写法），会显示过时的 "0.2.0"。

这是一个** stale literal（过时的硬编码）**，应该改成从 `Info.plist` 读，或者统一定义一个版本常量，避免多处重复硬编码。

---

## 14.6 小结

- `make-app.sh`：release 构建 → `CFBundleVersion` 自动递增 → 拷贝二进制、Info.plist、图标 → ad-hoc 签名 → 生成 `xfinder.app`。
- `make-app.sh` 直接修改 tracked 的 `Info.plist`，构建副产品会污染源码，应改为修改副本。
- `Info.plist` 的 `CFBundleShortVersionString` 是面向用户的版本，`CFBundleVersion` 是构建号，`LSMinimumSystemVersion` 设最低系统版本（macOS 13）。
- 缺少 `NSAppleEventsUsageDescription`，用 `NSAppleScript` 驱动 Terminal 时权限对话框没有说明文字。
- `codesign --sign -` 是 ad-hoc 签名，免费但不可公开分发；正式分发需要开发者 ID 签名 + 公证。
- `UpdateChecker` 用 GitHub `releases/latest` API 检查更新，版本比较用 `.numeric`，对预-release 标签有误判风险（被 `releases/latest` 排除预-release 缓解）。
- `XFinderApp` 里 "0.2.0" 是与实际 "0.3.0" 不一致的 stale literal fallback。

## 练习

1. **梳理 make-app.sh**：逐行解释 `macos/scripts/make-app.sh` 的每一步，特别是 `PlistBuddy` 读写 `CFBundleVersion` 的部分，以及 `codesign --sign -` 的含义。

2. **修复 Info.plist 污染**：把 `make-app.sh` 里的 `PlistBuddy Set :CFBundleVersion` 改成只修改拷贝到 `Contents/Info.plist` 的副本，不污染仓库里的 `Info.plist`。

3. **添加 NSAppleEventsUsageDescription**：在 `macos/Info.plist` 里加入 `NSAppleEventsUsageDescription` 键，说明 xfinder 需要 Apple Events 权限来驱动 Terminal 打开目录。

4. **版本回滚修复**：把 `XFinderApp.swift:225` 和 `:172` 里的 `"0.2.0"` fallback 改成从 `Info.plist` 动态读取，或定义一个统一的版本常量，避免硬编码。

5. **验证自动更新测试**：执行 `cd macos && swift test --filter UpdateCheckerTests`，确认 `UpdateChecker` 的测试通过。这是验证版本比较和错误处理的关键测试。

---

**下一章** → [第 15 章 测试策略：XCTest、单元测试与性能回归](15-testing.md)

打包解决了“怎么交付”；第 15 章讲“怎么保证质量”。xfinder 的 XCTest 覆盖了文件传输、重命名、更新检查等核心流程，但也有一个因 `NSHostingView`/`NSWindow` 释放池导致的 signal 11 崩溃测试（RealHierarchyClickTests），值得作为反面教材。
