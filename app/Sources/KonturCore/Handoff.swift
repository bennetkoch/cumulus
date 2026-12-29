import Foundation

/// A read-only projection of another ledger. It deliberately cannot be decoded
/// as a Portfolio, an Enable session or an account balance.
public struct Handoff: Sendable {
    public struct Summary: Equatable, Encodable, Sendable {
        public let accounts: Int, linked: Int, consents: Int, withActivity: Int
        public let rows: Int, booked: Int, pending: Int, review: Int, periods: Int, currencies: Int
        public let warnings: Int
    }
    public struct Period: Codable, Equatable, Sendable, Identifiable {
        public let unit: String
        public let month: String
        public let booked: Int
        public let income: Int
        public let spending: Int
        public let categories: [String: Int]
        public var id: String { unit + "-" + month }
    }
    public struct Account: Sendable, Identifiable {
        public let alias: String
        public let unit: String
        public let linked: Bool
        public let count: Int
        public var id: String { alias }
    }
    public let summary: Summary
    public let periods: [Period]
    public let experiments: [Experiment]
    public let accounts: [Account]
    public let observed: String
    public let stamp: String
    public let units: [String]
    struct Input: Codable {
        struct SourceAccount: Codable { let alias: String, unit: String, linked: Bool }
        struct Record: Codable {
            let account: String, unit: String, date: String, key: String, status: String, kind: String,
                category: String
            let amount: Int
        }
        let version: Int, expectedAccounts: Int, expectedRows: Int, expectedLinked: Int, consents: Int
        let warnings: Int, observed: String, stamp: String
        let accounts: [SourceAccount], rows: [Record], periods: [Period]
    }
    private struct Accumulator {
        var booked = 0, income = 0, spending = 0
        var categories: [String: Int] = [:]
    }
    public static let limit = 4_000_000
    public static func read(_ pipe: FileHandle) throws -> Handoff {
        var input = Data()
        while let bytes = try pipe.read(upToCount: min(65536, limit - input.count + 1)), !bytes.isEmpty {
            input.append(bytes)
            guard input.count <= limit else { throw ImportFailure.size }
        }
        return try Handoff(input)
    }
    public init(_ input: Data) throws {
        guard input.count <= Self.limit else { throw ImportFailure.size }
        let d: Input
        do { d = try JSONDecoder().decode(Input.self, from: input) } catch { throw ImportFailure.format }
        guard d.version == 1, (1...128).contains(d.accounts.count), d.rows.count <= 12000,
            d.expectedAccounts == d.accounts.count, d.expectedRows == d.rows.count,
            (0...d.accounts.count).contains(d.expectedLinked), (0...d.expectedLinked).contains(d.consents),
            (0...10000).contains(d.warnings), d.periods.count <= 2400
        else { throw ImportFailure.conflict }
        func validText(_ value: String, _ limit: Int) -> Bool {
            !value.isEmpty && value.utf8.count <= limit
                && value.trimmingCharacters(in: .whitespacesAndNewlines) == value
                && !value.unicodeScalars.contains {
                    CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
                }
        }
        let day = try Importer.day(d.observed)
        guard d.stamp.range(of: #"^20\d\d-\d\d-\d\dT\d\d:\d\d:\d\dZ\z"#, options: .regularExpression) != nil,
            ISO8601DateFormatter().date(from: d.stamp) != nil
        else { throw ImportFailure.date }
        var index = [String: String]()
        var activity = [String: Int]()
        for a in d.accounts {
            guard validText(a.alias, 80), Importer.currencies.contains(a.unit),
                index.updateValue(a.unit, forKey: a.alias) == nil
            else { throw ImportFailure.fields }
        }
        guard d.expectedLinked == d.accounts.filter(\.linked).count else { throw ImportFailure.conflict }
        var keys = Set<String>()
        var periods = [String: Accumulator]()
        var samples = [String: ExperimentData]()
        var booked = 0
        var pending = 0
        var review = 0
        for entry in d.rows {
            guard index[entry.account] == entry.unit, entry.key.utf8.count == 64,
                entry.key.unicodeScalars.allSatisfy({ (48...57).contains($0.value) || (97...102).contains($0.value) }
                ),
                keys.insert(entry.key).inserted
            else { throw ImportFailure.conflict }
            let date = try Importer.day(entry.date)
            guard (-999_999_999_999...999_999_999_999).contains(entry.amount),
                ["purchase", "refund", "transfer", "repayment", "income", "other"].contains(entry.kind)
            else { throw ImportFailure.amount }
            activity[entry.account, default: 0] += 1
            switch entry.status {
            case "pending":
                pending += 1
                continue
            case "review":
                review += 1
                continue
            case "booked": booked += 1
            default: throw ImportFailure.format
            }
            guard date <= day else { throw ImportFailure.date }
            let id = entry.unit + "-" + date.prefix(7)
            var acc = periods[id] ?? Accumulator()
            acc.booked += 1
            switch entry.kind {
            case "purchase", "refund":
                guard validText(entry.category, 200),
                    entry.kind == "purchase" ? entry.amount < 0 : entry.amount > 0
                else { throw ImportFailure.amount }
                let key = entry.unit + ":" + entry.category
                samples[key, default: ExperimentData(unit: entry.unit, name: entry.category)].record(
                    entry.amount, on: date)
                acc.spending -= entry.amount
                acc.categories[entry.category, default: 0] -= entry.amount
            case "income":
                guard entry.amount > 0 else { throw ImportFailure.amount }
                acc.income += entry.amount
            default: break  // Internal transfers, credit movements and other postings never create spend.
            }
            periods[id] = acc
        }
        var seen = Set<String>()
        for record in d.periods {
            guard seen.insert(record.id).inserted, index.values.contains(record.unit),
                record.month.count == 7, Book.shift(record.month, 0) == record.month,
                record.month <= String(day.prefix(7)), record.categories.count <= 12000
            else { throw ImportFailure.conflict }
            let actual = periods.removeValue(forKey: record.id) ?? Accumulator()
            guard record.booked == actual.booked, record.income == actual.income,
                record.spending == actual.spending, record.categories == actual.categories
            else { throw ImportFailure.conflict }
        }
        guard periods.isEmpty else { throw ImportFailure.conflict }
        self.observed = day
        self.stamp = d.stamp
        self.accounts = d.accounts.map {
            Account(alias: $0.alias, unit: $0.unit, linked: $0.linked, count: activity[$0.alias] ?? 0)
        }
        self.experiments = samples.values.compactMap { $0.finish() }.sorted { $0.id < $1.id }
        self.periods = d.periods.sorted { $0.id > $1.id }
        self.units = Set(index.values).sorted()
        self.summary = Summary(
            accounts: d.accounts.count, linked: d.expectedLinked, consents: d.consents, withActivity: activity.count,
            rows: d.rows.count, booked: booked, pending: pending, review: review, periods: d.periods.count,
            currencies: units.count, warnings: d.warnings)
    }
}
