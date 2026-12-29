import KonturCore
import SwiftUI

struct CategoryDetails: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @Environment(\.dismiss) var dismiss
    @State var needle = ""
    private var merchants: [(key: String, name: String, total: Int, count: Int)] {
        let rows = m.book.expenses.filter { $0.category == m.selected }
        return Dictionary(grouping: rows, by: \.normalized).compactMap { key, items in
            guard let first = items.first, needle.isEmpty || first.merchant.localizedCaseInsensitiveContains(needle)
            else { return nil }
            return (key, first.merchant, items.reduce(0) { $0 + $1.expense }, items.count)
        }.sorted { a, b in a.2 == b.2 ? a.0 < b.0 : a.2 > b.2 }
    }
    var body: some View {
        if let b = m.data.categories.first(where: { $0.category == m.selected }) {
            HStack(spacing: 7) {
                ForEach(0..<6, id: \.self) { i in
                    VStack(spacing: 5) {
                        Text(m.month(m.data.months[i])).muted(12)
                        Text(m.amount(b.net[i])).numeric(13, .semibold).lineLimit(1).minimumScaleFactor(0.55)
                    }.frame(maxWidth: .infinity).padding(.vertical, 10).card(
                        i < 3 ? skin.tile : skin.wash, stroke: false, r: 10)
                }
            }
            if m.data.canCompare, let x = b.drivers {
                let change = x.visits + x.ticket + x.refunds
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text(konturText("Letzte drei Monate im Vergleich")).fontWeight(.semibold)
                        Spacer()
                        Text(m.amount(change, signed: true)).numeric(16, .semibold)
                    }
                    breakdown((KonturLanguage.english ? "Purchase count · \(x.countBefore) → \(x.countAfter)" : "Anzahl der Käufe · \(x.countBefore) → \(x.countAfter)"), x.visits)
                    breakdown(konturText("Ø je Kauf · ") + m.amount(x.basketBefore) + " → " + m.amount(x.basketAfter), x.ticket)
                    if x.refunds != 0 { breakdown(konturText("Erstattungen"), x.refunds) }
                    Text(
                        konturText("Die Häufigkeit wird mit dem früheren Durchschnitt bewertet. Ein anderer Warenkorb kann den Ø verändern.")
                    ).muted(12).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                }.padding(15).card()
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(konturText("Anbieter")).fontWeight(.semibold)
                    Spacer()
                    TextField(konturText("Suchen"), text: $needle).textFieldStyle(.roundedBorder).frame(width: 180)
                }
                let matches = merchants
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(matches, id: \.key) { item in
                            HStack(spacing: 10) {
                                Text(item.name).lineLimit(1).help(item.name)
                                Text("×\(item.count)").muted(12)
                                Spacer()
                                Text(m.amount(item.total, full: true)).numeric(13, .medium)
                                Menu {
                                    ForEach(Cluster.allCases) { c in
                                        Button(c.displayTitle) { m.correct(item.key, to: c) }.disabled(c == b.category)
                                    }
                                } label: {
                                    Text(konturText("Zuordnen"))
                                }.frame(width: 106).disabled(item.key.isEmpty)
                            }.frame(height: 39)
                            Rule()
                        }
                        if matches.isEmpty { Text(konturText("Kein Treffer")).muted() }
                    }
                }.frame(height: min(118, CGFloat(max(1, matches.count)) * 40))
                Text(
                    konturText("Eine Zuordnung gilt für alle erkannten Käufe und Erstattungen dieses Anbieters in der aktuellen Datei.")
                ).muted(12).lineSpacing(2)
            }
        } else {
            Text(konturText("Keine Ausgaben mehr in dieser Kategorie.")).muted()
        }
        HStack {
            if m.hasUndo { Action(konturText("Rückgängig"), "arrow.uturn.backward", .outline) { m.undo() } }
            Spacer()
            if m.selected.adjustable && !m.goal.protect.contains(m.selected) {
                Action(konturText("Schützen"), "lock", .outline) {
                    m.applyLocks(m.goal.protect.union([m.selected]))
                    dismiss()
                }
            }
            Action(konturText("Fertig"), nil, .solid) { dismiss() }
        }
    }
    func breakdown(_ text: String, _ n: Int) -> some View {
        HStack {
            Text(text).muted()
            Spacer()
            Text(m.amount(n, signed: true)).numeric(13, .medium)
        }
    }
}
struct PlanLine: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let name: String
    let plan: Plan
    var active = false
    var body: some View {
        HStack(spacing: 13) {
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.system(size: 15, weight: .semibold))
                Text(
                    (KonturLanguage.english ? "Up to \(plan.goal.pace.percent)% · \(plan.steps.count) " : "Bis \(plan.goal.pace.percent) % · \(plan.steps.count) ")
                        + (plan.steps.count == 1 ? konturText("Bereich") : konturText("Bereiche"))
                ).muted(12)
            }.frame(maxWidth: .infinity, alignment: .leading)
            column("Plan", m.amount(plan.planned))
            column(konturText("Ø simuliert"), m.amount(plan.average))
            column(konturText("Im Ziel"), (KonturLanguage.english ? "\(plan.hits) of 3" : "\(plan.hits) von 3"))
            Image(systemName: active ? "checkmark.circle.fill" : "circle").foregroundStyle(
                active ? skin.accent : skin.quiet
            ).font(.system(size: 17))
        }.padding(16).card(active ? skin.wash : skin.tile).contentShape(Rectangle())
    }
    func column(_ key: String, _ value: String) -> some View {
        VStack(alignment: .trailing, spacing: 5) {
            Text(key).muted(12)
            Text(value).numeric(14).lineLimit(1).minimumScaleFactor(0.65)
        }.frame(width: 90, alignment: .trailing)
    }
}
struct Alternatives: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @Environment(\.dismiss) var dismiss
    var body: some View {
        Text(
            konturText("Alle Varianten verfolgen dein Ziel von ") + m.amount(m.goal.target)
                + konturText(" im Monat mit denselben geschützten Bereichen. Wähle die Intensität, die zu dir passt.")
        ).muted(14).lineSpacing(3)
        VStack(spacing: 9) {
            ForEach(Pace.allCases) { p in
                let goal = Goal(target: m.goal.target, pace: p, protect: m.goal.protect)
                Button {
                    m.applyPace(p)
                    dismiss()
                } label: {
                    PlanLine(name: p.displayTitle, plan: m.data.plan(goal), active: m.goal.pace == p)
                }.buttonStyle(.plain)
            }
        }
        Text(konturText("Gleiche Ergebnisse sind möglich. Cumulus nutzt stärkere Einschnitte nur, wenn sie den Plan verbessern."))
            .muted()
    }
}
struct Proposal: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @Environment(\.dismiss) var dismiss
    var body: some View {
        if let next = m.proposal, m.active {
            let p = m.data.plan(next)
            PlanLine(name: konturText("Aktuell · ") + m.amount(m.goal.target), plan: m.plan, active: true)
            PlanLine(name: konturText("Vorschlag · ") + m.amount(next.target), plan: p)
            Text(
                konturText("Geschützt bleiben ")
                    + (next.protect.isEmpty
                        ? konturText("die festen Bereiche") : next.protect.map { $0.displayTitle }.sorted().joined(separator: ", "))
                    + "."
            ).muted()
            ForEach(p.steps) { step in
                HStack {
                    Glyph(group: step.category, size: 25)
                    Text(step.category.displayTitle)
                    Spacer()
                    Text(konturText("Limit ") + m.amount(step.cap)).numeric(14, .medium)
                }
            }
            HStack {
                Action(konturText("Verwerfen")) {
                    m.discardProposal()
                    dismiss()
                }
                Spacer()
                Action(konturText("Diesen Plan übernehmen"), "checkmark", .solid) {
                    guard m.active, m.proposal == next else {
                        dismiss()
                        return
                    }
                    m.update(next)
                    m.discardProposal()
                    m.section = .plan
                    dismiss()
                }
            }
        } else {
            Text(konturText("Dieser Vorschlag ist nicht mehr freigegeben.")).muted()
        }
    }
}
