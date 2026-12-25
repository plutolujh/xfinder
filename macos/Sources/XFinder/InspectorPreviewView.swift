import AppKit
import AVFoundation
import AVKit
import ImageIO
import PDFKit
import SwiftUI
import UniformTypeIdentifiers

enum InspectorPreviewContent: Sendable {
    case text(content: String, lineCount: Int, truncated: Bool)
    case image(width: Int, height: Int)
    case pdf(pageCount: Int)
    case media(isVideo: Bool)
    case thumbnail
}

enum InspectorPreviewClassifier {
    private static let textExtensions: Set<String> = [
        "txt", "md", "markdown", "json", "yaml", "yml", "toml", "xml", "plist", "csv", "tsv", "log",
        "swift", "c", "h", "cpp", "hpp", "m", "mm", "rs", "go", "py", "rb", "js", "jsx", "ts", "tsx",
        "html", "htm", "css", "scss", "sql", "sh", "zsh", "bash", "fish", "env", "ini", "conf", "cfg",
        "java", "kt", "kts", "gradle", "dockerfile", "makefile", "gitignore", "editorconfig", "pbxproj",
    ]
    private static let imageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp", "ico", "icns",
    ]
    private static let videoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "mkv", "webm", "avi",
    ]
    private static let audioExtensions: Set<String> = [
        "mp3", "m4a", "wav", "aac", "flac", "ogg", "aiff", "aif",
    ]

    static func previewKind(for url: URL, isDirectory: Bool, isPackage: Bool) -> String {
        guard !isDirectory, !isPackage else { return "thumbnail" }
        let ext = url.pathExtension.lowercased()
        let filename = url.lastPathComponent.lowercased()
        if ext == "pdf" { return "pdf" }
        if imageExtensions.contains(ext) { return "image" }
        if videoExtensions.contains(ext) { return "video" }
        if audioExtensions.contains(ext) { return "audio" }
        if textExtensions.contains(ext) || filename == "dockerfile" || filename == "makefile" || filename == "license" || filename == "readme" {
            return "text"
        }
        if let utType = UTType(filenameExtension: ext) {
            if utType.conforms(to: .pdf) { return "pdf" }
            if utType.conforms(to: .image) { return "image" }
            if utType.conforms(to: .movie) || utType.conforms(to: .video) { return "video" }
            if utType.conforms(to: .audio) { return "audio" }
            if utType.conforms(to: .text) || utType.conforms(to: .sourceCode) || utType.conforms(to: .json) || utType.conforms(to: .xml) {
                return "text"
            }
        }
        return "thumbnail"
    }

    static func loadContent(for entry: FileEntry, maxTextBytes: Int = 196_608) -> InspectorPreviewContent {
        let kind = previewKind(for: entry.url, isDirectory: entry.isDirectory, isPackage: entry.isPackage)
        switch kind {
        case "text":
            return loadText(from: entry.url, maxBytes: maxTextBytes)
        case "image":
            if let source = CGImageSourceCreateWithURL(entry.url as CFURL, nil),
               let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
               let width = props[kCGImagePropertyPixelWidth] as? Int,
               let height = props[kCGImagePropertyPixelHeight] as? Int {
                return .image(width: width, height: height)
            }
            return .image(width: 0, height: 0)
        case "pdf":
            let count = PDFDocument(url: entry.url)?.pageCount ?? 0
            return count > 0 ? .pdf(pageCount: count) : .thumbnail
        case "video":
            return .media(isVideo: true)
        case "audio":
            return .media(isVideo: false)
        default:
            return .thumbnail
        }
    }

    static func loadText(from url: URL, maxBytes: Int = 196_608) -> InspectorPreviewContent {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return .thumbnail }
        defer { try? handle.close() }
        let chunk = (try? handle.read(upToCount: maxBytes + 1)) ?? Data()
        let truncated = chunk.count > maxBytes
        let data = truncated ? chunk.prefix(maxBytes) : chunk
        // Reject binary data containing null bytes
        if data.contains(0) { return .thumbnail }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return .thumbnail
        }
        let lineCount = text.isEmpty ? 0 : text.reduce(1) { $0 + ($1 == "\n" ? 1 : 0) }
        return .text(content: text, lineCount: lineCount, truncated: truncated)
    }
}

@MainActor
struct InspectorPreviewView: View {
    let entry: FileEntry
    @State private var loaded: InspectorPreviewContent = .thumbnail
    @State private var loadedImage: NSImage?
    @State private var copied = false
    @State private var isEditing = false
    @State private var draftText = ""
    @State private var savedBanner = false
    @State private var saveError: String?
    @State private var binaryNotice = false
    @State private var wrapText = AppPreferences.shared.inspectorWordWrap

    var body: some View {
        Group {
            switch loaded {
            case .text(let content, let lineCount, let truncated):
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Text(L("\(lineCount) 行", "\(lineCount) lines") + (truncated ? L("（已截断前 192 KB）", " (first 192 KB)") : ""))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if isEditing {
                            Button(L("取消", "Cancel")) {
                                isEditing = false
                                saveError = nil
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                            Button(L("保存", "Save")) {
                                saveDraft()
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.mini)
                            .keyboardShortcut("s", modifiers: [.command])
                        } else {
                            if savedBanner {
                                Text(L("已保存", "Saved"))
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.green)
                            }
                            if !truncated {
                                Button(L("编辑", "Edit")) {
                                    draftText = content
                                    saveError = nil
                                    isEditing = true
                                }
                                .buttonStyle(.borderless)
                                .font(.caption2)
                            }
                            Button(wrapText ? L("不换行", "No Wrap") : L("换行", "Wrap")) {
                                wrapText.toggle()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                            Button(copied ? L("已复制", "Copied") : L("复制内容", "Copy")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(content, forType: .string)
                                copied = true
                                Task {
                                    try? await Task.sleep(nanoseconds: 1_200_000_000)
                                    copied = false
                                }
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                        }
                    }
                    if let saveError {
                        Text(saveError)
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                    if isEditing {
                        TextEditor(text: $draftText)
                            .font(.system(size: 11, design: .monospaced))
                            .frame(height: 230)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.accentColor.opacity(0.6), lineWidth: 1)
                            )
                    } else if wrapText {
                        ScrollView(.vertical) {
                            Text(content)
                                .font(.system(size: 11, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .frame(height: 220)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                        )
                    } else {
                        ScrollView([.vertical, .horizontal]) {
                            Text(content)
                                .font(.system(size: 11, design: .monospaced))
                                .fixedSize(horizontal: true, vertical: false)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                        }
                        .frame(height: 220)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                        )
                    }
                }

            case .image(let width, let height):
                VStack(spacing: 6) {
                    if let loadedImage {
                        Image(nsImage: loadedImage)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    } else {
                        FileThumbnailView(entry: entry, size: 120)
                    }
                    if width > 0 && height > 0 {
                        Text("\(width) × \(height) px")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }

            case .pdf(let pageCount):
                VStack(spacing: 4) {
                    InlinePDFPreview(url: entry.url)
                        .frame(height: 230)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .stroke(Color(nsColor: .separatorColor), lineWidth: 0.5)
                        )
                    Text(L("共 \(pageCount) 页", "\(pageCount) pages"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

            case .media(let isVideo):
                InlineMediaPreview(url: entry.url)
                    .frame(height: isVideo ? 185 : 54)
                    .clipShape(RoundedRectangle(cornerRadius: 6))

            case .thumbnail:
                VStack(spacing: 6) {
                    HStack {
                        Spacer(minLength: 0)
                        FileThumbnailView(entry: entry, size: 96)
                        Spacer(minLength: 0)
                    }
                    if !entry.isDirectory && !entry.isPackage {
                        if binaryNotice {
                            Text(L("该文件包含二进制数据，无法以文本查看", "Binary file — cannot preview as text"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        } else {
                            Button(L("以文本查看", "View as Text")) {
                                loadForcedText()
                            }
                            .buttonStyle(.borderless)
                            .font(.caption2)
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .task(id: "\(entry.url.path)|\(entry.modified.timeIntervalSinceReferenceDate)") {
            copied = false
            isEditing = false
            saveError = nil
            savedBanner = false
            binaryNotice = false
            loaded = .thumbnail
            loadedImage = nil
            let currentEntry = entry
            let result = await Task.detached(priority: .userInitiated) {
                InspectorPreviewClassifier.loadContent(for: currentEntry)
            }.value
            guard !Task.isCancelled else { return }
            loaded = result
            if case .image = result {
                let url = currentEntry.url
                let cgThumb = await Task.detached(priority: .userInitiated) {
                    Self.downsampledCGImage(at: url, maxPixelSize: 640)
                }.value
                if !Task.isCancelled, let cgThumb {
                    loadedImage = NSImage(cgImage: cgThumb, size: NSSize(width: cgThumb.width, height: cgThumb.height))
                }
            }
        }
    }

    private nonisolated static func downsampledCGImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private func loadForcedText() {
        let url = entry.url
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                InspectorPreviewClassifier.loadText(from: url)
            }.value
            if case .text = result {
                loaded = result
            } else {
                binaryNotice = true
            }
        }
    }

    private func saveDraft() {
        let url = entry.url
        let text = draftText
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            let lines = text.isEmpty ? 0 : text.reduce(1) { $0 + ($1 == "\n" ? 1 : 0) }
            loaded = .text(content: text, lineCount: lines, truncated: false)
            isEditing = false
            saveError = nil
            savedBanner = true
            NotificationCenter.default.post(
                name: .xfinderFilesChanged,
                object: nil,
                userInfo: ["folders": [url.deletingLastPathComponent()]]
            )
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                savedBanner = false
            }
        } catch {
            saveError = error.localizedDescription
        }
    }
}

@MainActor
private struct InlinePDFPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        view.backgroundColor = .textBackgroundColor
        view.document = PDFDocument(url: url)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            view.document = PDFDocument(url: url)
        }
    }
}

@MainActor
private struct InlineMediaPreview: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        view.player = AVPlayer(url: url)
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {
        let currentURL = (view.player?.currentItem?.asset as? AVURLAsset)?.url
        if currentURL != url {
            view.player?.pause()
            view.player = AVPlayer(url: url)
        }
    }

    static func dismantleNSView(_ view: AVPlayerView, coordinator: ()) {
        view.player?.pause()
        view.player = nil
    }
}
