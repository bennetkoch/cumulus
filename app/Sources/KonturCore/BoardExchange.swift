import SwiftUI
import UniformTypeIdentifiers

/// The host supplies a checked edit operation for the currently visible
/// selection. UI code never opens another user's file or chooses a backend.
@MainActor public struct BoardSurface {
    let notebook: Notebook
    let facts: BoardFacts
    let number: (String) -> AnyView
    let change: (BoardChange) async throws -> Void
    public init(notebook: Notebook, book: Book, number: @escaping (String) -> AnyView,
                change: @escaping (BoardChange) async throws -> Void) {
        self.notebook = notebook
        facts = BoardFacts(book)
        self.number = number
        self.change = change
    }
    public var latest: BoardDraft? {
        notebook.boards.first?.draft ?? example
    }
    private var example: BoardDraft? {
        guard facts.sample, let end = facts.months.last?.month else { return nil }
        return .example(english: KonturLanguage.english, ending: end)
    }
    var scope: String {
        let n = facts.accounts
        let owners = n == 1 ? cm("1 account", "1 Konto") : cm("\(n) accounts", "\(n) Konten")
        return (facts.sample ? cm("Sample", "Beispiel") : cm("Personal", "Persönlich"))
            + " · " + owners + " · " + facts.currency
    }
}

extension BoardError {
    public var message: String {
        switch self {
        case .closed: return cm("Unlock your workspace again.", "Entsperre deinen Bereich erneut.")
        case .wrongScope: return cm("Check the selected accounts and currency.", "Prüfe die gewählten Konten und die Währung.")
        case .conflict: return cm("This dashboard changed. Review the current version first.",
                                  "Das Dashboard hat sich geändert. Prüfe zuerst die aktuelle Version.")
        case .protected: return cm("This plan sets a limit for a protected category. Ask for a revision.",
                                   "Dieser Plan begrenzt eine geschützte Kategorie. Bitte deinen Agenten um eine Korrektur.")
        case .full: return cm("You have 12 dashboards. Remove one before adding another.",
                              "Du hast 12 Dashboards. Entferne eines, um ein weiteres hinzuzufügen.")
        case .invalid: return cm("Use only the JSON from the agent’s reply. Check the currency, dates and block types.",
                                 "Verwende nur das JSON aus der Antwort. Prüfe Währung, Monate und Bausteine.")
        }
    }
}

private func boardMessage(_ error: Error) -> String {
    (error as? BoardError)?.message ?? (error as? CumulusIssue)?.text ?? BoardError.invalid.message
}

public struct BoardLibrary: View {
    private let surface: BoardSurface
    private let ask: () -> Void
    @Environment(\.konturPalette) private var skin
    @State private var selected: String?
    @State private var deleting: AgentBoard?
    @State private var busy = false
    @State private var issue: String?
    @State private var progress: Bool
    public init(surface: BoardSurface, startOnProgress: Bool = false, ask: @escaping () -> Void) {
        _progress = State(initialValue: startOnProgress)
        self.surface = surface
        self.ask = ask
    }
    public var body: some View {
        let boards = surface.notebook.boards
        let item = boards.first(where: { $0.id == selected }) ?? boards.first
        VStack(alignment: .leading, spacing: 16) {
            if let draft = item?.draft ?? surface.latest {
                if boards.count > 1 {
                    Menu {
                        ForEach(boards) { value in
                            Button { selected = value.id } label: { Text(verbatim: value.draft.title) }
                        }
                    } label: {
                        Label(cm("All dashboards", "Alle Dashboards") + " (\(boards.count))", systemImage: "square.grid.2x2")
                    }.fixedSize(horizontal: false, vertical: true)
                }
                VStack(alignment: .leading, spacing: 7) {
                    Text(verbatim: draft.title).font(.title2.bold()).tracking(-0.55)
                        .accessibilityAddTraits(.isHeader).fixedSize(horizontal: false, vertical: true)
                    Text(surface.scope).font(.subheadline).foregroundStyle(skin.quiet)
                    if let item {
                        Text(cm("Saved ", "Gespeichert ") + item.current.saved.formatted(date: .abbreviated, time: .shortened))
                            .font(.footnote).foregroundStyle(skin.quiet)
                    }
                }
                let goals = draft.blocks.contains(where: \.tracksGoal)
                if goals {
                    Picker(cm("View", "Ansicht"), selection: $progress) {
                        Text("Dashboard").tag(false)
                        Text(cm("Progress", "Zielverlauf")).tag(true)
                    }.pickerStyle(.segmented).labelsHidden().frame(maxWidth: 350)
                        .accessibilityIdentifier("board-view")
                }
                BoardCanvas(draft: draft, facts: surface.facts, progress: goals && progress, number: surface.number)
                    .id(draft.id)
                if let item {
                    if let prior = item.previous {
                        DisclosureGroup(cm("Previous version", "Vorherige Version")) {
                            VStack(alignment: .leading, spacing: 14) {
                                Text(verbatim: prior.draft.title).font(.headline)
                                BoardCanvas(draft: prior.draft, facts: surface.facts, number: surface.number)
                                Button(cm("Restore this version", "Diese Version wiederherstellen")) {
                                    commit(.undo(item))
                                }.cloudPrimary().disabled(busy)
                            }.padding(.top, 12)
                        }
                    }
                    Button(role: .destructive) { deleting = item } label: {
                        Label(cm("Remove dashboard", "Dashboard entfernen"), systemImage: "trash")
                    }.disabled(busy)
                }
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    Image(systemName: "square.grid.2x2").font(.title).foregroundStyle(skin.accent)
                    Text(cm("Your first dashboard", "Dein erstes Dashboard")).font(.title2.bold())
                    Text(cm("Ask your agent for an analysis and one measurable goal. See it here after you save the reply or grant writing access on Mac.",
                            "Frag deinen Agenten nach einer Analyse mit einem messbaren Ziel. Speichere die Antwort oder erlaube am Mac das Schreiben. Dein Dashboard erscheint hier."))
                        .fixedSize(horizontal: false, vertical: true)
                }.cloudSurface()
            }
            Button(action: ask) { Label(cm("Ask an agent", "Agent fragen"), systemImage: "arrow.up.right") }
                .cloudPrimary().controlSize(.large).accessibilityIdentifier("board-ask")
            if let issue { Text(issue).foregroundStyle(skin.signal) }
        }
        .confirmationDialog(cm("Remove this dashboard and its history?", "Dashboard und Vorversion entfernen?"),
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { item in
            Button(cm("Remove dashboard", "Dashboard entfernen"), role: .destructive) { commit(.remove(item)) }
            Button(cm("Cancel", "Abbrechen"), role: .cancel) {}
        } message: { _ in
            Text(cm("Entries stay unchanged. Removal follows your sync settings.",
                    "Deine Buchungen bleiben erhalten. Die Löschung folgt deinen Sync-Einstellungen."))
        }
    }
    private func commit(_ edit: BoardChange) {
        guard !busy else { return }
        busy = true
        issue = nil
        Task {
            defer { busy = false }
            do { try await surface.change(edit) } catch { issue = boardMessage(error) }
        }
    }
}

public struct BoardExchange: View {
    private let surface: BoardSurface
    private let openBoards: () -> Void
    private let cloud: (String) -> AnyView
    @Environment(\.konturPalette) private var skin
    @Environment(\.dynamicTypeSize) private var size
    @State private var topic = BoardChat.Topic.opportunities
    @State private var income = false
    @State private var reviewID: String?
    @State private var revise = false
    @State private var reviewing = false
    @State private var importing = false
    @State private var copied = false
    private struct Reply: Identifiable {
        let id = UUID()
        let request: BoardRequest
        let surface: BoardSurface
    }
    @State private var reply: Reply?
    @State private var issue: String?
    @State private var busy = false
    public init(surface: BoardSurface, cloud: @escaping (String) -> AnyView, openBoards: @escaping () -> Void) {
        self.surface = surface
        self.cloud = cloud
        self.openBoards = openBoards
    }
    private var reviewBoard: AgentBoard? {
        surface.notebook.boards.first { $0.id == reviewID } ?? surface.notebook.boards.first
    }
    private var mayRevise: Bool {
        guard let item = reviewBoard else { return false }
        return income || !item.draft.blocks.contains { $0.kind == .savings }
    }
    private var chat: String? {
        try? BoardChat.prompt(surface.notebook, topic: topic, english: KonturLanguage.english,
                              income: income, board: reviewBoard, revise: topic == .review && revise && mayRevise)
    }
    private var topics: [(BoardChat.Topic, String, String)] {
        var items: [(BoardChat.Topic, String, String)] = [
            (.opportunities, "cirrus", cm("Where could I save?", "Wo kann ich sparen?")),
            (.changes, "stratus", cm("What changed?", "Was hat sich verändert?")),
        ]
        if !surface.notebook.boards.isEmpty {
            items.append((.review, "nimbus", cm("Am I on track?", "Bin ich im Plan?")))
        }
        return items
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 7) {
                Text(cm("Start with a question", "Alles beginnt mit einer Frage"))
                    .font(.title2.weight(.semibold)).tracking(-0.6).accessibilityAddTraits(.isHeader)
                Text(cm("Take a summary to ChatGPT or another agent. Bring the answer back as a dashboard.",
                        "Nimm eine Zusammenfassung mit zu ChatGPT oder einem anderen Agenten. Aus der Antwort wird dein Dashboard."))
                    .font(.subheadline).foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: 9) {
                ForEach(topics, id: \.0) { option in
                    Button { topic = option.0; copied = false; revise = false } label: {
                        HStack(spacing: 12) {
                            if !size.isAccessibilitySize {
                                cloud(option.1).frame(width: 40, height: 34).accessibilityHidden(true)
                            }
                            Text(option.2).font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 2)
                            Image(systemName: topic == option.0 ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(topic == option.0 ? skin.accent : skin.quiet)
                        }.frame(minHeight: 44).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(topic == option.0 ? .isSelected : [])
                        .accessibilityIdentifier("agent-topic-" + option.0.rawValue)
                }
                Divider()
                Toggle(cm("Include income", "Einnahmen einbeziehen"), isOn: $income)
                    .onChange(of: income) { _, _ in copied = false; revise = false }
                if topic == .review, let board = reviewBoard {
                    Menu {
                        ForEach(surface.notebook.boards) { candidate in
                            Button {
                                reviewID = candidate.id
                                copied = false
                                revise = false
                            } label: { Text(verbatim: candidate.draft.title) }
                        }
                    } label: {
                        HStack {
                            Text(verbatim: board.draft.title)
                            Image(systemName: "chevron.up.chevron.down")
                        }
                    }.accessibilityLabel(cm("Dashboard to review", "Dashboard zum Prüfen"))
                        .accessibilityValue(Text(verbatim: board.draft.title))
                    if mayRevise {
                        Toggle(cm("Request an update to this dashboard", "Aktualisierung dieses Dashboards anfragen"), isOn: $revise)
                            .onChange(of: revise) { _, _ in copied = false }
                        if revise {
                            Text(cm("Includes the board ID and revision. Review the reply before replacing the dashboard.",
                                    "Die Anfrage enthält Board-ID und Version. Prüfe die Antwort vor dem Ersetzen."))
                                .font(.footnote).foregroundStyle(skin.quiet)
                        }
                    } else {
                        Text(cm("Savings goals are left out. Include income to review them and request an update.",
                                "Sparziele sind ausgenommen. Beziehe Einnahmen ein, um sie zu prüfen und eine Aktualisierung anzufragen."))
                            .font(.footnote).foregroundStyle(skin.quiet)
                    }
                }
                Text(surface.scope).font(.footnote).foregroundStyle(skin.quiet)
                Button {
                    if chat != nil { reviewing = true } else { issue = BoardError.conflict.message }
                } label: {
                    Label(cm("Review before copying", "Vor dem Kopieren prüfen"), systemImage: "doc.text.magnifyingglass")
                        .frame(maxWidth: .infinity)
                }.cloudPrimary().controlSize(.large).accessibilityIdentifier("review-agent-brief")
            }.cloudSurface()
            VStack(alignment: .leading, spacing: 11) {
                Label(cm("Bring back a dashboard", "Dashboard übernehmen"), systemImage: "square.grid.2x2")
                    .font(.headline)
                Text(cm("Paste just the JSON block from the reply or choose its file. You’ll see a preview before anything is saved.",
                        "Füge nur den JSON-Block der Antwort ein oder öffne die Datei. Vor dem Speichern siehst du eine Vorschau."))
                    .font(.subheadline).foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
                let layout = size.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10))
                    : AnyLayout(HStackLayout(spacing: 17))
                layout { paste; fileButton }
                if surface.facts.sample {
                    Button(cm("Preview a sample reply", "Beispielantwort ansehen")) { tryExample() }
                        .accessibilityIdentifier("board-example")
                }
                if let issue { Text(issue).font(.callout).foregroundStyle(skin.signal).fixedSize(horizontal: false, vertical: true) }
            }.cloudSurface()
            DisclosureGroup(cm("Direct connection on Mac", "Direkte Verbindung auf dem Mac")) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(cm("Open Devices and sync → Agents on Mac. Choose the tools and time limit. Saving dashboards is a separate permission. The phone never connects to an AI service automatically.",
                            "Öffne am Mac Geräte und Sync → Agenten. Wähle Werkzeuge und Dauer. Das Speichern von Dashboards erfordert eine eigene Freigabe. Das iPhone verbindet sich nie automatisch mit einem KI-Dienst."))
                    Link(cm("MCP guide", "MCP-Anleitung"), destination: CumulusPage.agentAPI.url)
                }.font(.subheadline).padding(.top, 8)
            }.tint(skin.text)
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .plainText]) { result in
            guard case .success(let url) = result else { return }
            do {
                guard url.isFileURL else { throw BoardError.invalid }
                let access = url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                let details = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard details.isRegularFile == true, let count = details.fileSize,
                      (1...(BoardRequest.byteLimit + 64)).contains(count) else { throw BoardError.invalid }
                let stream = try FileHandle(forReadingFrom: url)
                defer { try? stream.close() }
                guard let data = try stream.read(upToCount: BoardRequest.byteLimit + 65),
                      data.count == count, let text = String(data: data, encoding: .utf8) else { throw BoardError.invalid }
                accept(text)
            } catch { issue = boardMessage(error) }
        }
        .sheet(isPresented: $reviewing) {
            promptReview
        }
        .sheet(item: $reply) { snapshot in
            preview(snapshot.request, on: snapshot.surface)
        }
    }

    private var paste: some View {
        PasteButton(payloadType: String.self) { values in
            guard values.count == 1, let text = values.first else { issue = BoardError.invalid.message; return }
            accept(text)
        }.accessibilityIdentifier("paste-board")
    }
    private var fileButton: some View {
        Button { importing = true } label: {
            HStack(spacing: 7) {
                Image(systemName: "folder").accessibilityHidden(true)
                Text(cm("Open file", "Datei öffnen"))
                    .font(.body.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            }.foregroundStyle(skin.text).padding(.horizontal, 10).frame(minHeight: 44)
                .background(Capsule().strokeBorder(skin.edge)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("import-board")
    }

    private func tryExample() {
        guard surface.facts.sample, let end = surface.facts.months.last?.month else { return }
        let draft = BoardDraft.example(english: KonturLanguage.english, ending: end)
        let demo = BoardRequest(draft, expected: surface.notebook.boards.first(where: { $0.id == draft.id })?.revision ?? BoardRequest.create)
        if let text = try? demo.encoded() { accept(String(decoding: text, as: UTF8.self)) }
    }

    private func accept(_ input: String) {
        issue = nil
        do {
            let item = try BoardRequest.fromChat(input)
            _ = try BoardChange.save(item).applying(to: surface.notebook)
            reply = Reply(request: item, surface: surface)
        } catch { issue = boardMessage(error) }
    }

    private var promptReview: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(cm("What you share", "Das gibst du weiter")).font(.headline)
                Spacer()
                Button(cm("Close", "Schließen")) { reviewing = false }.accessibilityIdentifier("close-agent-brief")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text(surface.scope).font(.subheadline.weight(.semibold))
                    Text(cm("These summaries can reveal spending patterns. No account names, merchants or transaction text are included. Your AI provider may keep anything you send.",
                            "Diese Summen können dein Ausgabeverhalten verraten. Kontonamen, Händler und Buchungstexte sind ausgenommen. Dein KI-Anbieter kann gesendete Inhalte speichern."))
                        .font(.subheadline).foregroundStyle(skin.quiet)
                    if let chat {
                        Text(verbatim: chat).font(.system(.footnote, design: .monospaced))
                            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            if let chat {
                Button {
                    LocalPasteboard.copy(chat)
                    copied = true
                } label: {
                    Label(copied ? cm("Copied", "Kopiert") : cm("Copy question and summary", "Frage und Auswertung kopieren"),
                          systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity)
                }.cloudPrimary().controlSize(.large).accessibilityIdentifier("copy-agent-brief")
                if copied, let service = URL(string: "https://chatgpt.com/") {
                    Text(cm("Paste into the chat you trust. Copy the JSON from the reply back to Cumulus.",
                            "Füge den Text in deinen Chat ein. Kopiere das JSON aus der Antwort zurück zu Cumulus."))
                        .font(.footnote).foregroundStyle(skin.quiet)
                    Link(cm("Open ChatGPT", "ChatGPT öffnen"), destination: service)
                }
            }
        }.padding(20)
        #if os(macOS)
        .frame(width: 560, height: 510)
        #endif
    }

    private func preview(_ item: BoardRequest, on surface: BoardSurface) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(cm("Preview", "Vorschau")).font(.headline)
                Spacer()
                Button(cm("Cancel", "Abbrechen")) { reply = nil }.disabled(busy)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(verbatim: item.draft.title).font(.title2.bold())
                    Text(surface.scope).font(.subheadline)
                    Text(cm("Review AI suggestions. Values and progress come from your selected records. Saving follows your sync settings. Update all devices before saving your first dashboard.",
                            "Prüfe die KI-Empfehlungen. Zahlen und Fortschritt kommen aus deiner Auswahl. Das Speichern folgt deinen Sync-Einstellungen. Aktualisiere vor dem ersten Dashboard alle Geräte."))
                        .font(.footnote).foregroundStyle(skin.quiet)
                    if item.expected != BoardRequest.create {
                        Text(cm("This replaces the current dashboard and keeps one previous version.",
                                "Dies ersetzt das aktuelle Dashboard. Eine Vorversion bleibt erhalten.")).font(.subheadline.bold())
                    }
                    BoardCanvas(draft: item.draft, facts: surface.facts, number: surface.number)
                }
            }
            if let issue { Text(issue).font(.footnote).foregroundStyle(skin.signal) }
            Button {
                guard !busy else { return }
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        try await surface.change(.save(item))
                        reply = nil
                        openBoards()
                    } catch { issue = boardMessage(error) }
                }
            } label: {
                Label(cm("Save dashboard", "Dashboard speichern"), systemImage: "square.and.arrow.down")
                    .frame(maxWidth: .infinity)
            }.cloudPrimary().controlSize(.large).disabled(busy).accessibilityIdentifier("save-board")
        }.padding(20).interactiveDismissDisabled(busy)
        #if os(macOS)
        .frame(width: 580, height: 514)
        #endif
    }
}
