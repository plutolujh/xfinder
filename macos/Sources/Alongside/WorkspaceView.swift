import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WorkspaceView: View {
    @EnvironmentObject private var model: WorkspaceModel
    @State private var about = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if model.showSidebar {
                    SidebarView()
                        .frame(width: 220)
                    Divider()
                }
                HStack(spacing: 0) {
                    ForEach(Array(model.visiblePanes.enumerated()), id: \.element.id) { index, pane in
                        PaneView(pane: pane, index: index)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        if index < model.paneCount - 1 { Divider() }
                    }
                }
            }
            if model.showStatus { StatusBar() }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .background(PreviewAnchor().frame(width: 0, height: 0))
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                Text(toast)
                    .font(.callout)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(.black.opacity(0.82), in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.bottom, 36)
            }
        }
        .toolbar { toolbar }
        .sheet(item: $model.conflict) { request in
            ConflictSheet(request: request)
        }
        .alert("Alongside", isPresented: $about) {
            Button("知道了", role: .cancel) {}
        } message: {
            Text("每栏顶部都有完整路径，两个目录可以并排复制和移动。⌘L 编辑路径，⇧⌘C 复制路径，⇧⌘→ 复制到另一栏，空格预览，F2 重命名。")
        }
        .onAppear { installKeys() }
        .onReceive(NotificationCenter.default.publisher(for: .alongsideAbout)) { _ in about = true }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.current.back() } label: { Image(systemName: "chevron.left") }
                .help("后退")
                .disabled(!model.current.canBack)
            Button { model.current.forward() } label: { Image(systemName: "chevron.right") }
                .help("前进")
                .disabled(!model.current.canForward)
            Button { model.current.goUp() } label: { Image(systemName: "arrow.up") }
                .help("上一级")
            Button { model.reloadAll() } label: { Image(systemName: "arrow.clockwise") }
                .help("刷新")
        }
        ToolbarItemGroup {
            Button { model.current.view = "icon" } label: { Image(systemName: "square.grid.2x2") }
                .help("图标")
            Button { model.current.view = "list" } label: { Image(systemName: "list.bullet") }
                .help("列表")
            Slider(value: $model.iconSize, in: 14...40) { Text("图标大小") }
                .frame(width: 90)
                .help("图标大小")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button("复制路径") { model.copyPaths() }
            Button("复制到另一栏") { model.sendToOther(.copy) }
            Button("移动到另一栏") { model.sendToOther(.move) }
            Button { model.create(folder: true) } label: { Image(systemName: "folder.badge.plus") }
                .help("新建文件夹")
            Button { model.create(folder: false) } label: { Image(systemName: "plus") }
                .help("新建文件")
        }
    }

    private func installKeys() {
        guard !KeyMonitor.installed else { return }
        KeyMonitor.installed = true
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 {
                model.cut = []
                model.current.editingPath = false
                model.current.renaming = nil
                return nil
            }
            if NSApp.keyWindow?.firstResponder is NSTextView { return event }
            if event.modifierFlags.contains(.command) { return event }
            switch event.keyCode {
            case 49:
                let urls = model.current.selectedEntries.map(\.url)
                if !urls.isEmpty { QuickLookBridge.shared.show(urls) }
                return nil
            case 120:
                if let entry = model.current.selectedEntries.first {
                    model.current.renaming = entry.url
                    model.current.renameText = entry.name
                }
                return nil
            case 36, 76:
                if model.current.selectedEntries.count == 1 {
                    model.openSelected()
                }
                return nil
            case 125, 126:
                model.moveCursor(event.keyCode == 125 ? 1 : -1, extend: event.modifierFlags.contains(.shift))
                return nil
            default:
                return event
            }
        }
    }
}

extension Notification.Name {
    static let alongsideAbout = Notification.Name("alongsideAbout")
}

struct SidebarView: View {
    @EnvironmentObject private var model: WorkspaceModel

    var body: some View {
        List {
            Section("个人收藏") {
                ForEach(model.favorites) { place in
                    Button {
                        model.openPlace(place.url, inOther: NSEvent.modifierFlags.contains(.command))
                    } label: {
                        Label(place.name, systemImage: "star")
                    }
                    .buttonStyle(.plain)
                    .help(place.url.path)
                }
            }
            Section("位置") {
                ForEach(model.volumes) { volume in
                    Button {
                        model.openPlace(volume.url, inOther: NSEvent.modifierFlags.contains(.command))
                    } label: {
                        HStack {
                            Label(volume.name, systemImage: "internaldrive")
                            Spacer()
                            Text(FileService.formatBytes(volume.free))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(volume.url.path)
                }
            }
        }
        .listStyle(.sidebar)
    }
}

struct PaneView: View {
    @ObservedObject var pane: PaneModel
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel
    @State private var dropTarget = false

    var body: some View {
        VStack(spacing: 0) {
            if model.showPathBar { PathBar(pane: pane, index: index) }
            Group {
                if let error = pane.error {
                    VStack(spacing: 8) {
                        Text(error).font(.headline)
                        Text("可以返回上一级，或重新输入路径。")
                            .foregroundStyle(.secondary)
                        HStack {
                            Button("返回上一级") { pane.goUp() }
                            Button("编辑路径") {
                                pane.editingPath = true
                                pane.editText = pane.url.path
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if pane.visible.isEmpty {
                    VStack(spacing: 6) {
                        Text(pane.filter.isEmpty ? "此文件夹是空的" : "没有符合筛选的项目")
                            .font(.headline)
                        Text(pane.filter.isEmpty ? "可以从另一栏复制文件过来。" : "地址栏路径没有改变。")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if pane.view == "icon" {
                    iconGrid
                } else {
                    listBody
                }
            }
        }
        .background(model.active == index ? Color.accentColor.opacity(0.04) : Color(nsColor: .controlBackgroundColor))
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(model.active == index ? Color.accentColor : .clear)
                .frame(width: 3)
        }
        .overlay {
            if dropTarget {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, lineWidth: 2)
                    .padding(4)
            }
        }
        .onTapGesture { model.focus(index) }
        .onDrop(of: [UTType.fileURL, UTType.plainText], isTargeted: $dropTarget) { providers in
            model.acceptDrop(providers, dest: pane.url)
            return true
        }
    }

    private var listBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                sortButton("名称", "name").frame(maxWidth: .infinity, alignment: .leading)
                sortButton("修改日期", "mtime").frame(width: 128, alignment: .leading)
                sortButton("大小", "size").frame(width: 72, alignment: .trailing)
                sortButton("种类", "kind").frame(width: 110, alignment: .leading)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .frame(height: 26)
            Divider()
            List(selection: $pane.selection) {
                ForEach(pane.visible) { entry in
                    FileRow(entry: entry, pane: pane, iconSize: model.iconSize)
                        .tag(entry.url)
                        .opacity(model.cut.contains(entry.url) ? 0.4 : 1)
                        .onDrag {
                            model.dragURLs = pane.selection.contains(entry.url) ? Array(pane.selection) : [entry.url]
                            return NSItemProvider(object: entry.url as NSURL)
                        }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
        }
    }

    private var iconGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: max(72, model.iconSize * 3.2)))], spacing: 12) {
                ForEach(pane.visible) { entry in
                    VStack(spacing: 6) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                            .resizable()
                            .frame(width: model.iconSize * 1.8, height: model.iconSize * 1.8)
                        Text(entry.name)
                            .font(.caption)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(6)
                    .background(pane.selection.contains(entry.url) ? Color.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 8))
                    .opacity(model.cut.contains(entry.url) ? 0.4 : 1)
                    .onTapGesture { model.focus(index); pane.selection = [entry.url] }
                    .onTapGesture(count: 2) { model.open(entry) }
                }
            }
            .padding(12)
        }
    }

    private func sortButton(_ title: String, _ key: String) -> some View {
        Button(title) {
            if pane.sortKey == key { pane.sortAscending.toggle() } else {
                pane.sortKey = key
                pane.sortAscending = true
            }
        }
        .buttonStyle(.plain)
    }
}

struct FileRow: View {
    let entry: FileEntry
    @ObservedObject var pane: PaneModel
    let iconSize: Double
    @EnvironmentObject private var model: WorkspaceModel

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: entry.url.path))
                .resizable()
                .frame(width: iconSize, height: iconSize)
            if pane.renaming == entry.url {
                TextField("名称", text: $pane.renameText)
                    .onSubmit { model.commitRename() }
                    .textFieldStyle(.roundedBorder)
            } else {
                Text(entry.name)
                    .lineLimit(1)
                    .onTapGesture(count: 2) { model.open(entry) }
            }
            Spacer(minLength: 8)
            Text(entry.modified, format: .relative(presentation: .named))
                .frame(width: 120, alignment: .leading)
                .foregroundStyle(.secondary)
            Text(entry.isDirectory && !entry.isSymlink ? "目录" : FileService.formatBytes(entry.size))
                .frame(width: 64, alignment: .trailing)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            Text(entry.kind)
                .frame(width: 110, alignment: .leading)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .contextMenu {
            Button("打开") { model.open(entry) }
            Button("复制路径") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(entry.url.path, forType: .string)
                model.show("已复制路径")
            }
            Button("复制到另一栏") { pane.selection = [entry.url]; model.sendToOther(.copy) }
            Button("移动到另一栏") { pane.selection = [entry.url]; model.sendToOther(.move) }
            Divider()
            Button("重新命名") {
                pane.selection = [entry.url]
                pane.renaming = entry.url
                pane.renameText = entry.name
            }
            Button("在终端中打开") { model.openTerminal(at: entry.isDirectory ? entry.url : entry.url.deletingLastPathComponent()) }
            Button("移到废纸篓") {
                pane.selection = [entry.url]
                model.trashSelection()
            }
        }
    }
}

struct SiblingMenu: View {
    let url: URL
    let navigate: (URL) -> Void
    @State private var items: [FileEntry] = []

    var body: some View {
        Menu {
            if items.isEmpty {
                Button("没有同级文件夹") {}.disabled(true)
            } else {
                ForEach(items) { item in
                    Button(item.name) { navigate(item.url) }
                }
            }
        } label: {
            Image(systemName: "chevron.right")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .frame(width: 18)
        .onHover { hovering in
            if hovering && items.isEmpty {
                items = FileService.siblings(of: url)
            }
        }
    }
}

struct PathBar: View {
    @ObservedObject var pane: PaneModel
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(Color.accentColor)
                    .onDrag {
                        model.dragNavigate = pane.url
                        return NSItemProvider(object: pane.url as NSURL)
                    }
                if model.colliding(index), !pane.parentName.isEmpty {
                    Text("\(pane.parentName) / \(pane.leafName)")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.16), in: Capsule())
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 0) {
                        let segs = FileService.breadcrumb(for: pane.url)
                        ForEach(Array(segs.enumerated()), id: \.offset) { offset, seg in
                            Button(seg.name) { model.focus(index); pane.navigate(seg.url) }
                                .buttonStyle(.plain)
                                .font(offset == segs.count - 1 ? .body.weight(.semibold) : .body)
                            if offset < segs.count - 1 {
                                SiblingMenu(url: seg.url) { pane.navigate($0) }
                            }
                        }
                    }
                }
                if FileService.isReadOnly(pane.url) {
                    Text("只读")
                        .font(.caption2)
                        .foregroundStyle(.red)
                }
                Button("复制路径") { model.focus(index); model.copyPaths() }
                    .buttonStyle(.borderless)
            }
            if pane.editingPath {
                TextField("完整路径", text: $pane.editText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onSubmit { model.go(raw: pane.editText, pane: pane) }
                    .onAppear { pane.suggestions = FileService.complete(prefix: pane.editText, base: pane.url) }
                    .onChange(of: pane.editText) { text in
                        pane.suggestions = FileService.complete(prefix: text, base: pane.url)
                    }
                if !pane.suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(pane.suggestions, id: \.path) { url in
                            Button(url.path) { model.go(raw: url.path, pane: pane) }
                                .buttonStyle(.plain)
                                .font(.system(.caption, design: .monospaced))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 3)
                        }
                    }
                    .padding(6)
                    .background(.background, in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.secondary.opacity(0.3)))
                }
            } else {
                Button(pane.url.path) {
                    pane.editingPath = true
                    pane.editText = pane.url.path
                }
                .buttonStyle(.plain)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .help("点击编辑完整路径")
            }
            if pane.selectedEntries.count == 1, let entry = pane.selectedEntries.first {
                HStack(spacing: 6) {
                    Image(systemName: entry.isDirectory ? "folder" : "doc")
                    Text(entry.name).fontWeight(.semibold).lineLimit(1)
                    Text(entry.url.path)
                        .font(.system(.caption, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    if let target = entry.targetPath {
                        Text("→ \(target)")
                            .font(.caption)
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Button("复制") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(entry.url.path, forType: .string)
                        model.show("已复制路径")
                    }
                    .buttonStyle(.borderless)
                }
            } else if pane.selectedEntries.count > 1 {
                HStack {
                    Text("\(pane.selectedEntries.count) 项")
                    Spacer()
                    Button("复制全部路径") { model.copyPaths() }.buttonStyle(.borderless)
                }
                .font(.caption)
            }
            HStack {
                Text("筛选")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("当前文件夹", text: $pane.filter)
                    .textFieldStyle(.roundedBorder)
                Button("搜索") { model.focus(index); model.searchCurrent() }
                if pane.searchHits != nil {
                    Button("清除") { pane.searchHits = nil }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(model.active == index ? Color.accentColor.opacity(0.06) : Color.clear)
    }
}

struct StatusBar: View {
    @EnvironmentObject private var model: WorkspaceModel

    var body: some View {
        let pane = model.current
        let picked = pane.selectedEntries
        let path = picked.count == 1 ? picked[0].url.path : pane.url.path
        HStack(spacing: 10) {
            Text("\(pane.visible.count) 项")
            if !picked.isEmpty {
                Text("\(picked.count) 项已选")
            }
            if !model.cut.isEmpty {
                Text("待移动 \(model.cut.count) 项 · Esc 取消")
                    .foregroundStyle(Color.accentColor)
            }
            Text(path)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("复制路径") { model.copyPaths() }
                .buttonStyle(.borderless)
            Text("可用 \(FileService.formatBytes(FileService.freeSpace(at: pane.url)))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .font(.caption)
        .padding(.horizontal, 10)
        .frame(height: 28)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .top) { Divider() }
    }
}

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
                Button("合并文件夹") { apply(.merge) }
                Button("取消") { dismiss() }
            }
        }
        .padding(16)
        .frame(width: 460)
    }

    private func apply(_ policy: ConflictPolicy) {
        dismiss()
        model.transfer(op: request.op, sources: request.sources, dest: request.dest, policy: policy)
    }
}

extension WorkspaceModel {
    func open(_ entry: FileEntry) {
        focusPane(of: entry)
        if entry.isDirectory {
            let dest = entry.isSymlink ? URL(fileURLWithPath: entry.targetPath ?? entry.url.path) : entry.url
            current.navigate(dest)
        } else {
            NSWorkspace.shared.open(entry.url)
        }
    }

    func openSelected() {
        guard let entry = current.selectedEntries.first else { return }
        open(entry)
    }

    func moveCursor(_ step: Int, extend: Bool) {
        let rows = current.visible
        guard !rows.isEmpty else { return }
        let currentIndex = rows.firstIndex { current.selection.contains($0.url) } ?? 0
        let next = min(rows.count - 1, max(0, currentIndex + step))
        if extend {
            current.selection.insert(rows[next].url)
        } else {
            current.selection = [rows[next].url]
        }
    }

    func openTerminal(at url: URL) {
        let quoted = "'" + url.path.replacingOccurrences(of: "'", with: "'\\''") + "'"
        let source = "tell application \"Terminal\" to do script \"cd \(quoted)\""
        var error: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&error)
        if error != nil {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString("cd \(quoted)", forType: .string)
            show("终端没有打开，已复制 cd 命令")
        }
    }

    func acceptDrop(_ providers: [NSItemProvider], dest: URL) {
        let copy = NSEvent.modifierFlags.contains(.option)
        if let navigate = dragNavigate {
            dragNavigate = nil
            if let pane = visiblePanes.first(where: { $0.url == dest }) ?? visiblePanes.first {
                pane.navigate(navigate)
            }
            return
        }
        if !dragURLs.isEmpty {
            let urls = dragURLs
            dragURLs = []
            transfer(op: copy ? .copy : .move, sources: urls, dest: dest)
            return
        }
        Task {
            var urls: [URL] = []
            for provider in providers {
                if let url = await loadURL(provider) { urls.append(url) }
            }
            await MainActor.run {
                self.transfer(op: copy ? .copy : .move, sources: urls, dest: dest)
            }
        }
    }

    private func focusPane(of entry: FileEntry) {
        if let index = visiblePanes.firstIndex(where: { $0.selection.contains(entry.url) || $0.url == entry.url.deletingLastPathComponent() }) {
            focus(index)
        }
    }

    private func loadURL(_ provider: NSItemProvider) async -> URL? {
        await withCheckedContinuation { continuation in
            if provider.canLoadObject(ofClass: URL.self) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    continuation.resume(returning: url)
                }
            } else {
                continuation.resume(returning: nil)
            }
        }
    }
}

private extension WorkspaceModel {
    var dragStore: DragStore { DragStore.shared }
    var dragURLs: [URL] {
        get { dragStore.urls }
        set { dragStore.urls = newValue }
    }
    var dragNavigate: URL? {
        get { dragStore.navigate }
        set { dragStore.navigate = newValue }
    }
}

private enum KeyMonitor {
    static var installed = false
}

private final class DragStore {
    static let shared = DragStore()
    var urls: [URL] = []
    var navigate: URL?
}
