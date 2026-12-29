import KonturCore
import SwiftUI

struct PlanView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if !m.plan.observed {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "calendar.badge.clock").font(.system(size: 29)).foregroundStyle(skin.accent)
                    Text(konturText("Für deinen Vergleich fehlen Monate")).subheading()
                    Text(
                        (KonturLanguage.english ? "Purchases are recorded in \(m.data.observedMonths) of 6 months. The selected accounts are missing \(m.data.missingAccountMonths) monthly periods. Add statements or select a single account." : "In \(m.data.observedMonths) von 6 Monaten sind Käufe erfasst. Für die gewählten Konten fehlen \(m.data.missingAccountMonths) Monatsabschnitte. Ergänze deine Auszüge oder wähle ein einzelnes Konto.")
                    ).muted(14).lineSpacing(3)
                    Action(konturText("Ausgaben ansehen"), "chart.bar.xaxis", .solid) { m.section = .spending }
                }.padding(25).card(skin.tile, stroke: false)
            } else if m.plan.steps.isEmpty {
                Blurb(
                    title: konturText("Keine geeigneten Ausgaben"),
                    copy:
                        konturText("Unter deinen Vorgaben gibt es keine regelmäßig anfallenden, veränderbaren Ausgaben. Passe die Prioritäten an oder prüfe deine Ausgaben.")
                )
                HStack {
                    Action(konturText("Ziel ändern"), "pencil", .solid) { m.panel = .target }
                    PaceSwitch()
                }
            } else {
                PlanHeading()
                PlanShortcuts()
                HStack(alignment: .top, spacing: 52) {
                    LimitsList().frame(maxWidth: .infinity)
                    ReplayCard().frame(width: 335, height: 232)
                }.padding(.top, 10)
            }
            HStack(spacing: 10) {
                Label(konturText("Geschützt"), systemImage: "lock").font(.system(size: 13, weight: .medium)).foregroundStyle(
                    skin.quiet)
                let ordered = Cluster.allCases.filter { m.goal.protect.contains($0) }
                ForEach(ordered.prefix(3)) { category in
                    HStack(spacing: 5) {
                        Image(systemName: category.symbol)
                        Text(category.displayTitle).lineLimit(1)
                    }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 11).padding(.vertical, 7)
                        .background(skin.tile, in: Capsule())
                }
                if ordered.count > 3 { Text("+\(ordered.count-3)").muted() }
                if ordered.isEmpty { Text(konturText("Keine zusätzlichen Bereiche")).muted() }
                Spacer()
                Action(konturText("Prioritäten"), "plus", .outline) { m.panel = .priorities }
            }

        }
    }
}

private struct PlanHeading: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    private var target: String { m.book.isDemo ? Book.shift(m.book.lastMonth, 1) : Book.shift(Book.previousMonth, 2) }
    var body: some View {
        HStack(spacing: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text(konturText("Monatliches Sparpotenzial")).font(.system(size: 15, weight: .medium)).foregroundStyle(skin.quiet)
                Text(m.amount(m.plan.planned)).numeric(74)
                    .lineLimit(1).minimumScaleFactor(0.52)
                let gap = m.plan.planned - m.goal.target
                VStack(alignment: .leading, spacing: 4) {
                    Text(gap == 0 ? konturText("Genau im Ziel") : m.amount(abs(gap)) + (gap < 0 ? konturText(" unter Ziel") : konturText(" über Ziel")))
                        .foregroundStyle(gap < 0 ? skin.signal : skin.text)
                    Text(
                        "\(m.plan.steps.count) " + (m.plan.steps.count == 1 ? konturText("Bereich") : konturText("Bereiche"))
                            + (KonturLanguage.english ? "  ·  up to \(m.goal.pace.percent)%" : "  ·  bis \(m.goal.pace.percent) %")
                    )
                    .foregroundStyle(skin.quiet)
                }.font(.system(size: 16)).lineLimit(1)
                HStack(spacing: 10) {
                    if let saved = m.notebook.matching.first(where: { $0.month == target }) {
                        primary(konturText("Mein Monat"), "flag.fill") {
                            m.focus(saved.id)
                            m.section = .progress
                        }
                    } else {
                        primary(konturText("Für ") + m.month(target, long: true) + konturText(" merken"), "flag") { m.pin() }
                    }
                    Button {
                        m.panel = .target
                    } label: {
                        Label(konturText("Ziel ") + m.amount(m.goal.target), systemImage: "pencil")
                            .font(.system(size: 14, weight: .medium)).lineLimit(1).padding(.horizontal, 17).frame(
                                height: 43
                            )
                            .overlay { Capsule().strokeBorder(skin.text.opacity(0.22)) }.contentShape(Capsule())
                    }.buttonStyle(.plain).help(konturText("Sparziel ändern"))
                }.padding(.top, 11)
            }.frame(minWidth: 450, maxWidth: .infinity, alignment: .leading)
            HomeCards().frame(width: 438, height: 315).padding(.trailing, 12)
        }.frame(maxWidth: .infinity)
    }
    private func primary(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                .padding(.horizontal, 20).frame(height: 44).foregroundStyle(skin.actionText)
                .background { Capsule().fill(skin.action).overlay(Capsule().fill(skin.actionFill)) }.shadow(
                    color: skin.accentShadow, radius: 10 * skin.depth, y: 6 * skin.depth
                )
                .contentShape(Capsule())
        }.buttonStyle(.plain)
    }
}
private struct PlanShortcuts: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        VStack(spacing: 0) {
            Rule()
            HStack(spacing: 26) {
                entry(.orbit, konturText("Agent fragen")) { m.panel = .brief }
                Rectangle().fill(skin.edge).frame(width: 1, height: 40)
                entry(.papers, konturText("Pläne vergleichen")) { m.panel = .alternatives }
                Rectangle().fill(skin.edge).frame(width: 1, height: 40)
                entry(.stack, konturText("Kombination finden")) {
                    m.showCombination = true
                    m.section = .lab
                }
            }.padding(.vertical, 20)
            Rule()
        }
    }
    private func entry(_ icon: KonturArtwork.Shape, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                HorizonGlyph(icon).frame(width: 54, height: 54)
                Text(label).lineLimit(1).font(.system(size: 16, weight: .medium))
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 13)).foregroundStyle(skin.quiet)
            }.frame(maxWidth: .infinity).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}
private struct LimitsList: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(konturText("Monatslimits")).font(.system(size: 21, weight: .medium)).tracking(-0.65)
                Spacer()
                PaceSwitch()
            }.padding(.bottom, 12)
            ForEach(m.plan.steps) { step in
                Rule()
                TapRow(select: { m.detail(step.category) }) {
                    HStack(spacing: 12) {
                        Glyph(group: step.category, size: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.category.displayTitle).font(.system(size: 14.5, weight: .medium))
                            Text(konturText("Typisch ") + m.amount(step.baseline) + konturText(" · Limit ") + m.amount(step.cap)).muted(13)
                                .lineLimit(1).minimumScaleFactor(0.86)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text("−" + m.amount(step.reduction)).numeric(15, .medium).foregroundStyle(skin.accent)
                            .lineLimit(1)
                            .accessibilityLabel(m.amount(step.reduction) + konturText(" weniger"))
                        Image(systemName: "chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(
                            skin.quiet)
                    }.frame(height: 62)
                }.help(step.category.note)
            }
            Rule()
        }
    }
}

struct PaceSwitch: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        HStack(spacing: 2) {
            ForEach(Pace.allCases) { p in
                Button {
                    m.applyPace(p)
                } label: {
                    Text(p.displayTitle).font(.system(size: 13, weight: p == m.goal.pace ? .semibold : .medium))
                        .padding(.horizontal, 14).frame(height: 29)
                        .foregroundStyle(p == m.goal.pace ? skin.text : skin.quiet)
                        .background(p == m.goal.pace ? skin.control : Color.clear, in: Capsule())
                        .overlay {
                            if p == m.goal.pace {
                                RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(
                                    skin.edge, lineWidth: 1)
                            }
                        }
                        .contentShape(Capsule())
                }.buttonStyle(.plain).help((KonturLanguage.english ? "Cut per category up to \(p.percent)%" : "Reduktion pro Bereich bis \(p.percent) %"))
            }
        }.padding(3).background(skin.tile, in: Capsule())
    }
}

struct ReplayCard: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(konturText("Rückblick")).font(.system(size: 16, weight: .semibold))
                Spacer()
                StatusPill(text: (KonturLanguage.english ? "On target in \(m.plan.hits) of 3" : "\(m.plan.hits) von 3 im Ziel"), color: m.plan.hits > 1 ? skin.accent : skin.signal)
            }
            Spacer()
            let ceiling = Double(max(m.goal.target, m.plan.replay.max() ?? 0)) * 1.08
            ForEach(0..<3, id: \.self) { i in
                HStack(spacing: 13) {
                    Text(m.month(m.data.months[i + 3])).font(.system(size: 13, weight: .medium)).foregroundStyle(
                        skin.quiet
                    ).frame(width: 28, alignment: .leading)
                    let simulated = m.plan.replay[i]
                    GeometryReader { proxy in
                        let ratio = proxy.size.width / ceiling
                        let x = ratio * Double(m.goal.target)
                        RoundedRectangle(cornerRadius: 4).fill(skin.control).frame(height: 10)
                        RoundedRectangle(cornerRadius: 4).fill(simulated >= m.goal.target ? skin.accent : skin.signal)
                            .frame(width: ratio * Double(simulated), height: 10)
                        Rectangle().fill(skin.text).frame(width: 1.5, height: 18).offset(x: x, y: -4)
                        Rectangle().fill(skin.canvas.opacity(0.72)).frame(width: 1, height: 10).offset(x: x - 1)
                    }.frame(height: 10)
                    Text(m.amount(simulated, full: true)).numeric(13, .medium).frame(width: 88, alignment: .trailing)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }.frame(height: 32).help(konturText("Simulierte Reduktion in ") + m.month(m.data.months[i + 3], year: true))
            }
            Spacer()
            HStack {
                Text(konturText("Simuliert pro Monat")).muted(13)
                Spacer()
                Text("Ø " + m.amount(m.plan.average, full: true)).numeric(15, .semibold)
            }
        }.padding(23).frame(maxWidth: .infinity, maxHeight: .infinity).card()
    }
}
