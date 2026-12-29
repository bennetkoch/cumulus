import Foundation

/// Owner-only settings. Never included in the local aggregate companion or bank feeds.
public struct AgentScope:Codable,Sendable,Equatable {
    public var accounts,tools,assets:[String]
    public var names,receipts,debts:Bool
    public init(accounts:[String]=[],tools:[String]=["get_accounts","get_data_quality"],
                names:Bool=false,receipts:Bool=false,debts:Bool=false,assets:[String]=[]){
        self.assets=assets
        self.accounts=accounts;self.tools=tools;self.names=names;self.receipts=receipts;self.debts=debts
    }
}
public struct AgentControl:Decodable,Sendable {
    public struct Profile:Decodable,Sendable,Identifiable {
        public let id,name,until,status,changed,fingerprint:String
        public let active,names,receipts,debts:Bool
        public let accounts,tools:[String]
        public let assets:[String]?
        public var scope:AgentScope { .init(accounts:accounts,tools:tools,names:names,receipts:receipts,debts:debts,assets:assets ?? []) }
    }
    public struct Source:Decodable,Sendable,Identifiable {
        public let account,currency,kind:String
        public let name,checked,expires,basis:String?
        public let linked:Bool
        public let flags:[String]
        public let frequency:Int?
        public let rows,pending,review:Int
        public var id:String{account}
        public var needsReview:Bool{review>0 || !flags.isEmpty}
    }
    public struct Tool:Decodable,Sendable,Identifiable {
        public let name,title:String
        public var id:String{name}
    }
    public struct Rule:Codable,Sendable {
        public let category:String
        public let contains,exact,account,kind:String?
        public let min_amount,max_amount:Int?
        public init(category:String,contains:String?=nil,exact:String?=nil,account:String?=nil,
                    kind:String?=nil,min:Int?=nil,max:Int?=nil){
            self.category=category;self.contains=contains;self.exact=exact;self.account=account
            self.kind=kind;min_amount=min;max_amount=max
        }
    }
    public struct Processing:Decodable,Sendable {
        public let paused:Bool
        public let rules:[Rule]
        public let recurring,conflicts,receipts:Int
    }
    public struct Auxiliary:Decodable,Sendable,Identifiable {
        public let id:String
        public let enabled,issue:Bool
        public let checked:String?
        public let frequency:Int
    }
    public struct Event:Decodable,Sendable {
        public let id:String?
        public let operation,at:String
        public let allowed:Bool
    }
    public let schema:Int
    public let version:SharedReport.Revision
    public let generated:String
    public let profiles:[Profile]
    public let sources:[Source]
    public let catalog:[Tool]
    public let master,hosted:Bool
    public let legacyTools:[String]
    public let auxiliary:[Auxiliary]
    public let processing:Processing
    public let activity:[Event]
    public static let tools=["get_accounts","get_balances","get_transactions","get_cashflow","get_recurring_expenses",
        "get_subscriptions","get_net_worth","get_debts","get_receipts","get_data_quality","simulate_cashflow","compare_periods"]
    public static func validID(_ s:String)->Bool {
        s.utf8.count==32 && s.allSatisfy{"0123456789abcdef".contains($0)}
    }
    public static func signedMinor(_ value:String)->Int? {
        let s=value.trimmingCharacters(in:.whitespaces)
        guard s.range(of:#"^[−+-]?[0-9]{1,13}(?:[.,][0-9]{1,2})?\z"#,options:.regularExpression) != nil else{return nil}
        let parts=s.drop(while:{"−+-".contains($0)}).split(whereSeparator:{".,".contains($0)})
        guard let whole=Int(parts[0]) else{return nil}
        let fraction=parts.count==2 ? (Int((String(parts[1])+"0").prefix(2)) ?? 0):0
        return (s.hasPrefix("-") || s.hasPrefix("−") ? -1:1)*(whole*100+fraction)
    }
    public func checked(against r:SharedReport)throws->Self {
        guard version==r.revision else{throw SharedIssue.conflict}
        guard schema==1,profiles.count<=24,activity.count<=80,Set(profiles.map(\.id)).count==profiles.count,
              Set(catalog.map(\.name))==Set(Self.tools),catalog.count==Self.tools.count,
              Set(sources.map(\.account))==Set(r.body.accounts.map(\.account)),sources.count==r.body.accounts.count,
              sources.allSatisfy({s in
                r.account(s.account)?.currency==s.currency && r.account(s.account)?.kind==s.kind &&
                (s.frequency.map{s.linked && [0,6,12,24].contains($0)} ?? !s.linked) && s.rows>=0 && s.review>=0 && s.pending>=0 &&
                s.rows<=12000 && s.review<=s.rows && s.pending<=s.rows-s.review
              }),
              Set(auxiliary.map(\.id))==Set(["$mail","$paypal"]),auxiliary.count==2,
              auxiliary.allSatisfy({($0.id=="$mail" ? [0,24,48,72]:[0,6,12,24]).contains($0.frequency)}),
              activity.allSatisfy({ (["invalid","tools/list"]+Self.tools).contains($0.operation) && SharedReport.timestamp($0.at) != nil }),
              profiles.allSatisfy({ p in
                (p.id=="site" ? hosted:Self.validID(p.id)) && p.name.utf8.count<=180 &&
                p.fingerprint.range(of:#"^[0-9a-f]{64}\z"#,options:.regularExpression) != nil &&
                ["active","paused","changed","disabled","expired"].contains(p.status) &&
                !p.tools.isEmpty && Set(p.tools).isSubset(of:Self.tools) && p.tools.count==Set(p.tools).count &&
                !p.accounts.isEmpty && p.accounts.count==Set(p.accounts).count &&
                ((p.assets ?? []).isEmpty || p.tools.contains("get_net_worth")) &&
                (p.status != "active" || (p.assets ?? []).allSatisfy{key in r.body.assets.contains{$0.id==key}}) &&
                (p.receipts || !p.tools.contains("get_receipts")) && (p.debts || !p.tools.contains("get_debts")) &&
                (p.status != "active" || (p.active && p.until>=version.day && (p.id != "site" || master) &&
                    p.accounts.allSatisfy { r.account($0) != nil && (p.debts || r.account($0)?.kind != "loan") }))
              }) else {throw SharedIssue.inconsistent}
        return self
    }
}

public enum AgentEdit:Encodable,Sendable {
    case grant(id:String,name:String,until:String,scope:AgentScope,publicKey:String?)
    case pause(String),resume(String),revoke(String)
    case interval(String,Int)
    case automatic(Bool)
    case master(Bool)
    case prepareLegacy
    case rule(Int,AgentControl.Rule)
    case removeRule(Int)
    case moveRule(Int,Int)
    enum Field:String,CodingKey {case op,task,id,name,until,scope,key,account,hours,paused,enabled,acceptFullScope,group,item,index,to}
    public func encode(to encoder:Encoder)throws{
        var c=encoder.container(keyedBy:Field.self)
        func task(_ t:String)throws{
            try c.encode("control",forKey:.op);try c.encode(t,forKey:.task)
        }
        func group(_ op:String,_ i:Int)throws{
            try c.encode(op,forKey:.op);try c.encode("rules",forKey:.group);try c.encode(i,forKey:.index)
        }
        switch self{
        case let .grant(id,name,until,scope,key):
            guard (id=="site" || AgentControl.validID(id)),!scope.tools.isEmpty,!scope.accounts.isEmpty,
                Set(scope.tools).isSubset(of:AgentControl.tools),Set(scope.tools).count==scope.tools.count,
                Set(scope.accounts).count==scope.accounts.count,scope.accounts.count<=50,!name.isEmpty,
                key.map({id != "site" && $0.range(of:#"^04[0-9a-f]{128}\z"#,options:.regularExpression) != nil}) ?? true,
                scope.assets.isEmpty || scope.tools.contains("get_net_worth"),
                scope.receipts || !scope.tools.contains("get_receipts"),
                scope.debts || !scope.tools.contains("get_debts")
            else{throw SharedIssue.input}
            try task("grant");try c.encode(id,forKey:.id);try c.encode(name,forKey:.name)
            try c.encode(until,forKey:.until);try c.encode(scope,forKey:.scope);try c.encodeIfPresent(key,forKey:.key)
        case .pause(let id):try task("pause");try c.encode(id,forKey:.id)
        case .resume(let id):try task("resume");try c.encode(id,forKey:.id)
        case .revoke(let id):try task("revoke");try c.encode(id,forKey:.id)
        case let .interval(account,hours):
            guard (account=="$mail" ? [0,24,48,72]:[0,6,12,24]).contains(hours) else{throw SharedIssue.input}
            try task("cadence");try c.encode(account,forKey:.account);try c.encode(hours,forKey:.hours)
        case .automatic(let enabled):try task("automation");try c.encode(!enabled,forKey:.paused)
        case .master(let enabled):try task("master");try c.encode(enabled,forKey:.enabled)
        case .prepareLegacy:try task("legacy");try c.encode(true,forKey:.acceptFullScope)
        case let .rule(i,r):try group("put",i);try c.encode(r,forKey:.item)
        case .removeRule(let i):try group("remove",i)
        case .moveRule(let i,let to):try group("move",i);try c.encode(to,forKey:.to)
        }
    }
}

public struct AgentPreview:Encodable,Sendable {
    public enum Argument:Encodable,Sendable {
        case text(String), number(Int)
        public func encode(to encoder:Encoder)throws{
            var c=encoder.singleValueContainer()
            switch self{case .text(let s):try c.encode(s);case .number(let n):try c.encode(n)}
        }
    }
    let name:String
    let version:SharedReport.Revision
    let id:String?
    let scope:AgentScope?
    let args:[String:Argument]
    public init(name:String,version:SharedReport.Revision,id:String?=nil,scope:AgentScope?=nil,args:[String:Argument]=[:])throws{
        guard (id==nil) != (scope==nil),AgentControl.tools.contains(name),
              id.map({$0=="site" || AgentControl.validID($0)}) ?? true,
              scope.map({!$0.accounts.isEmpty && $0.tools.contains(name) && ($0.debts || name != "get_debts") &&
                ($0.receipts || name != "get_receipts") && ($0.names || args["merchant"] == nil)}) ?? true
        else {throw SharedIssue.input}
        self.id=id;self.name=name;self.scope=scope;self.args=args;self.version=version
    }
}
