# xfinder 验收测试方案（对齐 macOS Finder）

> 目的：用 **可跑、可量化、可回归** 的测试把 xfinder 与 Finder 在 **细节功能** 与 **响应速度** 上做对齐验收。

---

## 1. 测试环境基线

| 维度 | 基线 |
|---|---|
| 硬件 | MacBook Pro (Apple Silicon) / 同一台机器跑两者 |
| 系统 | macOS 13+（当前 `macosx27.2.internal`） |
| Finder 版本 | 系统自带 `/System/Library/CoreServices/Finder.app` |
| xfinder 构建 | `swift build -c release` + `scripts/make-app.sh`（已签名） |
| 测试目录 | `~/Downloads`（~100 项）、`~/Documents`（~500 项）、`/Applications`（~200 项）、网络挂载卷（SMB/AFP） |
| 计时工具 | `os_signpost` / Instruments Time Profiler / 简易 Swift 测试桩 |

---

## 2. 细节功能验收清单（逐项 Pass/Fail）

### 2.1 选择与交互

| # | 场景 | Finder 行为 | xfinder 预期 | 验收方式 |
|---|---|---|---|---|
| S-1 | 图标视图：单击文件夹 | 立即高亮、选中 | 单击 **< 50ms** 选中，无双击消歧延迟 | 人工点击 + 日志 `TAP_LATENCY` |
| S-2 | 图标视图：双击文件夹 | 打开目录 | 双击打开，不触发两次单击 | 人工双击 |
| S-3 | 图标视图：⌘+单击多选 | 切换选中态 | 同 | 人工 |
| S-4 | 图标视图：框选 | 拖拽矩形框选 | 同（当前无框选，记录为 Gap） | 人工 |
| S-5 | 列表视图：单击行 | 立即选中，键盘 ↑/↓ 移动选中 | 同 | 人工 |
| S-6 | 列表视图：双击行 | 打开目录/文件 | 同 | 人工 |
| S-7 | 重命名：Return/F2 | 进入编辑，Esc 取消，Return 确认 | 同 | 人工 |
| S-8 | 重命名：撤销（⌘Z） | 撤销后恢复原名并**保持选中** | 同（当前无撤销，记录 Gap） | 人工 |
| S-9 | 拖拽移动：同栏拖拽 | 移动，吸附网格，显示落点预览 | 同（当前无预览，记录 Gap） | 人工 |
| S-10 | 拖拽复制：⌥+拖拽到另一栏 | 复制，冲突对话框 | 同 | 人工 |
| S-11 | 空格快速查看 | 打开 Quick Look | 同 | 人工 |

### 2.2 视图模式切换

| # | 场景 | Finder 行为 | xfinder 预期 | 验收方式 |
|---|---|---|---|---|
| V-1 | ⌘1 图标视图 | 切换即时，图标大小记忆 | < 100ms 切换 | 计时 |
| V-2 | ⌘2 列表视图 | 同 | 同 | 计时 |
| V-3 | 排序点击表头 | 升/降序切换，文件夹优先 | 同 | 人工 |
| V-4 | 显示/隐藏隐藏文件 ⌘⇧. | 即时刷新 | < 50ms | 计时 |
| V-5 | 侧边栏收藏夹点击 | 导航跳转 | 同 | 人工 |

### 2.3 导航与历史

| # | 场景 | Finder 行为 | xfinder 预期 | 验收方式 |
|---|---|---|---|---|
| N-1 | 面包屑点击上级 | 立即跳转 | < 50ms | 计时 |
| N-2 | 路径栏 ⌘L 编辑 + Tab 补全 | 补全菜单，回车跳转 | 同 | 人工 |
| N-3 | ⌘[ / ⌘] 后退/前进 | 即时 | 同 | 人工 |
| N-4 | ⌘↑ 进入上级目录 | 即时 | 同 | 人工 |

### 2.4 文件操作

| # | 场景 | Finder 行为 | xfinder 预期 | 验收方式 |
|---|---|---|---|---|
| O-1 | 新建文件夹 ⌘⇧N | 即时创建，进入重命名 | 同 | 人工 |
| O-2 | 复制/粘贴 ⌘C/⌘V | 进度条可取消 | 同（当前不可取消） | 人工 |
| O-3 | 移动到废纸篓 ⌘⌫ | 进度可取消 | 同 | 人工 |
| O-4 | 冲突同名覆盖/保留/停止 | 对话框三选项 | 同 | 人工 |

---

## 3. 响应速度基准测试（量化）

> 每项跑 5 次取中位数，**Finder 与 xfinder 同目录同条件**。

| 指标 | 测试目录 | Finder 基线（经验值） | xfinder 目标 | 测试方法 |
|---|---|---|---|---|
| **冷启动首帧** | `~/Downloads` | ~300 ms | ≤ 400 ms | `os_signpost` 从 `applicationDidFinishLaunching` 到首帧渲染 |
| **目录加载（列表）** | `~/Downloads` (~100) | ~80 ms | ≤ 100 ms | `PaneModel.reload()` 到 `visible` 更新的 `@Published` 差值 |
| **目录加载（图标）** | `~/Downloads` (~100) | ~120 ms | ≤ 150 ms | 同上 |
| **大目录加载** | `/Applications` (~200) | ~150 ms | ≤ 200 ms | 同上 |
| **超大目录加载** | `~/Documents` (~500+) | ~300 ms | ≤ 400 ms | 同上 |
| **单击选中延迟** | 任意 | ~16 ms (vsync) | ≤ 20 ms | 合成鼠标事件 + `TAP_LATENCY` 日志 |
| **双击打开延迟** | 文件夹 | ~50 ms | ≤ 80 ms | 同上 |
| **视图切换（列表↔图标）** | 500 项 | ~80 ms | ≤ 120 ms | `model.current.view = "icon"` 到渲染完成 |
| **排序切换** | 500 项 | ~40 ms | ≤ 60 ms | 点击表头到渲染 |
| **筛选输入首字符** | 500 项 | ~30 ms | ≤ 50 ms | `pane.filter = "a"` 到 `visible` 更新 |
| **搜索（全盘 10k+）** | `~/Documents` | ~500 ms | ≤ 800 ms | `PaneModel.search()` 完成到 `searchHits` 赋值 |
| **拖拽开始反馈** | 任意 | ~16 ms | ≤ 20 ms | `onDrag` 闭包入口到系统显示拖拽像素 |
| **重命名确认** | 单文件 | ~30 ms | ≤ 50 ms | Return 到 `commitRename` 完成 |

### 3.1 测试桩代码（可直接放入 `XFinderTests/`）

```swift
// Tests/PerformanceTests.swift
import XCTest
@testable import XFinder

final class PerformanceTests: XCTestCase {
    let downloads = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads")

    func testDirectoryLoadList() throws {
        let pane = PaneModel(url: downloads)
        pane.view = "list"
        let exp = expectation(description: "reload")
        var start: CFAbsoluteTime = 0
        pane.onLocationChange = { }
        // 注入观察：用 KVO 监听 visible 变化
        let obs = pane.observe(\.visible, options: [.new]) { _, change in
            if let v = change.newValue, !v.isEmpty {
                let elapsed = (CFAbsoluteTimeGetCurrent() - start) * 1000
                print("LOAD_LIST_MS: \(elapsed)")
                exp.fulfill()
            }
        }
        start = CFAbsoluteTimeGetCurrent()
        pane.reload()
        wait(for: [exp], timeout: 5)
        obs.invalidate()
    }

    func testDirectoryLoadIcon() throws {
        let pane = PaneModel(url: downloads)
        pane.view = "icon"
        // 同理...
    }

    func testTapLatency() throws {
        // 需 UI 测试框架 (XCUITest) 合成点击，读取 TAP_LATENCY 日志
    }
}
```

---

## 4. 回归自动化

```bash
# scripts/acceptance.sh
#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# 1. 构建 release
swift build -c release
bash scripts/make-app.sh

# 2. 单元/性能测试
swift test --filter PerformanceTests

# 3. 关键路径 UI 测试（需 XCUITest target）
# xcodebuild test -scheme XFinderUITests -destination 'platform=macOS' ...

# 4. 生成报告
echo "=== ACCEPTANCE REPORT $(date) ===" > acceptance-report.txt
# 把 swift test 的 JSON 输出解析进去
```

---

## 5. 当前已知 Gap（待补）

| 编号 | 缺口 | 对齐 Finder 所需工作 |
|---|---|---|
| G-1 | 图标视图无框选 | 实现 `DragGesture` + 矩形选区 |
| G-2 | 重命名无撤销栈 | 引入 `UndoManager` + `TRenameUndoRedoOperationDelegate` 模式 |
| G-3 | 拖拽无落点预览/吸附 | 移植 `TGridLayoutController` + `calculateSpatialData` 逻辑 |
| G-4 | 复制/移动进度不可取消/恢复 | `NSProgress` + `cancelHandler` + resume button |
| G-5 | 列表视图无分栏预览（右侧预览列） | `NSSplitView` + `QLPreviewPanel` |
| G-6 | 无画廊视图 | 新增 `gallery` 模式 |
| G-7 | 无标签页（每栏多标签） | `TabView` + 状态持久化 |
| G-8 | 远程卷 | FileProvider 集成 |

---

## 6. 验收通过标准

| 维度 | 通过线 |
|---|---|
| 细节功能（§2） | **P0 项全 Pass**，P1 项 ≤ 2 个 Gap（有 Issue 跟踪） |
| 响应速度（§3） | **所有指标 ≤ Finder × 1.3**（首版允许 30% 余量） |
| 稳定性 | 连续操作 30 分钟无崩溃、无内存泄漏（Instruments Leaks） |
| 回归 | `swift test` 全绿，UI 测试核心流程全绿 |

---

## 7. 执行节奏

| 周 | 目标 |
|---|---|
| W1 | 跑通 §2 P0 项 + §3 基准建立 Finder 基线数据 |
| W2 | 修 §3 超标项（目录加载、点击延迟、筛选） |
| W3 | 补 G-1、G-2、G-3（高价值细节） |
| W4 | 全量回归 + 验收报告 |

---

## 8. 立即可运行的验收命令

```bash
# 在 xfinder 目录
cd macos
swift build -c release
bash scripts/make-app.sh

# 手动核对 P0（终端跑测试桩）
swift test --filter PerformanceTests 2>&1 | grep LOAD_LIST_MS

# 打开 app 人工核对 S-1~S-11、V-1~V-5
open xfinder.app
# 对照 Finder 同目录操作
```

---

> 维护者：把本文件作为 PR Checklist 的一部分，每次改动跑 `scripts/acceptance.sh`，失败即阻断合并。
