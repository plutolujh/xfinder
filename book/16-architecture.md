# 第 16 章 架构回顾与模式总结

读完前 15 章，你已经掌握了 Swift 的语言特性、并发模型、SwiftUI 和 AppKit 桥接。现在退后一步，从架构层面回顾 xfinder 的设计决策：哪些做法值得模仿，哪些需要重构，为什么。

## 本章目标

读完这一章，你应该能够：

- 用一句话说清 xfinder 的三层架构，以及每层的职责边界
- 复述 xfinder 最重要的 8 个设计模式，并解释每个模式解决的问题
- 识别 xfinder 架构中的 5 个主要技术债，并给出重构优先级
- 把 xfinder 的经验迁移到你自己的项目里

## 前置知识

第 1～15 章全部。

---

## 16.1 三层架构

xfinder 的架构非常克制，只有三层：

```
┌──────────────────────────────────────────────────────┐
│ 视图层 (View)                                        │
│ WorkspaceView / PaneView / SidebarView / FileRow ...   │
│ @MainActor，声明式，只读模型、发指令                    │
└──────────────────────────────────────────────────────┘
                    ▲ 命令          │ 状态
┌──────────────────────────────────────────────────────┐
│ 模型层 (Model)                                        │
│ WorkspaceModel (@MainActor, ObservableObject)         │
│ PaneModel (@MainActor, ObservableObject)               │
│ 持有 UI 状态，编排跨栏操作，持久化布局                    │
└──────────────────────────────────────────────────────┘
                    ▲ 调用
┌──────────────────────────────────────────────────────┐
│ 服务层 (Service)                                      │
│ FileService (enum, nonisolated static funcs)          │
│ DirectoryComparison / SpotlightTagQuery / UpdateChecker│
│ 无状态，纯函数或 IO，不持有 UI 状态                      │
└──────────────────────────────────────────────────────┘
```

三个关键边界：

1. **视图层不碰文件系统**。视图只调用 `model.xxx()` 和读 `model.yyy`，不做任何 `FileManager` 操作。这让视图可以被随意重构。
2. **模型层不发 HTTP 请求、不跑子进程**。`UpdateChecker`、`SpotlightTagQuery` 是独立的服务类型，不塞进 `WorkspaceModel`。
3. **服务层不知道 UI 存在**。`FileService` 不引用任何 SwiftUI 类型，不持有 `@Published` 属性。它只抛 `FileError`，由上层决定怎么展示。

这个边界让 `FileService` 可以直接在 `Task.detached` 里跑，且完全可单元测试（第 15 章的 `FileTransferTests` 证明了这一点——不需要启动任何视图）。

---

## 16.2 值得模仿的 8 个模式

### 1. 值类型优先

`FileEntry`、`VolumeInfo`、`Place`、`SidebarFavorite`、`NameConflict`、`ConflictRequest` 全是 `struct`。它们是 `Identifiable`、`Hashable`、`Sendable`、`Codable` 的多重遵循者。

**解决的问题**：值类型天然线程安全（`Sendable` 自动合成）、天然可比较（`Hashable`）、天然可持久化（`Codable`）、天然无 retain cycle。

### 2. 非 Actor 隔离的纯服务

```swift
// macos/Sources/XFinder/FileService.swift:387
fileprivate enum FileService {
    static let fm = FileManager.default
    static func list(_ url: URL) throws -> [FileEntry] { ... }
}
```

用 `enum` + 全 `static` 函数，而不是 `class` + 实例。**解决的问题**：不需要实例化、不需要生命周期管理、可以在任何并发上下文调用（无需 `await`）、无共享可变状态。

### 3. 错误作为值在 UI 层流转

`FileError.conflict([NameConflict])` 携带完整冲突数据，抛出后由 UI 层决定处理方式。**解决的问题**：把「异常」变成「用户可交互的决策点」，而不是在底层偷偷替用户做决定。

### 4. 两阶段冲突检测

`FileService.transfer` 先扫一遍收集所有冲突，`.ask` 策略下抛出且**不做任何写入**。**解决的问题**：用户看到的是完整的冲突清单（而不是一个个弹窗），且确认前文件状态不变。

### 5. 弱引用捕获 + 守卫解包

```swift
Task { [weak self] in
    guard let self else { return }
    self.entries = listing
}
```

**解决的问题**：后台任务回调不会让模型泄漏；模型已销毁时安全退出而非崩溃。

### 6. 协作式取消

`FileService.list` 每 256 项 `try Task.checkCancellation()`，`filtered` 每 256 项检查 `Task.isCancelled`。**解决的问题**：用户快速切换目录/搜索词时，旧任务及时停止，不浪费 CPU。

### 7. 类型化错误 + `LocalizedError`

`FileError` 是带关联值的枚举，每个 case 有明确语义，`errorDescription` 直接给出中文提示。**解决的问题**：可模式匹配、可本地化、不依赖字符串匹配。

### 8. 声明式 UI + 命令式桥接分层

SwiftUI 负责界面描述，AppKit 只在 SwiftUI 没有对应物时出现（About 面板、工具栏自定义、`NSAlert`）。**解决的问题**：两套范式不打架，边界清晰。

---

## 16.3 需要重构的 5 个技术债

### 技术债 1：`PaneModel` 的粗粒度失效（高优先级）

`PaneModel` 有 25+ 个 `@Published` 属性，`FileRow` 只用其中 6 个，却会因任一属性变化重渲染。**加上 `attach(_:)` 里手动 `objectWillChange.send()`（WorkspaceModel.swift:933），等于全树刷新。**

**重构方向**：
- 短期：把 `renaming` / `renameText` / `searchHits` 拆成独立的小 `ObservableObject`，让 `FileRow` 只观察它需要的。
- 长期：迁移到 `@Observable`（macOS 14+），享受细粒度依赖追踪。

### 技术债 2：`FileEntry` 构造重复（中优先级）

`FileService.list`（:481-510）和 `FileService.makeEntry`（:515-541）各写了一遍约 25 行的构造逻辑，包括符号链接/别名解析块。两者已经出现 drift。

**重构方向**：合并成一个 `makeEntry(item:values:)`，`list` 复用它。

### 技术债 3：500-item 阈值魔法数字 + `sortTask` 不检查取消（中优先级）

阈值 `500` 硬编码在两处（:125、:173）。`ordered`（:143-160）内部的 `sorted { }` 不检查 `Task.isCancelled`，快速切换排序键会队列 N 个完整排序。

**重构方向**：提取 `static let asyncThreshold = 500`；在 `ordered` 的比较闭包里每 N 项检查取消。

### 技术债 4：`FileService` 里混杂模型类型（中优先级）

`FileService.swift` 838 行里约 250 行是模型/领域类型（`VolumeInfo`、`Place`、`SidebarFavorite`、`SidebarSection`、`SidebarPreferences`、`TaggedItems`、`TagGroupsResult`、`TagGroup`、`TagColor`、`FinderTag`、`NameConflict`、`FileError`），挤在服务代码里。

**重构方向**：拆出 `Models.swift`，让 `FileService.swift` 只剩服务逻辑。

### 技术债 5：错误信息不准确 + 降级路径无反馈（中优先级）

- `FileService.list` 把所有错误（含磁盘满、fd 耗尽）都报成「没有权限查看」（:474-478）。
- `FileService.rename` 在 case-insensitive 卷上误拒 case-only 重命名（:748）。
- `FileService.trash` 非原子，部分失败时用户不知情（:755-759）。
- `WorkspaceModel.transfer` 在「移入同目录」这个 no-op 情况下直接 `return`，用户按 Cmd-V 没有任何反馈（:842）。

**重构方向**：区分错误类型；用 `volumeSupportsCaseSensitiveNamesKey` 判断大小写敏感性；`trash` 返回成功/失败明细；no-op 时给 toast 提示。

---

## 16.4 一份架构检查清单

把上面的经验提炼成可复用的检查清单：

| 检查项 | 问题 | xfinder 现状 |
|---|---|---|
| 值类型优先 | 是否有不必要的 class？ | ✅ 良好 |
| 服务层无状态 | 服务层是否持有 UI 状态？ | ✅ 良好 |
| 服务层可测 | 服务函数能否脱离视图测试？ | ✅ 良好 |
| 错误类型化 | 是否有字符串错误？ | ✅ 良好 |
| 错误携带数据 | 错误是否携带足够的决策信息？ | ✅ `FileError.conflict` 做得好 |
| 弱引用捕获 | 异步回调是否捕获 `self`？ | ✅ 已用 `[weak self]` |
| 取消检查 | 长循环是否检查 `Task.isCancelled`？ | ⚠️ `ordered` 缺失 |
| 魔法数字 | 是否有硬编码阈值？ | ⚠️ `500` 出现两次 |
| 粗粒度失效 | 是否手动发 `objectWillChange`？ | ⚠️ `attach(_:)` 有 |
| 强制解包 | 是否有 `!` 强解包？ | ⚠️ `UpdateChecker` 2 处 |
| 部分失败 | 批量操作失败时报告完整吗？ | ⚠️ `trash` 不完整 |
| 持久化污染 | 构建脚本是否修改 tracked 文件？ | ⚠️ `make-app.sh` 改 `Info.plist` |

---

## 16.5 把 xfinder 的经验迁移到你的项目

如果你要写一个自己的 macOS 应用，这 8 条可以直接抄：

1. **用 `enum` + 全 `static` 函数组织服务层**，不要建 `class` 单例。
2. **服务层函数签名只用 `Sendable` 类型**，这样能自由地在 `Task.detached` 里调用。
3. **错误用带关联值的枚举**，关联值带上 UI 做决策需要的全部数据。
4. **实现 `LocalizedError`**，让 `localizedDescription` 直接可用。
5. **异步回调用 `[weak self]` + `guard let self`**。
6. **长循环里定期 `Task.checkCancellation()`**。
7. **模型类型独立成文件**，别和 service 挤在一起。
8. **UI 层只读模型、只发命令**，不在 `body` 里做副作用。

---

## 小结

- xfinder 是三层架构：视图（声明式）→ 模型（`@MainActor` 状态）→ 服务（`nonisolated` 静态函数）。
- 8 个值得模仿的模式：值类型优先、非 Actor 纯服务、错误作为值、两阶段冲突检测、弱引用捕获、协作式取消、类型化错误、声明式与命令式分层。
- 5 个技术债：粗粒度失效、`FileEntry` 构造重复、魔法数字与缺失取消检查、模型类型挤在服务文件、错误信息不准确与降级无反馈。
- 一份可复用的架构检查清单，覆盖服务层设计、并发正确性、失效粒度和打包卫生。

## 练习

1. **画架构图**：不看本章，手动画出 xfinder 的三层架构图，标出每层的代表类型和依赖方向。

2. **评估一个技术债**：选技术债 1（粗粒度失效），写出具体的重构方案：拆出哪些属性、放在哪个新类型里、`FileRow` 的初始化器怎么改、改完后 `PaneView` 的调用点要改哪些。

3. **迁移一个模式**：把「非 Actor 纯服务」这个模式应用到你自己的项目里——写一个 `enum` + `static` 函数的服务，把一个原本在 class 里的无状态方法迁过去，对比迁移前后的调用方式。

4. **补充检查清单**：上面 12 项检查表，跑一遍你的项目（或 xfinder），标记出每一项的现状，思考哪些是「现在就该修」，哪些是「以后再说」。

---

**下一章** → [第 17 章 代码评审与常见缺陷模式](17-review.md)

架构讲完了大格局，第 17 章讲细粒度的实战：用 xfinder 里真实存在的 29 个缺陷作为素材，讲怎么在代码评审里发现它们——从强解包、魔法数字，到错误处理不一致和并发陷阱。
