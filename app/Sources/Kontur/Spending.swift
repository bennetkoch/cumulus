import KonturCore
import SwiftUI

struct SpendingView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject private var m: Workspace
    @State private var sorting = 0
    private var ranking: [Bucket] {
        m.data.categories.sorted { a, b in
            let av = sorting == 1 ? a.change : net(a)
            let bv = sorting == 1 ? b.change : net(b)
            return av == bv ? a.id < b.id : av > bv
        }
    }
    private func net(_ b: Bucket) -> Int { m.selectedMonth.map { b.net[$0] } ?? b.total }
    private var total: Int { m.selectedMonth.map { m.data.totals[$0] } ?? m.data.totals.reduce(0, +) }
    private var caption: String {
        if let x = m.selectedMonth { return m.month(m.data.months[x], year: true, long: true) }
        return konturText("Gesamter Zeitraum")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            if !m.data.canCompare && m.selectedMonth == nil {
                if m.data.review + m.data.unclassified > 0 {
                    HStack {
                        Text(konturText("Noch nicht zugeordnet")).fontWeight(.medium)
                        Spacer()
                        Action(konturText("Buchungen prüfen"), "list.bullet", .solid) { m.panel = .review }
                    }.padding(17).card(skin.tile, stroke: false)
                }
            }
            HStack(spacing: 30) {
                VStack(alignment: .leading, spacing: 9) {
                    Text(caption).font(.system(size: 14, weight: .medium)).foregroundStyle(skin.quiet)
                    Text(m.data.categories.isEmpty ? konturText("Noch keine Käufe") : m.amount(total, full: true)).numeric(
                        32, .semibold
                    ).lineLimit(1).minimumScaleFactor(0.6)
                    if let i = m.selectedMonth {
                        Text((KonturLanguage.english ? "\(m.data.counts[i]) purchases" : "\(m.data.counts[i]) Käufe")).muted()
                    } else if m.data.canCompare {
                        Text("Ø " + m.amount(total / 6, full: true) + konturText(" im Monat")).muted()
                    } else {
                        Text(konturText("Nur erfasste Buchungen")).muted()
                    }
                    Spacer()
                    Action(m.selectedMonth == nil ? konturText("Letzter Monat") : konturText("Alle Monate"), "calendar", .outline) {
                        m.selectMonth(m.selectedMonth == nil ? 5 : nil)
                    }
                }.frame(width: 241, alignment: .leading)
                SpendBars()
            }.padding(24).frame(height: 215).card(skin.tile, stroke: false)
            HStack {
                Text(konturText("Kategorien")).subheading()
                Spacer()
                if m.data.canCompare && m.selectedMonth == nil {
                    Picker(konturText("Sortieren"), selection: $sorting) {
                        Text(konturText("Nach Betrag")).tag(0)
                        Text(konturText("Nach Anstieg")).tag(1)
                    }.labelsHidden().pickerStyle(.segmented).frame(width: 253)
                }
            }
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Eyebrow(konturText("Bereich")).frame(width: 210, alignment: .leading)
                    Eyebrow(konturText("Verlauf")).frame(maxWidth: .infinity, alignment: .leading)
                    Eyebrow(konturText("Käufe")).frame(width: 65, alignment: .trailing)
                    if m.data.canCompare && m.selectedMonth == nil {
                        Eyebrow(konturText("Δ pro Monat")).frame(width: 115, alignment: .trailing)
                            .help(konturText("Durchschnitt der letzten drei Monate abzüglich der ersten drei"))
                    }
                    Eyebrow(konturText("Netto")).frame(width: 116, alignment: .trailing)
                    Spacer().frame(width: 12)
                }.padding(.bottom, 12)
                ForEach(ranking) { b in
                    Rule()
                    TapRow(select: { m.detail(b.category) }) {
                        HStack(spacing: 14) {
                            HStack(spacing: 12) {
                                Glyph(group: b.category, size: 32)
                                Text(b.category.displayTitle).font(.system(size: 14, weight: .medium))
                            }.frame(width: 210, alignment: .leading)
                            MiniBars(values: b.net, selected: m.selectedMonth).frame(height: 24).frame(
                                maxWidth: .infinity, alignment: .leading)
                            let count = m.selectedMonth.map { b.purchases[$0] } ?? b.purchases.reduce(0, +)
                            Text(String(count)).numeric(13, .regular).foregroundStyle(skin.quiet).frame(
                                width: 65, alignment: .trailing)
                            if m.data.canCompare && m.selectedMonth == nil {
                                Text(m.amount(b.change, signed: true)).numeric(13, .medium).foregroundStyle(
                                    b.change > 0 ? skin.signal : (b.change < 0 ? skin.accent : skin.quiet)
                                ).frame(width: 115, alignment: .trailing)
                            }
                            Text(m.amount(net(b), full: true)).numeric().lineLimit(1).minimumScaleFactor(0.55).frame(
                                width: 116, alignment: .trailing)
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(skin.quiet)
                                .frame(width: 12)
                        }.frame(height: 56)
                    }
                }
                Rule()
            }
            if m.data.categories.isEmpty {
                Text(konturText("Ungeklärte Buchungen, Umbuchungen und Vormerkungen fließen nicht in die Ausgaben ein.")).muted()
            }
            if m.data.canCompare && m.selectedMonth == nil {
                Text(
                    konturText("Δ vergleicht den Monatsdurchschnitt der letzten drei Monate mit den drei Monaten davor. Erstattungen mindern den Nettobetrag.")
                ).muted()
            }
        }.onChange(of: m.selectedMonth) { _, index in if index != nil { sorting = 0 } }
    }
}

struct SpendBars: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @State private var over: Int?
    var body: some View {
        let ceiling = Double(m.data.totals.map { abs($0) }.max() ?? 0)
        HStack(alignment: .bottom, spacing: 10) {
            ForEach(0..<6, id: \.self) { i in
                let sum = m.data.totals[i]
                let present = m.data.observedAccounts[i] > 0
                let picked = m.selectedMonth == i
                Button {
                    m.selectMonth(picked ? nil : i)
                } label: {
                    VStack(spacing: 9) {
                        Text(present ? m.amount(sum) : "–").numeric(12).lineLimit(1).minimumScaleFactor(0.5)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(
                                sum < 0
                                    ? skin.signal
                                    : (picked || over == i
                                        ? skin.accent : (i == 5 ? skin.accent : skin.counter.opacity(0.6)))
                            )
                            .frame(maxWidth: 52).frame(height: max(3, Double(abs(sum)) * 110 / max(1, ceiling)))
                            .opacity(present ? 1 : 0)
                        Text(m.month(m.data.months[i])).font(.system(size: 13, weight: picked ? .semibold : .regular))
                            .foregroundStyle(picked ? skin.accent : skin.quiet)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom).contentShape(Rectangle())
                }.buttonStyle(.plain).disabled(!present).onHover { state in over = state ? i : nil }
                    .help(
                        m.month(m.data.months[i], long: true) + " · "
                            + (present ? m.amount(sum, full: true) : konturText("Keine Daten")))
            }
        }
    }
}

struct MiniBars: View {
    @Environment(\.konturPalette) private var skin
    let values: [Int]
    var selected: Int? = nil
    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(values.indices, id: \.self) { i in
                let value = values[i]
                RoundedRectangle(cornerRadius: 2)
                    .fill(
                        value < 0
                            ? skin.signal
                            : (selected == i
                                ? skin.accent : (i < 3 ? skin.counter.opacity(0.54) : skin.accent.opacity(0.82)))
                    )
                    .frame(
                        width: 9,
                        height: max(2, Double(abs(value)) * 24 / Double(max(1, values.map { abs($0) }.max() ?? 0)))
                    )
                    .opacity(value == 0 ? 0.25 : 1)
            }
        }
    }
}

struct RecurringView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        let candidates = m.summary.repeats
        let changed = candidates.filter { $0.difference != 0 }.count
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 15) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(konturText("Wiederkehrend im letzten Monat")).font(.system(size: 14, weight: .medium)).foregroundStyle(
                        skin.headerNote)
                    Text(m.amount(m.data.repeatCost, full: true)).numeric(32, .semibold).foregroundStyle(skin.headerText)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Text((KonturLanguage.english ? "\(candidates.count) patterns · \(changed) changed" : "\(candidates.count) Muster · \(changed) mit Änderung")).font(.system(size: 13))
                        .foregroundStyle(skin.onHeader)
                }.padding(23).frame(maxWidth: .infinity, alignment: .leading).card(skin.header, stroke: false)
                VStack(alignment: .leading, spacing: 10) {
                    Text(cm("Spot a price change?", "Eine Preisänderung entdeckt?")).font(.headline)
                    Text(cm("Open a category to check the charges. Ask your agent to explain changes in your monthly totals.",
                            "Öffne eine Kategorie für die Buchungen. Frag deinen Agenten, wie sich die monatlichen Summen verändern."))
                        .muted().fixedSize(horizontal: false, vertical: true)
                    Action(konturText("Agent fragen"), "arrow.up.right", .outline) { m.section = .agents }
                }.padding(20).frame(maxWidth: .infinity, alignment: .leading).card(skin.tile, stroke: false)
            }
            HStack {
                Text(konturText("Monatliche Abbuchungen")).subheading()
                Spacer()
            }
            if candidates.isEmpty {
                Blurb(
                    title: konturText("Noch kein wiederkehrendes Muster"),
                    copy:
                        konturText("Cumulus sucht gleichartige Abbuchungen beim selben Anbieter in mindestens drei aufeinanderfolgenden Monaten.")
                )
            } else {
                VStack(spacing: 0) {
                    ForEach(candidates) { item in
                        Rule()
                        HStack(spacing: 15) {
                            TapRow(select: { m.detail(item.category) }) {
                                HStack(spacing: 12) {
                                    Glyph(group: item.category)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.merchant).lineLimit(1).fontWeight(.medium)
                                        Text(item.category.displayTitle + (KonturLanguage.english ? " · \(item.history.count) months" : " · \(item.history.count) Monate")).muted(12)
                                    }
                                    Spacer()
                                    if item.difference != 0 {
                                        StatusPill(
                                            text: m.amount(item.difference, signed: true),
                                            symbol: item.difference > 0 ? "arrow.up.right" : "arrow.down.right",
                                            color: item.difference > 0 ? skin.signal : skin.accent)
                                    }
                                    MiniBars(values: item.history).frame(width: 100)
                                    Text(m.amount(item.current, full: true)).numeric(14, .medium).frame(
                                        width: 109, alignment: .trailing)
                                    Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(
                                        skin.quiet)
                                }.frame(height: 60)
                            }
                        }
                    }
                    Rule()
                }
            }
            Text(cm("Similar charges from the same merchant for three consecutive months can indicate a recurring cost.",
                    "Ähnliche Abbuchungen beim selben Anbieter in drei aufeinanderfolgenden Monaten können auf Fixkosten hinweisen."))
                .muted().lineSpacing(3)
        }
    }
}
