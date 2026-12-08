import XCTest
@testable import PowerServiceProtocol

final class ForbiddenWiFiTests: XCTestCase {
    func testPreservesUnrelatedFlagsAndRemovesConflicts() {
        let original = "keepsyms=1 -btleadv itlawdlsched=3 -itlawdlnosched foo=bar"
        let edited = ForbiddenWiFiOption.scheduler.applying(false, to: original)
        XCTAssertEqual(edited, "keepsyms=1 -btleadv foo=bar itlawdlsched=0")
        XCTAssertFalse(ForbiddenWiFiOption.scheduler.enabled(in: edited))
        XCTAssertTrue(ForbiddenWiFiOption.scheduler.enabled(in: original))
    }

    func testRoundTripAllOptions() {
        for option in ForbiddenWiFiOption.allCases {
            let off = option.applying(false, to: "-btleadv unrelated=1")
            XCTAssertFalse(option.enabled(in: off))
            let on = option.applying(true, to: off)
            XCTAssertTrue(option.enabled(in: on))
            XCTAssertTrue(on.contains("-btleadv unrelated=1"))
            XCTAssertEqual(option.applying(true, to: on), on)
        }
    }
}
