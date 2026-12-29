import KonturCore
import SwiftUI

struct HabitView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    private var available: [Cluster] {
        Habit.types.filter { c in
            !m.goal.protect.contains(c)
                && m.data.categories.contains(where: {
                    $0.category == c && $0.purchases.suffix(3).contains { $0 > 0 }
                })
        }
    }
    private var current: Habit? {
        if let saved = m.experiment, available.contains(saved.category) { return saved }
        guard let first = available.first else { return nil }
        return base(first)
    }
    private func base(_ group: Cluster) -> Habit {
        let cap = group == .coffee ? 8 : 4
        return Habit(category: group, keep: cap, replacement: group == .takeaway ? 600 : 0)
    }
    var body: some View {
        if let habit = current, let trial = m.data.trial(habit, for: m.goal) {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 7) {
                    ForEach(available, id: \.self) { c in
                        Action(c.displayTitle, c.symbol, c == habit.category ? .solid : .outline) { m.experiment = base(c) }
                    }
                    Spacer(minLength: 0)
                }
                HStack(spacing: 17) {
                    VStack(alignment: .leading, spacing: 16) {
                        let maximum = max(
                            10, habit.keep,
                            (m.data.categories.first { $0.category == habit.category }?.purchases.max() ?? 0))
                        number(konturText("Käufe pro Monat"), value: habit.keep, top: maximum, unit: "\(habit.keep)×", step: 1) {
                            n in
                            m.experiment = Habit(category: habit.category, keep: n, replacement: habit.replacement)
                        }
                        Rule()
                        number(
                            konturText("Ersatz pro Kauf"), value: habit.replacement, top: max(2500, habit.replacement),
                            unit: m.amount(habit.replacement), step: 50
                        ) { c in
                            m.experiment = Habit(category: habit.category, keep: habit.keep, replacement: c)
                        }
                    }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity).card()
                    VStack(alignment: .leading, spacing: 9) {
                        Text(trial.average >= 0 ? konturText("Weniger pro Monat") : konturText("Mehrkosten pro Monat")).fontWeight(.medium)
                            .foregroundStyle(skin.headerNote)
                        Text(m.amount(abs(trial.average), full: true)).numeric(39, .semibold).foregroundStyle(
                            trial.average >= 0 ? skin.onHeader : skin.headerWarning
                        ).lineLimit(1).minimumScaleFactor(0.55)
                        Spacer()
                        HStack {
                            Text(konturText("Vermiedene Kosten"))
                            Spacer()
                            Text(m.amount(trial.avoided)).numeric(14)
                        }
                        HStack {
                            Text(konturText("Ersatzkosten"))
                            Spacer()
                            Text(m.amount(-trial.additional)).numeric(14)
                        }
                    }.padding(23).foregroundStyle(skin.headerText).frame(maxWidth: .infinity, alignment: .leading).card(
                        skin.header, stroke: false)
                }.frame(height: 201)
                VStack(alignment: .leading, spacing: 11) {
                    Text(konturText("Die letzten drei Monate")).subheading()
                    HStack {
                        Eyebrow(konturText("Monat")).frame(maxWidth: .infinity, alignment: .leading)
                        Eyebrow(konturText("Käufe")).frame(width: 90, alignment: .trailing)
                        Eyebrow(konturText("Vermieden")).frame(width: 126, alignment: .trailing)
                        Eyebrow(konturText("Ersatz")).frame(width: 115, alignment: .trailing)
                        Eyebrow(konturText("Effekt")).frame(width: 122, alignment: .trailing)
                    }.padding(.top, 6)
                    ForEach(0..<3, id: \.self) { i in
                        let r = trial.months[i]
                        Rule()
                        HStack {
                            Text(m.month(m.data.months[i + 3], year: true, long: true)).fontWeight(.medium).frame(
                                maxWidth: .infinity, alignment: .leading)
                            Text("\(r.purchases) → \(r.purchases-r.omitted)").numeric(13).frame(
                                width: 90, alignment: .trailing)
                            Text(m.amount(r.avoided, full: true)).numeric(14, .regular).frame(
                                width: 126, alignment: .trailing)
                            Text(m.amount(-r.extra, full: true)).numeric(14, .regular).frame(
                                width: 115, alignment: .trailing)
                            Text(m.amount(r.effect, full: true, signed: true)).numeric(14, .semibold).foregroundStyle(
                                r.effect >= 0 ? skin.accent : skin.signal
                            ).frame(width: 122, alignment: .trailing)
                        }.frame(height: 24)
                    }
                    Rule()
                }
                HStack(spacing: 15) {
                    Image(systemName: "scope").font(.system(size: 24)).foregroundStyle(skin.accent)
                    if let kept = trial.maxKeepAtGoal {
                        Text(
                            kept == 0
                                ? konturText("Nur ein festes Limit von 0 Käufen hätte das Ziel von ") + m.amount(m.goal.target)
                                    + konturText(" in jedem der drei Monate erreicht.")
                                : (KonturLanguage.english ? "With up to \(kept) purchases a month you would have met your goal of " : "Mit höchstens \(kept) Käufen im Monat hättest du das Ziel von ")
                                    + m.amount(m.goal.target) + konturText(" in allen drei Monaten erreicht.")
                        )
                        .lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if kept != habit.keep {
                            Action(konturText("Testen"), "arrow.right", .solid) {
                                m.experiment = Habit(
                                    category: habit.category, keep: kept, replacement: habit.replacement)
                            }
                        }
                    } else {
                        Text(
                            konturText("Dieser Bereich allein hätte dein monatliches Ziel von ") + m.amount(m.goal.target)
                                + konturText(" bei diesen Ersatzkosten nicht durchgängig erreicht.")
                        ).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                }.padding(16).card(skin.tile, stroke: false)
                Text(
                    konturText("Annahme je Monat · Jeder ausgelassene Kauf kostet so viel wie der Durchschnitt, abzüglich deiner Ersatzkosten. Erstattungen begrenzen die mögliche Ersparnis. Dieser Vergleich ist eine Alternative zum Sparplan.")
                ).muted(12).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Blurb(
                title: konturText("Kein Vergleich möglich"),
                copy:
                    konturText("Dafür braucht es Käufe in allen sechs Monaten und mindestens einen ungeschützten Bereich mit einzelnen veränderbaren Käufen in den letzten drei Monaten.")
            )
            Action(konturText("Prioritäten ansehen"), "lock", .outline) { m.panel = .priorities }
        }
    }
    func number(_ title: String, value: Int, top: Int, unit: String, step: Int, change: @escaping (Int) -> Void)
        -> some View
    {
        VStack(spacing: 7) {
            HStack {
                Text(title).fontWeight(.medium)
                Spacer()
                Text(unit).numeric(19, .semibold)
                Stepper(
                    title, onIncrement: { change(min(top, value + step)) },
                    onDecrement: { change(max(0, value - step)) }
                ).labelsHidden()
            }
            Slider(
                value: Binding(
                    get: { Double(value) }, set: { change(min(top, Int(($0 / Double(step)).rounded()) * step)) }),
                in: 0...Double(top)
            ).accessibilityLabel(title)
        }
    }
}
