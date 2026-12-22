# 撤销（Undo）设计文档

日期：2026-12-22
状态：待批准

## 意图

文件管理器的文件操作大多不可逆。用户在 xfinder 里误删或误移文件后，除了去废纸篓里手动翻，没有别的办法还原。提供一个「撤销上次动作」的能力，把这类��误变成一次 ⌘Z。

## 目标

- 支持撤销：**移到废纸篓、移动、复制、重命名、新建文件夹/文件**
- 撤销后文件**回到原样**（原路径、原名字）
- 三个入口：工具栏按钮、`⌘Z`、菜单「撤销」
- 撤销栈按窗口独立（每个 `WorkspaceModel` 一份）

### 不做重做（第一版）

设计初稿写的是"附带重做，因为栈结构天然支持" —— **这是错的**。重做需要**正向**操作信息（把文件重新移回废纸篓、重新复制、重新创建），而撤销条目里只存了逆向所需的信息。补齐它意味着每个条目都要多存一组正向数据，且复制/新建重做后落地路径会变、要回写条目。第一版只做撤销，重做留待以后单独设计。


## 非目标

- 不撤销**界面状态**（视图模式、图标大小、列宽、排序）—— 那是另一套「恢复上一次取值」的东西，混进同一个 ⌘Z 会让行为难以预期
- 不做**多窗口共享**撤销栈
- 不做 Finder 那种「会话结束后仍可 Put Back」的跨会话持久化

## 约束

- `FileService.trash()` 目前用 `trashItem(at:resultingItemURL: nil)`，**把废纸篓里的实际路径丢掉了**。已实测：`trashItem` 返回 `resultingItemURL` 后，可以直接 `moveItem` 回原路径，内容完好 —— 撤销废纸篓完全可行
- `FileService.transfer(op:sources:dest:policy:)` 目前只返回 `Bool`，撤销需要知道**实际落地的 URL**（`.keep` 策略会改名），必须改成返回逐项结果
- 冲突策略 `.merge` 和 `.replace` **无法干净撤销**（分不清合并进去的子项原来属于谁、替换掉的目标进了系统备份区）
- `WorkspaceModel` 是 per-window 的（`WorkspaceWindow` 里的 `@StateObject`），`XFinderCommands` 通过 `@FocusedObject` 拿到当前聚焦窗口的 model —— 撤销栈天然是 per-window 的，不需要额外设计

## 考虑过的方案

| 方案 | 取舍 | 结论 |
|---|---|---|
| 自建撤销栈，每个动作注册带类型的逆操作 | 精确可控；和现有 `handleKey` 手搓快捷键的写法一致；重做是栈结构附带的 | **采用** |
| 用系统 `NSUndoManager` | 白送 ⌘Z / 重做 / 菜单置灰；但生命周期挂响应者链，动作发生在 model 里需要把 undoManager 传进去，行为多一层不确定性 | 未采用 |
| 快照 diff（动作前后拍目录列表再对比） | 大目录不可行、慢、分不清「新建」还是「移来」 | 排除 |

## 选定方案

### 数据结构

```swift
// FileService.swift —— 还原所需的事实
struct TrashRestore: Equatable {
    let original: URL   // 移走前的路径
    let inTrash: URL    // 废纸篓里的实际路径
}

struct MoveRestore: Equatable {
    let original: URL   // 移动前的完整路径（含原文件名）
    let current: URL    // 移动后的实际落地路径
}

// UndoStack.swift —— 撤销栈
enum UndoEntry: Equatable {
    case trashed([TrashRestore])
    case moved([MoveRestore])
    case copied([URL])
    case renamed(original: URL, renamed: URL)
    case created([URL])
}
```

栈放在 `WorkspaceModel`：

```swift
@Published private var undoStack = UndoStack()
```

深度上限 20。`@Published` 是为了让观察 `WorkspaceModel` 的工具栏按钮和菜单项能在栈变化时刷新置灰状态。

### 各动作的记录与逆操作

| 动作 | 何时记录 | 撤销怎么做 |
|---|---|---|
| 移到废纸篓 | `FileService.trash()` 拿到 `resultingItemURL` | 从废纸篓 `moveItem` 回原路径 |
| 移动 | `transfer` 返回逐项 `source→target` 映射 | 从 `current` `moveItem` 回 `original`（含原文件名） |
| 复制 | `transfer` 返回副本路径 | 把副本 `moveItem` 到废纸篓 |
| 重命名 | `rename()` 成功后 | `rename()` 回旧名字 |
| 新建 | `createFolder/createFile` 成功后 | 把新建项 `moveItem` 到废纸篓 |

### 需要改动的现有代码

1. `FileService.trash(_:)` —— `trashItem(at:resultingItemURL:)` 要传 `NSURL?` 指针，把结果 URL 收进 `TrashResult`
2. `FileService.transfer(op:sources:dest:policy:)` —— 返回值从 `Bool` 改成 `[TransferOutcome]`（含 `source` / `target` / `didMove`），`WorkspaceModel.transfer` 同步适配
3. `WorkspaceModel` 新增 `undo()` / `redo()` / `canUndo` / `canRedo` / `undoEntryTitle`
4. `WorkspaceModel.handleKey`（`WorkspaceView.swift:116`）—— 已有 `⌘X/⌘C/⌘V/⌘A` 分支，加 `⌘Z` / `⌘⇧Z`
5. `WindowToolbar.swift` —— `Tool` 枚举加 `.undo` 项（图标 `arrow.uturn.backward`），无可撤销时 disabled
6. `XFinderApp.swift` —— 加 `CommandGroup(replacing: .undoRedo)`，标题带动作名（「撤销 移到废纸篓」）

### 冲突处理（我的取舍，待确认）

撤销时如果原位置已被占用 → **逐项跳过**：能还原的照常还原，被占用的那一项跳过。

- 只要**至少还原了一项**，这次撤销就算成功（条目保留，可继续撤销更早的动作），toast 说明「已撤销 N 项，1 项无法还原（原位置已被占用）」
- **一项都没还原**，撤销失败，toast 提示「无法撤销：原位置已有同名文件」，该条目从栈中移除

不自动改名（会让「恢复原样」的承诺变假），不弹冲突对话框（会让 ⌘Z 变成可能卡住的交互）。Finder 的 Put Back 也是直接失败。

### `.merge` / `.replace` 策略

这两种策略下**不记录撤销条目**，并在 toast 里说明「该操作无法撤销」。

### 边界情况

- 撤销完成后要 `notifyDirectories(...)` 刷新受影响的目录
- 撤销完成后要更新当前 pane 的 `selection`
- 撤销栈是内存态，窗口关闭即丢失（与 Finder 的会话级撤销一致）
- 撤销栈变更需要触发 `@Published` 以便按钮/菜单正确置灰

## 留给实现者的事

- 具体的 `TransferOutcome` / `TrashResult` 结构体定义
- `FileService` 逆操作（`moveItem` 回废纸篓、移回原目录）的错误处理与边界
- 工具栏按钮的具体样式与位置（放进 `Tool` 枚举后由现有 `toolbar(itemForItemIdentifier:)` 逻辑统一生成）
- 单元测试：每个动作的「记录 → 撤销 → 状态还原」往返，以及冲突失败路径
