import Foundation

/// A single, reviewable question for chats without local tool support. Only fixed
/// labels, bounded counts and computed values enter this document. Never derive
/// text from merchants, source names, freeform note fields or account labels.
public struct ChatBrief: Sendable, Equatable {
    public enum Topic: Sendable, Equatable {
        case plan
        case habit(Habit)
        case routine(Routine)
        case drivers
    }
    public let text: String
    public let demo: Bool

    public init(_ data: Rollup, goal: Goal, topic: Topic = .plan) {
        func money(_ n: Int) -> String {
            let whole = String(n.magnitude / 100)
            let minor = n.magnitude % 100
            let separator = KonturLanguage.english ? "." : ","
            return (n < 0 ? "−" : "") + whole + (minor == 0 ? "" : (minor < 10 ? separator + "0" : separator) + String(minor)) + " "
                + data.currency
        }
        demo = data.demo
        var lines = [
            demo ? konturText("Übung mit erfundenen Zahlen aus Cumulus.") : konturText("Auszug aus meiner privaten Auswertung in Cumulus.")
        ]
        func append(_ t: String) { lines.append(t) }
        let locked = goal.protect.map(\.displayTitle).sorted()
        if !locked.isEmpty { append(konturText("Bitte unverändert lassen – ") + locked.joined(separator: ", ") + ".") }
        if data.review + data.unclassified + data.pending > 0 {
            let details = [
                data.review > 0 ? "\(data.review) " + cm("to review","zu prüfen") : nil,
                data.unclassified > 0 ? "\(data.unclassified) " + cm("uncategorized","ohne Kategorie") : nil,
                data.pending > 0 ? "\(data.pending) " + cm("pending","vorgemerkt") : nil,
            ].compactMap { $0 }.joined(separator:", ")
            append(cm("Still open · ","Noch offen · ") + details +
                   cm(". Totals may change.",". Summen können sich ändern."))
        }
        if !data.canCompare {
            append(
                konturText("Für sechs vergleichbare Monate fehlen Daten. Bitte nichts auf einen Monat oder ein Jahr hochrechnen.")
            )
            if let check = data.quickChecks.first(where: { !goal.protect.contains($0.category) }) {
                append(
                    (KonturLanguage.english ? "\(check.category.displayTitle) · For \(check.count) of \(check.purchases) purchases during this period the estimated range before replacement costs is \(money(check.lower)) to \(money(check.upper))." : "\(check.category.displayTitle) · Bei \(check.count) von \(check.purchases) Käufen im erfassten Zeitraum liegt die errechnete Spanne vor Ersatzkosten bei \(money(check.lower)) bis \(money(check.upper)).")
                )
                append(
                    konturText("Welche realistische Alternative kann ich beim nächsten Mal ausprobieren? Frage zuerst nach den Ersatzkosten.")
                )
            } else {
                append(
                    konturText("Welche eine Information fehlt, um einen ersten kleinen Versuch mit Ersatzkosten zu rechnen? Bitte keine Beträge schätzen.")
                )
            }
        } else {
            append(
                (KonturLanguage.english ? "I want to spend \(money(goal.target)) less per month. These six months of data may have gaps." : "Mein Ziel sind \(money(goal.target)) weniger Ausgaben pro Monat. Die sechs beobachteten Monate können Lücken enthalten.")
            )
            func replay(_ values: [Int]) {
                guard values.count == 3 else { return }
                append(
                    konturText("Simulation der drei Folgemonate in zeitlicher Reihenfolge – ")
                        + values.map(money).joined(separator: ", ")
                        + (KonturLanguage.english ? ". Average \(money(values.reduce(0,+)/3)), weakest month \(money(values.min() ?? 0))." : ". Im Mittel \(money(values.reduce(0,+)/3)), im schwächsten Monat \(money(values.min() ?? 0)).")
                )
            }
            switch topic {
            case .plan:
                let plan = data.plan(goal)
                if plan.steps.isEmpty {
                    append(konturText("Unter meinen Vorgaben konnte kein Limit ermittelt werden."))
                } else {
                    append((KonturLanguage.english ? "Suggested monthly limits based on the first three months, at a \(goal.pace.displayTitle) pace." : "Vorgeschlagene Monatslimits aus den ersten drei Monaten, Intensität \(goal.pace.displayTitle)."))
                    for item in plan.steps {
                        append((KonturLanguage.english ? "• \(item.category.displayTitle) from a typical \(money(item.baseline)) to \(money(item.cap))." : "• \(item.category.displayTitle) von typisch \(money(item.baseline)) auf \(money(item.cap))."))
                    }
                    replay(plan.replay)
                    append(konturText("Kosten für Alternativen sind bei diesen Limits noch offen."))
                }
            case .routine(let routine):
                if let result = data.optimize(routine, goal: goal), result.count > 0 {
                    append(
                        (KonturLanguage.english ? "Tested on the first three months with up to \(routine.maximum) changes per month. The selected combination saved at least \(money(result.trainingMinimum)) after replacement costs in that simulation." : "In den ersten drei Monaten getestet – höchstens \(routine.maximum) Änderungen im Monat. Die gewählte Kombination erreichte dort mindestens \(money(result.trainingMinimum)) nach Ersatzkosten.")
                    )
                    for item in result.changes {
                        append(
                            (KonturLanguage.english ? "• Replace \(item.count) × \(item.substitute.category.displayTitle) a month with an alternative costing \(money(item.substitute.cost)) each." : "• \(item.count) × \(item.substitute.category.displayTitle) pro Monat durch etwas für je \(money(item.substitute.cost)) ersetzen.")
                        )
                    }
                    replay(result.net)
                    append(konturText("Ersatzkosten sind bereits abgezogen. Kein weiterer Plan wird dazuaddiert."))
                } else {
                    append(konturText("Die vorgegebenen Alternativen ergeben keine tragfähige Kombination."))
                }
            case .habit(let habit):
                if let result = data.trial(habit, for: goal) {
                    append(
                        (KonturLanguage.english ? "\(habit.category.displayTitle) · At most \(habit.keep) purchases per month. Replacement cost per skipped purchase is \(money(habit.replacement)). The simulation already includes it." : "\(habit.category.displayTitle) · Höchstens \(habit.keep) Käufe im Monat. Ersatz pro ausgelassenem Kauf \(money(habit.replacement)). Die Simulation enthält diese Kosten bereits.")
                    )
                    replay(result.months.map(\.effect))
                } else {
                    append(konturText("Für diesen Versuch gibt es unter meinen Vorgaben keine Auswertung."))
                }
            case .drivers:
                let increases = data.categories.filter {
                    $0.category.adjustable && !goal.protect.contains($0.category) && $0.change > 0
                        && $0.purchases.prefix(3).reduce(0, +) >= 3 && $0.purchases.suffix(3).reduce(0, +) >= 3
                }.sorted { $0.change == $1.change ? $0.id < $1.id : $0.change > $1.change }
                if let b = increases.first, let d = b.drivers {
                    append(
                        (KonturLanguage.english ? "\(b.category.displayTitle) · Largest increase among eligible adjustable categories with at least three purchases per period. Monthly average rose from \(money(b.earlier)) to \(money(b.recent))." : "\(b.category.displayTitle) · Stärkster Anstieg unter den berücksichtigten veränderbaren Gruppen mit mindestens drei Käufen je Zeitraum. Pro Monat von durchschnittlich \(money(b.earlier)) auf \(money(b.recent)).")
                    )
                    append(
                        (KonturLanguage.english ? "The two three-month periods had \(d.countBefore) and \(d.countAfter) purchases. Frequency effect \(money(d.visits)), amount per purchase and mix \(money(d.ticket)), refunds \(money(d.refunds)). This alone does not establish a price increase." : "Im Vergleich der beiden Dreimonatszeiträume insgesamt \(d.countBefore) und \(d.countAfter) Käufe. Effekt der Häufigkeit \(money(d.visits)), Betrag je Kauf und Zusammensetzung \(money(d.ticket)), Erstattungen \(money(d.refunds)). Daraus allein lässt sich keine Preiserhöhung ableiten.")
                    )
                } else {
                    append(konturText("Für wiederholte Käufe konnte ich keinen passenden Anstieg eingrenzen."))
                }
            }
            append(
                konturText("Was würde ich eine Woche lang konkret anders machen? Prüfe die schwächste Annahme und zeige eine mögliche Ziellücke. Bitte behandle diese Rechnung als Simulation.")
            )
        }
        text = lines.joined(separator: "\n\n")
    }
}
