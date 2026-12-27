import AppKit
import SwiftUI

@MainActor
struct StatusBar: View {
    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    @EnvironmentObject private var model: WorkspaceModel
    @State private var showGitPopover = false

    var body: some View {
        let picked = pane.selectedEntries
        let bytes = picked.reduce(Int64(0)) { $0 + (($1.isDirectory || $1.size < 0) ? 0 : $1.size) }
        HStack(spacing: 10) {
            Text(L("\(pane.visible.count) 项", "\(pane.visible.count) items"))
            if !picked.isEmpty {
                Text(L("\(picked.count) 项已选 · \(FileService.formatBytes(bytes))", "\(picked.count) selected · \(FileService.formatBytes(bytes))"))
            }
            if !model.cut.isEmpty {
                Text(L("待移动 \(model.cut.count) 项 · Esc 取消", "Cut \(model.cut.count) items · Esc to cancel")).foregroundStyle(Color.accentColor)
            }
            if model.syncBrowsing {
                Button {
                    model.toggleSyncBrowsing()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(L("同步浏览"))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14), in: Capsule())
                    .foregroundStyle(Color.accentColor)
                }
                .buttonStyle(.plain)
                .help(L("点击关闭同步浏览"))
            }
            if let git = pane.gitStatus {
                Button {
                    showGitPopover.toggle()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.branch")
                        Text(git.summaryText)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        (git.changedCount > 0 ? Color.orange : Color.green).opacity(0.15),
                        in: Capsule()
                    )
                    .foregroundStyle(git.changedCount > 0 ? Color.orange : Color.green)
                }
                .buttonStyle(.plain)
                .help(L("Git 仓库状态"))
                .popover(isPresented: $showGitPopover, arrowEdge: .top) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.triangle.branch")
                                .foregroundStyle(Color.accentColor)
                            Text(git.branch).font(.headline)
                            Spacer()
                            if git.ahead > 0 { Text("↑\(git.ahead)").font(.caption).foregroundStyle(.secondary) }
                            if git.behind > 0 { Text("↓\(git.behind)").font(.caption).foregroundStyle(.secondary) }
                        }
                        FullPath(text: git.rootPath)
                        Divider()
                        if git.changedCount == 0 {
                            Text(L("工作区干净，没有未提交的变更")).font(.caption).foregroundStyle(.secondary)
                        } else {
                            HStack(spacing: 12) {
                                Text(L("已暂存 \(git.stagedCount)", "Staged \(git.stagedCount)"))
                                Text(L("未暂存 \(git.unstagedCount)", "Unstaged \(git.unstagedCount)"))
                                Text(L("未跟踪 \(git.untrackedCount)", "Untracked \(git.untrackedCount)"))
                            }
                            .font(.caption)
                        }
                        HStack(spacing: 8) {
                            Button(L("复制分支名")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(git.branch, forType: .string)
                                model.show(L("已复制分支名：\(git.branch)", "Copied branch: \(git.branch)"))
                                showGitPopover = false
                            }
                            Button(L("在终端中打开")) {
                                model.openTerminal(at: URL(fileURLWithPath: git.rootPath))
                                showGitPopover = false
                            }
                        }
                        .controlSize(.small)
                    }
                    .padding(12)
                    .frame(width: 280)
                }
            }
            if !model.showDropStack && !model.dropStack.items.isEmpty {
                Button {
                    model.showDropStack = true
                    model.save()
                } label: {
                    HStack(spacing: 3) {
                        Image(systemName: "tray.and.arrow.down.fill")
                        Text("\(L("暂存篮")) (\(model.dropStack.items.count))")
                    }
                }
                .buttonStyle(.borderless)
                .help(L("显示暂存篮"))
            }
            if picked.count > 1 {
                Button(L("查看全部路径")) { model.showPaths = true }.buttonStyle(.borderless)
            }
            FullPath(text: picked.count == 1 ? picked[0].url.path : pane.url.path)
            Button(L("复制路径")) {
                model.copyPaths(picked.isEmpty ? [pane.url] : picked.map(\.url))
            }
            .buttonStyle(.borderless)
            if let freeSpace = pane.freeSpace {
                Text(L("可用 \(FileService.formatBytes(freeSpace))", "\(FileService.formatBytes(freeSpace)) available")).foregroundStyle(.secondary)
            }
        }
        .font(.caption)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }
}

@MainActor
struct PathsSheet: View {
    @ObservedObject var pane: PaneModel
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let urls = pane.selectedEntries.map(\.url)
        VStack(alignment: .leading, spacing: 12) {
            Text(L("已选项目的路径")).font(.headline)
            List(urls, id: \.self) { url in FullPath(text: url.path) }
            HStack {
                Button(L("复制全部路径")) { model.copyPaths(urls) }.disabled(urls.isEmpty)
                Spacer()
                Button(L("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(16).frame(minWidth: 510, minHeight: 240)
    }
}

@MainActor
struct InspectorView: View {
    @ObservedObject var pane: PaneModel
    @ObservedObject private var prefs = AppPreferences.shared
    @EnvironmentObject private var model: WorkspaceModel
    @State private var folderMetrics: FolderMetrics?
    @State private var loadingMetrics = false
    @State private var checksum: String?
    @State private var checksumAlgorithm: FileService.ChecksumAlgorithm = .sha256
    @State private var expectedChecksum = ""
    @State private var loadingChecksum = false
    @State private var posixMode: UInt16?
    @State private var isLocked = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text(L("检查器")).font(.headline)
                if let entry = pane.selectedEntries.first {
                    InspectorPreviewView(entry: entry)
                    Text(entry.name).font(.body.weight(.semibold)).textSelection(.enabled)
                    if !entry.tags.isEmpty {
                        HStack(spacing: 6) {
                            ForEach(entry.tags, id: \.self) { tag in
                                HStack(spacing: 4) {
                                    Circle().fill(tagColor(tag.color)).frame(width: 8, height: 8)
                                    Text(tag.name).font(.caption)
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color(nsColor: .controlBackgroundColor), in: Capsule())
                            }
                        }
                    }
                    Divider()
                    Text(L("位置", "Location")).foregroundStyle(.secondary)
                    FullPath(text: entry.url.path)
                    Button(L("复制路径")) { model.copyPaths([entry.url]) }.buttonStyle(.borderless)
                    if let target = entry.targetPath {
                        Text(L("目标")).foregroundStyle(.secondary)
                        FullPath(text: target)
                    }
                    if entry.isDirectory {
                        if let metrics = folderMetrics {
                            Text(L("大小  \(FileService.formatBytes(metrics.totalBytes))（\(metrics.itemCount) 项）", "Size  \(FileService.formatBytes(metrics.totalBytes)) (\(metrics.itemCount) items)"))
                        } else if loadingMetrics {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(L("正在计算文件夹大小…")).foregroundStyle(.secondary)
                            }
                        } else {
                            Button(L("计算文件夹大小")) { calculateFolderSize(for: entry.url) }
                                .buttonStyle(.borderless)
                        }
                    } else if entry.isPackage && entry.size < 0 {
                        if let metrics = folderMetrics {
                            Text("\(L("大小"))  \(FileService.formatBytes(metrics.totalBytes))")
                        } else {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(L("正在计算大小…")).foregroundStyle(.secondary)
                            }
                        }
                    } else {
                        Text("\(L("大小"))  " + FileService.formatBytes(entry.size))
                    }
                    Text("\(L("种类"))  " + entry.kind)
                    if entry.created != .distantPast {
                        Text("\(L("创建"))  " + entry.created.formatted(date: .abbreviated, time: .shortened))
                    }
                    Text("\(L("修改"))  " + entry.modified.formatted(date: .abbreviated, time: .shortened))

                    Divider()
                    Toggle(L("已锁定"), isOn: Binding(
                        get: { isLocked },
                        set: { newValue in
                            do {
                                try FileService.setLocked(newValue, of: entry.url)
                                isLocked = newValue
                                model.show(newValue ? "已锁定" : "已解锁")
                            } catch {
                                model.show(error.localizedDescription)
                            }
                        }
                    ))

                    if let mode = posixMode {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(String(format: "\(L("权限"))  %04o", mode)).foregroundStyle(.secondary)
                            permissionRow(L("所有者"), shift: 6, mode: mode, url: entry.url)
                            permissionRow(L("群组"), shift: 3, mode: mode, url: entry.url)
                            permissionRow(L("其他人"), shift: 0, mode: mode, url: entry.url)
                        }
                        .font(.caption)
                    }

                    if !entry.isDirectory {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(L("校验和", "Checksum"))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Picker("", selection: $checksumAlgorithm) {
                                    ForEach(FileService.ChecksumAlgorithm.allCases) { alg in
                                        Text(alg.rawValue).tag(alg)
                                    }
                                }
                                .labelsHidden()
                                .pickerStyle(.menu)
                                .controlSize(.small)
                                .onChange(of: checksumAlgorithm) { _ in
                                    if checksum != nil || loadingChecksum {
                                        checksum = nil
                                        calculateChecksum(for: entry.url)
                                    }
                                }
                            }
                            if let checksum {
                                FullPath(text: checksum)
                                HStack(spacing: 8) {
                                    Button(L("复制校验和")) {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(checksum, forType: .string)
                                        model.show("已复制 \(checksumAlgorithm.rawValue)")
                                    }
                                    .buttonStyle(.borderless)
                                    Spacer()
                                    if !expectedChecksum.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                        let matched = expectedChecksum
                                            .trimmingCharacters(in: .whitespacesAndNewlines)
                                            .lowercased() == checksum.lowercased()
                                        Label(
                                            matched ? L("校验一致", "Match") : L("校验不一致", "Mismatch"),
                                            systemImage: matched ? "checkmark.circle.fill" : "xmark.octagon.fill"
                                        )
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(matched ? Color.green : Color.red)
                                    }
                                }
                                TextField(L("粘贴预期校验和对比…", "Paste expected hash to verify…"), text: $expectedChecksum)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.system(size: 11, design: .monospaced))
                            } else if loadingChecksum {
                                HStack(spacing: 6) {
                                    ProgressView().controlSize(.mini)
                                    Text(L("正在计算 \(checksumAlgorithm.rawValue)…", "Computing \(checksumAlgorithm.rawValue)…"))
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Button(L("计算 \(checksumAlgorithm.rawValue) 校验和", "Compute \(checksumAlgorithm.rawValue)")) {
                                    calculateChecksum(for: entry.url)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }

                    Divider()
                    HStack {
                        Button(L("快速查看")) { model.preview([entry.url]) }
                        Button(L("编辑标签…")) { model.editTags() }
                    }
                } else {
                    Text(L("选择一个文件或文件夹，查看它的完整位置和属性。")).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .font(.callout)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(prefs.resolvedBarColor ?? Color(nsColor: .windowBackgroundColor))
        .task(id: pane.selectedEntries.first?.url) {
            folderMetrics = nil
            loadingMetrics = false
            checksum = nil
            expectedChecksum = ""
            loadingChecksum = false
            guard let entry = pane.selectedEntries.first else {
                posixMode = nil
                isLocked = false
                return
            }
            let url = entry.url
            let (mode, locked) = await Task.detached(priority: .utility) {
                (FileService.posixPermissions(of: url), FileService.isLocked(url))
            }.value
            guard !Task.isCancelled else { return }
            posixMode = mode
            isLocked = locked
            if entry.isPackage && entry.size < 0 {
                calculateFolderSize(for: url)
            }
        }
    }

    private func permissionRow(_ label: String, shift: UInt16, mode: UInt16, url: URL) -> some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 48, alignment: .leading)
            permBit(L("读"), bit: 4 << shift, mode: mode, url: url)
            permBit(L("写"), bit: 2 << shift, mode: mode, url: url)
            permBit(L("执行"), bit: 1 << shift, mode: mode, url: url)
        }
    }

    private func permBit(_ title: String, bit: UInt16, mode: UInt16, url: URL) -> some View {
        Toggle(title, isOn: Binding(
            get: { (mode & bit) != 0 },
            set: { enabled in
                let next = enabled ? (mode | bit) : (mode & ~bit)
                do {
                    try FileService.setPosixPermissions(next, of: url)
                    posixMode = next
                } catch {
                    model.show("无法修改权限：" + error.localizedDescription)
                }
            }
        ))
        .toggleStyle(.checkbox)
        .controlSize(.mini)
    }

    private func calculateFolderSize(for url: URL) {
        loadingMetrics = true
        Task {
            let result = await Task.detached(priority: .utility) {
                Result { try FileService.folderMetrics(at: url) }
            }.value
            guard pane.selectedEntries.first?.url == url else { return }
            loadingMetrics = false
            switch result {
            case .success(let metrics):
                folderMetrics = metrics
            case .failure(let error):
                model.show(error.localizedDescription)
            }
        }
    }

    private func calculateChecksum(for url: URL) {
        let alg = checksumAlgorithm
        loadingChecksum = true
        Task {
            let result = await Task.detached(priority: .utility) {
                Result { try FileService.checksum(of: url, algorithm: alg) }
            }.value
            guard pane.selectedEntries.first?.url == url, checksumAlgorithm == alg else { return }
            loadingChecksum = false
            switch result {
            case .success(let digest):
                checksum = digest
            case .failure(let error):
                model.show(error.localizedDescription)
            }
        }
    }
}

@MainActor
struct TransferTargetSheet: View {
    let request: TransferTarget
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var target: UUID?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.op == .copy ? "复制到目录栏" : "移动到目录栏").font(.headline)
            Picker("目标", selection: $target) {
                ForEach(Array(model.panes.enumerated()), id: \.element.id) { index, pane in
                    if index != model.active {
                        Text("第 \(index + 1) 栏 · \(pane.url.path)").tag(Optional(pane.id))
                    }
                }
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(request.op == .copy ? "复制" : "移动") {
                    guard let destination = model.panes.first(where: { $0.id == target }) else { return }
                    model.transferTarget = nil
                    model.transfer(op: request.op, sources: request.sources, dest: destination.url)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(target == nil)
            }
        }
        .padding(16)
        .frame(minWidth: 420)
        .onAppear { target = request.defaultPane }
    }
}

@MainActor
struct ConflictSheet: View {
    let request: ConflictRequest
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("已有同名项目").font(.title3.weight(.semibold))
            Text("确认前不会写入。保留两者时，新名字会加上空格和数字。")
                .foregroundStyle(.secondary)
            List(request.items) { item in
                Text(item.name + (item.isDirectory ? " · 文件夹" : ""))
                    .font(.system(.body, design: .monospaced))
            }
            .frame(height: 140)
            HStack {
                Button("替换") { apply(.replace) }
                Button("跳过") { apply(.skip) }
                Button("保留两者") { apply(.keep) }
                Button("合并文件夹") { apply(.merge) }.disabled(!request.items.allSatisfy(\.isDirectory))
                Button("取消") { dismiss() }
            }
        }
        .padding(16)
        .frame(width: 460)
    }

    private func apply(_ policy: ConflictPolicy) {
        model.conflict = nil
        model.transfer(op: request.op, sources: request.sources, dest: request.dest, policy: policy)
    }
}

@MainActor
struct ShortcutsSheet: View {
    var embedded: Bool = false
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private struct ShortcutItem: Identifiable {
        let id = UUID()
        let keys: [String]
        let action: String
        let note: String?

        init(keys: [String], action: String, note: String? = nil) {
            self.keys = keys
            self.action = action
            self.note = note
        }
    }

    private struct ShortcutSection: Identifiable {
        let id = UUID()
        let title: String
        let symbol: String
        let tint: Color
        let items: [ShortcutItem]
    }

    private var allSections: [ShortcutSection] {
        [
            ShortcutSection(
                title: L("导航与前往", "Navigation & Go To"),
                symbol: "safari",
                tint: .blue,
                items: [
                    ShortcutItem(keys: ["⌘K", "⇧⌘O"], action: L("快速打开", "Quick Open"), note: L("收藏 / 标签 / 命令", "Favorites, Tabs & Commands")),
                    ShortcutItem(keys: ["⌘L", "⇧⌘G"], action: L("编辑路径 / 前往文件夹", "Edit Path / Go to Folder")),
                    ShortcutItem(keys: ["⌘↓", "⌘O"], action: L("进入选中文件夹 / 打开文件", "Enter Folder / Open Selected")),
                    ShortcutItem(keys: ["⌘↑"], action: L("前往上一级目录", "Enclosing Folder")),
                    ShortcutItem(keys: ["⌘[", "⌘]"], action: L("后退 / 前进", "Back / Forward")),
                    ShortcutItem(keys: ["→", "←"], action: L("展开 / 折叠文件夹", "Expand / Collapse Folder"), note: L("列表视图", "List View")),
                    ShortcutItem(keys: ["⇧⌘H"], action: L("个人目录", "Home")),
                    ShortcutItem(keys: ["⇧⌘D"], action: L("桌面", "Desktop")),
                    ShortcutItem(keys: ["⇧⌘A"], action: L("应用程序", "Applications")),
                    ShortcutItem(keys: ["⌥⌘L"], action: L("下载", "Downloads")),
                    ShortcutItem(keys: ["⌘→"], action: L("前往替身/符号链接目标", "Follow Symlink Target")),
                    ShortcutItem(keys: ["⌘R"], action: L("刷新全部目录", "Reload All Panes")),
                ]
            ),
            ShortcutSection(
                title: L("文件操作", "File Operations"),
                symbol: "doc.on.doc",
                tint: .green,
                items: [
                    ShortcutItem(keys: ["Space"], action: L("快速查看", "Quick Look Preview")),
                    ShortcutItem(keys: ["Return", "F2"], action: L("重命名", "Rename"), note: L("重命名中按 Tab / ⇧Tab 连续切换 · 多选触发批量重命名", "Tab / ⇧Tab for next/prev · Batch Rename on multi-select")),
                    ShortcutItem(keys: ["⌘C", "⌘V"], action: L("拷贝 / 粘贴", "Copy / Paste"), note: L("剪贴板图片/文本直接存为 .png / .json / .md / .txt", "Clipboard image/text pastes as .png / .json / .md / .txt")),
                    ShortcutItem(keys: ["⌥⌘V"], action: L("将项目移动到此处", "Move Item Here"), note: L("与 Finder 一致", "Finder-style Move")),
                    ShortcutItem(keys: ["⌘Z", "⇧⌘Z"], action: L("撤销 / 重做", "Undo / Redo")),
                    ShortcutItem(keys: ["⌘D"], action: L("复制副本", "Duplicate")),
                    ShortcutItem(keys: ["⇧⌘N"], action: L("新建文件夹", "New Folder")),
                    ShortcutItem(keys: ["⌥⌘N"], action: L("新建空白文件", "New File")),
                    ShortcutItem(keys: ["⌘⌫"], action: L("移到废纸篓", "Move to Trash")),
                    ShortcutItem(keys: ["⇧⌘C"], action: L("复制完整路径", "Copy POSIX Path")),
                    ShortcutItem(keys: ["Esc"], action: L("清除搜索与过滤 / 取消操作", "Clear Search, Filters & Cancel")),
                ]
            ),
            ShortcutSection(
                title: L("窗口、分栏与标签页", "Windows, Panes & Tabs"),
                symbol: "macwindow.on.rectangle",
                tint: .purple,
                items: [
                    ShortcutItem(keys: ["⌘N"], action: L("新建窗口", "New Window")),
                    ShortcutItem(keys: ["⌘T"], action: L("新建标签页", "New Tab")),
                    ShortcutItem(keys: ["⌘W"], action: L("关闭标签页", "Close Tab"), note: L("仅剩 1 个标签时关闭窗口", "Closes window on last tab")),
                    ShortcutItem(keys: ["⇧⌘T"], action: L("重新打开关闭的标签页", "Reopen Closed Tab")),
                    ShortcutItem(keys: ["⌃Tab"], action: L("切换下一个标签页", "Next Tab")),
                    ShortcutItem(keys: ["⌥⌘=", "⌥⌘−"], action: L("添加 / 关闭目录栏", "Add / Close Pane")),
                    ShortcutItem(keys: ["⌃⌘←", "⌃⌘→"], action: L("聚焦左 / 右目录栏", "Focus Left / Right Pane")),
                    ShortcutItem(keys: ["⇧⌘→"], action: L("复制到另一栏", "Copy to Other Pane")),
                    ShortcutItem(keys: ["⌥⇧⌘→"], action: L("移动到另一栏", "Move to Other Pane")),
                    ShortcutItem(keys: ["⇧⌘S"], action: L("开启 / 关闭同步浏览", "Toggle Sync Browsing")),
                ]
            ),
            ShortcutSection(
                title: L("视图、面板与效率工具", "Views, Panels & Power Tools"),
                symbol: "sparkles",
                tint: .orange,
                items: [
                    ShortcutItem(keys: ["⌘1", "⌘2", "⌘3", "⌘4"], action: L("图标 / 列表 / 分栏 / 画廊", "Icon / List / Column / Gallery")),
                    ShortcutItem(keys: ["⌘I"], action: L("右侧面板（检查器 / 剪贴板 / 暂存篮）", "Right Panel (Inspector / Clipboard / Drop Stack)"), note: L("支持原地编辑 (⌘S)、多算法校验和与可视化剪贴板历史", "Inline quick-edit (⌘S), checksums & visual clipboard")),
                    ShortcutItem(keys: ["⌘J"], action: L("视图选项", "View Options"), note: L("含文件夹大小计算开关", "Incl. Folder Size Toggle")),
                    ShortcutItem(keys: ["⇧⌘."], action: L("显示 / 隐藏隐藏文件", "Toggle Hidden Files")),
                    ShortcutItem(keys: ["⌥⌘S", "⌥⌘P", "⌥⌘T"], action: L("切换边栏 / 路径栏 / 工具栏", "Toggle Sidebar / Path / Toolbar")),
                    ShortcutItem(keys: ["⌥⌘D"], action: L("显示 / 隐藏暂存篮", "Toggle Drop Stack")),
                    ShortcutItem(keys: ["⌥⌘A"], action: L("活动日志", "Activity Log")),
                    ShortcutItem(keys: ["⇧⌘U"], action: L("分析目录占用空间", "Disk Usage Analyzer"), note: L("交互式环形图 + 占比条下钻", "Interactive ring chart + drill-down")),
                    ShortcutItem(keys: ["⌥⌘F"], action: L("查找重复文件", "Duplicate File Finder")),
                    ShortcutItem(keys: ["⌃⌘T"], action: L("在外部终端中打开", "Open in External Terminal"), note: L("支持 Terminal / iTerm2 / Warp / Ghostty", "Terminal / iTerm2 / Warp / Ghostty")),
                ]
            ),
            ShortcutSection(
                title: L("内置终端与剪贴板历史", "Built-in Terminal & Clipboard History"),
                symbol: "terminal",
                tint: .teal,
                items: [
                    ShortcutItem(keys: ["⌃`"], action: L("显示 / 隐藏底部抽屉（内置终端）", "Toggle Bottom Drawer (Terminal)"), note: L("多标签、并排分屏、双向目录同步、Hot Exit 自动恢复与快捷命令", "Multi-tab, split, bidirectional sync, Hot Exit & snippets")),
                    ShortcutItem(keys: ["⌥⌘1–9"], action: L("切换第 1–9 个终端标签页", "Switch to Terminal Tab 1–9"), note: L("底部抽屉未展开时会自动打开并聚焦", "Opens and focuses bottom terminal automatically")),
                    ShortcutItem(keys: ["⌘K", "⌘F"], action: L("终端清屏 / 终端内搜索", "Clear Terminal / Find in Terminal"), note: L("焦点在内置终端内时生效 · 支持正则与大小写匹配", "When terminal is focused · Regex & case-sensitive")),
                    ShortcutItem(keys: ["⌘+", "⌘-", "⌘0"], action: L("终端字体放大 / 缩小 / 重置", "Terminal Zoom In / Out / Reset"), note: L("焦点在内置终端内时生效（也可在设置-工具中调节）", "When terminal is focused (also in Settings → Tools)")),
                    ShortcutItem(keys: ["⇧⌘I"], action: L("插入上方选中文件路径到终端", "Insert Selected Paths into Terminal"), note: L("自动安全转义 · 也支持直接拖放文件或 ⌘V 粘贴文件", "Shell-escaped · Drag files or ⌘V file paths too")),
                    ShortcutItem(keys: ["→", "Ctrl+E"], action: L("接受灰色历史建议（自动过滤失败命令）", "Accept History Ghost Suggestion"), note: L("Tab 进行实时路径/命令补全", "Tab completes files, folders & commands")),
                    ShortcutItem(keys: ["⌘+Click"], action: L("打开终端输出中的链接或本地路径", "Open Link or Local Path in Terminal"), note: L("支持相对路径与 :行号 后缀，直接定位到上方栏", "Supports relative paths & :line suffixes")),
                    ShortcutItem(keys: ["拖选 / 双击"], action: L("终端选中文字自动复制到剪贴板", "Terminal Copy on Select (iTerm-style)"), note: L("默认开启，可在 设置 → 工具 中随时关闭", "Enabled by default; toggle in Settings → Tools")),
                    ShortcutItem(keys: ["⌃⌘V"], action: L("打开右侧剪贴板历史并搜索", "Open Clipboard History & Search"), note: L("支持截图离线 OCR 搜字、JSON 美化、颜色多格式复制", "Offline image OCR search, Pretty JSON & color formats")),
                    ShortcutItem(keys: ["↑", "↓", "Return", "⌘S"], action: L("剪贴板键盘导航 / 复制 / 存为文件", "Clipboard Navigate / Copy / Save to Folder"), note: L("剪贴板搜索框聚焦时生效 · 也支持卡片直接拖进文件夹", "When clipboard search is focused · Drag cards into folders")),
                ]
            ),
        ]
    }

    private var filteredSections: [ShortcutSection] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return allSections }
        return allSections.compactMap { section in
            let matches = section.items.filter { item in
                item.action.lowercased().contains(q)
                    || (item.note?.lowercased().contains(q) ?? false)
                    || item.keys.joined(separator: " ").lowercased().contains(q)
                    || section.title.lowercased().contains(q)
            }
            guard !matches.isEmpty else { return nil }
            return ShortcutSection(title: section.title, symbol: section.symbol, tint: section.tint, items: matches)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if embedded {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    TextField(L("搜索快捷键或功能…", "Filter shortcuts…"), text: $query)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12))
                    if !query.isEmpty {
                        Button { query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))
            } else {
                HStack(spacing: 10) {
                    Image(systemName: "keyboard.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L("xfinder 快捷键指南", "xfinder Keyboard Shortcuts"))
                            .font(.headline)
                        Text(L("与 macOS Finder 操作习惯一致，并内置多栏与效率增强", "Aligned with macOS Finder with multi-pane & power-user enhancements"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    HStack(spacing: 5) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        TextField(L("搜索快捷键或功能…", "Filter shortcuts…"), text: $query)
                            .textFieldStyle(.plain)
                            .font(.system(size: 12))
                            .frame(width: 170)
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor), lineWidth: 0.75))

                    Button(L("完成")) { dismiss() }
                        .keyboardShortcut(.cancelAction)
                }

                Divider()
            }

            if filteredSections.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                    Text(L("没有匹配的快捷键", "No matching shortcuts"))
                        .font(.subheadline.weight(.medium))
                    Text(L("试试搜索“标签”、“移动”、“预览”或“⌘”", "Try searching for \"Tab\", \"Move\", \"Preview\", or \"⌘\""))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: embedded
                            ? [GridItem(.flexible())]
                            : [
                                GridItem(.flexible(minimum: 320), spacing: 14, alignment: .top),
                                GridItem(.flexible(minimum: 320), spacing: 14, alignment: .top),
                            ],
                        alignment: .leading,
                        spacing: 14
                    ) {
                        ForEach(filteredSections) { section in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 6) {
                                    Image(systemName: section.symbol)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(section.tint)
                                        .frame(width: 22, height: 22)
                                        .background(section.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 6))
                                    Text(section.title)
                                        .font(.system(size: 13, weight: .semibold))
                                    Spacer()
                                }

                                VStack(spacing: 0) {
                                    ForEach(Array(section.items.enumerated()), id: \.element.id) { idx, item in
                                        HStack(spacing: 8) {
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(item.action)
                                                    .font(.system(size: 12.5))
                                                    .lineLimit(1)
                                                if let note = item.note {
                                                    Text(note)
                                                        .font(.system(size: 10.5))
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                }
                                            }
                                            .frame(maxWidth: .infinity, alignment: .leading)

                                            HStack(spacing: 4) {
                                                ForEach(item.keys, id: \.self) { key in
                                                    ShortcutKeycap(label: key)
                                                }
                                            }
                                            .fixedSize()
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        if idx < section.items.count - 1 {
                                            Divider().padding(.leading, 10)
                                        }
                                    }
                                }
                                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9)
                                        .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 0.75)
                                )
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            Divider()

            HStack(spacing: 14) {
                Label(L("剪贴板截图/文本可直接 ⌘V 粘贴为文件", "Press ⌘V to paste clipboard images or text directly as files"), systemImage: "sparkles")
                Spacer()
                Label(L("按住 ⌥ 拖动可拷贝 · 直接键入字母快速定位", "Hold ⌥ while dragging to copy · Type letters to jump"), systemImage: "lightbulb")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(embedded ? 16 : 18)
        .frame(width: embedded ? nil : 760, height: embedded ? nil : 590)
    }
}

private struct ShortcutKeycap: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .foregroundStyle(.primary)
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
            .overlay(
                RoundedRectangle(cornerRadius: 5)
                    .stroke(Color(nsColor: .separatorColor), lineWidth: 0.8)
            )
            .shadow(color: .black.opacity(0.08), radius: 0.5, x: 0, y: 1)
    }
}

@MainActor
struct EncryptedZipSheet: View {
    let request: EncryptedZipRequest
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var confirm = ""
    @State private var reveal = false

    private var canSubmit: Bool {
        !password.isEmpty && password == confirm
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "lock.doc.fill")
                    .foregroundStyle(Color.accentColor)
                Text(L("加密压缩为 ZIP", "Create Encrypted ZIP"))
                    .font(.headline)
            }
            Text(L(
                "将为 \(request.urls.count) 个项目创建受密码保护的 ZIP 归档（存放在同级目录）。",
                "Creates a password-protected ZIP archive for \(request.urls.count) item(s) in the same folder."
            ))
            .font(.caption)
            .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 8) {
                if reveal {
                    TextField(L("输入密码", "Password"), text: $password)
                        .textFieldStyle(.roundedBorder)
                    TextField(L("再次确认密码", "Confirm password"), text: $confirm)
                        .textFieldStyle(.roundedBorder)
                } else {
                    SecureField(L("输入密码", "Password"), text: $password)
                        .textFieldStyle(.roundedBorder)
                    SecureField(L("再次确认密码", "Confirm password"), text: $confirm)
                        .textFieldStyle(.roundedBorder)
                }
                HStack {
                    Toggle(L("显示密码", "Show password"), isOn: $reveal)
                        .toggleStyle(.checkbox)
                        .controlSize(.small)
                    Spacer()
                    if !confirm.isEmpty && password != confirm {
                        Text(L("两次输入的密码不一致", "Passwords do not match"))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            }

            HStack {
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("创建加密 ZIP", "Create Encrypted ZIP")) {
                    model.compressWithPassword(request.urls, in: request.directory, password: password)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!canSubmit)
            }
        }
        .padding(18)
        .frame(width: 390)
    }
}
