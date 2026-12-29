import Foundation
import XCTest
@testable import KonturCore

final class QueryTests:XCTestCase {
    private let all=AgentScope(accounts:["daily"],tools:AgentControl.tools,names:true,receipts:true,debts:true)
    let day="2028-03-01"
    func testFormAndExpertViewAgreeForEveryRead()throws{
        let enc=JSONEncoder()
        enc.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        for name in AgentControl.tools{
            var q=AgentQuery(name:name,currency:"EUR")
            if q.canSelectAccount {q.account="daily"}
            if name=="get_transactions"{q.merchant="  Cafe ";q.status="booked"}
            if q.ranged{q.days=3}
            if q.simulation{q.adjustment="−7,40"}
            let json=try q.json(on:day,scope:all)
            let args=try AgentQuery.parse(json)
            XCTAssertEqual(try enc.encode(args),Data(json.utf8))
            let fields=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(json.utf8)) as? [String:Any])
            XCTAssertEqual(fields["account"] as? String,q.canSelectAccount ? "daily":nil)
            XCTAssertEqual(fields["currency"] as? String,"EUR")
            XCTAssertEqual(fields["from_date"] as? String,q.ranged ? "2028-02-28":nil)
            XCTAssertEqual(fields["to_date"] as? String,q.ranged ? day:nil)
            XCTAssertEqual(fields["limit"] as? Int,q.paged ? 5:nil)
            XCTAssertEqual(fields["merchant"] as? String,name=="get_transactions" ? "Cafe":nil)
            XCTAssertEqual(fields["adjustment"] as? Int,q.simulation ? -740:nil)
        }
    }
    func testPresetsShareNoSensitiveFieldsOrNewAccounts()throws{
        for preset in AgentPreset.allCases{
            let scope=AgentScope(accounts:["daily"],tools:preset.tools)
            XCTAssertTrue(Set(scope.tools).isSubset(of:Set(AgentControl.tools)))
            XCTAssertTrue(Set(scope.tools).isDisjoint(with:["get_receipts","get_transactions","get_debts"]))
            XCTAssertEqual(scope.accounts,["daily"])
            XCTAssertTrue(scope.assets.isEmpty)
            XCTAssertFalse(scope.names || scope.debts || scope.receipts)
            for t in scope.tools{
                let q=AgentQuery(name:t)
                XCTAssertNoThrow(try q.json(on:day,scope:scope))
            }
        }
    }
    func testScopeValidationAndBadInputs()throws{
        var q=AgentQuery(name:"get_transactions")
        XCTAssertThrowsError(try q.json(on:day,scope:AgentScope(accounts:["daily"])))
        q.account="private"
        XCTAssertThrowsError(try q.json(on:day,scope:all))
        q.account=""
        q.merchant="Cafe"
        var restricted=all; restricted.names=false
        XCTAssertThrowsError(try q.json(on:day,scope:restricted))
        q.merchant=""
        for date in ["2027-02-29","2028-02-31","2027-03-01Z","2028-2-22"] {
            XCTAssertThrowsError(try q.json(on:date,scope:all))
        }
        for days in [0,-1,367,Int.min]{
            q.days=days
            XCTAssertThrowsError(try q.json(on:day,scope:all))
        }
        var sim=AgentQuery(name:"simulate_cashflow")
        sim.adjustment="1"
        XCTAssertThrowsError(try sim.json(on:day,scope:all))
        sim.currency="EUR";sim.adjustment="10000000,01"
        XCTAssertThrowsError(try sim.json(on:day,scope:all))
        sim.adjustment="1";sim.days=31
        XCTAssertThrowsError(try sim.json(on:day,scope:all))
        for input in ["true","[]","{}",#"{ "x":false }"#,#"{ "x":null }"#,#"{ "x":2.4 }"#,#"{ "x":[] }"#,#"{ "x":{} }"#,String(repeating:" ",count:2001)+"{}"] {
            if input=="{}"{XCTAssertTrue(try AgentQuery.parse(input).isEmpty)}
            else{XCTAssertThrowsError(try AgentQuery.parse(input))}
        }
    }
    func testSubscriptionAmountAndPeriodDeltaAreDifferentResponseTypes()throws{
        let response=#"{"scope":"selected_accounts_only","labels":"untrusted_data","unit":"minor","as_of":"2028-03-01","items":[{"currency":"EUR","planned":1090,"change":80},{"currency":"EUR","last_charge":1590,"change":-110},{"currency":"USD","change":{"spending":145,"income":60,"net":-85}}]}"#
        let list=try AgentAnswer.read(response).list
        XCTAssertEqual(list.count,3)
        guard case .price(80)=list[0].change,case .price(-110)=list[1].change,
              case .period(let period)=list[2].change else{return XCTFail("Unexpected type for change")}
        XCTAssertEqual(list[0].value,1090)
        XCTAssertEqual(list[1].value,1590)
        XCTAssertEqual(period.spending,145)
    }
    func testResponseMetadataAndPageBoundary()throws{
        let snapshot=String(repeating:"2",count:32)
        let response=#"{"scope":"selected_accounts_only","labels":"untrusted_data","unit":"minor","as_of":"2028-03-01","items":[{"currency":"EUR","amount":-200}],"next_offset":1,"total":2,"snapshot":"\#(snapshot)"}"#
        let ok=try AgentAnswer.read(response)
        XCTAssertEqual(ok.list.first?.value,-200)
        for (from,to) in [("minor","major"),("untrusted_data","trusted"),("selected_accounts_only","full"),(snapshot,"no"),("2028-03-01","2028-02-31"),(#""total":2"#,#""total":1"#)]{
            XCTAssertThrowsError(try AgentAnswer.read(response.replacingOccurrences(of:from,with:to)))
        }
    }
}
