import Foundation
import Dispatch
import Darwin

/// Watches a single local directory for external filesystem mutations using a non-blocking
/// `DispatchSourceFileSystemObject` (`O_EVTONLY`) with debounced notifications.
final class DirectoryWatcher: @unchecked Sendable {
    private let queue = DispatchQueue(label: "app.xfinder.directory-watcher", qos: .utility)
    private let debounceInterval: DispatchTimeInterval
    private var source: DispatchSourceFileSystemObject?
    private var pendingWork: DispatchWorkItem?
    private var watchedPath: String?

    init(debounceMilliseconds: Int = 250) {
        self.debounceInterval = .milliseconds(max(0, debounceMilliseconds))
    }

    func watch(url: URL, onChange: @escaping @Sendable () -> Void) {
        let path = url.standardizedFileURL.path
        queue.async { [weak self] in
            guard let self else { return }
            self.stopLocked()
            let fd = open(path, O_EVTONLY)
            guard fd >= 0 else { return }

            let source = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: fd,
                eventMask: [.write, .delete, .rename, .attrib, .extend, .link, .revoke],
                queue: self.queue
            )
            self.watchedPath = path
            self.source = source

            source.setEventHandler { [weak self] in
                guard let self else { return }
                let flags = source.data
                self.pendingWork?.cancel()
                let work = DispatchWorkItem { [weak self] in
                    guard let self, self.watchedPath == path else { return }
                    onChange()
                }
                self.pendingWork = work
                if flags.contains(.delete) || flags.contains(.revoke) {
                    self.queue.async(execute: work)
                    self.stopLocked(preservePendingWork: true)
                } else {
                    self.queue.asyncAfter(deadline: .now() + self.debounceInterval, execute: work)
                }
            }
            source.setCancelHandler {
                close(fd)
            }
            source.resume()
        }
    }

    func stop() {
        queue.async { [weak self] in
            self?.stopLocked()
        }
    }

    private func stopLocked(preservePendingWork: Bool = false) {
        if !preservePendingWork {
            pendingWork?.cancel()
            pendingWork = nil
            watchedPath = nil
        }
        if let existing = source {
            source = nil
            existing.cancel()
        }
    }

    deinit {
        pendingWork?.cancel()
        pendingWork = nil
        if let existing = source {
            source = nil
            existing.cancel()
        }
    }
}
