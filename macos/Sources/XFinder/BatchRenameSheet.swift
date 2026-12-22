import Foundation
import SwiftUI

enum BatchRenameMode: Equatable, Sendable {
    enum AddPosition: String, CaseIterable, Identifiable, Sendable {
        case beforeName = "名称前"
        case afterBasename = "名称后（保留扩展名）"
        var id: String { rawValue }
    }

    enum FormatOrder: String, CaseIterable, Identifiable, Sendable {
        case nameThenIndex = "名称 + 序号"
        case indexThenName = "序号 + 名称"
        var id: String { rawValue }
    }

    case replace(find: String, replace: String, useRegex: Bool)
    case add(text: String, position: AddPosition)
    case format(baseName: String, startIndex: Int, padding: Int, separator: String, order: FormatOrder)
}

struct BatchRenamePreviewRow: Identifiable, Equatable, Sendable {
    let source: URL
    let oldName: String
    let newName: String
    let destination: URL
    var id: URL { source }
    var changed: Bool { oldName != newName }
}

struct BatchRenameRequest: Identifiable {
    let id = UUID()
    let entries: [FileEntry]
}

enum BatchRenamePlanner {
    static func plan(entries: [FileEntry], mode: BatchRenameMode) -> (rows: [BatchRenamePreviewRow], error: String?) {
        var rows: [BatchRenamePreviewRow] = []
        rows.reserveCapacity(entries.count)
        var seen: Set<String> = []
        var validationError: String?

        for (offset, entry) in entries.enumerated() {
            let newName = computeName(for: entry, index: offset, mode: mode)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if newName.isEmpty || newName.contains("/") {
                validationError = validationError ?? "新文件名不能为空或包含斜杠"
            }
            let parent = entry.url.deletingLastPathComponent()
            let destination = parent.appendingPathComponent(newName).standardizedFileURL
            let collisionKey = destination.path.lowercased()
            if !seen.insert(collisionKey).inserted {
                validationError = validationError ?? "存在重名目标：\(newName)"
            }
            rows.append(BatchRenamePreviewRow(
                source: entry.url,
                oldName: entry.name,
                newName: newName,
                destination: destination
            ))
        }

        // Also check against existing sibling files outside the batch
        let sourcePaths = Set(entries.map { $0.url.standardizedFileURL.path.lowercased() })
        for row in rows where row.changed {
            let destKey = row.destination.path.lowercased()
            if !sourcePaths.contains(destKey), FileManager.default.fileExists(atPath: row.destination.path) {
                validationError = validationError ?? "目标文件已存在：\(row.newName)"
                break
            }
        }

        return (rows, validationError)
    }

    private static func computeName(for entry: FileEntry, index: Int, mode: BatchRenameMode) -> String {
        let ns = entry.name as NSString
        let ext = entry.isDirectory ? "" : ns.pathExtension
        let base = ext.isEmpty ? entry.name : ns.deletingPathExtension

        switch mode {
        case .replace(let find, let replace, let useRegex):
            guard !find.isEmpty else { return entry.name }
            if useRegex {
                guard let regex = try? NSRegularExpression(pattern: find) else { return entry.name }
                let range = NSRange(entry.name.startIndex..., in: entry.name)
                return regex.stringByReplacingMatches(in: entry.name, range: range, withTemplate: replace)
            }
            return entry.name.replacingOccurrences(of: find, with: replace)

        case .add(let text, let position):
            guard !text.isEmpty else { return entry.name }
            switch position {
            case .beforeName:
                return text + entry.name
            case .afterBasename:
                return ext.isEmpty ? base + text : "\(base)\(text).\(ext)"
            }

        case .format(let baseName, let startIndex, let padding, let separator, let order):
            let number = startIndex + index
            let width = max(1, min(6, padding))
            let formattedIndex = String(format: "%0\(width)d", number)
            let stem: String
            switch order {
            case .nameThenIndex:
                stem = baseName.isEmpty ? formattedIndex : "\(baseName)\(separator)\(formattedIndex)"
            case .indexThenName:
                stem = baseName.isEmpty ? formattedIndex : "\(formattedIndex)\(separator)\(baseName)"
            }
            return ext.isEmpty ? stem : "\(stem).\(ext)"
        }
    }
}

@MainActor
struct BatchRenameSheet: View {
    let request: BatchRenameRequest
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss

    @State private var selectedTab = 0
    @State private var findText = ""
    @State private var replaceText = ""
    @State private var useRegex = false
    @State private var addText = ""
    @State private var addPosition: BatchRenameMode.AddPosition = .afterBasename
    @State private var formatBase = "文件"
    @State private var formatStart = 1
    @State private var formatPadding = 3
    @State private var formatSeparator = "-"
    @State private var formatOrder: BatchRenameMode.FormatOrder = .nameThenIndex

    private var currentMode: BatchRenameMode {
        switch selectedTab {
        case 0:
            return .replace(find: findText, replace: replaceText, useRegex: useRegex)
        case 1:
            return .add(text: addText, position: addPosition)
        default:
            return .format(
                baseName: formatBase,
                startIndex: formatStart,
                padding: formatPadding,
                separator: formatSeparator,
                order: formatOrder
            )
        }
    }

    var body: some View {
        let plan = BatchRenamePlanner.plan(entries: request.entries, mode: currentMode)
        let changedCount = plan.rows.filter(\.changed).count

        VStack(alignment: .leading, spacing: 12) {
            Text("批量重命名 \(request.entries.count) 个项目").font(.headline)

            Picker("方式", selection: $selectedTab) {
                Text("替换文本").tag(0)
                Text("添加文本").tag(1)
                Text("格式编号").tag(2)
            }
            .pickerStyle(.segmented)

            if selectedTab == 0 {
                HStack {
                    TextField("查找", text: $findText).textFieldStyle(.roundedBorder)
                    TextField("替换为", text: $replaceText).textFieldStyle(.roundedBorder)
                }
                Toggle("使用正则表达式", isOn: $useRegex)
            } else if selectedTab == 1 {
                HStack {
                    TextField("要添加的文本", text: $addText).textFieldStyle(.roundedBorder)
                    Picker("位置", selection: $addPosition) {
                        ForEach(BatchRenameMode.AddPosition.allCases) { pos in
                            Text(pos.rawValue).tag(pos)
                        }
                    }
                    .frame(width: 210)
                }
            } else {
                HStack {
                    TextField("自定义名称", text: $formatBase).textFieldStyle(.roundedBorder)
                    Picker("顺序", selection: $formatOrder) {
                        ForEach(BatchRenameMode.FormatOrder.allCases) { order in
                            Text(order.rawValue).tag(order)
                        }
                    }
                    .frame(width: 160)
                }
                HStack(spacing: 12) {
                    Stepper("起始：\(formatStart)", value: $formatStart, in: 0...99_999)
                    Stepper("位数：\(formatPadding)", value: $formatPadding, in: 1...6)
                    Picker("分隔符", selection: $formatSeparator) {
                        Text("-").tag("-")
                        Text("_").tag("_")
                        Text("空格").tag(" ")
                        Text("无").tag("")
                    }
                    .frame(width: 130)
                }
            }

            if let error = plan.error {
                Text(error).font(.caption).foregroundStyle(.red)
            }

            List(plan.rows) { row in
                HStack(spacing: 8) {
                    Text(row.oldName)
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(row.newName)
                        .lineLimit(1).truncationMode(.middle)
                        .fontWeight(row.changed ? .medium : .regular)
                        .foregroundStyle(row.changed ? Color.primary : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 12, design: .monospaced))
            }
            .frame(minHeight: 160, maxHeight: 240)

            HStack {
                Text("将更改 \(changedCount) 项").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("重命名") {
                    let pairs = plan.rows.filter(\.changed).map { (from: $0.source, to: $0.destination) }
                    dismiss()
                    model.applyBatchRename(pairs)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(plan.error != nil || changedCount == 0)
            }
        }
        .padding(16)
        .frame(width: 540)
    }
}
