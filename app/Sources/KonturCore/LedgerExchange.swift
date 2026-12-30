import Foundation

/// Explicit owner changes. These never travel on the reader endpoint.
public enum InventoryChange:Encodable,Sendable {
    public struct Asset:Encodable,Sendable {
        public let id,name,kind,icon,color,currency,as_of:String
        public let amount:Int
        public init(id:String,name:String,kind:String,icon:String,color:String,currency:String,asOf:String,amount:Int) {
            self.id=id;self.name=name;self.kind=kind;self.icon=icon;self.color=color
            self.currency=currency;self.as_of=asOf;self.amount=amount
        }
    }
    case asset(Asset,Int)
    case removeAsset(String)
    case presentation(account:String,name:String,icon:String,color:String,position:Int)
    case account(alias:String,kind:String,currency:String)
    case reference(account:String,on:String,amount:Int,source:String)
    case entry(account:String,on:String,amount:Int,merchant:String,kind:String,category:String?)
    case batch(account:String,currency:String,items:[Statement.Item])
    private enum Key:String,CodingKey {case op,id,item,account,name,position,icon,color,currency,kind,amount,as_of,date,source,merchant,category,evidence,rows}
    public func encode(to encoder:Encoder)throws{
        var c=encoder.container(keyedBy:Key.self)
        func op(_ s:String)throws{try c.encode(s,forKey:.op)}
        switch self {
        case let .asset(item,pos):
            try op("asset");try c.encode(item.id,forKey:.id);try c.encode(pos,forKey:.position);try c.encode(item,forKey:.item)
        case let .removeAsset(id):
            try op("asset");try c.encode(id,forKey:.id);try c.encode(-1,forKey:.position)
        case let .presentation(account,name,icon,color,pos):
            try op("presentation");try c.encode(account,forKey:.account);try c.encode(name,forKey:.name)
            try c.encode(icon,forKey:.icon);try c.encode(color,forKey:.color);try c.encode(pos,forKey:.position)
        case let .account(alias,kind,currency):
            try op("account");try c.encode(alias,forKey:.account);try c.encode(kind,forKey:.kind);try c.encode(currency,forKey:.currency)
        case let .reference(account,on,n,source):
            try op("balance");try c.encode(account,forKey:.account);try c.encode(on,forKey:.as_of)
            try c.encode(n,forKey:.amount);try c.encode(source,forKey:.source)
        case let .entry(account,on,n,merchant,kind,category):
            try op("manual");try c.encode(account,forKey:.account);try c.encode(on,forKey:.date);try c.encode(n,forKey:.amount)
            try c.encode(merchant,forKey:.merchant);try c.encode(kind,forKey:.kind);try c.encodeIfPresent(category,forKey:.category)
        case let .batch(account,currency,items):
            guard (1...20).contains(items.count) else{throw SharedIssue.input}
            try op("export_rows");try c.encode(account,forKey:.account);try c.encode(currency,forKey:.currency)
            try c.encode(items,forKey:.rows);try c.encode(true,forKey:.evidence)
        }
    }
}

public enum Journal {
    public static func encode(_ entries:[SharedReport.Transaction],asOf:String,json:Bool,names:Bool,neutralAccounts:Bool=false)throws->Data {
        guard !entries.isEmpty else{throw SharedIssue.input}
        var aliases = [String: String]()
        let records:[Payload]=entries.map{t in
            if neutralAccounts && aliases[t.account] == nil { aliases[t.account] = "account_\(aliases.count + 1)" }
            var r:Payload=["date":t.date,"account":aliases[t.account] ?? t.account,"currency":t.currency,"amount_minor":t.amount,
                           "status":t.status,"kind":t.kind,"category":t.category]
            if names{r["merchant"]=t.merchant}
            return r
        }
        return try serialize(records, asOf: asOf, json: json, names: names)
    }

    /// Local journal transport only. A workspace must go through its scoped export.
    /// Account aliases are positional within this file, never stable identifiers.
    public static func localAccounts(_ notebook: Notebook, all: Bool) throws -> [Account] {
        guard !notebook.portfolio.accounts.contains(where: { $0.book.origin == .workspace })
        else { throw SharedIssue.input }
        let selected = all ? notebook.portfolio.accounts
            : notebook.scoped.selected(notebook.currency, account: notebook.account)
        guard !selected.isEmpty else { throw SharedIssue.input }
        return selected
    }

    public static func encodeLocal(_ notebook: Notebook, all: Bool = false, asOf: String,
                                   json: Bool = true, names: Bool = false) throws -> Data {
        let selected = try localAccounts(notebook, all: all)
        return try journalRows(selected, asOf: asOf, json: json, names: names)
    }

    /// The personal device UI must opt into one account. It never uses the
    /// reader's delegated access or puts identity, merchant names or notes
    /// in this file. Amounts and dates still need a plaintext warning.
    static func personal(_ document: CumulusDocument, account id: UUID, asOf: String) throws -> Data {
        _ = try document.validated()
        guard try Importer.day(asOf) == asOf,
            let selected = document.notebook.scoped.accounts.first(where: { $0.id == id }),
            !selected.book.rows.isEmpty
        else { throw SharedIssue.input }
        return try journalRows([selected], asOf: asOf, json: true, names: false)
    }

    private static func journalRows(_ selected: [Account], asOf: String, json: Bool, names: Bool) throws -> Data {
        var records = [Payload]()
        for (index, account) in selected.enumerated() {
            let alias = "account_\(index + 1)"
            for entry in account.resolved {
                let excluded = entry.kind == .pending || entry.kind == .review
                var row: Payload = [
                    "date": entry.date, "account": alias, "currency": account.book.currency,
                    "amount_minor": entry.amount, "category": entry.category.id,
                    "status": excluded ? entry.kind.rawValue : "booked",
                    "kind": excluded ? "other" : entry.kind.rawValue,
                ]
                if names { row["merchant"] = entry.merchant }
                records.append(row)
            }
        }
        return try serialize(records, asOf: asOf, json: json, names: names)
    }

    private static func serialize(_ records: [Payload], asOf: String, json: Bool, names: Bool) throws -> Data {
        guard !records.isEmpty else { throw SharedIssue.input }
        let fields=["date","account","currency","amount_minor","status","kind","category"]+(names ? ["merchant"]:[])
        if json {
            let value:Payload=["schema":"kontur.journal.v1","as_of":asOf,"rows":records]
            return try JSONSerialization.data(withJSONObject:value,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])+Data([10])
        }
        func quote(_ label:String)->String{
            let text=label.replacingOccurrences(of:#"[\p{C}\p{Zl}\p{Zp}]"#,with:" ",options:.regularExpression)
            let folded=text.precomposedStringWithCompatibilityMapping.trimmingCharacters(in:.whitespacesAndNewlines)
            let prefix=folded.first.map{"=+-@".contains($0)}==true ? "'" : ""
            return "\""+prefix+text.replacingOccurrences(of:"\"",with:"\"\"")+"\""
        }
        var csv="\u{FEFF}"+fields.joined(separator:";")+"\r\n"
        for row in records {
            let values=fields.map{k in k=="amount_minor" ? String(row[k] as! Int):quote(row[k] as! String)}
            csv+=values.joined(separator:";")+"\r\n"
        }
        return Data(csv.utf8)
    }
}

/// Purely local matching. Original documents, identifiers and excluded rows
/// cannot enter the request. Only explicit selections can become review rows.
public struct Statement:Sendable {
    public struct Item:Codable,Sendable,Equatable {
        public let date,merchant:String
        public let amount:Int
    }
    public struct Comparison:Identifiable,Sendable {
        public let id:Int
        public let item:Item
        public let outcome:Match
    }
    public enum Match:String,Sendable {
        case pending="Offen",near="Ähnlicher Betrag",matched="Treffer",different="Abweichung",new="Neu",bank="Nur im Auszug",review="Zu prüfen"
    }
    public let account,currency:String
    public let linked:Bool
    public let rows:[Comparison]
    public static let maxBytes=2*1024*1024
    public var candidates:[Comparison]{rows.filter{$0.outcome == .new}}
    private static func number(_ s:String)throws->Int{
        guard s.range(of:#"^-?[1-9][0-9]{0,13}\z"#,options:.regularExpression) != nil,let n=Int(s) else {throw SharedIssue.input}
        return n
    }
    private static func ordinal(_ s:String)throws->Int{
        guard s.range(of:#"^20[0-9]{2}-[0-9]{2}-[0-9]{2}\z"#,options:.regularExpression) != nil,
            let y=Int(s.prefix(4)),let m=Int(s.dropFirst(5).prefix(2)),let d=Int(s.suffix(2)) else{throw SharedIssue.input}
        var cal=Calendar(identifier:.gregorian);cal.timeZone=TimeZone(secondsFromGMT:0)!
        guard let stamp=cal.date(from:DateComponents(year:y,month:m,day:d)),
              cal.component(.month,from:stamp)==m,cal.component(.day,from:stamp)==d else{throw SharedIssue.input}
        return Int(stamp.timeIntervalSince1970/86400)
    }
    public init(_ data:Data,report:SharedReport)throws{
        guard (1...Self.maxBytes).contains(data.count),let text=String(data:data,encoding:.utf8),
            let doc=try JSONSerialization.jsonObject(with:data) as? Payload,
            Set(doc.keys)==["schema","account","currency","rows"],doc["schema"] as? String=="kontur.statement.v1",
            let key=doc["account"] as? String,let source=report.account(key),
            key.range(of:#"^[a-z][a-z0-9_-]{1,47}\z"#,options:.regularExpression) != nil,
            key.range(of:#"[0-9]{5}"#,options:.regularExpression)==nil,
            let unit=doc["currency"] as? String,source.currency==unit,
            let input=doc["rows"] as? [[String:String]],(1...3000).contains(input.count)
        else{throw SharedIssue.input}
        // A repeated object key must not silently replace the first value.
        let strings=try NSRegularExpression(pattern:#""(?:[^"\\]|\\.)*"(\s*:)?"#)
        var keys=0
        strings.enumerateMatches(in:text,range:NSRange(text.startIndex...,in:text)){match,_,_ in
            if let match,match.range(at:1).location != NSNotFound{keys+=1}
        }
        guard keys==4+4*input.count else{throw SharedIssue.input}
        let protect=#"[\p{C}\p{Zl}\p{Zp}<>@]|^\s*[=+\-@]|(?:[0-9][ -]?){6,}|(?:https?:|www\.)|\b(?:pin|passwort|password|tan|secret|iban|token)\b"#
        let expression=try NSRegularExpression(pattern:protect,options:.caseInsensitive)
        var normalized:[(Item,Int,Bool)]=[]
        var counts=[Int:[Int:Int]]()
        for value in input{
            guard value.count==4,let date=value["date"],let merchant=value["merchant"],let status=value["status"],
                let amount=value["amount_minor"],["booked","review","pending"].contains(status),
                !merchant.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,merchant.utf16.count<=90 else{throw SharedIssue.input}
            let label=merchant.precomposedStringWithCompatibilityMapping
            guard label.utf16.count<=90,expression.firstMatch(in:label,range:NSRange(label.startIndex...,in:label))==nil else{
                throw SharedIssue.input
            }
            let n=try Self.number(amount),idx=try Self.ordinal(date)
            let item=Item(date:date,merchant:label.trimmingCharacters(in:.whitespaces),amount:n)
            counts[n,default:[:]][idx,default:0]+=1
            normalized.append((item,idx,status=="booked" && date<=report.revision.day))
        }
        var book=[Int:[Int:[SharedReport.Transaction]]]()
        for t in report.body.entries where t.account==key{
            let day=try Self.ordinal(t.date)
            book[t.amount,default:[:]][day,default:[]].append(t)
        }
        var checked=[Comparison]()
        for (i,part) in normalized.enumerated(){
            let (item,d,posted)=part,n=item.amount
            let same=book[n]?[d] ?? []
            let range=(d-4)...(d+4)
            let duplicate=range.reduce(0){$0+(counts[n]?[$1] ?? 0)}>1
            let opposite=range.contains{book[-n]?[$0] != nil || counts[-n]?[$0] != nil}
            let near=range.contains{book[n]?[$0] != nil}
            let state:Match
            if !posted{state = .pending}
            else if duplicate || same.count>1{state = .review}
            else if let found=same.first{
                if found.status != "booked"{state = .review}
                else{state=found.merchant.localizedCaseInsensitiveCompare(item.merchant) == .orderedSame ? .matched:.different}
            }else if opposite{state = .review}
            else if near{state = .near}
            else{state=source.linked ? .bank:.new}
            checked.append(.init(id:i,item:item,outcome:state))
        }
        account=key;currency=unit;rows=checked;linked=source.linked
    }
    public func edit(selection:Set<Int>)throws->InventoryChange{
        let selected=candidates.filter{selection.contains($0.id)}.map(\.item)
        guard !linked,(1...20).contains(selected.count),selection.count==selected.count else{throw SharedIssue.input}
        let cmd=InventoryChange.batch(account:account,currency:currency,items:selected)
        guard try JSONEncoder().encode(cmd).count<=7600 else{throw SharedIssue.input}
        return cmd
    }
}
