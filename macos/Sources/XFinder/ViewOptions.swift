import AppKit
import SwiftUI

@MainActor
struct ViewOptions: View {
    @ObservedObject var pane: PaneModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Picker("视图", selection: $pane.view) {
                Text("图标").tag("icon")
                Text("列表").tag("list")
            }
            if pane.view == "icon" {
                Slider(value: $pane.iconSize, in: 20...120) { Text("图标大小") }
            } else {
                Picker("行内图标", selection: Binding(get: {
                    pane.iconSize < 18 ? 14.0 : pane.iconSize < 23 ? 18.0 : 24.0
                }, set: { pane.iconSize = $0 })) {
                    Text("小").tag(14.0)
                    Text("中").tag(18.0)
                    Text("大").tag(24.0)
                }
                Picker("行高", selection: $pane.compactRows) {
                    Text("舒适").tag(false)
                    Text("紧凑").tag(true)
                }
            }
            Toggle("显示隐藏文件", isOn: $pane.showHidden)
            HStack {
                Button("用作默认") {
                    UserDefaults.standard.set(pane.view, forKey: "xfinder.defaultView")
                    UserDefaults.standard.set(pane.iconSize, forKey: "xfinder.defaultIconSize." + pane.view)
                    UserDefaults.standard.set(pane.compactRows, forKey: "xfinder.defaultCompactRows")
                }
                Spacer()
                Button("完成") { dismiss() }.keyboardShortcut(.defaultAction)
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
            Text(request.urls.count == 1 ? "编辑 Finder 标签" : "为所选项目设置 Finder 标签").font(.headline)
            TextField("用逗号分隔标签", text: $text)
                .textFieldStyle(.roundedBorder)
            Picker("新标签颜色", selection: $newTagColor) {
                ForEach(TagColor.allCases, id: \.self) { color in
                    HStack(spacing: 7) {
                        Text(color.displayName)
                        Circle()
                            .fill(tagColor(color))
                            .frame(width: 10, height: 10)
                    }
                    .tag(color)
                }
            }
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("应用") { apply() }.keyboardShortcut(.defaultAction).disabled(applying)
            }
        }
        .padding(16)
        .frame(width: 390)
        .onAppear {
            text = request.tags.map { FinderTag(resourceName: $0).name }.joined(separator: "，")
        }
    }

    private func apply() {
        let names = text.split(whereSeparator: { $0 == "," || $0 == "，" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let oldTags = Dictionary(
            request.tags.map { (FinderTag(resourceName: $0).name, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        let tags = names.map { name in
            oldTags[name] ?? FinderTag(name: name, color: newTagColor).resourceName
        }
        let urls = request.urls
        applying = true
        Task {
            let result = await Task.detached(priority: .utility) {
                Result {
                    for url in urls {
                        if #available(macOS 26.0, *) {
                            var mutableUrl = url
                            var values = URLResourceValues()
                            values.tagNames = tags
                            try mutableUrl.setResourceValues(values)
                        } else {
                            // macOS 13-25: use NSURL.setResourceValues with URLResourceKey.tagNamesKey
                            let nsurl = url as NSURL
                            try nsurl.setResourceValues([URLResourceKey.tagNamesKey: tags])
                        }
                    }
                }
            }.value
            applying = false
            switch result {
            case .success:
                dismiss()
                model.show("已更新 Finder 标签")
                model.refreshPlaces()
            case .failure(let error):
                self.error = error.localizedDescription
            }
        }
    }
}
