import SwiftUI

enum QuickFilterKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case folders
    case images
    case documents
    case archives
    case code
    case media
    case large
    case recent7Days

    var id: String { rawValue }

    var isTypeFilter: Bool {
        switch self {
        case .folders, .images, .documents, .archives, .code, .media:
            return true
        case .large, .recent7Days:
            return false
        }
    }

    var title: String {
        switch self {
        case .folders: return L("文件夹", "Folders")
        case .images: return L("图片", "Images")
        case .documents: return L("文档 / PDF", "Docs / PDF")
        case .archives: return L("压缩包", "Archives")
        case .code: return L("代码 / 文本", "Code / Text")
        case .media: return L("音视频", "Media")
        case .large: return "> 100 MB"
        case .recent7Days: return L("近 7 天", "Last 7 Days")
        }
    }

    var symbol: String {
        switch self {
        case .folders: return "folder"
        case .images: return "photo"
        case .documents: return "doc.richtext"
        case .archives: return "doc.zipper"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .media: return "play.rectangle"
        case .large: return "externaldrive"
        case .recent7Days: return "clock"
        }
    }

    private static let imageExts: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "svg", "tiff", "tif", "bmp", "psd", "raw", "ico"]
    private static let docExts: Set<String> = ["pdf", "doc", "docx", "pages", "xls", "xlsx", "numbers", "ppt", "pptx", "key", "rtf", "epub"]
    private static let archiveExts: Set<String> = ["zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "dmg", "pkg"]
    private static let codeExts: Set<String> = [
        "swift", "py", "js", "ts", "tsx", "jsx", "go", "rs", "c", "h", "cpp", "hpp", "java", "kt",
        "rb", "php", "html", "css", "scss", "json", "yaml", "yml", "toml", "xml", "sql", "sh", "zsh", "md", "txt", "log",
    ]
    private static let mediaExts: Set<String> = ["mp4", "mov", "m4v", "mkv", "webm", "avi", "mp3", "m4a", "wav", "aac", "flac", "ogg"]

    func matches(_ entry: FileEntry, now: Date = Date()) -> Bool {
        let ext = entry.url.pathExtension.lowercased()
        switch self {
        case .folders:
            return entry.isDirectory
        case .images:
            return !entry.isDirectory && Self.imageExts.contains(ext)
        case .documents:
            return !entry.isDirectory && Self.docExts.contains(ext)
        case .archives:
            return !entry.isDirectory && (Self.archiveExts.contains(ext) || FileService.isExtractableArchive(entry.url))
        case .code:
            return !entry.isDirectory && Self.codeExts.contains(ext)
        case .media:
            return !entry.isDirectory && Self.mediaExts.contains(ext)
        case .large:
            return entry.size >= 100_000_000
        case .recent7Days:
            return now.timeIntervalSince(entry.modified) <= 7 * 24 * 3600
        }
    }

    /// Combines multiple active chips intuitively:
    /// - Selected type chips are OR'ed (e.g. Images OR Docs).
    /// - Selected constraint chips (>100MB, Last 7 Days) are AND'ed with the result.
    static func matchesAll(_ active: Set<QuickFilterKind>, entry: FileEntry, now: Date = Date()) -> Bool {
        guard !active.isEmpty else { return true }
        let typeFilters = active.filter(\.isTypeFilter)
        if !typeFilters.isEmpty && !typeFilters.contains(where: { $0.matches(entry, now: now) }) {
            return false
        }
        let constraintFilters = active.filter { !$0.isTypeFilter }
        for filter in constraintFilters where !filter.matches(entry, now: now) {
            return false
        }
        return true
    }
}

@MainActor
struct QuickFilterBar: View {
    @Binding var activeFilters: Set<QuickFilterKind>

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(QuickFilterKind.allCases) { kind in
                    let selected = activeFilters.contains(kind)
                    Button {
                        if selected { activeFilters.remove(kind) }
                        else { activeFilters.insert(kind) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: kind.symbol)
                                .font(.system(size: 10))
                            Text(kind.title)
                                .font(.caption)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(
                            selected ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                            in: Capsule()
                        )
                        .overlay {
                            if !selected {
                                Capsule().stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                            }
                        }
                        .foregroundStyle(selected ? Color.white : Color.primary)
                    }
                    .buttonStyle(.plain)
                }
                if !activeFilters.isEmpty {
                    Button(L("重置", "Reset")) {
                        activeFilters.removeAll()
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 5)
        }
    }
}
