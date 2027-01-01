import AppKit
import KonturCore
import SwiftUI

/// The helper status endpoint is for readiness only. Never follow a redirect
/// or forward cookies, client authentication, user prompts or financial data.
private final class TunnelHealth: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    static func check(_ folder: URL) async -> Bool {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("health")), data.count < 120,
              let value = String(data: data, encoding: .utf8), let url = TunnelPlan.readiness(value) else { return false }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForResource = 2
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        guard let (body, response) = try? await session.data(from: url, delegate: TunnelHealth()),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return false }
        return String(decoding: body, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) == "ready"
    }
}

@MainActor final class TunnelSession: NSObject, ObservableObject {
    static let shared = TunnelSession()
    @Published private(set) var running = false
    @Published private(set) var ready = false
    @Published private(set) var personal = false
    @Published private(set) var issue: String?
    @Published private(set) var minutes = 0
    private var worker: Process?
    private var task: Task<Void, Never>?
    private var generation = UUID()

    private override init() {
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(lock), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(lock),
                                               name: NSApplication.willTerminateNotification, object: nil)
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(lock), name: .init("com.apple.screenIsLocked"), object: nil,
            suspensionBehavior: .deliverImmediately)
    }

    @objc private func lock() { stop() }

    func start(helper: URL, id: String, credential: String, personal: Bool) {
        guard !running else { return }
        let marker = UUID()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(marker.uuidString, isDirectory: true)
        issue = nil
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        } catch { issue = cm("Local session unavailable.", "Lokale Sitzung nicht verfügbar."); return }
        do {
            let client = try TunnelPlan.launch(helper: helper, id: id, credential: credential,
                                               personal: personal, directory: root) { [weak self] in
                try? FileManager.default.removeItem(at: root)
                Task { @MainActor in
                    guard let self, self.generation == marker else { return }
                    self.stop()
                    self.issue = cm("The helper stopped. Check the tunnel ID, runtime key, and access in OpenAI.",
                                    "Das Hilfsprogramm wurde beendet. Prüfe Tunnel-ID, Laufzeitschlüssel und Rechte bei OpenAI.")
                }
            }
            generation = marker
            self.personal = personal
            running = true
            ready = false
            worker = client
            minutes = 15
            let end = ContinuousClock.now.advanced(by: .seconds(900))
            task = Task { [weak self] in
                while !Task.isCancelled {
                    let available = await TunnelHealth.check(root)
                    guard let self, self.generation == marker, !Task.isCancelled else { return }
                    let seconds = ContinuousClock.now.duration(to: end).components.seconds
                    if seconds <= 0 {
                        self.stop()
                        self.issue = cm("Session finished after 15 minutes.", "Sitzung nach 15 Minuten beendet.")
                        return
                    }
                    self.ready = available
                    self.minutes = Int((seconds + 59) / 60)
                    do { try await Task.sleep(for: .seconds(3)) } catch { return }
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: root)
            issue = cm("Couldn’t start the verified helper. Check its version and Mac architecture. Keep macOS security enabled.",
                       "Das geprüfte Hilfsprogramm konnte nicht starten. Prüfe Version und Mac-Architektur. Lass den macOS-Schutz aktiviert.")
        }
    }

    func stop() {
        generation = UUID()
        task?.cancel()
        task = nil
        if personal && running {
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name("app.cumulus.relay.ended"), object: nil, userInfo: nil, deliverImmediately: true)
        }
        if let worker, worker.isRunning { worker.terminate() }
        worker = nil
        running = false
        personal = false
        ready = false
        minutes = 0
    }
}

struct TunnelIndicator: View {
    @ObservedObject private var tunnel = TunnelSession.shared
    var body: some View {
        if tunnel.running {
            let name = tunnel.personal ? "ChatGPT" : "ChatGPT · Demo"
            Button { tunnel.stop() } label: {
                Label(name + " · " + cm("Stop", "Stopp"), systemImage: "stop.circle")
                    .font(.subheadline.weight(.medium)).fixedSize()
            }.buttonStyle(.bordered).help(cm("End tunnel", "Tunnel beenden"))
        }
    }
}

struct ChatGPTLink: View {
    let personal: Bool
    @State private var visible = false
    var body: some View {
        Action(personal ? cm("Connect ChatGPT", "ChatGPT verbinden")
                        : cm("Try ChatGPT with sample data", "ChatGPT mit Beispieldaten"),
               "point.3.connected.trianglepath.dotted", .outline) { visible = true }
            .sheet(isPresented: $visible) {
                TunnelSetup(personal: personal).konturAppearance()
            }
    }
}

private struct TunnelSetup: View {
    @ObservedObject private var relay = TunnelSession.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.konturPalette) private var skin
    @State private var id = ""
    @State private var key = ""
    @State private var helper: URL?
    @State private var isolated = false
    @State private var hidden = false
    @State private var picking = false
    let personal: Bool
    private let platform = "https://platform.openai.com/settings/organization/"
    var body: some View {
        ZStack {
            skin.desktopCanvas.ignoresSafeArea()
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Label("ChatGPT", systemImage: "point.3.connected.trianglepath.dotted").font(.title2.bold())
                    Spacer()
                    Button(cm("Close", "Schließen")) { dismiss() }.keyboardShortcut(.cancelAction)
                }
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if relay.running { running } else { setup }
                        if let issue = relay.issue { Text(issue).foregroundStyle(skin.signal).font(.callout) }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(2)
                }
            }.padding(24).foregroundStyle(skin.text).font(.system(size: 14))
                .opacity(hidden ? 0 : 1).accessibilityHidden(hidden).allowsHitTesting(!hidden)
            if hidden { PrivacyPlate() }
        }.frame(width: 613, height: 525)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willResignActiveNotification)) { _ in
            hidden = true
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hidden = false
        }
        .onReceive(DistributedNotificationCenter.default().publisher(for: Notification.Name("com.apple.screenIsLocked"))) { _ in
            key = ""
            id = ""
            isolated = false
        }
        .onDisappear { key = ""; id = "" }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.executable, .unixExecutable, .data]) { choice in
            if case .success(let value) = choice { helper = value }
        }
    }

    private var setup: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(personal ? cm("Personal dashboards", "Eigene Dashboards") :
                 cm("Sample data only", "Nur Beispieldaten")).font(.title3.bold())
            Text(personal
                 ? cm("Requests arrive through OpenAI. Unlock Cumulus · ChatGPT in the menu bar and confirm every tool call. Your provider can keep the replies. No payments.",
                      "Anfragen laufen über OpenAI. Entsperre Cumulus · ChatGPT in der Menüleiste und bestätige jeden Werkzeugaufruf. Dein KI-Anbieter kann Antworten speichern. Keine Zahlungen.")
                 : cm("Try a dashboard in a separate sample session. Nothing is written to your personal workspace.",
                      "Teste ein Dashboard in einer eigenen Beispielsitzung. Dein persönlicher Bereich bleibt unverändert."))
            Text(cm("This optional connection requires a private OpenAI tunnel, a runtime API key with Tunnels Read + Use and permission to add a custom ChatGPT plugin. Check your plan and charges with OpenAI.",
                    "Diese optionale Verbindung erfordert einen privaten OpenAI-Tunnel, einen Laufzeitschlüssel mit Tunnels Read + Use und das Recht, ein ChatGPT-Plugin hinzuzufügen. Prüfe Tarif und Kosten bei OpenAI."))
                .foregroundStyle(skin.quiet)
            Divider()
            Text(cm("1. Select the official Mac helper", "1. Offizielles Mac-Hilfsprogramm wählen")).font(.headline)
            Text("tunnel-client v" + TunnelPlan.version + " · " + TunnelPlan.architecture)
                .font(.system(.body, design: .monospaced))
            HStack(spacing: 17) {
                Link(cm("OpenAI releases", "OpenAI-Versionen"), destination: URL(string: "https://github.com/openai/tunnel-client/releases/tag/v" + TunnelPlan.version)!)
                Button(cm("Choose tunnel-client…", "tunnel-client wählen …")) { picking = true }
                if let helper { Text(verbatim: helper.lastPathComponent).lineLimit(1) }
            }
            Text(cm("Unzip the matching Mac release and choose the executable. Cumulus verifies it before launch.",
                    "Entpacke die passende Mac-Version und wähle die ausführbare Datei. Cumulus prüft sie vor dem Start."))
                .foregroundStyle(skin.quiet).font(.callout)
            Divider()
            Text(cm("2. Pair this session", "2. Sitzung verbinden")).font(.headline)
            HStack(spacing: 17) {
                Link(cm("Tunnel settings", "Tunnel-Einstellungen"), destination: URL(string: platform + "tunnels")!)
                Link(cm("Runtime API keys", "Laufzeitschlüssel"), destination: URL(string: platform + "api-keys")!)
            }
            TextField("Tunnel ID", text: $id).textFieldStyle(.roundedBorder).privacySensitive()
            SecureField(cm("Runtime key, never an admin key", "Laufzeitschlüssel, kein Admin-Schlüssel"), text: $key)
                .textFieldStyle(.roundedBorder).privacySensitive()
            Text(cm("Only use a tunnel reserved for you. Cumulus cannot identify who is on the other end. Cumulus keeps the runtime key in memory for startup. This session stops after 15 minutes or when you lock your Mac.",
                    "Verwende nur einen eigenen Tunnel. Cumulus kann die Gegenstelle nicht identifizieren. Cumulus hält den Laufzeitschlüssel zum Start im Arbeitsspeicher. Die Sitzung endet nach 15 Minuten oder beim Sperren des Mac."))
                .font(.callout).foregroundStyle(skin.quiet)
            Toggle(cm("Only I have access to this tunnel.", "Nur ich habe Zugriff auf diesen Tunnel."), isOn: $isolated)
            Action(cm("Start private session", "Private Sitzung starten"), "lock.open", .solid) {
                guard let helper, isolated else { return }
                let access = helper.startAccessingSecurityScopedResource()
                defer { if access { helper.stopAccessingSecurityScopedResource() } }
                relay.start(helper: helper, id: id, credential: key, personal: personal)
                key = ""
                isolated = false
            }.disabled(!isolated || helper == nil || !TunnelPlan.accepts(id: id, credential: key))
        }.fixedSize(horizontal: false, vertical: true)
    }

    private var running: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label(relay.ready ? cm("Helper ready", "Hilfsprogramm bereit") : cm("Checking helper…", "Verbindung wird geprüft …"),
                  systemImage: relay.ready ? "checkmark.circle" : "clock")
                .font(.title2.bold())
            Text((relay.personal ? cm("Personal workspace", "Persönlicher Bereich") : cm("Sample only", "Nur Beispiel"))
                 + " · \(relay.minutes) min")
            Text(cm("Add a private plugin in ChatGPT and choose this Secure MCP Tunnel. Use it only in your personal workspace. Local readiness does not confirm the ChatGPT connection.",
                    "Füge in ChatGPT ein privates Plugin hinzu und wähle diesen Secure MCP Tunnel. Nutze ihn ausschließlich in deinem persönlichen Bereich. Die lokale Prüfung bestätigt noch keine ChatGPT-Verbindung."))
            if relay.personal {
                Text(cm("Choose Cumulus · ChatGPT in the Mac menu bar. Allow monthly totals, dashboard history and saving. Review every request on the Mac. Close that window to revoke access.",
                        "Wähle Cumulus · ChatGPT in der Mac-Menüleiste. Erlaube Monatssummen, Dashboard-Verlauf und Speichern. Prüfe jede Anfrage am Mac. Schließe das Fenster, um den Zugriff zu entziehen."))
            }
            Link(cm("ChatGPT settings", "ChatGPT-Einstellungen"), destination: URL(string: "https://chatgpt.com/#settings/Connectors")!)
            let prompt = cm("Review my six months in Cumulus. Tell me where I could save. Publish a dashboard with a spending cap, a trend and two concrete actions. Check which closed months met the goal.",
                            "Analysiere meine sechs Monate in Cumulus. Wo könnte ich sparen? Speichere ein Dashboard mit Ausgabenlimit, Verlauf und zwei konkreten Schritten. Prüfe, in welchen abgeschlossenen Monaten das Ziel erreicht wurde.")
            Text(verbatim: prompt).textSelection(.enabled).padding(14).card(skin.tile)
            HStack {
                Action(cm("Copy prompt", "Frage kopieren"), "doc.on.doc", .outline) {
                    LocalPasteboard.copy(prompt, secret: false)
                }
                Action(cm("End session", "Sitzung beenden"), "stop.circle", .solid) { relay.stop() }
            }
        }.fixedSize(horizontal: false, vertical: true)
    }
}
