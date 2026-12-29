import Foundation
import CryptoKit

/// Personal document library. The normal snapshot and every agent transport
/// receive aggregate counts only. Reading a file requires a separate owner call.
public struct ReceiptLibrary: Decodable, Sendable {
    public struct Attachment: Decodable, Sendable, Identifiable {
        public let id,type:String
        public let size:Int
    }
    public struct Document: Decodable, Sendable, Identifiable {
        public let id,date,currency,seller:String
        public let amount,allocated:Int
        public let original,reference:String?
        public let archived:Bool?
        public let problem:Bool
        public let files:[Attachment]
        public var remaining:Int {amount == Int.min || allocated<0 ? -1:abs(amount)-allocated}
        public var closed:Bool { remaining==0 && !problem }
        public var isArchived:Bool { archived == true }
    }
    public struct Link: Decodable, Sendable, Identifiable {
        public let document,transaction:String
        public let amount:Int
        public let valid:Bool
        public var id:String { document+"-"+transaction }
    }
    public let version:SharedReport.Revision
    public let totals:SharedReport.Receipts
    public let documents:[Document]
    public let allocations:[Link]
    public func links(for document:String)->[Link]{allocations.filter{$0.document==document}}
    public func unassigned(_ tx:SharedReport.Transaction)->Int {
        let linked=allocations.lazy.filter{$0.transaction==tx.id && $0.valid}
        return max(0,abs(tx.amount)-linked.reduce(0){$0+$1.amount})
    }
    public func canEdit(_ doc:Document)->Bool {
        !doc.isArchived && !allocations.contains{$0.document==doc.id} && !documents.contains{$0.original==doc.id}
    }
    public func candidates(for doc:Document,in report:SharedReport)->[SharedReport.Transaction]{
        guard version==report.revision,!doc.isArchived,!doc.closed,!doc.problem else{return []}
        let existing=Set(links(for:doc.id).map(\.transaction))
        let linked=Dictionary(grouping:allocations,by:\.transaction)
        let count=doc.remaining
        let available=report.body.entries.compactMap { row -> (SharedReport.Transaction,Int,Int)? in
            guard row.status=="booked",row.date<=version.day,row.currency==doc.currency,
                  !existing.contains(row.id),!row.reasons.contains(where:{["provider_status_changed","id_conflict"].contains($0)}),
                  (doc.amount>0 ? row.kind=="purchase" && row.amount<0 : row.kind=="refund" && row.amount>0)
            else{return nil}
            let links=linked[row.id] ?? []
            guard links.allSatisfy(\.valid) else{return nil}
            let left=abs(row.amount)-links.reduce(0){$0+$1.amount}
            guard left>0 else{return nil}
            let same=row.date.prefix(7)==doc.date.prefix(7)
            return (row, left==count ? 0:1, row.date==doc.date ? 0 : same ? 1:2)
        }
        return available.sorted{a,b in
            if a.1 != b.1{return a.1<b.1}
            if a.2 != b.2{return a.2<b.2}
            return a.0.date==b.0.date ? a.0.id<b.0.id : a.0.date>b.0.date
        }.map{$0.0}
    }
    public func checked(against report:SharedReport)throws->Self {
        guard version==report.revision else{throw SharedIssue.conflict}
        func validID(_ s:String)->Bool{s.utf8.count==16 && s.utf8.allSatisfy{(48...57).contains($0)||(97...102).contains($0)}}
        func plain(_ s:String)->Bool{s.utf8.count<=380 && !s.unicodeScalars.contains{$0.properties.isBidiControl||CharacterSet.controlCharacters.contains($0)}}
        let summary=report.body.receipts
        let active=documents.filter{!$0.isArchived}
        let ok=allocations.filter(\.valid)
        guard documents.count<=4000,allocations.count<=24000,Set(documents.map(\.id)).count==documents.count,
              Set(allocations.map(\.id)).count==allocations.count,
              totals==summary,totals.documents==active.count,totals.allocations==ok.count,
              totals.invalid==allocations.count-ok.count,totals.open==active.filter({!$0.closed}).count,
              totals.candidates>=0,totals.candidates<=totals.open
        else{throw SharedIssue.inconsistent}
        let tx=Dictionary(uniqueKeysWithValues:report.body.entries.map{($0.id,$0)})
        let docs=Dictionary(uniqueKeysWithValues:documents.map{($0.id,$0)})
        var files=Set<String>(),sum=[String:Int](),perRow=[String:Int](),bad=Set<String>()
        for a in allocations {
            guard validID(a.document),validID(a.transaction),(1...999_999_999_999_999).contains(a.amount) else{throw SharedIssue.inconsistent}
            if !a.valid {bad.insert(a.document); continue}
            guard let d=docs[a.document],!d.isArchived,let r=tx[a.transaction],r.currency==d.currency,r.status=="booked",
                  d.amount>0 ? r.kind=="purchase" && r.amount<0 : r.kind=="refund" && r.amount>0,
                  (sum[a.document] ?? 0)<=999_999_999_999_999-a.amount,
                  (perRow[a.transaction] ?? 0)<=abs(r.amount)-a.amount else{throw SharedIssue.inconsistent}
            sum[a.document,default:0]+=a.amount
            perRow[a.transaction,default:0]+=a.amount
        }
        for d in documents {
            guard validID(d.id),!d.seller.isEmpty,plain(d.seller),plain(d.reference ?? ""),
                  (try? Importer.day(d.date))==d.date,d.date<=version.day,Importer.currencies.contains(d.currency),
                  (-999_999_999_999_999...999_999_999_999_999).contains(d.amount),d.amount != 0,
                  (0...abs(d.amount)).contains(d.allocated),d.allocated==(sum[d.id] ?? 0),d.problem==bad.contains(d.id),
                  d.files.count<=6,d.files.allSatisfy({ f in
                    UUID(uuidString:f.id) != nil && files.insert(f.id).inserted &&
                    ReceiptAttachment.formats.contains(f.type) && (12...ReceiptAttachment.limit).contains(f.size)
                  }) else{throw SharedIssue.inconsistent}
            if let original=d.original {
                guard d.amount<0,let parent=docs[original],parent.currency==d.currency,parent.amount>0,
                    parent.date<=d.date else{throw SharedIssue.inconsistent}
            }
        }
        return self
    }
}

public struct ReceiptAttachment:Sendable,Encodable {
    public static let limit=2_097_152
    public static let formats=["application/pdf","image/jpeg","image/png"]
    public let type,hash:String
    let content:String
    public var size:Int{content.utf8.count/4*3-(content.hasSuffix("==") ? 2:content.hasSuffix("=") ? 1:0)}
    public var suffix:String{switch type{case "application/pdf":"pdf";case "image/jpeg":"jpg";default:"png"}}
    enum CodingKeys:String,CodingKey {case type,hash}
    public init(bytes:Data)throws{
        guard (12...Self.limit).contains(bytes.count) else{throw SharedIssue.input}
        if bytes.starts(with:Data("%PDF-".utf8)),
           let range=bytes.suffix(1024).range(of:Data("%%EOF".utf8),options:.backwards),
           bytes[range.upperBound...].allSatisfy({[0,9,10,13,32].contains($0)}) {type=Self.formats[0]}
        else if bytes.starts(with:[0xff,0xd8,0xff]),bytes.suffix(2).elementsEqual([0xff,0xd9]) {type=Self.formats[1]}
        else if bytes.starts(with:[137,80,78,71,13,10,26,10]),bytes.suffix(8).prefix(4).elementsEqual("IEND".utf8){type=Self.formats[2]}
        else {throw SharedIssue.input}
        content=bytes.base64EncodedString()
        hash=Data(SHA256.hash(data:Data(content.utf8))).wireHex
    }
}
public struct ReceiptEdit:Encodable,Sendable {
    struct Action:Encodable,Sendable {
        let op:String
        var document,id,date,currency,seller,reference,original,transaction:String?
        var archived:Bool?
        var amount:Int?
        struct Allocation:Encodable,Sendable {let transaction:String,amount:Int}
        var allocation:Allocation?
    }
    let op="receipt"
    let item:Action
    let attachment:ReceiptAttachment?
    public static func create(id:String?=nil,date:String,currency:String,seller:String,amount:Int,reference:String?=nil,
        original:String?=nil,attachment:ReceiptAttachment?=nil,transaction:String?=nil)->Self {
        var action=Action(op:"document",id:id,date:date,currency:currency,seller:seller,
                          reference:reference,original:original,amount:amount)
        if let transaction,amount != Int.min {action.allocation = .init(transaction:transaction,amount:abs(amount))}
        return .init(item:action,attachment:attachment)
    }
    public static func archive(_ id:String,archived:Bool)->Self {
        .init(item:.init(op:"archive",document:id,archived:archived),attachment:nil)
    }
    public static func assign(_ id:String,to row:String,amount:Int)->Self {
        .init(item:.init(op:"link",document:id,transaction:row,amount:amount),attachment:nil)
    }
    public static func unlink(_ id:String,from row:String)->Self {
        .init(item:.init(op:"unlink",document:id,transaction:row),attachment:nil)
    }
    public static func append(_ id:String,file:ReceiptAttachment)->Self {
        .init(item:.init(op:"file",document:id),attachment:file)
    }
}
