import EntrevoixFFI
import XCTest

final class RustCoreLinkTests: XCTestCase {
    func testRustCoreIsLinked() {
        XCTAssertEqual(captureSampleRate(), 16_000)
    }

    func testLinkedRustCoreMatchesPinnedRelease() {
        XCTAssertEqual(coreVersion(), "0.1.0")
    }
}
