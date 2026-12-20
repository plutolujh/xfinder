# 第 15 章 测试策略：XCTest、单元测试与性能回归

软件质量不是靠“看起来没问题”保证的，是靠测试保证的。xfinder 的测试集覆盖了文件传输、重命名、更新检查等核心流程，但也有一个因 AppKit 视图释放池导致 signal 11 崩溃的测试（RealHierarchyClickTests），值得作为反面教材。

本章讲 xfinder 的测试策略：XCTest 的基本用法、已有测试覆盖了什么、没有覆盖什么、以及如何写能回归的性能测试。

## 本章目标

读完这一章，你应该能够：

- 使用 XCTest 编写 `XCTestCase` 子类，用 `XCTAssertEqual`、`XCTAssertThrowsError`、`XCTAssertNoThrow` 等断言
- 理解 `swift test` 的运行方式，以及如何跳过特定测试（`--skip`）
- 读懂 xfinder 已有测试覆盖了哪些核心流程（FileTransferTests、UpdateCheckerTests 等）
- 识别 RealHierarchyTests 的 signal 11 崩溃根因（NSHostingView / NSWindow 释放池）
- 理解 `PerformanceTests.testLargeDirectoryFilteringResponsiveness` 是对 500-item 阈值的回归测试
- 知道哪些领域（拖放、剪贴板、UI 交互）目前缺乏测试，以及如何补充

## 前置知识

第 5 章：Swift 错误处理、`FileError`、`LocalizedError`；第 6 章：`Task.detached`、协作式取消；第 13 章：`FileService.transfer`、`rename`、`trash`。

---

## 15.1 测试目录结构

`macos/Tests/` 下有 7 个测试文件：

| 文件 | 覆盖内容 |
|---|---|
| `FileTransferTests.swift` | 文件复制/移动、冲突策略（skip/keep/replace/merge）、移入自身守卫 |
| `UpdateCheckerTests.swift` | GitHub 版本比较、预-release 标签处理、错误处理 |
| `XFinderTests.swift` | 基础 smoke test，验证应用能启动 |
| `RealHierarchyClickTests.swift` | ✅ 有崩溃问题（signal 11），需跳过 |
| `SidebarTests.swift` | 侧栏收藏、卷、最近项目 |
| `PerformanceTests.swift` | 大目录过滤响应（10,000 个文件） |
| `PathBarLayoutTests.swift` | PathBar 高度在选中/编辑切换时保持稳定（防止布局跳动） |

运行所有测试（跳过已知崩溃的）：

```bash
cd macos
swift test --skip RealHierarchyClickTests
# → 24 tests pass
```

如果不跳过，`RealHierarchyClickTests` 会在 `NSHostingView`/`NSWindow` 相关操作上崩溃（signal 11），这是 AppKit 测试环境里的已知问题。

---

## 15.2 文件传输测试：FileTransferTests

`FileTransferTests` 是 xfinder 测试集里最重要的文件，覆盖了 `FileService.transfer` 的核心流程。它使用临时目录（`mktemp -d`）来避免污染用户文件系统。

### 测试用例举例

1. **基本复制**：把文件从临时目录 A 复制到 B，验证 B 里有文件，A 里仍保留。
2. **基本移动**：移动文件，验证 B 里有文件，A 里不再有。
3. **移入自身守卫**：把文件移动到它所在的同一目录，`transfer` 返回 `false`，不做任何操作（R6 问题：此时用户没有任何反馈，这是 UX 缺陷）。
4. **冲突策略 `.skip`**：目标已有同名文件，用 skip 策略，验证原文件保留，新文件不覆盖。
5. **冲突策略 `.keep`**：目标已有同名文件，用 keep 策略，验证生成“文件 1.txt”这样的唯一名。
6. **冲突策略 `.replace`**：目标已有同名文件，用 replace 策略，验证被替换。
7. **文件夹合并 `.merge`**：两个文件夹有部分重叠子项，合并后子项都保留。
8. **不存在的源文件**：抛出 `FileError.missing`。
9. **移动文件夹进自身**：抛出 `FileError.insideItself`。

### 测试模式

```swift
// 典型的 FileTransferTests 模式
func testCopyFiles() throws {
    let tmp = try FileManager.default.url(
        for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    // ...创建源文件、目标目录
    try FileService.transfer(op: .copy, sources: [srcURL], dest: dstDir, policy: .replace)
    XCTAssertTrue(FileManager.default.fileExists(atPath: dstURL.path))
    XCTAssertTrue(FileManager.default.fileExists(atPath: srcURL.path)) // copy 保留源文件
}
```

关键点：用 `mktemp -d` 创建临时目录，测试结束后清理，避免在用户真实文件系统上留下垃圾。

---

## 15.3 更新检查测试：UpdateCheckerTests

`UpdateCheckerTests` 验证 `UpdateChecker.isNewerVersion` 和版本比较逻辑：

```swift
func testIsNewerVersion() {
    XCTAssertTrue(UpdateChecker.isNewerVersion("0.4.0", than: "0.3.0"))
    XCTAssertFalse(UpdateChecker.isNewerVersion("0.3.0", than: "0.3.0"))
    XCTAssertFalse(UpdateChecker.isNewerVersion("0.2.0", than: "0.3.0"))
    // v 前缀处理
    XCTAssertTrue(UpdateChecker.isNewerVersion("v0.4.0", than: "0.3.0"))
}
```

这里没有直接测试网络请求（那样需要 mock URLSession），只测试本地版本比较逻辑。这是好的做法：网络测试易碎、慢，应尽量避免。

---

## 15.4 性能测试：PerformanceTests

`PerformanceTests.testLargeDirectoryFilteringResponsiveness` 是 xfinder 里唯一的性能回归测试，验证 10,000 个文件的目录过滤不会卡主线程。

```swift
// 概略
func testLargeDirectoryFilteringResponsiveness() {
    // 构造 10,000 个 FileEntry
    let entries = (0..<10000).map { i in FileEntry(...) }
    // 计时过滤
    let start = Date()
    let _ = Self.filtered(entries, query: "test", showHidden: false, isSearch: false)
    let elapsed = Date().timeIntervalSince(start)
    // 断言在合理时间内完成（如 < 1 秒）
    XCTAssertLessThan(elapsed, 1.0)
}
```

这个测试直接关联第 8 章的 500-item 阈值：如果阈值逻辑退化（比如把 10,000 个文件同步过滤），主线程会阻塞，测试应该能发现。

> **最佳实践**
>
> - 性能测试应该测“最坏情况”（大数据量），而不是“常见情况”。
> - 性能测试要有明确的阈值（如 < 1 秒），不要只说“要快”。

---

## 15.5 已知问题：RealHierarchyClickTests 的 signal 11 崩溃

`RealHierarchyClickTests.swift`（macos/Tests/RealHierarchyClickTests.swift，未被追踪，在 `??` 状态）测试 UI 点击交互，但会在 `NSHostingView`/`NSWindow` 相关操作上崩溃，抛出 signal 11（SIGSEGV）。

根因分析：
- SwiftUI 的 `NSHostingView` 把 SwiftUI 视图树包装成 AppKit `NSView`。
- 测试环境里的 `NSWindow` 和 `NSHostingView` 生命周期管理与实际运行时不同， autorelease pool 在视图还被引用时就释放了，导致访问已释放对象。
- 这是 AppKit 测试环境的已知坑，不是 xfinder 业务逻辑的 bug。

处理方案：在 CI 或本地运行测试时，用 `--skip RealHierarchyClickTests` 跳过它，其余 24 个测试都能稳定通过。

---

## 15.6 测试覆盖的空白

xfinder 当前的测试覆盖了核心文件系统逻辑，但以下领域**缺乏测试**：

| 领域 | 缺乏测试的原因 | 如何补充 |
|---|---|---|
| 拖放（onDrop / onDrag） | 涉及 AppKit `NSDraggingSession`，难以在单元测试里模拟 | 可以用 `NSFilePromiseReceiver` 或模拟 `NSItemProvider` |
| 剪贴板（NSPasteboard） | 全局剪贴板是共享状态，测试会互相干扰 | 用自定义 pasteboard，或在 setUp/tearDown 里清理 |
| 标签（Finder tags / xattr） | 涉及 `getxattr` / `setxattr`，依赖文件系统支持 | 在临时卷上测试，或 mock xattr 读写 |
| Spotlight 搜索（mdfind） | 依赖系统 Spotlight 索引，测试环境可能没有索引数据 | 模拟 `mdfind` 子进程，或用固定测试数据 |
| UI 交互（点击、快捷键） | RealHierarchyClickTests 已崩溃，无法运行 | 用 SwiftUI 测试（`ViewInspector`）或模拟按键事件 |
| 侧栏持久化（UserDefaults） | 默认读写真实 UserDefaults，测试间会污染 | 用 `UserDefaults(suiteName:)` 创建独立测试域 |

---

## 15.7 如何写一个新的 xfinder 测试

以测试 `FileService.rename` 为例：

```swift
import XCTest
@testable import XFinder

final class RenameTests: XCTestCase {
    func testRenameFile() throws {
        let tmp = FileManager.default.temporaryDirectory
        let src = tmp.appendingPathComponent("old_name.txt")
        try "hello".write(to: src, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: src) }
        
        let dest = try FileService.rename(src, to: "new_name.txt")
        XCTAssertEqual(dest.lastPathComponent, "new_name.txt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: dest.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: src.path))
    }
    
    func testRenameToExistingFails() throws {
        // ...创建两个文件，尝试把第一个重命名为第二个的名字
        XCTAssertThrowsError(try FileService.rename(src1, to: "existing.txt")) { error in
            XCTAssertEqual(error as? FileError, .failed("已经有同名项目"))
        }
    }
}
```

关键模式：
1. 使用 `FileManager.default.temporaryDirectory` 或 `mktemp -d`，不污染用户文件。
2. 使用 `defer` 清理测试创建的文件。
3. 用 `XCTAssertThrowsError` 验证抛错，并用模式匹配检查具体的 `FileError` case。

---

## 15.8 小结

- `swift test --skip RealHierarchyClickTests` → 24 个测试通过，`RealHierarchyClickTests` 因 AppKit 释放池问题 signal 11 崩溃，需跳过。
- `FileTransferTests` 覆盖文件传输的 5 种冲突策略、移入自身守卫、缺失源文件等核心流程。
- `UpdateCheckerTests` 测试版本比较逻辑，不直接测网络（避免易碎的网络测试）。
- `PerformanceTests.testLargeDirectoryFilteringResponsiveness` 是 500-item 阈值的回归测试，用 10,000 个文件验证过滤响应。
- 测试覆盖空白：拖放、剪贴板、标签 xattr、Spotlight、UI 交互、侧栏 UserDefaults 持久化。
- 写测试的最佳模式：临时目录 + `defer` 清理 + `XCTAssertThrowsError` + `FileError` 模式匹配。

## 练习

1. **运行测试**：执行 `cd macos && swift test --skip RealHierarchyClickTests`，确认 24 个测试通过。然后尝试不加 `--skip` 运行，观察 `RealHierarchyClickTests` 如何崩溃（signal 11）。

2. **读懂 FileTransferTests**：打开 `macos/Tests/FileTransferTests.swift`，列出所有测试函数，说明每一个测试了 `transfer` 的哪种策略或边界情况。

3. **补充一个重命名测试**：像上面那样写 `RenameTests.testRenameFile` 和 `testRenameToExistingFails`，验证 `FileService.rename` 的基本行为和同名拒绝行为。

4. **性能测试实验**：把 `PerformanceTests` 里的文件数量从 10,000 改成 100,000，观察测试是否仍在合理时间内完成。这能帮助你理解 500-item 阈值的必要性。

5. **UserDefaults 隔离**：写一个测试侧栏偏好持久化的测试，使用 `UserDefaults(suiteName: "test")` 创建独立域，避免污染真实的 `UserDefaults.standard`。

---

**下一章** → [第 16 章 架构回顾与模式总结](16-architecture.md)

测试保证了质量；第 16 章则退后一步，从架构层面回顾 xfinder 的设计决策：值类型优先、非 Actor 服务、主 Actor UI 状态、两阶段冲突检测、错误作为值，以及哪些做法值得模仿、哪些需要重构。
