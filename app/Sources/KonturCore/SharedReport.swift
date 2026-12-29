import Foundation
import CryptoKit

/// The owner's cloud revision is authoritative. Nothing in a shared report can
/// be opened as a bank session, installed as a vault or used to initiate payment.
public struct SharedReport: Sendable {
    public struct Revision: Codable, Equatable, Sendable {
        public let seq, base, edition: Int
        public let day: String
    }
    public struct Account: Decodable, Identifiable, Sendable {
        public let account, currency, kind: String
        public let linked, review, duplicate: Bool
        public let custom:Bool?
        public let provider, product, name, icon, color, asOf, basis, checked, expires: String?
        public let balance: Int?
        public var id: String { account }
        public var title: String { name ?? account }
        public var booked: Bool { linked && !duplicate && !review && (basis == "CLBD" || basis == "ITBD") && balance != nil }
    }
    public struct Transaction: Decodable, Sendable, Identifiable {
        public let id, account, currency, date, kind, status, merchant, category: String
        public let amount: Int
        public let changed, editable, evidence: Bool
        public let reasons: [String]
        public var label: String { category.isEmpty ? "Uncategorized" : category }
        public var isExpense: Bool { status == "booked" && (kind == "purchase" || kind == "refund") }
    }
    public struct Month: Decodable, Sendable {
        public let booked, income, spending: Int
        public let categories: [String:Int]
    }
    public struct Budget: Codable, Sendable {
        public let currency, category: String
        public let limit: Int
        public let month: String?
        public let carry_in: Int?
        public let carry_confirmed: Bool?
        public init(currency:String,category:String,limit:Int,month:String?=nil,keeping old:Budget?=nil){
            self.currency=currency;self.category=category;self.limit=limit;self.month=month
            carry_in=old?.carry_in;carry_confirmed=old?.carry_confirmed
        }
    }
    public struct Saving: Codable, Sendable {
        public let currency, name, due, as_of:String
        public let target, saved:Int
        public init(currency:String,name:String,due:String,asOf:String,target:Int,saved:Int){
            self.currency=currency;self.name=name;self.due=due;self.as_of=asOf;self.target=target;self.saved=saved
        }
    }
    public struct Schedule: Decodable, Sendable {
        public let name, account, kind, frequency, next:String
        public let amount:Int
        public let end:String?
    }
    public struct Planning: Decodable, Sendable {
        public let budgets:[Budget], goals:[Saving], recurring:[Schedule]
    }
    public struct Limit: Decodable, Sendable {
        public let currency, category:String
        public let limit, spent,remaining:Int
    }
    public struct Projection: Decodable, Sendable {
        public let through:String
        public let opening,closing,low:Int?
        public let inflows,outflows:Int
    }
    public struct Figures: Decodable, Sendable {
        public let months:[String:Month]
        public let pending,review:Int
        public let total_debt, liquid:Int?
        public let budgets:[Limit]
        public let forecast:[String:Projection]
    }
    public struct Summary: Decodable, Sendable {
        public let currencies:[String:Figures]
        public let as_of:String
        public let warnings:[String]
    }
    public struct Note: Decodable, Sendable {
        public struct Loan: Decodable, Sendable {
            public struct Payment: Decodable,Sendable { public let due:String; public let net:Int }
            public let rate_bps:Int
            public let payouts:[Payment]
            public let unknown_from:String?
        }
        public let label, source, kind, currency, end, reason:String
        public let account:String?
        public let amount:Int?
        public let loan_display:Loan?
    }
    public struct Asset: Decodable, Identifiable, Sendable {
        public let id,name,currency,as_of,kind:String
        public let icon,color:String?
        public let amount:Int
    }
    public struct Receipts: Decodable,Sendable,Equatable {
        public let documents,allocations,invalid,candidates,open:Int
    }
    public struct Expected: Decodable,Sendable { public let entries,accounts,linked,consents,duplicates:Int }
    public struct Payload: Decodable,Sendable {
        public let schema:Int
        public let version:Revision
        public let generated:String
        public let expected:Expected
        public let accounts:[Account]
        public let entries:[Transaction]
        public let summary:Summary
        public let assets:[Asset]
        public let evidence:[Note]
        public let plan:Planning
        public let paused:Bool
        public let receipts:Receipts
    }
    public let body: Payload
    public let verified: Handoff
    public var revision:Revision { body.version }
    public var month:String { String(revision.day.prefix(7)) }
    public var units:[String] { verified.units }
    public static func timestamp(_ string:String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return f.date(from:string) ?? ISO8601DateFormatter().date(from:string)
    }
    public init(_ source:Payload, now:Date=Date()) throws {
        let v=source.version, e=source.expected
        guard source.schema==1, (1...9_007_199_254_740_991).contains(v.base), (1...9_007_199_254_740_991).contains(v.seq),
              (0...9_007_199_254_740_991).contains(v.edition), source.summary.as_of==v.day,
              let stamp=Self.timestamp(source.generated),abs(stamp.timeIntervalSince(now))<=180,
              e.duplicates==0,e.entries<=12000,e.accounts<=128, e.entries==source.entries.count,e.accounts==source.accounts.count,
              e.linked==source.accounts.filter(\.linked).count, source.assets.count<=64, source.evidence.count<=1024,
              Set(source.assets.map(\.id)).count==source.assets.count,
              Set(source.summary.currencies.keys)==Set(source.accounts.map(\.currency))
        else {throw SharedIssue.inconsistent}
        func clean(_ name:String,_ length:Int=300)->Bool {
            name.utf8.count<=length && !name.unicodeScalars.contains{$0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)}
        }
        func amount(_ n:Int?)->Bool { n.map{(-999_999_999_999_999...999_999_999_999_999).contains($0)} ?? true }
        guard source.accounts.allSatisfy({ a in
            clean(a.name ?? "") && !a.duplicate && amount(a.balance) &&
            (a.balance==nil || (a.asOf != nil && (a.linked ? a.booked : a.basis=="reference")))
        }), source.assets.allSatisfy({clean($0.name) && amount($0.amount) && $0.amount>=0}),
           source.plan.goals.allSatisfy({clean($0.name) && amount($0.target) && $0.target>0 && amount($0.saved) && $0.saved>=0}),
           source.plan.budgets.allSatisfy({clean($0.category) && amount($0.limit) && $0.limit>=0 && amount($0.carry_in)}),
           source.plan.recurring.allSatisfy({clean($0.name) && amount($0.amount)}),
           source.evidence.allSatisfy({clean($0.label) && amount($0.amount) && ($0.loan_display?.payouts.allSatisfy{ amount($0.net) && $0.net>=0 } ?? true)})
        else{throw SharedIssue.inconsistent}
        let accounts=source.accounts.map{Handoff.Input.SourceAccount(alias:$0.account,unit:$0.currency,linked:$0.linked)}
        let rows=try source.entries.map{t -> Handoff.Input.Record in
            guard !t.id.isEmpty, clean(t.id,128), clean(t.merchant,1024), clean(t.category),
              !(t.status=="pending" && t.editable), t.status != "booked" || t.amount != 0
            else {throw SharedIssue.inconsistent}
            let key=SHA256.hash(data:Data(t.id.utf8)).map{String(format:"%02x",$0)}.joined()
            return .init(account:t.account,unit:t.currency,date:t.date,key:key,status:t.status,kind:t.kind,
                         category:t.isExpense ? t.label : "",amount:t.amount)
        }
        var periods=[Handoff.Period]()
        for (unit,x) in source.summary.currencies {
            let own=source.entries.filter{$0.currency==unit}
            guard x.pending==own.filter({$0.status=="pending"}).count,
                  x.review==own.filter({$0.status=="review"}).count,
                  x.months[String(v.day.prefix(7))] != nil,
                  x.budgets.allSatisfy({amount($0.limit)&&amount($0.spent)&&amount($0.remaining) && $0.limit-$0.spent==$0.remaining}),
                  amount(x.liquid),amount(x.total_debt),x.forecast.values.allSatisfy({amount($0.closing)&&amount($0.opening)&&amount($0.inflows)&&amount($0.outflows)})
                  else { throw SharedIssue.inconsistent }
            for (month,m) in x.months {
                periods.append(.init(unit:unit, month:month,booked:m.booked,income:m.income,spending:m.spending,categories:m.categories))
            }
        }
        let normalized=ISO8601DateFormatter().string(from:stamp)
        let packet=Handoff.Input(version:1,expectedAccounts:e.accounts,expectedRows:e.entries,expectedLinked:e.linked,
            consents:e.consents,warnings:source.summary.warnings.count,observed:v.day,stamp:normalized,
            accounts:accounts,rows:rows,periods:periods)
        self.verified=try Handoff(JSONEncoder().encode(packet))
        self.body=source
    }
    public func budgetIndex(unit:String,category:String,month:String?) -> Int? {
        let label=category.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return body.plan.budgets.firstIndex {
            $0.currency==unit && $0.month==month && $0.category.lowercased()==label
        }
    }
    public func account(_ alias:String)->Account? { body.accounts.first{$0.account==alias} }
    public func transactions(unit:String)->[Transaction]{
        body.entries.filter{$0.currency==unit}.sorted{a,b in a.date==b.date ? a.id<b.id : a.date>b.date}
    }
}

public enum SharedIssue: Error,Equatable,Sendable {
    case configuration, locked, expired, unavailable, conflict, input, inconsistent, unconfirmed
}
