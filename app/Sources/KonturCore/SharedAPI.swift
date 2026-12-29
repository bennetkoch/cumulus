import Foundation
import CryptoKit

extension Data {
    var wireHex:String {
        let digits=Array("0123456789abcdef".utf8)
        var result=[UInt8]();result.reserveCapacity(count*2)
        for b in self { result.append(digits[Int(b>>4)]);result.append(digits[Int(b&15)]) }
        return String(decoding:result,as:UTF8.self)
    }
}

/// No free-form RPC or arbitrary URL. The signed string includes the complete
/// target, grant, request counter, timestamp and exact submitted JSON.
public struct WorkspaceTarget: Codable, Sendable, Equatable {
    public let project, web:String
    public init(project:String,web:String)throws{
        self.project=project;self.web=web
        _=try validatedURL()
    }
    public func validatedURL() throws -> URL {
        guard project.range(of:#"^[a-z0-9]{20}\z"#,options:.regularExpression) != nil,
              let url=URL(string:"https://"+project+".supabase.co/functions/v1/finance/workspace"),
              web.utf8.count<280,let w=URL(string:web),let host=w.host,
              host.range(of:#"^[a-z0-9][a-z0-9.-]*\.[a-z]{2,25}\z"#,options:.regularExpression) != nil,
              w.scheme=="https", w.port==nil, w.user==nil, w.password==nil,
              web=="https://"+host || web=="https://"+host+"/"
        else {throw SharedIssue.configuration}
        return url
    }
}

public enum WorkspaceChange: Encodable, Sendable {
    case assign(id:String,kind:String,category:String?,evidence:Bool)
    case agents(AgentEdit)
    case inventory(InventoryChange)
    case receipt(ReceiptEdit)
    case hold(id:String)
    case reset(id:String)
    case goal(index:Int,SharedReport.Saving)
    case budget(index:Int,SharedReport.Budget)
    case label(account:String,name:String,position:Int)
    enum Keys:String,CodingKey {case op,mode,id,kind,category,evidence,index,group,item,account,name,position}
    public func encode(to encoder:Encoder)throws{
        if case .agents(let edit)=self {try edit.encode(to:encoder);return}
        if case .receipt(let edit)=self {try edit.encode(to:encoder);return}
        if case .inventory(let edit)=self {try edit.encode(to:encoder);return}
        var c=encoder.container(keyedBy:Keys.self)
        switch self {
        case .agents,.inventory,.receipt:throw SharedIssue.input
        case let .assign(id,kind,category,evidence):
            try c.encode("mark",forKey:.op);try c.encode(id,forKey:.id);try c.encode("assign",forKey:.mode)
            try c.encode(kind,forKey:.kind);try c.encodeIfPresent(category,forKey:.category)
            if evidence {try c.encode(true,forKey:.evidence)}
        case .hold(let id),.reset(let id):
            try c.encode("mark",forKey:.op);try c.encode(id,forKey:.id)
            if case .reset=self {try c.encode("reset",forKey:.mode)} else {try c.encode("hold",forKey:.mode)}
        case .budget(let i,let b):
            try c.encode("put",forKey:.op);try c.encode("budgets",forKey:.group)
            try c.encode(i,forKey:.index);try c.encode(b,forKey:.item)
        case .goal(let i,let goal):
            try c.encode("put",forKey:.op);try c.encode("goals",forKey:.group)
            try c.encode(i,forKey:.index);try c.encode(goal,forKey:.item)
        case .label(let a,let name,let position):
            try c.encode("presentation",forKey:.op);try c.encode(a,forKey:.account)
            try c.encode(name,forKey:.name);try c.encode(position,forKey:.position)
        }
    }
}

public actor SharedAPI {
    struct Envelope:Codable,Sendable {
        let action:String
        let client,ticket,consent:String
        let opened, number, sent:Int64
        let body,signature:String
        let preview:Bool?
        var blob:String?=nil
    }
    struct Operation: Encodable,Sendable {
        let op:String
        let since:SharedReport.Revision?
        let version:SharedReport.Revision?
        let change:WorkspaceChange?
        let confirmed:Bool?
        var preview:AgentPreview?=nil
        var document:String?=nil
        var id:String?=nil
    }
    public struct Response: Decodable,Sendable {
        public let report:SharedReport.Payload?
        public let unchanged:Bool?
    }
    public nonisolated static let lifetime: TimeInterval=900
    public nonisolated let deadline:Date
    public nonisolated let deadlineClock:ContinuousClock.Instant
    private let endpoint:URL
    private let preview:Bool
    private let opened:Int64
    private let client, ticket, prefix, consent:String
    private var key:P256.Signing.PrivateKey?
    private var counter:Int64=0
    private let wire:Wire
    private var busy=false
    private let clock:@Sendable ()->Date

    static func millis(_ date:Date)->Int64 {Int64(date.timeIntervalSince1970*1000)}

    init(target:WorkspaceTarget, owner:P256.Signing.PublicKey, wire:Wire = .direct,preview:Bool=false,
         clock:@escaping @Sendable ()->Date={Date()},sign:(Data)throws->P256.Signing.ECDSASignature)throws {
        let url=try target.validatedURL()
        let session=P256.Signing.PrivateKey()
        let point=owner.x963Representation.wireHex, short=session.publicKey.x963Representation.wireHex
        let date=clock(),n=Self.millis(date)
        self.preview=preview
        let base=[preview ? "kontur-preview/1" : "kontur-workspace/1",url.absoluteString,point,String(n),short].joined(separator:"\n")
        let statement=Data(("open\n"+base).utf8)
        let auth=try sign(statement)
        guard owner.isValidSignature(auth,for:statement) else{throw SharedIssue.locked}
        endpoint=url;key=session;opened=n;self.clock=clock
        deadline=date.addingTimeInterval(Self.lifetime)
        deadlineClock=ContinuousClock.now.advanced(by:.seconds(max(0,deadline.timeIntervalSince(clock()))))
        client=point;ticket=short;prefix=base;consent=auth.rawRepresentation.wireHex;self.wire=wire
    }
    public func end(){key=nil}
    private func ensureActive()throws {
        guard key != nil,clock()<deadline,ContinuousClock.now<deadlineClock,Self.millis(clock())>=opened else{
            key=nil;throw SharedIssue.expired
        }
    }
    func packet(_ op:Operation)throws->Data{
        try ensureActive()
        guard !preview || op.op=="sync" else{throw SharedIssue.locked}
        guard let key,counter<4096 else {throw SharedIssue.expired}
        counter+=1
        let sent=Self.millis(clock())
        let payload=try JSONEncoder().encode(op)
        guard payload.count<=8192 else {throw SharedIssue.input}
        let body=String(decoding:payload,as:UTF8.self)
        let bytes=Data(["request",prefix,String(counter),String(sent),body].joined(separator:"\n").utf8)
        let signature=try key.signature(for:bytes).rawRepresentation.wireHex
        var input=Envelope(action:"workspace",client:client,ticket:ticket,consent:consent,opened:opened,number:counter,sent:sent,body:body,signature:signature,preview:preview ? true:nil)
        if case .receipt(let action)=op.change {input.blob=action.attachment?.content}
        let encoder=JSONEncoder()
        encoder.outputFormatting=[.withoutEscapingSlashes]
        return try encoder.encode(input)
    }
    private func exchange(_ op:Operation) async throws -> Data {
        guard !busy else {throw SharedIssue.conflict}
        busy=true;defer{busy=false}
        var r=URLRequest(url:endpoint,cachePolicy:.reloadIgnoringLocalCacheData,timeoutInterval:25)
        r.httpMethod="POST";r.httpShouldHandleCookies=false
        r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        r.setValue("eu-central-1",forHTTPHeaderField:"x-region")
        r.setValue("no-store",forHTTPHeaderField:"Cache-Control")
        r.httpBody=try packet(op)
        let response:Wire.Result
        do {response=try await wire.send(r,Importer.limit)}
        catch {throw op.change == nil ? SharedIssue.unavailable : SharedIssue.unconfirmed}
        try Task.checkCancellation();try ensureActive()
        switch response.code {
        case 200: break
        case 401,403: key=nil;throw SharedIssue.locked
        case 409: throw SharedIssue.conflict
        case 400,413,422:throw SharedIssue.input
        default:throw op.change == nil ? SharedIssue.unavailable : SharedIssue.unconfirmed
        }
        return response.data
    }
    public func documents(for report:SharedReport)async throws->ReceiptLibrary {
        let data=try await exchange(.init(op:"documents",since:nil,version:report.revision,change:nil,confirmed:nil))
        return try JSONDecoder().decode(ReceiptLibrary.self,from:data).checked(against:report)
    }
    public func download(library:ReceiptLibrary,document:String,file:ReceiptLibrary.Attachment)async throws->Data {
        guard library.documents.contains(where:{$0.id==document && $0.files.contains(where:{$0.id==file.id})}) else{throw SharedIssue.input}
        struct Response:Decodable {let version:SharedReport.Revision,content:String,type:String}
        let data=try await exchange(.init(op:"download",since:nil,version:library.version,change:nil,confirmed:nil,document:document,id:file.id))
        let reply=try JSONDecoder().decode(Response.self,from:data)
        guard reply.version==library.version,reply.type==file.type,let bytes=Data(base64Encoded:reply.content),
              bytes.count==file.size,try ReceiptAttachment(bytes:bytes).type==file.type else{throw SharedIssue.inconsistent}
        return bytes
    }
    public func controls(for report:SharedReport) async throws -> AgentControl {
        let data=try await exchange(.init(op:"control",since:nil,version:nil,change:nil,confirmed:nil))
        return try JSONDecoder().decode(AgentControl.self,from:data).checked(against:report)
    }
    public func inspect(_ sample:AgentPreview) async throws -> String {
        let data=try await exchange(.init(op:"control",since:nil,version:nil,change:nil,confirmed:nil,preview:sample))
        guard data.count<=1_000_000,let response=try JSONSerialization.jsonObject(with:data) as? [String:Any],
              let result=response["result"] as? [String:Any],response.count==1 else {throw SharedIssue.inconsistent}
        return String(decoding:try JSONSerialization.data(withJSONObject:result,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes]),as:UTF8.self)
    }
    private func request(_ op:Operation) async throws -> SharedReport? {
        let data=try await exchange(op)
        do {
            let reply=try JSONDecoder().decode(Response.self,from:data)
            if reply.unchanged==true,reply.report==nil,op.since != nil,op.change==nil{return nil}
            guard let body=reply.report,reply.unchanged==nil else { throw SharedIssue.inconsistent }
            let report=try SharedReport(body,now:clock())
            if let last=op.since ?? op.version {
                guard report.revision.seq>=last.seq, report.revision.base>=last.base,
                      report.revision.edition>=last.edition else {throw SharedIssue.inconsistent}
            }
            if let v=op.version {
                guard v.seq<Int.max,report.revision.seq==v.seq+1,report.revision.base==v.base,report.revision.day==v.day else{ throw SharedIssue.unconfirmed }
            }
            return report
        } catch { throw op.change == nil ? SharedIssue.inconsistent : SharedIssue.unconfirmed }
    }
    public func sync(since:SharedReport.Revision?=nil) async throws -> SharedReport? {
        try await request(.init(op:"sync",since:since,version:nil,change:nil,confirmed:nil))
    }
    public func save(_ change:WorkspaceChange, at version:SharedReport.Revision) async throws -> SharedReport {
        guard let next=try await request(.init(op:"commit",since:nil,version:version,change:change,confirmed:true))
        else {throw SharedIssue.unconfirmed}
        return next
    }
}
