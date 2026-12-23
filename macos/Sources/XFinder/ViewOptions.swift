import AppKit
import SwiftUI

@MainActor
struct ViewOptions: View {
    @ObservedObject var pane: PaneModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Picker(L("视图"), selection: $pane.view) {
                Text(L("图标")).tag("icon")
                Text(L("列表")).tag("list")
                Text(L("分栏")).tag("column")
                Text(L("画廊")).tag("gallery")
            }
            if pane.view == "icon" {
                HStack(spacing: 8) {
                    Slider(value: $pane.iconSize, in: 24...256) { Text(L("图标大小")) }
                    Text("\(Int(pane.iconSize.rounded())) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            } else if pane.view == "list" {
                HStack(spacing: 8) {
                    Slider(value: $pane.iconSize, in: 14...48) { Text(L("行内图标")) }
                    Text("\(Int(pane.iconSize.rounded())) pt")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                Picker(L("行高"), selection: $pane.compactRows) {
                    Text(L("舒适")).tag(false)
                    Text(L("紧凑")).tag(true)
                }
                Toggle(L("计算所有文件夹大小", "Calculate All Folder Sizes"), isOn: $pane.calculateFolderSizes)
                Section(L("显示列")) {
                    ForEach(ListColumn.allCases) { column in
                        Toggle(column.title, isOn: Binding(
                            get: { pane.visibleColumns.contains(column) },
                            set: { enabled in
                                if enabled { pane.visibleColumns.insert(column) }
                                else { pane.visibleColumns.remove(column) }
                            }
                        ))
                    }
                }
            } else {
                Text(pane.view == "column"
                    ? L("分栏视图支持多级目录横向展开与右侧预览。", "Column view expands folders horizontally with a preview column.")
                    : L("画廊视图支持上方大图预览与下方胶片条快速切换。", "Gallery view pairs a large preview stage with a horizontal filmstrip."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Toggle(L("显示隐藏文件"), isOn: $pane.showHidden)
            HStack {
                Button(L("用作默认")) {
                    UserDefaults.standard.set(pane.view, forKey: "xfinder.defaultView")
                    UserDefaults.standard.set(pane.iconSize, forKey: "xfinder.defaultIconSize." + pane.view)
                    UserDefaults.standard.set(pane.compactRows, forKey: "xfinder.defaultCompactRows")
                    UserDefaults.standard.set(pane.calculateFolderSizes, forKey: "xfinder.defaultCalculateFolderSizes")
                }
                Spacer()
                Button(L("完成")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 375)
    }
}

struct TagEdit: Identifiable {
    let id = UUID()
    let urls: [URL]
    let tags: [String]
}

@MainActor
struct TagsSheet: View {
    let request: TagEdit
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var newTagColor: TagColor = .gray
    @State private var applying = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(request.urls.count == 1 ? L("编辑 Finder 标签") : L("为所选项目设置 Finder 标签")).font(.headline)
            TextField(L("用逗号分隔标签"), text: $text)
                .textFieldStyle(.roundedBorder)
            Picker(L("新标签颜色"), selection: $newTagColor) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Label {
                        Text(L(color.displayName))
                    } icon: {
                        Image(nsImage: TagColorSwatch.image(for: color))
                    }
                    .tag(color)
                }
            }
            HStack(spacing: 10) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    Button {
                        selectColorSwatch(color)
                    } label: {
                        HStack(spacing: 4) {
                            Text(L(color.displayName))
                                .font(.caption)
                            Circle()
                                .fill(tagColor(color))
                                .frame(width: 10, height: 10)
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            newTagColor == color ? Color.accentColor.opacity(0.18) : Color(nsColor: .controlBackgroundColor),
                            in: Capsule()
                        )
                        .overlay {
                            Capsule()
                                .stroke(newTagColor == color ? Color.accentColor : Color(nsColor: .separatorColor), lineWidth: newTagColor == color ? 1.2 : 0.5)
                        }
                    }
                    .buttonStyle(.plain)
                    .help(L(color.displayName))
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button(L("取消")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L("应用")) { apply() }.keyboardShortcut(.defaultAction).disabled(applying)
            }
        }
        .padding(16)
        .frame(width: 470)
        .onAppear {
            text = request.tags.map { FinderTag(resourceName: $0).name }.joined(separator: "，")
        }
    }

    private func selectColorSwatch(_ color: TagColor) {
        newTagColor = color
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let defaultColorNames = Set(TagColor.allCases.map(\.displayName))
        if trimmed.isEmpty || defaultColorNames.contains(trimmed) {
            text = color.displayName
        }
    }

    private func apply() {
        let names = text.split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let tags = FinderTag.resolvedResourceNames(
            for: names,
            existing: request.tags,
            newTagColor: newTagColor
        )
        let urls = request.urls
        applying = true
        Task {
            let result = await Task.detached(priority: .utility) {
                Result {
                    for url in urls {
                        try FileService.setTagResourceNames(tags, on: url)
                    }
                }
            }.value
            applying = false
            switch result {
            case .success:
                dismiss()
                model.notifyDirectories(urls.map { $0.deletingLastPathComponent() })
                model.show("已更新 Finder 标签")
                model.refreshPlaces()
            case .failure(let error):
                self.error = error.localizedDescription
            }
        }
    }
}
