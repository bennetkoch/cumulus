import Foundation

#if canImport(FoundationXML)
    import FoundationXML
#endif

/// Narrow, local camt.053 reader. Only a booked top-level entry affects
/// reconciliation. Batch lines, charges and instructed amounts never add rows.
public struct Camt: Sendable {
    public let book: Book
    public let binding: String
    public let reconciled: Bool

    public init(_ data: Data, through: String = Book.previousMonth) throws {
        guard data.count <= Importer.limit else { throw ImportFailure.size }
        guard let text = String(data: data, encoding: .utf8), !text.contains("\0"),
            !text.contains("<!"), !text.contains("<?xml-stylesheet")
        else { throw ImportFailure.statement }
        let xml = text.drop(while: { $0 == "\u{FEFF}" })
        if xml.hasPrefix("<?xml") {
            guard let end = xml.prefix(256).range(of: "?>")?.upperBound else { throw ImportFailure.statement }
            let declaration = String(xml[..<end])
            if declaration.contains("encoding") {
                guard
                    declaration.range(
                        of: #"encoding\s*=\s*(?:"[Uu][Tt][Ff]-8"|'[Uu][Tt][Ff]-8')"#, options: .regularExpression)
                        != nil
                else { throw ImportFailure.statement }
            }
        }
        let parser = XMLParser(data: data)
        let reader = StatementReader()
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = reader
        guard parser.parse(), parser.parserError == nil, !reader.invalid, reader.complete, reader.statements == 1
        else {
            throw reader.error ?? ImportFailure.statement
        }
        guard let unit = reader.account["Ccy"], Importer.currencies.contains(unit),
            let iban = reader.account["Id/IBAN"], Self.validIBAN(iban)
        else { throw ImportFailure.statement }
        binding = "camt." + Importer.digest(["camt-account", iban, unit])
        guard Set(reader.currencies) == [unit] else { throw ImportFailure.currency }
        if let opening = reader.balances["OPBD"], let closing = reader.balances["CLBD"] {
            guard opening + reader.events.reduce(0, { $0 + $1.amount }) == closing else {
                throw ImportFailure.reconcile
            }
            reconciled = true
        } else {
            guard reader.balances.isEmpty else { throw ImportFailure.reconcile }
            reconciled = false
        }
        let parsed = try Importer.fold(Importer.screenDuplicates(reader.events), banking: false, through: through)
        book = Book(
            origin: .camt, currency: unit, rows: parsed.rows, duplicates: parsed.duplicates,
            lastMonth: parsed.lastMonth)
    }
    private static func validIBAN(_ s: String) -> Bool {
        guard s.range(of: #"^[A-Z]{2}[0-9]{2}[A-Z0-9]{11,30}\z"#, options: .regularExpression) != nil else {
            return false
        }
        var rest = 0
        for byte in (s.dropFirst(4) + s.prefix(4)).utf8 {
            rest = byte >= 65 ? (rest * 100 + Int(byte) - 55) % 97 : (rest * 10 + Int(byte) - 48) % 97
        }
        return rest == 1
    }
}
private final class StatementReader: NSObject, XMLParserDelegate {
    var invalid = false, complete = false
    var error: ImportFailure?
    var statements = 0
    var events = [Importer.Raw]()
    var balances = [String: Int]()
    var currencies = Set<String>()
    var account = [String: String]()
    private var ids = Set<String>()
    private var path = [String]()
    private var buffer = ""
    private var ns: String?
    private var record = [String: String]()
    private var transactions = 0, accountCount = 0, messageCount = 0, nodes = 0
    private let prefix = ["Document", "BkToCstmrStmt", "Stmt"]
    private let entryFields: Set<String> = [
        "Amt", "CdtDbtInd", "Sts/Cd", "BookgDt/Dt", "BookgDt/DtTm",
        "RvslInd", "AcctSvcrRef", "BkTxCd/Domn/Cd", "BkTxCd/Domn/Fmly/Cd", "BkTxCd/Domn/Fmly/SubFmlyCd",
        "NtryDtls/Btch/NbOfTxs", "NtryDtls/TxDtls/RltdPties/Cdtr/Pty/Nm", "NtryDtls/TxDtls/RltdPties/Dbtr/Pty/Nm",
    ]
    private func reject(_ p: XMLParser, _ issue: ImportFailure = .statement) {
        invalid = true
        if error == nil { error = issue }
        p.abortParsing()
    }
    func parser(
        _ p: XMLParser, didStartElement tag: String, namespaceURI: String?, qualifiedName: String?,
        attributes attrs: [String: String] = [:]
    ) {
        nodes += 1
        guard !invalid, !complete, nodes <= 200000, path.count < 32, tag.utf8.count <= 85,
            buffer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return reject(p) }
        if path.starts(with: prefix), path.count >= 5 {
            let leaf = path.dropFirst(4).joined(separator: "/")
            switch path[3] {
            case "Ntry" where entryFields.contains(leaf): return reject(p)
            case "Acct" where ["Id/IBAN", "Ccy"].contains(leaf): return reject(p)
            case "Bal" where ["Amt", "CdtDbtInd", "Tp/CdOrPrtry/Cd"].contains(leaf): return reject(p)
            default: break
            }
        }
        path.append(tag)
        buffer = ""
        if path.count == 1 {
            guard tag == "Document", let uri = namespaceURI,
                uri == "urn:iso:std:iso:20022:tech:xsd:camt.053.001.08"
            else { return reject(p) }
            ns = uri
        }
        guard ns == namespaceURI else { return reject(p) }
        if path.count == 2 {
            messageCount += 1
            guard tag == "BkToCstmrStmt", messageCount == 1 else { return reject(p) }
        }
        // Partial reports are not complete statements. Require an export
        // with no pagination envelope instead of trusting a last-page flag.
        if tag == "MsgPgntn" || tag == "StmtPgntn" {
            return reject(p, .pagination)
        }
        if tag == "Stmt" {
            statements += 1
            guard statements == 1, path == prefix else { return reject(p) }
        }
        if tag == "Ntry" || tag == "Bal" {
            guard path.count == 4, path.starts(with: prefix), events.count < 12000 else { return reject(p) }
            record = [:]
            transactions = 0
        }
        if path == prefix + ["Acct"] {
            accountCount += 1
            guard accountCount == 1 else { return reject(p) }
        }
        if path == prefix + ["Ntry", "NtryDtls", "TxDtls"] { transactions += 1 }
        if path == prefix + ["Ntry", "Amt"] || path == prefix + ["Bal", "Amt"] {
            guard let unit = attrs["Ccy"], record["unit"] == nil else { return reject(p) }
            record["unit"] = unit
            currencies.insert(unit)
        }
    }
    func parser(_ p: XMLParser, foundCharacters string: String) {
        guard buffer.utf8.count + string.utf8.count <= 4096 else { return reject(p, .size) }
        buffer += string
    }
    func parser(_ p: XMLParser, didEndElement tag: String, namespaceURI: String?, qualifiedName: String?) {
        guard !invalid, path.last == tag else { return reject(p) }
        defer {
            buffer = ""
            path.removeLast()
        }
        let value = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
        if path.count == 1 {
            complete = true
            return
        }
        guard path.starts(with: prefix), path.count >= 4 else { return }
        let field = path.dropFirst(4).joined(separator: "/")
        let container = path[3]
        if container == "Acct" && ["Ccy", "Id/IBAN"].contains(field) {
            guard account[field] == nil, !value.isEmpty else { return reject(p) }
            account[field] = value
        }
        if (container == "Ntry" && entryFields.contains(field))
            || (container == "Bal" && ["Tp/CdOrPrtry/Cd", "Amt", "CdtDbtInd"].contains(field))
        {
            if field.hasPrefix("NtryDtls/TxDtls/") && transactions > 1 { return }
            guard record[field] == nil, !value.isEmpty else { return reject(p) }
            record[field] = value
        }
        if field == "" && (tag == "Ntry" || tag == "Bal") {
            do { try add(tag) } catch let e as ImportFailure { return reject(p, e) } catch { return reject(p) }
        }
    }
    func parser(_ p: XMLParser, foundProcessingInstructionWithTarget target: String, data: String?) { reject(p) }
    private func add(_ type: String) throws {
        guard let text = record["Amt"], let unit = record["unit"],
            let dir = record["CdtDbtInd"], ["DBIT", "CRDT"].contains(dir),
            text.range(of: #"^[0-9]{1,10}(\.[0-9]{1,2})?\z"#, options: .regularExpression) != nil
        else { throw ImportFailure.amount }
        let debit = dir == "DBIT"
        let amount = try Importer.number(text) * (debit ? -1 : 1)
        if type == "Bal" {
            if let code = record["Tp/CdOrPrtry/Cd"], ["OPBD", "CLBD"].contains(code) {
                guard balances.updateValue(amount, forKey: code) == nil else { throw ImportFailure.reconcile }
            }
            return
        }
        guard record["Sts/Cd"] == "BOOK", let date = record["BookgDt/Dt"], record["BookgDt/DtTm"] == nil,
            ["true", "false", "1", "0"].contains(record["RvslInd"] ?? "false")
        else { throw ImportFailure.statement }
        let reverse = ["true", "1"].contains(record["RvslInd"] ?? "false")
        let single = transactions == 1 && (record["NtryDtls/Btch/NbOfTxs"] ?? "1") == "1"
        let party = single ? (record["NtryDtls/TxDtls/RltdPties/" + (debit ? "Cdtr" : "Dbtr") + "/Pty/Nm"] ?? "") : ""
        let raw = record["AcctSvcrRef"] ?? ""
        let ref = ["", "NOTPROVIDED", "NONREF", "NOT PROVIDED", "N/A"].contains(raw.uppercased()) ? "" : raw
        guard ref.utf8.count <= 140, ref.isEmpty || ids.insert(ref).inserted else { throw ImportFailure.conflict }
        let group = Cluster.infer(party)
        let card =
            record["BkTxCd/Domn/Cd"] == "PMNT" && record["BkTxCd/Domn/Fmly/Cd"] == "CCRD"
            && ["POSD", "POSC"].contains(record["BkTxCd/Domn/Fmly/SubFmlyCd"] ?? "")
        let resolved = debit && amount < 0 && single && !reverse && !ref.isEmpty && card && group != .other
        let name = party.isEmpty ? (transactions > 1 ? "Sammelbuchung" : "Auszug ohne Gegenpartei") : party
        events.append(
            Importer.Raw(
                id: ref, date: try Importer.day(date), amount: amount, currency: unit, name: name, group: group,
                kind: resolved ? .purchase : .review, resolvable: transactions <= 1 && !reverse && !party.isEmpty))
    }
}
