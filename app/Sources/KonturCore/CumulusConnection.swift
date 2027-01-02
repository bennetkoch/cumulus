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
            .overlay { RoundedRectangle(cornerRadius: 13).stroke(.secondary.opacity(0.25), lineWidth: 0.8).allowsHitTesting(false) }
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
    @Environment(\.dynamicTypeSize) private var type
    @State private var host: CumulusHost = .selfHosted
    @State private var url = ""
    @State private var publicKey = ""
    @State private var address = ""
    @State private var code = ""
    @State private var key = ""
    @State private var confirmKey = ""
    private enum Input: Hashable { case url, publicKey, address, code, confirmKey, key }
    @FocusState private var activeField: Input?
    @State private var fileStage = ServerSettingsStage.idle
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
    private let suggestedServer: SyncEndpoint?
    @State private var useSuggestion = true
    public init(model: CumulusController, suggestedServer: SyncEndpoint? = nil) {
        self.model = model
        self.suggestedServer = suggestedServer?.mode == .selfHosted ? suggestedServer : nil
    }
    private var managed: SyncEndpoint? { SyncEndpoint.managed() }
    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if model.locked {
                Button(cm("Unlock", "Entsperren")) { Task { await model.unlock() } }.cloudPrimary()
            } else if model.connected && !relogin {
                linked
            } else {
                if model.endpoint == nil, let server = suggestedServer, useSuggestion, check == nil {
                    VStack(alignment: .leading, spacing: 12) {
                        Label(cm("From your paired Mac", "Von deinem gekoppelten Mac"), systemImage: "lock.icloud")
                            .font(.headline)
                        Text(verbatim: server.origin).font(.body.monospaced()).textSelection(.enabled)
                        Text(cm("Check the address. This tests the server without uploading your data.",
                                "Prüfe die Adresse. Der Verbindungstest lädt keine Daten hoch."))
                        Button(cm("Test my server", "Meinen Server prüfen")) {
                            run {
                                let status = try await CumulusAPI(server).status()
                                guard !status.write, !status.registered, status.new_accounts == false else {
                                    throw CumulusIssue.incompatible
                                }
                                check = server
                            }
                        }.cloudPrimary().accessibilityIdentifier("sync-check-paired")
                        Button(cm("Choose another server", "Anderen Server wählen")) { useSuggestion = false }
                    }.cloudSurface()
                } else if model.endpoint == nil {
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
            #if os(iOS)
            // The server form is taller than the verified view. Move focus
            // with the active step, so the scroll view reveals its input
            // even if the previous form was near the bottom of the sheet.
            .onChange(of: check?.origin) { _, server in
                if server != nil && pending == nil { activeField = .address }
            }
            .onChange(of: pending?.origin) { _, challenge in
                if challenge != nil { activeField = .code }
            }
            #endif
            .onChange(of: model.locked) { _, locked in
                if locked {
                    url = ""
                    publicKey = ""
                    reset()
                    confirm = nil
                    viewKey = false
                }
            }
            .onDisappear {
                reset()
                publicKey = ""
                url = ""
            }
    }
    private var chooseHost: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(cm("Keep your devices in sync", "Geräte synchronisieren")).font(.title2.bold()).tracking(-0.5)
            if let check {
                Label(cm("Server reachable", "Server erreichbar"), systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(skin.accent)
                Text(verbatim: check.origin).font(.system(.callout, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    .accessibilityIdentifier("checked-server")
                Button(cm("Change server", "Server wechseln")) { reset() }
                    .frame(minHeight: 44).accessibilityIdentifier("change-server")
            } else {
                if managed != nil && !fileStage.active {
                    Picker(cm("Hosting", "Betrieb"), selection: $host) {
                        Text(cm("My server", "Eigener Server")).tag(CumulusHost.selfHosted)
                        Text("Cumulus Cloud").tag(CumulusHost.managed)
                    }.pickerStyle(.segmented).onChange(of: host) { _, _ in reset() }
                }
                if host == .selfHosted {
                    ownServer
                } else if managed != nil {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(cm("Hosting by Cumulus", "Betrieb durch Cumulus"), systemImage: "icloud").font(.headline)
                        Text(cm(
                            "Your subscription pays for hosting and sync. Offline tools stay free.",
                            "Dein Abo finanziert Hosting und Sync. Offline-Werkzeuge bleiben kostenlos."))
                    }.cloudSurface()
                }
                if !fileStage.active {
                    Button(cm("Test connection", "Verbindung prüfen")) {
                        run {
                            let endpoint: SyncEndpoint
                            if host == .selfHosted {
                                endpoint = try SyncEndpoint(url: ProjectShortcut.reference(url) ?? url, publishable: publicKey)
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
    }

    // The default empty-field tint disappears on a bright sky. Keep the
    // localized label available to VoiceOver after a value has been entered.
    private func hint(_ text: String) -> Text {
        Text(verbatim: text).foregroundColor(skin.quiet)
    }

    // A secure single-line field cannot wrap at large text sizes. Keep
    // its purpose visible even after an import or a paste.
    private func credentialRow<Field: View>(_ title: String, @ViewBuilder field: () -> Field) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title).font(.footnote.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true).accessibilityHidden(true)
            field().accessibilityLabel(Text(verbatim: title))
        }
    }

    private var ownServer: some View {
        VStack(alignment: .leading, spacing: 12) {
            let provider = cm("Your own Supabase", "Dein eigenes Supabase")
            HStack(spacing: 8) {
                Group {
                    if type >= .accessibility3 {
                        Text(provider)
                    } else {
                        Label(provider, systemImage: "server.rack")
                    }
                }.font(.headline).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                CumulusGuideButton(.server)
            }
            Text(cm(
                "Cumulus encrypts your data on this device. Your host may charge for storage.",
                "Cumulus verschlüsselt deine Daten auf diesem Gerät. Dein Anbieter kann Speicherkosten berechnen."
            )).font(.footnote).fixedSize(horizontal: false, vertical: true)
            Link(destination: CumulusPage.setup.url) {
                Label(cm("Set up a new project", "Neues Projekt einrichten"), systemImage: "arrow.up.right.square")
                    .fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
            }.accessibilityIdentifier("server-guide")
            ServerSettingsImport(stage: $fileStage) { endpoint in
                reset()
                url = endpoint.origin
                publicKey = endpoint.publishable
            }
            if !fileStage.active {
                Divider()
                credentialRow(cm("Project URL or ID", "Projekt-URL oder ID")) {
                    TextField("", text: $url, prompt: hint("https://"))
                        .focused($activeField, equals: .url)
                        .cloudInput().accessibilityIdentifier("self-url")
                    #if os(iOS)
                        .keyboardType(.URL).submitLabel(.next)
                        .onSubmit { activeField = .publicKey }
                    #endif
                }
                if let ref = ProjectShortcut.reference(url), let keys = ProjectShortcut.keys(url) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: ref + ".supabase.co").font(.footnote.monospaced())
                            .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("project-preview")
                        Link(destination: keys) {
                            Label(cm("API keys for this project", "API-Schlüssel für dieses Projekt"),
                                  systemImage: "arrow.up.right.square").frame(minHeight: 44)
                        }.accessibilityIdentifier("project-keys")
                        ProjectSetupLinks(reference: ref) { activeField = nil }
                    }
                } else if url.isEmpty {
                    Text(cm("You can also paste your Supabase project dashboard URL.",
                            "Du kannst auch den Dashboard-Link deines Supabase-Projekts einfügen."))
                        .font(.footnote).foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
                }
                credentialRow(cm("Publishable key", "Öffentlicher Schlüssel")) {
                    SecureField("", text: $publicKey)
                        .focused($activeField, equals: .publicKey)
                        .cloudInput().accessibilityIdentifier("self-key")
                    #if os(iOS)
                        .submitLabel(.done).onSubmit { activeField = nil }
                    #endif
                }
                Text(cm(
                    "Find it under API Keys in your project. Never paste an admin or secret key.",
                    "Du findest ihn im Projekt unter „API Keys“. Füge hier niemals einen geheimen Schlüssel oder Admin-Zugang ein."
                )).font(.footnote).foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
            }
        }.cloudSurface()
    }

    private func auth(_ e: SyncEndpoint) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(cm("Verify your email", "E-Mail bestätigen")).font(.headline)
                CumulusGuideButton(.server)
            }
            Text(e.mode == .selfHosted
                ? cm("Your server will email a code or sign-in link. It may create an account if needed.",
                     "Dein Server sendet dir einen Code oder Anmeldelink. Bei Bedarf legt er ein Konto an.")
                : cm("A code goes to your email. Continuing creates an account on this server if needed.",
                     "Du erhältst einen Code per E-Mail. Beim Fortfahren wird bei Bedarf ein Konto auf diesem Server erstellt.")
            ).font(.footnote)
            TextField(cm("Email address", "E-Mail-Adresse"), text: $address,
                prompt: hint(cm("Email address", "E-Mail-Adresse")))
                .focused($activeField, equals: .address).cloudInput()
                #if os(iOS)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .submitLabel(.done).onSubmit { activeField = nil }
                #endif
                .accessibilityIdentifier("sync-email").disabled(pending != nil)
            if let pending {
                let label = pending.mode == .selfHosted
                    ? cm("Code or sign-in link", "Code oder Anmeldelink") : cm("Email code", "E-Mail-Code")
                if pending.mode == .selfHosted {
                    Text(cm("Enter the code or copy the link from your own email without opening it and paste it here. Never share it.",
                            "Gib den Code ein oder kopiere den Link aus deiner eigenen E-Mail, ohne ihn zu öffnen, und füge ihn hier ein. Teile ihn mit niemandem."))
                        .font(.footnote)
                }
                SecureField(label, text: $code, prompt: hint(label))
                    .focused($activeField, equals: .code)
                    .cloudInput()
                    #if os(iOS)
                        .keyboardType(pending.mode == .selfHosted ? .asciiCapable : .numberPad)
                        .textContentType(.oneTimeCode)
                        .toolbar {
                            ToolbarItemGroup(placement: .keyboard) {
                                if activeField == .code {
                                    Spacer()
                                    Button(cm("Done", "Fertig")) { activeField = nil }
                                        .accessibilityIdentifier("dismiss-code-keyboard")
                                }
                            }
                        }
                    #endif
                    .accessibilityIdentifier("sync-code")
                Button(cm("Verify and connect", "Bestätigen und verbinden")) {
                    let credential = code
                    code = ""
                    run {
                        if await model.connect(to: pending, address: address, code: credential) {
                            reset()
                            url = ""
                            publicKey = ""
                            relogin = false
                        }
                    }
                }.cloudPrimary().controlSize(.large)
                Button(cm("Use another email or resend", "Andere E-Mail oder erneut senden")) {
                    self.pending = nil
                    code = ""
                }
            } else {
                Button(e.mode == .selfHosted ? cm("Send email", "E-Mail senden") : cm("Send code", "Code senden")) {
                    run {
                        try await CumulusAPI(e).requestCode(address)
                        pending = e
                    }
                }.cloudPrimary().controlSize(.large).accessibilityIdentifier("sync-send-email")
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
            if let endpoint = model.endpoint, let file = try? ServerSettingsFile(sharing: endpoint) {
                ServerSettingsExport(settings: file)
            }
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
                    SecureField(cm("Last six characters", "Letzte sechs Zeichen"), text: $confirmKey,
                        prompt: hint(cm("Last six characters", "Letzte sechs Zeichen")))
                        .focused($activeField, equals: .confirmKey).cloudInput()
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
                SecureField(cm("Recovery key", "Wiederherstellungsschlüssel"), text: $key,
                    prompt: hint("CMK1-"))
                    .focused($activeField, equals: .key).cloudInput()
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
        activeField = nil
        fileStage = .idle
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
        // Release the outgoing field before the scroll view shrinks to the
        // next step, including with the on-screen keyboard open.
        activeField = nil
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

/// A project switcher URL can be pasted in the server field. Obtain only
/// the public project reference. Never transfer query parameters or keys.
enum ProjectShortcut {
    static func reference(_ text: String) -> String? {
        let v = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard v.utf8.count < 320, !v.contains("%"), !v.contains("\\"),
              !v.contains("?"), !v.contains("#") else { return nil }
        let root = "https://supabase.com/dashboard/project/"
        let id: String
        if v.hasPrefix(root) {
            let path = v.dropFirst(root.count).split(separator: "/", omittingEmptySubsequences: false)
            guard let first = path.first, path.dropFirst().allSatisfy({
                $0.isEmpty || $0.range(of: #"^[a-zA-Z0-9_-]+\z"#, options: .regularExpression) != nil
            }) else { return nil }
            id = String(first)
        } else if v.hasPrefix("https://") {
            let u = v.hasSuffix("/") ? String(v.dropLast()) : v
            guard u.hasSuffix(".supabase.co") else { return nil }
            id = String(u.dropFirst(8).dropLast(".supabase.co".count))
        } else { id = v }
        return id.range(of: #"^[a-z0-9]{20}\z"#, options: .regularExpression) != nil ? id : nil
    }
    enum Destination: String, CaseIterable {
        case keys = "settings/api-keys"
        case query = "sql/new"
        case templates = "auth/templates"
        case smtp = "auth/smtp"
    }
    static func link(_ text: String, _ destination: Destination) -> URL? {
        guard let id = reference(text) else { return nil }
        return URL(string: "https://supabase.com/dashboard/project/\(id)/\(destination.rawValue)")
    }
    static func keys(_ text: String) -> URL? { link(text, .keys) }
}

private struct ProjectSetupLinks: View {
    let reference: String
    let finishEditing: () -> Void
    @State private var expanded = false
    var body: some View {
        // Keep the header and links as independent accessibility elements.
        Button {
            finishEditing()
            expanded.toggle()
        } label: {
            HStack(spacing: 8) {
                Text(cm("Setting up for the first time?", "Erste Einrichtung?"))
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Image(systemName: expanded ? "chevron.up" : "chevron.down")
                    .font(.caption).accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium)).frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityValue(expanded ? cm("Expanded", "Ausgeklappt") : cm("Collapsed", "Eingeklappt"))
        .accessibilityIdentifier("project-shortcuts")
        .onChange(of: reference) { _, _ in expanded = false }
        if expanded {
            VStack(alignment: .leading, spacing: 10) {
                Text(cm("Only for an empty project. Use the setup assistant to check it first. If you already have a workspace, skip installation.",
                        "Nur für ein leeres Projekt. Prüfe es zuerst im Einrichtungsassistenten. Überspringe die Installation bei einem bestehenden Bereich."))
                    .font(.footnote).fixedSize(horizontal: false, vertical: true)
                shortcut(.query, cm("Open SQL editor", "SQL-Editor öffnen"), "chevron.left.forwardslash.chevron.right")
                Text(cm("For email codes, set both Confirm signup and Magic link to the template from the assistant.",
                        "Hinterlege die Code-Vorlage aus dem Assistenten bei Confirm signup und Magic link."))
                    .font(.footnote).fixedSize(horizontal: false, vertical: true)
                shortcut(.templates, cm("Email templates", "E-Mail-Vorlagen"), "envelope")
                shortcut(.smtp, cm("Email delivery settings", "Mailversand einrichten"), "paperplane")
            }.padding(.top, 6)
        }
    }
    @ViewBuilder private func shortcut(_ route: ProjectShortcut.Destination, _ title: String, _ icon: String) -> some View {
        if let url = ProjectShortcut.link(reference, route) {
            Link(destination: url) {
                Label(title, systemImage: icon).frame(minHeight: 44)
            }.accessibilityIdentifier("project-" + route.rawValue)
        }
    }
}
