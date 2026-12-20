# 《Swift 入门与最佳实践》写作规范

本文件是本书各章的内部写作约定，供续写新章时对齐风格。

## 基本信息

- **书名**：《Swift 入门与最佳实践 —— 以 xfinder 为例》
- **体裁**：面向「有编程经验、但没写过 Swift」的读者的教程 + 最佳实践手册
- **语言**：中文正文，代码、API 名、类型名保留英文原样
- **贯穿案例**：xfinder 仓库中的 xfinder —— 一个用 SwiftUI + AppKit 写的 macOS 多栏文件管理器
- **篇幅**：单章 2000–4000 字

## 章节标准结构

每章按下列骨架组织，标题可微调但要素不可缺：

1. `# 第 N 章 标题`
2. **开篇导语**：2–4 段，说明这一章要解决什么真实问题。**必须落到 xfinder 的具体场景**，不要写"本章介绍 X"这种空话。
3. `## 本章目标` —— 3–6 条可检验的学习目标，用「读者读完能……」的句式。
4. `## 前置知识` —— 列出依赖的章节。
5. 正文若干 `##` 小节。
6. `## 小结` —— 5–8 条要点，形式为可执行的规则而非概括。
7. `## 练习` —— 3–5 个基于 xfinder 代码的动手题，题目要具体到文件和大致位置。

## 每个小节的推荐骨架

```
概念讲解（3–6 段，密度优先，不要罗列 API 文档）
  ↓
xfinder 真实代码（带 文件:行号 标注）
  ↓
「为什么这样写」—— 解释设计动机与替代方案
  ↓
最佳实践（✅ 形式）
  ↓
反例（❌ 形式，来自 xfinder 的真实代码或典型错误）
```

## 代码规范

- 代码块必须标注语言：` ```swift `、` ```bash `、` ```json ` 等
- **所有引用 xfinder 的代码必须是真实存在的代码**。写作前先用 Read 工具核对，引用时在代码块下方或上文标注 `文件路径:行号`
- 引用代码片段允许省略无关行，用 `// ...` 表示省略，但**不得改动被引用的逻辑**
- 需要展示「如果写成反面会怎样」时，用 `// ❌ 反例` 和 `// ✅ 正例` 两个代码块对照，不要把反例伪装成 xfinder 的真实代码
- 涉及行号时，格式：`macos/Sources/XFinder/FileService.swift:652`
- 不要编造 API。SwiftUI/AppKit 的 API 以 macOS 13 SDK 为准；若不确定某 API 在 macOS 13 是否可用，标注 `// macOS 14+`

## 排版规范

- 中文与英文/数字之间留一个空格（`Swift 5.9`、`约 500 项`、`macOS 13`）
- 中文使用全角标点，代码内保持半角
- 强调用 `**粗体**`，不要用下划线或斜体（斜体留给代码标识符）
- 不用 emoji
- 表格用于对比，代码用于具体写法，列表用于并列要点
- 章节之间不画分隔线，靠标题层级区分

## 语气

- 面向同行，讲「为什么」多于讲「是什么」
- 允许直接指出 xfinder 中的不足与缺陷，但要给出具体场景和后果，不做人身评价
- 避免"非常简单""显而易见""只需要"这类空洞措辞
- 每章至少有一处「如果当年我知道这个，能省两天」级别的具体洞见

## 反面案例的真实来源

本书的反例来自对 xfinder 的真实代码审查，以下均为已核实的问题：

| 问题 | 位置 |
|---|---|
| `List(selection:)` 与 `onTapGesture` 双写选择状态 | `WorkspaceView.swift:1035` + `:1264` |
| `cut` 为全局静态，跨窗口互相取消 | `WorkspaceModel.swift:352` |
| 硬编码版本号回退值 `0.2.0`（实际已 0.3.0） | `XFinderApp.swift:142`、`:172` |
| 构建脚本改写被 Git 跟踪的 `Info.plist` | `macos/scripts/make-app.sh:23` |
| `Info.plist` 缺 `NSAppleEventsUsageDescription` | `macos/Info.plist` |
| `model.cut.contains` 在每行渲染时做 O(n) 数组查找 | `WorkspaceView.swift:1039`、`:1074` |
| `save()` 在拖拽列宽时每帧重新编码整个布局 | `WorkspaceModel.swift:768-771`、`:1089` |
| `loading = false` 早于异步排序/筛选完成 | `WorkspaceModel.swift:227` |
| `NSMetadataQuery` 在启动时崩溃（已改用 `mdfind`） | `SpotlightTagQuery.swift:33` |
| `swift test` 因测试文件崩溃而整体红灯 | `macos/Tests/RealHierarchyClickTests.swift:32-38` |
| `UTType(filenameExtension:)` 在缓存查找之前调用 | `WorkspaceView.swift:1316` |
| 每栏常驻筛选框，与 Finder 的工具栏搜索模型不符 | `WorkspaceView.swift:926` |

## 文件命名

`book/NN-章节名.md`，两位数字前缀，正文顶部为一级标题。
