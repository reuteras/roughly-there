import XCTest

/// Not tests of the app: they open and close a simulated iPhone Duo, which `simctl` can't.
/// `ci/screenshots.sh` runs one of them, and the simulator keeps the pose afterwards.
final class HingeTests: XCTestCase {
    func testOpen() throws {
        try XCTUnwrap(XCUIDevice.shared.hinge, "Not an iPhone Duo").angle = .pi
    }

    func testClose() throws {
        try XCTUnwrap(XCUIDevice.shared.hinge, "Not an iPhone Duo").angle = 0
    }
}
