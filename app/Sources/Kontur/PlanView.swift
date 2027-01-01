import KonturCore
import SwiftUI

/// The front page is a window into the active book. The agent chooses what
/// to track. All amounts and months still come from the selected records.
struct PlanView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        let facts = BoardFacts(m.book)
        let board = m.macSurface.latest
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 22) {
                VStack(alignment: .leading, spacing: 11) {
                    if let row = facts.months.last, row.observed > 0 {
                        Text(cm("After expenses", "Nach Ausgaben") + " · " + BoardFacts.label(row.month))
                            .font(.system(size: 16, weight: .medium)).foregroundStyle(skin.quiet)
                        Text(m.amount(row.margin, full: true)).numeric(72, .bold)
                            .lineLimit(1).minimumScaleFactor(0.42)
                        HStack(spacing: 22) {
                            figure(cm("Income", "Einnahmen"), row.income)
                            Rectangle().fill(skin.edge).frame(width: 1, height: 34)
                            figure(cm("Spending", "Ausgaben"), row.spending)
                        }
                        if row.observed != facts.accounts || !row.closed || row.excluded > 0 {
                            Text(row.observed == facts.accounts ? cm("Provisional · posted entries only", "Vorläufig · nur gebuchte Posten")
                               : cm("Partial account coverage", "Daten lückenhaft")).muted(13)
                        }
                    } else {
                        Text(cm("What changed this month?", "Was hat sich diesen Monat verändert?"))
                            .font(.largeTitle.bold()).tracking(-1.3).fixedSize(horizontal: false, vertical: true)
                        Text(cm("No posted entries in the latest month.", "Keine gebuchten Posten im letzten Monat."))
                            .foregroundStyle(skin.quiet)
                    }
                    HStack(spacing: 10) {
                        if !m.companion {
                            Action(cm("Your workspace", "Dein Bereich"), "lock.open", .solid) { m.openDevices(at: .lab) }
                                .accessibilityIdentifier("open-personal-dashboards")
                        }
                        Action(cm("View spending", "Ausgaben ansehen"), "arrow.up.right", .outline) { m.section = .spending }
                    }.padding(.top, 5)
                }.frame(minWidth: 430, maxWidth: .infinity, alignment: .leading)
                HomeCards().frame(width: 438, height: 303).padding(.trailing, 12)
            }
            PlanShortcuts()
            HStack(alignment: .top, spacing: 38) {
                VStack(alignment: .leading, spacing: 13) {
                    HStack {
                        Text(cm("Spending", "Ausgaben")).subheading()
                        Spacer()
                        Button { m.section = .spending } label: {
                            Label(cm("All categories", "Alle Kategorien"), systemImage: "arrow.up.right")
                        }.buttonStyle(.plain)
                    }
                    if let row = facts.months.last, !row.breakdown.isEmpty {
                        ForEach(row.breakdown.prefix(5), id: \.category.id) { item in
                            Rule()
                            TapRow(select: { m.selectMonth(facts.months.count - 1); m.detail(item.category) }) {
                                HStack(spacing: 11) {
                                    Glyph(group: item.category)
                                    Text(item.category.displayTitle).font(.system(size: 15, weight: .medium))
                                    Spacer()
                                    Text(m.amount(item.amount, full: true)).numeric(15, .medium)
                                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(skin.quiet)
                                }.frame(height: 32)
                            }
                        }
                    } else {
                        Text(cm("No spending recorded.", "Keine Ausgaben erfasst.")).foregroundStyle(skin.quiet)
                    }
                }.frame(maxWidth: .infinity)
                BoardSummary(board: board, facts: facts).frame(width: 365)
            }.padding(.top, 7)
        }
    }

    private func figure(_ name: String, _ amount: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(name).muted(14)
            Text(m.amount(amount, full: true)).numeric(19, .semibold).lineLimit(1).minimumScaleFactor(0.65)
        }
    }
}

private struct BoardSummary: View {
    @EnvironmentObject var m: Workspace
    @Environment(\.konturPalette) private var skin
    let board: BoardDraft?
    let facts: BoardFacts
    var body: some View {
        Button {
            m.section = board == nil ? .agents : .lab
        } label: {
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Label(cm("Agent dashboard", "Agenten-Dashboard"), systemImage: "square.grid.2x2")
                        .font(.subheadline.weight(.medium)).foregroundStyle(skin.quiet)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }
                if let board {
                    Text(verbatim: board.title).font(.system(size: 21, weight: .semibold))
                        .tracking(-0.5).lineLimit(2)
                    let goals = board.blocks.filter(\.tracksGoal).prefix(2)
                    if goals.isEmpty, let text = board.blocks.compactMap(\.text).first {
                        Text(verbatim: text).foregroundStyle(skin.quiet).lineLimit(3)
                    }
                    ForEach(Array(goals.enumerated()), id: \.offset) { _, block in
                        if let point = facts.evaluate(block).last {
                            Rule()
                            VStack(alignment: .leading, spacing: 5) {
                                Text(facts.title(block)).fontWeight(.medium)
                                if let actual = point.actual, let target = block.amount, point.status != .beforeStart {
                                    Text(facts.amount(actual) + " / " + facts.amount(target)).muted(13)
                                    if point.status != .partial {
                                        BoardMeter(actual: actual, target: target, limit: block.kind == .budget)
                                    }
                                }
                                Text(facts.caption(point, block)).font(.footnote.weight(.medium))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .foregroundStyle(point.status == .missed ? skin.signal : skin.quiet)
                            }
                        }
                    }
                } else {
                    Text(cm("Where could I save?", "Wo kann ich sparen?")).font(.title2.bold())
                    Text(cm("Ask for a plan. Track the result here as new entries arrive.",
                            "Frag deinen Agenten nach einem Plan. Mit jeder neuen Buchung siehst du hier den Fortschritt."))
                        .foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(21).card(skin.tile).contentShape(Rectangle())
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
                entry(.orbit, konturText("Agent fragen")) { m.section = .agents }
                Rectangle().fill(skin.edge).frame(width: 1, height: 40)
                entry(.papers, cm("Dashboards", "Dashboards")) { m.section = .lab }
                Rectangle().fill(skin.edge).frame(width: 1, height: 40)
                entry(.stack, cm("Month in review", "Monatsblick")) { m.section = .progress }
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
