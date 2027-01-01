import AppKit
import KonturCore
import SwiftUI

/// The personal server is a separate, locked process. Unlike the sample
/// server it never starts with a grant. It has no account, sync or bank UI.
@MainActor final class PersonalAgentHost: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let access: PersonalConsent
    init(relayed: Bool = false) {
        access = PersonalConsent(relayed: relayed)
        super.init()
    }
    private var status: NSStatusItem?
    private var panel: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "cloud.fill", accessibilityDescription: "Cumulus MCP")
        item.button?.imagePosition = .imageLeading
        item.button?.title = access.relayed ? " Cumulus · ChatGPT" : " Cumulus MCP"
        item.button?.target = self
        item.button?.action = #selector(show)
        status = item
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(secure), name: name, object: nil)
        }
        for name in ["com.apple.screenIsLocked", "app.cumulus.personal.revoked"] {
            DistributedNotificationCenter.default().addObserver(
                self, selector: #selector(secure), name: .init(name), object: nil,
                suspensionBehavior: .deliverImmediately)
        }
        let share = access.share
        let relay = access.relayed
        let consent = access
        DispatchQueue.global(qos: .userInitiated).async {
            let server = Transport(share, dashboards: true)
            if relay {
                server.confirmCall = { grant, name, draft in
                    let decision = RelayDecision(grant: grant, name: name, draft: draft)
                    DispatchQueue.main.async { consent.prompt(decision) }
                    return decision.result()
                }
            }
            server.serve()
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
    @objc private func show() {
        if panel == nil {
            let frame = NSRect(
                x: 0, y: 0, width: 615, height: min(635, (NSScreen.main?.visibleFrame.height ?? 730) - 72))
            let w = NSWindow(
                contentRect: frame, styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.isRestorable = false
            w.isReleasedWhenClosed = false
            w.title = access.relayed ? "Cumulus · ChatGPT" : "Cumulus MCP"
            w.titlebarAppearsTransparent = true
            w.minSize = NSSize(width: 535, height: 465)
            w.contentView = NSHostingView(rootView: PersonalAgentWindow(access: access).konturAppearance())
            w.delegate = self
            w.center()
            panel = w
        }
        access.check()
        panel?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
    @objc private func secure(_ notification: Notification) { access.end() }
    func windowWillClose(_ notification: Notification) { access.end() }
    func applicationWillTerminate(_ notification: Notification) {
        access.end()
        if let status { NSStatusBar.system.removeStatusItem(status) }
    }
    func applicationShouldSaveApplicationState(_ app: NSApplication) -> Bool { false }
    func applicationShouldRestoreApplicationState(_ app: NSApplication) -> Bool { false }
}

@MainActor final class PersonalConsent: ObservableObject {
    let share = AgentShare()
    @Published private(set) var preview: PersonalProjection?
    @Published private(set) var busy = false
    @Published private(set) var authorized = false
    @Published private(set) var note: String?
    private var request = UUID()
    let relayed: Bool
    @Published private(set) var pending: RelayDecision?
    init(relayed: Bool = false) { self.relayed = relayed }

    func prompt(_ decision: RelayDecision) {
        guard relayed, authorized, share.grant?.id == decision.grant,
              pending == nil, !decision.expired else {
            decision.decide(false)
            return
        }
        pending = decision
        NSApp.requestUserAttention(.informationalRequest)
    }
    func decide(_ decision: RelayDecision, allow: Bool) {
        guard pending === decision else { decision.decide(false); return }
        pending = nil
        decision.decide(allow && authorized && share.grant?.id == decision.grant)
    }

    func review() async {
        guard !busy, preview == nil, !authorized else { return }
        let operation = UUID()
        request = operation
        busy = true
        note = nil
        defer { if operation == request { busy = false } }
        do {
            let item = try await PersonalProjection.request()
            guard operation == request, item.ready else { return }
            preview = item
        } catch {
            if operation == request {
                note = cm(
                    "Unlock the saved workspace on this Mac. If it’s empty, add data in Cumulus first.",
                    "Entsperre den gespeicherten Bereich dieses Mac. Ist er leer, füge zuerst in Cumulus Daten hinzu."
                )
            }
        }
    }
    func allow(_ tools: Set<String>, _ minutes: Int) {
        guard !busy, !authorized, let preview else { return }
        do {
            try preview.allow(share, tools: tools, minutes: minutes)
            authorized = true
            self.preview = nil
        } catch { end(changed: true) }
    }
    func end(changed: Bool = false) {
        request = UUID()
        share.revoke()
        pending?.decide(false)
        pending = nil
        preview = nil
        busy = false
        authorized = false
        note =
            changed
            ? cm(
                "The session ended. Review the latest local copy to share again.",
                "Die Sitzung ist beendet. Prüfe vor einer neuen Freigabe die aktuelle lokale Kopie.") : nil
    }
    func check() {
        if let pending, pending.expired { decide(pending, allow: false) }
        if (authorized && share.grant == nil) || preview?.ready == false { end(changed: true) }
    }
}

struct PersonalAgentWindow: View {
    @ObservedObject var access: PersonalConsent
    @State private var tools: Set<String> = ["spending_clusters"]
    @State private var cashflow = false
    @State private var dashboards = false
    @State private var write = false
    @State private var minutes = 5
    @Environment(\.konturPalette) private var skin
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    ContourMark().frame(width: 42, height: 42)
                    Text("Cumulus").font(.system(size: 25, weight: .semibold)).tracking(-1.5)
                    Spacer()
                    KonturLanguageSwitch()
                }
                if access.relayed {
                    Label(cm("ChatGPT tunnel · Confirm each request on this Mac.",
                             "ChatGPT-Tunnel · Bestätige jede Anfrage an diesem Mac."), systemImage: "lock.shield")
                        .foregroundStyle(skin.quiet)
                }
                if access.authorized {
                    if let pending = access.pending {
                        RelayReview(access: access, item: pending)
                    }
                    active
                } else if let scope = access.preview {
                    Text(cm("Review this session", "Diese Sitzung prüfen")).font(.title.bold())
                    let accounts =
                        scope.accountCount == 1
                        ? cm("1 account", "1 Konto")
                        : cm("\(scope.accountCount) accounts", "\(scope.accountCount) Konten")
                    Text(
                        "\(scope.period)  ·  \(scope.currency)  ·  \(accounts)  ·  "
                            + cm(
                                "\(scope.observedMonths) of 6 months with spending",
                                "\(scope.observedMonths) von 6 Monaten mit Ausgaben"))
                    boardChoices
                    ReadChoices(tools: $tools, minutes: $minutes)
                    Text(
                        cm(
                            "Only approve a session you started. The local client’s identity can’t be verified. Individual amounts may be identifiable. The client may send results to its AI provider and keep them.",
                            "Erlaube nur eine selbst gestartete Sitzung. Die Identität des lokalen Clients lässt sich nicht prüfen. Einzelbeträge können erkennbar sein. Der Client kann die Ergebnisse an seinen KI-Anbieter senden und speichern."
                        )
                    )
                    .font(.callout).foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Action(cm("Cancel", "Abbrechen"), nil, .outline) { access.end() }
                        Spacer()
                        Action(
                            write ? cm("Allow writing for \(minutes) min", "Schreiben für \(minutes) Min. erlauben")
                                : cm("Allow for \(minutes) minutes", "\(minutes) Minuten erlauben"), "lock.open", .solid
                        ) {
                            var chosen = tools
                            if cashflow { chosen.insert(BoardTools.summary) }
                            if dashboards { chosen.insert(BoardTools.progress) }
                            if write && dashboards { chosen.insert(BoardTools.publish) }
                            access.allow(chosen, minutes)
                        }.disabled(tools.isEmpty && !cashflow && !dashboards)
                    }
                } else {
                    Text(cm("Choose what your agent can do", "Was darf dein Agent?")).font(.title.bold())
                    Text(
                        cm(
                            "Review the workspace saved on this Mac. Your client has no access until you confirm the tools and time limit.",
                            "Prüfe den auf diesem Mac gespeicherten Bereich. Dein Client erhält erst Zugriff, wenn du Werkzeuge und Dauer bestätigst."
                        ))
                    if !access.relayed {
                        Label(cm("No cloud connection required", "Keine Cloud-Verbindung erforderlich"), systemImage: "macbook")
                    } else {
                        Text(cm("Only use a tunnel reserved for you. Cumulus cannot identify the ChatGPT conversation or caller. Deny unexpected requests.",
                                "Verwende nur einen eigenen Tunnel. Cumulus kann Chat und Absender nicht identifizieren. Lehne unerwartete Anfragen ab."))
                            .font(.callout).foregroundStyle(skin.quiet)
                    }
                    Label(
                        cm(
                            "Account names, transaction text and keys stay on this device.",
                            "Kontonamen, Buchungstexte und Schlüssel bleiben auf diesem Gerät."),
                        systemImage: "lock.shield")
                    if let note = access.note { Text(note).foregroundStyle(skin.signal) }
                    if access.busy { ProgressView() }
                    Action(cm("Unlock and review", "Entsperren und prüfen"), "lock.open", .solid) {
                        cashflow = false
                        dashboards = false
                        write = false
                        Task { await access.review() }
                    }.disabled(access.busy)
                }
            }.padding(26).frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 14)).foregroundStyle(skin.text)
        .background { skin.desktopCanvas }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                access.check()
            }
        }
        .onChange(of: access.authorized) { _, enabled in
            if !enabled {
                minutes = 5
                tools = ["spending_clusters"]
                cashflow = false
                dashboards = false
                write = false
            }
        }
    }
    private var boardChoices: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(cm("Dashboards and goals", "Dashboards und Ziele"), systemImage: "square.grid.2x2")
                .font(.headline)
            Toggle(toolLabel(BoardTools.summary), isOn: $cashflow)
            Toggle(toolLabel(BoardTools.progress), isOn: $dashboards)
                .onChange(of: dashboards) { _, enabled in if !enabled { write = false } }
            Text(cm("Progress includes AI notes, recommendations and the underlying monthly amounts, including income.",
                    "Der Fortschritt umfasst KI-Texte, Empfehlungen und die zugehörigen Monatsbeträge einschließlich Einnahmen."))
                .muted(12)
            Divider()
            Toggle(toolLabel(BoardTools.publish), isOn: $write).disabled(!dashboards)
            if write {
                Text(cm("Changes save immediately and follow your sync settings. A previous version is kept. Update all devices before saving your first dashboard. No access to edit entries or bank connections.",
                        "Änderungen werden sofort gespeichert und folgen deinen Sync-Einstellungen. Eine Vorversion bleibt erhalten. Aktualisiere vor dem ersten Dashboard alle Geräte. Buchungen und Bankzugänge können nicht geändert werden."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            } else if !dashboards {
                Text(cm("Allow reading dashboards before enabling writes.",
                        "Erlaube zuerst das Lesen von Dashboards, um Schreiben freizugeben.")).muted(12)
            }
        }.toggleStyle(.checkbox).padding(16).card(skin.tile, stroke: false)
    }
    @ViewBuilder var active: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            if let grant = access.share.grant, let end = grant.expires {
                let seconds = max(0, ContinuousClock.now.duration(to: end).components.seconds)
                VStack(alignment: .leading, spacing: 16) {
                    Text(cm("Reading the local summary", "Zugriff auf die Auswertung")).font(.title.bold())
                    Text("\(seconds/60):" + String(format: "%02lld", seconds % 60)).font(
                        .largeTitle.bold().monospacedDigit())
                    Text(grant.allowedTools.sorted().map(toolLabel).joined(separator: "  ·  "))
                    Action(cm("Revoke now", "Zugriff beenden"), "lock", .solid) { access.end() }
                    Text(
                        cm(
                            "Closing this window, locking the Mac or saving outside this session ends access. Your client can retain earlier results.",
                            "Schließen, Sperren oder Speichern außerhalb dieser Sitzung beendet den Zugriff. Dein Client kann frühere Ergebnisse behalten."
                        )
                    )
                    .foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
                    Divider()
                    Text(cm("Recent calls", "Letzte Aufrufe")).font(.headline)
                    let events = access.share.recentReads
                    if events.isEmpty { Text(cm("No calls yet.", "Noch keine Aufrufe.")) }
                    ForEach(Array(events.reversed().enumerated()), id: \.offset) { _, item in
                        HStack {
                            Text(item.time, style: .time)
                            Text(toolLabel(item.tool))
                            Spacer()
                            Text(!item.allowed ? cm("Blocked", "Blockiert") :
                                    (item.tool == BoardTools.publish ? cm("Saved", "Gespeichert") : cm("Read", "Gelesen")))
                        }.font(.callout)
                    }
                }
            }
        }
    }
}

struct PersonalAgentSetup: View {
    @ObservedObject var mirror: Workspace
    @State private var copied: Int?
    @Environment(\.konturPalette) private var skin
    private var executable: String { Bundle.main.executableURL?.path ?? "" }
    private var command: String {
        "codex mcp add cumulus -- '" + executable.replacingOccurrences(of: "'", with: "'\\''") + "' --personal"
    }
    private var json: String {
        let value: Payload = [
            "mcpServers": ["cumulus": ["command": executable, "args": ["--personal"]] as Payload]
        ]
        return String(
            decoding: (try? JSONSerialization.data(
                withJSONObject: value, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data(),
            as: UTF8.self)
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(cm("Connect your agent", "Agent verbinden")).font(.title2.bold())
            Text(cm("Cumulus recalculates limits and savings from this workspace whenever new entries arrive. Agents can update dashboards. They cannot change entries or move money.",
                    "Cumulus prüft Limits und Sparziele anhand neuer Buchungen in diesem Bereich. Agenten können Dashboards aktualisieren. Buchungen und Zahlungen bleiben gesperrt."))
                .foregroundStyle(skin.quiet).lineSpacing(2)
            Text(
                cm(
                    "1. Add the local MCP server to your client. It starts locked.",
                    "1. Füge deinem Client den lokalen MCP-Server hinzu. Er startet gesperrt."))
            HStack {
                Action(
                    copied == 1 ? cm("Copied", "Kopiert") : cm("Copy Codex command", "Codex-Befehl kopieren"),
                    "terminal", .outline
                ) {
                    LocalPasteboard.copy(command, secret: false)
                    copied = 1
                }
                Action(
                    copied == 2 ? cm("Copied", "Kopiert") : cm("Copy MCP settings", "MCP-Konfiguration kopieren"),
                    "doc.on.doc", .outline
                ) {
                    LocalPasteboard.copy(json, secret: false)
                    copied = 2
                }
            }
            Text(
                cm(
                    "2. Start your client. In the Mac menu bar, open Cumulus MCP and unlock the saved local copy.",
                    "2. Starte den Client. Öffne in der Mac-Menüleiste Cumulus MCP und entsperre die gespeicherte lokale Kopie."
                ))
            Text(
                cm(
                    "3. Review the dates and currency. Allow reading, then optionally saving dashboards, for 5 or 15 minutes. Other workspace changes end the session.",
                    "3. Prüfe Zeitraum und Währung. Erlaube das Lesen und optional das Speichern von Dashboards für 5 oder 15 Minuten. Andere Änderungen am Bereich beenden die Sitzung."
                ))
            Text(
                cm(
                    "Your client can retain results and send them to its AI provider. No server credentials are copied.",
                    "Dein Client kann Ergebnisse speichern und an seinen KI-Anbieter senden. Die Konfiguration enthält keine Server-Zugangsdaten."
                )
            )
            .foregroundStyle(skin.quiet).font(.callout)
        }.fixedSize(horizontal: false, vertical: true).cloudSurface().frame(maxWidth: 660)
    }
}
