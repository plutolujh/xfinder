import AppKit
import QuickLookThumbnailing
import SwiftUI

@MainActor
enum ThumbnailCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 400
        return cache
    }()

    static func cachedImage(for entry: FileEntry, size: CGFloat) -> NSImage? {
        cache.object(forKey: cacheKey(for: entry, size: size))
    }

    static func thumbnail(for entry: FileEntry, size: CGFloat) async -> NSImage? {
        guard !entry.isDirectory, !entry.isPackage else { return nil }
        let key = cacheKey(for: entry, size: size)
        if let cached = cache.object(forKey: key) {
            return cached
        }

        let pixelSize = max(32, min(512, (size / 16).rounded(.up) * 16))
        let scale = NSScreen.main?.backingScaleFactor ?? 2.0
        let request = QLThumbnailGenerator.Request(
            fileAt: entry.url,
            size: CGSize(width: pixelSize, height: pixelSize),
            scale: scale,
            representationTypes: .thumbnail
        )
        request.iconMode = true

        let image: NSImage? = await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { representation, _ in
                continuation.resume(returning: representation?.nsImage)
            }
        }
        if let image {
            cache.setObject(image, forKey: key)
        }
        return image
    }

    private static func cacheKey(for entry: FileEntry, size: CGFloat) -> NSString {
        let bucket = Int((size / 16).rounded(.up) * 16)
        let mtime = Int(entry.modified.timeIntervalSinceReferenceDate)
        return "\(entry.url.path)|\(bucket)|\(mtime)|\(entry.size)" as NSString
    }
}

@MainActor
struct FileThumbnailView: View {
    let entry: FileEntry
    let size: CGFloat
    @State private var thumbnail: NSImage?

    var body: some View {
        let image = thumbnail ?? ThumbnailCache.cachedImage(for: entry, size: size) ?? fileIcon(for: entry)
        Image(nsImage: image)
            .resizable()
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
            .task(id: "\(entry.url.path)|\(Int(size))|\(entry.modified.timeIntervalSinceReferenceDate)") {
                guard !entry.isDirectory, !entry.isPackage, size >= 24 else {
                    thumbnail = nil
                    return
                }
                if let cached = ThumbnailCache.cachedImage(for: entry, size: size) {
                    thumbnail = cached
                    return
                }
                let generated = await ThumbnailCache.thumbnail(for: entry, size: size)
                if !Task.isCancelled {
                    thumbnail = generated
                }
            }
    }
}
