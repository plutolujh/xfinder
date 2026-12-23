import AppKit
import SwiftUI

@MainActor
struct StatusBar: View {
    @ObservedObject var pane: PaneModel
    @EnvironmentObject private var model: WorkspaceModel
    @ObservedObject private var themeStore = AppThemeStore.shared
    @State private var showGitPopover = false
    @State private var showThemePopover = false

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
            let activeTheme = themeStore.activeTheme
            if activeTheme == .winterChristmas {
                Button {
                    themeStore.triggerChristmasEasterEgg()
                } label: {
                    Image(systemName: "gift.fill")
                        .foregroundStyle(Color(red: 0.86, green: 0.24, blue: 0.26))
                }
                .buttonStyle(.plain)
                .help(L("拆开圣诞彩蛋", "Open Christmas Surprise"))
            }
            Button {
                showThemePopover.toggle()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: activeTheme.symbol)
                    Text(activeTheme.displayName)
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(activeTheme.badgeAccent.opacity(0.13), in: Capsule())
                .foregroundStyle(activeTheme == .native ? Color.secondary : activeTheme.badgeAccent)
            }
            .buttonStyle(.plain)
            .help(L("外观皮肤", "Appearance & Theme"))
            .popover(isPresented: $showThemePopover, arrowEdge: .top) {
                ThemePickerPopover(themeStore: themeStore)
            }
        }
        .font(.caption)
        .lineLimit(1)
        .padding(.horizontal, 10)
        .frame(height: 30)
        .background(Color(nsColor: .windowBackgroundColor))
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
    @EnvironmentObject private var model: WorkspaceModel
    @State private var folderMetrics: FolderMetrics?
    @State private var loadingMetrics = false
    @State private var checksum: String?
    @State private var loadingChecksum = false
    @State private var posixMode: UInt16?
    @State private var isLocked = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 9) {
                Text(L("检查器")).font(.headline)
                if let entry = pane.selectedEntries.first {
                    HStack {
                        Spacer(minLength: 0)
                        FileThumbnailView(entry: entry, size: 88)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 4)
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
                        if let checksum {
                            Text("SHA-256").foregroundStyle(.secondary)
                            FullPath(text: checksum)
                            Button(L("复制校验和")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(checksum, forType: .string)
                                model.show("已复制 SHA-256")
                            }
                            .buttonStyle(.borderless)
                        } else if loadingChecksum {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text(L("正在计算 SHA-256…")).foregroundStyle(.secondary)
                            }
                        } else {
                            Button(L("计算 SHA-256 校验和")) { calculateChecksum(for: entry.url) }
                                .buttonStyle(.borderless)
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
        .background(Color(nsColor: .windowBackgroundColor))
        .task(id: pane.selectedEntries.first?.url) {
            folderMetrics = nil
            loadingMetrics = false
            checksum = nil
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
        loadingChecksum = true
        Task {
            let result = await Task.detached(priority: .utility) {
                Result { try FileService.sha256(of: url) }
            }.value
            guard pane.selectedEntries.first?.url == url else { return }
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
