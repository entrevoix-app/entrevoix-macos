import EntrevoixFFI
import XCTest

final class RustCoreLinkTests: XCTestCase {
    func testRustCoreIsLinked() {
        XCTAssertEqual(captureSampleRate(), 16_000)
    }
}
