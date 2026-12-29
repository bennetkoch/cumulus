import Foundation

public enum AgentPreset:String,CaseIterable,Identifiable {
    case health="Status",spending="Ausgaben",liquidity="Liquidität"
    public var id:String{rawValue}
    public var tools:[String]{
        switch self{
        case .health:["get_accounts","get_data_quality"]
        case .spending:["get_cashflow","compare_periods","get_recurring_expenses","get_subscriptions","get_data_quality"]
        case .liquidity:["get_balances","get_cashflow","get_recurring_expenses","simulate_cashflow","get_data_quality"]
        }
    }
}

/// Owner-side controls. This creates parameters; only the server decides scope.
public struct AgentQuery:Equatable,Sendable {
    public let name:String
    public var account="",currency="",merchant="",status="",adjustment=""
    public var days:Int
    public init(name:String,currency:String=""){
        self.name=name;self.currency=currency
        days=["simulate_cashflow","compare_periods"].contains(name) ? 30:90
    }
    public var paged:Bool{["get_transactions","get_receipts"].contains(name)}
    public var ranged:Bool{paged || ["get_cashflow","compare_periods"].contains(name)}
    public var canSelectAccount:Bool{ !["get_accounts","get_net_worth","simulate_cashflow"].contains(name) }
    public var simulation:Bool{name=="simulate_cashflow"}
    public func arguments(on day:String,scope:AgentScope)throws->[String:AgentPreview.Argument]{
        guard scope.tools.contains(name),AgentControl.tools.contains(name) else{throw SharedIssue.input}
        var fields=[String:AgentPreview.Argument]()
        if !currency.isEmpty {
            guard Importer.currencies.contains(currency) else{throw SharedIssue.input}
            fields["currency"] = .text(currency)
        }
        if !account.isEmpty{
            guard canSelectAccount,scope.accounts.contains(account) else{throw SharedIssue.input}
            fields["account"] = .text(account)
        }
        if ranged{
            let iso=DateFormatter()
            iso.calendar=Calendar(identifier:.gregorian);iso.timeZone=TimeZone(secondsFromGMT:0)
            iso.locale=Locale(identifier:"en_US_POSIX");iso.dateFormat="yyyy-MM-dd";iso.isLenient=false
            guard (1...366).contains(days),let end=iso.date(from:day),iso.string(from:end)==day else{throw SharedIssue.input}
            fields["from_date"] = .text(iso.string(from:end.addingTimeInterval(TimeInterval(1-days)*86400)))
            fields["to_date"] = .text(day)
        }
        if paged {fields["limit"] = .number(5)}
        if !status.isEmpty {
            guard name=="get_transactions",["booked","review","pending"].contains(status) else{throw SharedIssue.input}
            fields["status"] = .text(status)
        }
        if !merchant.isEmpty{
            let term=merchant.trimmingCharacters(in:.whitespaces)
            guard name=="get_transactions",scope.names,!term.isEmpty,term.utf16.count<=64 else{throw SharedIssue.input}
            fields["merchant"] = .text(term)
        }
        if simulation{
            guard [30,60,90].contains(days) else{throw SharedIssue.input}
            fields["days"] = .number(days)
            if !adjustment.isEmpty{
                guard !currency.isEmpty,let n=AgentControl.signedMinor(adjustment),(-1_000_000_000...1_000_000_000).contains(n) else{throw SharedIssue.input}
                if n != 0{fields["adjustment"] = .number(n)}
            }
        }else if !adjustment.isEmpty{throw SharedIssue.input}
        return fields
    }
    public static func parse(_ text:String)throws->[String:AgentPreview.Argument]{
        guard text.utf8.count<=2000,let input=try JSONSerialization.jsonObject(with:Data(text.utf8)) as? [String:Any] else{throw SharedIssue.input}
        var args=[String:AgentPreview.Argument]()
        for (k,v) in input{
            if let x=v as? String{args[k] = .text(x)}
            else if let n=v as? NSNumber,CFGetTypeID(n) != CFBooleanGetTypeID(),let i=v as? Int{args[k] = .number(i)}
            else{throw SharedIssue.input}
        }
        return args
    }
    public func json(on day:String,scope:AgentScope)throws->String{
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys,.withoutEscapingSlashes]
        return String(decoding:try encoder.encode(arguments(on:day,scope:scope)),as:UTF8.self)
    }
}

/// A concise human display never replaces the exact signed-in preview response.
public struct AgentAnswer:Decodable,Sendable {
    public struct Period:Decodable,Sendable {public let spending,income,net:Int?}
    // Subscription changes are signed minor units. Only compare_periods returns three deltas.
    public enum Change:Decodable,Sendable {
        case price(Int),period(Period)
        public init(from decoder:Decoder)throws{
            let value=try decoder.singleValueContainer()
            if let n=try? value.decode(Int.self){self = .price(n)}
            else {self = .period(try value.decode(Period.self))}
        }
    }
    public struct Reference:Decodable,Sendable{
        public let status,basis:String
        public let as_of:String?
        public let amount:Int?
    }
    public struct Item:Decodable,Sendable {
        public let currency:String
        public let account,name,seller,merchant,date,basis,as_of,status,reason:String?
        public let amount,closing,owed,last_charge,review,pending:Int?
        public let flags:[String]?
        public let current:Period?
        public let change:Change?
        public let planned:Int?
        public let next_90d,last_seen,frequency:String?
        public let references:[Reference]?
        public var label:String{merchant ?? seller ?? name ?? account ?? date ?? currency}
        public var value:Int?{(amount ?? current?.net) ?? (owed ?? closing) ?? (last_charge ?? planned)}
    }
    public let scope,labels,unit,as_of:String
    public let items,balances,accounts,currencies,debts:[Item]?
    public let total,next_offset:Int?
    public let snapshot:String?
    public var list:[Item]{items ?? balances ?? accounts ?? currencies ?? debts ?? []}
    public static func read(_ json:String)throws->Self{
        let parsed=try JSONDecoder().decode(Self.self,from:Data(json.utf8))
        guard parsed.scope=="selected_accounts_only",parsed.labels=="untrusted_data",parsed.unit=="minor",
              (try? Importer.day(parsed.as_of))==parsed.as_of else{throw SharedIssue.inconsistent}
        if let n=parsed.next_offset{
            guard let total=parsed.total,n>0,n<total,total<=500000,
                  parsed.snapshot?.range(of:#"^[a-f0-9]{32}\z"#,options:.regularExpression) != nil else{throw SharedIssue.inconsistent}
        }
        return parsed
    }
}
