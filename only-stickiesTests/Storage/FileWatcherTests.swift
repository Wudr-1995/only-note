import XCTest
@testable import only_stickies

final class FileWatcherTests: XCTestCase {
    func testReceivesCallbackOnFileChange() throws {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("fw-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let file = tmp.appendingPathComponent("a.md")
        try "init".write(to: file, atomically: true, encoding: .utf8)

        let exp = expectation(description: "callback")
        exp.assertForOverFulfill = false
        let watcher = try FileWatcher(url: tmp) { url in
            // Naive implementation emits the watched directory URL on any change.
            // Filter to ensure the URL belongs to the watched directory.
            if url == tmp { exp.fulfill() }
        }
        defer { watcher.stop() }

        // Give the watcher a moment to start
        Thread.sleep(forTimeInterval: 0.1)

        try "changed".write(to: file, atomically: true, encoding: .utf8)

        wait(for: [exp], timeout: 2.0)
    }
}
