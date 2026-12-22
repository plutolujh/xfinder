import AppKit
import SwiftUI

@MainActor
struct StatusBar: View {
    @ObservedObject var pane: PaneModel
    @EnvironmentObject private var model: WorkspaceModel

    var body: some View {
        let picked = pane.selectedEntries
        let bytes = picked.reduce(Int64(0)) { $0 + ($1.isDirectory ? 0 : $1.size) }
        HStack(spacing: 10) {
            Text("\(pane.visible.count) 项")
            if !picked.isEmpty {
                Text("\(picked.count) 项已选 · \(FileService.formatBytes(bytes))")
            }
            if !model.cut.isEmpty {
                Text("待移动 \(model.cut.count) 项 · Esc 取消").foregroundStyle(Color.accentColor)
            }
            if picked.count > 1 {
                Button("查看全部路径") { model.showPaths = true }.buttonStyle(.borderless)
            }
            FullPath(text: picked.count == 1 ? picked[0].url.path : pane.url.path)
            Button("复制路径") {
                model.copyPaths(picked.isEmpty ? [pane.url] : picked.map(\.url))
            }
            .buttonStyle(.borderless)
            if let freeSpace = pane.freeSpace {
                Text("可用 \(FileService.formatBytes(freeSpace))").foregroundStyle(.secondary)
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
            Text("已选项目的路径").font(.headline)
            List(urls, id: \.self) { url in FullPath(text: url.path) }
            HStack {
                Button("复制全部路径") { model.copyPaths(urls) }.disabled(urls.isEmpty)
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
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
                Text("检查器").font(.headline)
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
                    Text("位置").foregroundStyle(.secondary)
                    FullPath(text: entry.url.path)
                    Button("复制路径") { model.copyPaths([entry.url]) }.buttonStyle(.borderless)
                    if let target = entry.targetPath {
                        Text("目标").foregroundStyle(.secondary)
                        FullPath(text: target)
                    }
                    if entry.isDirectory {
                        if let metrics = folderMetrics {
                            Text("大小  \(FileService.formatBytes(metrics.totalBytes))（\(metrics.itemCount) 项）")
                        } else if loadingMetrics {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("正在计算文件夹大小…").foregroundStyle(.secondary)
                            }
                        } else {
                            Button("计算文件夹大小") { calculateFolderSize(for: entry.url) }
                                .buttonStyle(.borderless)
                        }
                    } else {
                        Text("大小  " + FileService.formatBytes(entry.size))
                    }
                    Text("种类  " + entry.kind)
                    if entry.created != .distantPast {
                        Text("创建  " + entry.created.formatted(date: .abbreviated, time: .shortened))
                    }
                    Text("修改  " + entry.modified.formatted(date: .abbreviated, time: .shortened))

                    Divider()
                    Toggle("已锁定", isOn: Binding(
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
                            Text(String(format: "权限  %04o", mode)).foregroundStyle(.secondary)
                            permissionRow("所有者", shift: 6, mode: mode, url: entry.url)
                            permissionRow("群组", shift: 3, mode: mode, url: entry.url)
                            permissionRow("其他人", shift: 0, mode: mode, url: entry.url)
                        }
                        .font(.caption)
                    }

                    if !entry.isDirectory {
                        Divider()
                        if let checksum {
                            Text("SHA-256").foregroundStyle(.secondary)
                            FullPath(text: checksum)
                            Button("复制校验和") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(checksum, forType: .string)
                                model.show("已复制 SHA-256")
                            }
                            .buttonStyle(.borderless)
                        } else if loadingChecksum {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.mini)
                                Text("正在计算 SHA-256…").foregroundStyle(.secondary)
                            }
                        } else {
                            Button("计算 SHA-256 校验和") { calculateChecksum(for: entry.url) }
                                .buttonStyle(.borderless)
                        }
                    }

                    Divider()
                    HStack {
                        Button("快速查看") { model.preview([entry.url]) }
                        Button("编辑标签…") { model.editTags() }
                    }
                } else {
                    Text("选择一个文件或文件夹，查看它的完整位置和属性。").foregroundStyle(.secondary)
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
            guard let url = pane.selectedEntries.first?.url else {
                posixMode = nil
                isLocked = false
                return
            }
            let (mode, locked) = await Task.detached(priority: .utility) {
                (FileService.posixPermissions(of: url), FileService.isLocked(url))
            }.value
            guard !Task.isCancelled else { return }
            posixMode = mode
            isLocked = locked
        }
    }

    private func permissionRow(_ label: String, shift: UInt16, mode: UInt16, url: URL) -> some View {
        HStack(spacing: 8) {
            Text(label).frame(width: 44, alignment: .leading)
            permBit("读", bit: 4 << shift, mode: mode, url: url)
            permBit("写", bit: 2 << shift, mode: mode, url: url)
            permBit("执行", bit: 1 << shift, mode: mode, url: url)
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
