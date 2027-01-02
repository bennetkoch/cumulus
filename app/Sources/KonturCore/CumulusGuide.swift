import Foundation
import SwiftUI

/// Navigation and public documentation only. No account data, keys or side effects.
public enum GuideRoute: String, Sendable, CaseIterable {
    case sync, files, bankForm, agents, boards, month, paired, newProject, dashboard, setup, enable, terms, linked, bankHelp, reportHelp, agentHelp
    var label: String {
        switch self {
        case .sync: cm("Open sync", "Sync öffnen")
        case .files: cm("Open data", "Daten öffnen")
        case .bankForm: cm("Connect bank", "Bank verbinden")
        case .agents: cm("Open agents", "Agenten öffnen")
        case .boards: cm("Open boards", "Boards öffnen")
        case .month: cm("View month", "Monat ansehen")
        case .paired: cm("Paired reports", "Gekoppelte Berichte")
        case .newProject: cm("Create project", "Projekt anlegen")
        case .dashboard: cm("Supabase dashboard", "Supabase-Dashboard")
        case .setup: cm("Setup assistant", "Einrichtungsassistent")
        case .enable: cm("My Enable apps", "Meine Enable-Apps")
        case .terms: cm("Check terms", "Bedingungen prüfen")
        case .linked: cm("Linking guide", "Konten verknüpfen")
        case .bankHelp: cm("Mac bank guide (DE)", "Anleitung für den Mac")
        case .reportHelp: cm("Existing setup (DE)", "Bestehendes System")
        case .agentHelp: cm("Connection guide", "Verbindungshilfe")
        }
    }
    var symbol: String {
        switch self {
        case .sync: "arrow.triangle.2.circlepath"
        case .files: "tray.full"
        case .bankForm: "building.columns"
        case .agents: "sparkles"
        case .boards: "square.grid.2x2"
        case .month: "calendar"
        case .paired: "lock.icloud"
        case .newProject: "plus"
        case .dashboard: "server.rack"
        case .setup: "list.number"
        case .enable: "building.columns"
        case .terms: "doc.text"
        case .linked: "link"
        case .bankHelp: "book"
        case .reportHelp: "doc"
        case .agentHelp: "link"
        }
    }
    var destination: URL? {
        switch self {
        case .newProject: URL(string: "https://supabase.com/dashboard/new")
        case .dashboard: URL(string: "https://supabase.com/dashboard")
        case .setup: CumulusPage.setup.url
        case .enable: URL(string: "https://enablebanking.com/cp/applications")
        case .terms: URL(string: "https://enablebanking.com/terms/")
        case .linked: URL(string: "https://enablebanking.com/docs/api/linked-accounts/")
        case .bankHelp: URL(string: "https://github.com/bennetkoch/cumulus/blob/main/app/docs/Bank.md")
        case .reportHelp: URL(string: "https://github.com/bennetkoch/cumulus/blob/main/app/docs/Shared.md")
        case .agentHelp: URL(string: "https://github.com/bennetkoch/cumulus/blob/main/docs/" + cm("agent-boards.md", "agent-boards.de.md"))
        default: nil
        }
    }
}

struct GuidedPage {
    var heading: String
    var explanation: String
    var links: [GuideRoute]
    var related: [GuideTopic]
    init(_ heading: String, _ explanation: String, _ links: [GuideRoute], _ related: [GuideTopic]) {
        self.heading = heading
        self.explanation = explanation
        self.links = links
        self.related = related
    }
}

public enum GuideTopic: String, Sendable, CaseIterable, Identifiable {
    case start, server, bank, existing, agent, progress
    public var id: String { rawValue }
    var label: String {
        switch self {
        case .start: cm("Start here", "Hier starten")
        case .server: cm("Your Supabase", "Eigenes Supabase")
        case .bank: cm("Enable Banking", "Enable Banking")
        case .existing: cm("Existing report", "Bestehender Bericht")
        case .agent: cm("AI agents", "KI-Agenten")
        case .progress: cm("Goals and boards", "Ziele und Boards")
        }
    }
    var symbol: String {
        switch self {
        case .start: "map"
        case .server: "server.rack"
        case .bank: "building.columns"
        case .existing: "rectangle.connected.to.line.below"
        case .agent: "sparkle.magnifyingglass"
        case .progress: "chart.xyaxis.line"
        }
    }
    var pages: [GuidedPage] {
        switch self {
        case .start:
            [
                GuidedPage(
                    cm("What do you already have?", "Was hast du schon?"),
                    cm("Using your own finance server? Choose Existing report. For a new workspace, start on one device or set up your own Supabase project.", "Dein Finanzserver läuft schon? Wähle Bestehender Bericht. Für einen neuen Bereich kannst du auf einem Gerät starten oder dein eigenes Supabase einrichten."),
                    [], [.existing, .server]),
                GuidedPage(
                    cm("Bring your data", "Bring deine Daten mit"),
                    cm("Start with a bank export or use your own Enable Banking access on Mac. Supabase syncs your workspace. It does not connect your bank.", "Starte mit einem Kontoexport oder deinem eigenen Enable-Zugang am Mac. Supabase gleicht deinen Bereich ab. Den Bankzugriff richtest du separat ein."),
                    [.files], [.bank]),
                GuidedPage(
                    cm("Ask one good question", "Stell eine konkrete Frage"),
                    cm("Try “What did I really save by cooking more?” Ask your agent to compare groceries and deliveries. Check its numbers and save a board.", "Frag etwa „Was spare ich wirklich, wenn ich häufiger koche?“ Lass deinen Agenten Lebensmittel und Lieferdienste vergleichen. Prüfe die Zahlen und speichere ein Board."),
                    [], [.agent, .progress]),
                GuidedPage(
                    cm("Take it with you", "Auf dem iPhone weiter"),
                    cm("Connect the same workspace on both devices. Keep your recovery key separate. Cumulus checks your goals as new entries arrive.", "Verbinde beide Geräte mit demselben Bereich. Bewahre deinen Wiederherstellungsschlüssel separat auf. Cumulus prüft deine Ziele mit neuen Buchungen."),
                    [.sync], [.server]),
            ]
        case .server:
            [
                GuidedPage(
                    cm("New or already connected?", "Neu oder schon verbunden?"),
                    cm("On a second device, open the settings file exported from Sync. It supplies your server address and public key. If you have a private report server, leave it intact.", "Am zweiten Gerät öffnest du die unter Sync exportierte Einstellungsdatei. Sie enthält Serveradresse und öffentlichen Schlüssel. Lass einen bestehenden privaten Berichtsserver unverändert."),
                    [.sync], [.existing]),
                GuidedPage(
                    cm("Choose an empty project", "Leeres Projekt wählen"),
                    cm("For a new setup, create a dedicated Supabase project. Check the plan first. Open the Cumulus assistant and run its project check in the SQL Editor.", "Lege für einen neuen Bereich ein eigenes, leeres Supabase-Projekt an. Prüfe vorher den Tarif. Starte den Assistenten und führe die Projektprüfung im SQL Editor aus."),
                    [.setup, .newProject], []),
                GuidedPage(
                    cm("Check before installing", "Vor der Einrichtung prüfen"),
                    cm("Install only after CUMULUS_EMPTY. For CUMULUS_READY_V1 skip installation. Stop on any other result. Follow the assistant to enable email codes.", "Installiere nur bei CUMULUS_EMPTY. Bei CUMULUS_READY_V1 überspringst du die Installation. Sonst anhalten. Aktiviere die E-Mail-Codes mit dem Assistenten."),
                    [.setup], []),
                GuidedPage(
                    cm("Test the connection", "Verbindung testen"),
                    cm("Enter the project ID or URL and the Publishable Key. Choose Test connection and check the host before signing in. Never enter an admin key.", "Gib Projekt-ID oder URL und den Publishable Key ein. Prüfe die Verbindung und den angezeigten Server vor der Anmeldung. Verwende niemals einen Admin-Schlüssel."),
                    [.sync, .dashboard], []),
                GuidedPage(
                    cm("Open the same workspace", "Denselben Bereich öffnen"),
                    cm("Verify your email. Save the recovery key separately. On your other device use the same project and email, then unlock the workspace with its key.", "Bestätige deine E-Mail. Sichere den Wiederherstellungsschlüssel getrennt. Nutze am zweiten Gerät dasselbe Projekt und dieselbe E-Mail. Entsperre den Bereich mit dem Schlüssel."),
                    [.sync], []),
            ]
        case .bank:
            [
                GuidedPage(
                    cm("Use your own access", "Dein eigener Zugang"),
                    cm("Use the standalone Mac app for your own linked personal accounts. Already running your own scheduled collector? Keep that connection and use Existing report.", "Nutze die eigenständige Mac-App für deine eigenen verknüpften Privatkonten. Läuft dein automatischer Abruf schon? Behalte ihn und wähle Bestehender Bericht."),
                    [.bankForm], [.existing]),
                GuidedPage(
                    cm("Plan the return address", "Rückkehradresse vorbereiten"),
                    cm("Before registering, save the return page from the Mac bank form. Serve it over HTTPS at /kontur/callback without URL logging. Register that address. Skip this if you have an active API session.", "Sichere die Rückkehrseite vor der Registrierung im Bankdialog am Mac. Stelle sie per HTTPS unter /kontur/callback ohne URL-Protokolle bereit. Registriere diese Adresse. Bei gültiger API-Sitzung entfällt das."),
                    [.bankForm, .bankHelp], []),
                GuidedPage(
                    cm("Register a personal app", "Private Anwendung anlegen"),
                    cm("Check Enable’s terms and costs. Register a Production app with account information access. Keep the private PEM on your Mac. Never paste it into a chat.", "Prüfe Bedingungen und Kosten bei Enable. Registriere eine Production-App mit Kontoinformationszugriff. Verwahre die private PEM-Datei am Mac. Teile sie nie im Chat."),
                    [.enable, .terms], []),
                GuidedPage(
                    cm("Link your own accounts", "Eigene Konten verknüpfen"),
                    cm("In Enable, select Activate by linking accounts. This restricts your application to those accounts. The bank still asks you to authorize a session separately.", "Wähle bei Enable „Activate by linking accounts“. So begrenzt du die Anwendung auf die verknüpften Konten. Deine Bank fragt dich danach separat nach der Freigabe für eine Sitzung."),
                    [.enable, .linked], []),
                GuidedPage(
                    cm("Review the import on Mac", "Import am Mac prüfen"),
                    cm("For agent boards, open Devices and sync → Data → Connect bank. Use your Application ID, PEM and personal session. Check the account and currency before confirming. Refresh is optional and ends on lock or close.", "Für Agentenboards wähle Geräte und Sync → Daten → Bank verbinden. Nutze Application ID, PEM und deine Sitzung. Prüfe Konto und Währung vor der Übernahme. Der optionale Abruf endet beim Sperren oder Schließen."),
                    [.bankForm, .files], []),
            ]
        case .existing:
            [
                GuidedPage(
                    cm("Keep your current setup", "Bestehendes System behalten"),
                    cm("Keep the original project, bank approvals and schedules. Never install the new workspace schema over that database. Open Devices and sync from your paired Mac report.", "Behalte Projekt, Bankfreigaben und Zeitpläne. Installiere das neue Schema nie über dieser Datenbank. Öffne im gekoppelten Mac-Bericht Geräte und Sync."),
                    [.reportHelp, .files, .paired], []),
                GuidedPage(
                    cm("Review your first copy", "Erste Kopie prüfen"),
                    cm("Unlock your report on the Mac. Under Data, review what will be copied, then confirm. Back up an existing workspace before replacing it. The original stays in place.", "Entsperre deinen Bericht am Mac. Prüfe unter Daten, was übernommen wird. Sichere einen vorhandenen Bereich vor jedem Ersetzen. Das Original bleibt erhalten."),
                    [.files], []),
                GuidedPage(
                    cm("Keep your dashboards", "Boards behalten"),
                    cm("Check for new entries first. In Data you can then opt in to updates from this report while both views are open and unlocked on this Mac. Conflicts pause updates. Device sync is a separate choice.", "Prüfe zuerst neue Buchungen. Unter Daten kannst du danach neue Einträge aus diesem Bericht automatisch übernehmen, solange beide Ansichten am Mac geöffnet und entsperrt sind. Konflikte pausieren die Übernahme. Den Geräteabgleich wählst du separat."),
                    [.files], [.server]),
            ]
        case .agent:
            [
                GuidedPage(
                    cm("Choose what you share", "Freigabe festlegen"),
                    cm("On your Mac, open Agents in your workspace. Choose the accounts and totals your question needs. An AI service can keep the answers it receives.", "Öffne am Mac die Agenten in deinem Bereich. Wähle nur die Konten und Summen, die deine Frage braucht. Ein KI-Dienst kann empfangene Antworten speichern."),
                    [.agents], []),
                GuidedPage(
                    cm("Start with read access", "Mit Lesen beginnen"),
                    cm("Use Desktop plugin → Install plugin on a compatible Mac. Restart your client and select Cumulus Workspace. Unlock Cumulus MCP in the menu bar and grant temporary access.", "Wähle am kompatiblen Mac Desktop-Plugin → Plugin installieren. Starte den Client neu und wähle Cumulus Workspace. Entsperre Cumulus MCP in der Menüleiste und gib den Zugriff kurz frei."),
                    [.agentHelp, .agents], []),
                GuidedPage(
                    cm("Turn the answer into a plan", "Aus der Antwort wird ein Plan"),
                    cm("Ask for a limit, the reason and a monthly chart. Allow dashboard reading and saving separately. Ask the agent to read the result back, then end access.", "Bitte um ein Limit, eine Begründung und ein Monatsdiagramm. Gib Lesen und Speichern von Boards separat frei. Lass den Agenten das Ergebnis erneut lesen und beende die Freigabe."),
                    [.boards], []),
            ]
        case .progress:
            [
                GuidedPage(
                    cm("Open a board", "Board öffnen"),
                    cm("Select a saved analysis. Compare the target with the actual amount for the same accounts and currency. You can also review a board file from your chat before saving.", "Öffne eine gespeicherte Analyse. Vergleiche Ziel und Ist für dieselben Konten und dieselbe Währung. Eine Board-Datei aus dem Chat kannst du vor dem Speichern prüfen."),
                    [.boards, .agents], []),
                GuidedPage(
                    cm("Is the month complete?", "Ist der Monat vollständig?"),
                    cm("An open month can still change. Missing numbers can mean missing entries. Check the dates and account selection before judging your progress.", "Ein offener Monat kann sich noch ändern. Fehlen Werte, fehlen eventuell Buchungen. Prüfe Zeitraum und Kontenauswahl, bevor du den Fortschritt bewertest."),
                    [.month], []),
                GuidedPage(
                    cm("Check again next month", "Nächsten Monat nachsehen"),
                    cm("Import or sync new entries. Open goal progress or ask your agent what changed. A dashboard can track savings. It cannot transfer money.", "Importiere neue Buchungen oder starte den Abgleich. Öffne den Zielverlauf oder frag deinen Agenten, was sich geändert hat. Ein Board verfolgt Ziele und kann kein Geld bewegen."),
                    [.boards, .sync], []),
            ]
        }
    }
}

/// A related tour returns to the exact step where the reader left off.
struct GuideCursor: Equatable {
    var topic: GuideTopic
    var position = 0
    var path: [Int] = []
    var parents: [GuideTopic] = []
    var atEnd: Bool { position + 1 == topic.pages.count }
    var atStart: Bool { position == 0 && path.isEmpty }
    mutating func next() {
        if atEnd { return }
        position += 1
    }
    mutating func back() {
        if position > 0 { position -= 1 }
        else { returnToParent() }
    }
    mutating func returnToParent() {
        if let page = path.popLast(), let origin = parents.popLast() {
            topic = origin
            position = page
        }
    }
    mutating func choose(_ next: GuideTopic, related: Bool = false) {
        if related && next != topic && !parents.contains(next) {
            path.append(position)
            parents.append(topic)
        } else {
            path.removeAll()
            parents.removeAll()
        }
        position = 0
        topic = next
    }
}

/// A tour can change screens only after an explicit in-app shortcut. Exiting
/// through Done, Escape or an interactive dismissal does not navigate.
public struct CumulusGuideButton: View {
    private let topic: GuideTopic
    private let prominent: Bool
    private let routes: [GuideRoute]
    private let navigate: (GuideRoute) -> Void
    @State private var visible = false
    @State private var pending: GuideRoute?
    @Environment(\.konturPalette) private var skin

    public init(_ topic: GuideTopic, prominent: Bool = false, routes: [GuideRoute] = [],
                navigate: @escaping (GuideRoute) -> Void = { _ in }) {
        self.topic = topic
        self.prominent = prominent
        self.routes = routes
        self.navigate = navigate
    }
    private var name: String { cm("Guide to ", "Tour für ") + topic.label }
    public var body: some View {
        Button {
            pending = nil
            visible = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: prominent ? "questionmark.circle" : "info.circle")
                    .font(.system(size: 17, weight: .medium))
                if prominent { Text(cm("Guide", "Tour")).font(.subheadline.weight(.medium)) }
            }
            .padding(.horizontal, prominent ? 10 : 4)
            #if os(iOS)
            .frame(minWidth: 44, minHeight: 44)
            #else
            .frame(minWidth: 30, minHeight: 30)
            #endif
            .foregroundStyle(skin.text)
            .background(prominent ? skin.control.opacity(0.67) : .clear, in: Capsule())
            .contentShape(Rectangle())
        }.buttonStyle(.plain)
        .help(name).accessibilityLabel(name).accessibilityIdentifier("guide-" + topic.rawValue)
        .sheet(isPresented: $visible, onDismiss: {
            if let pending, routes.contains(pending) {
                self.pending = nil
                navigate(pending)
            }
        }) {
            CumulusGuide(topic, routes: routes) { route in
                pending = route
                visible = false
            }
            .environment(\.konturPalette, skin)
        }
    }
}

public struct CumulusGuide: View {
    @State private var cursor: GuideCursor
    @Environment(\.konturPalette) private var skin
    @Environment(\.dynamicTypeSize) private var size
    @AccessibilityFocusState private var focused: Bool
    let routes: [GuideRoute]
    let finish: (GuideRoute?) -> Void
    public init(_ topic: GuideTopic, routes: [GuideRoute], finish: @escaping (GuideRoute?) -> Void) {
        _cursor = State(initialValue: GuideCursor(topic: topic))
        self.routes = routes
        self.finish = finish
    }
    private var page: GuidedPage { cursor.topic.pages[cursor.position] }
    private var progress: String {
        let n = cursor.position + 1
        let count = cursor.topic.pages.count
        return cm("Step \(n) of \(count)", "Schritt \(n) von \(count)")
    }
    public var body: some View {
        VStack(spacing: 0) {
            HStack {
                Menu {
                    ForEach(GuideTopic.allCases) { topic in
                        Button { cursor.choose(topic) } label: {
                            Label(topic.label, systemImage: topic == cursor.topic ? "checkmark" : topic.symbol)
                        }.accessibilityIdentifier("topic-" + topic.rawValue)
                    }
                } label: {
                    Label(cursor.topic.label, systemImage: cursor.topic.symbol)
                        .font(.headline).lineLimit(2)
                }
                #if os(macOS)
                .menuStyle(.borderlessButton).fixedSize()
                #endif
                .accessibilityLabel(cm("Choose a guide", "Tour auswählen"))
                .accessibilityValue(cursor.topic.label)
                .accessibilityIdentifier("guide-topics")
                Spacer(minLength: 6)
                Button { finish(nil) } label: {
                    Image(systemName: "xmark").font(.body.weight(.medium))
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .accessibilityLabel(cm("Close guide", "Tour schließen"))
                    .accessibilityIdentifier("guide-close")
            }
            .padding(.horizontal, 22).padding(.top, 12).padding(.bottom, 5)
            HStack(spacing: 5) {
                ForEach(cursor.topic.pages.indices, id: \.self) { i in
                    Capsule().fill(i <= cursor.position ? skin.accent : skin.edge)
                        .frame(height: 4)
                }
            }.padding(.horizontal, 24).accessibilityHidden(true)
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    Text(progress).font(.subheadline.weight(.medium)).foregroundStyle(skin.quiet)
                        .accessibilityHidden(true)
                    Text(page.heading).font(.title.weight(.semibold)).tracking(-0.6)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(progress + ". " + page.heading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityFocused($focused)
                        .accessibilityIdentifier("guide-heading")
                    Text(page.explanation).font(.body).lineSpacing(4)
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(page.links, id: \.rawValue) { link in
                            if let url = link.destination {
                                Link(destination: url) {
                                    row(link.label, link.symbol, "arrow.up.right")
                                }.buttonStyle(.plain).accessibilityHint(url.host ?? "")
                                    .accessibilityIdentifier("guide-link-" + link.rawValue)
                            } else if routes.contains(link) {
                                Button { finish(link) } label: {
                                    row(link.label, link.symbol, "arrow.right")
                                }.buttonStyle(.plain).accessibilityIdentifier("guide-open-" + link.rawValue)
                            }
                        }
                        ForEach(page.related) { topic in
                            Button { cursor.choose(topic, related: true) } label: {
                                row(topic.label, topic.symbol, "chevron.right")
                            }.buttonStyle(.plain).accessibilityIdentifier("guide-related-" + topic.rawValue)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
            }.id(cursor.topic.rawValue + "-" + String(cursor.position))
            Divider()
            let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 10))
            layout {
                if !cursor.atStart {
                    Button { cursor.back() } label: {
                        Label(cm("Back", "Zurück"), systemImage: "chevron.left").frame(minHeight: 44)
                    }.buttonStyle(.plain).accessibilityIdentifier("guide-back")
                }
                if !size.isAccessibilitySize { Spacer(minLength: 5) }
                Button {
                    if !cursor.atEnd { cursor.next() }
                    else if !cursor.parents.isEmpty { cursor.returnToParent() }
                    else { finish(nil) }
                } label: {
                    Text(cursor.atEnd ? (cursor.parents.isEmpty ? cm("Done", "Fertig") : cm("Return", "Zur Tour")) : cm("Next", "Weiter"))
                        .font(.body.weight(.semibold)).padding(.horizontal, 21).frame(minHeight: 44)
                        .foregroundStyle(skin.onFill).background(skin.accent, in: Capsule())
                }.buttonStyle(.plain).keyboardShortcut(.defaultAction).accessibilityIdentifier("guide-next")
            }.padding(.horizontal, 24).padding(.vertical, 12)
        }
        .onChange(of: cursor) { _, _ in focused = true }
        .foregroundStyle(skin.text).tint(skin.accent)
        .background {
            LinearGradient(colors: [skin.wash, skin.canvas], startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        #if os(macOS)
        .frame(width: 480, height: 474)
        #else
        .presentationDetents([.large])
        #endif
    }
    private func row(_ title: String, _ symbol: String, _ arrow: String) -> some View {
        HStack(spacing: 10) {
            if !size.isAccessibilitySize {
                Image(systemName: symbol).frame(width: 22).foregroundStyle(skin.accent).accessibilityHidden(true)
            }
            Text(title).font(.body.weight(.medium)).multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 2)
            Image(systemName: arrow).font(.footnote.weight(.semibold)).foregroundStyle(skin.quiet)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14).padding(.vertical, 6).frame(minHeight: 46)
        .background(skin.control.opacity(0.84), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(skin.edge, lineWidth: 0.6))
        .contentShape(Rectangle())
    }
}
