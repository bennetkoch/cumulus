import Foundation
import XCTest

@testable import KonturCore

final class ReportDetailsTests: XCTestCase {
    let owner = String(repeating: "b", count: 64)

    private func fixture(saved: Int = 26000, sequence: Int = 43, unknownAccount: Bool = false) throws -> SharedReport {
        let path = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("examples/workspace.json")
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: path)) as? [String:Any])
        var raw = try XCTUnwrap(root["report"] as? [String:Any])
        var plan = try XCTUnwrap(raw["plan"] as? [String:Any])
        var goals = try XCTUnwrap(plan["goals"] as? [[String:Any]])
        goals[0]["saved"] = saved
        plan["goals"] = goals
        if unknownAccount {
            var slots = try XCTUnwrap(plan["recurring"] as? [[String:Any]])
            slots[0]["account"] = "not-a-source"
            plan["recurring"] = slots
        }
        raw["plan"] = plan
        var revision = try XCTUnwrap(raw["version"] as? [String:Any])
        revision["seq"] = sequence
        raw["version"] = revision
        raw["assets"] = [["id":"never-forward-source-id", "name":"Test bike", "kind":"other",
                          "currency":"EUR","amount":59000,"as_of":"2026-11-18"]]
        let payload = try JSONDecoder().decode(SharedReport.Payload.self, from: JSONSerialization.data(withJSONObject: raw))
        return try SharedReport(payload, now: XCTUnwrap(SharedReport.timestamp(payload.generated)))
    }
    private func full(_ report: SharedReport) throws -> CumulusDocument {
        try CumulusDocument.importing(report, profile: owner, includeDetails: true)
    }

    func testOwnerOptInAndPortableDetails() throws {
        let report = try fixture()
        XCTAssertThrowsError(try CumulusDocument.importing(report, includeDetails: true))
        let base = try CumulusDocument.importing(report, profile: owner)
        XCTAssertNil(base.reportDetails)
        XCTAssertEqual(base.format, 1)
        let upgrade = try base.updating(from: report, profile: owner, includeDetails: true)
        XCTAssertTrue(upgrade.changes.detailsChanged)
        XCTAssertFalse(upgrade.changes.isEmpty)
        let doc = upgrade.document
        let extra = try XCTUnwrap(doc.reportDetails)
        XCTAssertEqual(doc.format, 3)
        XCTAssertEqual(extra.goals.first?.saved, 26000)
        XCTAssertEqual(extra.balances.count, report.body.accounts.count)
        XCTAssertEqual(extra.budgets.count, report.body.plan.budgets.count)
        XCTAssertEqual(extra.recurring.first?.amount, -67000)
        XCTAssertEqual(extra.assets.first?.amount, 59000)
        XCTAssertEqual(extra.receipts.documents, 1)
        XCTAssertEqual(extra.categories.count, report.body.entries.filter { !$0.category.isEmpty }.count)
        let exported = try doc.exportJSON()
        let text = String(decoding: exported, as: UTF8.self)
        for marker in ["never-forward-source-id", owner, "access_token", "reportFollow", "consents", "publishable", "store_token"] {
            XCTAssertFalse(text.contains(marker))
        }
        XCTAssertEqual(try CumulusDocument.restoreJSON(exported).reportDetails, extra)
        let key = RecoveryKey()
        let encrypted = try key.archive(doc)
        XCTAssertFalse(String(decoding: encrypted, as: UTF8.self).contains("Test bike"))
        XCTAssertEqual(try key.open(encrypted).reportDetails, extra)
        XCTAssertThrowsError(try RecoveryKey().open(encrypted))
    }

    func testMatchingProfileChangesOnlyAndNoImplicitUpgrade() throws {
        let original = try fixture()
        let newer = try fixture(saved: 37000, sequence: 44)
        let base = try CumulusDocument.importing(original, profile: owner)
        XCTAssertThrowsError(try base.mergingOwnerSnapshot(full(newer), unattended: true))
        var previous = try full(original)
        previous.note = "local"
        let oldGoal = previous.notebook.goal
        previous.notebook.goal = oldGoal
        XCTAssertEqual(previous.format, 3)
        let change = try previous.updating(from: newer, profile: owner)
        XCTAssertEqual(change.changes.added, 0)
        XCTAssertTrue(change.changes.detailsChanged)
        XCTAssertEqual(change.document.reportDetails?.goals[0].saved, 37000)
        XCTAssertEqual(change.document.note, "local")
        XCTAssertTrue(try change.document.updating(from: newer, profile: owner).changes.isEmpty)
        XCTAssertThrowsError(try change.document.updating(from: original, profile: owner))
        XCTAssertThrowsError(try change.document.updating(from: fixture(saved: 40000, sequence: 44), profile: owner))
        XCTAssertThrowsError(try change.document.updating(from: newer, profile: String(repeating:"c",count:64)))
        XCTAssertThrowsError(try change.document.mergingOwnerSnapshot(base))
        XCTAssertThrowsError(try full(fixture(unknownAccount: true)))
    }

    func testDeviceApprovalAndInvalidBackup() throws {
        let report = try fixture()
        let doc = try full(report)
        var state = DeviceWorkspace()
        try state.change(doc)
        _ = try state.follow(full(report),revision: report.revision,enable: true)
        let next = try fixture(saved: 47000, sequence: 45)
        let change = try state.follow(full(next), revision: next.revision, enable: false)
        XCTAssertTrue(change.detailsChanged)
        XCTAssertEqual(state.document?.reportDetails?.goals.first?.saved, 47000)
        XCTAssertThrowsError(try state.follow(doc, revision: report.revision, enable: false))
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: doc.exportJSON()) as? [String:Any])
        var downgrade = root
        downgrade["format"] = 1
        XCTAssertThrowsError(try CumulusDocument.fromJSON(JSONSerialization.data(withJSONObject: downgrade)))
        var invalid = root
        var fields = try XCTUnwrap(root["reportDetails"] as? [String:Any])
        fields["categories"] = ["s-missing": "Bad"]
        invalid["reportDetails"] = fields
        XCTAssertThrowsError(try CumulusDocument.fromJSON(JSONSerialization.data(withJSONObject: invalid)))
    }

    #if os(macOS)
    func testSuggestionBindsToPairedOrigin() throws {
        let ref = String(repeating: "q",count:20)
        let target = try WorkspaceTarget(project: ref, web: "https://test.example.invalid")
        let key = "sb_publishable_fake_test_key"
        let match = try SyncEndpoint(url: ref, publishable: key)
        XCTAssertEqual(try DeviceProfile.checkServer(match, for: target), match)
        for url in ["https://example.invalid",match.origin + ":443", match.origin + ".other.invalid"] {
            XCTAssertThrowsError(try DeviceProfile.checkServer(SyncEndpoint(url:url,publishable:key), for:target))
        }
        XCTAssertThrowsError(try DeviceProfile.checkServer(SyncEndpoint(url:ref,publishable:key,mode:.managed),for:target))
    }
    #endif
}
