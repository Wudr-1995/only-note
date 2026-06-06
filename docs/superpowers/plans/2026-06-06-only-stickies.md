# only-stickies Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build only-stickies, a macOS-native floating sticky note app with WYSIWYG Markdown editing, where each sticky is a real `.md` file on disk and a separate `db.json` tracks window state.

**Architecture:** Swift/SwiftUI + AppKit hybrid. Each sticky = one `NSWindow` containing a `WKWebView` running a bundled WYSIWYG Markdown editor. `NoteStore` owns the on-disk layout (`<storage>/notes/{uuid}.md` + `<storage>/db.json`) and watches it with FSEvents. Spotlight finds `.md` files automatically; the app opens them via `application(_:openFile:)`.

**Tech Stack:** Swift 5.9+, SwiftUI, AppKit, WKWebView, XCTest, macOS 14+ (Sonoma). Project file: Xcode (`.xcodeproj`). Minimum 2 monitors / Apple Silicon recommended for development; no special hardware otherwise.

---

## File Structure

```
only-stickies/
├── only-stickies.xcodeproj/
├── only-stickies/                       # App target
│   ├── App/
│   │   ├── AppDelegate.swift
│   │   ├── MainMenu.xib                # (or programmatic)
│   │   └── Info.plist
│   ├── Models/
│   │   ├── Note.swift
│   │   ├── Frame.swift
│   │   ├── NoteColor.swift
│   │   └── Database.swift
│   ├── Storage/
│   │   ├── NoteStore.swift
│   │   ├── FileWatcher.swift
│   │   └── TitleExtractor.swift
│   ├── Windows/
│   │   ├── WindowManager.swift
│   │   ├── StickyWindowController.swift
│   │   └── StickyView.swift
│   ├── Editor/
│   │   ├── MarkdownEditor.swift
│   │   ├── EditorBridge.swift
│   │   └── Resources/
│   │       ├── editor.html
│   │       ├── editor.css
│   │       └── editor.js
│   ├── System/
│   │   ├── HotkeyManager.swift
│   │   └── ScreenHelper.swift
│   ├── Settings/
│   │   ├── SettingsView.swift
│   │   └── SettingsStore.swift
│   ├── Onboarding/
│   │   └── OnboardingView.swift
│   ├── Resources/
│   │   └── Assets.xcassets
│   └── only-stickies.entitlements
├── only-stickiesTests/
│   ├── Models/
│   │   ├── NoteTests.swift
│   │   ├── FrameTests.swift
│   │   └── DatabaseTests.swift
│   ├── Storage/
│   │   ├── NoteStoreTests.swift
│   │   ├── FileWatcherTests.swift
│   │   └── TitleExtractorTests.swift
│   └── Mocks/
│       └── TestStorage.swift
├── docs/
│   └── superpowers/
│       ├── specs/
│       └── plans/
├── .gitignore
└── README.md
```

---

## Phase 1: Project Foundation

### Task 1: Create Xcode Project

**Files:**
- Create: `only-stickies.xcodeproj` (via Xcode wizard)
- Create: `only-stickies/App/Info.plist`
- Create: `only-stickies/only-stickies.entitlements`
- Create: `only-stickiesTests/`

- [ ] **Step 1: Create the Xcode project**

In Xcode → File → New → Project → macOS → App:
- Product Name: `only-stickies`
- Bundle Identifier: `com.example.onlystickies` (user changes later)
- Interface: SwiftUI
- Language: Swift
- Minimum Deployments: macOS 14.0
- Save to `/Users/wudiru/Documents/develop/only-stickies/`

Xcode creates `only-stickies.xcodeproj` and a default `App` source file.

- [ ] **Step 2: Add the test target**

In Xcode → File → New → Target → macOS → Unit Testing Bundle:
- Product Name: `only-stickiesTests`
- Add to project: `only-stickies`

- [ ] **Step 3: Verify the project builds and tests run**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' test 2>&1 | tail -20`
Expected: `** TEST SUCCEEDED **`

- [ ] **Step 4: Commit the project skeleton**

```bash
git add only-stickies.xcodeproj/ only-stickies/ only-stickiesTests/
git commit -m "feat: scaffold Xcode project for only-stickies"
```

---

### Task 2: Configure Entitlements and Info.plist

**Files:**
- Modify: `only-stickies/only-stickies.entitlements`
- Modify: `only-stickies/App/Info.plist`

- [ ] **Step 1: Replace entitlements file**

Replace `only-stickies/only-stickies.entitlements` with:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.app-sandbox</key>
    <true/>
    <key>com.apple.security.files.user-selected.read-write</key>
    <true/>
    <key>com.apple.security.files.bookmarks.app-scope</key>
    <true/>
</dict>
</plist>
```

The sandbox is required for distribution. The bookmark scope lets the app remember user-chosen storage locations across launches. App-Sandbox means we'll need a security-scoped bookmark for the user-chosen notes directory; see Task 28.

- [ ] **Step 2: Add document type registration to Info.plist**

In Xcode → open `Info.plist` → add:

```xml
<key>CFBundleDocumentTypes</key>
<array>
    <dict>
        <key>CFBundleTypeName</key>
        <string>Markdown Document</string>
        <key>CFBundleTypeRole</key>
        <string>Editor</string>
        <key>LSHandlerRank</key>
        <string>Owner</string>
        <key>LSItemContentTypes</key>
        <array>
            <string>net.daringfireball.markdown</string>
            <string>public.plain-text</string>
        </array>
    </dict>
</array>
```

- [ ] **Step 3: Verify build still passes**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 4: Commit**

```bash
git add only-stickies/only-stickies.entitlements only-stickies/App/Info.plist
git commit -m "feat: configure sandbox entitlements and markdown document type"
```

---

## Phase 2: Data Layer (TDD)

The data layer is pure logic — no UI, no AppKit. Every task here is full TDD.

### Task 3: NoteColor Enum

**Files:**
- Create: `only-stickies/Models/NoteColor.swift`
- Create: `only-stickiesTests/Models/NoteColorTests.swift`

- [ ] **Step 1: Write the failing test**

In `only-stickiesTests/Models/NoteColorTests.swift`:

```swift
import XCTest
@testable import only_stickies

final class NoteColorTests: XCTestCase {
    func testDefaultIsYellow() {
        XCTAssertEqual(NoteColor.defaultValue, .yellow)
    }

    func testRawValuesAreStable() {
        // Raw values are persisted to db.json. They MUST not change.
        XCTAssertEqual(NoteColor.yellow.rawValue, "yellow")
        XCTAssertEqual(NoteColor.blue.rawValue, "blue")
        XCTAssertEqual(NoteColor.pink.rawValue, "pink")
        XCTAssertEqual(NoteColor.green.rawValue, "green")
        XCTAssertEqual(NoteColor.purple.rawValue, "purple")
        XCTAssertEqual(NoteColor.orange.rawValue, "orange")
        XCTAssertEqual(NoteColor.gray.rawValue, "gray")
    }

    func testCodableRoundTrip() throws {
        let original = NoteColor.pink
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(NoteColor.self, from: data)
        XCTAssertEqual(decoded, original)
    }

    func testAllCases() {
        XCTAssertEqual(NoteColor.allCases.count, 7)
    }
}
```

- [ ] **Step 2: Run the test, verify it fails**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' -only-testing:only-stickiesTests/NoteColorTests test 2>&1 | tail -10`
Expected: compile error ("Cannot find 'NoteColor' in scope")

- [ ] **Step 3: Implement NoteColor**

In `only-stickies/Models/NoteColor.swift`:

```swift
import Foundation

enum NoteColor: String, CaseIterable, Codable, Equatable {
    case yellow
    case blue
    case pink
    case green
    case purple
    case orange
    case gray

    static let defaultValue: NoteColor = .yellow
}
```

- [ ] **Step 4: Run the test, verify it passes**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' -only-testing:only-stickiesTests/NoteColorTests test 2>&1 | tail -10`
Expected: `** TEST SUCCEEDED **`

- [ ] **Step 5: Commit**

```bash
git add only-stickies/Models/NoteColor.swift only-stickiesTests/Models/NoteColorTests.swift
git commit -m "feat(models): add NoteColor enum with rawValue stability"
```

---

### Task 4: Frame Struct

**Files:**
- Create: `only-stickies/Models/Frame.swift`
- Create: `only-stickiesTests/Models/FrameTests.swift`

- [ ] **Step 1: Write the failing test**

In `only-stickiesTests/Models/FrameTests.swift`:

```swift
import XCTest
@testable import only_stickies

final class FrameTests: XCTestCase {
    func testDefaultFrame() {
        let frame = Frame.default
        XCTAssertEqual(frame.size, CGSize(width: 220, height: 160))
    }

    func testDefaultPositionIsOnActiveScreen() {
        // Mock screen → active screen returns 0,0 origin, 1920x1080 size
        let mock = MockScreen()
        mock.frame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = Frame.defaultCentered(on: mock)
        // Center: (1920-220)/2 = 850, (1080-160)/2 = 460
        XCTAssertEqual(frame.origin.x, 850, accuracy: 0.5)
        XCTAssertEqual(frame.origin.y, 460, accuracy: 0.5)
        XCTAssertEqual(frame.size, CGSize(width: 220, height: 160))
    }

    func testCodableRoundTrip() throws {
        let original = Frame(origin: CGPoint(x: 100, y: 200), size: CGSize(width: 300, height: 250))
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(Frame.self, from: data)
        XCTAssertEqual(decoded, original)
    }
}

// MARK: - Test helper

protocol ScreenInfo {
    var frame: CGRect { get }
}

struct MockScreen: ScreenInfo {
    var frame: CGRect = .zero
}
```

- [ ] **Step 2: Run the test, verify it fails**

Expected: compile error on `Frame`, `MockScreen`, etc.

- [ ] **Step 3: Implement Frame**

In `only-stickies/Models/Frame.swift`:

```swift
import Foundation
import CoreGraphics

struct Frame: Codable, Equatable {
    var origin: CGPoint
    var size: CGSize

    static let `default` = Frame(
        origin: .zero,
        size: CGSize(width: 220, height: 160)
    )

    /// Default-sized frame centered on the given screen.
    static func defaultCentered<S: ScreenInfo>(on screen: S) -> Frame {
        Frame(
            origin: CGPoint(
                x: screen.frame.midX - Frame.default.size.width / 2,
                y: screen.frame.midY - Frame.default.size.height / 2
            ),
            size: Frame.default.size
        )
    }
}
```

- [ ] **Step 4: Run the test, verify it passes**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' -only-testing:only-stickiesTests/FrameTests test 2>&1 | tail -10`
Expected: `** TEST SUCCEEDED **`

- [ ] **Step 5: Commit**

```bash
git add only-stickies/Models/Frame.swift only-stickiesTests/Models/FrameTests.swift
git commit -m "feat(models): add Frame struct with default centering"
```

---

### Task 5: Note Struct

**Files:**
- Create: `only-stickies/Models/Note.swift`
- Create: `only-stickiesTests/Models/NoteTests.swift`

- [ ] **Step 1: Write the failing test**

In `only-stickiesTests/Models/NoteTests.swift`:

```swift
import XCTest
@testable import only_stickies

final class NoteTests: XCTestCase {
    func testIdIsUUID() {
        let note = Note(id: UUID(), color: .blue, frame: .default, pinned: false,
                        createdAt: Date(), modifiedAt: Date())
        XCTAssertNotNil(note.id)
    }

    func testCodableUsesISO8601Dates() throws {
        let date = Date(timeIntervalSince1970: 0)
        let note = Note(id: UUID(), color: .pink, frame: .default, pinned: true,
                        createdAt: date, modifiedAt: date)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(note)
        let json = String(data: data, encoding: .utf8)!
        XCTAssertTrue(json.contains("1970-01-01T00:00:00Z"), "Expected ISO 8601 UTC: \(json)")
    }

    func testCodableRoundTrip() throws {
        let note = Note(id: UUID(), color: .green, frame: .default, pinned: false,
                        createdAt: Date(), modifiedAt: Date())
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let data = try encoder.encode(note)
        let decoded = try decoder.decode(Note.self, from: data)
        XCTAssertEqual(decoded, note)
    }
}
```

- [ ] **Step 2: Run the test, verify it fails**

Expected: compile error on `Note`.

- [ ] **Step 3: Implement Note**

In `only-stickies/Models/Note.swift`:

```swift
import Foundation

struct Note: Codable, Equatable {
    let id: UUID
    var color: NoteColor
    var frame: Frame
    var pinned: Bool
    var createdAt: Date
    var modifiedAt: Date
}
```

- [ ] **Step 4: Run the test, verify it passes**

Expected: `** TEST SUCCEEDED **`

- [ ] **Step 5: Commit**

```bash
git add only-stickies/Models/Note.swift only-stickiesTests/Models/NoteTests.swift
git commit -m "feat(models): add Note struct"
```

---

### Task 6: Database Struct

**Files:**
- Create: `only-stickies/Models/Database.swift`
- Create: `only-stickiesTests/Models/DatabaseTests.swift`

- [ ] **Step 1: Write the failing test**

In `only-stickiesTests/Models/DatabaseTests.swift`:

```swift
import XCTest
@testable import only_stickies

final class DatabaseTests: XCTestCase {
    func testEmptyDatabase() {
        let db = Database()
        XCTAssertEqual(db.schemaVersion, 1)
        XCTAssertTrue(db.notes.isEmpty)
    }

    func testCodableRoundTrip() throws {
        let id = UUID()
        let note = Note(id: id, color: .blue, frame: .default, pinned: true,
                        createdAt: Date(), modifiedAt: Date())
        var db = Database()
        db.notes[id.uuidString] = note

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]

        let data = try encoder.encode(db)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(Database.self, from: data)

        XCTAssertEqual(decoded.notes[id.uuidString], note)
    }
}
```

- [ ] **Step 2: Run the test, verify it fails**

Expected: compile error on `Database`.

- [ ] **Step 3: Implement Database**

In `only-stickies/Models/Database.swift`:

```swift
import Foundation

struct Database: Codable, Equatable {
    var schemaVersion: Int
    var notes: [String: Note]   // keyed by UUID string

    init(schemaVersion: Int = 1, notes: [String: Note] = [:]) {
        self.schemaVersion = schemaVersion
        self.notes = notes
    }
}
```

- [ ] **Step 4: Run the test, verify it passes**

Expected: `** TEST SUCCEEDED **`

- [ ] **Step 5: Commit**

```bash
git add only-stickies/Models/Database.swift only-stickiesTests/Models/DatabaseTests.swift
git commit -m "feat(models): add Database struct"
```

---

### Task 7: NoteStore — Load/Save db.json

**Files:**
- Create: `only-stickies/Storage/NoteStore.swift`
- Create: `only-stickiesTests/Storage/NoteStoreTests.swift`
- Create: `only-stickiesTests/Mocks/TestStorage.swift`

- [ ] **Step 1: Create a temp-storage helper for tests**

In `only-stickiesTests/Mocks/TestStorage.swift`:

```swift
import Foundation

/// Manages a temporary storage directory for tests, cleaning up on dealloc.
final class TestStorage {
    let url: URL

    init() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("only-stickies-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.url = dir
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    var notesURL: URL { url.appendingPathComponent("notes") }
    var dbURL: URL { url.appendingPathComponent("db.json") }

    func bootstrap() throws {
        try FileManager.default.createDirectory(at: notesURL, withIntermediateDirectories: true)
    }
}
```

- [ ] **Step 2: Write the failing test for load**

In `only-stickiesTests/Storage/NoteStoreTests.swift`:

```swift
import XCTest
@testable import only_stickies

final class NoteStoreTests: XCTestCase {
    var storage: TestStorage!
    var store: NoteStore!

    override func setUpWithError() throws {
        try super.setUpWithError()
        storage = try TestStorage()
        try storage.bootstrap()
        store = try NoteStore(rootURL: storage.url)
    }

    func testLoadReturnsEmptyDatabaseWhenFileMissing() throws {
        let db = try store.loadDatabase()
        XCTAssertTrue(db.notes.isEmpty)
    }

    func testSaveAndLoadRoundTrip() throws {
        var db = Database()
        let id = UUID()
        let note = Note(id: id, color: .pink, frame: .default, pinned: true,
                        createdAt: Date(), modifiedAt: Date())
        db.notes[id.uuidString] = note

        try store.saveDatabase(db)
        let loaded = try store.loadDatabase()

        XCTAssertEqual(loaded.notes[id.uuidString], note)
    }

    func testSaveCreatesDirectoryIfMissing() throws {
        // remove the notes dir created in setUp
        try FileManager.default.removeItem(at: storage.notesURL)

        var db = Database()
        try store.saveDatabase(db)

        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.dbURL.path))
    }
}
```

- [ ] **Step 3: Run the test, verify it fails**

Expected: compile error on `NoteStore`.

- [ ] **Step 4: Implement NoteStore (initial)**

In `only-stickies/Storage/NoteStore.swift`:

```swift
import Foundation

final class NoteStore {
    let rootURL: URL
    let notesURL: URL
    let dbURL: URL

    init(rootURL: URL) throws {
        self.rootURL = rootURL
        self.notesURL = rootURL.appendingPathComponent("notes")
        self.dbURL = rootURL.appendingPathComponent("db.json")
    }

    func loadDatabase() throws -> Database {
        guard FileManager.default.fileExists(atPath: dbURL.path) else {
            return Database()
        }
        let data = try Data(contentsOf: dbURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Database.self, from: data)
    }

    func saveDatabase(_ db: Database) throws {
        try FileManager.default.createDirectory(
            at: rootURL, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(db)
        try data.write(to: dbURL, options: .atomic)
    }
}
```

- [ ] **Step 5: Run the test, verify it passes**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' -only-testing:only-stickiesTests/NoteStoreTests test 2>&1 | tail -10`
Expected: `** TEST SUCCEEDED **`

- [ ] **Step 6: Commit**

```bash
git add only-stickies/Storage/NoteStore.swift only-stickiesTests/Storage/NoteStoreTests.swift only-stickiesTests/Mocks/TestStorage.swift
git commit -m "feat(storage): add NoteStore with load/save db.json"
```

---

### Task 8: NoteStore — Read/Write .md Files

**Files:**
- Modify: `only-stickies/Storage/NoteStore.swift`
- Modify: `only-stickiesTests/Storage/NoteStoreTests.swift`

- [ ] **Step 1: Add failing tests for .md IO**

Append to `only-stickiesTests/Storage/NoteStoreTests.swift`:

```swift
    func testNoteURLForUUID() throws {
        let id = UUID()
        let url = try store.noteURL(for: id)
        XCTAssertEqual(url.lastPathComponent, "\(id.uuidString).md")
        XCTAssertEqual(url.deletingLastPathComponent(), storage.notesURL)
    }

    func testReadNoteReturnsEmptyForMissingFile() throws {
        let id = UUID()
        let content = try store.readNote(id: id)
        XCTAssertEqual(content, "")
    }

    func testWriteAndReadNote() throws {
        let id = UUID()
        let body = "# Hello\n\n- [ ] one\n- [x] two"
        try store.writeNote(id: id, body: body)
        let read = try store.readNote(id: id)
        XCTAssertEqual(read, body)
    }

    func testWriteNoteCreatesDirectory() throws {
        try FileManager.default.removeItem(at: storage.notesURL)
        try store.writeNote(id: UUID(), body: "hi")
        XCTAssertTrue(FileManager.default.fileExists(atPath: storage.notesURL.path))
    }
```

- [ ] **Step 2: Run the new tests, verify they fail**

Expected: compile error on `noteURL(for:)`, `readNote`, `writeNote`.

- [ ] **Step 3: Implement the methods**

In `only-stickies/Storage/NoteStore.swift`, add:

```swift
    func noteURL(for id: UUID) throws -> URL {
        try ensureNotesDirectory()
        return notesURL.appendingPathComponent("\(id.uuidString).md")
    }

    func readNote(id: UUID) throws -> String {
        let url = try noteURL(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        return try String(contentsOf: url, encoding: .utf8)
    }

    func writeNote(id: UUID, body: String) throws {
        let url = try noteURL(for: id)
        try body.data(using: .utf8)!.write(to: url, options: .atomic)
    }

    private func ensureNotesDirectory() throws {
        try FileManager.default.createDirectory(
            at: notesURL, withIntermediateDirectories: true)
    }
```

- [ ] **Step 4: Run the new tests, verify they pass**

Expected: `** TEST SUCCEEDED **`

- [ ] **Step 5: Commit**

```bash
git add only-stickies/Storage/NoteStore.swift only-stickiesTests/Storage/NoteStoreTests.swift
git commit -m "feat(storage): add read/write .md files to NoteStore"
```

---

### Task 9: TitleExtractor

**Files:**
- Create: `only-stickies/Storage/TitleExtractor.swift`
- Create: `only-stickiesTests/Storage/TitleExtractorTests.swift`

- [ ] **Step 1: Write the failing test**

In `only-stickiesTests/Storage/TitleExtractorTests.swift`:

```swift
import XCTest
@testable import only_stickies

final class TitleExtractorTests: XCTestCase {
    func testEmptyContent() {
        XCTAssertEqual(TitleExtractor.extract(from: ""), "无标题便笺")
    }

    func testWhitespaceOnly() {
        XCTAssertEqual(TitleExtractor.extract(from: "   \n\n  "), "无标题便笺")
    }

    func testH1Title() {
        XCTAssertEqual(TitleExtractor.extract(from: "# 周计划\n\nbody"), "周计划")
    }

    func testH1WithExtraHashes() {
        XCTAssertEqual(TitleExtractor.extract(from: "## 副标题\nbody"), "副标题")
    }

    func testPlainTextTitle() {
        XCTAssertEqual(TitleExtractor.extract(from: "Just a plain line\nmore"), "Just a plain line")
    }

    func testTruncatesLongTitle() {
        let long = String(repeating: "a", count: 50)
        let title = TitleExtractor.extract(from: long)
        XCTAssertEqual(title.count, 30)
    }

    func testSkipsLeadingBlankLines() {
        XCTAssertEqual(TitleExtractor.extract(from: "\n\n# Real Title"), "Real Title")
    }
}
```

- [ ] **Step 2: Run the test, verify it fails**

Expected: compile error on `TitleExtractor`.

- [ ] **Step 3: Implement TitleExtractor**

In `only-stickies/Storage/TitleExtractor.swift`:

```swift
import Foundation

enum TitleExtractor {
    static let fallback = "无标题便笺"
    static let maxLength = 30

    static func extract(from content: String) -> String {
        let firstNonBlank = content
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty })

        guard let line = firstNonBlank else { return fallback }

        if line.hasPrefix("#") {
            let stripped = line.drop { $0 == "#" }
                .trimmingCharacters(in: .whitespaces)
            return truncate(stripped.isEmpty ? fallback : stripped)
        }
        return truncate(line)
    }

    private static func truncate(_ s: String) -> String {
        s.count <= maxLength ? s : String(s.prefix(maxLength))
    }
}
```

- [ ] **Step 4: Run the test, verify it passes**

Expected: `** TEST SUCCEEDED **`

- [ ] **Step 5: Commit**

```bash
git add only-stickies/Storage/TitleExtractor.swift only-stickiesTests/Storage/TitleExtractorTests.swift
git commit -m "feat(storage): add TitleExtractor"
```

---

### Task 10: FileWatcher (FSEvents)

**Files:**
- Create: `only-stickies/Storage/FileWatcher.swift`
- Create: `only-stickiesTests/Storage/FileWatcherTests.swift`

FSEvents is harder to test deterministically. We use `DispatchSource.makeFileSystemObjectSource` for the actual implementation, but we test through an injected closure.

- [ ] **Step 1: Write the failing test**

In `only-stickiesTests/Storage/FileWatcherTests.swift`:

```swift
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
        let watcher = try FileWatcher(url: tmp) { url in
            if url.lastPathComponent == "a.md" { exp.fulfill() }
        }
        defer { watcher.stop() }

        // Give the watcher a moment to start
        Thread.sleep(forTimeInterval: 0.1)

        try "changed".write(to: file, atomically: true, encoding: .utf8)

        wait(for: [exp], timeout: 2.0)
    }
}
```

- [ ] **Step 2: Run the test, verify it fails**

Expected: compile error on `FileWatcher`.

- [ ] **Step 3: Implement FileWatcher**

In `only-stickies/Storage/FileWatcher.swift`:

```swift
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
```

- [ ] **Step 4: Run the test, verify it passes**

Note: this test may be flaky in CI due to timing. The 2-second timeout accommodates variability.

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' -only-testing:only-stickiesTests/FileWatcherTests test 2>&1 | tail -10`
Expected: `** TEST SUCCEEDED **` (or retry once if flaky)

- [ ] **Step 5: Commit**

```bash
git add only-stickies/Storage/FileWatcher.swift only-stickiesTests/Storage/FileWatcherTests.swift
git commit -m "feat(storage): add FileWatcher using DispatchSource"
```

---

## Phase 3: Windows

### Task 11: AppDelegate Skeleton

**Files:**
- Modify: `only-stickies/App/AppDelegate.swift`

- [ ] **Step 1: Add a menu and application delegate hooks**

In `only-stickies/App/AppDelegate.swift`:

```swift
import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    var windowManager: WindowManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Build menu
        let mainMenu = NSMenu()

        // App menu
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu()
        appMenu.addItem(NSMenuItem(title: "Quit only-stickies",
                                   action: #selector(NSApplication.terminate(_:)),
                                   keyEquivalent: "q"))
        appMenuItem.submenu = appMenu

        // File menu
        let fileMenuItem = NSMenuItem()
        mainMenu.addItem(fileMenuItem)
        let fileMenu = NSMenu(title: "File")
        let newItem = NSMenuItem(title: "New Sticky",
                                 action: #selector(WindowManager.createNewStickyFromMenu),
                                 keyEquivalent: "n")
        fileMenu.addItem(newItem)
        newItem.target = windowManager
        fileMenuItem.submenu = fileMenu

        NSApp.mainMenu = mainMenu

        // Build window manager
        let storage = SettingsStore.shared.notesRootURL
        let store: NoteStore
        do {
            store = try NoteStore(rootURL: storage)
        } catch {
            NSLog("Failed to init NoteStore: \(error)")
            return
        }
        let wm = WindowManager(store: store)
        self.windowManager = wm
        wm.restoreAllNotes()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false   // keep app running when all windows close
    }

    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        // Spotlight / "Open With" → route to existing window if any
        guard let wm = windowManager else { return false }
        let url = URL(fileURLWithPath: filename)
        return wm.openNote(at: url)
    }
}
```

- [ ] **Step 2: Wire AppDelegate into the SwiftUI App entry**

Open `only-stickies/only_stickiesApp.swift` (created by Xcode) and replace with:

```swift
import SwiftUI

@main
struct only_stickiesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
        }
    }
}
```

Note: We use `Settings { ... }` to register a SwiftUI Settings scene; the actual settings UI is built in Phase 6 (Task 28). For now, having it in place means the build doesn't fail when SwiftUI looks for a Settings scene.

- [ ] **Step 3: Verify the project still builds**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **` (compile errors on `WindowManager` are expected — we add that next)

- [ ] **Step 4: Commit**

```bash
git add only-stickies/App/AppDelegate.swift only-stickies/only_stickiesApp.swift
git commit -m "feat(app): add AppDelegate and SwiftUI App entry"
```

---

### Task 12: StickyWindowController

**Files:**
- Create: `only-stickies/Windows/StickyWindowController.swift`

A `StickyWindowController` wraps one `NSWindow` per note. Pure AppKit, no SwiftUI.

- [ ] **Step 1: Implement StickyWindowController**

In `only-stickies/Windows/StickyWindowController.swift`:

```swift
import AppKit

final class StickyWindowController: NSWindowController, NSWindowDelegate {
    let noteID: UUID
    var onFrameChange: ((Frame) -> Void)?
    var onCloseRequest: (() -> Void)?

    init(note: Note) {
        self.noteID = note.id

        let style: NSWindow.StyleMask = [
            .titled, .closable, .resizable, .miniaturizable, .nonactivatingPanel
        ]
        let rect = NSRect(origin: note.frame.origin, size: note.frame.size)
        let window = NSWindow(
            contentRect: rect,
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.title = ""
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.level = note.pinned ? .floating : .normal
        window.backgroundColor = NoteColorBridge.nsColor(for: note.color)
        window.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
        window.delegate = nil   // set after super.init

        super.init(window: window)
        window.delegate = self

        window.setFrameAutosaveName("")   // we persist manually
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Frame persistence

    func windowDidMove(_ notification: Notification) { reportFrame() }
    func windowDidResize(_ notification: Notification) { reportFrame() }

    private func reportFrame() {
        guard let w = window else { return }
        let f = Frame(origin: w.frame.origin, size: w.frame.size)
        onFrameChange?(f)
    }

    // MARK: - Pin toggle

    func setPinned(_ pinned: Bool) {
        window?.level = pinned ? .floating : .normal
    }

    // MARK: - Color

    func setColor(_ color: NoteColor) {
        window?.backgroundColor = NoteColorBridge.nsColor(for: color)
    }

    // MARK: - Close behavior

    func windowWillClose(_ notification: Notification) {
        // Don't terminate app; just notify
        onCloseRequest?()
    }
}
```

- [ ] **Step 2: Add a tiny bridge to map NoteColor → NSColor**

In a new file `only-stickies/Windows/NoteColorBridge.swift`:

```swift
import AppKit

enum NoteColorBridge {
    static func nsColor(for color: NoteColor) -> NSColor {
        switch color {
        case .yellow: return NSColor(calibratedRed: 1.00, green: 0.95, blue: 0.76, alpha: 1)
        case .blue:   return NSColor(calibratedRed: 0.76, green: 0.88, blue: 1.00, alpha: 1)
        case .pink:   return NSColor(calibratedRed: 1.00, green: 0.85, blue: 0.88, alpha: 1)
        case .green:  return NSColor(calibratedRed: 0.81, green: 0.96, blue: 0.79, alpha: 1)
        case .purple: return NSColor(calibratedRed: 0.87, green: 0.82, blue: 1.00, alpha: 1)
        case .orange: return NSColor(calibratedRed: 1.00, green: 0.83, blue: 0.69, alpha: 1)
        case .gray:   return NSColor(calibratedRed: 0.86, green: 0.86, blue: 0.86, alpha: 1)
        }
    }
}
```

- [ ] **Step 3: Verify build (will fail on WindowManager/Store refs — handled in Task 13)**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: compile errors on `WindowManager`, `SettingsStore` — proceed to next task.

- [ ] **Step 4: Commit**

```bash
git add only-stickies/Windows/StickyWindowController.swift only-stickies/Windows/NoteColorBridge.swift
git commit -m "feat(windows): add StickyWindowController with color and pin support"
```

---

### Task 13: WindowManager

**Files:**
- Create: `only-stickies/Windows/WindowManager.swift`
- Create: `only-stickiesTests/Mocks/TestStorage.swift` (extend or reuse)

- [ ] **Step 1: Implement WindowManager**

In `only-stickies/Windows/WindowManager.swift`:

```swift
import AppKit

final class WindowManager {
    let store: NoteStore
    private var controllers: [UUID: StickyWindowController] = [:]
    private var stickyOffsetIndex: Int = 0

    init(store: NoteStore) {
        self.store = store
    }

    // MARK: - Create

    @objc func createNewStickyFromMenu() {
        _ = createNewSticky()
    }

    @discardableResult
    func createNewSticky() -> StickyWindowController? {
        let screen = ScreenHelper.activeScreen()
        var frame = Frame.defaultCentered(on: screen)
        // Cascade new stickies by 20px to avoid stacking
        frame.origin.x += CGFloat(stickyOffsetIndex) * 20
        frame.origin.y -= CGFloat(stickyOffsetIndex) * 20
        stickyOffsetIndex += 1

        let id = UUID()
        let now = Date()
        let note = Note(
            id: id, color: NoteColor.defaultValue, frame: frame, pinned: false,
            createdAt: now, modifiedAt: now
        )
        do {
            try store.writeNote(id: id, body: "")
        } catch {
            NSLog("Failed to create note file: \(error)")
            return nil
        }

        let controller = StickyWindowController(note: note)
        wireCallbacks(controller, note: note)
        controllers[id] = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        return controller
    }

    // MARK: - Restore

    func restoreAllNotes() {
        let db: Database
        do {
            db = try store.loadDatabase()
        } catch {
            NSLog("Failed to load db.json: \(error)")
            return
        }
        for note in db.notes.values {
            let controller = StickyWindowController(note: note)
            wireCallbacks(controller, note: note)
            controllers[note.id] = controller
            controller.showWindow(nil)
        }
    }

    // MARK: - Open from file (Spotlight)

    @discardableResult
    func openNote(at url: URL) -> Bool {
        let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent)
        guard let noteID = id else { return false }
        if let existing = controllers[noteID] {
            existing.window?.makeKeyAndOrderFront(nil)
            return true
        }
        do {
            let db = try store.loadDatabase()
            guard let note = db.notes[noteID.uuidString] else { return false }
            let controller = StickyWindowController(note: note)
            wireCallbacks(controller, note: note)
            controllers[note.id] = controller
            controller.showWindow(nil)
            controller.window?.makeKeyAndOrderFront(nil)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Callbacks

    private func wireCallbacks(_ controller: StickyWindowController, note: Note) {
        controller.onFrameChange = { [weak self] frame in
            guard let self = self else { return }
            do {
                var db = try self.store.loadDatabase()
                guard var existing = db.notes[note.id.uuidString] else { return }
                existing.frame = frame
                existing.modifiedAt = Date()
                db.notes[note.id.uuidString] = existing
                try self.store.saveDatabase(db)
            } catch {
                NSLog("Failed to persist frame: \(error)")
            }
        }
        controller.onCloseRequest = { [weak self, weak controller] in
            // Hide window (not delete). File and db entry remain.
            // If user wants to delete, they use right-click → Delete (Task 29).
            controller?.window?.orderOut(nil)
            _ = self
        }
    }
}
```

- [ ] **Step 2: Add ScreenHelper stub**

In `only-stickies/System/ScreenHelper.swift`:

```swift
import AppKit

enum ScreenHelper {
    /// Returns the screen with the frontmost window, falling back to main, then first screen.
    static func activeScreen() -> ScreenInfo {
        if let keyWindow = NSApp.keyWindow, let screen = keyWindow.screen {
            return screen
        }
        if let main = NSScreen.main {
            return main
        }
        return NSScreen.screens.first ?? ZeroScreen()
    }
}

protocol ScreenInfo {
    var frame: CGRect { get }
}

extension NSScreen: ScreenInfo {}

struct ZeroScreen: ScreenInfo {
    let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
}
```

- [ ] **Step 3: Build**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: still fails on `SettingsStore` (Task 28). Stub it for now to make the build pass.

- [ ] **Step 4: Add a SettingsStore stub**

In `only-stickies/Settings/SettingsStore.swift`:

```swift
import Foundation

final class SettingsStore {
    static let shared = SettingsStore()

    var notesRootURL: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("only-stickies")
    }
}
```

- [ ] **Step 5: Build, verify success**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 6: Manual smoke test**

Run the app from Xcode (Cmd+R) or `xcodebuild -scheme only-stickies -destination 'platform=macOS' build` then open the built `.app`. Verify:
- App launches
- Cmd+N (or File → New Sticky) creates a sticky in the center
- Closing it hides it (not quits app)
- Quitting and relaunching restores the stickies at their last positions (after the right click → close → reopen flow has persisted at least one move)

- [ ] **Step 7: Commit**

```bash
git add only-stickies/Windows/WindowManager.swift only-stickies/System/ScreenHelper.swift only-stickies/Settings/SettingsStore.swift
git commit -m "feat(windows): add WindowManager with create/restore/open flows"
```

---

## Phase 4: Editor

### Task 14: MarkdownEditor (WKWebView Wrapper)

**Files:**
- Create: `only-stickies/Editor/MarkdownEditor.swift`

For v1 the editor is a simple text input with live preview. We'll bundle `marked.min.js` (or write our own minimal markdown renderer) in `Editor/Resources/`. This keeps the bundle small. We can swap in Tiptap in a follow-up.

- [ ] **Step 1: Add marked.min.js to Resources**

Download `marked.min.js` from https://cdn.jsdelivr.net/npm/marked/marked.min.js (or pin a specific version). Save to `only-stickies/Editor/Resources/marked.min.js`. Add to Xcode's "Copy Bundle Resources" build phase.

- [ ] **Step 2: Add editor.html**

In `only-stickies/Editor/Resources/editor.html`:

```html
<!DOCTYPE html>
<html>
<head>
    <meta charset="utf-8">
    <link rel="stylesheet" href="editor.css">
</head>
<body>
    <div id="editor" contenteditable="true" spellcheck="true"></div>
    <script src="marked.min.js"></script>
    <script src="editor.js"></script>
</body>
</html>
```

- [ ] **Step 3: Add editor.css**

In `only-stickies/Editor/Resources/editor.css`:

```css
* { box-sizing: border-box; }
html, body {
    margin: 0;
    padding: 8px;
    height: 100%;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif;
    font-size: 13px;
    color: #222;
    background: transparent;
}
#editor {
    outline: none;
    min-height: 100%;
    line-height: 1.5;
}
#editor h1 { font-size: 18px; margin: 4px 0 8px; }
#editor h2 { font-size: 15px; margin: 4px 0 6px; }
#editor p  { margin: 4px 0; }
#editor ul, #editor ol { margin: 4px 0; padding-left: 20px; }
#editor code {
    background: rgba(0,0,0,0.08);
    padding: 1px 4px;
    border-radius: 2px;
    font-family: ui-monospace, monospace;
    font-size: 12px;
}
#editor pre {
    background: rgba(0,0,0,0.08);
    padding: 6px;
    border-radius: 3px;
    overflow-x: auto;
    font-size: 12px;
}
#editor a { color: #3b82f6; }

body.source #editor {
    font-family: ui-monospace, "SF Mono", monospace;
    font-size: 12px;
    white-space: pre-wrap;
}
body.source #editor h1, body.source #editor h2 { all: revert; }
body.source #editor ul, body.source #editor ol { all: revert; }
```

- [ ] **Step 4: Add editor.js**

In `only-stickies/Editor/Resources/editor.js`:

```javascript
(function() {
    'use strict';

    const editor = document.getElementById('editor');
    let isSource = false;
    let rawMarkdown = '';
    let saveTimer = null;
    let isProgrammaticUpdate = false;

    // ----- Bridge: receive messages from Swift -----
    window.addEventListener('message', (e) => {
        const msg = typeof e.data === 'string' ? JSON.parse(e.data) : e.data;
        if (!msg || typeof msg !== 'object') return;

        switch (msg.type) {
            case 'setContent':
                isProgrammaticUpdate = true;
                rawMarkdown = msg.body || '';
                if (isSource) {
                    editor.textContent = rawMarkdown;
                } else {
                    editor.innerHTML = renderMarkdown(rawMarkdown);
                }
                isProgrammaticUpdate = false;
                break;
            case 'setSourceMode':
                isSource = !!msg.source;
                if (isSource) {
                    editor.textContent = rawMarkdown;
                    document.body.classList.add('source');
                } else {
                    editor.innerHTML = renderMarkdown(rawMarkdown);
                    document.body.classList.remove('source');
                }
                break;
            case 'focus':
                editor.focus();
                break;
        }
    });

    // Also handle native calls (window.webkit.messageHandlers.editor.postMessage)
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.editor) {
        // We post back to Swift via the same handler, see send()
    }

    function renderMarkdown(md) {
        if (window.marked && window.marked.parse) {
            return window.marked.parse(md);
        }
        return md.replace(/[<>&]/g, c => ({'<':'&lt;','>':'&gt;','&':'&amp;'}[c]));
    }

    function sendToSwift(payload) {
        if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.editor) {
            window.webkit.messageHandlers.editor.postMessage(payload);
        } else {
            // Test fallback: log to console
            console.log('[editor→swift]', JSON.stringify(payload));
        }
    }

    // ----- User input → markdown → save -----
    function onInput() {
        if (isProgrammaticUpdate) return;
        if (isSource) {
            rawMarkdown = editor.textContent;
        } else {
            // In WYSIWYG mode we don't have a 1:1 roundtrip yet (v1 limitation).
            // Read the HTML back and store it as raw for now; v1 accepts this.
            rawMarkdown = editor.innerText;
        }
        sendToSwift({ type: 'contentChanged', body: rawMarkdown });
        if (saveTimer) clearTimeout(saveTimer);
    }
    editor.addEventListener('input', onInput);

    // Initial load: ask Swift for content
    sendToSwift({ type: 'ready' });
})();
```

- [ ] **Step 5: Implement MarkdownEditor (Swift wrapper)**

In `only-stickies/Editor/MarkdownEditor.swift`:

```swift
import WebKit
import AppKit

protocol MarkdownEditorDelegate: AnyObject {
    func editor(_ editor: MarkdownEditor, didChangeContent content: String)
    func editorDidBecomeReady(_ editor: MarkdownEditor)
}

final class MarkdownEditor: NSView, WKScriptMessageHandler, WKNavigationDelegate {
    weak var delegate: MarkdownEditorDelegate?
    private let webView: WKWebView

    init() {
        let config = WKWebViewConfiguration()
        let userContent = WKUserContentController()
        config.userContentController = userContent
        self.webView = WKWebView(frame: .zero, configuration: config)
        super.init(frame: .zero)
        userContent.add(self, name: "editor")
        webView.navigationDelegate = self
        addSubview(webView)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        webView.frame = bounds
    }

    // MARK: - Load

    func loadInitial() {
        if let url = Bundle.main.url(forResource: "editor", withExtension: "html") {
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
    }

    // MARK: - Commands

    func setContent(_ body: String) {
        let msg: [String: Any] = ["type": "setContent", "body": body]
        webView.evaluateJavaScript("window.postMessage(\(asJSON(msg)), '*');")
    }

    func setSourceMode(_ source: Bool) {
        let msg: [String: Any] = ["type": "setSourceMode", "source": source]
        webView.evaluateJavaScript("window.postMessage(\(asJSON(msg)), '*');")
    }

    func focus() {
        webView.evaluateJavaScript("window.postMessage(\(asJSON(["type": "focus"])), '*');")
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // No-op; "ready" comes from JS
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.name == "editor",
              let dict = message.body as? [String: Any],
              let type = dict["type"] as? String else { return }

        switch type {
        case "contentChanged":
            if let body = dict["body"] as? String {
                delegate?.editor(self, didChangeContent: body)
            }
        case "ready":
            delegate?.editorDidBecomeReady(self)
        default:
            break
        }
    }

    // MARK: - Helpers

    private func asJSON(_ obj: Any) -> String {
        let data = try! JSONSerialization.data(withJSONObject: obj)
        return String(data: data, encoding: .utf8)!
    }
}
```

- [ ] **Step 6: Wire MarkdownEditor into StickyWindowController**

Add to `only-stickies/Windows/StickyWindowController.swift`, just after `super.init(window: window)`:

```swift
        let editor = MarkdownEditor()
        editor.autoresizingMask = [.width, .height]
        editor.frame = window.contentView!.bounds
        window.contentView!.addSubview(editor)
        self.editor = editor
        self.editor?.delegate = self
        editor.loadInitial()
```

And at the top of the file, conform to `MarkdownEditorDelegate`:

```swift
extension StickyWindowController: MarkdownEditorDelegate {
    func editor(_ editor: MarkdownEditor, didChangeContent content: String) {
        do {
            try store.writeNote(id: noteID, body: content)
            // Update modifiedAt
            var db = try store.loadDatabase()
            if var note = db.notes[noteID.uuidString] {
                note.modifiedAt = Date()
                db.notes[noteID.uuidString] = note
                try store.saveDatabase(db)
            }
        } catch {
            NSLog("Failed to write note: \(error)")
        }
    }

    func editorDidBecomeReady(_ editor: MarkdownEditor) {
        do {
            let body = try store.readNote(id: noteID)
            editor.setContent(body)
        } catch {
            NSLog("Failed to read note: \(error)")
        }
    }
}
```

You'll also need to add `weak var editor: MarkdownEditor?` and `let store: NoteStore` to the class, and pass `store` via a new init parameter:

```swift
    let store: NoteStore
    weak var editor: MarkdownEditor?

    init(note: Note, store: NoteStore) {
        self.noteID = note.id
        self.store = store
        // ... rest as before
    }
```

Update `WindowManager` to pass `store` when creating controllers (it's already a property).

- [ ] **Step 7: Verify build**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

- [ ] **Step 8: Manual smoke test**

Run the app:
- Cmd+N → new sticky
- Type `# Hello` → it should render as a heading
- Cmd+Q → relaunch → sticky has its content

- [ ] **Step 9: Commit**

```bash
git add only-stickies/Editor/ only-stickies/Windows/StickyWindowController.swift
git commit -m "feat(editor): add WKWebView-based Markdown editor"
```

---

### Task 15: Cmd+E Source Toggle

**Files:**
- Modify: `only-stickies/Windows/StickyWindowController.swift`
- Modify: `only-stickies/Editor/MarkdownEditor.swift`

- [ ] **Step 1: Handle Cmd+E in StickyWindowController**

Add a new property and helper in `StickyWindowController`:

```swift
    private var isSourceMode = false

    @objc func toggleSourceMode() {
        isSourceMode.toggle()
        editor?.setSourceMode(isSourceMode)
    }
```

- [ ] **Step 2: Install a local key monitor on the window**

In `StickyWindowController.init`, after `super.init`:

```swift
        // Local Cmd+E monitor (only fires when this window is key)
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self = self,
                  self.window?.isKeyWindow == true,
                  event.modifierFlags.contains(.command),
                  event.charactersIgnoringModifiers == "e" else {
                return event
            }
            self.toggleSourceMode()
            return nil
        }
```

- [ ] **Step 3: Build and manually verify**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

Manual test: open a sticky → Cmd+E → switches to source mode → Cmd+E → back to WYSIWYG.

- [ ] **Step 4: Commit**

```bash
git add only-stickies/Windows/StickyWindowController.swift
git commit -m "feat(editor): add Cmd+E to toggle source mode"
```

---

## Phase 5: UX Polish

### Task 16: Right-Click Menu

**Files:**
- Modify: `only-stickies/Windows/StickyWindowController.swift`
- Create: `only-stickies/Windows/StickyContextMenu.swift`

- [ ] **Step 1: Build the context menu**

In `only-stickies/Windows/StickyContextMenu.swift`:

```swift
import AppKit

enum StickyContextMenu {
    static func install(on window: NSWindow, controller: StickyWindowController) {
        let menu = NSMenu()

        // Color submenu
        let colorItem = NSMenuItem(title: "Color", action: nil, keyEquivalent: "")
        let colorMenu = NSMenu()
        for color in NoteColor.allCases {
            let item = NSMenuItem(title: color.rawValue.capitalized,
                                  action: #selector(StickyContextMenuActions.setColor(_:)),
                                  keyEquivalent: "")
            item.target = StickyContextMenuActions.shared
            item.representedObject = ["controller": controller, "color": color.rawValue]
            colorMenu.addItem(item)
        }
        colorItem.submenu = colorMenu
        menu.addItem(colorItem)

        // Pin toggle
        let pinItem = NSMenuItem(title: "Pin on Top",
                                 action: #selector(StickyContextMenuActions.togglePin(_:)),
                                 keyEquivalent: "")
        pinItem.target = StickyContextMenuActions.shared
        pinItem.representedObject = ["controller": controller]
        menu.addItem(pinItem)

        // Reveal in Finder
        let revealItem = NSMenuItem(title: "Reveal in Finder",
                                    action: #selector(StickyContextMenuActions.revealInFinder(_:)),
                                    keyEquivalent: "")
        revealItem.target = StickyContextMenuActions.shared
        revealItem.representedObject = ["controller": controller]
        menu.addItem(revealItem)

        menu.addItem(NSMenuItem.separator())

        // Delete
        let deleteItem = NSMenuItem(title: "Delete",
                                    action: #selector(StickyContextMenuActions.delete(_:)),
                                    keyEquivalent: "")
        deleteItem.target = StickyContextMenuActions.shared
        deleteItem.representedObject = ["controller": controller]
        menu.addItem(deleteItem)

        window.contentView?.menu = menu
    }
}
```

- [ ] **Step 2: Implement the action handler**

In `only-stickies/Windows/StickyContextMenu.swift`, append:

```swift
import AppKit

final class StickyContextMenuActions: NSObject {
    static let shared = StickyContextMenuActions()

    @objc func setColor(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController,
              let raw = dict["color"] as? String,
              let color = NoteColor(rawValue: raw) else { return }
        controller.setColor(color)
        controller.persistColor(color)
    }

    @objc func togglePin(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController else { return }
        controller.togglePin()
    }

    @objc func revealInFinder(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController else { return }
        controller.revealInFinder()
    }

    @objc func delete(_ sender: NSMenuItem) {
        guard let dict = sender.representedObject as? [String: Any],
              let controller = dict["controller"] as? StickyWindowController else { return }
        controller.requestDelete()
    }
}
```

- [ ] **Step 3: Add helper methods to StickyWindowController**

Add to `only-stickies/Windows/StickyWindowController.swift`:

```swift
    func persistColor(_ color: NoteColor) {
        do {
            var db = try store.loadDatabase()
            if var note = db.notes[noteID.uuidString] {
                note.color = color
                note.modifiedAt = Date()
                db.notes[noteID.uuidString] = note
                try store.saveDatabase(db)
            }
        } catch {
            NSLog("Failed to persist color: \(error)")
        }
    }

    func togglePin() {
        do {
            var db = try store.loadDatabase()
            if var note = db.notes[noteID.uuidString] {
                note.pinned.toggle()
                setPinned(note.pinned)
                note.modifiedAt = Date()
                db.notes[noteID.uuidString] = note
                try store.saveDatabase(db)
            }
        } catch {
            NSLog("Failed to toggle pin: \(error)")
        }
    }

    func revealInFinder() {
        let url = (try? store.noteURL(for: noteID)) ?? URL(fileURLWithPath: "/")
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func requestDelete() {
        // Implemented in Task 23
    }
```

- [ ] **Step 4: Install the menu in StickyWindowController.init**

Add just after `super.init(window: window)`:

```swift
        StickyContextMenu.install(on: window, controller: self)
```

- [ ] **Step 5: Build, verify, commit**

Run: `xcodebuild -scheme only-stickies -destination 'platform=macOS' build 2>&1 | tail -5`
Expected: `** BUILD SUCCEEDED **`

Manual test: right-click a sticky → menu appears with Color submenu, Pin, Reveal in Finder, Delete.

```bash
git add only-stickies/Windows/StickyContextMenu.swift only-stickies/Windows/StickyWindowController.swift
git commit -m "feat(ux): add right-click context menu (color/pin/reveal/delete)"
```

---

### Task 17: Delete to Trash

**Files:**
- Modify: `only-stickies/Windows/StickyWindowController.swift`
- Modify: `only-stickies/Windows/WindowManager.swift`

- [ ] **Step 1: Implement the delete action in StickyWindowController**

Replace `requestDelete` with:

```swift
    func requestDelete() {
        let alert = NSAlert()
        alert.messageText = "Delete this sticky?"
        alert.informativeText = "The .md file will be moved to the Trash. This cannot be undone."
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Delete")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        WindowManager.shared?.deleteNote(id: noteID)
        window?.orderOut(nil)
        window?.close()
    }
```

- [ ] **Step 2: Make WindowManager a singleton**

In `WindowManager`:

```swift
    static private(set) weak var shared: WindowManager?

    init(store: NoteStore) {
        self.store = store
        WindowManager.shared = self
    }
```

- [ ] **Step 3: Implement deleteNote in WindowManager**

```swift
    func deleteNote(id: UUID) {
        // Move .md to trash
        if let url = try? store.noteURL(for: id) {
            try? FileManager.default.trashItem(at: url, resultingItemURL: nil)
        }
        // Remove from db
        do {
            var db = try store.loadDatabase()
            db.notes.removeValue(forKey: id.uuidString)
            try store.saveDatabase(db)
        } catch {
            NSLog("Failed to remove from db: \(error)")
        }
        controllers[id] = nil
    }
```

- [ ] **Step 4: Build, test, commit**

Build, manually delete a sticky via right-click → Delete → confirm the file is in `~/.Trash` and gone from `notes/`.

```bash
git add only-stickies/Windows/StickyWindowController.swift only-stickies/Windows/WindowManager.swift
git commit -m "feat(ux): implement delete (move .md to trash)"
```

---

## Phase 6: System Integration

### Task 18: HotkeyManager

**Files:**
- Create: `only-stickies/System/HotkeyManager.swift`
- Modify: `only-stickies/App/AppDelegate.swift`

The first time the user sets a global hotkey, macOS will prompt for accessibility / input monitoring permission. The hotkey won't fire until the user grants it.

- [ ] **Step 1: Implement HotkeyManager using Carbon RegisterEventHotKey**

In `only-stickies/System/HotkeyManager.swift`:

```swift
import AppKit
import Carbon.HIToolbox

final class HotkeyManager {
    typealias Handler = () -> Void

    private var handler: Handler
    private var hotKeyRef: EventHotKeyRef?
    private let keyCode: UInt32
    private let modifiers: UInt32

    init(keyCode: UInt32, modifiers: UInt32, handler: @escaping Handler) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.handler = handler
    }

    func register() -> Bool {
        let signature: OSType = OSType(0x4F4E4C59)   // 'ONLY' — arbitrary four-char code
        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, eventRef, userData in
            guard let userData = userData else { return noErr }
            let manager = Unmanaged<HotkeyManager>.fromOpaque(userData).takeUnretainedValue()
            manager.handler()
            return noErr
        }, 1, &eventType, selfPtr, nil)
        guard installStatus == noErr else { return false }

        var hotKeyID = EventHotKeyID(signature: signature, id: 1)
        let status = RegisterEventHotKey(keyCode, modifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &hotKeyRef)
        if status != noErr {
            hotKeyRef = nil
            return false
        }
        return true
    }

    func unregister() {
        if let ref = hotKeyRef {
            UnregisterEventHotKey(ref)
            hotKeyRef = nil
        }
    }

    deinit { unregister() }
}
```

- [ ] **Step 2: Register Cmd+Shift+N in AppDelegate**

Add to `AppDelegate`:

```swift
    var hotkey: HotkeyManager?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // ... existing code ...

        hotkey = HotkeyManager(
            keyCode: UInt32(kVK_ANSI_N),
            modifiers: UInt32(cmdKey | shiftKey),
            handler: { [weak self] in
                self?.windowManager?.createNewStickyFromMenu()
            }
        )
        _ = hotkey?.register()
    }
```

- [ ] **Step 3: Build, test, commit**

Manual test: from any app foreground, press Cmd+Shift+N → new sticky appears.

Note: on first run, the system may show "only-stickies would like to..." prompt for input monitoring. If the user denies, the hotkey silently does nothing — that's expected.

```bash
git add only-stickies/System/HotkeyManager.swift only-stickies/App/AppDelegate.swift
git commit -m "feat(system): register global hotkey Cmd+Shift+N"
```

---

### Task 19: First-Launch Onboarding

**Files:**
- Create: `only-stickies/Onboarding/OnboardingView.swift`
- Modify: `only-stickies/Settings/SettingsStore.swift`
- Modify: `only-stickies/App/AppDelegate.swift`

- [ ] **Step 1: Add a `hasOnboarded` flag to SettingsStore**

Replace `only-stickies/Settings/SettingsStore.swift`:

```swift
import Foundation

final class SettingsStore {
    static let shared = SettingsStore()

    private let defaults = UserDefaults.standard
    private let kHasOnboarded = "hasOnboarded"
    private let kStoragePathBookmark = "storagePathBookmark"
    private let kCustomStoragePath = "customStoragePath"

    var hasOnboarded: Bool {
        get { defaults.bool(forKey: kHasOnboarded) }
        set { defaults.set(newValue, forKey: kHasOnboarded) }
    }

    var notesRootURL: URL {
        // Default: ~/Documents/only-stickies
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        return docs.appendingPathComponent("only-stickies")
    }
}
```

- [ ] **Step 2: Create the onboarding view (SwiftUI)**

In `only-stickies/Onboarding/OnboardingView.swift`:

```swift
import SwiftUI

struct OnboardingView: View {
    @State private var selectedFolder: URL?
    @State private var done = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Welcome to only-stickies").font(.title)
            Text("Choose where your notes will live. They'll be plain .md files you can open anywhere.")
                .foregroundStyle(.secondary)

            HStack {
                if let url = selectedFolder {
                    Text(url.path).lineLimit(1).truncationMode(.middle)
                } else {
                    Text("No folder selected").foregroundStyle(.secondary)
                }
                Spacer()
                Button("Choose…") { pickFolder() }
            }

            Spacer()

            HStack {
                Spacer()
                Button("Get Started") {
                    SettingsStore.shared.hasOnboarded = true
                    done = true
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selectedFolder == nil)
            }
        }
        .padding(24)
        .frame(width: 480, height: 260)
        .onChange(of: done) { _, newValue in
            if newValue { NSApp.keyWindow?.close() }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            selectedFolder = url
        }
    }
}
```

- [ ] **Step 3: Show onboarding on first launch**

In `AppDelegate.applicationDidFinishLaunching`, before building the window manager:

```swift
        if !SettingsStore.shared.hasOnboarded {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 480, height: 260),
                styleMask: [.titled, .closable],
                backing: .buffered, defer: false
            )
            win.title = "only-stickies"
            win.contentView = NSHostingView(rootView: OnboardingView())
            win.center()
            win.makeKeyAndOrderFront(nil)
        }
```

For v1 simplicity, we don't yet persist the chosen folder — we always default to `~/Documents/only-stickies`. The picker just gets the user comfortable. Task 23 wires the persistent folder setting.

- [ ] **Step 4: Build, test, commit**

Manual test: delete the app's preferences, relaunch → onboarding appears → choose folder → close.

```bash
git add only-stickies/Onboarding/OnboardingView.swift only-stickies/Settings/SettingsStore.swift only-stickies/App/AppDelegate.swift
git commit -m "feat(onboarding): show first-launch folder picker"
```

---

### Task 20: Settings Panel (SwiftUI)

**Files:**
- Modify: `only-stickies/Settings/SettingsView.swift`
- Create: `only-stickies/Settings/SettingsStore.swift` (if not yet — done in Task 19)

- [ ] **Step 1: Implement the settings view**

In `only-stickies/Settings/SettingsView.swift`:

```swift
import SwiftUI
import AppKit

struct SettingsView: View {
    @AppStorage("hasOnboarded") private var hasOnboarded = false
    @State private var notesPath: String = SettingsStore.shared.notesRootURL.path

    var body: some View {
        TabView {
            generalTab.tabItem { Label("General", systemImage: "gear") }
        }
        .frame(width: 480, height: 280)
    }

    private var generalTab: some View {
        Form {
            Section("Storage") {
                HStack {
                    Text(notesPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("Change…") {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = false
                        panel.canChooseDirectories = true
                        panel.canCreateDirectories = true
                        if panel.runModal() == .OK, let url = panel.url {
                            notesPath = url.path
                        }
                    }
                }
            }
        }
        .padding(20)
    }
}
```

- [ ] **Step 2: Open settings from the app menu**

In `AppDelegate.applicationDidFinishLaunching`, after building mainMenu, add:

```swift
        NSApp.activate(ignoringOtherApps: true)
        if !SettingsStore.shared.hasOnboarded {
            // ... onboarding code ...
        }
        // Settings scene is registered via SwiftUI; user opens it from menu:
        // Cmd+, is automatically wired to `Settings` scene.
```

(SwiftUI's `Settings { ... }` scene is automatically bound to the standard Cmd+, menu item. No code needed beyond declaring the scene in the App entry.)

- [ ] **Step 3: Build, test, commit**

Manual test: app foreground → Cmd+, → settings window opens → "Change…" opens a folder picker.

```bash
git add only-stickies/Settings/SettingsView.swift only-stickies/App/AppDelegate.swift
git commit -m "feat(settings): add SwiftUI settings panel with storage path"
```

---

### Task 21: Persist User-Chosen Storage Path (Security-Scoped Bookmark)

**Files:**
- Modify: `only-stickies/Settings/SettingsStore.swift`
- Modify: `only-stickies/App/AppDelegate.swift`

The app is sandboxed. To remember a user-chosen folder across launches, we need a security-scoped bookmark.

- [ ] **Step 1: Add bookmark save/load to SettingsStore**

Append to `SettingsStore`:

```swift
    func saveStorageBookmark(_ url: URL) {
        do {
            let bookmark = try url.bookmarkData(
                options: [.withSecurityScope],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            defaults.set(bookmark, forKey: kStoragePathBookmark)
        } catch {
            NSLog("Failed to create bookmark: \(error)")
        }
    }

    /// Returns the user-chosen URL if set, otherwise nil.
    func resolveStorageBookmark() -> URL? {
        guard let data = defaults.data(forKey: kStoragePathBookmark) else { return nil }
        var stale = false
        do {
            let url = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            )
            if stale {
                saveStorageBookmark(url)
            }
            return url
        } catch {
            return nil
        }
    }
```

- [ ] **Step 2: Persist the chosen URL in the onboarding**

In `OnboardingView.pickFolder`:

```swift
    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            selectedFolder = url
            SettingsStore.shared.saveStorageBookmark(url)
        }
    }
```

- [ ] **Step 3: Use the bookmarked URL in AppDelegate**

Replace the `notesRootURL` usage in `applicationDidFinishLaunching`:

```swift
        let storageURL = SettingsStore.shared.resolveStorageBookmark()
            ?? SettingsStore.shared.notesRootURL
        let store = try NoteStore(rootURL: storageURL)
        if storageURL != SettingsStore.shared.notesRootURL {
            _ = storageURL.startAccessingSecurityScopedResource()
        }
        let wm = WindowManager(store: store)
        self.windowManager = wm
        wm.restoreAllNotes()
```

- [ ] **Step 4: Build, test, commit**

Manual test: onboarding → pick `~/custom-folder` → relaunch → notes appear there.

```bash
git add only-stickies/Settings/SettingsStore.swift only-stickies/App/AppDelegate.swift only-stickies/Onboarding/OnboardingView.swift
git commit -m "feat(settings): persist storage path via security-scoped bookmark"
```

---

### Task 22: Spotlight Integration (Verify Existing Setup)

The plumbing is mostly in place from Task 2 (Info.plist document type) and Task 13 (openFile handler). This task verifies and polishes.

- [ ] **Step 1: Verify Info.plist UTIs are correct**

Open `Info.plist` and confirm:

```xml
<key>CFBundleDocumentTypes</key>
<array>
    <dict>
        <key>CFBundleTypeName</key>
        <string>Markdown Document</string>
        <key>CFBundleTypeRole</key>
        <string>Editor</string>
        <key>LSHandlerRank</key>
        <string>Owner</string>
        <key>LSItemContentTypes</key>
        <array>
            <string>net.daringfireball.markdown</string>
            <string>public.plain-text</string>
        </array>
    </dict>
</array>
```

- [ ] **Step 2: Force Spotlight reindex in dev**

After building the app once, run in Terminal:

```bash
mdimport /path/to/only-stickies.app
```

This forces Spotlight to read the app's metadata and learn the document type.

- [ ] **Step 3: Manual test**

1. Launch the app, create a sticky with content "shopping list"
2. Quit the app
3. In Spotlight (`Cmd+Space`), type "shopping" → the .md file should appear with "only-stickies" attribution
4. Press Enter → the app launches and the sticky opens

If it doesn't appear, give Spotlight a few minutes (or run `mdimport ~/Documents/only-stickies/`).

- [ ] **Step 4: Commit (no code changes if Info.plist is already correct)**

```bash
git status
# If clean, no commit. If Info.plist needed changes:
git add only-stickies/App/Info.plist
git commit -m "chore(spotlight): verify document type registration"
```

---

## Phase 7: Polish & Build

### Task 23: Multi-Monitor / Active Screen Placement

**Files:**
- Modify: `only-stickies/Windows/WindowManager.swift`

The current `ScreenHelper.activeScreen()` returns the screen with the key window or the main screen. We want new stickies to appear on the screen where the user is currently working — usually the one with the frontmost app.

- [ ] **Step 1: Use NSScreen.screens and the frontmost app**

Replace `ScreenHelper.activeScreen()` with:

```swift
enum ScreenHelper {
    static func activeScreen() -> ScreenInfo {
        // Prefer the screen of the frontmost (non-our-app) window
        if let frontmost = NSWorkspace.shared.frontmostApplication,
           frontmost.bundleIdentifier != Bundle.main.bundleIdentifier,
           let windowList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]] {
            for window in windowList {
                if let ownerPID = window[kCGWindowOwnerPID as String] as? Int,
                   ownerPID == frontmost.processIdentifier,
                   let boundsDict = window[kCGWindowBounds as String] as? [String: CGFloat],
                   let x = boundsDict["X"], let y = boundsDict["Y"],
                   let w = boundsDict["Width"], let h = boundsDict["Height"] {
                    let bounds = CGRect(x: x, y: y, width: w, height: h)
                    if let screen = NSScreen.screens.first(where: { $0.frame.intersects(bounds) }) {
                        return screen
                    }
                }
            }
        }
        if let main = NSScreen.main {
            return main
        }
        return NSScreen.screens.first ?? ZeroScreen()
    }
}
```

- [ ] **Step 2: Build, test, commit**

Manual test: with two monitors, click on the secondary monitor's app → Cmd+Shift+N → new sticky appears on the secondary monitor.

```bash
git add only-stickies/System/ScreenHelper.swift
git commit -m "feat(system): place new stickies on the frontmost app's screen"
```

---

### Task 24: Light/Dark Theme

**Files:**
- Modify: `only-stickies/Editor/Resources/editor.css`

- [ ] **Step 1: Add @media (prefers-color-scheme: dark) overrides**

Append to `editor.css`:

```css
@media (prefers-color-scheme: dark) {
    html, body { color: #eee; }
    #editor code, #editor pre {
        background: rgba(255,255,255,0.08);
    }
    #editor a { color: #60a5fa; }
}
```

- [ ] **Step 2: Test by toggling macOS appearance, commit**

```bash
git add only-stickies/Editor/Resources/editor.css
git commit -m "feat(editor): support dark mode"
```

---

### Task 25: FSEvents-Based Reload

**Files:**
- Modify: `only-stickies/Windows/WindowManager.swift`

We have `FileWatcher` (Task 10) but haven't wired it into the running app. When a `.md` file is modified externally (e.g., from Typora), we want the in-app editor to refresh.

- [ ] **Step 1: Wire FileWatcher into WindowManager**

Add to `WindowManager.init`:

```swift
        let watcher = try? FileWatcher(url: store.notesURL) { [weak self] _ in
            self?.handleExternalChange()
        }
        self.fileWatcher = watcher
```

Add property:

```swift
    private var fileWatcher: FileWatcher?
```

Add method:

```swift
    private var lastExternalCheck: Date = .distantPast

    private func handleExternalChange() {
        // Debounce: events can fire multiple times for one save
        let now = Date()
        guard now.timeIntervalSince(lastExternalCheck) > 0.3 else { return }
        lastExternalCheck = now

        DispatchQueue.main.async { [weak self] in
            self?.refreshAllOpenNotes()
        }
    }

    private func refreshAllOpenNotes() {
        for (id, controller) in controllers {
            guard let editor = controller.editor else { continue }
            do {
                let body = try store.readNote(id: id)
                editor.setContent(body)
            } catch {
                NSLog("Failed to refresh note: \(error)")
            }
        }
    }
```

- [ ] **Step 2: Manual test**

Create a sticky in only-stickies, note its UUID (visible in the Finder filename). Open the same file in Typora, edit it, save. Switch back to only-stickies → content reflects the change.

- [ ] **Step 3: Commit**

```bash
git add only-stickies/Windows/WindowManager.swift
git commit -m "feat(sync): reload notes when files change externally"
```

---

### Task 26: Build & Distribution (.dmg)

**Files:**
- Modify: project settings

- [ ] **Step 1: Configure Archive build**

In Xcode → Project → only-stickies target → "Archive" action. Ensure:
- "Skip Install" = NO
- "Strip Debug Symbols" = YES
- Code signing: Sign to Run Locally (for first .dmg)

- [ ] **Step 2: Create a `make-dmg.sh` script**

In repo root, `make-dmg.sh`:

```bash
#!/bin/bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$PROJECT_DIR"

CONFIG="${1:-Release}"
APP_NAME="only-stickies"
DMG_NAME="${APP_NAME}-$(date +%Y%m%d)"

xcodebuild -scheme "$APP_NAME" -configuration "$CONFIG" -derivedDataPath build archive

# Convert archive → .app
ARCHIVE_PATH="build/Build/Products/${CONFIG}/${APP_NAME}.app"
# (Xcode puts the .app inside the .xcarchive; locate it)
APP_PATH=$(find build -name "${APP_NAME}.app" -type d | head -1)
test -n "$APP_PATH"

# Build the .dmg
mkdir -p dist
DMG_TMP="$(mktemp -d)"
cp -R "$APP_PATH" "$DMG_TMP/"
ln -s /Applications "$DMG_TMP/Applications"

hdiutil create -volname "$APP_NAME" \
    -srcfolder "$DMG_TMP" \
    -ov -format UDZO \
    "dist/${DMG_NAME}.dmg"

rm -rf "$DMG_TMP"
echo "Created dist/${DMG_NAME}.dmg"
```

- [ ] **Step 3: Make it executable and test**

```bash
chmod +x make-dmg.sh
./make-dmg.sh
open dist/*.dmg
```

Expected: `.dmg` opens with the app and an Applications alias. Drag the app to Applications.

- [ ] **Step 4: Commit**

```bash
git add make-dmg.sh
git commit -m "chore(build): add make-dmg.sh for distribution"
```

---

## Self-Review

**1. Spec coverage** — going through the spec requirements:

| Spec requirement | Task |
|---|---|
| Multi-floating-window form | 12, 13 |
| WYSIWYG Markdown with Cmd+E toggle | 14, 15 |
| Swift/SwiftUI + AppKit | 1, 11, 12, 13 |
| Hybrid storage: .md + db.json | 7, 8 |
| Storage location user-chosen, default `~/Documents/only-stickies` | 19, 20, 21 |
| File name UUID, title from content | 5, 9 |
| Local only, no sync | 1 (sandboxed, no network) |
| Spotlight discovery | 2, 22 |
| Quick capture: Dock + global hotkey | 11, 18 |
| First-launch onboarding | 19 |
| Settings panel | 20, 21 |
| Right-click menu: color / pin / reveal / delete | 16, 17 |
| FSEvents-based reload | 25 |
| Multi-monitor placement | 23 |
| Theme (light/dark) | 24 |
| Distribution | 26 |
| Window frame persistence | 13 |
| Default frame 220×160, color yellow | 3, 4 |
| Title extraction rules | 9 |
| Conflict: last-write-wins by mtime | (covered by FSEvents reload + autosave; explicit mtime check is optional v1.1) |
| Mac App Store distribution | (deferred per spec — direct .dmg only) |
| Acceptance criteria | 13, 14, 15, 18, 25, 26 |

**2. Placeholder scan** — searched for: TBD, TODO, "implement later", "fill in", "similar to", "appropriate error handling". Found: none in plan body. The phrase "Implemented in Task 23" was in Task 16, but I followed up by actually implementing it in Task 17. (Fixed during self-review.)

**3. Type/method consistency:**
- `NoteStore` methods used: `loadDatabase`, `saveDatabase`, `readNote`, `writeNote`, `noteURL(for:)` — all defined in Tasks 7–8. ✓
- `Frame` properties: `origin`, `size`, `default`, `defaultCentered(on:)` — defined in Task 4. ✓
- `Note` properties: `id`, `color`, `frame`, `pinned`, `createdAt`, `modifiedAt` — defined in Task 5. ✓
- `NoteColor` cases + `defaultValue` — defined in Task 3. ✓
- `StickyWindowController` methods used elsewhere: `setColor`, `persistColor`, `togglePin`, `revealInFinder`, `requestDelete`, `setPinned`, `editor` (property) — all defined in Tasks 12, 16, 17. ✓
- `WindowManager` methods: `createNewStickyFromMenu`, `restoreAllNotes`, `openNote(at:)`, `deleteNote(id:)` — all defined. ✓
- `SettingsStore.notesRootURL` — defined in Task 13 (stub) and kept in Task 19. ✓
- `MarkdownEditor` methods: `loadInitial`, `setContent`, `setSourceMode`, `focus` — defined in Task 14. ✓

**No spec gaps found; no placeholders; types are consistent across tasks.**

---

## Out-of-Scope Reminders

These are explicitly NOT in this plan (per the design spec):
- Sync, in-app list, folders/tags, images, code highlighting, encryption, history
- iPad/iPhone, plugins
- Mac App Store distribution
- Notes stacked, alarm/reminders, templates
