import Foundation
import XCTest

@testable import KonturCore

final class CamtTests: XCTestCase {
    private let day = "2025-06-04"
    private var fakeIBAN: String {  // fictitious country and account; only for the checksum fixture
        let tail = String(repeating: "0", count: 16)
        return "ZZ" + String(format: "%02d", 98 - (353500 % 97)) + tail
    }
    private var detail: String {
        "<TxDtls><Amt Ccy=\"USD\">500.00</Amt><RltdPties><Cdtr><Pty><Nm>Cafe Beispiel</Nm></Pty></Cdtr></RltdPties></TxDtls>"
    }
    private var event: String {
        """
        <Ntry><Amt Ccy="EUR">12.34</Amt><CdtDbtInd>DBIT</CdtDbtInd><Sts><Cd>BOOK</Cd></Sts>
          <BookgDt><Dt>\(day)</Dt></BookgDt><AcctSvcrRef>fake-1</AcctSvcrRef>
          <BkTxCd><Domn><Cd>PMNT</Cd><Fmly><Cd>CCRD</Cd><SubFmlyCd>POSD</SubFmlyCd></Fmly></Domn></BkTxCd>
          <NtryDtls>\(detail)</NtryDtls></Ntry>
        """
    }
    private func balance(_ kind: String, _ amount: String, _ direction: String = "CRDT") -> String {
        """
        <Bal><Tp><CdOrPrtry><Cd>\(kind)</Cd></CdOrPrtry></Tp><Amt Ccy="EUR">\(amount)</Amt><CdtDbtInd>\(direction)</CdtDbtInd></Bal>
        """
    }
    private var statement: String {
        """
        <Document xmlns="urn:iso:std:iso:20022:tech:xsd:camt.053.001.08"><BkToCstmrStmt>
        <Stmt><Acct><Id><IBAN>\(fakeIBAN)</IBAN></Id><Ccy>EUR</Ccy></Acct>
        \(balance("OPBD","10.00"))\(balance("CLBD","2.34","DBIT"))\(balance("ITAV","4000.00"))
        \(event)</Stmt></BkToCstmrStmt></Document>
        """
    }
    private func parse(_ s: String) throws -> Camt { try Camt(Data(s.utf8), through: "2025-06") }
    func testBookedMovementAndOpeningPlusChangeAgreesWithNegativeClosing() throws {
        let d = try parse(statement)
        XCTAssertTrue(d.reconciled)
        XCTAssertEqual(d.book.rows.count, 1)
        XCTAssertEqual(d.book.rows.first?.amount, -1234)
        XCTAssertEqual(d.book.expenses.first?.category, .coffee)
        XCTAssertEqual(d.book.monthTotals.last, 1234)
        XCTAssertEqual(d.book.origin, .camt)
        var portfolio = Portfolio(d.book, binding: d.binding)
        let account = portfolio.accounts[0]
        XCTAssertTrue(account.recognizes(d.binding))
        try portfolio.merge(d.book, into: account.id, binding: d.binding)
        XCTAssertEqual(portfolio.count, 1)
        XCTAssertThrowsError(try portfolio.merge(d.book, into: account.id, binding: "different"))
        XCTAssertThrowsError(try portfolio.add(d.book, name: "Copy", binding: d.binding))
        let stored = String(decoding: try JSONEncoder().encode(portfolio), as: UTF8.self)
        for secret in [fakeIBAN, "fake-1", "4000.00"] { XCTAssertFalse(stored.contains(secret)) }
    }
    func testNeverTurnUncertainAmountsIntoSpend() throws {
        for item in [
            event.replacingOccurrences(of: detail, with: detail + detail),
            event.replacingOccurrences(of: "<Ntry>", with: "<Ntry><RvslInd>true</RvslInd>"),
            event.replacingOccurrences(of: "POSD", with: "XXYY"),
            event.replacingOccurrences(of: "fake-1", with: "NOTPROVIDED"),
        ] {
            let parsed = try parse(statement.replacingOccurrences(of: event, with: item))
            XCTAssertEqual(parsed.book.review, 1)
            XCTAssertEqual(parsed.book.expenses.count, 0)
            XCTAssertTrue(parsed.reconciled)
        }
        let plain = statement.replacingOccurrences(
            of: balance("OPBD", "10.00") + balance("CLBD", "2.34", "DBIT"), with: "")
        let credit = try parse(plain.replacingOccurrences(of: "DBIT", with: "CRDT"))
        XCTAssertFalse(credit.reconciled)
        XCTAssertEqual(credit.book.rows.first?.amount, 1234)
        XCTAssertEqual(credit.book.review, 1)
    }
    func testOneRowAcrossDifferentFormatsAndDifferentIDsDoesNotDoubleSpend() throws {
        let camt = try parse(statement)
        let csv = "id,date,amount,currency,merchant,kind\ndifferent,2025-06-04,-12.34,EUR,Café Beispiel,purchase"
        let other = try Importer.parse(Data(csv.utf8), through: "2025-06")
        var first = Portfolio(camt.book, binding: camt.binding)
        var second = Portfolio(other)
        XCTAssertThrowsError(try first.add(other, name: "Again"))
        XCTAssertThrowsError(try second.add(camt.book, name: "Other", binding: camt.binding))
        XCTAssertEqual(first.count, 1)
        XCTAssertEqual(second.count, 1)
    }
    func testXMLHeadersPaginationAndScalars() throws {
        XCTAssertNoThrow(try parse("<?xml version=\"1.0\" encoding=\"utf-8\"?>" + statement))
        XCTAssertThrowsError(try parse("<?xml version=\"1.0\" encoding=\"ISO-8859-1\"?>" + statement))
        XCTAssertThrowsError(
            try parse(
                statement.replacingOccurrences(of: "<Stmt>", with: "<Stmt><StmtPgntn><PgNb>2</PgNb></StmtPgntn>")))
        XCTAssertThrowsError(
            try parse(statement.replacingOccurrences(of: "<Stmt>", with: "<GrpHdr><MsgPgntn/></GrpHdr><Stmt>")))
        XCTAssertThrowsError(try parse(statement.replacingOccurrences(of: "12.34", with: "<Extra/>12.34")))
        for tail in ["\n", "\r\n", "\u{2028}"] {
            XCTAssertThrowsError(try Importer.number("2.98" + tail))
            XCTAssertThrowsError(try Importer.day(day + tail))
        }
    }
    func testRejectsUnsafeDocumentsAndIncompleteStatements() throws {
        let dtd = "<!DOCTYPE Document [<!ENTITY local SYSTEM 'file:///not-read'>]>"
        for (i, invalid) in [
            dtd + statement, statement.replacingOccurrences(of: "Cafe", with: "&local;"),
            statement.replacingOccurrences(of: "001.08", with: "001.02"),
            statement.replacingOccurrences(of: "BOOK", with: "PDNG"),
            statement.replacingOccurrences(of: "12.34", with: "-12.34"),
            statement.replacingOccurrences(of: "12.34", with: "12.341"),
            statement.replacingOccurrences(of: ">2.34<", with: ">2.36<"),
            statement.replacingOccurrences(of: balance("OPBD", "10.00"), with: ""),
            statement.replacingOccurrences(of: event, with: event + event),
            statement.replacingOccurrences(of: "DBIT", with: "UNKN"),
            statement.replacingOccurrences(of: day, with: "2025-02-29"),
            statement.replacingOccurrences(of: "<Ccy>EUR", with: "<Ccy>USD"),
            statement.replacingOccurrences(of: fakeIBAN, with: "other"),
            statement.replacingOccurrences(of: "</Stmt>", with: "</Stmt><Stmt/>"),
            statement.replacingOccurrences(of: detail, with: "<TxDtls xmlns=\"https://example.invalid\"></TxDtls>"),
            statement.replacingOccurrences(of: "<Sts>", with: "<Sts><Cd>BOOK</Cd>"),
        ].enumerated() {
            XCTAssertThrowsError(try parse(invalid), "Fixture \(i)")
        }
    }
}
