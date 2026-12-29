// Synthetic loopback only. The desktop control client and stdio transport sign
// real requests. The parent process runs the packaged fresh-install handler and an in-memory database.
import Foundation
import CryptoKit
@testable import KonturCore

@main enum TestReaders {
    static func emit(_ data:Data) { FileHandle.standardOutput.write(data+Data([10])) }
    static func run() async throws {
        let target=try WorkspaceTarget(project:String(repeating:"x",count:20),web:"https://demo.invalid")
        let owner=P256.Signing.PrivateKey(),other=P256.Signing.PrivateKey()
        let id=String(repeating:"7",count:32),client=other.publicKey.x963Representation.wireHex
        let ownerURL=try target.validatedURL()
        let agentURL=ownerURL.deletingLastPathComponent().appendingPathComponent("agent")
        emit(Data(owner.publicKey.x963Representation.wireHex.utf8))
        let wire=Wire{req,limit in
            guard req.httpMethod=="POST",req.value(forHTTPHeaderField:"Authorization")==nil,
                  !req.httpShouldHandleCookies,req.value(forHTTPHeaderField:"x-region")=="eu-central-1",
                  let body=req.httpBody,let obj=try JSONSerialization.jsonObject(with:body) as? Payload,
                  req.url==(obj["action"] as? String=="workspace" ? ownerURL:agentURL)
                else{throw SharedIssue.configuration}
            emit(body)
            guard let line=readLine(),let code=Int(line.prefix(3)),line.utf8.count<limit else{throw SharedIssue.unavailable}
            return .init(code:code,data:Data(line.dropFirst(4).utf8))
        }
        let api=try SharedAPI(target:target,owner:owner.publicKey,wire:wire){try owner.signature(for:$0)}
        let view=try SharedAPI(target:target,owner:owner.publicKey,wire:wire,preview:true){try owner.signature(for:$0)}
        guard let initial=try await api.sync(),initial.body.accounts.count==1 else{throw SharedIssue.inconsistent}
        let launch=try await api.controls(for:initial)
        guard launch.profiles.isEmpty,launch.hosted,launch.legacyTools.isEmpty else{throw SharedIssue.inconsistent}
        let withAccount=try await api.save(.inventory(.account(alias:"bar",kind:"cash",currency:"EUR")),at:initial.revision)
        let entry=InventoryChange.entry(account:"bar",on:initial.revision.day,amount:-420,merchant:"Markthalle",kind:"purchase",category:nil)
        let r=try await api.save(.inventory(entry),at:withAccount.revision)
        guard r.body.accounts.count==2,r.body.entries.count==1 else{throw SharedIssue.inconsistent}
        do{_=try await view.controls(for:r);throw SharedIssue.inconsistent}catch SharedIssue.locked{}
        let all=AgentScope(accounts:["bar","daily"],tools:AgentControl.tools,names:true,receipts:true,debts:true)
        for name in all.tools {
            let form=AgentQuery(name:name,currency:name=="simulate_cashflow" ? "EUR":"")
            let params=try form.arguments(on:r.revision.day,scope:all)
            let text=try await api.inspect(.init(name:name,version:r.revision,scope:all,args:params))
            let answer=try AgentAnswer.read(text)
            guard answer.as_of==r.revision.day else{throw SharedIssue.inconsistent}

        }
        let scope=AgentScope(accounts:["bar"],tools:["get_accounts","get_transactions"])
        let edit=AgentEdit.grant(id:id,name:"Lokaler Test",until:r.revision.day,scope:scope,publicKey:client)
        var updated=try await api.save(.agents(edit),at:r.revision)
        let before=try await api.controls(for:updated)
        guard before.profiles.first?.scope==scope else{throw SharedIssue.inconsistent}
        let preview=try await api.inspect(.init(name:"get_transactions",version:updated.revision,id:id,args:["limit":.number(4)]))
        guard let exact=try JSONSerialization.jsonObject(with:Data(preview.utf8)) as? NSDictionary else{throw SharedIssue.inconsistent}
        let signed=try ReaderSession(target:target,id:id,publicKey:other.publicKey){try other.signature(for:$0)}
        let t=Transport(reader:{name,args in try signed.read(name,arguments:args,wire:wire)})
        func rpc(_ method:String,_ params:Payload=[:])throws->Payload{
            let data=try JSONSerialization.data(withJSONObject:["jsonrpc":"2.0","id":1,"method":method,"params":params])
            guard let raw=t.respond(data),let reply=try JSONSerialization.jsonObject(with:raw) as? Payload,
                  let result=reply["result"] as? Payload else{throw SharedIssue.inconsistent}
            return result
        }
        _=try rpc("initialize",["protocolVersion":"2025-11-25"])
        let list=try rpc("tools/list")
        guard let tools=list["tools"] as? [Payload],tools.count==2 else{throw SharedIssue.inconsistent}
        let params:Payload=["name":"get_transactions","arguments":["limit":4]]
        let answer=try rpc("tools/call",params)
        guard let result=answer["structuredContent"] as? NSDictionary,result==exact, result["total"] as? Int==1,
            !(answer.description.contains("Markthalle")) else{throw SharedIssue.inconsistent}
        guard try rpc("tools/call",["name":"get_debts"])["isError"] as? Bool==true else{throw SharedIssue.inconsistent}
        let seen=try await api.controls(for:updated)
        guard seen.activity.count==3,seen.activity.filter({!$0.allowed}).count==1 else{throw SharedIssue.inconsistent}
        for change:AgentEdit in [.pause(id),.resume(id),.automatic(false),.automatic(true),
                                 .rule(-1,.init(category:"Beispiel",exact:"Markthalle")),.removeRule(0),.revoke(id)]{
            updated=try await api.save(.agents(change),at:updated.revision)
        }
        guard try rpc("tools/call",params)["isError"] as? Bool==true else{throw SharedIssue.inconsistent}
        let after=try await api.controls(for:updated)
        guard after.profiles.isEmpty,after.sources.count==2,
              after.processing.rules.isEmpty,!after.processing.paused else{throw SharedIssue.inconsistent}
    }
    static func main() async {
        do{try await run();emit(Data("PASS".utf8))}catch{
            FileHandle.standardError.write(Data("Synthetic client stopped\n".utf8));exit(1)
        }
    }
}
