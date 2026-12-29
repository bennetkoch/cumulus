import Foundation
import CryptoKit

/// Delegated sessions use a separate key, endpoint and signed context from owner edits.
/// No key material belongs in the MCP configuration or process arguments.
public final class ReaderSession {
    let endpoint:URL, id:String, opened:Int64, client:String, ticket:String, consent:String
    private let prefix:String
    private let key:P256.Signing.PrivateKey
    private let expires:ContinuousClock.Instant
    private let clock:()->Date
    public var valid:Bool {
        let now=SharedAPI.millis(clock())
        return now>=opened && now-opened<900000 && ContinuousClock.now<expires
    }
    init(target:WorkspaceTarget,id:String,publicKey:P256.Signing.PublicKey,clock:@escaping ()->Date={Date()},
         sign:(Data)throws->P256.Signing.ECDSASignature)throws{
        guard AgentControl.validID(id) else{throw SharedIssue.configuration}
        let url=try target.validatedURL().deletingLastPathComponent().appendingPathComponent("agent")
        let ephemeral=P256.Signing.PrivateKey(),time=SharedAPI.millis(clock())
        let primary=publicKey.x963Representation.wireHex,sub=ephemeral.publicKey.x963Representation.wireHex
        let prefix=["kontur-reader/1",url.absoluteString,id,primary,String(time),sub].joined(separator:"\n")
        let payload=Data(("open\n"+prefix).utf8)
        let grant=try sign(payload)
        guard publicKey.isValidSignature(grant,for:payload) else {throw SharedIssue.locked}
        self.endpoint=url;self.key=ephemeral;self.client=primary;self.ticket=sub;self.consent=grant.rawRepresentation.wireHex
        self.prefix=prefix;self.id=id;self.clock=clock;self.opened=time
        self.expires=ContinuousClock.now.advanced(by:.seconds(900))
    }
    func packet(_ name:String,arguments:Data)throws->URLRequest{
        guard valid else{throw SharedIssue.expired}
        guard (AgentControl.tools.contains(name) || name=="tools/list"),arguments.count<=3700,
              let args=try JSONSerialization.jsonObject(with:arguments) as? Payload,
              name != "tools/list" || args.isEmpty else{throw SharedIssue.input}
        let raw=try JSONSerialization.data(withJSONObject:["name":name,"args":args],options:[.sortedKeys,.withoutEscapingSlashes])
        guard raw.count<=4096 else{throw SharedIssue.input}
        let body=String(decoding:raw,as:UTF8.self), sent=SharedAPI.millis(clock())
        let nonce=UUID().uuidString.lowercased().replacingOccurrences(of:"-",with:"")
        let statement=["read",prefix,String(sent),nonce,body].joined(separator:"\n")
        let proof=try key.signature(for:Data(statement.utf8)).rawRepresentation.wireHex
        let envelope:Payload=["action":"agent","id":id,"client":client,"ticket":ticket,"opened":opened,"consent":consent,
                              "nonce":nonce,"sent":sent,"body":body,"signature":proof]
        var r=URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:22)
        r.httpMethod="POST";r.httpShouldHandleCookies=false
        r.setValue("eu-central-1",forHTTPHeaderField:"x-region")
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.setValue("no-store",forHTTPHeaderField:"Cache-Control")
        r.httpBody=try JSONSerialization.data(withJSONObject:envelope,options:[.withoutEscapingSlashes])
        return r
    }
    // Called only by the serial command-line stdio loop. The network request runs
    // off the main actor and the reply is checked again after the blocking wait.
    func read(_ name:String,arguments:Data,wire:Wire = .direct)throws->Data {
        let request=try packet(name,arguments:arguments)
        let reply=WireReply()
        let task=Task.detached { reply.finish(try? await wire.send(request,1_000_000)) }
        guard let value=reply.take(),valid else {task.cancel();throw SharedIssue.unavailable}
        switch value.code{
        case 200:return value.data
        case 409:throw SharedIssue.conflict
        case 401,403:throw SharedIssue.locked
        default:throw SharedIssue.unavailable
        }
    }
    private final class WireReply:@unchecked Sendable {
        private let lock=NSLock(),ready=DispatchSemaphore(value:0)
        private var value:Wire.Result?
        func finish(_ v:Wire.Result?){
            lock.withLock{value=v}
            ready.signal()
        }
        func take()->Wire.Result?{
            guard ready.wait(timeout:.now()+31) == .success else{return nil}
            return lock.withLock{value}
        }
    }
}

#if os(macOS)
import Security
import LocalAuthentication
import Darwin

/// One independent key per integration. The device-bound handle is mode 0600.
/// Local programs need both an active server grant and an approved signing window.
public struct ReaderIdentity:Codable,Sendable {
    public let id:String
    private let target:WorkspaceTarget
    private let publicPoint,sealed:Data
    public var publicKey:String {publicPoint.wireHex}
    public var pairing:String {"kontur1."+id+"."+publicKey}
    public var fingerprint:String{Data(SHA256.hash(data:Data(publicKey.utf8))).wireHex}
    private static var base:URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Kontur",isDirectory:true)
    }
    private static var directory:URL {base.appendingPathComponent("Clients",isDirectory:true)}
    private static func path(_ id:String)throws->URL {
        guard AgentControl.validID(id) else{throw SharedIssue.configuration}
        try DeviceProfile.verify(base,directory:true);try DeviceProfile.verify(directory,directory:true)
        return directory.appendingPathComponent(id+".json")
    }
    public static func open(_ id:String)throws->Self {
        let url=try path(id)
        try DeviceProfile.verify(url,directory:false)
        let fd=Darwin.open(url.path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
        guard fd>=0 else{throw SharedIssue.configuration}
        let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer{try? file.close()}
        let v=try JSONDecoder().decode(Self.self,from:try file.read(upToCount:16384) ?? Data())
        guard v.id==id,v.sealed.count>32,v.publicPoint.count==65 else{throw SharedIssue.configuration}
        _=try v.target.validatedURL();_=try P256.Signing.PublicKey(x963Representation:v.publicPoint)
        return v
    }
    public static func create(target:WorkspaceTarget)throws->Self {
        _=try target.validatedURL()
        try DeviceProfile.verify(base,directory:true)
        guard SecureEnclave.isAvailable,let acl=SecAccessControlCreateWithFlags(nil,
            kSecAttrAccessibleWhenUnlockedThisDeviceOnly,[.privateKeyUsage,.userPresence],nil) else{throw SharedIssue.configuration}
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        let id=UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased(),url=try path(id)
        let context=LAContext();context.interactionNotAllowed=true
        defer{context.invalidate()}
        let key=try SecureEnclave.P256.Signing.PrivateKey(compactRepresentable:false,accessControl:acl,authenticationContext:context)
        let identity=ReaderIdentity(id:id,target:target,publicPoint:key.publicKey.x963Representation,sealed:key.dataRepresentation)
        let encoded=try JSONEncoder().encode(identity)
        let fd=Darwin.open(url.path,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard fd>=0 else{throw SharedIssue.configuration}
        let file=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        try file.write(contentsOf:encoded);try file.synchronize();try file.close()
        let verified=try open(id)
        guard verified.publicPoint==identity.publicPoint,verified.target==target else{throw SharedIssue.configuration}
        return verified
    }
    public static func matches(_ profile:AgentControl.Profile,target:WorkspaceTarget)->Bool {
        guard let value=try? open(profile.id) else{return false}
        return value.target==target && value.fingerprint==profile.fingerprint
    }
    private func approve()throws->ReaderSession{
        let context=LAContext()
        context.localizedReason=konturText("Cumulus-Leseprofil ")+String(fingerprint.prefix(10))+konturText(" für bis zu 15 Minuten in diesem MCP-Client verwenden.")
        context.localizedCancelTitle=konturText("Abbrechen")
        defer{context.invalidate()}
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication,error:nil)else{throw SharedIssue.locked}
        let key=try SecureEnclave.P256.Signing.PrivateKey(dataRepresentation:sealed,authenticationContext:context)
        guard key.publicKey.x963Representation==publicPoint else{throw SharedIssue.configuration}
        return try ReaderSession(target:target,id:id,publicKey:key.publicKey){try key.signature(for:$0)}
    }
    public func serve(){
        var current:ReaderSession?
        var blocked=false
        let reader=Transport(reader:{name,args in
            guard !blocked else{throw SharedIssue.locked}
            if current?.valid != true {
                do{current=try approve()}catch{blocked=true;throw SharedIssue.locked}
            }
            guard let current else{throw SharedIssue.locked}
            return try current.read(name,arguments:args)
        })
        reader.serve()
    }
    public static func configuration(id:String,executable:String,toml:Bool=false)throws->String{
        guard AgentControl.validID(id),executable.hasPrefix("/"),executable.utf8.count<=2048,
              !executable.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)})else{throw SharedIssue.input}
        let key="kontur_"+String(id.prefix(10))
        if toml{
            let command=String(decoding:try JSONEncoder().encode(executable),as:UTF8.self).replacingOccurrences(of:"\\/",with:"/")
            return "[mcp_servers."+key+"]\ncommand = "+command+"\nargs = [\"--agent\", \""+id+"\"]\n"
        }
        let object:Payload=["mcpServers":[key:["command":executable,"args":["--agent",id]]]]
        return String(decoding:try JSONSerialization.data(withJSONObject:object,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]),as:UTF8.self)
    }
}
#endif
