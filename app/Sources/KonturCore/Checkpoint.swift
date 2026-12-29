import CryptoKit
import Foundation

/// This optional module is independent of the app and has no credential discovery.
public enum CheckpointIssue: Error {
    case context, invalid, oversize, keys, conflict, unavailable
}

public struct Slot: Sendable {
    public let project: String
    public let owner: UUID
    public let revision: Int
    public init(project: String, owner: UUID, revision: Int) throws {
        guard project.utf8.count == 20, project.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber) }),
            (0...9_007_199_254_740_991).contains(revision)
        else { throw CheckpointIssue.context }
        self.project = project
        self.owner = owner
        self.revision = revision
    }
    var aad: Data {
        Data("kontur/v1|\(project)|\(owner.uuidString.lowercased())|\(revision)".utf8)
    }
    public func next() throws -> Slot {
        try Slot(project: project, owner: owner, revision: revision + 1)
    }
}

/// Versioned, fixed-length, authenticated encryption of category summaries.
/// Identity, project and expected revision are bound but not stored in the payload.
public struct Checkpoint: Codable, Sendable {
    public let data: Rollup
    public let goal: Goal
    private static let width = 32768
    public init(data: Rollup, goal: Goal) {
        self.data = data
        self.goal = goal
    }

    public func seal(key: SymmetricKey, for slot: Slot) throws -> String {
        guard slot.revision > 0, key.bitCount == 256, valid else { throw CheckpointIssue.invalid }
        let bytes = try JSONEncoder().encode(self)
        guard bytes.count <= Self.width - 4 else { throw CheckpointIssue.oversize }
        var framed = withUnsafeBytes(of: UInt32(bytes.count).bigEndian) { Data($0) }
        framed.append(bytes)
        framed.append(Data(repeating: 0, count: Self.width - framed.count))
        guard let packet = try AES.GCM.seal(framed, using: key, authenticating: slot.aad).combined else {
            throw CheckpointIssue.invalid
        }
        return packet.base64EncodedString()
    }

    public static func open(_ value: String, key: SymmetricKey, for slot: Slot) throws -> Checkpoint {
        guard slot.revision > 0, key.bitCount == 256, value.utf8.count == 43728,
            let packet = Data(base64Encoded: value),
            packet.count == Self.width + 28
        else { throw CheckpointIssue.invalid }
        let box = try AES.GCM.SealedBox(combined: packet)
        let plaintext = try AES.GCM.open(box, using: key, authenticating: slot.aad)
        let length = plaintext.prefix(4).reduce(0) { $0 * 256 + Int($1) }
        guard length > 0, length <= Self.width - 4 else { throw CheckpointIssue.invalid }
        let copy = try JSONDecoder().decode(Self.self, from: plaintext.subdata(in: 4..<(4 + length)))
        guard copy.valid else { throw CheckpointIssue.invalid }
        return copy
    }
    private var valid: Bool {
        guard Goal.allowed.contains(goal.target), Importer.currencies.contains(data.currency),
            data.months.count == 6, data.months[5].count == 7, !Book.shift(data.months[5], 0).isEmpty,
            data.months == (-5...0).map({ Book.shift(data.months[5], $0) }),
            data.counts.count == 6, data.categories.count <= Cluster.allCases.count,
            Set(data.categories.map(\.category)).count == data.categories.count,
            data.repeats.count <= 4000, (1...24).contains(data.accountCount),
            (0...6 * data.accountCount).contains(data.missingAccountMonths), data.observedAccounts.count == 6,
            data.observedAccounts.allSatisfy({ (0...data.accountCount).contains($0) }),
            data.missingAccountMonths == data.accountCount * 6 - data.observedAccounts.reduce(0, +),
            (data.counts + [data.review, data.duplicates, data.pending, data.outside, data.unclassified]).allSatisfy({
                (0...12000).contains($0)
            }),
            data.counts.reduce(0, +) <= 12000
        else { return false }
        guard data.quickChecks.count <= Habit.types.count,
            Set(data.quickChecks.map(\.id)).count == data.quickChecks.count
        else { return false }
        for check in data.quickChecks {
            guard Habit.types.contains(check.category), data.months.contains(check.firstMonth),
                data.months.contains(check.lastMonth),
                check.firstMonth <= check.lastMonth, (4...12000).contains(check.purchases),
                check.count == max(2, check.purchases / 4), (0...12_000_000_000_000_000).contains(check.upper),
                (0...check.upper).contains(check.lower)
            else { return false }
        }
        for b in data.categories {
            guard b.net.count == 6, b.gross.count == 6, b.purchases.count == 6 else { return false }
            for i in 0..<6 {
                guard (0...12000).contains(b.purchases[i]),
                    (0...b.purchases[i] * 1_000_000_000_000).contains(b.gross[i]),
                    (-12_000_000_000_000_000...b.gross[i]).contains(b.net[i])
                else { return false }
            }
        }
        for i in 0..<6 where data.categories.reduce(0, { $0 + $1.purchases[i] }) != data.counts[i] { return false }
        return data.repeats.allSatisfy {
            (3...6).contains($0.months) && (1...1_000_000_000_000).contains($0.current)
                && (-1_000_000_000_000...1_000_000_000_000).contains($0.change)
        }
    }
}
