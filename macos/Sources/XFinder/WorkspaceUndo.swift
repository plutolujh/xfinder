import Foundation

enum FileUndoAction: Sendable {
    case rename([(from: URL, to: URL)])
    case move([(from: URL, to: URL)])
    case create([URL])
    case trash([(original: URL, trashed: URL)])
}

struct UndoRecord: Sendable {
    let label: String
    let action: FileUndoAction
}

@MainActor
final class WorkspaceUndoStack: ObservableObject {
    @Published private(set) var undoStack: [UndoRecord] = []
    @Published private(set) var redoStack: [UndoRecord] = []
    private let maxCount = 50

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var undoTitle: String {
        undoStack.last.map { L("撤销\($0.label)", "Undo \(L($0.label))") } ?? L("撤销")
    }
    var redoTitle: String {
        redoStack.last.map { L("重做\($0.label)", "Redo \(L($0.label))") } ?? L("重做")
    }

    func record(_ action: FileUndoAction, label: String) {
        undoStack.append(UndoRecord(label: label, action: action))
        if undoStack.count > maxCount {
            undoStack.removeFirst(undoStack.count - maxCount)
        }
        redoStack.removeAll()
    }

    func undo() async throws -> (label: String, affectedFolders: [URL]) {
        guard let record = undoStack.popLast() else {
            throw FileError.failed("没有可撤销的操作")
        }
        do {
            let (redoAction, folders) = try await Task.detached(priority: .userInitiated) {
                try Self.performUndo(record.action)
            }.value
            redoStack.append(UndoRecord(label: record.label, action: redoAction))
            return (record.label, folders)
        } catch {
            undoStack.append(record)
            throw error
        }
    }

    func redo() async throws -> (label: String, affectedFolders: [URL]) {
        guard let record = redoStack.popLast() else {
            throw FileError.failed("没有可重做的操作")
        }
        do {
            let (undoAction, folders) = try await Task.detached(priority: .userInitiated) {
                try Self.performRedo(record.action)
            }.value
            undoStack.append(UndoRecord(label: record.label, action: undoAction))
            return (record.label, folders)
        } catch {
            redoStack.append(record)
            throw error
        }
    }

    private nonisolated static func performUndo(_ action: FileUndoAction) throws -> (FileUndoAction, [URL]) {
        let fm = FileManager.default
        switch action {
        case .rename(let pairs):
            let reversed = pairs.reversed().map { (from: $0.to, to: $0.from) }
            let applied = try FileService.applyBatchRename(reversed)
            let folders = applied.flatMap { [$0.from.deletingLastPathComponent(), $0.to.deletingLastPathComponent()] }
            return (.rename(pairs), folders)

        case .move(let pairs):
            var folders: [URL] = []
            for pair in pairs.reversed() {
                guard fm.fileExists(atPath: pair.to.path) else {
                    throw FileError.missing(pair.to.lastPathComponent)
                }
                if fm.fileExists(atPath: pair.from.path) {
                    throw FileError.failed("原位置已有同名项目：\(pair.from.lastPathComponent)")
                }
                try fm.moveItem(at: pair.to, to: pair.from)
                folders.append(pair.to.deletingLastPathComponent())
                folders.append(pair.from.deletingLastPathComponent())
            }
            return (.move(pairs), folders)

        case .create(let urls):
            var trashedPairs: [(original: URL, trashed: URL)] = []
            var folders: [URL] = []
            for url in urls.reversed() {
                guard fm.fileExists(atPath: url.path) else { continue }
                var resulting: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &resulting)
                folders.append(url.deletingLastPathComponent())
                if let dest = resulting as URL? {
                    trashedPairs.append((original: url, trashed: dest.standardizedFileURL))
                    folders.append(dest.deletingLastPathComponent())
                }
            }
            return (.trash(trashedPairs), folders)

        case .trash(let pairs):
            var restored: [URL] = []
            var folders: [URL] = []
            for pair in pairs.reversed() {
                guard fm.fileExists(atPath: pair.trashed.path) else {
                    throw FileError.missing(pair.trashed.lastPathComponent)
                }
                if fm.fileExists(atPath: pair.original.path) {
                    throw FileError.failed("原位置已有同名项目：\(pair.original.lastPathComponent)")
                }
                try fm.moveItem(at: pair.trashed, to: pair.original)
                restored.append(pair.original)
                folders.append(pair.original.deletingLastPathComponent())
                folders.append(pair.trashed.deletingLastPathComponent())
            }
            return (.create(restored), folders)
        }
    }

    private nonisolated static func performRedo(_ action: FileUndoAction) throws -> (FileUndoAction, [URL]) {
        let fm = FileManager.default
        switch action {
        case .rename(let pairs):
            let applied = try FileService.applyBatchRename(pairs)
            let folders = applied.flatMap { [$0.from.deletingLastPathComponent(), $0.to.deletingLastPathComponent()] }
            return (.rename(pairs), folders)

        case .move(let pairs):
            var folders: [URL] = []
            for pair in pairs {
                guard fm.fileExists(atPath: pair.from.path) else {
                    throw FileError.missing(pair.from.lastPathComponent)
                }
                if fm.fileExists(atPath: pair.to.path) {
                    throw FileError.failed("目标位置已有同名项目：\(pair.to.lastPathComponent)")
                }
                try fm.moveItem(at: pair.from, to: pair.to)
                folders.append(pair.from.deletingLastPathComponent())
                folders.append(pair.to.deletingLastPathComponent())
            }
            return (.move(pairs), folders)

        case .create(let urls):
            // Redoing a trash (which became .create after undo) trashes again
            var trashedPairs: [(original: URL, trashed: URL)] = []
            var folders: [URL] = []
            for url in urls {
                guard fm.fileExists(atPath: url.path) else { continue }
                var resulting: NSURL?
                try fm.trashItem(at: url, resultingItemURL: &resulting)
                folders.append(url.deletingLastPathComponent())
                if let dest = resulting as URL? {
                    trashedPairs.append((original: url, trashed: dest.standardizedFileURL))
                    folders.append(dest.deletingLastPathComponent())
                }
            }
            return (.trash(trashedPairs), folders)

        case .trash(let pairs):
            // Redoing a create (which became .trash after undo) restores from Trash
            var restored: [URL] = []
            var folders: [URL] = []
            for pair in pairs.reversed() {
                guard fm.fileExists(atPath: pair.trashed.path) else {
                    throw FileError.missing(pair.trashed.lastPathComponent)
                }
                if fm.fileExists(atPath: pair.original.path) {
                    throw FileError.failed("原位置已有同名项目：\(pair.original.lastPathComponent)")
                }
                try fm.moveItem(at: pair.trashed, to: pair.original)
                restored.append(pair.original)
                folders.append(pair.original.deletingLastPathComponent())
                folders.append(pair.trashed.deletingLastPathComponent())
            }
            return (.create(restored), folders)
        }
    }
}
