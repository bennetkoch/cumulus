import Foundation

/// A short-lived, owner-edited map for heterogeneous bank exports.
/// Column labels and preview values are UI-only. The agent sees only a Rollup.
public struct BankSheet: Sendable {
    public struct Mapping: Sendable, Equatable {
        public var date: Int, amount: Int, merchant: Int, currency: Int, reference: Int, status: Int, operation: Int
        public var unit = ""
        public var ready: Bool {
            let keys = [date, amount, merchant, currency, reference, status, operation].filter { $0 >= 0 }
            return date >= 0 && amount >= 0 && merchant >= 0 && (currency >= 0 || Importer.currencies.contains(unit))
                && Set(keys).count == keys.count
        }
    }
    public let headers: [String]
    public let guess: Mapping
    private let rows: [[String]]
    public var count: Int { rows.count }
    public func sample(_ field: Int) -> String {
        guard let first = rows.first, first.indices.contains(field) else { return "—" }
        return String(first[field].prefix(40))
    }
    private static let dateNames = [
        "buchungsdatum", "buchungstag", "booking date", "date", "completed date", "datum", "abschlussdatum",
        "abgeschlossen am", "buchungs tag",
    ]
    private static let amountNames = [
        "betrag", "umsatz", "betrag eur", "betrag in eur", "amount", "amount eur", "transaction amount",
        "umsatz in eur", "betrag in",
    ]
    private static let payeeNames = [
        "zahlungsempfanger in", "zahlungsempfanger", "empfanger", "begunstigter zahlungspflichtiger",
        "empfanger auftraggeber", "payee", "merchant", "counterparty", "handler", "name", "description",
        "beschreibung", "verwendungszweck",
    ]

    public init(detect data: Data) throws {
        guard data.count <= Importer.limit, let string = String(data: data, encoding: .utf8), !string.contains("\0")
        else { throw ImportFailure.format }
        let s = string.trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
        guard s.first != "{", s.first != "[" else { throw ImportFailure.format }
        let lines = s.split(whereSeparator: \.isNewline)
        guard lines.count <= 12032 else { throw ImportFailure.size }
        for (i, raw) in lines.prefix(30).enumerated() {
            let line = String(raw)
            for separator: Character in [";", ",", "\t"] where line.contains(separator) {
                guard let fields = try? Importer.columns(line, separator), fields.count >= 3, fields.count <= 40
                else { continue }
                let key = fields.map(Cluster.normalized)
                func match(_ names: [String]) -> Int {
                    for name in names {
                        if let j = key.firstIndex(of: name) { return j }
                    }
                    return -1
                }
                let day = match(Self.dateNames)
                let amount = match(Self.amountNames)
                let payee = match(Self.payeeNames)
                guard [day, amount, payee].filter({ $0 >= 0 }).count >= 2 else { continue }
                guard
                    fields.allSatisfy({
                        $0.utf8.count <= 120
                            && !$0.unicodeScalars.contains(where: {
                                $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
                            })
                    })
                else { throw ImportFailure.fields }
                // Never reinterpret malformed, typed Kontur files as a loose bank format.
                if Set(key).isSuperset(of: ["date", "amount", "currency", "merchant"])
                    && Set(key).isSubset(of: ["date", "amount", "currency", "merchant", "id", "category", "kind"])
                {
                    throw ImportFailure.format
                }
                let guess = Mapping(
                    date: day, amount: amount, merchant: payee,
                    currency: match(["wahrung", "currency", "wahrungskennzeichen", "ccy"]),
                    reference: match(["entry reference", "transaction id", "transaktions id", "buchungs id", "id"]),
                    status: match(["status", "state", "buchungsstatus", "transaktionsstatus"]),
                    operation: match([
                        "typ", "type", "transaction type", "buchungstext", "umsatztyp", "transaktionstyp",
                        "buchungsart",
                    ]))
                let tail = lines.dropFirst(i + 1)
                guard !tail.isEmpty, tail.count <= 12000 else { throw ImportFailure.size }
                self.rows = try tail.map { row in
                    let values = try Importer.columns(String(row), separator)
                    guard values.count == fields.count else { throw ImportFailure.format }
                    return values
                }
                self.headers = fields
                self.guess = guess
                return
            }
        }
        throw ImportFailure.format
    }
    static func bankDate(_ value: String) throws -> String {
        let v = String(value.prefix(10))
        guard value.count == 10 || (value.count > 10 && [" ", "T"].contains(String(value.dropFirst(10).prefix(1))))
        else { throw ImportFailure.date }
        if v.contains(".") {
            return try Importer.day(
                v.split(separator: ".", omittingEmptySubsequences: false).reversed().joined(separator: "-"))
        }
        return try Importer.day(v)
    }
    static func bankAmount(_ value: String) throws -> Int {
        // Strip a thousands mark only if a separate decimal mark and exactly two fractional digits are present.
        if value.range(of: #"^[+-]?[0-9]{1,3}(\.[0-9]{3})+,[0-9]{2}\z"#, options: .regularExpression) != nil {
            return try Importer.number(value.replacingOccurrences(of: ".", with: ""))
        }
        if value.range(of: #"^[+-]?[0-9]{1,3}(,[0-9]{3})+\.[0-9]{2}\z"#, options: .regularExpression) != nil {
            return try Importer.number(value.replacingOccurrences(of: ",", with: ""))
        }
        return try Importer.number(value)
    }

    public func book(_ mapping: Mapping, through: String = Book.previousMonth) throws -> Book {
        let m = mapping
        guard m.ready,
            [m.date, m.amount, m.merchant, m.operation, m.status, m.currency, m.reference].allSatisfy({
                $0 == -1 || headers.indices.contains($0)
            })
        else { throw ImportFailure.format }
        let result = try rows.map { f -> Importer.Raw in
            func field(_ j: Int) -> String { j < 0 ? "" : f[j] }
            let cents = try Self.bankAmount(field(m.amount))
            let day = try Self.bankDate(field(m.date))
            let merchant = field(m.merchant)
            let category = Cluster.infer(merchant)
            let status = Cluster.normalized(field(m.status))
            let type = Cluster.normalized(field(m.operation))
            let kind: Movement
            let completed =
                m.status < 0
                || ["completed", "booked", "gebucht", "abgeschlossen", "ausgefuhrt", "book", "final", "settled"]
                    .contains(status)
            if ["pending", "vorgemerkt", "ausstehend", "pdng"].contains(status) {
                kind = .pending
            } else if !completed || merchant.isEmpty {
                kind = .review
            } else if [
                "interne uberweisung", "internal transfer",
                "umbuchung", "card top up", "top up", "exchange", "geldwechsel",
            ].contains(type) {
                kind = .transfer
            } else if cents > 0 && ["refund", "card refund", "erstattung", "ruckerstattung"].contains(type) {
                kind = .refund
            } else if cents < 0
                && (["card payment", "kartenzahlung", "debitkartenzahlung", "kauf", "purchase", "karteneinsatz"]
                    .contains(type)
                    || (category != .other
                        && (type.isEmpty
                            || ["lastschrift", "sepa lastschrift", "direct debit", "zahlung", "debit"].contains(type))))
            {
                kind = .purchase
            } else {
                kind = .review
            }
            let unit = m.currency >= 0 ? f[m.currency].uppercased() : m.unit
            let ref = field(m.reference)
            let id =
                ["notprovided", "unknown", "none", "null", "na"].contains(
                    Cluster.normalized(ref).replacingOccurrences(of: " ", with: "")) ? "" : ref
            return Importer.Raw(
                id: id, date: day, amount: cents, currency: unit, name: merchant, group: category, kind: kind,
                resolvable: completed && cents != 0)
        }
        return try Importer.fold(Importer.screenDuplicates(result), banking: false, through: through)
    }
}
