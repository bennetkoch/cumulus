import CryptoKit
import XCTest

@testable import KonturCore

final class CheckpointTests: XCTestCase {
    let owner = UUID()
    let ref = String(repeating: "x", count: 20)
    let demo = Checkpoint(data: Rollup(.demo(ending: "2025-12")), goal: Goal())
    func testRoundTrip() throws {
        let key = SymmetricKey(size: .bits256)
        let slot = try Slot(project: ref, owner: owner, revision: 1)
        let a = try demo.seal(key: key, for: slot)
        let b = try demo.seal(key: key, for: slot)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a.utf8.count, 43728)
        let copy = try Checkpoint.open(a, key: key, for: slot)
        XCTAssertEqual(copy.goal, demo.goal)
        XCTAssertEqual(copy.data.plan(copy.goal), demo.data.plan(demo.goal))
        XCTAssertEqual(copy.data.categories, demo.data.categories)
        XCTAssertThrowsError(try Checkpoint.open(a, key: key, for: slot.next()))
        XCTAssertThrowsError(try Checkpoint.open(a, key: SymmetricKey(size: .bits256), for: slot))
        XCTAssertThrowsError(try Checkpoint.open(a, key: key, for: Slot(project: ref, owner: UUID(), revision: 1)))
        XCTAssertThrowsError(
            try Checkpoint.open(
                a, key: key, for: Slot(project: String(repeating: "b", count: 20), owner: owner, revision: 1)))
        XCTAssertThrowsError(try Checkpoint.open(String(a.dropLast()), key: key, for: slot))
        var tampered = Data(base64Encoded: a)!
        tampered[55] ^= 1
        XCTAssertThrowsError(try Checkpoint.open(tampered.base64EncodedString(), key: key, for: slot))
    }
    func testDomainAndRevisions() throws {
        for bad in ["", "myproject", "abc.example.com/path", String(repeating: "é", count: 20)] {
            XCTAssertThrowsError(try Slot(project: bad, owner: owner, revision: 1))
        }
        let last = try Slot(project: ref, owner: owner, revision: 9_007_199_254_740_991)
        XCTAssertThrowsError(try last.next())
        XCTAssertThrowsError(
            try demo.seal(key: SymmetricKey(size: .bits256), for: Slot(project: ref, owner: owner, revision: 0)))
    }
    func testSnapshotDoesNotEncodeMerchantOrReferences() throws {
        let csv =
            "id,date,amount,currency,merchant,kind,category\nid-private,2025-02-28,-32.17,EUR,Private Merchant,purchase,shopping"
        let d = try Importer.parse(Data(csv.utf8), through: "2025-02")
        let object = Checkpoint(data: Rollup(d), goal: Goal())
        let json = String(decoding: try JSONEncoder().encode(object), as: UTF8.self)
        for value in ["Private Merchant", "id-private", "2025-02-28", "row-0"] {
            XCTAssertFalse(json.contains(value))
        }
    }
}
