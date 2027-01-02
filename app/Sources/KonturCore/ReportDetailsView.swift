import SwiftUI

/// The snapshot stays inside the unlocked workspace. No background fetches.
public struct ReportDetailsView: View {
    private let details: ReportDetails
    public init(_ details: ReportDetails) { self.details = details }

    private func money(_ amount: Int, _ currency: String) -> String {
        KonturLanguage.amount(amount, unit: currency)
    }
    private func item(_ name: String, _ amount: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(verbatim: name).fixedSize()
                    Spacer()
                    Text(verbatim: amount).fontWeight(.semibold).monospacedDigit().fixedSize()
                }
                VStack(alignment: .leading) {
                    Text(verbatim: name)
                    Text(verbatim: amount).fontWeight(.semibold).monospacedDigit()
                }
            }
            if let note, !note.isEmpty { Text(verbatim: note).font(.footnote).foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
    }
    @ViewBuilder private func list<Item, Row: View>(_ en: String, _ de: String, icon: String, values: [Item],
                                                   @ViewBuilder row: @escaping (Item) -> Row) -> some View {
        if !values.isEmpty {
            DisclosureGroup {
                LazyVStack(alignment: .leading, spacing: 13) {
                    ForEach(values.indices, id: \.self) { i in
                        Divider()
                        row(values[i])
                    }
                }.padding(.vertical, 10)
            } label: {
                Label(cm(en, de) + " · \(values.count)", systemImage: icon)
                    .font(.subheadline.weight(.medium))
            }.tint(.primary)
        }
    }

    private var savings: some View {
        list("Savings goals", "Sparziele", icon: "target", values: details.goals) { goal in
            let progress = min(1.0, Double(goal.saved) / Double(max(1, goal.target)))
            VStack(alignment: .leading, spacing: 6) {
                item(goal.name, money(goal.saved, goal.currency) + " / " + money(goal.target, goal.currency),
                     note: cm("Due ", "Zieltermin ") + goal.due)
                ProgressView(value: progress).tint(.accentColor)
                    .accessibilityLabel(Text(verbatim: goal.name))
            }
        }
    }
    private var scheduled: some View {
        list("Recurring items", "Wiederkehrende Posten", icon: "calendar", values: details.recurring) { plan in
            if let account = details.balances.first(where: { $0.binding == plan.binding }) {
                let interval = ["monthly":cm("Monthly","Monatlich"),"weekly":cm("Weekly","Wöchentlich"),
                    "quarterly":cm("Quarterly","Vierteljährlich"),"yearly":cm("Yearly","Jährlich")][plan.frequency]
                item(plan.name, money(plan.amount, account.currency),
                     note: [account.name, interval ?? plan.frequency, plan.next].joined(separator: " · "))
            }
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            Label(cm("From your private report", "Aus deinem Privatbericht"), systemImage: "doc.text")
                .font(.headline)
            Text(cm("Snapshot from ", "Stand vom ") + details.revision.day)
                .font(.footnote).foregroundStyle(.secondary)
            savings
            list("Budget limits", "Budgetgrenzen", icon: "chart.bar", values: details.budgets) { budget in
                let carry = budget.carry.map { cm("Carryover ", "Übertrag ") + money($0, budget.currency) +
                    (budget.confirmed == true ? "" : cm(" (unconfirmed)", " (unbestätigt)")) }
                item(budget.category, money(budget.limit, budget.currency),
                     note: [budget.month ?? cm("Every month","Jeden Monat"), carry].compactMap { $0 }.joined(separator: " · "))
            }
            scheduled
            list("Account balances", "Kontostände", icon: "building.columns", values: details.balances) { a in
                item(a.name, a.amount.map { money($0, a.currency) } ?? cm("Unavailable", "Nicht verfügbar"),
                     note: a.asOf)
            }
            list("Assets", "Vermögenswerte", icon: "chart.pie", values: details.assets) { asset in
                item(asset.name, money(asset.amount, asset.currency), note: asset.asOf)
            }
            DisclosureGroup(cm("Source categories", "Ursprüngliche Kategorien")) {
                let counts = Dictionary(grouping: details.categories.values, by: { $0 }).mapValues(\.count)
                LazyVStack(spacing: 10) {
                    ForEach(counts.keys.sorted(), id: \.self) { name in
                        item(name, String(counts[name] ?? 0))
                    }
                }.padding(.top, 8)
            }.font(.subheadline).tint(.primary)
            if details.receipts.documents > 0 {
                Text(cm("\(details.receipts.documents) receipts · \(details.receipts.open) open",
                        "\(details.receipts.documents) Belege · \(details.receipts.open) offen"))
                    .font(.subheadline)
            }
            Text(cm("Read-only. Changes come from the paired Mac. Files and bank permissions stay with the original service.",
                    "Nur Ansicht. Änderungen kommen vom gekoppelten Mac. Dateien und Bankfreigaben bleiben beim ursprünglichen Dienst."))
                .font(.footnote).foregroundStyle(.secondary)
        }.cloudSurface().privacySensitive().accessibilityIdentifier("private-report-details")
    }
}
