import CoreFoundation
import CryptoKit
import Foundation

public enum ImportFailure: String, LocalizedError {
    case statement =
        "Für camt.053.001.08 wird ein UTF-8-Auszug mit einer IBAN, einer Währung, Buchungstagen und ausschließlich gebuchten Posten benötigt."
    case reconcile =
        "Anfangsbestand, Buchungen und Endbestand passen nicht zusammen oder der Auszug enthält nur einen Buchsaldo."
    case size = "Bitte eine Datei bis 4 MB mit höchstens 12.000 Zeilen wählen."
    case format =
        "Das Format ist nicht eindeutig. Nutze die CSV-Vorlage oder eine vollständige Enable-Banking-Umsatzseite."
    case amount = "Ein Betrag oder ein Vorzeichen ist nicht eindeutig. Der Import wurde verworfen."
    case date = "Mindestens ein Buchungstag fehlt oder ist ungültig."
    case currency = "Bitte genau eine Währung mit zwei Nachkommastellen pro Datei verwenden."
    case conflict = "Eine Buchungsreferenz hat widersprüchliche Angaben. Bitte den Auszug prüfen."
    case pagination = "Der Auszug hat noch eine Folgeseite. Bitte zuerst den vollständigen Zeitraum zusammenführen."
    case empty = "Keine auswertbaren Zeilen gefunden."
    case fields = "Ein Feld ist zu lang oder enthält unerwartete Zeichen."
    public var errorDescription: String? { rawValue }
}

/// One adapter receives one account in one currency. No credentials or network access.
public enum Importer {
    public static let limit = 4_000_000
    public static let currencies: Set<String> = [
        "EUR", "GBP", "USD", "CAD", "AUD", "CHF", "SEK", "NOK", "DKK", "PLN", "CZK", "NZD", "SGD", "RON", "HKD",
        "BRL", "HUF", "BGN", "TRY", "INR", "CNY", "MXN", "ZAR", "THB", "AED", "ILS", "SAR", "MYR", "PHP", "TWD",
    ]
    public static func read(_ url: URL) throws -> Book {
        try parse(readData(url))
    }
    public static func readData(_ url: URL) throws -> Data {
        let info = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
        guard info.isRegularFile == true, info.isSymbolicLink != true, let n = info.fileSize, n <= limit else {
            throw ImportFailure.size
        }
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let data = try file.read(upToCount: limit + 1) ?? Data()
        guard data.count <= limit else { throw ImportFailure.size }
        return data
    }
    public static func parse(_ data: Data, through: String = Book.previousMonth) throws -> Book {
        guard data.count <= limit else { throw ImportFailure.size }
        guard let raw = String(data: data, encoding: .utf8), !raw.contains("\0") else { throw ImportFailure.format }
        let s = raw.trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}")))
        if s.first == "<" { return try Camt(data, through: through).book }
        let json = s.first == "{"
        let input = try json ? banking(Data(s.utf8)) : table(s)
        return try fold(input, banking: json, through: through)
    }
    static func fold(_ input: [Raw], banking json: Bool, through: String) throws -> Book {
        guard !input.isEmpty, !through.isEmpty, Book.shift(through, 0) == through else { throw ImportFailure.empty }
        guard input.count <= 12000 else { throw ImportFailure.size }
        guard Set(input.map(\.currency)).count == 1, let unit = input.first?.currency, currencies.contains(unit)
        else { throw ImportFailure.currency }
        var unique = [String: Raw]()
        var accepted = [Raw]()
        var count = 0
        for r in input {
            guard r.name.utf8.count <= 512, r.id.utf8.count <= 512,
                !r.name.unicodeScalars.contains(where: {
                    CharacterSet.controlCharacters.contains($0) || $0.properties.isBidiControl
                })
            else { throw ImportFailure.fields }
            if !r.id.isEmpty {
                if let prior = unique[r.id] {
                    // A pending row can settle under the same reference.
                    if prior == r {
                        count += 1
                        continue
                    }
                    if prior.kind == .pending && r.kind != .pending {
                        unique[r.id] = r
                        count += 1
                        continue
                    }
                    if prior.kind != .pending && r.kind == .pending {
                        count += 1
                        continue
                    }
                    throw ImportFailure.conflict
                }
                unique[r.id] = r
            } else {
                accepted.append(r)
            }
        }
        // Keep stable local identities so subsequent statements can overlap. Never show provider references.
        var seen = Set<String>()
        for r in input where !r.id.isEmpty && seen.insert(r.id).inserted {
            if let row = unique[r.id] { accepted.append(row) }
        }
        var occurrences = [String: Int]()
        let rows = accepted.map { r in
            let token: String
            if r.id.isEmpty {
                let fingerprint = digest([r.date, String(r.amount), Cluster.normalized(r.name)])
                occurrences[fingerprint, default: 0] += 1
                token = "n-" + fingerprint + "-" + String(occurrences[fingerprint]!)
            } else {
                token = "r-" + digest([r.id])
            }
            return Entry(
                id: token, date: r.date, amount: r.amount, merchant: r.name, category: r.group,
                kind: r.kind, resolvable: r.resolvable)
        }
        let closed = rows.filter { $0.month <= through && $0.kind != .pending }
        guard let month = closed.map(\.month).max() else {
            throw ImportFailure.empty
        }
        return Book(origin: json ? .enable : .csv, currency: unit, rows: rows, duplicates: count, lastMonth: month)
    }
    static func digest(_ parts: [String]) -> String {
        let input = parts.map { String($0.utf8.count) + ":" + $0 }.joined()
        return Data(SHA256.hash(data: Data(input.utf8))).base64EncodedString()
    }
    struct Raw: Equatable {
        let id: String, date: String, amount: Int, currency: String, name: String, group: Cluster, kind: Movement
        var resolvable = true
    }
    static func number(_ text: String) throws -> Int {
        let s = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard s.range(of: #"^[+-]?[0-9]{1,10}(\.[0-9]{1,2})?\z"#, options: .regularExpression) != nil, s.count <= 24
        else { throw ImportFailure.amount }
        let v = s.trimmingCharacters(in: CharacterSet(charactersIn: "+-")).split(separator: ".")
        guard let integer = Int(v[0]) else { throw ImportFailure.amount }
        let part = v.count == 2 ? String(v[1]) : ""
        return (s.first == "-" ? -1 : 1) * (integer * 100 + (Int((part + "00").prefix(2)) ?? 0))
    }
    static func day(_ value: String) throws -> String {
        guard value.utf8.count == 10,
            value.range(of: #"^20[0-9]{2}-[0-9]{2}-[0-9]{2}\z"#, options: .regularExpression) != nil
        else {
            throw ImportFailure.date
        }
        let p = value.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { throw ImportFailure.date }
        let cal = Calendar(identifier: .gregorian)
        let d = DateComponents(calendar: cal, year: p[0], month: p[1], day: p[2])
        guard d.isValidDate else { throw ImportFailure.date }
        return value
    }
    static func banking(_ data: Data) throws -> [Raw] {
        guard let response = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let values = response["transactions"] as? [[String: Any]]
        else { throw ImportFailure.format }
        guard response["continuation_key"] == nil || response["continuation_key"] is NSNull else {
            throw ImportFailure.pagination
        }
        guard values.count <= 12000 else { throw ImportFailure.size }
        return try values.map { r in
            guard let a = r["transaction_amount"] as? [String: Any], let raw = a["amount"] as? String,
                let unit = a["currency"] as? String
            else { throw ImportFailure.format }
            let cents = try number(raw)
            guard cents >= 0, !raw.trimmingCharacters(in: .whitespaces).hasPrefix("-") else {
                throw ImportFailure.amount
            }
            let dir = r["credit_debit_indicator"] as? String
            let status = r["status"] as? String ?? ""
            let isPending = ["PDNG", "HOLD", "SCHD"].contains(status)
            let id = (r["entry_reference"] as? String ?? "").trimmingCharacters(in: .whitespaces)
            let validID = !["", "notprovided", "null", "na", "none", "unknown"].contains(
                Cluster.normalized(id).replacingOccurrences(of: " ", with: ""))
            let booked = r["booking_date"] as? String
            let when = try day(booked ?? (r["transaction_date"] as? String) ?? (r["value_date"] as? String) ?? "")
            let party = r[dir == "DBIT" ? "creditor" : "debtor"] as? [String: Any]
            let name = (party?["name"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Unknown direction/credit remains outside spending. No remittance prose to the agent.
            let category = Cluster.infer(name)
            let kind: Movement =
                isPending
                ? .pending
                : (status == "BOOK" && booked != nil && dir == "DBIT" && validID && !name.isEmpty && cents > 0
                    && category != .other ? .purchase : .review)
            return Raw(
                id: validID ? id : "", date: when, amount: dir == "DBIT" ? -cents : cents, currency: unit, name: name,
                group: category, kind: kind,
                resolvable: (status == "BOOK" && booked != nil && ["DBIT", "CRDT"].contains(dir ?? "") && cents > 0))
        }
    }
    static func columns(_ line: String, _ split: Character) throws -> [String] {
        var fields = [String]()
        var word = ""
        var quote = false
        var closed = false
        var input = line.makeIterator()
        while let ch = input.next() {
            if ch == "\"" {
                if quote {
                    quote = false
                    closed = true
                } else if closed {
                    word.append("\"")
                    closed = false
                    quote = true
                } else if word.isEmpty {
                    quote = true
                } else {
                    throw ImportFailure.format
                }
            } else if ch == split && !quote {
                fields.append(word.trimmingCharacters(in: .whitespaces))
                word = ""
                closed = false
            } else {
                guard !closed else { throw ImportFailure.format }
                word.append(ch)
            }
            guard fields.count <= 40 && word.utf8.count <= 2048 else { throw ImportFailure.fields }
        }
        guard !quote else { throw ImportFailure.format }
        return fields + [word.trimmingCharacters(in: .whitespaces)]
    }
    static func table(_ text: String) throws -> [Raw] {
        let lines = text.split(whereSeparator: \.isNewline)
        guard lines.count > 1, lines.count <= 12001, let line = lines.first else { throw ImportFailure.format }
        let sep: Character = line.contains(";") ? ";" : (line.contains("\t") ? "\t" : ",")
        let header = try columns(String(line), sep).map { $0.lowercased() }
        guard Set(header).count == header.count,
            Set(["date", "amount", "merchant", "currency"]).isSubset(of: header),
            Set(header).isSubset(of: ["id", "date", "amount", "currency", "merchant", "category", "kind"])
        else { throw ImportFailure.format }
        let result = try lines.dropFirst().map { line -> Raw in
            let values = try columns(String(line), sep)
            guard values.count == header.count else { throw ImportFailure.format }
            let f = Dictionary(uniqueKeysWithValues: zip(header, values))
            let n = try number(f["amount"]!)
            let name = f["merchant"]!
            let d = try day(f["date"]!)
            let category = f["category"] ?? ""
            let flow = f["kind"] ?? ""
            guard let group = category.isEmpty ? Cluster.infer(name) : Cluster(rawValue: category),
                let kind = flow.isEmpty
                    ? (n < 0 && group != .other ? Movement.purchase : Movement.review) : Movement(rawValue: flow)
            else { throw ImportFailure.format }
            guard !(kind == .purchase && n >= 0 || [.income, .refund].contains(kind) && n <= 0) else {
                throw ImportFailure.amount
            }
            let ref = f["id"] ?? ""
            let id =
                ["notprovided", "unknown", "none", "null", "na"].contains(
                    Cluster.normalized(ref).replacingOccurrences(of: " ", with: "")) ? "" : ref
            return Raw(
                id: id, date: d, amount: n, currency: f["currency"]!, name: name, group: group,
                kind: name.isEmpty ? .review : kind)
        }
        return screenDuplicates(result)
    }
    static func screenDuplicates(_ result: [Raw]) -> [Raw] {
        var suspected = [String: Int]()
        for r in result {
            suspected[r.date + "|" + String(r.amount) + "|" + Cluster.normalized(r.name), default: 0] += 1
        }
        return result.map { r in
            let key = r.date + "|" + String(r.amount) + "|" + Cluster.normalized(r.name)
            if r.id.isEmpty && (suspected[key] ?? 0) > 1 {
                return Raw(
                    id: "", date: r.date, amount: r.amount, currency: r.currency, name: r.name, group: r.group,
                    kind: .review, resolvable: r.resolvable && r.kind != .pending)
            }
            return r
        }
    }
}
