import KonturCore
import SwiftUI

struct ConnectPanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @State var tab = 0
    @State var consent = false
    @State var running = false
    @State var result: LocalPlugin.Outcome?
    var body: some View {
        Picker("Client", selection: $tab) {
            Text("ChatGPT Desktop").tag(0)
            Text("Codex CLI").tag(1)
            Text(konturText("Anderer MCP-Client")).tag(2)
        }.labelsHidden().pickerStyle(.segmented).disabled(running)
        if tab == 0 {
            Blurb(
                title: konturText("Lokales Plugin für diesen Mac"),
                copy:
                    konturText("Cumulus registriert die lokale Quelle „kontur-local“ und installiert das enthaltene Plugin über die signierte Codex-CLI. Das ändert dein lokales Profil. Die App sollte an ihrem Speicherort bleiben.")
            )
            Blurb(
                title: konturText("Beim nächsten Chat"),
                copy:
                    konturText("Starte im Chat das Plugin und wähle oben in der Mac-Menüleiste „Cumulus“. Die Sitzung beginnt mit Beispieldaten. Öffne hier den gespeicherten Stand oder eine Datei. Gib die Auswertung separat frei.")
            )
            if let value = result {
                Text(konturText(value.rawValue)).foregroundStyle(value == .success ? skin.accent : skin.signal).fixedSize(
                    horizontal: false, vertical: true)
            } else if LocalPlugin.executable == nil || LocalPlugin.source == nil {
                Text(
                    konturText("Die Desktop-CLI oder das Plugin-Paket fehlt. Verwende die lokale MCP-Konfiguration im dritten Reiter.")
                ).muted()
            } else {
                Toggle(konturText("Lokale Quelle und Plugin in meinem Standardprofil einrichten"), isOn: $consent).toggleStyle(
                    .checkbox
                ).disabled(running)
                HStack {
                    Text(konturText("Zugriff auf private Daten bleibt gesperrt.")).muted(12)
                    Spacer()
                    if running { ProgressView().controlSize(.small) }
                    Action(running ? konturText("Installiere …") : konturText("Plugin installieren"), "arrow.down", .solid) { install() }
                        .disabled(!consent || running)
                }
            }
        } else {
            let code = tab == 1 ? m.setup : m.config
            Blurb(
                title: tab == 1 ? konturText("Als lokalen MCP-Server hinzufügen") : konturText("Serverkonfiguration übernehmen"),
                copy: tab == 1
                    ? konturText("Diesen Befehl in deinem Terminal ausführen und eine neue Codex-Sitzung beginnen. Damit wird die lokale Serverkonfiguration deines Profils geändert.")
                    : konturText("Übernimm nur den Eintrag „kontur“ in die MCP-Konfiguration deines Clients. Der absolute Pfad muss bestehen bleiben.")
            )
            ScrollView {
                Text(code).font(.system(size: 12, design: .monospaced)).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(14).frame(height: tab == 1 ? 112 : 200).card(skin.tile, stroke: false)
            HStack {
                Text(konturText("Nur eine der drei Optionen ist nötig.")).muted(12)
                Spacer()
                CopyAction(
                    title: tab == 1 ? konturText("Befehl kopieren") : konturText("JSON kopieren"), value: code,
                    tag: tab == 1 ? "cli" : "config")
            }
        }
    }
    func install() {
        guard !running, consent else { return }
        running = true
        Task { @MainActor in
            result = await Task.detached(priority: .userInitiated) { LocalPlugin.install() }.value
            running = false
        }
    }
}
