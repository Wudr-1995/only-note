import XCTest
@testable import only_stickies

final class NoteConflictResolverTests: XCTestCase {
    func testAcceptsDiskWhenEditorHasNoLocalDivergence() {
        let decision = NoteConflictResolver.decide(
            lastLoaded: "original",
            current: "original",
            disk: "external"
        )

        XCTAssertEqual(decision, .acceptDisk)
    }

    func testIgnoresExternalEventWhenDiskMatchesLastLoadedBody() {
        let decision = NoteConflictResolver.decide(
            lastLoaded: "original",
            current: "local",
            disk: "original"
        )

        XCTAssertEqual(decision, .ignore)
    }

    func testIgnoresAndMarksSyncedWhenDiskAlreadyMatchesCurrentBody() {
        let decision = NoteConflictResolver.decide(
            lastLoaded: "original",
            current: "local",
            disk: "local"
        )

        XCTAssertEqual(decision, .ignore)
    }

    func testReportsConflictWhenEditorAndDiskBothDiverged() {
        let decision = NoteConflictResolver.decide(
            lastLoaded: "original",
            current: "local",
            disk: "external"
        )

        XCTAssertEqual(decision, .conflict)
    }
}
