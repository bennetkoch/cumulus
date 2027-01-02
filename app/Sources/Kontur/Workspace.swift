import AppKit
import KonturCore
import SwiftUI
import UniformTypeIdentifiers

enum SectionID: String, CaseIterable, Identifiable {
    case plan = "Sparplan"
    case spending = "Ausgaben"
    case monthly = "Fixkosten"
    case agents = "Agenten"
    case sources = "Datenquellen"
    case lab = "Boards"
    case progress = "Monat"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .plan: "scope"
        case .spending: "chart.bar.xaxis"
        case .monthly: "calendar"
        case .agents: "point.3.connected.trianglepath.dotted"
        case .sources: "square.stack.3d.up"
        case .lab: "square.grid.2x2"
        case .progress: "calendar.day.timeline.left"
        }
    }
}
enum Panel: String, Identifiable {
    case target, priorities, details, method, access, formats, alternatives, proposal, connect, mapping, accounts,
        storage, review, confirm, cloud, bank, brief, appearance, takeout
    var id: String { rawValue }
}

struct Snapshot {
    let book: Book
    let repeats: [RepeatCharge]
    let data: Rollup
    let statement: Camt?
    init(_ book: Book, statement: Camt? = nil) {
        self.statement = statement
        self.book = book
        repeats = book.recurring()
        data = Rollup(book, repeats: repeats)
    }
}

@MainActor final class Workspace: ObservableObject {
    @Published var section = SectionID.plan
    @Published var showDevices = false
    let device: CumulusController
    @Published private(set) var editingRevision = 0
    private var reflectingDevice = false
    var isMirror = false

    private(set) var preferredDevicePage: SectionID?
    private(set) var preferredSync = false
    func openDevices(at page: SectionID? = nil, sync: Bool = false) {
        guard !companion, !loading, panel == nil, pendingBook == nil else { return }
        revoke()
        preferredDevicePage = page
        preferredSync = sync
        showDevices=true
    }
    func secureDevices() {
        showDevices=false
        device.lock()
    }
    /// Only the isolated desktop mirror calls this. A journal view never
    /// overwrites the standalone vault or gets the private reader's credentials.
    func reflect(_ value:CumulusDocument) throws {
        guard isMirror, !companion else { throw CumulusIssue.account }
        reflectingDevice = true
        defer {reflectingDevice = false}
        try apply(value.validated().notebook)
        version=nil
        dirty=false
    }
    @Published var panel: Panel?
    @Published var selected = Cluster.takeaway
    @Published var summary: Snapshot
    @Published private(set) var notebook: Notebook
    @Published private(set) var pendingBook: Book?
    private var pendingBinding: String?
    @Published private(set) var dirty = false
    @Published private(set) var version: UUID?
    @Published private(set) var feedback: String?
    @Published private(set) var trialMonth = false
    @Published private(set) var focusedDecision: UUID?
    let vault: Vault
    var goal: Goal { notebook.goal }
    var portfolio: Portfolio { notebook.portfolio }
    var chosen: Commitment? { notebook.matching.first { $0.id == focusedDecision } ?? notebook.matching.first }
    var followUp: FollowUp? {
        guard let item = chosen else { return nil }
        return try? item.progress(portfolio, preview: trialMonth)
    }
    @Published private(set) var plan: Plan
    @Published private(set) var proposal: Goal?
    @Published private(set) var suggestion: Habit?
    @Published var experiment: Habit?
    @Published private(set) var offeredRoutine: Routine?
    @Published var showCombination = false
    @Published var routine: Routine?
    var combined: Routine {
        var draft = routine ?? notebook.scenario ?? (book.isDemo ? .example : Routine(options: [], maximum: 8))
        draft.options.removeAll { goal.protect.contains($0.category) }
        return draft
    }
    func recommend(_ id: UUID, _ value: Routine) {
        guard companion, share.grant?.id == id, value.valid, data.optimize(value, goal: goal) != nil else { return }
        offeredRoutine = value
    }
    func seeRoutine(_ accept: Bool) {
        defer { offeredRoutine = nil }
        guard accept, active, let offeredRoutine else { return }
        routine = offeredRoutine
        showCombination = true
        section = .lab
    }
    func rememberScenario() {
        let selection = combined
        guard selection.valid else { return }
        revoke()
        notebook.scenario = selection
        markChanged()
        refresh()
    }
    @Published private(set) var expiry: Date?
    @Published private(set) var loading = false
    @Published private(set) var sheet: BankSheet?
    @Published private(set) var error: String?
    @Published private(set) var copyID: String?
    @Published private(set) var selectedMonth: Int?
    @Published private(set) var hasUndo = false
    private var undoState: Portfolio?
    private var timer: Timer?
    private var ticket = UUID()
    let companion: Bool
    let share = AgentShare()
    var data: Rollup { summary.data }
    var book: Book { summary.book }
    var symbol: String { book.currency == "EUR" ? "€" : book.currency }
    var active: Bool { companion && share.grant != nil }
    var caption: String {
        if book.isDemo { return konturText("Beispieldaten") }
        if let id = notebook.account, let account = portfolio.accounts.first(where: { $0.id == id }) {
            return account.label
        }
        return (data.accountCount == 1 ? konturText("1 Konto") : (KonturLanguage.english ? "\(data.accountCount) accounts" : "\(data.accountCount) Konten")) + " · " + book.currency
    }
    var visibleMonths: String { month(book.months[0], year: true) + " – " + month(book.lastMonth, year: true) }
    var prompt: String {
        if !data.canCompare {
            return
                konturText("Nutze Cumulus für den vorhandenen Auszug. Nenne eine konkrete veränderbare Ausgabe und nutze quick_checks, wenn vorhanden. Zeige mir die Spanne mit transparenten Ersatzkosten für diesen Zeitraum, ohne auf einen Monat hochzurechnen. Beachte geschützte Bereiche und fehlende Daten.")
        }
        if let scenario = routine ?? notebook.scenario, scenario.valid {
            let rows = combined.options.map {
                $0.category.displayTitle + konturText(" bis zu ") + String($0.maximum) + konturText(" Mal für je ") + amount($0.cost)
            }.joined(separator: ", ")
            if !rows.isEmpty {
                return konturText("Teste mit optimize_routine bis zu ") + String(scenario.maximum)
                    + konturText(" Änderungen im Monat. Meine Annahmen sind ") + rows
                    + konturText(". Schütze meine Prioritäten. Welche kleinste Kombination hätte mein aktuelles Ziel in den ersten drei Monaten erreicht? Zeig die Gegenprobe und den schwächsten Folgemonat.")
            }
        }
        let exclude = goal.protect.map { $0.displayTitle }.sorted().formatted(
            .list(type: .and).locale(KonturLanguage.locale))
        let keep = exclude.isEmpty ? "" : (KonturLanguage.english ? " Leave \(exclude) untouched." : " Lass \(exclude) unangetastet.")
        return
            (KonturLanguage.english ? "I’d like to save \(amount(goal.target)) a month.\(keep) Use Cumulus to explain the biggest change in my spending and compare the three options. Send the least disruptive plan that meets the goal to Cumulus as a proposal. Show the months when it would have fallen short. Which single decision would help most?" : "Ich möchte monatlich \(amount(goal.target)) sparen.\(keep) Nutze Cumulus, erkläre die größte Veränderung meiner Ausgaben und vergleiche die drei Varianten. Schick mir die schonendste passende Variante als Vorschlag an Cumulus. Zeig mir auch, in welchen Monaten sie das Ziel verfehlt hätte. Welche konkrete Entscheidung bringt mir am meisten?")
    }
    var setup: String {
        let path = Bundle.main.executableURL?.path ?? ""
        return "codex mcp add kontur -- '" + path.replacingOccurrences(of: "'", with: "'\\''") + "' --companion"
    }
    var config: String {
        let data = try? JSONSerialization.data(
            withJSONObject: [
                "mcpServers": [
                    "kontur": ["command": Bundle.main.executableURL?.path ?? "", "args": ["--companion"]] as Payload
                ]
            ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        return String(decoding: data ?? Data(), as: UTF8.self)
    }
    init(companion: Bool, book: Book = .demo(), vault: Vault = Vault(),device:CumulusController?=nil) {
        self.device=device ?? CumulusController()
        let notebook = Notebook(book)
        let s = Snapshot((try? notebook.book) ?? book)
        self.notebook = notebook
        self.vault = vault
        self.companion = companion
        self.summary = s
        self.plan = s.data.plan(Goal())
        if companion && book.isDemo { share.allow(s.data, goal: goal) }
    }
    func displayShared(_ book: Book, preservingGoal: Bool = false) {
        precondition(book.origin == .workspace)
        let intent = goal
        revoke()
        notebook = Notebook(book)
        if preservingGoal { notebook.goal = intent }
        panel=nil
        pendingBook=nil
        summary=Snapshot(book)
        dirty=false
        experiment=nil
        routine=nil
        selectedMonth=nil
        hasUndo=false
        undoState=nil
        refresh()
    }
    func amount(_ value: Int, full: Bool = false, signed: Bool = false) -> String {
        KonturLanguage.amount(value, unit: book.currency, full: full, signed: signed)
    }
    func month(_ id: String, year: Bool = false, long: Bool = false) -> String {
        let months =
            long
            ? [
                "Januar", "Februar", "März", "April", "Mai", "Juni", "Juli", "August", "September", "Oktober",
                "November", "Dezember",
            ] : ["Jan", "Feb", "Mär", "Apr", "Mai", "Jun", "Jul", "Aug", "Sep", "Okt", "Nov", "Dez"]
        guard let x = Int(id.suffix(2)), (1...12).contains(x) else { return "" }
        return konturText(months[x - 1]) + (year ? " " + String(id.prefix(4)) : "")
    }
    func update(_ next: Goal) {
        guard Goal.allowed.contains(next.target), next != goal else { return }
        revoke()
        notebook.goal = next
        markChanged()
        refresh()
    }
    func applyPace(_ value: Pace) {
        var next = goal
        next.pace = value
        update(next)
    }
    func applyTarget(_ value: Int) {
        var next = goal
        next.target = value
        update(next)
    }
    func applyLocks(_ lock: Set<Cluster>) {
        var next = goal
        next.protect = lock
        update(next)
    }
    func detail(_ c: Cluster) {
        selected = c
        panel = .details
    }
    func selectMonth(_ index: Int?) { selectedMonth = index }
    func refresh() {
        plan = data.plan(goal)
        if book.isDemo && companion { share.allow(data, goal: goal, progress: followUp) }
    }
    private(set) var boardRevision = UUID()
    func editBoard(_ edit: BoardChange, expected: UUID) throws {
        guard !isMirror, !companion, !loading, pendingBook == nil,
              book.origin != .workspace, boardRevision == expected else { throw BoardError.conflict }
        try apply(edit.applying(to: notebook))
    }
    private func markChanged() {
        boardRevision = UUID()
        if isMirror && !reflectingDevice { editingRevision &+= 1 }
        dirty = !isMirror && book.origin != .workspace && !notebook.portfolio.isDemo
        feedback = nil
    }
    private func apply(_ next: Notebook, undo: Bool = false, keepPage: Bool = true) throws {
        let selected = try next.book
        let snapshot = Snapshot(companion ? selected : selected.reportingWindow())
        revoke()
        undoState = undo ? portfolio : nil
        hasUndo = undo
        notebook = next
        summary = snapshot
        experiment = nil
        routine = nil
        showCombination = false
        selectedMonth = nil
        focusedDecision = nil
        error = nil
        trialMonth = false
        markChanged()
        refresh()
        if !keepPage { section = .plan }
    }
    private func fail(_ issue: Error) {
        error =
            (issue as? PortfolioIssue).map { konturText($0.rawValue) } ?? (issue as? ImportFailure).map { konturText($0.rawValue) }
            ?? (issue as? VaultIssue).map { konturText($0.rawValue) } ?? konturText("Dieser Schritt konnte nicht abgeschlossen werden.")
        feedback = nil
    }
    func dismissError() { error = nil }
    func stage(_ incoming: Book, binding: String? = nil) {
        guard !loading, pendingBook == nil, !incoming.isDemo else { return }
        revoke()
        error = nil
        if book.isDemo {
            do { try apply(Notebook(incoming, binding: binding), keepPage: false) } catch { fail(error) }
        } else {
            pendingBook = incoming
            pendingBinding = binding
            section = .sources
        }
    }
    func matchingBinding(_ a: Account) -> Bool {
        guard let key = pendingBinding else { return !a.linked }
        return a.recognizes(key)
    }
    func cancelImport() {
        pendingBook = nil
        pendingBinding = nil
        error = nil
    }
    func acceptImport(_ existing: UUID?, name: String) {
        guard let incoming = pendingBook else { return }
        do {
            var next = notebook
            if let id = existing {
                try next.portfolio.merge(incoming, into: id, binding: pendingBinding)
            } else {
                try next.portfolio.add(incoming, name: name, binding: pendingBinding)
            }
            try next.select(incoming.currency, account: existing == notebook.account ? existing : nil)
            try apply(next)
            cancelImport()
            feedback =
                existing == nil
                ? konturText("Konto hinzugefügt.") : konturText("Auszug ergänzt. Doppelte Buchungen werden nur einmal gezählt.")
        } catch { fail(error) }
    }
    func selectScope(_ unit: String, _ account: UUID? = nil) {
        do {
            var next = notebook
            try next.select(unit, account: account)
            let before = dirty
            try apply(next)
            dirty = before
        } catch { fail(error) }
    }
    func editAccount(_ id: UUID, name: String? = nil, by: Int? = nil) {
        do {
            var next = notebook
            if let name { try next.portfolio.rename(id, name) }
            if let by { try next.portfolio.move(id, by: by) }
            try apply(next)
        } catch { fail(error) }
    }
    func correct(_ merchant: String, to category: Cluster) {
        var copy = notebook
        copy.portfolio.assign(
            merchant, to: category, currency: book.currency, account: notebook.account, members: notebook.members)
        do { try apply(copy, undo: true) } catch { fail(error) }
    }
    func previousPlan(_ item: Commitment) {
        do {
            var next = notebook
            try next.select(item)
            let before = dirty
            try apply(next)
            dirty = before
            focus(item.id)
            section = .progress
        } catch { fail(error) }
    }
    func pair(_ transfer: TransferCandidate) {
        do {
            var copy = notebook
            try copy.portfolio.confirmTransfer(transfer, currency: book.currency)
            try apply(copy, undo: true)
        } catch { fail(error) }
    }
    func forgetRules(_ id: UUID) {
        do {
            var next = notebook
            try next.portfolio.forgetRules(id)
            try apply(next, undo: true)
        } catch { fail(error) }
    }
    func resolve(_ entry: Entry, kind: Movement, category: Cluster, remember: Bool = false) {
        do {
            var copy = notebook
            try copy.portfolio.resolve(entry.id, as: kind, category: category, remember: remember)
            try apply(copy, undo: true)
        } catch { fail(error) }
    }
    func undo() {
        guard let last = undoState else { return }
        var copy = notebook
        copy.portfolio = last
        do { try apply(copy) } catch { fail(error) }
    }
    func showDemo() {
        guard !loading else { return }
        version = nil
        cancelImport()
        do { try apply(Notebook(.demo()), keepPage: false) } catch { fail(error) }
    }
    func pin() {
        do {
            var next = notebook
            try next.pin()
            try apply(next)
            section = .progress
        } catch { fail(error) }
    }
    func focus(_ id: UUID) {
        revoke()
        focusedDecision = id
        trialMonth = false
        refresh()
    }
    func demoFollowUp() {
        guard book.isDemo else { return }
        trialMonth.toggle()
        refresh()
    }
    func verifyDecision(_ confirm: Bool) {
        guard let item = chosen else { return }
        do {
            var next = notebook
            if confirm { try next.confirm(item.id) } else { try next.cancel(item.id) }
            try apply(next)
            if confirm { focus(item.id) }
        } catch { fail(error) }
    }
    func saveLocal() {
        guard !isMirror, !loading, !book.isDemo, pendingBook == nil else { return }
        loading = true
        error = nil
        Task {
            defer { loading = false }
            do {
                version = try await vault.save(notebook, replacing: version)
                dirty = false
                feedback = konturText("Auf diesem Mac verschlüsselt gespeichert.")
            } catch { fail(error) }
        }
    }
    func restoreLocal() {
        guard !isMirror, !loading, pendingBook == nil else { return }
        revoke()
        error = nil
        loading = true
        Task {
            defer { loading = false }
            do {
                let stored = try await vault.load()
                try apply(stored.notebook, keepPage: false)
                version = stored.version
                dirty = false
                feedback = konturText("Lokaler Stand geöffnet. Keine Agentenfreigabe aktiv.")
                if chosen != nil { section = .progress }
                panel = nil
            } catch {
                fail(error)
                refresh()
            }
        }
    }
    func deleteLocal() {
        guard !isMirror, !loading, let version else { return }
        revoke()
        loading = true
        error = nil
        Task {
            defer { loading = false }
            do {
                try await vault.delete(expected: version)
                self.version = nil
                markChanged()
                feedback = konturText("Gespeicherte Kopie gelöscht. Diese Sitzung bleibt bis zum Schließen geöffnet.")
            } catch { fail(error) }
        }
    }
    func chooseFile() {
        guard !loading else { return }
        let p = NSOpenPanel()
        p.title = konturText("Einen Kontoauszug öffnen")
        p.prompt = konturText("Lokal auswerten")
        p.allowsMultipleSelection = false
        p.canChooseDirectories = false
        p.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .json, .xml]
        p.begin { [weak self] choice in
            if choice == .OK, let url = p.url { Task { @MainActor in self?.load(url) } }
        }
    }
    func load(_ url: URL) {
        guard !loading, pendingBook == nil, url.isFileURL else { return }
        revoke()
        error = nil
        loading = true
        section = .sources
        Task {
            let outcome = await Task.detached(priority: .userInitiated) {
                () -> (Snapshot?, BankSheet?, ImportFailure?) in
                do {
                    let data = try Importer.readData(url)
                    if url.pathExtension.lowercased() == "xml"
                        || String(data: data, encoding: .utf8)?.trimmingCharacters(
                            in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{feff}"))
                        ).first == "<"
                    {
                        let statement: Camt
                        do { statement = try Camt(data) } catch ImportFailure.empty {
                            statement = try Camt(data, through: Book.shift(Book.previousMonth, 1))
                        }
                        return (Snapshot(statement.book, statement: statement), nil, nil)
                    }
                    do {
                        do { return (Snapshot(try Importer.parse(data)), nil, nil) } catch ImportFailure.empty {
                            return (
                                Snapshot(try Importer.parse(data, through: Book.shift(Book.previousMonth, 1))), nil,
                                nil
                            )
                        }
                    } catch ImportFailure.format {
                        return (nil, try BankSheet(detect: data), nil)
                    }
                } catch let issue as ImportFailure { return (nil, nil, issue) } catch { return (nil, nil, .format) }
            }.value
            loading = false
            if let result = outcome.0 {
                stage(result.book, binding: result.statement?.binding)
                if let statement = result.statement, error == nil {
                    feedback =
                        statement.reconciled
                        ? konturText("Buchsalden und Posten stimmen im Auszug überein.")
                        : konturText("Im Auszug fehlt das Buchsaldo-Paar. Ein Saldenabgleich war nicht möglich.")
                }
            } else if let mapping = outcome.1 {
                self.sheet = mapping
                panel = .mapping
            } else {
                error = konturText((outcome.2 ?? .format).rawValue)
                refresh()
            }
        }
    }
    func finishPanel() {
        if book.isDemo && companion && share.grant == nil { refresh() }
        if sheet != nil && !loading {
            sheet = nil
            refresh()
        }
    }
    func importBank(_ input: BankSheet, _ mapping: BankSheet.Mapping) {
        guard !loading else { return }
        loading = true
        panel = nil
        sheet = nil
        Task {
            let result = await Task.detached(priority: .userInitiated) { () -> Result<Snapshot, ImportFailure> in
                do {
                    do { return .success(Snapshot(try input.book(mapping))) } catch ImportFailure.empty {
                        return .success(Snapshot(try input.book(mapping, through: Book.shift(Book.previousMonth, 1))))
                    }
                } catch let issue as ImportFailure {
                    return .failure(issue)
                } catch { return .failure(.format) }
            }.value
            loading = false
            switch result {
            case .success(let next): stage(next.book)
            case .failure(let issue):
                error = konturText(issue.rawValue)
                refresh()
            }
        }
    }

    var canExport: Bool {
        !companion && !loading && pendingBook == nil && sheet == nil && book.origin != .workspace
            && !portfolio.accounts.contains(where: { $0.book.origin == .workspace })
    }
    func exportCompleted() {
        feedback = konturText("Auswahl auf diesem Gerät exportiert.")
        panel = nil
    }
    func saveTemplate() {
        let p = NSSavePanel()
        p.allowedContentTypes = [.commaSeparatedText]
        p.nameFieldStringValue = "kontur-demo.csv"
        p.begin { [weak self] result in
            guard result == .OK, let url = p.url else { return }
            let example = Book.demo()
            var lines = ["id,date,amount,currency,merchant,kind,category"]
            for row in example.rows {
                let number =
                    (row.amount < 0 ? "-" : "") + String(abs(row.amount) / 100)
                    + String(format: ".%02d", abs(row.amount) % 100)
                lines.append(
                    [
                        row.id, row.date, number, example.currency, row.merchant, row.kind.rawValue,
                        row.category.rawValue,
                    ].joined(separator: ","))
            }
            do { try (lines.joined(separator: "\n") + "\n").write(to: url, atomically: true, encoding: .utf8) } catch
            { Task { @MainActor in self?.error = konturText("Die Vorlage konnte nicht gespeichert werden.") } }
        }
    }
    func copy(_ value: String, tag: String, local: Bool = false) {
        let clipboard = NSPasteboard.general
        if local { clipboard.prepareForNewContents(with: .currentHostOnly) } else { clipboard.clearContents() }
        guard clipboard.setString(value, forType: .string) else { return }
        if local {
            let revision = clipboard.changeCount
            DispatchQueue.main.asyncAfter(deadline: .now() + 120) {
                let current = NSPasteboard.general
                if current.changeCount == revision { current.clearContents() }
            }
        }
        copyID = tag
        ticket = UUID()
        let expected = ticket
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if self?.ticket == expected { self?.copyID = nil }
        }
    }
    func propose(_ id: UUID, _ next: Goal) {
        guard companion, share.grant?.id == id else { return }
        proposal = next
    }
    func discardProposal() { proposal = nil }
    func suggest(_ id: UUID, _ habit: Habit) {
        guard companion, share.grant?.id == id, data.trial(habit, for: goal) != nil else { return }
        suggestion = habit
    }
    func acceptSuggestion() {
        guard let next = suggestion, active else {
            suggestion = nil
            return
        }
        experiment = next
        showCombination = false
        suggestion = nil
        section = .lab
    }
    func discardSuggestion() { suggestion = nil }
    func grant(tools: Set<String> = Coach.toolNames, minutes: Int = 15) {
        guard book.origin != .workspace else { return }
        grant(through: nil, tools: tools, minutes: minutes)
    }
    func grant(through end: ContinuousClock.Instant?, tools: Set<String> = Coach.toolNames, minutes: Int = 15) {
        guard companion, !loading, !book.isDemo, pendingBook == nil else { return }
        revoke()
        guard [5, 15].contains(minutes), !tools.isEmpty, tools.isSubset(of: Coach.toolNames) else { return }
        let limit = ContinuousClock.now.advanced(by: .seconds(minutes * 60))
        let deadline = min(end ?? limit, limit)
        guard deadline > .now else { return }
        share.allow(data, goal: goal, progress: followUp, through: deadline, tools: tools)
        let seconds = Double(ContinuousClock.now.duration(to: deadline).components.seconds)
        expiry = Date().addingTimeInterval(max(0, min(900, seconds)))
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.checkExpiry() }
        }
    }
    func checkExpiry() {
        if expiry != nil && share.grant == nil { revoke() }
    }
    func revoke() {
        share.revoke()
        expiry = nil
        proposal = nil
        suggestion = nil
        offeredRoutine = nil
        timer?.invalidate()
        timer = nil
    }
}
