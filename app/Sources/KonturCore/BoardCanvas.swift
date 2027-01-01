import Charts
import SwiftUI

extension BoardFacts {
    public static func label(_ month: String, short: Bool = false) -> String {
        let parts = month.split(separator: "-")
        guard parts.count == 2, let n = Int(parts[1]), (1...12).contains(n) else { return month }
        let f = DateFormatter()
        f.locale = KonturLanguage.locale
        return short ? f.shortMonthSymbols[n - 1].replacingOccurrences(of: ".", with: "")
                     : f.monthSymbols[n - 1] + " " + parts[0]
    }

    public func amount(_ value: Int) -> String { KonturLanguage.amount(value, unit: currency) }

    public func title(_ block: BoardDraft.Block) -> String {
        if let category = block.category { return category.displayTitle }
        switch block.series {
        case .spending: return cm("Spending", "Ausgaben")
        case .income: return cm("Income", "Einnahmen")
        case .margin: return cm("After expenses", "Nach Ausgaben")
        }
    }

    public func caption(_ point: Point, _ block: BoardDraft.Block) -> String {
        let over = block.kind == .budget
        switch point.status {
        case .beforeStart: return cm("Starts ", "Start ab ") + Self.label(block.start ?? "")
        case .pending: return cm("Provisional", "Vorläufig")
        case .partial: return cm("Partial data", "Daten lückenhaft")
        case .missing: return cm("No data", "Keine Daten")
        case .observed: return cm("Recorded", "Erfasst")
        case .met, .missed:
            guard let diff = point.difference, diff != 0 else { return cm("On target", "Ziel erreicht") }
            if diff > 0 {
                return amount(diff) + (over ? cm(" under limit", " unter Limit") : cm(" above goal", " über Ziel"))
            }
            return amount(-diff) + (over ? cm(" over limit", " über Limit") : cm(" short", " fehlen"))
        }
    }
}

/// All statuses, charts and totals are produced from the current local book.
/// User/agent text is rendered verbatim, separate from calculated values.
public struct BoardCanvas: View {
    private let draft: BoardDraft
    private let facts: BoardFacts
    private let number: (String) -> AnyView
    @Environment(\.konturPalette) private var skin
    @Environment(\.dynamicTypeSize) private var type
    public init(draft: BoardDraft, facts: BoardFacts, number: @escaping (String) -> AnyView) {
        self.draft = draft
        self.facts = facts
        self.number = number
    }
    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(Array(draft.blocks.enumerated()), id: \.offset) { _, block in
                content(block)
            }
            Text(cm("Based on the selected records. Missing months stay blank. Transfers and pending or unreviewed entries are excluded. Income less spending is not an account balance.",
                    "Ausgewählte Buchungen. Fehlende Monate bleiben leer. Umbuchungen, vorgemerkte und ungeprüfte Posten sind ausgenommen. Einnahmen abzüglich Ausgaben sind kein Kontostand."))
                .font(.footnote).foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func content(_ block: BoardDraft.Block) -> some View {
        switch block.kind {
        case .note, .action:
            let action = block.kind == .action
            VStack(alignment: .leading, spacing: 8) {
                Label(action ? cm("Suggested step", "Empfehlung") : cm("Agent analysis", "Analyse des Agenten"),
                      systemImage: action ? "arrow.forward.circle" : "text.alignleft")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(skin.quiet)
                Text(verbatim: block.text ?? "").fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2).textSelection(.enabled)
            }.cloudSurface()
        case .budget, .savings:
            goal(block)
        case .metric, .trend:
            series(block)
        case .breakdown:
            breakdown
        }
    }

    @ViewBuilder private func goal(_ block: BoardDraft.Block) -> some View {
        let all = facts.evaluate(block)
        if let point = all.last, let target = block.amount {
            let cap = block.kind == .budget
            let category = block.category.map { " · " + $0.displayTitle } ?? ""
            VStack(alignment: .leading, spacing: 12) {
                Text((cap ? cm("Monthly limit", "Monatslimit") : cm("Monthly savings goal", "Monatliches Sparziel")) + category)
                    .font(.headline).accessibilityAddTraits(.isHeader)
                let value = point.actual.map(facts.amount) ?? "—"
                VStack(alignment: .leading, spacing: 4) {
                    Text(BoardFacts.label(point.month)).font(.footnote).foregroundStyle(skin.quiet)
                    number(value).accessibilityLabel(facts.title(block) + ", " + value)
                    Text((cap ? cm("Limit ", "Limit ") : cm("Goal ", "Ziel ")) + facts.amount(target))
                        .font(.subheadline.weight(.medium))
                }
                if let actual = point.actual, target > 0, point.status != .beforeStart {
                    ProgressView(value: min(1, max(0, Double(actual) / Double(target))))
                        .progressViewStyle(.linear)
                        .tint(point.status == .missed ? skin.signal : skin.accent)
                        .accessibilityHidden(true)
                }
                let glyph = point.status == .met ? "checkmark.circle.fill" :
                    (point.status == .missed ? "exclamationmark.circle" : "clock")
                Label(facts.caption(point, block), systemImage: glyph)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(point.status == .missed ? skin.signal : skin.text)
                    .fixedSize(horizontal: false, vertical: true)
                history(all, block)
            }.cloudSurface()
        }
    }

    @ViewBuilder private func series(_ block: BoardDraft.Block) -> some View {
        let points = facts.evaluate(block)
        if let latest = points.last {
            VStack(alignment: .leading, spacing: 10) {
                Text(facts.title(block)).font(.headline).accessibilityAddTraits(.isHeader)
                Text(BoardFacts.label(latest.month) + (latest.status == .observed ? "" : " · " + facts.caption(latest, block)))
                    .font(.footnote).foregroundStyle(skin.quiet)
                let value = latest.actual.map(facts.amount) ?? "—"
                number(value).accessibilityLabel(facts.title(block) + ", " + value)
                if block.kind == .trend {
                    let months = points.map(\.month)
                    Chart {
                        ForEach(points, id: \.month) { point in
                            if let actual = point.actual {
                                BarMark(x: .value("Month", point.month),
                                        y: .value("Amount", Double(actual) / 100), width: .ratio(0.65))
                                    .cornerRadius(5)
                                    .foregroundStyle(point.month == latest.month ? skin.accent : skin.counter)
                                    .accessibilityLabel(BoardFacts.label(point.month))
                                    .accessibilityValue(facts.amount(actual) + " · " + facts.caption(point, block))
                            }
                        }
                        RuleMark(y: .value("Zero", 0)).foregroundStyle(skin.quiet.opacity(0.55)).accessibilityHidden(true)
                    }
                    .chartXScale(domain: months).chartYAxis(.hidden)
                    .chartXAxis(.hidden)
                    .frame(height: 110).accessibilityLabel(facts.title(block))
                    if !type.isAccessibilitySize {
                        HStack(spacing: 0) {
                            ForEach(points, id: \.month) { point in
                                Text(BoardFacts.label(point.month, short: true)).font(.caption.weight(.medium))
                                    .foregroundStyle(skin.quiet).frame(maxWidth: .infinity)
                                    .accessibilityLabel(BoardFacts.label(point.month))
                            }
                        }
                    }
                    history(points, block)
                }
            }.cloudSurface()
        }
    }

    @ViewBuilder private var breakdown: some View {
        if let row = facts.months.last {
            VStack(alignment: .leading, spacing: 14) {
                Text(cm("By category", "Nach Kategorie")).font(.headline).accessibilityAddTraits(.isHeader)
                Text(BoardFacts.label(row.month)).font(.footnote).foregroundStyle(skin.quiet)
                let observed = facts.evaluate(.init(.breakdown)).last
                if let seen = observed, seen.status != .observed {
                    Text(facts.caption(seen, .init(.breakdown))).font(.subheadline)
                }
                let sorted = row.breakdown
                let peak = max(1, sorted.map { abs($0.amount) }.max() ?? 1)
                ForEach(sorted, id: \.category.id) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        pair(item.category.displayTitle, facts.amount(item.amount))
                        ProgressView(value: Double(abs(item.amount)) / Double(peak))
                            .tint(item.amount < 0 ? skin.counter : skin.accent).accessibilityHidden(true)
                    }
                }
            }.cloudSurface()
        }
    }

    private func pair(_ name: String, _ amount: String) -> some View {
        let layout = type.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                              : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        return layout {
            Text(name)
            if !type.isAccessibilitySize { Spacer(minLength: 0) }
            Text(amount).fontWeight(.semibold).monospacedDigit().fixedSize(horizontal: false, vertical: true)
        }.font(.subheadline).accessibilityElement(children: .combine)
    }

    private func history(_ points: [BoardFacts.Point], _ block: BoardDraft.Block) -> some View {
        let counted = points.filter { $0.status == .met || $0.status == .missed }
        let hit = counted.filter { $0.status == .met }.count
        let text = counted.isEmpty ? cm("Monthly figures", "Monatswerte") :
            cm("Met in \(hit) of \(counted.count) assessed months", "In \(hit) von \(counted.count) gewerteten Monaten erreicht")
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 13) {
                ForEach(points, id: \.month) { point in
                    VStack(alignment: .leading, spacing: 3) {
                        pair(BoardFacts.label(point.month), point.actual.map(facts.amount) ?? "—")
                        if point.status != .observed {
                            Text(facts.caption(point, block)).font(.footnote).foregroundStyle(skin.quiet)
                        }
                    }
                }
            }.padding(.top, 6)
        } label: { Text(text).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true) }
        .tint(skin.text).accessibilityIdentifier("board-history")
    }
}
