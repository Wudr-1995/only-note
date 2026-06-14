import Foundation

/// Watches a directory and invokes a callback when any file in it changes.
/// Uses DispatchSource for low-latency local file events.
/// Automatically restarts if the source is cancelled externally (e.g.
/// the watched directory is deleted or renamed). Call `stop()` to
/// permanently disable the watcher.
final class FileWatcher {
    private let url: URL
    private let onChange: (URL) -> Void
    private let queue = DispatchQueue(label: "FileWatcher")
    private var source: DispatchSourceFileSystemObject?
    private var fileDescriptor: CInt = -1
    private var isIntentionallyStopped = false

    init(url: URL, onChange: @escaping (URL) -> Void) throws {
        self.url = url
        self.onChange = onChange
        start()
    }

    private func start() {
        fileDescriptor = open(url.path, O_EVTONLY)
        guard fileDescriptor != -1 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fileDescriptor,
            eventMask: [.write, .extend, .rename, .delete],
            queue: queue
        )
        src.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.onChange(self.url)
        }
        src.setCancelHandler { [weak self, fd = fileDescriptor] in
            close(fd)
            guard let self = self, !self.isIntentionallyStopped else { return }
            // Directory was deleted/renamed externally. Retry until it
            // reappears (e.g. user recreates it, iCloud syncs it back).
            DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let self = self, !self.isIntentionallyStopped else { return }
                guard FileManager.default.fileExists(atPath: self.url.path) else {
                    // Still gone — reschedule. The closure runs once,
                    // so we recurse through the same retry path.
                    DispatchQueue.global().asyncAfter(deadline: .now() + 2) { [weak self] in
                        self?.queue.async { [weak self] in
                            self?.start()
                        }
                    }
                    return
                }
                self.queue.async { [weak self] in
                    self?.start()
                }
            }
        }
        src.resume()
        source = src
    }

    func stop() {
        isIntentionallyStopped = true
        source?.cancel()
        source = nil
    }

    deinit { stop() }
}
