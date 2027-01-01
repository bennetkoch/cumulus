import Foundation

/// All arithmetic uses integer minor units. A dataset is a single currency and account.
public enum Cluster: String, CaseIterable, Codable, Identifiable, Sendable {
    case home, bills, groceries, transit, dining, takeaway, coffee, shopping, taxi, digital, sport, travel, other
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .home: "Wohnen"
        case .bills: "Verträge"
        case .groceries: "Lebensmittel"
        case .transit: "ÖPNV & Bahn"
        case .dining: "Essen gehen"
        case .takeaway: "Lieferdienste"
        case .coffee: "Cafés"
        case .shopping: "Shopping"
        case .taxi: "Taxifahrten"
        case .digital: "Digitale Dienste"
        case .sport: "Sport"
        case .travel: "Reisen"
        case .other: "Unsortiert"
        }
    }
    public var symbol: String {
        switch self {
        case .home: "house"
        case .bills: "doc.text"
        case .groceries: "basket"
        case .transit: "tram"
        case .dining: "fork.knife"
        case .takeaway: "takeoutbag.and.cup.and.straw"
        case .coffee: "cup.and.saucer"
        case .shopping: "bag"
        case .taxi: "car"
        case .digital: "play.rectangle"
        case .sport: "figure.run"
        case .travel: "airplane"
        case .other: "square.dashed"
        }
    }
    public var adjustable: Bool {
        [.dining, .takeaway, .shopping, .coffee, .taxi, .sport, .travel].contains(self)
    }
    static let words: [(Cluster, [String])] = [
        (.home, ["rent", "miete", "hausverwaltung", "stadtwerke", "wohnung"]),
        (.bills, ["insurance", "versicherung", "internet", "strom", "mobilfunk", "vodafone", "telekom"]),
        (.groceries, ["market", "supermarkt", "edeka", "rewe", "lidl", "aldi", "netto", "kaufland", "frischemarkt"]),
        (.transit, ["bahn", "db vertrieb", "deutschlandticket", "bus", "metro", "tram"]),
        (.taxi, ["taxi", "uber trip", "bolt ride", "free now"]),
        (.takeaway, ["lieferando", "doordash", "wolt", "ubereats", "uber eats", "delivery", "lieferservice"]),
        (.coffee, ["kaffee", "coffee", "cafe", "roasters", "espresso", "starbucks", "bäckerei"]),
        (.dining, ["restaurant", "bistro", "trattoria", "pizza", "cantina", "grill", "diner"]),
        (.digital, ["stream", "streaming", "netflix", "spotify", "disney plus", "youtube premium", "icloud"]),
        (.sport, ["gym", "fitness", "sport", "yoga", "climbing", "boulder"]),
        (.travel, ["hotel", "airbnb", "flug", "airlines", "booking com", "hostel"]),
        (.shopping, ["fashion", "mode", "bekleidung", "kleidung", "zalando", "ikea", "h m"]),
    ]
    public static func normalized(_ s: String) -> String {
        s.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "de_DE")
        )
        .lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }
    private static let searchable = words.map { ($0.0, $0.1.map { " " + normalized($0) + " " }) }
    public static func infer(_ merchant: String) -> Cluster {
        let haystack = " " + normalized(merchant) + " "
        let matches = searchable.filter { pair in pair.1.contains { haystack.contains($0) } }
        return matches.count == 1 ? matches[0].0 : .other
    }
}

public enum Movement: String, Codable, Sendable { case purchase, refund, income, transfer, pending, review }

public struct Entry: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let date: String
    public let amount: Int
    public let merchant: String
    public var category: Cluster
    public let kind: Movement
    public let resolvable: Bool
    public var month: String { String(date.prefix(7)) }
    public var expense: Int {
        switch kind {
        case .purchase, .refund: -amount
        default: 0
        }
    }
    public var normalized: String { Cluster.normalized(merchant) }
    public init(
        id: String, date: String, amount: Int, merchant: String, category: Cluster, kind: Movement,
        resolvable: Bool = true
    ) {
        self.id = id
        self.date = date
        self.amount = amount
        self.merchant = merchant
        self.category = category
        self.kind = kind
        self.resolvable = resolvable
    }
}

public struct Book: Codable, Sendable {
    public enum Origin: String, Codable, Sendable { case demo, csv, enable, camt, workspace }
    public let origin: Origin
    public let currency: String
    public var rows: [Entry]
    public let duplicates: Int
    public let lastMonth: String
    public internal(set) var accountCount = 1
    public internal(set) var missingAccountMonths = 0
    public internal(set) var observedAccounts: [Int]?
    public var months: [String] { (-5...0).map { Self.shift(lastMonth, $0) } }
    public var isDemo: Bool { origin == .demo }
    public var pending: Int { rows.filter { $0.kind == .pending }.count }
    public var review: Int { rows.filter { $0.kind == .review }.count }
    public var otherMonths: Int {
        let m = months
        return rows.filter { $0.month < m[0] || $0.month > m[5] }.count
    }
    public var inputCount: Int { rows.count + duplicates }
    public var expenses: [Entry] {
        let m = months
        return rows.filter { $0.expense != 0 && $0.month >= m[0] && $0.month <= m[5] }
    }
    public var monthTotals: [Int] { series(expenses) }
    public func series(_ entries: [Entry]) -> [Int] {
        var totals = [String: Int]()
        for row in entries { totals[row.month, default: 0] += row.expense }
        return months.map { totals[$0, default: 0] }
    }
    public var active: [Cluster] { Set(expenses.map(\.category)).sorted { $0.id < $1.id } }
    public mutating func assign(_ key: String, to category: Cluster) {
        guard !key.isEmpty else { return }
        for i in rows.indices where rows[i].expense != 0 && rows[i].normalized == key { rows[i].category = category }
    }
    public static func shift(_ ym: String, _ by: Int) -> String {
        let parts = ym.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 2, (1900...2200).contains(parts[0]), (1...12).contains(parts[1]),
            (-120...120).contains(by)
        else { return "" }
        let n = parts[0] * 12 + parts[1] - 1 + by
        return String(format: "%04d-%02d", n / 12, n % 12 + 1)
    }
    public static var previousMonth: String {
        let c = Calendar(identifier: .gregorian)
        let d = Date()
        return shift(String(format: "%04d-%02d", c.component(.year, from: d), c.component(.month, from: d)), -1)
    }
    /// Only the noninteractive MCP fixture must match the published API example
    /// across month boundaries. The interactive demo follows the calendar.
    public static var agentExample: Book { demo(ending: "2026-11") }

    public static func demo(ending: String = previousMonth) -> Book {
        let end = shift(ending, 0).isEmpty ? previousMonth : ending
        var rows = [Entry]()
        for i in 0..<6 {
            let month = shift(end, i - 5)
            func add(_ day: Int, _ merchant: String, _ amount: Int, _ category: Cluster, _ kind: Movement = .purchase)
            {
                rows.append(
                    Entry(
                        id: "r" + String(rows.count + 1), date: month + String(format: "-%02d", day), amount: amount,
                        merchant: merchant, category: category, kind: kind))
            }
            func split(_ name: String, _ group: Cluster, _ count: Int, _ total: Int) {
                for k in 0..<count {
                    let x = total / count + (k < total % count ? 1 : 0)
                    add(2 + (3 * k + i) % 26, name, -x, group)
                }
            }
            add(1, "Gehalt", 325000, .other, .income)
            add(2, "Miete", -89500, .home)
            add(3, "Energie", -6940, .bills)
            add(4, "Mobilfunk", -1999, .bills)
            add(5, "Monatsticket", -5800, .transit)
            add(6, "Boulderwerk", -4790, .sport)
            add(8, "Musiq", i < 4 ? -1099 : -1399, .digital)
            add(12, "Filmclub", -1699, .digital)
            add(20, "Atelier Cloud", -899, .digital)
            add(27, "Rücklage", -30000, .other, .transfer)
            split("Frischemarkt", .groceries, 9, [28566, 30642, 33536, 29182, 32839, 31113][i])
            split("Café Lumi", .coffee, [15, 16, 14, 16, 11, 18][i], [8160, 9280, 7150, 9250, 5940, 10440][i])
            split("Stadtküche", .takeaway, [7, 9, 8, 10, 9, 11][i], [16960, 20880, 19200, 24550, 21340, 25630][i])
            split("Bistro Nord", .dining, 6, [16860, 14900, 19060, 19450, 21500, 23640][i])
            split("Taxi", .taxi, 4, [9220, 7260, 8900, 8210, 7410, 9880][i])
            split("Studio West", .shopping, 3, [20120, 18630, 17045, 15500, 14500, 21150][i])
            if i == 2 || i == 4 { add(18, "Wochenendreise", i == 2 ? -31740 : -42750, .travel) }
            if i == 4 { add(25, "Studio West", 4200, .shopping, .refund) }
            if i == 5 { add(28, "Vormerkung", -5500, .other, .pending) }
        }
        return Book(origin: .demo, currency: "EUR", rows: rows, duplicates: 0, lastMonth: end)
    }
}
