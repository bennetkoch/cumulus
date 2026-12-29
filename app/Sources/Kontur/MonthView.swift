import KonturCore
import SwiftUI

struct MonthView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @State private var discard = false
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if let item = m.chosen, let status = m.followUp {
                HStack {
                    if m.notebook.matching.count > 1 {
                        Menu(m.month(item.month, year: true, long: true)) {
                            ForEach(m.notebook.matching) { choice in
                                Button(m.month(choice.month, year: true, long: true)) { m.focus(choice.id) }
                            }
                        }.fixedSize()
                    } else {
                        Text(m.month(item.month, year: true, long: true)).subheading()
                    }
                    Spacer()
                    if m.book.isDemo {
                        Action(m.trialMonth ? konturText("Zum Monatsanfang") : konturText("Monatsende ausprobieren"), "arrow.right", .outline)
                        { m.demoFollowUp() }
                    } else if m.dirty {
                        Action(konturText("Monat speichern"), "lock", .solid) { m.panel = .storage }
                    } else if status.state == .confirm || status.state == .changed {
                        Action(konturText("Monat prüfen"), "calendar", .solid) { m.panel = .confirm }
                    } else {
                        Action(konturText("Auszug ergänzen"), "plus", .outline) { m.chooseFile() }
                    }
                }
                MonthHeader(status: status)
                HStack {
                    Text(konturText("Deine Vereinbarung")).subheading()
                    Spacer()
                    Text(konturText("Grundlage bis ") + m.month(item.through, year: true)).muted()
                }
                VStack(spacing: 0) {
                    ForEach(status.lines) { row in
                        Rule()
                        MonthLine(row: row, observed: status.state != .waiting && status.missing == 0)
                    }
                    Rule()
                }
                HStack(alignment: .top) {
                    Text(
                        konturText("Verglichen werden nur diese Kategorien. Geringere Ausgaben zeigen weder eine Überweisung noch den Zuwachs deines Kontostands.")
                    ).muted(13).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 18)
                    if item.demo || item.month > Book.shift(Book.previousMonth, 1) {
                        if discard {
                            Action(konturText("Behalten"), nil, .light) { discard = false }
                            Action(konturText("Plan lösen"), nil, .outline) {
                                m.verifyDecision(false)
                                discard = false
                            }
                        } else {
                            Button(konturText("Plan ändern")) { discard = true }.buttonStyle(.plain).foregroundStyle(skin.accent)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 15) {
                    Image(systemName: "flag").font(.system(size: 26)).foregroundStyle(skin.onHeader)
                    Text(konturText("Was möchtest du nächsten Monat ausprobieren?")).font(.system(size: 26, weight: .semibold))
                        .tracking(-0.7)
                    Text(
                        konturText("Wähle einen Sparplan aus. Cumulus hält die Limits fest und zeigt dir nach dem nächsten Import, was sich verändert hat.")
                    ).lineSpacing(3)
                    if !m.plan.steps.isEmpty {
                        HStack {
                            Action(
                                m.book.isDemo ? konturText("Mit Beispielen testen") : konturText("Aktuellen Plan festhalten"), "flag", .solid
                            ) { m.pin() }
                            Action(konturText("Zum Sparplan"), "arrow.right", .outline) { m.section = .plan }
                        }
                    } else {
                        Action(konturText("Zur Auswertung"), "arrow.right", .solid) { m.section = .plan }
                    }
                }.foregroundStyle(skin.headerText).frame(maxWidth: .infinity, alignment: .leading).padding(30).card(
                    skin.header, stroke: false)
                if !m.notebook.commitments.isEmpty {
                    Text(
                        konturText("Für eine andere Kontenauswahl liegen bereits Pläne vor. Wähle die zugehörigen Konten, um sie zu sehen.")
                    ).muted()
                }
            }
        }.onChange(of: m.chosen?.id) { _, _ in discard = false }
    }
}
private struct MonthHeader: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let status: FollowUp
    var summary: String {
        switch status.state {
        case .example: konturText("Fiktives Monatsende")
        case .checked: konturText("Von dir abgeglichen")
        case .waiting: konturText("Dein Monatsziel")
        case .tracking: konturText("Der Monat läuft")
        case .confirm: konturText("Bereit zum Abgleich")
        case .changed: konturText("Neue Buchungen oder Korrekturen")
        case .partial: konturText("Hier fehlt noch etwas")
        }
    }
    var note: String {
        switch status.state {
        case .example, .checked:
            let difference = status.difference ?? 0
            let gap = status.goal.target - difference
            if gap > 0 { return (KonturLanguage.english ? "You’re \(m.amount(gap)) short of your \(m.amount(status.goal.target)) goal." : "Zum Ziel von \(m.amount(status.goal.target)) fehlen \(m.amount(gap)).") }
            return (KonturLanguage.english ? "You reached your \(m.amount(status.goal.target)) goal in these categories." : "Dein Ziel von \(m.amount(status.goal.target)) ist in diesen Kategorien erreicht.")
        case .waiting:
            return m.book.isDemo
                ? konturText("Probiere aus, wie Cumulus einen späteren Auszug mit diesem Plan vergleicht.")
                : konturText("Die Limits stehen fest. Sobald du Buchungen für diesen Monat einliest, siehst du hier den Verlauf.")
        case .tracking: return konturText("Gebuchte Beträge bis zum letzten Import. Ein Ergebnis gibt es erst nach Monatsende.")
        case .partial:
            return
                (KonturLanguage.english ? "\(status.missing) accounts without confirmed entries and \(status.unresolved) unresolved transactions. The result stays open until you review them." : "\(status.missing) Konten ohne bestätigte Einträge und \(status.unresolved) offene Buchungen. Das Ergebnis bleibt bis zur Klärung offen.")
        case .changed: return konturText("Seit dem Abgleich hat sich der Auszug geändert. Prüfe den Monat noch einmal.")
        case .confirm:
            return
                konturText("Bestätige einmal, dass die ausgewählten Konten und alle zugehörigen Auszüge für diesen Monat vollständig sind.")
        }
    }
    var body: some View {
        HStack(alignment: .center, spacing: 30) {
            VStack(alignment: .leading, spacing: 12) {
                Text(summary).font(.system(size: 15, weight: .medium)).foregroundStyle(skin.alternate)
                let delta = status.difference
                Text(m.amount(abs(delta ?? status.goal.target)) + (delta.map { $0 < 0 ? konturText(" mehr") : konturText(" weniger") } ?? ""))
                    .numeric(37, .semibold).lineLimit(1).minimumScaleFactor(0.6)
                Text(note).font(.system(size: 14)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 13) {
                if let delta = status.difference {
                    let ratio = min(1, max(0, Double(delta) / Double(status.goal.target)))
                    ZStack {
                        Circle().stroke(skin.headerText.opacity(0.12), lineWidth: 11)
                        Circle().trim(from: 0, to: ratio).stroke(
                            skin.onHeader, style: StrokeStyle(lineWidth: 11, lineCap: .round)
                        ).rotationEffect(.degrees(-90))
                        Text("\(Int(ratio * 100)) %").numeric(20, .semibold)
                    }.frame(width: 103, height: 103).padding(.trailing, 18)
                } else if status.state == .confirm || status.state == .changed {
                    Action(konturText("Abgleichen"), "checkmark", .solid) { m.panel = .confirm }
                } else if status.state == .partial {
                    Action(konturText("Prüfen"), "list.bullet", .solid) { m.panel = .review }
                } else {
                    Text(konturText("Geplant")).foregroundStyle(skin.alternate)
                    Text(m.amount(status.planned)).numeric(24, .semibold)
                }
            }
        }.foregroundStyle(skin.headerText).padding(27).card(skin.header, stroke: false)
    }
}
private struct MonthLine: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let row: FollowUp.Line
    let observed: Bool
    var body: some View {
        HStack(spacing: 16) {
            Glyph(group: row.id, size: 39)
            VStack(alignment: .leading, spacing: 5) {
                Text(row.id.displayTitle).fontWeight(.semibold)
                Text(konturText("Typisch ") + m.amount(row.limit.baseline)).muted()
            }.frame(width: 146, alignment: .leading)
            GeometryReader { geo in
                let normal = CGFloat(max(1, max(row.limit.baseline, row.spent)))
                ZStack(alignment: .leading) {
                    Capsule().fill(skin.edge).frame(height: 8)
                    Capsule().fill(observed && row.remaining < 0 ? skin.signal : skin.accent)
                        .frame(width: observed ? CGFloat(max(0, row.spent)) / normal * geo.size.width : 0, height: 8)
                    Rectangle().fill(skin.text).frame(width: 2, height: 16)
                        .offset(x: CGFloat(row.limit.cap) / normal * geo.size.width)
                }.frame(height: 18)
            }.frame(height: 18)
            VStack(alignment: .trailing, spacing: 5) {
                Text(observed ? m.amount(row.spent) : "–").numeric(15, .semibold)
                Text(konturText("Limit ") + m.amount(row.limit.cap)).muted(12)
            }.frame(width: 145, alignment: .trailing)
            if observed {
                Text(m.amount(abs(row.remaining)) + (row.remaining < 0 ? konturText(" drüber") : konturText(" übrig"))).font(
                    .system(size: 13, weight: .medium)
                )
                .foregroundStyle(row.remaining < 0 ? skin.signal : skin.accent).frame(
                    width: 122, alignment: .trailing)
            }
        }.frame(height: 73)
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
