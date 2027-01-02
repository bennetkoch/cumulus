import CryptoKit
import XCTest
@testable import KonturCore

final class ReportFollowTests: XCTestCase, @unchecked Sendable {
    private let fixture = DashboardContinuityTestsFixtures()
    private func version(_ seq: Int = 2, base: Int = 2, edition: Int = 1, day: String = "2026-11-15") -> SharedReport.Revision {
        .init(seq: seq, base: base, edition: edition, day: day)
    }

    func testOneApprovalThenUpdatePreservesDashboardAndIsIdempotent() throws {
        let first = fixture.item("one", -1000)
        let second = fixture.item("two", -28000)
        var initial = fixture.document([first])
        let draft = BoardDraft.example(english: true, ending: "2026-11")
        let board = try initial.notebook.publish(BoardRequest(draft))
        var state = DeviceWorkspace()
        try state.change(initial)
        let next = fixture.document([first, second])
        XCTAssertThrowsError(try state.follow(next, revision: version(), enable: false))
        XCTAssertThrowsError(try state.follow(next, revision: version(), enable: true))
        XCTAssertNil(state.reportFollow)
        _ = try state.follow(initial, revision: version(), enable: true)
        XCTAssertThrowsError(try state.follow(next, revision: version(), enable: false))
        XCTAssertEqual(try state.follow(next, revision: version(3), enable: false).added, 1)
        let saved = try XCTUnwrap(state.document)
        XCTAssertEqual(saved.notebook.boards, [board])
        let result = BoardFacts(try saved.notebook.book, closedThrough: "2026-11")
        XCTAssertEqual(result.evaluate(draft.blocks[1]).last?.status, .missed)
        XCTAssertTrue(try state.follow(next, revision: version(3), enable: false).isEmpty)
        XCTAssertEqual(try saved.exportJSON(), try state.document?.exportJSON())
        XCTAssertFalse(state.automatic)
        XCTAssertNil(state.pending)
    }

    func testNoSilentRebindingRollbackOrSettlementForDifferentAmount() throws {
        let old = fixture.document([fixture.item("one", -1000, .pending)])
        var state = DeviceWorkspace()
        try state.change(old)
        _ = try state.follow(old, revision: version(), enable: true)
        let changed = fixture.document([fixture.item("one", -2000)])
        XCTAssertThrowsError(try state.follow(changed, revision: version(3), enable: false))
        for v in [version(1), version(4, base: 1), version(4, edition: 0), version(4, day: "2026-11-12")] {
            XCTAssertThrowsError(try state.follow(old, revision: v, enable: false))
        }
        let new = fixture.document([fixture.item("one", -1000)])
        XCTAssertEqual(try state.follow(new, revision: version(3), enable: false).settled, 1)
        var wrong = state
        wrong.workspace = UUID()
        XCTAssertThrowsError(try wrong.follow(new, revision: version(4), enable: false))
        try state.change(new)
        XCTAssertNil(state.reportFollow, "A fresh local account identifier needs new approval")
        XCTAssertThrowsError(try state.follow(new, revision: version(5), enable: false))
    }

    @MainActor func testDeviceOnlyPreferenceReopensAndStopsWithoutChangingExport() async throws {
        let source = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("examples/workspace.json")
        let raw = try XCTUnwrap(JSONDecoder().decode(SharedAPI.Response.self, from: Data(contentsOf: source)).report)
        let report = try SharedReport(raw, now: XCTUnwrap(SharedReport.timestamp(raw.generated)))
        let profile = String(repeating: "a", count: 64)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = SymmetricKey(size: .bits256)
        let disk = CumulusDevice(directory: root, key: { _ in key }, eraseKey: {})
        let app = CumulusController(disk: disk, authorize: {})
        await app.prepare()
        let doc = try CumulusDocument.importing(report, profile: profile)
        let copied = await app.acceptLocalCopy(doc, expected: nil)
        XCTAssertTrue(copied)
        let current = try XCTUnwrap(app.version)
        let stopped = await app.followReport(report, profile: profile, expected: current, enable: true) { false }
        XCTAssertNil(stopped)
        XCTAssertFalse(app.followsReport)
        let start = await app.followReport(report, profile: profile, expected: current, enable: true) { true }
        XCTAssertEqual(start?.isEmpty, true)
        XCTAssertTrue(app.followsReport)
        XCTAssertFalse(app.connected)
        XCTAssertEqual(try doc.exportJSON(), try app.document?.exportJSON())
        let replay = await app.followReport(report, profile: profile, expected: current, enable: false) { true }
        XCTAssertNil(replay)
        app.lock()
        XCTAssertFalse(app.followsReport)
        await app.unlock()
        XCTAssertTrue(app.followsReport)
        let version = try XCTUnwrap(app.version)
        let other = await app.followReport(report, profile: String(repeating: "b", count: 64), expected: version,
                                           enable: false) { true }
        XCTAssertNil(other)
        XCTAssertEqual(version, app.version)
        await app.stopFollowingReport()
        app.lock()
        await app.unlock()
        XCTAssertFalse(app.followsReport)
        XCTAssertEqual(try doc.exportJSON(), try app.document?.exportJSON())
    }
}

private struct DashboardContinuityTestsFixtures: Sendable {
    func item(_ id: String, _ amount: Int, _ kind: Movement = .purchase) -> Entry {
        Entry(id: "s-" + id, date: "2026-11-08", amount: amount, merchant: "Example",
              category: .takeaway, kind: kind, resolvable: kind != .pending)
    }
    func document(_ items: [Entry]) -> CumulusDocument {
        CumulusDocument(Notebook(Book(origin: .workspace, currency: "EUR", rows: items,
            duplicates: 0, lastMonth: "2026-10"), binding: Importer.digest(["fixture"])))
    }
}
