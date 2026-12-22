import Foundation
import SwiftUI

enum PaneSplitOrientation: String, Codable, Equatable, CaseIterable, Sendable {
    case vertical
    case horizontal

    var title: String {
        switch self {
        case .vertical: return L("左右分栏")
        case .horizontal: return L("上下分栏")
        }
    }
}

struct WorkspacePreset: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var workspace: SavedWorkspace
    var savedAt: Date

    init(id: UUID = UUID(), name: String, workspace: SavedWorkspace, savedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.workspace = workspace
        self.savedAt = savedAt
    }
}

@MainActor
final class WorkspacePresetStore: ObservableObject {
    @Published private(set) var presets: [WorkspacePreset] = []
    private let defaults: UserDefaults
    private let storageKey: String

    init(defaults: UserDefaults = .standard, key: String = "xfinder.workspace.presets") {
        self.defaults = defaults
        self.storageKey = key
        if let data = defaults.data(forKey: key),
           let decoded = try? JSONDecoder().decode([WorkspacePreset].self, from: data) {
            presets = decoded
        }
    }

    @discardableResult
    func save(name: String, workspace: SavedWorkspace) -> WorkspacePreset? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let result: WorkspacePreset
        if let i = presets.firstIndex(where: { $0.name.localizedCaseInsensitiveCompare(trimmed) == .orderedSame }) {
            presets[i].name = trimmed
            presets[i].workspace = workspace
            presets[i].savedAt = Date()
            result = presets[i]
        } else {
            result = WorkspacePreset(name: trimmed, workspace: workspace)
            presets.append(result)
        }
        persist()
        return result
    }

    func delete(id: UUID) {
        presets.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(presets) {
            defaults.set(data, forKey: storageKey)
        }
    }
}

@MainActor
struct WorkspacePresetsSheet: View {
    @EnvironmentObject private var model: WorkspaceModel
    @Environment(\.dismiss) private var dismiss
    @State private var presetName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "square.stack.3d.up").foregroundStyle(Color.accentColor)
                Text(L("工作区预设")).font(.headline)
                Spacer()
                Button(L("完成")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
            HStack(spacing: 8) {
                TextField(L("预设名称（如：前端开发、备份对比）"), text: $presetName)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { saveCurrent() }
                Button(L("保存当前工作区")) { saveCurrent() }
                    .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Divider()
            if model.presetStore.presets.isEmpty {
                VStack(spacing: 6) {
                    Text(L("还没有已保存的工作区预设")).foregroundStyle(.secondary)
                    Text(L("保存当前的多栏路径、标签页与分栏方向，之后可在菜单或快速打开 (⌘K) 中一键切换。"))
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(model.presetStore.presets) { preset in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(preset.name).font(.body.weight(.medium))
                                let names = preset.workspace.panes
                                    .map { URL(fileURLWithPath: $0.path).lastPathComponent }
                                    .joined(separator: " | ")
                                Text(L("\(preset.workspace.paneCount) 栏 · \((preset.workspace.splitOrientation ?? .vertical).title) · \(names)", "\(preset.workspace.paneCount) panes · \((preset.workspace.splitOrientation ?? .vertical).title) · \(names)"))
                                    .font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                            }
                            Spacer()
                            Button(L("应用")) {
                                model.applyWorkspacePreset(preset)
                                dismiss()
                            }
                            .controlSize(.small)
                            Button(role: .destructive) {
                                model.deleteWorkspacePreset(preset)
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                            .help(L("删除预设"))
                        }
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(16)
        .frame(width: 540, height: 380)
    }

    private func saveCurrent() {
        let trimmed = presetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.saveWorkspacePreset(named: trimmed)
        presetName = ""
    }
}
