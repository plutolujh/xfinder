import AppKit
import SwiftUI

struct ActivityLogEntry: Identifiable, Equatable, Sendable {
    enum Category: String, CaseIterable, Sendable {
        case transfer = "传输"
        case rename = "重命名"
        case delete = "删除"
        case archive = "归档"
        case sync = "同步"
        case checksum = "校验"
        case tag = "标签"
        case undo = "撤销"
        case general = "常规"
    }

    enum Status: String, Sendable {
        case running = "进行中"
        case success = "完成"
        case cancelled = "已取消"
        case failed = "失败"
    }

    let id: UUID
    let timestamp: Date
    let category: Category
    let title: String
    var detail: String
    var status: Status

    init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        category: Category,
        title: String,
        detail: String = "",
        status: Status = .success
    ) {
        self.id = id
        self.timestamp = timestamp
        self.category = category
        self.title = title
        self.detail = detail
        self.status = status
    }
}

enum ActivityFilter: String, CaseIterable, Identifiable {
    case all = "全部"
    case transfers = "传输"
    case sync = "同步"
    case failed = "失败"

    var id: String { rawValue }
}

@MainActor
final class ActivityLogStore: ObservableObject {
    static let shared = ActivityLogStore()

    @Published private(set) var entries: [ActivityLogEntry] = []
    private let maxEntries = 300

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    @discardableResult
    func log(
        category: ActivityLogEntry.Category,
        title: String,
        detail: String = "",
        status: ActivityLogEntry.Status = .success
    ) -> UUID {
        let entry = ActivityLogEntry(
            category: category,
            title: title,
            detail: detail,
            status: status
        )
        entries.insert(entry, at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
        return entry.id
    }

    func update(id: UUID, status: ActivityLogEntry.Status, detail: String? = nil) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].status = status
        if let detail {
            entries[index].detail = detail
        }
    }

    func clear() {
        entries.removeAll()
    }

    func filteredEntries(for filter: ActivityFilter) -> [ActivityLogEntry] {
        switch filter {
        case .all:
            return entries
        case .transfers:
            return entries.filter { $0.category == .transfer || $0.category == .archive }
        case .sync:
            return entries.filter { $0.category == .sync }
        case .failed:
            return entries.filter { $0.status == .failed }
        }
    }

    func formattedText(filter: ActivityFilter = .all) -> String {
        filteredEntries(for: filter).map { entry in
            let time = Self.timeFormatter.string(from: entry.timestamp)
            let suffix = entry.detail.isEmpty ? "" : " | \(entry.detail)"
            return "[\(time)] [\(entry.category.rawValue)] [\(entry.status.rawValue)] \(entry.title)\(suffix)"
        }.joined(separator: "\n")
    }
}

@MainActor
struct ActivityLogSheet: View {
    @ObservedObject var store: ActivityLogStore
    @Environment(\.dismiss) private var dismiss
    @State private var filter: ActivityFilter = .all

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    init(store: ActivityLogStore? = nil) {
        self.store = store ?? .shared
    }

    var body: some View {
        let shown = store.filteredEntries(for: filter)

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text(L("活动与传输日志", "Activity & Transfer Log")).font(.headline)
                Spacer()
                Picker(L("筛选", "Filter"), selection: $filter) {
                    ForEach(ActivityFilter.allCases) { item in
                        Text(L(item.rawValue)).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 240)
            }

            if shown.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text(store.entries.isEmpty ? L("暂无操作记录") : L("当前筛选下没有记录", "No entries match this filter"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(shown) { entry in
                    HStack(alignment: .top, spacing: 10) {
                        statusIcon(for: entry.status)
                            .frame(width: 16, height: 16)
                            .padding(.top, 2)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(entry.title)
                                    .font(.body.weight(.medium))
                                    .lineLimit(1)
                                Text(L(entry.category.rawValue))
                                    .font(.caption2)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.primary.opacity(0.08), in: Capsule())
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 8)
                                Text(Self.timeFormatter.string(from: entry.timestamp))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            if !entry.detail.isEmpty {
                                Text(entry.detail)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(entry.status == .failed ? Color.red : Color.secondary)
                                    .textSelection(.enabled)
                                    .lineLimit(3)
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
            }

            HStack {
                Button(L("复制日志")) {
                    let text = store.formattedText(filter: filter)
                    guard !text.isEmpty else { return }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
                .disabled(shown.isEmpty)
                Button(L("清除日志", "Clear Log")) {
                    store.clear()
                }
                .disabled(store.entries.isEmpty)
                Spacer()
                Button(L("关闭")) { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(16)
        .frame(minWidth: 580, minHeight: 380)
    }

    @ViewBuilder
    private func statusIcon(for status: ActivityLogEntry.Status) -> some View {
        switch status {
        case .running:
            ProgressView().controlSize(.mini)
        case .success:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .cancelled:
            Image(systemName: "slash.circle.fill")
                .foregroundStyle(.orange)
        case .failed:
            Image(systemName: "xmark.circle.fill")
                .foregroundStyle(.red)
        }
    }
}
