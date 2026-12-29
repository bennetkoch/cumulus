import Foundation

extension SharedReport {
    /// A fixed vocabulary for the optional local MCP rollup. Original categories
    /// always remain visible in the journal. A merchant never instructs an agent.
    public static func bucket(_ category:String) -> Cluster {
        switch Cluster.normalized(category) {
        case "groceries","lebensmittel","supermarkt": .groceries
        case "transport","transit","öpnv bahn","opnv bahn": .transit
        case "takeaway","lieferdienste","food delivery","lieferdienst": .takeaway
        case "dining","essen gehen","restaurants","restaurants cafes": .dining
        case "coffee","cafes","kaffee": .coffee
        case "shopping","einkaufen": .shopping
        case "taxi","taxifahrten","rideshare": .taxi
        case "digital","digital subscriptions","digitale dienste": .digital
        case "sport","fitness": .sport
        case "travel","reisen": .travel
        case "housing","wohnen","rent","miete": .home
        case "bills","vertrage","telecom","insurance","versicherungen": .bills
        default: .other
        }
    }
    public static func emptyBook()->Book {
        Book(origin:.workspace,currency:"EUR",rows:[],duplicates:0,lastMonth:Book.previousMonth)
    }
    public func analysis(_ unit:String) -> Book {
        let selected=body.entries.filter{$0.currency==unit}
        let rows=selected.map { t -> Entry in
            let kind:Movement
            switch (t.status,t.kind){
            case ("pending",_):kind = .pending
            case ("review",_):kind = .review
            case ("booked","income"):kind = .income
            case ("booked","purchase"):kind = .purchase
            case ("booked","refund"):kind = .refund
            default:kind = .transfer
            }
            return Entry(id:t.id,date:t.date,amount:t.amount,merchant:t.merchant,
                         category:t.isExpense ? Self.bucket(t.label) : .other,kind:kind,resolvable:false)
        }
        var book=Book(origin:.workspace,currency:unit,rows:rows,duplicates:0,lastMonth:Book.shift(month,-1))
        let accounts=Set(body.accounts.filter{$0.currency==unit}.map(\.id))
        let grouped=Dictionary(grouping:selected.filter{$0.status=="booked"}){String($0.date.prefix(7))}
        let present=book.months.map{Set((grouped[$0] ?? []).map(\.account)).count}
        book.accountCount=accounts.count
        book.observedAccounts=present
        book.missingAccountMonths=accounts.count*6-present.reduce(0,+)
        return book
    }
    public static func cents(_ value:String)->Int? {
        let clean=value.trimmingCharacters(in:.whitespaces).replacingOccurrences(of:",",with:".")
        guard clean.utf8.count<16,clean.range(of:#"^[0-9]{1,10}(?:\.[0-9]{1,2})?\z"#,options:.regularExpression) != nil else{return nil}
        let parts=clean.split(separator:".")
        guard let n=Int(parts[0]) else{return nil}
        return n*100+(parts.count==2 ? Int((String(parts[1])+"0").prefix(2)) ?? 0 : 0)
    }
    public static func decimal(_ n:Int)->String {
        let rest=n.magnitude%100
        return (n<0 ? "−":"")+String(n.magnitude/100)+","+(rest<10 ? "0":"")+String(rest)
    }
    public static func euro(_ n:Int,unit:String)->String {
        let chunks=String(n.magnitude/100).reversed().enumerated().map{i,d in (i>0 && i%3==0 ? "." : "")+String(d)}
        return (n<0 ? "−":"")+String(chunks.joined().reversed())+decimal(n).suffix(3)+"\u{a0}"+(unit=="EUR" ? "€":unit)
    }
    public static func categoryName(_ label:String)->String {
        let labels=["Groceries":"Lebensmittel","Uncategorized":"Ohne Kategorie","Transport":"Mobilität","Entertainment":"Unterhaltung","Health & personal care":"Gesundheit & Pflege","Telecom":"Telefon & Internet","Travel":"Reisen","Income":"Einkommen","Salary":"Gehalt","Other":"Sonstiges","Housing":"Wohnen","Dining":"Essen gehen","Restaurants":"Restaurants","Coffee":"Cafés","Food delivery":"Lieferdienste","Clothing":"Kleidung","Loan disbursement":"Kreditauszahlung","Transfer":"Umbuchung","Insurance":"Versicherungen"]
        return labels[label] ?? label
    }
}

