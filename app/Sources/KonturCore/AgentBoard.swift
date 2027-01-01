import CoreFoundation
import Foundation

/// A document of instructions for native views, never a program. No URL, HTML,
/// query, account selector, literal measurement, action or storage path exists
/// in this vocabulary. Only prose, display choices and targets come from AI.
public struct BoardDraft: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case note, action, metric, trend, breakdown, budget, savings
    }
    public enum Measure: String, Codable, CaseIterable, Sendable {
        case spending, income, margin
    }
    public struct Block: Codable, Equatable, Sendable {
        public let kind: Kind
        public let text: String?
        public let measure: Measure?
        public let category: Cluster?
        public let amount: Int?
        public let start: String?

        enum CodingKeys: String, CodingKey, CaseIterable {
            case kind, text, measure, category
            case amount = "amount_minor"
            case start = "start_month"
        }

        init(_ kind: Kind, text: String? = nil, measure: Measure? = nil, category: Cluster? = nil,
             amount: Int? = nil, start: String? = nil) {
            self.kind = kind
            self.text = text
            self.measure = measure
            self.category = category
            self.amount = amount
            self.start = start
        }

        var valid: Bool {
            switch kind {
            case .note, .action:
                guard let text else { return false }
                return BoardDraft.plain(text, maximum: kind == .note ? 1400 : 420, multiline: true)
                    && measure == nil && category == nil && amount == nil && start == nil
            case .metric, .trend:
                return measure != nil && (category == nil || measure == .spending)
                    && text == nil && amount == nil && start == nil
            case .breakdown:
                return text == nil && measure == nil && category == nil && amount == nil && start == nil
            case .budget, .savings:
                guard let start, let amount, text == nil, measure == nil,
                      start.utf8.count == 7, start == Book.shift(start, 0),
                      (0...100_000_000_000).contains(amount) else { return false }
                return kind == .budget || (category == nil && amount > 0)
            }
        }
        public var series: Measure {
            switch kind {
            case .savings: return .margin
            case .metric, .trend: return measure ?? .spending
            default: return .spending
            }
        }
        public var tracksGoal: Bool { kind == .budget || kind == .savings }
    }

    /// Scoped human-readable handle, distinct from the server-generated revision.
    public let id: String
    public let title: String
    public let currency: String
    public let blocks: [Block]

    static func plain(_ text: String, maximum: Int, multiline: Bool = false) -> Bool {
        guard text.utf8.count <= maximum, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.split(separator: "\n", omittingEmptySubsequences: false).count <= (multiline ? 10 : 1)
        else { return false }
        return text.unicodeScalars.allSatisfy {
            if multiline && $0 == "\n" { return true }
            return !$0.properties.isBidiControl && !CharacterSet.controlCharacters.contains($0)
                && !CharacterSet.newlines.contains($0)
        }
    }

    static func validId(_ id: String) -> Bool {
        (1...40).contains(id.utf8.count)
            && id.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
            && !id.hasPrefix("-") && !id.hasSuffix("-")
    }

    var valid: Bool {
        Self.validId(id) && Self.plain(title, maximum: 120)
            && Importer.currencies.contains(currency) && (1...12).contains(blocks.count)
            && blocks.allSatisfy(\.valid)
            && Set(blocks.filter(\.tracksGoal).map { $0.kind.rawValue + ":" + ($0.category?.id ?? "*") }).count
                == blocks.filter(\.tracksGoal).count
    }

    public func permitted(for goal: Goal) -> Bool {
        valid && !blocks.contains { block in
            block.kind == .budget && block.category.map { goal.protect.contains($0) } == true
        }
    }
}

/// A reviewed paste and an MCP write share exactly the same decoder.
/// Phones never inspect the clipboard on launch or in the background.
public struct BoardRequest: Equatable, Sendable {
    public let draft: BoardDraft
    public let expected: String
    public static let byteLimit = 20_480
    public static let create = "new"

    public init(data: Data) throws {
        guard data.count <= Self.byteLimit,
              let object = try JSONSerialization.jsonObject(with: data) as? Payload
        else { throw BoardError.invalid }
        try self.init(arguments: object)
    }

    public init(arguments: Payload) throws {
        guard Set(arguments.keys) == ["id", "title", "if_revision", "currency", "blocks"],
              let version = arguments["if_revision"] as? String,
              version == Self.create || UUID(uuidString: version) != nil,
              let rows = arguments["blocks"] as? [Payload], (1...12).contains(rows.count)
        else { throw BoardError.invalid }
        let possible = Set(BoardDraft.Block.CodingKeys.allCases.map(\.rawValue))
        for row in rows {
            guard Set(row.keys).isSubset(of: possible), !row.values.contains(where: { $0 is NSNull })
            else { throw BoardError.invalid }
            if let raw = row["amount_minor"] {
                guard let n = raw as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n is Int
                else { throw BoardError.invalid }
            }
        }
        var body = arguments
        body.removeValue(forKey: "if_revision")
        let bytes = try JSONSerialization.data(withJSONObject: body)
        guard bytes.count <= Self.byteLimit,
              let content = try? JSONDecoder().decode(BoardDraft.self, from: bytes), content.valid
        else { throw BoardError.invalid }
        draft = content
        expected = version.lowercased()
    }

    init(_ draft: BoardDraft, expected: String = Self.create) {
        self.draft = draft
        self.expected = expected
    }

    public func encoded() throws -> Data {
        guard draft.valid, var obj = try JSONSerialization.jsonObject(with: JSONEncoder().encode(draft)) as? Payload
        else { throw BoardError.invalid }
        obj["if_revision"] = expected
        return try JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys, .withoutEscapingSlashes])
    }
}

public enum BoardError: Error, Sendable, Equatable {
    case invalid, wrongScope, closed, conflict, protected, full
}

public struct AgentBoard: Codable, Equatable, Identifiable, Sendable {
    public struct Version: Codable, Sendable, Equatable {
        public let draft: BoardDraft
        public let revision: UUID
        public let saved: Date
    }
    let members: Set<UUID>
    public let current: Version
    public let previous: Version?
    public var id: String { current.draft.id }
    public var revision: String { current.revision.uuidString.lowercased() }
    public var draft: BoardDraft { current.draft }

    func valid(for portfolio: Portfolio) -> Bool {
        guard draft.valid, !members.isEmpty,
              members.isSubset(of: Set(portfolio.selected(draft.currency).map(\.id)))
        else { return false }
        if let prior = previous {
            guard prior.draft.id == id, prior.draft.currency == draft.currency,
                  prior.revision != current.revision, prior.draft.valid else { return false }
        }
        return true
    }
}

extension Notebook {
    var boardMembers: Set<UUID> { Set(scoped.selected(currency, account: account).map(\.id)) }
    public var boards: [AgentBoard] {
        let selection = boardMembers
        return (boardArchive ?? []).filter { $0.draft.currency == currency && $0.members == selection }
    }
    var validBoards: Bool {
        guard let items = boardArchive else { return true }
        return (1...12).contains(items.count) && items.allSatisfy { $0.valid(for: portfolio) }
            && Set(items.map { $0.current.revision }).count == items.count
            && Set(items.map { board in
                board.id + ":" + board.members.map(\.uuidString).sorted().joined(separator: ",")
            }).count == items.count
    }

    @discardableResult public mutating func publish(_ request: BoardRequest, now: Date = Date()) throws -> AgentBoard {
        var items = boardArchive ?? []
        let saved = try Self.publishing(request, to: &items, selection: boardMembers,
                                        currency: currency, goal: goal, now: now)
        boardArchive = items
        return saved
    }

    @discardableResult static func publishing(_ request: BoardRequest, to items: inout [AgentBoard],
                                             selection: Set<UUID>, currency: String, goal: Goal,
                                             now: Date = Date()) throws -> AgentBoard {
        let draft = request.draft
        guard draft.valid else { throw BoardError.invalid }
        guard !selection.isEmpty, currency == draft.currency else { throw BoardError.wrongScope }
        guard draft.permitted(for: goal) else { throw BoardError.protected }
        let found = items.firstIndex { $0.members == selection && $0.id == draft.id }
        let original = found.map { items[$0] }
        // An identical retry is a no-op, even if its acknowledgement was lost.
        if let original, original.draft == draft { return original }
        guard (original?.revision ?? BoardRequest.create) == request.expected else { throw BoardError.conflict }
        guard found != nil || items.count < 12 else { throw BoardError.full }
        let next = AgentBoard(members: selection,
                              current: .init(draft: draft, revision: UUID(), saved: now),
                              previous: original?.current)
        if let index = found { items.remove(at: index) }
        items.insert(next, at: 0)
        return next
    }

    /// Reverting and deletion are direct owner actions. Neither is an MCP tool.
    public mutating func undoBoard(_ item: AgentBoard) throws {
        guard let previous = item.previous, item.members == boardMembers,
              boards.contains(where: { $0.current.revision == item.current.revision })
        else { throw BoardError.conflict }
        try publish(BoardRequest(previous.draft, expected: item.revision))
    }

    public mutating func removeBoard(_ item: AgentBoard) throws {
        guard item.members == boardMembers,
              boards.contains(where: { $0.current.revision == item.current.revision })
        else { throw BoardError.conflict }
        boardArchive?.removeAll { $0.current.revision == item.current.revision }
        if boardArchive?.isEmpty == true { boardArchive = nil }
    }
}
