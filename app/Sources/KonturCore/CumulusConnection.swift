import Foundation
import SwiftUI

#if os(iOS)
    import UIKit
#elseif os(macOS)
    import AppKit
#endif

public enum LocalPasteboard {
    @MainActor public static func copy(_ text: String, secret: Bool = true) {
        #if os(iOS)
            UIPasteboard.general.setItems(
                [["public.utf8-plain-text": text]],
                options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(secret ? 60 : 300)])
        #elseif os(macOS)
            let board = NSPasteboard.general
            board.clearContents()
            let item = NSPasteboardItem()
            item.setString(text, forType: .string)
            item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
            if secret { item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")) }
            board.writeObjects([item])
            let sequence = board.changeCount
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(secret ? 60 : 300))
                if NSPasteboard.general.changeCount == sequence { NSPasteboard.general.clearContents() }
            }
        #endif
    }
}

#if os(macOS)
    private struct DesktopPrimary: ButtonStyle {
        @Environment(\.konturPalette) private var skin
        @Environment(\.isEnabled) private var enabled
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.font(.system(size: 13, weight: .semibold))
                .foregroundStyle(skin.onFill).padding(.horizontal, 16).frame(minHeight: 34)
                .background(skin.accent.opacity(configuration.isPressed ? 0.76 : 1), in: Capsule())
                .opacity(enabled ? 1 : 0.63).contentShape(Capsule())
        }
    }
#endif

private struct CloudPrimary: ViewModifier {
    @Environment(\.konturPalette) private var skin
    func body(content: Content) -> some View {
        #if os(macOS)
            content.buttonStyle(DesktopPrimary())
        #else
            content.buttonStyle(.borderedProminent).tint(skin.accent).foregroundStyle(skin.onFill)
        #endif
    }
}

extension View {
    public func cloudPrimary() -> some View { modifier(CloudPrimary()) }
    public func cloudSurface() -> some View {
        self.frame(maxWidth: .infinity, alignment: .leading).padding(18).konturTile(radius: 20)
    }
    func cloudInput() -> some View {
        self.textFieldStyle(.plain).padding(.vertical, 12).padding(.horizontal, 14)
            .background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 13))
            .overlay { RoundedRectangle(cornerRadius: 13).stroke(.secondary.opacity(0.25), lineWidth: 0.8) }
            .autocorrectionDisabled()
            #if os(iOS)
                .textInputAutocapitalization(.never)
            #endif
    }
}

/// The database bootstrap is a separate operator action. No app code accepts
/// database passwords, service-role credentials or a personal management token.
public struct CumulusConnection: View {
    @ObservedObject var model: CumulusController
    @Environment(\.konturPalette) private var skin
    @State private var host: CumulusHost = .selfHosted
    @State private var url = ""
    @State private var publicKey = ""
    @State private var address = ""
    @State private var code = ""
    @State private var key = ""
    @State private var confirmKey = ""
    @State private var check: SyncEndpoint?
    @State private var pending: SyncEndpoint?
    @State private var busy = false
    @State private var relogin = false
    @State private var viewKey = false
    @State private var copyDone = false
    @State private var warning: String?
    @State private var confirm: Decision?
    private enum Decision: String, Identifiable {
        case remote, local, disconnect, localSignOut, erase, close, replace, forget
        var id: String { rawValue }
        var prompt: String {
            switch self {
            case .remote, .replace:
                cm(
                    "Replace this device’s copy with the encrypted cloud copy?",
                    "Lokale Daten durch die verschlüsselte Cloud-Kopie ersetzen?")
            case .local:
                cm(
                    "Replace the cloud copy with this device’s copy?",
                    "Die Cloud-Kopie durch diesen lokalen Stand ersetzen?")
            case .disconnect:
                cm("Sign out and keep this device’s data?", "Abmelden und die Daten auf diesem Gerät behalten?")
            case .localSignOut:
                cm(
                    "Clear this local sign-in without revoking the server session?",
                    "Lokale Anmeldung ohne Widerruf der Serversitzung entfernen?")
            case .erase:
                cm("Remove the encrypted copy from this server?", "Verschlüsselte Kopie auf diesem Server löschen?")
            case .close:
                cm(
                    "Permanently delete your Cumulus account and this device’s workspace?",
                    "Cumulus-Konto und diesen lokalen Bereich endgültig löschen?")
            case .forget: cm("Erase Cumulus data from this device?", "Cumulus-Daten von diesem Gerät löschen?")
            }
        }
        var detail: String {
            switch self {
            case .close:
                cm(
                    "Export a backup first. Other devices can retain offline copies. Deleting this account does not cancel Apple billing.",
                    "Sichere vorher einen Export. Offline-Kopien auf anderen Geräten bleiben möglich. Eine Kontolöschung beendet das Apple-Abo nicht."
                )
            case .disconnect, .localSignOut:
                cm(
                    "You’ll need your recovery key to reopen the server copy.",
                    "Du brauchst deinen Wiederherstellungsschlüssel zum erneuten Öffnen der Serverkopie.")
            case .erase:
                cm(
                    "Your device keeps its local copy. Sync will stop.",
                    "Die lokale Kopie bleibt erhalten. Der Abgleich wird beendet.")
            case .forget:
                cm(
                    "Your server account will stay intact. Unsynced changes will be lost.",
                    "Dein Serverkonto bleibt erhalten. Nicht synchronisierte Änderungen gehen verloren.")
            default:
                cm(
                    "Export a backup of any changes you want to keep first.",
                    "Sichere die Änderungen, die du behalten möchtest, vorher als Export.")
            }
        }
    }
    public init(model: CumulusController) { self.model = model }
    private var managed: SyncEndpoint? { SyncEndpoint.managed() }
    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.locked {
                Button(cm("Unlock", "Entsperren")) { Task { await model.unlock() } }.cloudPrimary()
            } else if model.connected && !relogin {
                linked
            } else {
                if model.endpoint == nil {
                    chooseHost
                } else {
                    Label(model.endpoint?.host ?? "", systemImage: "person.crop.circle").font(.headline)
                    Button(cm("Back", "Zurück")) {
                        reset()
                        relogin = false
                    }
                }
                if let e = check ?? model.endpoint { auth(e) }
            }
            if busy || model.working { ProgressView().frame(maxWidth: .infinity) }
            if let detail = warning ?? model.issue?.text {
                Label(detail, systemImage: "exclamationmark.circle").foregroundStyle(skin.signal).font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("sync-warning")
            }
            if !model.locked {
                privacy
                if model.version != nil {
                    Button(role: .destructive) {
                        confirm = .forget
                    } label: {
                        Text(cm("Erase data on this device", "Daten auf diesem Gerät löschen"))
                    }
                }
            }
        }.foregroundStyle(skin.text).tint(skin.accent)
            .disabled(busy || model.working)
            .alert(item: $confirm) { choice in
                Alert(
                    title: Text(choice.prompt), message: Text(choice.detail),
                    primaryButton: .destructive(Text(cm("Confirm", "Bestätigen"))) { execute(choice) },
                    secondaryButton: .cancel(Text(cm("Cancel", "Abbrechen"))))
            }
            .onChange(of: model.locked) { _, locked in
                if locked {
                    reset()
                    confirm = nil
                    viewKey = false
                }
            }
            .onDisappear { reset() }
    }
    private var chooseHost: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(cm("Keep your devices in sync", "Geräte synchronisieren")).font(.title2.bold()).tracking(-0.5)
            Text(
                cm(
                    "Choose where to keep your encrypted workspace. You can move it later.",
                    "Wähle den Speicherort für deinen verschlüsselten Bereich. Du kannst ihn später wechseln.")
            )
            .font(.subheadline).foregroundStyle(skin.quiet)
            Picker(cm("Hosting", "Betrieb"), selection: $host) {
                Text(cm("My server", "Eigener Server")).tag(CumulusHost.selfHosted)
                Text("Cumulus Cloud").tag(CumulusHost.managed)
            }.pickerStyle(.segmented).onChange(of: host) { _, _ in reset() }
            if host == .selfHosted {
                VStack(alignment: .leading, spacing: 12) {
                    Label(cm("Your own Supabase", "Dein eigenes Supabase"), systemImage: "server.rack").font(
                        .headline)
                    Text(
                        cm(
                            "Free from Cumulus. Your host may charge for usage.",
                            "Für Cumulus zahlst du nichts. Dein Anbieter kann Nutzungskosten berechnen.")
                    ).font(.footnote)
                    DisclosureGroup(cm("Set up a new project", "Neues Projekt einrichten")) {
                        VStack(alignment: .leading, spacing: 11) {
                            Link(
                                cm("1. Create a dedicated project", "1. Eigenes Projekt erstellen"),
                                destination: URL(string: "https://supabase.com/dashboard/new")!)
                            Text(
                                cm(
                                    "2. Run the guided installer on your computer. It checks the project and installs the schema.",
                                    "2. Starte den Einrichtungsassistenten am Computer. Er prüft das Projekt und installiert das Schema."
                                ))
                            Link(
                                cm("Open the installation guide", "Installationsanleitung öffnen"),
                                destination: URL(
                                    string: "https://github.com/bennetkoch/cumulus/blob/main/docs/self-hosting.md")!
                            )
                            Text(
                                cm(
                                    "3. Use {{ .Token }} in both confirmation and magic-link emails. Use your own SMTP for external users.",
                                    "3. Nutze {{ .Token }} in Bestätigung und Magic Link. Für externe Nutzer brauchst du einen eigenen Mailversand."
                                ))
                            Text(
                                cm(
                                    "4. Copy the URL and publishable key. Keep administrator credentials out of the app.",
                                    "4. Kopiere URL und öffentlichen Schlüssel. Admin-Zugangsdaten gehören nicht in die App."
                                ))
                        }.font(.subheadline).padding(.vertical, 8)
                    }
                    TextField(cm("Project URL or ID", "Projekt-URL oder ID"), text: $url)
                        .cloudInput().accessibilityLabel(cm("Project URL or ID", "Projekt-URL oder ID"))
                        .accessibilityIdentifier("self-url")
                    SecureField("sb_publishable_…", text: $publicKey).cloudInput().accessibilityLabel(
                        cm("Publishable key", "Öffentlicher Schlüssel")
                    ).accessibilityIdentifier("self-key")
                }.cloudSurface().onChange(of: url) { _, _ in
                    check = nil
                    pending = nil
                }.onChange(of: publicKey) { _, _ in
                    check = nil
                    pending = nil
                }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Label(cm("Hosting by Cumulus", "Betrieb durch Cumulus"), systemImage: "icloud").font(.headline)
                    Text(
                        cm(
                            "Your subscription pays for hosting and sync. Offline tools stay free.",
                            "Dein Abo finanziert Hosting und Sync. Offline-Werkzeuge bleiben kostenlos."))
                    if managed == nil { Text(CumulusIssue.noCloud.text).foregroundStyle(skin.quiet) }
                }.cloudSurface()
            }
            if let check {
                Label(cm("Ready · ", "Bereit · ") + check.host, systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(skin.accent)
            } else if host == .selfHosted || managed != nil {
                Button(cm("Test connection", "Verbindung prüfen")) {
                    run {
                        let endpoint: SyncEndpoint
                        if host == .selfHosted {
                            endpoint = try SyncEndpoint(url: url, publishable: publicKey)
                        } else if let managed {
                            endpoint = managed
                        } else {
                            throw CumulusIssue.noCloud
                        }
                        _ = try await CumulusAPI(endpoint).status()
                        check = endpoint
                    }
                }.cloudPrimary().controlSize(.large).accessibilityIdentifier("test-connection")
            }
        }
    }
    private func auth(_ e: SyncEndpoint) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(cm("Verify your email", "E-Mail bestätigen")).font(.headline)
            Text(
                cm(
                    "A code goes to your email. Continuing creates an account on this server if needed.",
                    "Du erhältst einen Code per E-Mail. Beim Fortfahren wird bei Bedarf ein Konto auf diesem Server erstellt."
                )
            ).font(.footnote)
            TextField(cm("Email address", "E-Mail-Adresse"), text: $address).cloudInput()
                #if os(iOS)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                #endif
                .accessibilityIdentifier("sync-email").disabled(pending != nil)
            if let pending {
                SecureField(cm("Email code", "E-Mail-Code"), text: $code)
                    .cloudInput()
                    #if os(iOS)
                        .keyboardType(.numberPad).textContentType(.oneTimeCode)
                    #endif
                    .accessibilityIdentifier("sync-code")
                Button(cm("Verify and connect", "Bestätigen und verbinden")) {
                    run {
                        if await model.connect(to: pending, address: address, code: code) {
                            reset()
                            relogin = false
                        }
                    }
                }.cloudPrimary().controlSize(.large)
                Button(cm("Use another email or resend", "Andere E-Mail oder erneut senden")) {
                    self.pending = nil
                    code = ""
                }
            } else {
                Button(cm("Send code", "Code senden")) {
                    run {
                        try await CumulusAPI(e).requestCode(address)
                        pending = e
                    }
                }.cloudPrimary().controlSize(.large)
            }
        }.cloudSurface()
    }
    @ViewBuilder private var linked: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(
                model.endpoint?.mode == .managed ? "Cumulus Cloud" : cm("Your own server", "Eigener Server"),
                systemImage: "lock.icloud"
            )
            .font(.headline)
            Text(model.endpoint?.host ?? "").font(.subheadline).foregroundStyle(skin.quiet).textSelection(.enabled)
            if let rev = model.revision {
                Text(
                    cm("Revision \(rev)", "Version \(rev)")
                        + (model.dirty ? cm(" · Local changes", " · Lokale Änderungen") : "")
                ).font(.subheadline)
                if let date = model.syncedAt {
                    HStack {
                        Text(cm("Last sync", "Letzter Abgleich"))
                        Text(date, style: .relative)
                    }
                    .font(.footnote).foregroundStyle(skin.quiet)
                }
                Toggle(
                    cm("Sync automatically", "Automatischer Abgleich"),
                    isOn: Binding(
                        get: { model.automatic }, set: { flag in Task { await model.setAutomatic(flag) } }
                    ))
            }
            Button(cm("Sync now", "Jetzt abgleichen")) { run { await model.sync() } }
                .buttonStyle(.bordered).controlSize(.large).accessibilityIdentifier("sync-now")
        }.cloudSurface()
        switch model.step {
        case .connected:
            if model.document != nil {
                VStack(alignment: .leading, spacing: 10) {
                    Text(cm("Start encrypted sync", "Verschlüsselten Abgleich starten")).font(.headline)
                    Text(
                        cm(
                            "A separate recovery key opens your data on another device.",
                            "Ein eigener Wiederherstellungsschlüssel öffnet deine Daten auf weiteren Geräten."))
                    Button(cm("Create recovery key", "Schlüssel erzeugen")) { run { await model.beginUpload() } }
                        .cloudPrimary()
                }.cloudSurface()
            } else {
                Text(
                    cm(
                        "Your server is empty. Create a local workspace or import a file, then return here.",
                        "Dein Server ist leer. Lege einen lokalen Bereich an oder importiere eine Datei und kehre dann hierher zurück."
                    )
                ).cloudSurface()
            }
        case .saveKey:
            if let secret = model.keyToSave {
                VStack(alignment: .leading, spacing: 12) {
                    Text(cm("Save your recovery key", "Sichere deinen Schlüssel")).font(.headline)
                    Text(
                        cm(
                            "Keep it in a password manager, separate from backups. We cannot recover it for you.",
                            "Speichere ihn im Passwortmanager, getrennt von Backups. Wir können ihn nicht wiederherstellen."
                        ))
                    display(secret)
                    SecureField(cm("Last six characters", "Letzte sechs Zeichen"), text: $confirmKey).cloudInput()
                    Button(cm("I saved it · Start sync", "Gesichert · Sync starten")) {
                        run {
                            await model.keyConfirmed(confirmKey)
                            confirmKey = ""
                        }
                    }
                    .disabled(confirmKey.count != 6).cloudPrimary()
                }.cloudSurface()
            }
        case .unlockCopy:
            VStack(alignment: .leading, spacing: 10) {
                Text(cm("Open your workspace", "Deinen Bereich öffnen")).font(.headline)
                Text(
                    cm(
                        "Enter the recovery key from your other device. This key stays on this device.",
                        "Gib den Schlüssel vom anderen Gerät ein. Der Schlüssel bleibt auf diesem Gerät."))
                SecureField("CMK1-…", text: $key).cloudInput()
                Button(cm("Open encrypted copy", "Verschlüsselte Kopie öffnen")) {
                    if model.document != nil { confirm = .replace } else { execute(.replace) }
                }.cloudPrimary()
            }.cloudSurface()
        case .active:
            if let rev = model.remoteVersion, rev != model.revision {
                Text(
                    cm(
                        "A newer version is available. Choose Sync now to load it.",
                        "Eine neue Version ist verfügbar. Lade sie über „Jetzt abgleichen“.")
                ).font(.subheadline)
            }
        case .conflict:
            VStack(alignment: .leading, spacing: 10) {
                Text(cm("Two versions to review", "Zwei unterschiedliche Stände")).font(.headline)
                Text(
                    cm(
                        "On this device · \(model.document?.notebook.portfolio.count ?? 0) entries",
                        "Auf diesem Gerät · \(model.document?.notebook.portfolio.count ?? 0) Buchungen"))
                Text(
                    cm(
                        "On the server · \(model.remoteCount ?? 0) entries",
                        "Auf dem Server · \(model.remoteCount ?? 0) Buchungen"))
                Button(cm("Use the server version", "Serverstand verwenden")) { confirm = .remote }
                Button(cm("Keep my edits", "Meine Änderungen behalten")) { confirm = .local }
            }.cloudSurface()
        case .removed:
            Text(
                cm(
                    "This workspace was removed on another device. Export your local copy or disconnect.",
                    "Dieser Bereich wurde auf einem anderen Gerät gelöscht. Exportiere die lokale Kopie oder trenne die Verbindung."
                )
            ).cloudSurface()
        case .offline, .purchase: EmptyView()
        }
        if model.endpoint?.mode == .managed {
            #if os(iOS)
                CumulusPaywall(model: model).cloudSurface()
            #else
                if model.access?.write != true {
                    Text(
                        cm(
                            "Cloud writes require an active subscription. You can always download and export your data.",
                            "Für das Hochladen ist ein aktives Abo nötig. Deine Daten kannst du jederzeit herunterladen und exportieren."
                        )
                    ).cloudSurface()
                }
            #endif
        }
        VStack(alignment: .leading, spacing: 14) {
            if model.revision != nil {
                if viewKey {
                    display(key)
                    Button(cm("Hide key", "Schlüssel verbergen")) {
                        key = ""
                        viewKey = false
                    }
                } else {
                    Button(cm("Show recovery key", "Schlüssel anzeigen")) {
                        run {
                            key = try await model.revealKey()
                            viewKey = true
                        }
                    }
                }
            }
            Button(cm("Sign in again", "Erneut anmelden")) {
                reset()
                relogin = true
            }
            Button(cm("Disconnect and keep local data", "Trennen und lokal weiterarbeiten")) {
                confirm = .disconnect
            }
            if model.issue == .expired || model.issue == .offline {
                Button(cm("Clear this device’s sign-in", "Lokale Anmeldung entfernen")) { confirm = .localSignOut }
            }
            if model.revision != nil {
                Button(role: .destructive) {
                    confirm = .erase
                } label: {
                    Text(cm("Delete server copy", "Serverkopie löschen"))
                }
            }
            if model.access?.account_deletion == true {
                Text(
                    cm(
                        "To close your account, sign in again within five minutes of confirming.",
                        "Melde dich zum Löschen des Kontos höchstens fünf Minuten vor der Bestätigung erneut an.")
                ).font(.footnote).foregroundStyle(skin.quiet)
                Button(role: .destructive) {
                    confirm = .close
                } label: {
                    Text(cm("Delete account and data", "Konto und Daten löschen"))
                }
            }
        }.cloudSurface()
    }
    private func display(_ value: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(value).font(.system(.footnote, design: .monospaced)).textSelection(.enabled).privacySensitive()
            Button(copyDone ? cm("Copied", "Kopiert") : cm("Copy for 60 seconds", "Für 60 Sekunden kopieren")) {
                LocalPasteboard.copy(value)
                copyDone = true
            }
        }
    }
    private var privacy: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(cm("What the server sees", "Was der Server sieht"), systemImage: "lock.shield").font(
                .subheadline.bold())
            Text(
                cm(
                    "Entries and plans are encrypted here. The host can see your login, encrypted size, sync times and subscription status. Your bank connector and any report you choose to share have separate privacy terms.",
                    "Buchungen und Pläne werden hier verschlüsselt. Der Betreiber sieht Anmeldung, Datenmenge, Sync-Zeiten und Abo-Status. Für Bankabrufe und bewusst geteilte Berichte gelten eigene Regeln."
                )
            )
            .font(.footnote).foregroundStyle(skin.quiet)
        }.fixedSize(horizontal: false, vertical: true)
    }
    private func reset() {
        address = ""
        code = ""
        key = ""
        confirmKey = ""
        check = nil
        pending = nil
        warning = nil
        copyDone = false
        viewKey = false
    }
    private func run(_ f: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        warning = nil
        model.dismissIssue()
        Task { @MainActor in
            defer { busy = false }
            do { try await f() } catch { warning = (error as? CumulusIssue)?.text ?? CumulusIssue.unavailable.text }
        }
    }
    private func execute(_ choice: Decision) {
        run {
            switch choice {
            case .remote: await model.resolve(useServer: true)
            case .local: await model.resolve(useServer: false)
            case .replace:
                await model.openRemote(code: key)
                key = ""
            case .disconnect: await model.disconnect()
            case .localSignOut: await model.disconnect(localOnly: true)
            case .erase: await model.removeServerCopy()
            case .close: await model.closeAccount()
            case .forget: await model.forgetDevice()
            }
            if !model.connected { reset() }
        }
    }
}
