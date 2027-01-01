import KonturCore
import SwiftUI

struct MonthView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        let facts = BoardFacts(m.book)
        let index = m.selectedMonth ?? max(0, facts.months.count - 1)
        if facts.months.indices.contains(index) {
            let row = facts.months[index]
            VStack(alignment: .leading, spacing: 21) {
                HStack(alignment: .center, spacing: 30) {
                    VStack(alignment: .leading, spacing: 11) {
                        Text(BoardFacts.label(row.month)).font(.title3.weight(.medium))
                        Text(row.observed > 0 ? m.amount(row.spending, full: true) : "—")
                            .numeric(53, .bold).lineLimit(1).minimumScaleFactor(0.45)
                        Text(cm("Spending after refunds", "Ausgaben nach Erstattungen")).foregroundStyle(skin.quiet)
                        if row.observed > 0 {
                            Text(cm("Income ", "Einnahmen ") + m.amount(row.income, full: true))
                            Text(cm("After expenses ", "Nach Ausgaben ") + m.amount(row.margin, full: true))
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    SpendBars().frame(width: 435, height: 175)
                }.padding(24).card(skin.tile)
                if row.observed < facts.accounts || !row.closed || row.excluded > 0 {
                    Label(row.observed == 0 ? cm("No data", "Keine Daten")
                        : row.observed < facts.accounts ? cm("Missing account data", "Kontodaten fehlen")
                        : cm("Provisional · posted entries only", "Vorläufig · nur gebuchte Posten"),
                        systemImage: "info.circle").foregroundStyle(skin.quiet)
                }
                let boards = m.notebook.boards.map(\.draft)
                let items = boards.isEmpty ? [m.macSurface.latest].compactMap { $0 } : boards
                ForEach(items.filter { $0.blocks.contains(where: \.tracksGoal) }, id: \.id) { board in
                    VStack(alignment: .leading, spacing: 13) {
                        Text(verbatim: board.title).subheading().fixedSize(horizontal: false, vertical: true)
                        ForEach(Array(board.blocks.filter(\.tracksGoal).enumerated()), id: \.offset) { _, block in
                            let point = facts.evaluate(block)[index]
                            HStack {
                                Text(facts.title(block)).fontWeight(.medium)
                                Spacer()
                                Text(point.actual.map(facts.amount) ?? "—")
                                Text("/ " + facts.amount(block.amount ?? 0)).foregroundStyle(skin.quiet)
                                Text(facts.caption(point, block))
                                    .foregroundStyle(point.status == .missed ? skin.signal : skin.quiet)
                                    .frame(minWidth: 170, alignment: .trailing)
                            }
                            Rule()
                        }
                    }.padding(21).card(skin.tile)
                }
                HStack {
                    Action(cm("Ask your agent", "Agent fragen"), "arrow.up.right", .solid) { m.section = .agents }
                    Action(cm("Dashboards", "Dashboards"), "square.grid.2x2", .outline) { m.section = .lab }
                }
            }
        }
    }
}

struct ConfirmMonth: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @State private var complete = false
    var body: some View {
        if let status = m.followUp {
            VStack(alignment: .leading, spacing: 17) {
                Text(m.month(status.month, year: true, long: true)).subheading()
                Text(
                    konturText("Alle Auszüge und Erstattungen der ausgewählten Konten müssen eingelesen sein. Achte besonders auf interne Überweisungen und Kartenausgleiche.")
                ).lineSpacing(3)
                Toggle(konturText("Ich habe die Vollständigkeit des Monats geprüft."), isOn: $complete)
                HStack {
                    Action(konturText("Zurück"), nil, .light) { m.panel = nil }
                    Spacer()
                    Action(konturText("Abgleich bestätigen"), "checkmark", .solid) {
                        m.verifyDecision(true)
                        m.panel = nil
                    }.disabled(!complete)
                }
            }
        }
    }
}
