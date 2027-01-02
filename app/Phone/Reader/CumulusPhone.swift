import Foundation
import KonturCore
import SwiftUI
import UIKit

@main struct CumulusPhoneApp: App {
    @StateObject private var model = CumulusController()
    @StateObject private var billing = CumulusBilling()
    init() { KonturLanguage.shared.configure() }
    var body: some Scene {
        WindowGroup {
            CumulusRoot()
                .environmentObject(model).environmentObject(billing)
                .konturAppearance()
                .task { await billing.listen(model) }
        }
    }
}

private enum Screen: String, Identifiable {
    case welcome, create, sync, add, backup, accounts, manage, settings, question, categories, files, legacy
    var id: String { rawValue }
}
enum PhoneTab: Int, CaseIterable {
    case overview, agent, boards, month, data
    var name: String {
        switch self {
        case .overview: cm("Home", "Start")
        case .month: cm("Month", "Monat")
        case .boards: cm("Boards", "Boards")
        case .agent: cm("Agents", "Agenten")
        case .data: cm("Data", "Daten")
        }
    }
    var icon: String {
        switch self {
        case .overview: "house"
        case .month: "calendar"
        case .boards: "square.grid.2x2"
        case .agent: "sparkle.magnifyingglass"
        case .data: "tray.full"
        }
    }
}

@MainActor final class PhoneFlow: ObservableObject {
    @Published var tab = PhoneTab.overview
    @Published fileprivate var sheet: Screen?
    @Published var sample = CumulusDocument(Notebook(.demo()))
    @Published var month: String?
    @Published var showOnboarding = true
    @Published var issue: String?
    @Published var selectedEntry: Entry?
    @Published var english = KonturLanguage.english
    var language: String { english ? "en" : "de" }
    func changeLanguage() {
        english.toggle()
        KonturLanguage.shared.select(english ? .en : .de)
    }
    func showSync() { sheet = .sync }
    func showAccounts() { sheet = .accounts }
    func showSettings() { sheet = .settings }
    func newEntry() { sheet = .add }
    func create() { sheet = .create }
    func file() { sheet = .files }
    func manage() { sheet = .manage }
    func backup() { sheet = .backup }
    func legacy() { sheet = .legacy }
    func begin() {
        sheet = nil
        tab = .overview
        showOnboarding = false
        month = nil
    }
    func reset() {
        sheet = nil
        selectedEntry = nil
        month = nil
        issue = nil
    }
    func change(_ doc: CumulusDocument, _ model: CumulusController) async -> Bool {
        if doc.isExample {
            sample = doc
            return true
        }
        guard await model.replace(with: doc) else {
            issue = model.issue?.text ?? CumulusIssue.pending.text
            return false
        }
        return true
    }
    func navigate(_ tab: PhoneTab) {
        self.tab = tab
    }
}

struct MobileSnapshot {
    let document: CumulusDocument
    let book: Book
    let data: Rollup
    let rows: [Entry]
    let months: [String]
    let shownMonth: String
    let shownRows: [Entry]
    let expenses: Int
    let income: Int
    let byCategory: [(category: Cluster, amount: Int)]
    var notebook: Notebook { document.notebook }
    var isDemo: Bool { document.isExample }
    var currency: String { book.currency }
    init(_ document: CumulusDocument, selected: String?) {
        self.document = document
        let current = ((try? document.notebook.book) ?? SharedReport.emptyBook()).reportingWindow()
        book = current
        let roll = Rollup(current)
        data = roll
        let all = current.rows.sorted { $0.date == $1.date ? $0.id < $1.id : $0.date > $1.date }
        rows = all
        let realMonths = Set(all.map(\.month))
        let range = realMonths.union(current.months).sorted()
        months = range
        let month = selected.flatMap { range.contains($0) ? $0 : nil } ?? realMonths.max() ?? current.lastMonth
        shownMonth = month
        let entries = all.filter { $0.month == month }
        shownRows = entries
        expenses = entries.reduce(0) { $0 + $1.expense }
        income = entries.filter { $0.kind == .income }.reduce(0) { $0 + $1.amount }
        byCategory = Dictionary(grouping: entries.filter { $0.expense != 0 }, by: \.category).map { pair in
            (category: pair.key, amount: pair.value.reduce(0) { $0 + $1.expense })
        }.sorted { $0.amount == $1.amount ? $0.category.id < $1.category.id : $0.amount > $1.amount }
    }
    func amount(_ n: Int, full: Bool = false, signed: Bool = false) -> String {
        KonturLanguage.amount(n, unit: currency, full: full, signed: signed)
    }
    static func date(_ id: String, full: Bool = false) -> String {
        let parts = id.split(separator: "-")
        guard parts.count >= 2, let n = Int(parts[1]), (1...12).contains(n) else { return id }
        let f = DateFormatter()
        f.locale = KonturLanguage.locale
        return full
            ? f.monthSymbols[n - 1] + " " + parts[0]
            : f.shortMonthSymbols[n - 1].replacingOccurrences(of: ".", with: "")
    }
}

private struct CumulusRoot: View {
    @Environment(\.konturPalette) private var skin
    @Environment(\.scenePhase) private var phase
    @EnvironmentObject private var model: CumulusController
    @StateObject private var flow = PhoneFlow()
    @State private var hidden = false
    @State private var ready = false
    @State private var demoOnly = false
    var body: some View {
        ZStack {
            PhoneSky().ignoresSafeArea()
            if !ready || model.starting {
                ProgressView()
            } else if model.locked && !demoOnly {
                ViewThatFits(in: .vertical) {
                    lockScreen.fixedSize(horizontal: false, vertical: true)
                    ScrollView { lockScreen.frame(maxWidth: .infinity) }
                }
            } else if flow.showOnboarding && model.document == nil && !demoOnly {
                WelcomePhone()
            } else {
                tabs
            }
        }
        .sheet(item: $flow.sheet) { route in
            PhoneSheet(route: route).environmentObject(flow).environmentObject(model)
                .environment(\.locale, KonturLanguage.locale).konturAppearance()
                .overlay { if hidden { PhonePrivacy() } }
        }
        .alert(
            cm("Check this step", "Schritt prüfen"),
            isPresented: Binding(get: { flow.issue != nil }, set: { if !$0 { flow.issue = nil } })
        ) {
            Button("OK", role: .cancel) { flow.issue = nil }
        } message: {
            Text(flow.issue ?? "")
        }
        .task(id: phase) {
            guard phase == .active else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(90)) } catch { return }
                guard ready, !demoOnly, !hidden, !flow.showOnboarding, flow.sheet == nil,
                      flow.selectedEntry == nil, flow.issue == nil,
                      [.overview, .month, .boards].contains(flow.tab) else { continue }
                await model.refreshVisibleWorkspace()
            }
        }
        .onChange(of: phase) { _, next in
            hidden = next != .active
            if next == .background && !demoOnly {
                flow.reset()
                model.lock()
            } else if next == .active && !demoOnly {
                Task { await model.foreground() }
            }
        }
        .onChange(of: model.locked) { _, locked in if locked { flow.reset() } }
        .onChange(of: model.version) { old, new in
            if new == nil && old != nil && !model.locked {
                flow.reset()
                flow.showOnboarding = true
                flow.tab = .overview
            }
        }
        .overlay { if hidden { PhonePrivacy() } }
        .environment(\.locale, flow.english ? Locale(identifier: "en_GB") : Locale(identifier: "de_DE"))
        .environmentObject(flow)
        .foregroundStyle(skin.text).tint(skin.accent)
        .task {
            guard !ready else { return }
            await model.prepare()
            #if DEBUG && targetEnvironment(simulator)
                if let requested = ProcessInfo.processInfo.environment["CUMULUS_CAPTURE"] {
                    flow.sample = CumulusDocument(Notebook(.demo(ending: "2026-11")))
                    demoOnly = true
                    flow.showOnboarding = requested == "welcome"
                    if requested == "welcome" { demoOnly = false }
                    if let t = PhoneTab.allCases.first(where: { String(describing: $0) == requested }) {
                        flow.tab = t
                    }
                    if requested == "plan" || requested == "scenario" { flow.navigate(.boards) }
                    if requested == "sync" { flow.showSync() }
                }
            #endif
            if model.connected { flow.showOnboarding = false }
            ready = true
        }
    }
    private var tabs: some View {
        let s = MobileSnapshot((demoOnly ? nil : model.document) ?? flow.sample, selected: flow.month)
        return TabView(selection: $flow.tab) {
            ForEach(PhoneTab.allCases, id: \.rawValue) { tab in
                PhonePage(tab: tab, summary: s)
                    .tabItem { Label(tab.name, systemImage: tab.icon) }.tag(tab)
            }
        }.id(flow.language).sheet(item: $flow.selectedEntry) { entry in
            EntrySheet(entry: entry, s: s).environmentObject(flow).environmentObject(model).konturAppearance()
                .overlay { if hidden { PhonePrivacy() } }
        }
    }
    private var lockScreen: some View {
        VStack(spacing: 20) {
            PhoneCloud(name: "cumulus").frame(width: 100, height: 95)
            Text("Cumulus").font(.largeTitle.weight(.semibold)).tracking(-1.8)
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(cm("Your workspace is locked.", "Dein Bereich ist gesperrt.")).foregroundStyle(skin.quiet)
            Button {
                Task { await model.unlock() }
            } label: {
                Label(cm("Unlock", "Entsperren"), systemImage: "lock.open")
            }.cloudPrimary().controlSize(.large)
            if let issue = model.issue { Text(issue.text).font(.footnote).foregroundStyle(skin.signal) }
        }.padding(26)
    }
}

private struct PhonePrivacy: View {
    var body: some View {
        ZStack {
            PhoneSky().ignoresSafeArea()
            PhoneCloud(name: "cumulus").frame(width: 100, height: 75)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityLabel(cm("Locked", "Gesperrt"))
    }
}
struct LanguageButton: View {
    @EnvironmentObject private var flow: PhoneFlow
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.konturPalette) private var skin
    private var outline: Bool { contrast == .increased || skin.choice.contrast || differentiate || opaque }
    var body: some View {
        Button {
            flow.changeLanguage()
        } label: {
            HStack(spacing: 2) {
                ForEach(["EN", "DE"], id: \.self) { text in
                    Text(text).font(.caption.weight(.bold)).padding(.horizontal, 7).padding(.vertical, 6)
                        .background {
                            if text.lowercased() == flow.language {
                                Capsule().fill(Color.white.opacity(opaque ? 1 : 0.88))
                                    .overlay { if outline { Capsule().strokeBorder(skin.text, lineWidth: 2) } }
                            }
                        }
                }
            }.padding(3).background(.white.opacity(0.3), in: Capsule()).frame(minHeight: 44)
        }.buttonStyle(.plain).accessibilityLabel(cm("Switch to German", "Auf Englisch wechseln"))
            .accessibilityValue(Text(verbatim: flow.english ? "English" : "Deutsch"))
            .accessibilityIdentifier("locale")
    }
}
struct BrandTitle: View {
    @EnvironmentObject var flow: PhoneFlow
    var body: some View {
        HStack(spacing: 6) {
            PhoneCloud(name: "cumulus").frame(width: 37, height: 34)
            Text("Cumulus").font(.title2.weight(.semibold)).tracking(-1.1)
                .lineLimit(1).minimumScaleFactor(0.8).accessibilityAddTraits(.isHeader)
        }.accessibilityElement(children: .combine).accessibilityIdentifier("cumulus-brand")
    }
}
private struct WelcomePhone: View {
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject var flow: PhoneFlow
    @Environment(\.konturPalette) var skin
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let header =
                    type >= .xxLarge
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                    : AnyLayout(HStackLayout(spacing: 8))
                header {
                    BrandTitle()
                    if !type.isAccessibilitySize { Spacer() }
                    HStack(spacing: 4) {
                        CumulusGuideButton(.start, routes: [.sync]) { route in
                            if route == .sync && flow.sheet == nil { flow.showSync() }
                        }
                        LanguageButton()
                    }
                }
                PhoneCards().frame(maxWidth: 320).aspectRatio(1.3, contentMode: .fit)
                    .frame(maxWidth: .infinity).padding(.vertical, 8)
                VStack(alignment: .leading, spacing: 0) {
                    Text(cm("Your data.", "Deine Daten."))
                    Text(cm("Your AI agents.", "Deine KI-Agenten."))
                }.font(.largeTitle.bold()).tracking(-1.2).fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                Text(
                    cm(
                        "Ask an agent about your finances. Keep its analysis here and see how your goals hold up. You choose what to share.",
                        "Frag einen Agenten zu deinen Finanzen. Bewahre seine Analysen hier auf und verfolge deine Ziele. Du bestimmst, was du teilst."
                    )
                )
                .font(.body).foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 10) {
                    Button {
                        flow.create()
                    } label: {
                        Text(cm("Start on this iPhone", "Auf diesem iPhone starten")).frame(maxWidth: .infinity)
                    }
                    .cloudPrimary().accessibilityIdentifier("new-personal")
                    Button {
                        flow.showSync()
                    } label: {
                        Text(cm("Connect an existing workspace", "Bestehenden Bereich verbinden")).frame(
                            maxWidth: .infinity)
                    }
                    .foregroundStyle(skin.text).buttonStyle(.bordered).accessibilityIdentifier("connect-existing")
                    Button(cm("Explore with sample data", "Mit Beispieldaten ausprobieren")) { flow.begin() }
                        .frame(minHeight: 44).accessibilityIdentifier("explore-demo")
                }.controlSize(.large).buttonBorderShape(.capsule)
                Text(cm("No account needed for offline use.", "Offline ohne Anmeldung nutzbar.")).font(.footnote)
                    .foregroundStyle(skin.quiet)
                    .frame(maxWidth: .infinity, alignment: .center)
            }.padding(.horizontal, 25).padding(.vertical, 12).frame(maxWidth: 600)
        }
    }
}

private struct PhonePage: View {
    @Environment(\.dynamicTypeSize) private var type
    @EnvironmentObject var flow: PhoneFlow
    @EnvironmentObject var model: CumulusController
    @Environment(\.konturPalette) private var skin
    let tab: PhoneTab
    let summary: MobileSnapshot
    var body: some View {
        ZStack {
            PhoneSky().ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    header
                    if let issue = model.issue, tab != .data {
                        Button {
                            flow.showSync()
                        } label: {
                            Label(issue.text, systemImage: "exclamationmark.icloud").font(.footnote)
                        }
                    }
                    switch tab {
                    case .overview: OverviewPhone(s: summary)
                    case .month: MonthlyPhone(s: summary)
                    case .boards: BoardsPhone(s: summary)
                    case .agent: AgentPhone(s: summary)
                    case .data: DataPhone(s: summary)
                    }
                }.frame(maxWidth: 610, alignment: .leading).padding(.horizontal, 20).padding(.bottom, 44).padding(
                    .top, 4)
            }.scrollDismissesKeyboard(.interactively).refreshable {
                if model.connected { await model.sync() }
            }
        }
    }
    private var topic: GuideTopic {
        switch tab {
        case .overview: .start
        case .data: .server
        case .agent: .agent
        case .month, .boards: .progress
        }
    }
    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            let top =
                type.isAccessibilitySize || type >= .xxLarge
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
            top {
                if tab == .overview {
                    BrandTitle()
                } else {
                    Text(tab.name).font(.title.bold()).tracking(-1.2).accessibilityAddTraits(.isHeader)
                }
                if !type.isAccessibilitySize { Spacer() }
                HStack(spacing: 4) {
                    CumulusGuideButton(topic, routes: [.sync, .files, .agents, .month, .boards]) { route in
                        guard !model.working, !model.locked, flow.sheet == nil else { return }
                        switch route {
                        case .sync: flow.showSync()
                        case .files: flow.tab = .data
                        case .agents: flow.tab = .agent
                        case .month: flow.tab = .month
                        case .boards: flow.tab = .boards
                        default: break
                        }
                    }
                    LanguageButton()
                    Button {
                        flow.showSync()
                    } label: {
                        Image(
                            systemName: model.connected
                                ? (model.dirty ? "icloud.and.arrow.up" : "icloud.fill") : "icloud"
                        )
                        .font(.title3).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .frame(width: 44, height: 44).background(.white.opacity(0.4), in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel(cm("Sync and account", "Abgleich und Konto"))
                        .accessibilityIdentifier("cloud-control")
                }
            }
            if tab == .overview || tab == .month {
                top {
                    Button {
                        if summary.isDemo { flow.create() } else { flow.showAccounts() }
                    } label: {
                        Group {
                            if summary.isDemo {
                                let sample = cm("Sample data", "Beispieldaten")
                                ViewThatFits(in: .horizontal) {
                                    Label(sample, systemImage: "circle.dashed").fixedSize()
                                    Text(sample)
                                }
                            } else {
                                let name = summary.notebook.portfolio.accounts.first {
                                    $0.id == summary.notebook.account
                                }?.label ?? cm("All accounts", "Alle Konten")
                                Label(name, systemImage: "building.columns")
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true).frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    if !type.isAccessibilitySize { Spacer() }
                    Button {
                        if summary.isDemo { flow.manage() } else { flow.newEntry() }
                    } label: {
                        Label(
                            summary.isDemo ? cm("Your data", "Deine Daten") : cm("New entry", "Neu"),
                            systemImage: "plus"
                        )
                        .font(.footnote.weight(.semibold)).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(skin.tile.opacity(0.85), in: Capsule())
                        .frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain).frame(minHeight: 44).accessibilityIdentifier("new-entry")
                }.font(.subheadline).frame(minHeight: 44)
            }
        }
    }
}

private struct PhoneSheet: View {
    let route: Screen
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var flow: PhoneFlow
    @EnvironmentObject var model: CumulusController
    private var title: String {
        switch route {
        case .sync: cm("Sync & account", "Sync & Konto")
        case .create: cm("New workspace", "Neuer Bereich")
        case .add: cm("New entry", "Neue Buchung")
        case .accounts: cm("Accounts", "Konten")
        case .backup: cm("Export & backup", "Export & Sicherung")
        case .manage, .files: cm("Your data", "Deine Daten")
        case .legacy: cm("Paired report", "Gekoppelter Bericht")
        default: cm("Settings", "Einstellungen")
        }
    }
    var body: some View {
        NavigationStack {
            ZStack {
                PhoneSky().ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        switch route {
                        case .sync: CumulusConnection(model: model)
                        case .create: PhoneNewWorkspace()
                        case .add: PhoneAddEntry()
                        case .accounts: PhoneAccounts()
                        case .manage, .files: PhoneFiles()
                        case .backup: CumulusFiles(model: model, export: true)
                        case .settings: LookEditor()
                        case .legacy: PhoneLinkedReport()
                        default: EmptyView()
                        }
                    }.frame(maxWidth: 620).padding(.horizontal, 20).padding(.bottom, 44).padding(.top, 12)
                }.scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                    }.accessibilityLabel(cm("Done", "Fertig")).disabled(model.working)
                }
            }
        }.interactiveDismissDisabled(model.working)
    }
}
