import Foundation

/// Candidate pairs never alter the book. Look only among unresolved entries or
/// explicit transfers, require two accounts and a unique mate in both directions.
public struct TransferCandidate: Identifiable, Sendable {
    public let outgoing: Entry
    public let incoming: Entry
    public var id: String { outgoing.id }
}

extension Book {
    public func transfers() -> [TransferCandidate] {
        guard accountCount > 1 else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        struct Mark {
            let owner: Substring
            let row: Entry
            let day: Int
        }
        let marks: [Mark] = rows.compactMap { row in
            guard row.kind == .review || row.kind == .transfer, row.resolvable, row.amount != 0,
                let colon = row.id.firstIndex(of: ":")
            else { return nil }
            let values = row.date.split(separator: "-").compactMap { Int($0) }
            guard values.count == 3,
                let date = calendar.date(from: DateComponents(year: values[0], month: values[1], day: values[2]))
            else { return nil }
            return Mark(owner: row.id[..<colon], row: row, day: Int(date.timeIntervalSince1970 / 86400))
        }
        // Count all opposite entries in a seven-day window, including already
        // marked transfers. Stop counting once uniqueness is impossible.
        let amounts = Dictionary(grouping: marks, by: { $0.row.amount })
        var byDay = [Int: [Int: [Mark]]]()
        for (amount, items) in amounts { byDay[amount] = Dictionary(grouping: items, by: \.day) }
        func mate(_ item: Mark) -> Mark? {
            guard let opposite = byDay[-item.row.amount] else { return nil }
            var found: Mark?
            for day in (item.day - 3)...(item.day + 3) {
                guard let candidates = opposite[day] else { continue }
                guard candidates.count == 1, found == nil, let match = candidates.first, match.owner != item.owner
                else { return nil }
                found = match
            }
            return found
        }
        return marks.compactMap { out in
            guard out.row.amount < 0, let incoming = mate(out), mate(incoming)?.row.id == out.row.id,
                out.row.kind == .review || incoming.row.kind == .review
            else { return nil }
            return TransferCandidate(outgoing: out.row, incoming: incoming.row)
        }.sorted { $0.outgoing.date > $1.outgoing.date }
    }
}

extension Portfolio {
    public mutating func confirmTransfer(_ candidate: TransferCandidate, currency: String) throws {
        let options = try book(currency).transfers()
        guard options.contains(where: { $0.outgoing == candidate.outgoing && $0.incoming == candidate.incoming })
        else { throw PortfolioIssue.ambiguous }
        var updated = self
        try updated.resolve(candidate.outgoing.id, as: .transfer, category: .other)
        try updated.resolve(candidate.incoming.id, as: .transfer, category: .other)
        self = updated
    }
}
