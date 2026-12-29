import XCTest
@testable import KonturCore
final class ExchangeTests:XCTestCase {
    private var view:SharedReport{
        get throws{
            let dir=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("examples")
            let bytes=try Data(contentsOf:dir.appendingPathComponent("workspace.json"))
            let r=try XCTUnwrap(JSONDecoder().decode(SharedAPI.Response.self,from:bytes).report)
            return try SharedReport(r,now:XCTUnwrap(SharedReport.timestamp(r.generated)))
        }
    }
    private let header=#"{"schema":"kontur.statement.v1","account":"bar","currency":"EUR","rows":["#
    private let item=#"{"date":"2026-10-05","amount_minor":"-151791","status":"booked","merchant":"Werkstatt"}"#
    private var example:String{header+item+"]}"}
    func testReviewOnlyForManualEntries()throws{
        let r=try view
        let receipt=try Statement(Data(example.utf8),report:r)
        XCTAssertEqual(receipt.candidates.count,1)
        XCTAssertEqual(receipt.candidates[0].item.amount,-151791)
        let command=try receipt.edit(selection:[0])
        let write=try JSONEncoder().encode(WorkspaceChange.inventory(command))
        let data=try XCTUnwrap(JSONSerialization.jsonObject(with:write) as? Payload)
        XCTAssertEqual(data["op"] as? String,"export_rows")
        XCTAssertEqual(data["evidence"] as? Bool,true)
        XCTAssertThrowsError(try receipt.edit(selection:[0,1]))
        let bank=try Statement(Data(example.replacingOccurrences(of:"bar",with:"alltag").utf8),report:r)
        XCTAssertTrue(bank.linked);XCTAssertEqual(bank.rows.first?.outcome,.bank)
        XCTAssertThrowsError(try bank.edit(selection:[0]))
    }
    func testNoUnconfirmedRowsCanBeSubmitted()throws{
        let r=try view
        for doc in [example.replacingOccurrences(of:"booked",with:"pending"),example.replacingOccurrences(of:"booked",with:"review"),
                    example.replacingOccurrences(of:"2026-10-05",with:"2027-01-01"),
                    header+item+","+item+"]}",header+item+","+item.replacingOccurrences(of:"-151791",with:"151791")+"]}",
                    header+item+","+item.replacingOccurrences(of:"10-05",with:"10-08")+"]}"]{
            let candidate=try Statement(Data(doc.utf8),report:r)
            XCTAssertTrue(candidate.candidates.isEmpty)
            XCTAssertThrowsError(try candidate.edit(selection:[0]))
        }
    }
    func testMalformedConnectorIsRejected()throws{
        let r=try view
        for (old,replacement) in [("bar","other"),("EUR","GBP"),("151791","0001"),("151791","14.30"),("151791","1e3"),
            ("booked","finished"),("2026-10-05","2026-02-29"),("Werkstatt","=1+1"),("Werkstatt","＠cmd"),
            ("Werkstatt","1234567"),("statement","journal"),(#""account""#,#""account":"ignored","account""#),
            (#""date""#,#""date":"ignored","d\u0061te""#),(#""date""#,#""extra":"unknown","date""#)]{
            XCTAssertThrowsError(try Statement(Data(example.replacingOccurrences(of:old,with:replacement).utf8),report:r))
        }
        XCTAssertThrowsError(try Statement(Data(repeating:0,count:Statement.maxBytes+1),report:r))
    }
    func testJournalIsMinimalWithOptionalEscapedNames()throws{
        let report=try view,t=try XCTUnwrap(report.body.entries.first)
        let sample=SharedReport.Transaction(id:"not-for-export",account:t.account,currency:t.currency,date:t.date,
            kind:"purchase",status:"booked",merchant:" @formula\n\"text\"",category:"＝1+1",amount:-2,changed:false,
            editable:false,evidence:false,reasons:["private"])
        let csv=String(decoding:try Journal.encode([sample],asOf:report.revision.day,json:false,names:true),as:UTF8.self)
        XCTAssertTrue(csv.contains("\"' @formula \"\"text\"\"\""))
        XCTAssertTrue(csv.contains("\"'＝1+1\""))
        XCTAssertTrue(csv.contains(";-2;"))
        let json=try Journal.encode([sample],asOf:report.revision.day,json:true,names:false)
        let obj=try XCTUnwrap(JSONSerialization.jsonObject(with:json) as? Payload)
        let rows=try XCTUnwrap(obj["rows"] as? [Payload])
        XCTAssertEqual(Set(rows[0].keys),["date","account","currency","amount_minor","status","kind","category"])
        let neutral = try Journal.encode([sample, sample], asOf: report.revision.day, json: true, names: false, neutralAccounts: true)
        let anon = try XCTUnwrap(JSONSerialization.jsonObject(with: neutral) as? Payload)
        let neuter = try XCTUnwrap(anon["rows"] as? [Payload])
        XCTAssertEqual(neuter.compactMap { $0["account"] as? String }, ["account_1", "account_1"])
        XCTAssertThrowsError(try Journal.encode([],asOf:report.revision.day,json:false,names:false))
    }

    func testPortableLocalSelectionHonorsClassificationAndOmitsIdentifiers() throws {
        let csv = """
        id,date,amount,currency,merchant,kind,category
        privateRowA,2026-01-02,-19.95,EUR,Example North,purchase,coffee
        privateRowB,2026-01-03,1.20,EUR,Example North,refund,coffee
        privateRowC,2026-01-04,-10,EUR,Example South,pending,other
        privateRowD,2026-01-05,10,EUR,Example East,review,other
        """
        var notebook = Notebook(try Importer.parse(Data(csv.utf8)), binding: "fictional-binding")
        notebook.portfolio.assign(Cluster.normalized("Example North"), to: .dining, currency: "EUR")
        let usd = "id,date,amount,currency,merchant,kind\nprivateRowE,2026-02-02,91.5,USD,Example West,income"
        let added = try notebook.portfolio.add(Importer.parse(Data(usd.utf8)), name: "Private alias")
        let day = "2026-03-10"
        let data = try Journal.encodeLocal(notebook, asOf: day)
        let doc = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? Payload)
        XCTAssertEqual(doc["schema"] as? String, "kontur.journal.v1")
        XCTAssertEqual(doc["as_of"] as? String, day)
        let rows = try XCTUnwrap(doc["rows"] as? [Payload])
        XCTAssertEqual(rows.count, 4)
        XCTAssertEqual(Set(rows.compactMap { $0["account"] as? String }), ["account_1"])
        XCTAssertEqual(Set(rows.compactMap { $0["status"] as? String }), ["booked", "pending", "review"])
        let purchase = try XCTUnwrap(rows.first { $0["kind"] as? String == "purchase" })
        XCTAssertEqual(purchase["amount_minor"] as? Int, -1995)
        XCTAssertEqual(purchase["category"] as? String, "dining")
        XCTAssertEqual(rows.first { $0["kind"] as? String == "refund" }?["amount_minor"] as? Int, 120)
        let both = try Journal.encodeLocal(notebook, all: true, asOf: day)
        let text = String(decoding: both, as: UTF8.self)
        XCTAssertTrue(text.contains("account_2") && text.contains("USD"))
        for secret in ["privateRow", "fictional-binding", "Private alias", added.uuidString, "Example", "merchant"] {
            XCTAssertFalse(text.contains(secret))
        }
        try notebook.select("USD", account: added)
        let named = try Journal.encodeLocal(notebook, asOf: day, json: false, names: true)
        let output = String(decoding: named, as: UTF8.self)
        XCTAssertTrue(output.contains("Example West") && output.contains("9150"))
        XCTAssertFalse(output.contains("EUR") || output.contains("Private alias"))
    }
    func testNoLocalExportOfPairedWorkspace() throws {
        XCTAssertThrowsError(try Journal.localAccounts(Notebook(SharedReport.emptyBook()), all: true))
        XCTAssertThrowsError(try Journal.encodeLocal(Notebook(SharedReport.emptyBook()), asOf: "2026-03-10"))
        let row = Entry(id:"hidden", date:"2026-03-06", amount:-200, merchant:"＠cmd", category:.other, kind:.purchase)
        var book = Book.demo()
        book.rows = [row]
        let csv = try Journal.encodeLocal(Notebook(book), asOf: "2026-04-01", json: false, names: true)
        XCTAssertTrue(String(decoding: csv, as: UTF8.self).contains("\"'＠cmd\""))
    }
}
