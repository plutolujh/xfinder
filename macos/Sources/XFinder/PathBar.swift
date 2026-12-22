import AppKit
import SwiftUI

@MainActor
private struct SiblingMenu: View {
    let url: URL
    let navigate: (URL) -> Void
    @State private var items: [Place]?
    @State private var showing = false

    var body: some View {
        Button { showing.toggle() } label: {
            Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 20)
        }
        .buttonStyle(.plain)
        .help("显示同级文件夹")
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            Group {
                if let items, !items.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 4) {
                            ForEach(items) { item in
                                Button(item.name) { showing = false; navigate(item.url) }
                                    .help(item.url.path)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }.padding(10)
                    }.frame(width: 240, height: min(270, CGFloat(items.count * 28 + 16)))
                } else if items == nil {
                    ProgressView().controlSize(.small).padding()
                } else {
                    Text("没有可用的同级文件夹").foregroundStyle(.secondary).padding()
                }
            }
            .task(id: url) {
                let target = url
                let task = Task.detached(priority: .userInitiated) { FileService.siblings(of: target) }
                let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
                if !Task.isCancelled { items = result }
            }
        }
    }
}

@MainActor
struct PathBar: View {
    @ObservedObject var pane: PaneModel
    let index: Int
    @EnvironmentObject private var model: WorkspaceModel
    @State private var suggestions: [URL] = []

    var body: some View {
        let picks = pane.selectedEntries
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 3) {
                Image(systemName: "folder.fill")
                    .foregroundStyle(model.active == index ? Color.accentColor : Color.secondary)
                    .onDrag { model.proxyProvider(for: pane.url) }
                    .help(pane.url.path)
                crumbTrail
                Spacer(minLength: 4)
                Button { model.focus(pane); pane.addTab() } label: {
                    Image(systemName: "plus.square.on.square").imageScale(.small)
                }
                .buttonStyle(.borderless)
                .help("在此栏新建标签页 (⌘T)")
                if model.paneCount > 1 {
                    Button { model.focus(pane); model.closePane() } label: {
                        Image(systemName: "xmark").imageScale(.small)
                    }
                    .buttonStyle(.borderless)
                    .help("关闭此目录栏")
                }
            }
            HStack(spacing: 6) {
                if pane.editingPath {
                    EditableField(text: $pane.editText, onSubmit: {
                        model.go(raw: pane.editText, pane: pane)
                    }, onCancel: { pane.editingPath = false }, onComplete: {
                        guard let first = suggestions.first else { return false }
                        pane.editText = first.path
                        return true
                    })
                    .frame(height: 23)
                } else {
                    Button { model.editPath(in: pane) } label: {
                        Text(pane.url.path)
                            .font(.system(size: 12, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("编辑路径，⌘L · " + pane.url.path)
                }
                Button("复制路径") { model.copyPaths([pane.url]) }
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .help("复制当前目录的完整 POSIX 路径")
            }
            // 固定这一行的高度：编辑态的输入框比只读文本高，切换时不应推动下方内容
            .frame(height: 23)
            .overlay(alignment: .topLeading) {
                // 补全建议浮在内容之上，不占用布局高度，避免输入时下方列表上下跳动
                if pane.editingPath && !suggestions.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(suggestions.prefix(5), id: \.self) { url in
                            Button {
                                pane.editText = url.path
                                model.go(raw: url.path, pane: pane)
                            } label: {
                                Text(url.path).lineLimit(1).truncationMode(.middle)
                            }
                            .buttonStyle(.plain)
                            .help(url.path)
                        }
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .padding(6)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 5))
                    .overlay(RoundedRectangle(cornerRadius: 5).stroke(Color(nsColor: .separatorColor), lineWidth: 1))
                    .fixedSize()
                    .offset(y: 28)
                    .zIndex(1)
                }
            }
            // 选中信息区：始终占位且高度固定，选中/取消选中时下方列表不会上下跳动
            HStack(spacing: 6) {
                if let entry = picks.first {
                    Image(systemName: picks.count > 1 ? "doc.on.doc" : (entry.isDirectory ? "folder" : "doc"))
                        .foregroundStyle(.secondary)
                    Text(picks.count == 1 ? entry.name : "\(picks.count) 项已选")
                        .lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                    if picks.count == 1 {
                        if let target = entry.targetPath {
                            Text("→ " + target)
                                .lineLimit(1).truncationMode(.middle)
                                .foregroundStyle(Color.accentColor)
                                .help("链接目标 · " + target)
                        } else {
                            FullPath(text: entry.url.path)
                        }
                    }
                    if picks.count > 1 {
                        Button("查看路径") { model.focus(pane); model.showPaths = true }.buttonStyle(.borderless)
                    }
                    Button(picks.count == 1 ? "复制" : "复制全部路径") { model.copyPaths(picks.map(\.url)) }
                        .buttonStyle(.borderless)
                } else {
                    Image(systemName: "folder").foregroundStyle(.secondary)
                    Text(pane.leafName).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                    Spacer(minLength: 2)
                    Text("\(pane.visible.count) 项").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .padding(.horizontal, 7)
            .frame(maxWidth: .infinity, minHeight: 28, maxHeight: 28, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.78), in: RoundedRectangle(cornerRadius: 5))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(model.active == index ? Color.accentColor.opacity(0.08) : Color(nsColor: .windowBackgroundColor))
        .overlay(alignment: .leading) {
            Rectangle().fill(model.active == index ? Color.accentColor : .clear).frame(width: 2)
        }
        .overlay(alignment: .bottom) { Divider() }
        .task(id: pane.editingPath ? pane.editText : nil) {
            suggestions = []
            guard pane.editingPath, pane.editText != pane.url.path else { return }
            do { try await Task.sleep(nanoseconds: 150_000_000) } catch { return }
            let text = pane.editText
            let base = pane.url
            let task = Task.detached(priority: .utility) { FileService.complete(prefix: text, base: base) }
            let result = await withTaskCancellationHandler(operation: { await task.value }, onCancel: { task.cancel() })
            if !Task.isCancelled, pane.editingPath, pane.editText == text { suggestions = result }
        }
    }

    private var crumbTrail: some View {
        let crumbs = pane.breadcrumb.isEmpty ? [Place(name: pane.leafName, url: pane.url)] : pane.breadcrumb
        return ViewThatFits(in: .horizontal) {
            if crumbs.count <= 4 { crumbLine(crumbs) }
            if crumbs.count > 2 {
                HStack(spacing: 3) {
                    Menu("…") {
                        ForEach(Array(crumbs.dropLast(2)), id: \.url) { place in
                            Button(place.name) { open(place.url) }.help(place.url.path)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    crumbLine(Array(crumbs.suffix(2)))
                }
            }
            HStack(spacing: 3) {
                if crumbs.count > 1 {
                    Menu("…") {
                        ForEach(Array(crumbs.dropLast()), id: \.url) { place in
                            Button(place.name) { open(place.url) }.help(place.url.path)
                        }
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                if model.colliding(index), !pane.parentName.isEmpty {
                    Text(pane.parentName).foregroundStyle(.secondary).lineLimit(1)
                    Text("›").foregroundStyle(.secondary)
                }
                crumbButton(Place(name: pane.leafName, url: pane.url), last: true)
            }
        }
    }

    private func crumbLine(_ crumbs: [Place]) -> some View {
        HStack(spacing: 2) {
            ForEach(crumbs) { place in
                crumbButton(place, last: place.id == crumbs.last?.id)
            }
        }
    }

    private func crumbButton(_ place: Place, last: Bool) -> some View {
        HStack(spacing: 1) {
            Button { open(place.url) } label: {
                Text(place.name)
                    .font(.system(size: 13, weight: last ? .semibold : .regular))
                    .foregroundStyle(last ? Color.primary : Color.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .buttonStyle(.plain)
            .help(place.url.path)
            if place.url.path != "/" {
                SiblingMenu(url: place.url, navigate: open)
            }
        }
    }

    private func open(_ url: URL) {
        model.focus(pane)
        if url.path != pane.url.path { pane.navigate(url) }
        else { model.editPath(in: pane) }
    }
}

@MainActor
struct FullPath: View {
    let text: String

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            Text(text)
                .font(.system(size: 11, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: true, vertical: false)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .frame(height: 17)
        .help(text)
    }
}
