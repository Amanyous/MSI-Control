import XCTest
@testable import PowerServiceProtocol

final class IntelHybridTests: XCTestCase {
    func testHybridPMRejectsUnsafeValues() throws {
        var c = HybridPMConfiguration()
        XCTAssertNoThrow(try c.validate())
        c.epp = 256
        XCTAssertThrowsError(try c.validate())
        c.epp = -1
        c.hwp = 2
        XCTAssertThrowsError(try c.validate())
        c.hwp = 1
        c.bluetoothIdle = 10001
        XCTAssertThrowsError(try c.validate())
        c.bluetoothIdle = 0
        c.cameraIdle = 60001
        XCTAssertThrowsError(try c.validate())
        c.cameraIdle = 0
        XCTAssertNoThrow(try c.validate())
        let request = HardwareServiceRequest.hybridPM(c)
        let decoded = try JSONDecoder().decode(HardwareServiceRequest.self, from: JSONEncoder().encode(request))
        guard case .hybridPM(let actual) = decoded else { return XCTFail("Wrong request") }
        XCTAssertEqual(actual, c)
    }
    func testPL1RejectsPartialAndMalformedValues() {
        for value in ["off", "10", "250", "0,msr", "55,157", "msr,0"] {
            XCTAssertTrue(HybridSysctl.validPL1(value), value)
        }
        for value in ["0", "msr", "9", "251", "-1", "55junk", "offx", "55,", "55,300", "1,55", "01", "55,55,55", " 55"] {
            XCTAssertFalse(HybridSysctl.validPL1(value), value)
        }
    }

    func testSchedulerStateRequiresExactActiveState() {
        XCTAssertTrue(HybridSysctl.schedulerActive("state 1 strict-ok smt mode 2"))
        for state in ["", "state 10", "state 6 mode 2", "state 0", "mode 1"] {
            XCTAssertFalse(HybridSysctl.schedulerActive(state))
        }
    }

    func testCapabilitiesAndModeValidation() throws {
        var c = HybridConfiguration()
        XCTAssertNoThrow(try c.validate(strict: false))
        c.mode = 4
        XCTAssertThrowsError(try c.validate(strict: false))
        XCTAssertNoThrow(try c.validate(strict: true))
        c.mode = 5
        XCTAssertThrowsError(try c.validate(strict: true))
        c.mode = 2
        c.automatic = true
        XCTAssertThrowsError(try c.validate(strict: false))
        c.battery = 3
        XCTAssertNoThrow(try c.validate(strict: false))
        c.throughput = true
        c.smt = false
        XCTAssertThrowsError(try c.validate(strict: true))
        c.smt = true
        XCTAssertNoThrow(try c.validate(strict: true))
        c.perf = 4
        XCTAssertThrowsError(try c.validate(strict: true))
    }
}
