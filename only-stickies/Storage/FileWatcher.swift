import Foundation

/// Watches a directory and invokes a callback when any file in it changes.
/// Uses DispatchSource for low-latency local file events.
final class FileWatcher {
    private let url: URL
    private let onChange: (URL) -> Void
    private let queue = DispatchQueue(label: "FileWatcher")
    private var source: DispatchSourceFileSystemObject?
    private var fileDescriptor: CInt = -1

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
            // Naive: emit the directory URL. Caller filters by file.
            self.onChange(self.url)
        }
        src.setCancelHandler { [fd = fileDescriptor] in
            close(fd)
        }
        src.resume()
        source = src
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    deinit { stop() }
}
