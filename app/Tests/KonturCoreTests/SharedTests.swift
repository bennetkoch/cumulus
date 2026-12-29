import CryptoKit
import XCTest
@testable import KonturCore

private actor Traffic {
    var packets = [URLRequest]()
    var replies: [Wire.Result]
    init(_ values: [Wire.Result]) { replies=values }
    func respond(_ req: URLRequest) throws -> Wire.Result {
        packets.append(req)
        guard !replies.isEmpty else { throw SharedIssue.unavailable }
        return replies.removeFirst()
    }
}
private final class TestClock: @unchecked Sendable {
    private let lock=NSLock()
    private var value:Date
    init(_ x:Date){ value=x }
    func read()->Date {lock.withLock{value}}
    func advance(_ n:Double){lock.withLock{value=value.addingTimeInterval(n)}}
}
final class SharedTests: XCTestCase {
    typealias Object=[String:Any]
    let project=String(repeating:"a",count:20)
    private var fixture:Data {
        get throws {
            try Data(contentsOf:URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("examples/workspace.json"))
        }
    }
    private func report(_ changes:(inout Object)->Void = {_ in})throws->Data{
        let obj=try XCTUnwrap(JSONSerialization.jsonObject(with:fixture) as? Object)
        var body=try XCTUnwrap(obj["report"] as? Object)
        changes(&body)
        return try JSONSerialization.data(withJSONObject:["report":body])
    }
    private func parse(_ data:Data,skew:Double=0)throws -> SharedReport {
        let payload=try XCTUnwrap(JSONDecoder().decode(SharedAPI.Response.self,from:data).report)
        let now=try XCTUnwrap(SharedReport.timestamp(payload.generated))
        return try SharedReport(payload,now:now.addingTimeInterval(skew))
    }
    func testScopeAndMoney()throws{
        let r=try parse(fixture)
        XCTAssertEqual(r.verified.summary.rows,41)
        XCTAssertEqual(r.verified.summary.linked,3)
        XCTAssertEqual(r.verified.summary.consents,2)
        XCTAssertEqual(Set(r.units),["EUR","USD"])
        XCTAssertEqual(r.body.accounts.filter(\.booked).count,1)
        XCTAssertEqual(r.budgetIndex(unit:"EUR",category:"groceries ",month:nil),0)
        XCTAssertNil(r.budgetIndex(unit:"USD",category:"Groceries",month:nil))
        XCTAssertFalse(Rollup(r.analysis("EUR")).demo)
        XCTAssertEqual(r.analysis("USD").rows.count,r.transactions(unit:"USD").count)
        XCTAssertEqual(SharedReport.bucket("Lebensmittel"),.groceries)
        XCTAssertEqual(SharedReport.bucket("Invented text"),.other)
        XCTAssertEqual(SharedReport.cents("12,03"),1203)
        XCTAssertEqual(SharedReport.cents("1.3"),130)
        XCTAssertEqual(SharedReport.euro(-320005,unit:"USD"),"−3.200,05\u{a0}USD")
        for invalid in ["0.009","1,5,1","-1","12 EUR","0x432","123.45\n","1e4","10000000000"] {
            XCTAssertNil(SharedReport.cents(invalid))
        }
    }
    func testRejectsDriftCutoverAndCredit()throws{
        for t in [-181.0,181.0]{XCTAssertThrowsError(try parse(fixture,skew:t))}
        for attack in 0...8 {
            let data=try report { r in
                var a=r["accounts"] as! [Object],e=r["entries"] as! [Object],v=r["version"] as! Object
                switch attack {
                case 0:e[0]["amount"]=220001
                case 1:e[1]["id"]=e[0]["id"]
                case 2:a[0]["basis"]="ITAV"
                case 3:a[0]["duplicate"]=true
                case 4:e[0]["currency"]="USD"
                case 5:e[1]["merchant"]="Untrusted\u{202e}input"
                case 6:v["seq"]=Int.max
                case 7:v["day"]="2030-02-30"
                default:e.removeLast()
                }
                r["accounts"]=a;r["entries"]=e;r["version"]=v
            }
            XCTAssertThrowsError(try parse(data),"case \(attack)")
        }
    }
    func testBoundOrigin()throws{
        let x=try WorkspaceTarget(project:project,web:"https://money.example.org")
        XCTAssertEqual(try x.validatedURL().path,"/functions/v1/finance/workspace")
        for web in ["http://demo.invalid","https://bank.example:1234","https://u:p@demo.invalid",
                    "https://demo.invalid/connect","https://demo.invalid?sid=7","file:///tmp","https://demo.invalid#x"]{
            XCTAssertThrowsError(try WorkspaceTarget(project:project,web:web))
        }
        for ref in [project+"/","",project+"\n","a.b",String(repeating:"a",count:21)]{
            XCTAssertThrowsError(try WorkspaceTarget(project:ref,web:x.web))
        }
        let owner=P256.Signing.PrivateKey()
        XCTAssertThrowsError(try SharedAPI(target:x,owner:owner.publicKey){try P256.Signing.PrivateKey().signature(for:$0)})
    }
    private func create(_ t:Traffic,_ time:TestClock,preview:Bool=false)throws->SharedAPI {
        let target=try WorkspaceTarget(project:project,web:"https://money.example.org")
        let k=P256.Signing.PrivateKey()
        return try SharedAPI(target:target,owner:k.publicKey,wire:Wire{req,_ in try await t.respond(req)},
            preview:preview,clock:{time.read()}){try k.signature(for:$0)}
    }
    func testNoRetryOnUnknownOutcomeAndHardDeadline()async throws{
        let body=try fixture
        let r=try parse(body)
        let clock=TestClock(try XCTUnwrap(SharedReport.timestamp(r.body.generated)))
        let t=Traffic([.init(code:200,data:body),.init(code:200,data:Data(#"{"unchanged":true}"#.utf8)),
                       .init(code:409,data:Data()),.init(code:200,data:body)])
        let api=try create(t,clock)
        let first=try await api.sync()
        XCTAssertEqual(first?.revision,r.revision)
        let same=try await api.sync(since:r.revision)
        XCTAssertNil(same)
        for status in [SharedIssue.conflict,.unconfirmed,.unconfirmed] {
            do { _=try await api.save(.hold(id:"demo"),at:r.revision);XCTFail() }
            catch { XCTAssertEqual(error as? SharedIssue,status) }
        }
        clock.advance(900)
        do{_=try await api.sync();XCTFail()}catch{XCTAssertEqual(error as? SharedIssue,.expired)}
        let requests=await t.packets
        XCTAssertEqual(requests.count,5)
        for (i,req) in requests.enumerated(){
            XCTAssertFalse(req.httpShouldHandleCookies)
            XCTAssertEqual(req.value(forHTTPHeaderField:"x-region"),"eu-central-1")
            XCTAssertNil(req.value(forHTTPHeaderField:"Authorization"))
            XCTAssertEqual(req.value(forHTTPHeaderField:"Cache-Control"),"no-store")
            let env=try JSONDecoder().decode(SharedAPI.Envelope.self,from:XCTUnwrap(req.httpBody))
            XCTAssertEqual(env.number,Int64(i+1))
            XCTAssertNotEqual(env.client,env.ticket)
            XCTAssertEqual(env.signature.count,128)
            XCTAssertNil(env.preview)
        }
    }
    func testReadOnlyPreviewAndRevocation()async throws{
        let r=try parse(fixture)
        let t=Traffic([.init(code:401,data:Data())])
        let clock=TestClock(Date())
        let api=try create(t,clock,preview:true)
        do{_=try await api.save(.hold(id:"demo"),at:r.revision);XCTFail()}catch{XCTAssertEqual(error as? SharedIssue,.locked)}
        do{_=try await api.sync();XCTFail()}catch{XCTAssertEqual(error as? SharedIssue,.locked)}
        do{_=try await api.sync();XCTFail()}catch{XCTAssertEqual(error as? SharedIssue,.expired)}
        let requests=await t.packets
        XCTAssertEqual(requests.count,1)
        let env=try JSONDecoder().decode(SharedAPI.Envelope.self,from:XCTUnwrap(requests.first?.httpBody))
        XCTAssertEqual(env.preview,true)
        let share=AgentShare()
        share.allow(Rollup(r.analysis("EUR")),goal:Goal(),through:.now.advanced(by:.seconds(-1)))
        XCTAssertNil(share.grant)
    }
}
extension SharedTests: @unchecked Sendable {}
