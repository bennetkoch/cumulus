import KonturCore
import SwiftUI

struct RoutineView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var choices: [Cluster] {
        Habit.types.filter { c in
            !m.goal.protect.contains(c) && m.data.categories.contains { $0.category == c && $0.canPlan }
        }
    }
    var body: some View {
        let input = m.combined
        VStack(alignment: .leading, spacing: 20) {
            if !m.data.canCompare || choices.isEmpty {
                Blurb(
                    title: konturText("Keine vergleichbaren Gewohnheiten"),
                    copy:
                        konturText("Für die Kombination braucht Cumulus sechs beobachtete Monate und regelmäßig wiederkehrende, veränderbare Käufe. Deine Prioritäten bleiben geschützt.")
                )
            } else {
                if let result = m.data.optimize(input, goal: m.goal) {
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text(result.covered ? konturText("Kleinste passende Kombination") : konturText("Beste Annäherung")).fontWeight(
                                .medium
                            ).foregroundStyle(skin.alternate)
                            Text((KonturLanguage.english ? "Replace \(result.count) purchases" : "\(result.count) Käufe ersetzen")).numeric(27, .semibold).minimumScaleFactor(0.65)
                                .lineLimit(1)
                            if result.changes.isEmpty {
                                Text(konturText("Unter diesen Annahmen rechnet sich keine Änderung.")).font(.system(size: 14))
                            } else {
                                ForEach(result.changes) { change in
                                    HStack {
                                        Image(systemName: change.substitute.category.symbol).frame(width: 20)
                                        Text("\(change.count) × " + change.substitute.category.displayTitle)
                                        Spacer()
                                        Text(konturText("je ") + m.amount(change.substitute.cost)).foregroundStyle(skin.onHeader)
                                    }.font(.system(size: 14))
                                }
                            }
                        }.foregroundStyle(skin.headerText).padding(21).frame(
                            maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading
                        ).card(skin.header, stroke: false)
                        VStack(alignment: .leading, spacing: 11) {
                            HStack {
                                Text(konturText("Gegenprobe")).subheading()
                                Spacer()
                                StatusPill(
                                    text: (KonturLanguage.english ? "On target in \(result.hits) of 3" : "\(result.hits) von 3 im Ziel"), symbol: "flag",
                                    color: result.hits == 3 ? skin.accent : skin.signal)
                            }
                            ForEach(0..<3, id: \.self) { i in
                                HStack {
                                    Text(m.month(m.data.months[i + 3])).muted().frame(width: 33, alignment: .leading)
                                    let net = result.net[i]
                                    let ratio = min(1, max(0, Double(net) / Double(m.goal.target)))
                                    GeometryReader { g in
                                        Capsule().fill(skin.edge).overlay(alignment: .leading) {
                                            Capsule().fill(net >= m.goal.target ? skin.accent : skin.signal).frame(
                                                width: g.size.width * ratio)
                                        }
                                    }.frame(height: 7)
                                    Text(m.amount(net, full: true)).numeric(13).frame(
                                        width: 100, alignment: .trailing)
                                }
                            }
                            HStack {
                                Text(konturText("Nach Ersatzkosten")).muted()
                                Spacer()
                                Text("Ø " + m.amount(result.average, full: true)).numeric(16, .semibold)
                            }
                        }.padding(21).frame(maxWidth: .infinity, maxHeight: .infinity).card()
                    }.fixedSize(horizontal: false, vertical: true)
                    let previous = result.frontier.last(where: { $0.count < result.count })
                    HStack(alignment: .center, spacing: 14) {
                        Image(systemName: "arrow.triangle.branch").font(.system(size: 22)).foregroundStyle(
                            skin.accent)
                        Text(note(result, previous)).font(.system(size: 13)).lineSpacing(3).fixedSize(
                            horizontal: false, vertical: true)
                        Spacer()
                        if m.book.origin == .workspace {
                            Text(konturText("Nur in dieser Sitzung")).muted(12)
                        } else if m.notebook.scenario != input {
                            Action(konturText("Merken"), "bookmark", .outline) { m.rememberScenario() }.help(
                                konturText("Annahmen für diese Kontenauswahl übernehmen"))
                        } else {
                            Text(m.book.isDemo ? konturText("In der Demo") : (m.dirty ? konturText("Noch sichern") : konturText("Gespeichert"))).muted(12)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text(konturText("Deine Annahmen")).subheading()
                        Spacer()
                        Text((KonturLanguage.english ? "Up to \(input.maximum) in total per month" : "Insgesamt bis zu \(input.maximum) pro Monat")).muted()
                        Stepper(
                            konturText("Monatsgrenze"),
                            value: Binding(
                                get: { input.maximum },
                                set: { value in
                                    var next = input
                                    next.maximum = value
                                    m.routine = next
                                }), in: 1...24
                        ).labelsHidden()
                    }
                    HStack {
                        Eyebrow(konturText("Bereich"))
                        Spacer()
                        Eyebrow(konturText("Höchstens pro Monat")).frame(width: 180, alignment: .trailing)
                        Eyebrow(konturText("Ersatz je Kauf")).frame(width: 190, alignment: .trailing)
                    }
                    ForEach(choices) { cluster in
                        Rule()
                        AssumptionRow(cluster: cluster)
                    }
                }.padding(20).card()
                Text(
                    konturText("Cumulus wählt anhand der ersten drei Monate möglichst wenige Käufe, die du durch Alternativen ersetzen könntest. Es gelten die damaligen durchschnittlichen Kaufbeträge, begrenzt durch die Nettoausgaben. Die Gegenprobe nutzt die letzten drei Monate. Das ist eine eigene Variante. Bitte nicht zum Sparplan addieren.")
                ).muted(12).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
    func note(_ r: RoutineResult, _ previous: RoutineResult.Point?) -> String {
        let target = m.amount(m.goal.target)
        if r.count == 0 { return konturText("Probiere niedrigere Ersatzkosten oder einen anderen Bereich.") }
        let before =
            previous.map { (KonturLanguage.english ? "With \($0.count) replacements, the maximum was \(m.amount($0.minimum)). " : "Bei \($0.count) Ersatzkäufen waren es höchstens \(m.amount($0.minimum)). ") } ?? ""
        return konturText("In den ersten drei Monaten lag der niedrigste Effekt bei ") + m.amount(r.trainingMinimum) + ". "
            + before + konturText("Ziel ") + target + "."
    }
}
private struct AssumptionRow: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let cluster: Cluster
    var choice: Substitute? { m.combined.options.first { $0.category == cluster } }
    func update(_ item: Substitute?) {
        var draft = m.combined
        draft.options.removeAll { $0.category == cluster }
        if let item { draft.options.append(item) }
        m.routine = draft
    }
    var body: some View {
        HStack {
            Toggle(
                cluster.displayTitle,
                isOn: Binding(
                    get: { choice != nil },
                    set: { value in
                        update(value ? Substitute(cluster, maximum: 2, cost: 0) : nil)
                    })
            ).fontWeight(.medium)
            Spacer()
            if let current = choice {
                HStack {
                    Text("\(current.maximum) ×").numeric()
                    Stepper(
                        konturText("Maximale Anzahl"),
                        value: Binding(
                            get: { current.maximum },
                            set: { value in
                                var changed = current
                                changed.maximum = value
                                update(changed)
                            }), in: 1...12
                    ).labelsHidden()
                }.frame(width: 180, alignment: .trailing)
                HStack {
                    Text(m.amount(current.cost, full: true)).numeric()
                    Stepper(
                        konturText("Kosten je Alternative"),
                        value: Binding(
                            get: { current.cost },
                            set: { value in
                                var changed = current
                                changed.cost = value
                                update(changed)
                            }), in: Habit.costRange, step: 50
                    ).labelsHidden()
                }.frame(width: 190, alignment: .trailing)
            } else {
                Text(konturText("Unverändert")).muted()
            }
        }.frame(minHeight: 25)
    }
}
