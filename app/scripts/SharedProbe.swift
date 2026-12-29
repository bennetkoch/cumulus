// Offline integration fixture. No device key, remote account or network.
import CryptoKit
import Foundation
@testable import KonturCore

@main enum SharedProbe {
    static func main() async throws {
        let t=try WorkspaceTarget(project:String(repeating:"a",count:20), web:"https://demo.invalid")
        let owner=P256.Signing.PrivateKey()
        let fixture=try Data(contentsOf:URL(fileURLWithPath:"examples/workspace.json"))
        let first=try JSONDecoder().decode(SharedAPI.Response.self,from:fixture)
        guard let data=first.report, let stamp=SharedReport.timestamp(data.generated) else { throw SharedIssue.input }
        let report=try SharedReport(data,now:stamp)
        let buffer=FileHandle.standardOutput
        for preview in [false,true] {
            let client=try SharedAPI(target:t,owner:owner.publicKey,preview:preview,clock:{stamp}) {
                try owner.signature(for:$0)
            }
            let a=try await client.packet(.init(op:"sync",since:nil,version:nil,change:nil,confirmed:nil))
            let b=try await client.packet(.init(op:"sync",since:report.revision,version:nil,change:nil,confirmed:nil))
            buffer.write(a+Data([10]));buffer.write(b+Data([10]))
            if !preview {
                let change=WorkspaceChange.label(account:"alltag",name:"Große Küche",position:0)
                let op=SharedAPI.Operation(op:"commit",since:nil,version:report.revision,change:change,confirmed:true)
                let c=try await client.packet(op)
                buffer.write(c+Data([10]))
            }
            await client.end()
        }
    }
}
