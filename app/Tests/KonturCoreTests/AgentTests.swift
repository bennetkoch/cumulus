import Foundation
import XCTest
import CryptoKit
@testable import KonturCore

/// Local generated keys and fictional fixtures. No device files or prompts.
final class AgentTests:XCTestCase {
    private let id=String(repeating:"a",count:32)
    private var target:WorkspaceTarget{
        get throws {try WorkspaceTarget(project:String(repeating:"z",count:20),web:"https://money.example.org")}
    }
    private func examples(_ filename:String)throws->Data {
        let dir=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("examples")
        return try Data(contentsOf:dir.appendingPathComponent(filename+".json"))
    }
    func testCatalogMatchesWorkspaceAndFailsClosedOnVersionOrScopeMismatch() throws {
        let body=try XCTUnwrap(JSONDecoder().decode(SharedAPI.Response.self,from:examples("workspace")).report)
        let view=try SharedReport(body,now:XCTUnwrap(SharedReport.timestamp(body.generated)))
        func read(_ change:(inout Payload)->Void={_ in})throws->AgentControl{
            var json=try XCTUnwrap(JSONSerialization.jsonObject(with:examples("controls")) as? Payload)
            change(&json)
            return try JSONDecoder().decode(AgentControl.self,from:JSONSerialization.data(withJSONObject:json)).checked(against:view)
        }
        let center=try read()
        XCTAssertEqual(center.catalog.count,12)
        XCTAssertEqual(center.sources.count,view.body.accounts.count)
        XCTAssertFalse(try XCTUnwrap(center.profiles.first).scope.names)
        XCTAssertThrowsError(try read{$0["master"]=false})
        XCTAssertThrowsError(try read{$0["catalog"]=[]})
        XCTAssertThrowsError(try read{$0["sources"]=[]})
        XCTAssertThrowsError(try read{data in
            var v=data["version"] as! Payload;v["seq"]=1;data["version"]=v
        })
        for tools in [["get_debts"],["get_receipts"],["write"],["get_accounts","get_accounts"]]{
            XCTAssertThrowsError(try read{data in
                var p=data["profiles"] as! [Payload];p[0]["tools"]=tools;data["profiles"]=p
            })
        }
    }
    func testSignedDecimalFiltersRoundTrip()throws{
        for value in [0,1,-1,-123,-5000,337,1540,999999999999999,-999999999999999]{
            XCTAssertEqual(AgentControl.signedMinor(SharedReport.decimal(value)),value)
        }
        XCTAssertEqual(AgentControl.signedMinor("+4.1"),410)
        XCTAssertEqual(AgentControl.signedMinor(" -4,1 "),-410)
        for bad in ["",",","3-2","−-2","4,125","1.000,05","1e5","1 000","12345678901234","5\n"] {
            XCTAssertNil(AgentControl.signedMinor(bad))
        }
    }
    func testEditsAndPreviewCannotEscalate()throws{
        let encoder=JSONEncoder(),v=SharedReport.Revision(seq:10,base:1,edition:1,day:"2026-03-01")
        let scope=AgentScope(accounts:["daily"])
        func edit(_ scope:AgentScope,_ key:String?=nil)throws->Data{
            try encoder.encode(WorkspaceChange.agents(.grant(id:id,name:"Budget",until:v.day,scope:scope,publicKey:key)))
        }
        let valid=try edit(scope)
        let obj=try XCTUnwrap(JSONSerialization.jsonObject(with:valid) as? Payload)
        XCTAssertEqual(obj["op"] as? String,"control");XCTAssertNil(obj["key"])
        XCTAssertThrowsError(try edit(scope,"private"))
        for tools in [["get_receipts"],["get_debts"],["unknown"],[],["get_accounts","get_accounts"]]{
            XCTAssertThrowsError(try edit(.init(accounts:["daily"],tools:tools)))
        }
        XCTAssertThrowsError(try edit(.init(accounts:["daily","daily"])))
        XCTAssertThrowsError(try AgentPreview(name:"get_accounts",version:v,id:id,scope:scope))
        XCTAssertThrowsError(try AgentPreview(name:"get_accounts",version:v))
        XCTAssertThrowsError(try AgentPreview(name:"get_balances",version:v,scope:scope))
        XCTAssertThrowsError(try AgentPreview(name:"get_accounts",version:v,id:"../../../"))
        XCTAssertNoThrow(try AgentPreview(name:"get_accounts",version:v,scope:scope))
        XCTAssertThrowsError(try encoder.encode(AgentEdit.interval("$mail",6)))
        XCTAssertThrowsError(try encoder.encode(AgentEdit.interval("daily",1)))
        XCTAssertNoThrow(try encoder.encode(AgentEdit.interval("$mail",72)))
    }
    func testReaderSessionOnlySignsReadEndpointAndExpires()throws{
        let k=P256.Signing.PrivateKey()
        var clock=Date(timeIntervalSince1970:1735000000)
        let s=try ReaderSession(target:target,id:id,publicKey:k.publicKey,clock:{clock}){try k.signature(for:$0)}
        let args=Data("{}".utf8)
        XCTAssertThrowsError(try ReaderSession(target:target,id:"site",publicKey:k.publicKey){try k.signature(for:$0)})
        XCTAssertThrowsError(try ReaderSession(target:target,id:id,publicKey:k.publicKey){try P256.Signing.PrivateKey().signature(for:$0)})
        for name in ["commit","grant","get_account","control","tools/call"]{XCTAssertThrowsError(try s.packet(name,arguments:args))}
        XCTAssertThrowsError(try s.packet("tools/list",arguments:Data(#"{"x":1}"#.utf8)))
        XCTAssertThrowsError(try s.packet("get_accounts",arguments:Data("[]".utf8)))
        var seen=Set<String>()
        for _ in 0..<3{
            let packet=try s.packet("get_accounts",arguments:args)
            XCTAssertEqual(packet.url?.path,"/functions/v1/finance/agent")
            XCTAssertEqual(packet.httpMethod,"POST");XCTAssertNil(packet.url?.query)
            XCTAssertFalse(packet.httpShouldHandleCookies)
            XCTAssertNil(packet.value(forHTTPHeaderField:"Authorization"))
            XCTAssertEqual(packet.value(forHTTPHeaderField:"x-region"),"eu-central-1")
            let obj=try XCTUnwrap(JSONSerialization.jsonObject(with:XCTUnwrap(packet.httpBody)) as? Payload)
            XCTAssertEqual(obj["action"] as? String,"agent")
            XCTAssertNotEqual(obj["ticket"] as? String,obj["client"] as? String)
            XCTAssertTrue(seen.insert(try XCTUnwrap(obj["nonce"] as? String)).inserted)
        }
        clock.addTimeInterval(900)
        XCTAssertFalse(s.valid)
        XCTAssertThrowsError(try s.packet("get_accounts",arguments:args))
    }
    func testReaderTransportRejectsUnlistedActionsAndHidesInternalFailure()throws{
        var calls=0
        struct PrivateError:Error{}
        let t=Transport(reader:{method,_ in
            calls+=1
            if method=="tools/list"{return Data(#"{"result":{"tools":[{"name":"write","annotations":{"readOnlyHint":true}}]}}"#.utf8)}
            throw PrivateError()
        })
        func send(_ method:String,_ params:Payload=[:])throws->Payload{
            let req:Payload=["jsonrpc":"2.0","method":method,"id":1,"params":params]
            let data=try XCTUnwrap(t.respond(JSONSerialization.data(withJSONObject:req)))
            XCTAssertFalse(String(decoding:data,as:UTF8.self).contains("PrivateError"))
            return try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? Payload)
        }
        XCTAssertNotNil(try send("tools/list")["error"])
        _=try send("initialize",["protocolVersion":"2025-06-18"])
        XCTAssertNotNil(try send("tools/call",["name":"transfer"])["error"])
        XCTAssertNotNil(try send("tools/call",["name":"get_accounts","arguments":[]])["error"])
        XCTAssertEqual(calls,0)
        XCTAssertNotNil(try send("tools/list")["error"])
        let denied=try XCTUnwrap(try send("tools/call",["name":"get_accounts"])["result"] as? Payload)
        XCTAssertEqual(denied["isError"] as? Bool,true)
        XCTAssertNil(denied["structuredContent"]);XCTAssertEqual(calls,2)
    }
    #if os(macOS)
    func testIntegrationHandoffContainsOnlyCommandAndHandle()throws{
        let path="/Applications/Example App.app/Contents/MacOS/Kontur"
        let result=try ReaderIdentity.configuration(id:id,executable:path)
        let doc=try XCTUnwrap(JSONSerialization.jsonObject(with:Data(result.utf8)) as? Payload)
        let entries=try XCTUnwrap(doc["mcpServers"] as? [String:Payload])
        let entry=try XCTUnwrap(entries.first?.value)
        XCTAssertEqual(Set(entry.keys),["command","args"])
        XCTAssertEqual(entry["args"] as? [String],["--agent",id])
        XCTAssertEqual(entry["command"] as? String,path)
        let toml=try ReaderIdentity.configuration(id:id,executable:path,toml:true)
        XCTAssertTrue(toml.contains("args = [\"--agent\""));XCTAssertFalse(toml.contains("env"))
        XCTAssertThrowsError(try ReaderIdentity.configuration(id:"site",executable:path))
        XCTAssertThrowsError(try ReaderIdentity.configuration(id:id,executable:"relative"))
        XCTAssertThrowsError(try ReaderIdentity.configuration(id:id,executable:path+"\n"))
    }
    #endif
}
