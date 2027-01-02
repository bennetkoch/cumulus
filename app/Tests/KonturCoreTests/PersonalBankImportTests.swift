#if os(macOS)
import XCTest
import CryptoKit
@testable import KonturCore

final class PersonalBankImportTests: XCTestCase {
    let binding = Importer.digest(["personal-test"])
    func item(_ key: String, _ amount: Int, _ date: String = "2026-11-08") -> Entry {
        Entry(id: key, date: date, amount: amount, merchant: "Test", category: .takeaway,
              kind: .purchase, resolvable: true)
    }
    func book(_ items: [Entry]) -> Book {
        Book(origin: .enable, currency: "EUR", rows: items, duplicates: 0, lastMonth: "2026-10")
    }

    func testStopsOnUnclearOrChangingRows() throws {
        let first = item("r-a", -200)
        let second = item("r-b", -900)
        let source = try PersonalBankImport(book: book([first]), binding: binding, current: nil, version: nil)
        let v = UUID()
        let doc = source.document
        for items in [[first, first], [item("r-a", -201)], [first, item("n-c", -700)],
                      [second], [item("r-b", -900, "2026-11-09")], [first, item("r-other", -200)]] {
            XCTAssertThrowsError(try PersonalBankImport(book: book(items), binding: binding,
                current: doc, version: v, refreshOnly: source.accountID))
        }
        let fresh = book([first,second])
        XCTAssertThrowsError(try PersonalBankImport(book: fresh, binding: binding,
            current: doc, version: v, refreshOnly: UUID()))
        XCTAssertThrowsError(try PersonalBankImport(book: fresh, binding: Importer.digest(["other"]),
            current: doc, version: v, refreshOnly: source.accountID))
        let paired = CumulusDocument(Notebook(Book(origin: .workspace, currency: "EUR", rows: [],
            duplicates: 0, lastMonth: "2026-10"), binding: Importer.digest(["paired"])))
        XCTAssertThrowsError(try PersonalBankImport(book: fresh, binding: binding, current: paired, version: v))
        XCTAssertEqual(doc.notebook.portfolio.count, 1)
    }

    func testKeepsHistoryAcrossTheRollingBoundary() throws {
        let old = item("r-outside", -500, "2026-04-30")
        let current = item("r-current", -200)
        let source = try PersonalBankImport(book: book([old, current]), binding: binding, current: nil, version: nil)
        let merged = try PersonalBankImport(book: book([current, item("r-added", -900)]), binding: binding,
            current: source.document, version: UUID(), refreshOnly: source.accountID)
        XCTAssertEqual(merged.added, 1)
        XCTAssertEqual(merged.document.notebook.portfolio.count, 3)
    }

    func testRateAndConsentLimits() {
        let start = Date()
        var window = BankRefreshWindow(start: start, consentEnds: start.addingTimeInterval(100_000))
        XCTAssertFalse(window.take(start.addingTimeInterval(28_799)))
        XCTAssertTrue(window.take(start.addingTimeInterval(28_800)))
        XCTAssertFalse(window.take(start.addingTimeInterval(28_801)))
        XCTAssertTrue(window.take(start.addingTimeInterval(57_600)))
        XCTAssertFalse(window.take(start.addingTimeInterval(86_400)))
        var short = BankRefreshWindow(start: start, consentEnds: start.addingTimeInterval(60))
        XCTAssertFalse(short.take(start.addingTimeInterval(28_800)))
    }

    @MainActor func testFromEmptyDeviceThroughBankAndAgentBoardToUpdatedGoal() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let key = SymmetricKey(size: .bits256)
        let disk = CumulusDevice(directory: dir, key: { _ in key }, eraseKey: {})
        let app = CumulusController(disk: disk, authorize: {})
        await app.prepare()
        let first = item("r-1", -1200)
        let initial = try PersonalBankImport(book: book([first]), binding: binding, current: nil, version: nil)
        let ok = await app.acceptBankImport(initial)
        XCTAssertTrue(ok)
        let old = try XCTUnwrap(app.version)
        var doc = try XCTUnwrap(app.document)
        let draft = BoardDraft.example(english: true, ending: "2026-11")
        let board = try doc.notebook.publish(BoardRequest(draft))
        let result = await app.replace(with: doc)
        XCTAssertTrue(result)
        let next = book([first, item("r-2", -28000)])
        let stale = try PersonalBankImport(book: next, binding: binding,
            current: initial.document, version: old, refreshOnly: initial.accountID)
        let rejected = await app.acceptBankImport(stale)
        XCTAssertFalse(rejected)
        let update = try PersonalBankImport(book: next, binding: binding, current: app.document,
            version: app.version, refreshOnly: initial.accountID)
        let saved = await app.acceptBankImport(update)
        XCTAssertTrue(saved)
        XCTAssertEqual(update.added, 1)
        XCTAssertFalse(app.connected)
        app.lock()
        await app.unlock()
        let seen = try XCTUnwrap(app.document)
        XCTAssertEqual(seen.notebook.boards, [board])
        let facts = BoardFacts(try seen.notebook.book, closedThrough: "2026-11")
        XCTAssertEqual(facts.evaluate(draft.blocks[1]).last?.status, .missed)
        XCTAssertEqual(seen.notebook.portfolio.count, 2)
    }
}
#endif
