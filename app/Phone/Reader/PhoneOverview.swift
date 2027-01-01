import KonturCore
import SwiftUI

extension Cluster {
    var localized: String { displayTitle }
}
struct AirNumber: View {
    @Environment(\.dynamicTypeSize) private var dynamic
    let text: String
    var size: CGFloat = 62
    var context: String = ""
    var body: some View {
        Text(text).cloudAmount(size, .bold).lineLimit(1).minimumScaleFactor(0.35)
            .fixedSize(horizontal: false, vertical: true).accessibilityLabel(
                context.isEmpty ? text : context + ", " + text
            )
            .padding(.vertical, 1).privacySensitive()
    }
}
struct SectionTitle: View {
    @Environment(\.dynamicTypeSize) private var type
    let title: String
    var link: String?
    var action: (() -> Void)?
    init(_ title: String, _ link: String? = nil, action: (() -> Void)? = nil) {
        self.title = title
        self.link = link
        self.action = action
    }
    var body: some View {
        let row =
            type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
        row {
            Text(title).font(.title3.weight(.semibold)).tracking(-0.55).accessibilityAddTraits(.isHeader)
            if !type.isAccessibilitySize { Spacer() }
            if let link, let action {
                Button(action: action) {
                    Text(link).font(.footnote.weight(.semibold)).frame(minWidth: 44, minHeight: 44).contentShape(
                        Rectangle())
                }.buttonStyle(.plain)
            }
        }
    }
}
struct LightMeter: View {
    @Environment(\.konturPalette) private var skin
    let fraction: Double
    var body: some View {
        GeometryReader { g in
            Capsule().fill(skin.edge).overlay(alignment: .leading) {
                Capsule().fill(skin.accent.opacity(0.8)).frame(width: max(0, min(1, fraction)) * g.size.width)
            }
        }.frame(height: 6).accessibilityHidden(true)
    }
}
struct CategoryToken: View {
    @Environment(\.konturPalette) private var skin
    let category: Cluster
    var body: some View {
        Image(systemName: category.symbol).font(.body.weight(.medium))
            .foregroundStyle(skin.text).frame(width: 39, height: 39)
            .background(skin.wash, in: Circle()).accessibilityHidden(true)
    }
}
struct OverviewPhone: View {
    @EnvironmentObject private var flow: PhoneFlow
    @Environment(\.konturPalette) private var skin
    @Environment(\.dynamicTypeSize) var type
    let s: MobileSnapshot
    private var dashboard: BoardDraft? {
        if let latest = s.notebook.boards.first { return latest.draft }
        return s.isDemo ? .example(english: flow.english, ending: s.book.lastMonth) : nil
    }
    private var actions: [(String, String, PhoneTab)] {
        [
            ("cirrus", cm("Ask agent", "Agent fragen"), .agent),
            ("stratus", cm("Dashboards", "Dashboards"), .boards),
            ("nimbus", cm("This month", "Monatsblick"), .month),
        ]
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 21) {
            hero
            Divider()
            cloudActions
            Divider()
            if let dashboard {
                VStack(alignment: .leading, spacing: 13) {
                    SectionTitle(cm("Latest analysis", "Letzte Analyse"), cm("Open", "Öffnen")) {
                        flow.navigate(.boards)
                    }
                    VStack(alignment: .leading, spacing: 11) {
                        Text(verbatim: dashboard.title).font(.headline)
                        if let note = dashboard.blocks.first(where: { $0.kind == .note || $0.kind == .action })?.text {
                            Text(verbatim: note).font(.subheadline).lineLimit(type.isAccessibilitySize ? nil : 4)
                                .foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
                        }
                        let facts = BoardFacts(s.book)
                        ForEach(Array(dashboard.blocks.filter(\.tracksGoal).prefix(3).enumerated()), id: \.offset) { _, block in
                            if let point = facts.evaluate(block).last {
                                Divider()
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(facts.title(block) + " · " + BoardFacts.label(point.month))
                                        .font(.footnote).foregroundStyle(skin.quiet)
                                    if let actual = point.actual, let target = block.amount, point.status != .beforeStart {
                                        Text(facts.amount(actual) + " / " + facts.amount(target)).font(.headline)
                                        if point.status != .partial {
                                            BoardMeter(actual: actual, target: target, limit: block.kind == .budget)
                                        }
                                    }
                                    Text(facts.caption(point, block)).font(.subheadline.weight(.semibold))
                                        .foregroundStyle(skin.text).fixedSize(horizontal: false, vertical: true)
                                }.accessibilityElement(children: .combine)
                            }
                        }
                    }.cloudSurface()
                }
            } else if s.rows.isEmpty {
                empty
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text(cm("What changed this month?", "Was hat sich diesen Monat verändert?")).font(.headline)
                    Text(cm("Ask for an explanation and a goal to follow here.", "Lass dir die Entwicklung erklären und ein Ziel für dein Dashboard vorschlagen."))
                        .foregroundStyle(skin.quiet)
                    Button(cm("Ask an agent", "Agent fragen")) { flow.navigate(.agent) }.cloudPrimary()
                }.cloudSurface()
            }
            if !s.rows.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    SectionTitle(cm("Spending by month", "Ausgaben nach Monat"))
                    MonthChart(s: s)
                }.cloudSurface()
                RecentEntries(s: s, entries: Array(s.rows.prefix(4)), title: cm("Latest entries", "Letzte Buchungen"))
            }
        }
    }
    @ViewBuilder private var hero: some View {
        let value = s.shownRows.contains { $0.kind == .income || $0.kind == .purchase || $0.kind == .refund }
            ? s.amount(s.income - s.expenses, full: true) : "—"
        VStack(alignment: .leading, spacing: 5) {
            Text(cm("After expenses", "Nach Ausgaben"))
                .font(.subheadline.weight(.medium)).foregroundStyle(skin.quiet)
            HStack(alignment: .center, spacing: 4) {
                VStack(alignment: .leading, spacing: 8) {
                    AirNumber(text: value, size: 54)
                    Text(MobileSnapshot.date(s.shownMonth, full: true)).font(.subheadline.weight(.medium))
                    if s.shownRows.contains(where: { $0.kind == .pending || $0.kind == .review }) || (!s.isDemo && s.shownMonth > Book.previousMonth) {
                        Text(cm("Provisional", "Vorläufig")).font(.footnote).foregroundStyle(skin.quiet)
                    }
                }.layoutPriority(1)
                if !type.isAccessibilitySize {
                    Spacer(minLength: 0)
                    PhoneCards().aspectRatio(428.0 / 344.0, contentMode: .fit).frame(minWidth: 100, maxWidth: 156)
                        .accessibilityHidden(true)
                }
            }
        }.accessibilityElement(children: .combine)
    }
    private var cloudActions: some View {
        let layout =
            type.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        return layout {
            ForEach(actions.indices, id: \.self) { idx in
                let a = actions[idx]
                Button {
                    flow.navigate(a.2)
                } label: {
                    VStack(spacing: 6) {
                        PhoneCloud(name: a.0).frame(width: 52, height: 37)
                        Text(a.1).font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityIdentifier("cloud-" + a.0)
            }
        }
    }
    private var empty: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(cm("Start with a transaction", "Deine erste Buchung")).font(.headline)
            Text(
                cm("Import a statement or add an entry. Then choose a summary to review with your agent.",
                   "Importiere einen Auszug oder füge eine Buchung hinzu. Wähle dann eine Auswertung für deinen Agenten.")
            ).foregroundStyle(skin.quiet)
            Button(cm("Add an entry", "Buchung erfassen")) { flow.newEntry() }.cloudPrimary().controlSize(.large)
            Button(cm("Import a statement", "Auszug importieren")) { flow.file() }
        }.cloudSurface()
    }
}
struct MonthChart: View {
    @EnvironmentObject private var flow: PhoneFlow
    @Environment(\.konturPalette) private var skin
    let s: MobileSnapshot
    var body: some View {
        let peak = max(1, s.data.totals.map(abs).max() ?? 1)
        HStack(alignment: .bottom, spacing: 12) {
            ForEach(0..<6, id: \.self) { i in
                let month = s.data.months[i]
                let selected = month == s.shownMonth
                let amount = s.data.totals[i]
                let missing = s.data.observedAccounts[i] == 0
                Button {
                    flow.month = month
                    flow.navigate(.month)
                } label: {
                    VStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(missing ? skin.edge : skin.accent.opacity(selected ? 0.95 : 0.36))
                            .frame(height: missing ? 3 : max(4, 94 * CGFloat(abs(amount)) / CGFloat(peak)))
                        Text(MobileSnapshot.date(month)).font(.caption.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? skin.text : skin.quiet).lineLimit(1).minimumScaleFactor(
                                0.68)
                    }.frame(maxWidth: .infinity, minHeight: 117, alignment: .bottom).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(
                        MobileSnapshot.date(month, full: true) + ", "
                            + (missing ? cm("No data", "Keine Daten") : s.amount(amount, full: true)))
            }
        }
    }
}
struct RecentEntries: View {
    @EnvironmentObject var flow: PhoneFlow
    @Environment(\.konturPalette) private var skin
    let s: MobileSnapshot
    let entries: [Entry]
    let title: String
    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            SectionTitle(title).padding(.bottom, 8)
            ForEach(entries) { entry in
                Button {
                    flow.selectedEntry = entry
                } label: {
                    HStack(spacing: 11) {
                        CategoryToken(category: entry.category)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(entry.merchant.isEmpty ? entry.category.localized : entry.merchant)
                                .font(.subheadline.weight(.medium)).lineLimit(2)
                            Text(
                                KonturLanguage.date(entry.date) + " · "
                                    + (entry.kind == .review
                                        ? cm("Review", "Prüfen")
                                        : entry.kind == .pending
                                            ? cm("Pending", "Vorgemerkt") : entry.category.localized)
                            )
                            .font(.caption).foregroundStyle(skin.quiet).lineLimit(2)
                        }
                        Spacer(minLength: 4)
                        Text(s.amount(entry.amount, full: true, signed: true))
                            .font(.subheadline.weight(.semibold)).monospacedDigit().minimumScaleFactor(0.72)
                            .foregroundStyle(entry.kind == .review ? skin.signal : skin.text)
                    }.padding(.vertical, 11).contentShape(Rectangle()).accessibilityElement(children: .combine)
                }.buttonStyle(.plain)
                if entry.id != entries.last?.id { Divider() }
            }
        }
    }
}
struct MonthlyPhone: View {
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject var flow: PhoneFlow
    @Environment(\.konturPalette) private var skin
    @State private var search = ""
    @State private var selected: Cluster?
    @State private var reviewOnly = false
    let s: MobileSnapshot
    private var filtered: [Entry] {
        s.shownRows.filter { row in
            (selected == nil || row.category == selected) && (!reviewOnly || row.kind == .review)
                && (search.isEmpty || row.merchant.localizedCaseInsensitiveContains(search)
                    || row.category.localized.localizedCaseInsensitiveContains(search))
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            scroller
            VStack(alignment: .leading, spacing: 4) {
                Text(cm("Spending after refunds", "Ausgaben nach Erstattungen")).foregroundStyle(skin.quiet).font(
                    .subheadline.weight(.medium))
                AirNumber(
                    text: s.amount(s.expenses, full: true), size: 58,
                    context: cm("Spending after refunds", "Ausgaben nach Erstattungen"))
                let pairs =
                    type.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
                    : AnyLayout(HStackLayout(spacing: 24))
                pairs {
                    balance(cm("Income", "Einnahmen"), s.income)
                    if !type.isAccessibilitySize { Divider().frame(height: 32) }
                    balance(cm("Difference", "Differenz"), s.income - s.expenses)
                }
            }
            if !s.byCategory.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    SectionTitle(cm("By category", "Nach Kategorie"), selected == nil ? nil : cm("All", "Alle")) {
                        selected = nil
                    }
                    ForEach(s.byCategory, id: \.category) { row in
                        Button {
                            selected = selected == row.category ? nil : row.category
                        } label: {
                            HStack(spacing: 12) {
                                CategoryToken(category: row.category)
                                VStack(spacing: 7) {
                                    let labels =
                                        type.isAccessibilitySize
                                        ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                                        : AnyLayout(HStackLayout())
                                    labels {
                                        Text(row.category.localized).fixedSize(horizontal: false, vertical: true)
                                        if !type.isAccessibilitySize { Spacer(minLength: 3) }
                                        Text(s.amount(row.amount, full: true)).monospacedDigit().layoutPriority(1)
                                    }.font(.subheadline.weight(.medium)).frame(
                                        maxWidth: .infinity, alignment: .leading)
                                    LightMeter(
                                        fraction: Double(max(0, row.amount))
                                            / Double(max(1, s.byCategory[0].amount)))
                                }
                            }.frame(minHeight: 44).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .accessibilityLabel(row.category.localized + ", " + s.amount(row.amount, full: true))
                            .accessibilityAddTraits(selected == row.category ? .isSelected : [])
                    }
                }.cloudSurface()
            }
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(skin.quiet)
                TextField(cm("Search this month", "Monat durchsuchen"), text: $search).autocorrectionDisabled()
                if !search.isEmpty {
                    Button {
                        search = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.accessibilityLabel(cm("Clear", "Löschen"))
                }
            }.padding(13).background(skin.tile.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
            if s.shownRows.contains(where: { $0.kind == .review }) {
                Toggle(cm("Only entries to review", "Nur zu prüfende Buchungen"), isOn: $reviewOnly)
            }
            if filtered.isEmpty {
                Text(cm("No matching entries this month.", "Keine passenden Buchungen in diesem Monat."))
                    .foregroundStyle(skin.quiet)
            } else {
                RecentEntries(s: s, entries: filtered, title: cm("Transactions", "Buchungen"))
            }
        }.onChange(of: s.shownMonth) { _, _ in
            selected = nil
            reviewOnly = false
            search = ""
        }
    }
    private func balance(_ name: String, _ value: Int) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.caption).foregroundStyle(skin.quiet)
            Text(s.amount(value, full: true)).font(.headline).monospacedDigit().fixedSize(
                horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }
    private var scroller: some View {
        ScrollViewReader { scroll in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(s.months, id: \.self) { month in
                        let chosen = s.shownMonth == month
                        Button {
                            flow.month = month
                        } label: {
                            VStack(spacing: 2) {
                                Text(MobileSnapshot.date(month)).font(.subheadline.weight(.semibold))
                                Text(String(month.prefix(4))).font(.caption)
                            }.frame(minHeight: 46).padding(.vertical, 4)
                                .containerRelativeFrame(
                                    .horizontal, count: type.isAccessibilitySize ? 3 : (type >= .xxLarge ? 5 : 6),
                                    spacing: 6
                                )
                                .background(
                                    .white.opacity(chosen ? 0.95 : 0.22), in: RoundedRectangle(cornerRadius: 16)
                                )
                                .overlay {
                                    RoundedRectangle(cornerRadius: 16).stroke(.white.opacity(chosen ? 0.82 : 0.24))
                                }
                                .shadow(color: skin.accent.opacity(chosen ? 0.22 : 0), radius: 6, y: 4)
                        }.buttonStyle(.plain).id(month).accessibilityLabel(MobileSnapshot.date(month, full: true))
                            .accessibilityIdentifier("pick-" + month).accessibilityAddTraits(
                                chosen ? .isSelected : [])
                    }
                }.padding(.vertical, 9)
            }.onAppear { scroll.scrollTo(s.shownMonth, anchor: .center) }
                .onChange(of: s.shownMonth) { _, month in scroll.scrollTo(month, anchor: .center) }
        }
    }
}
