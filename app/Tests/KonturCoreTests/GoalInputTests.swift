import XCTest

@testable import KonturCore

final class GoalInputTests: XCTestCase {
    func testSameTextOnBothDevices() {
        for n in [100, 101, 110, 15000, 4_999_999, 5_000_000] {
            XCTAssertEqual(Goal.cents(Goal(target: n).inputValue), n)
        }
        XCTAssertEqual(Goal.cents(" 20.5 "), 2050)
        for invalid in ["0,99", "1.200", "50000,01", "20,123", "20.\n", "1.000,00", "12\n", "5e3", "5 €"] {
            XCTAssertNil(Goal.cents(invalid))
        }
    }
}
