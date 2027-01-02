import AppKit
import KonturCore
import Security
import SwiftUI
import UniformTypeIdentifiers

/// Only an explicit local action can keep an API session identifier. The private
/// signing key is deliberately never saved or exported by this integration.
private struct RememberedBank: Identifiable, Codable {
    let id: UUID
    let application: UUID
    let session: UUID
    let bank: String
    let until: Date
    static var credentials: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "app.kontur.bank.v1",
            kSecAttrSynchronizable as String: false,
        ]
    }
    static func list(_ application: UUID) throws -> [Self] {
        var query = credentials
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        let code = SecItemCopyMatching(query as CFDictionary, &out)
        if code == errSecItemNotFound { return [] }
        guard code == errSecSuccess, let values = out as? [Data] else { throw VaultIssue.key }
        return values.compactMap { try? JSONDecoder().decode(Self.self, from: $0) }
            .filter { $0.application == application }.sorted { $0.until > $1.until }
    }
    func save() throws {
        var query = Self.credentials
        query[kSecAttrAccount as String] = id.uuidString
        query[kSecAttrLabel as String] = konturText("Kontur · Banksitzung")
        query[kSecValueData as String] = try JSONEncoder().encode(self)
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw VaultIssue.key }
    }
    func forget() throws {
        var query = Self.credentials
        query[kSecAttrAccount as String] = id.uuidString
        guard SecItemDelete(query as CFDictionary) == errSecSuccess else { throw VaultIssue.key }
    }
}

@MainActor private final class BankRoom: ObservableObject {
    enum Page { case key, session, directory, approval, accounts, statement }
    @Published var page = Page.key
    @Published var application = ""
    @Published var session = ""
    @Published var file: URL?
    @Published var error: String?
    @Published var busy = false
    @Published var country = ""
    @Published var callback = ""
    @Published var confirmed = false
    @Published var directory: EnableClient.Directory?
    @Published var search = ""
    @Published var selected: EnableClient.Bank?
    @Published var reply = ""
    @Published var clearWhenMatching = false
    @Published var link: EnableClient.Link?
    @Published var account: EnableClient.Selected?
    @Published var request: EnableClient.Approval?
    @Published var saved: [RememberedBank]?
    @Published var selectedSession: UUID?
    @Published var acknowledged = false
    @Published var preview: PersonalBankImport?
    @Published var automatic = false
    private var client: EnableClient?
    private var task: Task<Void, Never>?
    var appID: UUID? { UUID(uuidString: application.trimmingCharacters(in: .whitespacesAndNewlines)) }
    func choose() {
        let dialog = NSOpenPanel()
        dialog.title = konturText("Eigenen Enable-Banking-Schlüssel auswählen")
        dialog.prompt = konturText("Auswählen")
        dialog.canChooseDirectories = false
        dialog.allowsMultipleSelection = false
        guard dialog.runModal() == .OK, let url = dialog.url else { return }
        file = url
        if let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) {
            application = id.uuidString.lowercased()
        }
    }
    func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        task = Task {
            defer {
                self.busy = false
                self.task = nil
            }
            do { try await work() } catch is CancellationError {} catch let issue as BankIssue {
                self.error = konturText(issue.rawValue)
            } catch let issue as CumulusIssue { self.error = issue.text
            } catch let issue as ImportFailure { self.error = konturText(issue.rawValue) } catch let issue as VaultIssue {
                self.error = konturText(issue.rawValue)
            } catch { self.error = konturText(BankIssue.provider.rawValue) }
        }
    }
    func start() {
        guard acknowledged, let file, let appID else { return }
        run { [self] in
            let adapter = try await Task.detached { try EnableClient(application: appID, file: file) }.value
            try Task.checkCancellation()
            self.file = nil
            client = adapter
            page = .session
        }
    }
    func openSaved() {
        guard let appID else { return }
        do {
            saved = try RememberedBank.list(appID)
            error = nil
        } catch { self.error = konturText(VaultIssue.key.rawValue) }
    }
    func forget(_ item: RememberedBank) {
        do {
            try item.forget()
            openSaved()
            selectedSession = nil
        } catch { self.error = konturText(VaultIssue.key.rawValue) }
    }
    func remember() {
        guard let link, let appID else { return }
        do {
            let list = try RememberedBank.list(appID)
            if !list.contains(where: { $0.session == link.sessionID }) {
                try RememberedBank(
                    id: UUID(), application: appID, session: link.sessionID, bank: link.bank.name,
                    until: link.validUntil
                ).save()
            }
            openSaved()
        } catch { self.error = konturText(VaultIssue.key.rawValue) }
    }
    func connect() {
        let savedSession = saved?.first(where: { $0.id == selectedSession })?.session
        guard let client,
            let id = savedSession ?? UUID(uuidString: session.trimmingCharacters(in: .whitespacesAndNewlines))
        else {
            error = konturText(BankIssue.consent.rawValue)
            return
        }
        run { [self] in
            session = ""
            link = try await client.connect(id)
            try Task.checkCancellation()
            page = .accounts
        }
    }
    func loadBanks() {
        guard let client, confirmed else { return }
        run { [self] in
            directory = try await client.directory(country: country, redirectURL: callback)
            try Task.checkCancellation()
            selected = nil
        }
    }
    func approve() {
        guard let client, let directory, let selected, confirmed else { return }
        run { [self] in
            let approval = try await client.start(selected, in: directory)
            try Task.checkCancellation()
            guard let safari = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") else {
                throw BankIssue.callback
            }
            request = approval
            page = .approval
            let config = NSWorkspace.OpenConfiguration()
            _ = try await NSWorkspace.shared.open([approval.launch], withApplicationAt: safari, configuration: config)
        }
    }
    func savePage() {
        guard let url = Bundle.main.url(forResource: "callback", withExtension: "html"),
            let data = try? Data(contentsOf: url)
        else {
            error = konturText("Die Vorlage ist im App-Paket nicht verfügbar.")
            return
        }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "callback.html"
        panel.allowedContentTypes = [.html]
        panel.title = konturText("Statische Vorlage für die eigene HTTPS-Seite")
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do { try data.write(to: dest, options: .atomic) } catch {
            self.error = konturText("Die Vorlage konnte nicht gespeichert werden.")
        }
    }
    func finish() {
        guard let request else { return }
        run { [self] in
            let value = reply
            reply = ""
            if clearWhenMatching, value.hasPrefix(callback + "?"), value.contains("code="), value.contains("state=") {
                let board = NSPasteboard.general
                let previous = board.changeCount
                if board.string(forType: .string) == value && previous == board.changeCount {
                    board.clearContents()
                }
            }
            link = try await request.finish(value)
            try Task.checkCancellation()
            self.request = nil
            page = .accounts
        }
    }
    func identify(_ item: EnableClient.Resource) {
        guard let client else { return }
        run { [self] in
            account = try await client.identify(item)
            try Task.checkCancellation()
            page = .statement
        }
    }
    func prepare(_ target: BankDelivery) {
        guard let client, let account, target.available() else { return }
        let version = target.device.version
        run { [self] in
            let book = try await client.recent(account)
            try Task.checkCancellation()
            guard target.available(), version == target.device.version else { throw CumulusIssue.stale }
            preview = try PersonalBankImport(book: book, binding: account.binding,
                current: target.device.document, version: version)
        }
    }
    func save(_ target: BankDelivery) {
        guard let preview, let client, let account, let link, target.available() else { return }
        run { [self] in
            guard target.available(), link.validUntil > Date(),
                  await target.device.acceptBankImport(preview) else { throw CumulusIssue.stale }
            try Task.checkCancellation()
            if automatic, target.available() {
                target.window.begin(client, account, link, preview.accountID, target.device.bankDestination)
            }
            target.finish(preview.added)
        }
    }
    func retrieve(_ workspace: Workspace) {
        guard let client, let account, !workspace.companion else { return }
        run {
            let next = try await client.statement(account)
            try Task.checkCancellation()
            workspace.stage(next, binding: account.binding)
            workspace.panel = nil
        }
    }
    func close() {
        task?.cancel()
        preview = nil
        automatic = false
        request = nil
        file = nil
        client = nil
        link = nil
        saved = nil
        session = ""
        application = ""
        reply = ""
        account = nil
    }
}

struct BankPanel: View {
    var delivery: BankDelivery? = nil
    @Environment(\.konturPalette) private var skin
    @StateObject private var room = BankRoom()
    @EnvironmentObject var m: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                StatusPill(text: konturText("Nur Umsätze"), symbol: "lock")
                Text("Enable Banking · AIS").fontWeight(.medium)
                CumulusGuideButton(.bank, prominent: true)
                Spacer()
                if room.busy { ProgressView().controlSize(.small) }
            }
            if let message = room.error {
                Text(message).foregroundStyle(skin.signal).fixedSize(horizontal: false, vertical: true)
            }
            if m.companion {
                Text(
                    konturText("Öffne für den Bankabruf die eigenständige Mac-App. Speichere den Stand und öffne ihn danach in deiner Agentensitzung.")
                )
            } else {
                switch room.page {
                case .key: key
                case .session: session
                case .directory: directory
                case .approval: approval
                case .accounts: accounts
                case .statement: statement
                }
            }
        }.disabled(room.busy).onDisappear { room.close() }.textFieldStyle(.roundedBorder)
    }
    @ViewBuilder var key: some View {
        Text(
            konturText("Verwende ausschließlich deine eigene, aktive Produktionsanwendung für deine Privatkonten. Der Signaturschlüssel bleibt während des Abrufs im Arbeitsspeicher dieses Macs.")
        ).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 16) {
            Link(cm("My Enable apps ↗", "Meine Enable-Apps ↗"),
                 destination: URL(string: "https://enablebanking.com/cp/applications")!)
            Link(cm("Link accounts ↗", "Konten verknüpfen ↗"),
                 destination: URL(string: "https://enablebanking.com/docs/api/linked-accounts/")!)
        }
        if Bundle.main.url(forResource: "callback", withExtension: "html") != nil {
            Button { room.savePage() } label: {
                Label(cm("Save return page for my domain", "Rückkehrseite für meine Domain sichern"),
                      systemImage: "arrow.down.doc")
            }.buttonStyle(.borderless).accessibilityIdentifier("save-return-template")
        }
        SecureField("Application ID", text: $room.application).controlSize(.large)
        HStack {
            Action(room.file == nil ? konturText("PEM auswählen") : konturText("Andere Datei"), "key", .outline) { room.choose() }
            if room.file != nil { Label(konturText("Datei gewählt"), systemImage: "checkmark").foregroundStyle(skin.accent) }
        }
        Text(
            konturText("Die von Enable Banking geladene private .pem-Datei genügt. Ein öffentliches Zertifikat (.crt) enthält keinen privaten Schlüssel.")
        ).muted().fixedSize(horizontal: false, vertical: true)
        Toggle(konturText("Eigene, kostenfreie Anwendung für private Konten bestätigt"), isOn: $room.acknowledged)
        HStack {
            Spacer()
            Action(konturText("Weiter"), "arrow.right", .solid) { room.start() }.disabled(
                room.file == nil || room.appID == nil || !room.acknowledged)
        }
    }
    @ViewBuilder var session: some View {
        Text(konturText("Bestehende Freigabe verwenden")).subheading()
        Text(
            konturText("Schon eine gültige API-Sitzung? Wähle sie im Schlüsselbund aus oder gib die Session-ID ein. Der Eintrag im Control Panel allein reicht nicht.")
        ).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        HStack {
            Action(konturText("Schlüsselbund"), "key", .outline) { room.openSaved() }
            if let saved = room.saved {
                if saved.isEmpty {
                    Text(konturText("Kein Eintrag für diese Anwendung")).muted()
                } else {
                    Picker(konturText("Freigabe"), selection: $room.selectedSession) {
                        Text(konturText("Auswählen")).tag(UUID?.none)
                        ForEach(saved) { record in
                            Text(record.bank + " · " + record.until.formatted(date: .abbreviated, time: .omitted))
                                .tag(UUID?.some(record.id))
                        }
                    }.labelsHidden()
                    if let choice = saved.first(where: { $0.id == room.selectedSession }) {
                        Action("", "trash", .light) { room.forget(choice) }.help(
                            konturText("Nur den Eintrag auf diesem Mac entfernen")
                        ).accessibilityLabel(konturText("Lokale Sitzungs-ID entfernen"))
                    }
                }
            }
        }
        SecureField(konturText("Session-ID"), text: $room.session).controlSize(.large).disabled(room.selectedSession != nil)
        HStack {
            Action(konturText("Neue Freigabe"), "plus", .outline) {
                room.error = nil
                room.page = .directory
            }
            Spacer()
            Action(konturText("Konten lesen"), "arrow.right", .solid) { room.connect() }.disabled(
                room.selectedSession == nil && room.session.isEmpty)
        }
    }

    @ViewBuilder var directory: some View {
        if let directory = room.directory {
            TextField(konturText("Bank suchen"), text: $room.search).controlSize(.large)
            let filtered = directory.options.filter {
                room.search.isEmpty || $0.bank.name.localizedCaseInsensitiveContains(room.search)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(filtered) { opt in
                        Button {
                            room.selected = opt.bank
                        } label: {
                            HStack {
                                Image(systemName: room.selected == opt.bank ? "checkmark.circle.fill" : "circle")
                                Text(opt.bank.name)
                                Spacer()
                                Text(opt.bank.country).muted()
                            }.contentShape(Rectangle()).padding(9)
                        }.buttonStyle(.plain)
                    }
                }
            }.frame(height: 200)
            Text(
                konturText("Die Freigabe läuft in Safari. Cumulus fragt höchstens 90 Tage Lesezugriff an. Prüfe die angezeigte Dauer und wähle selbst die gewünschten Privatkonten aus.")
            ).muted().fixedSize(horizontal: false, vertical: true)
            HStack {
                Action(konturText("Zurück"), "chevron.left", .light) {
                    room.directory = nil
                    room.selected = nil
                }
                Spacer()
                Action(konturText("Freigabe in Safari"), "arrow.up.right", .solid) { room.approve() }.disabled(
                    room.selected == nil)
            }
        } else {
            Text(konturText("Eigene Rückkehrseite")).subheading()
            Text(
                konturText("Dieser Weg ist für Betreiber einer bereits registrierten HTTPS-Seite unter dem Pfad /kontur/callback. Sie muss die Rückgabe privat halten und darf keine URLs aufzeichnen. Keine Weiterleitung an Dritte.")
            ).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if Bundle.main.url(forResource: "callback", withExtension: "html") != nil {
                Action(konturText("Vorlage für eigene Seite speichern"), "arrow.down.doc", .outline) { room.savePage() }
            }
            TextField(konturText("Registrierte HTTPS-Rückkehradresse"), text: $room.callback).controlSize(.large)
            TextField(konturText("Ländercode der Bank"), text: $room.country).controlSize(.large)
            Toggle(konturText("Ich kontrolliere die Seite und habe die Protokollierung geprüft."), isOn: $room.confirmed)
            HStack {
                Action(konturText("Zurück"), "chevron.left", .light) {
                    room.page = .session
                    room.error = nil
                }
                Spacer()
                Action(konturText("Banken laden"), "building.columns", .solid) { room.loadBanks() }.disabled(
                    !room.confirmed || room.callback.isEmpty || room.country.count != 2)
            }
        }
    }
    @ViewBuilder var approval: some View {
        Text(konturText("Freigabe abschließen")).subheading()
        Text(
            konturText("Schließe die Freigabe in Safari ab. Füge die vollständige Rückgabe deiner eigenen Seite innerhalb von zehn Minuten einmal hier ein. Teile sie mit niemandem und lösche sie danach aus der Zwischenablage.")
        ).fixedSize(horizontal: false, vertical: true).lineSpacing(3)
        SecureField(konturText("Private Rückgabe"), text: $room.reply).controlSize(.large)
        Toggle(
            konturText("Zwischenablage beim Prüfen leeren, falls diese Rückgabe noch darin steht"), isOn: $room.clearWhenMatching)
        HStack {
            Action(konturText("Abbrechen"), nil, .light) { m.panel = nil }
            Spacer()
            Action(konturText("Sitzung prüfen"), "checkmark", .solid) { room.finish() }.disabled(room.reply.isEmpty)
        }
    }
    @ViewBuilder var accounts: some View {
        if let link = room.link {
            Text(link.bank.name).subheading()
            Text(konturText("Freigabe bis ") + link.validUntil.formatted(date: .abbreviated, time: .shortened)).muted()
            if room.saved?.contains(where: { $0.session == link.sessionID }) == true {
                Label(konturText("Sitzungs-ID auf diesem Mac gespeichert"), systemImage: "checkmark").foregroundStyle(skin.accent)
            } else {
                Action(konturText("Sitzungs-ID im Schlüsselbund merken"), "key", .outline) { room.remember() }
            }
            Text(
                konturText("Wähle eine Verbindung. Cumulus prüft Kontotyp und Währung vor dem Abruf. Die Kurzkennung gehört zur Freigabe.")
            ).muted().fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVStack(spacing: 5) {
                    ForEach(Array(link.accounts.enumerated()), id: \.element.id) { i, entry in
                        Button {
                            room.identify(entry)
                        } label: {
                            HStack {
                                Image(systemName: "building.columns")
                                Text((KonturLanguage.english ? "Connection \(i+1) · \(entry.shortID)" : "Verbindung \(i+1) · \(entry.shortID)"))
                                Spacer()
                                Text(konturText("Details prüfen")).foregroundStyle(skin.accent)
                                Image(systemName: "chevron.right")
                            }.padding(.vertical, 10).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                        Rule()
                    }
                }
            }.frame(height: min(CGFloat(link.accounts.count) * 54, 225))
        }
    }
    @ViewBuilder var statement: some View {
        if let account = room.account {
            let accounts = delivery?.device.document?.notebook.portfolio.accounts ?? m.portfolio.accounts
            let previous = accounts.first { $0.recognizes(account.binding) }
            Text(room.link?.bank.name ?? "Bank").subheading()
            Text([account.type, account.currency, account.tail].filter { !$0.isEmpty }.joined(separator: " · ")).font(
                .system(size: 19, weight: .medium))
            if let previous {
                Text(konturText("Vorhandenes Konto · ") + previous.label).foregroundStyle(skin.accent)
            } else {
                Text(konturText("Noch keine eindeutige Zuordnung vorhanden.")).muted()
            }
            if let delivery, let preview = room.preview {
                Label(cm("\(preview.added) new entries for \(preview.label)", "\(preview.added) neue Buchungen für \(preview.label)"),
                      systemImage: "checkmark.circle").font(.headline)
                if preview.newAccount {
                    Text(cm("Creates a separate account. Existing dashboards keep their selected accounts.",
                            "Legt ein separates Konto an. Bestehende Boards behalten ihre Kontenauswahl."))
                }
                if delivery.device.automatic, let endpoint = delivery.device.endpoint {
                    Text(cm("Encrypted sync to \(endpoint.host) is enabled.",
                            "Verschlüsselter Abgleich mit \(endpoint.host) ist aktiv."))
                } else {
                    Text(cm("Only on this Mac until you sync.", "Bis zum Abgleich nur auf diesem Mac."))
                }
                Toggle(cm("Refresh this account every 8 hours", "Dieses Konto alle 8 Stunden aktualisieren"),
                       isOn: $room.automatic)
                    .accessibilityIdentifier("bank-session-refresh")
                    .disabled((room.link?.validUntil.timeIntervalSinceNow ?? 0) <= 28_800)
                Text(cm("Optional for up to 24 hours while this workspace is open, active and unlocked. The signing key stays in memory. Locking or closing ends access.",
                        "Optional für höchstens 24 Stunden im offenen, aktiven und entsperrten Bereich. Der Signaturschlüssel bleibt im Arbeitsspeicher. Sperren oder Schließen beendet den Zugriff."))
                    .font(.footnote).foregroundStyle(skin.quiet)
            } else if delivery != nil {
                Text(cm("Preview booked entries from the last six full months through today. Your bank may return a shorter period.",
                        "Prüfe gebuchte Umsätze der letzten sechs vollen Monate bis heute. Deine Bank kann einen kürzeren Zeitraum liefern."))
            } else {
                Text(konturText("Cumulus fragt nur gebuchte Umsätze aus den letzten sechs abgeschlossenen Monaten ab. Der tatsächlich verfügbare Zeitraum hängt von deiner Bank ab."))
                    .fixedSize(horizontal: false, vertical: true).lineSpacing(3)
            }
            HStack {
                Action(konturText("Anderes Konto"), "chevron.left", .light) {
                    room.account = nil
                    room.preview = nil
                    room.automatic = false
                    room.page = .accounts
                    room.error = nil
                }
                Spacer()
                if let delivery, room.preview != nil {
                    Action(cm("Confirm import", "Übernahme bestätigen"), "checkmark", .solid) { room.save(delivery) }
                        .accessibilityIdentifier("bank-confirm-personal")
                } else {
                    Action(konturText("Umsätze lesen"), "arrow.down", .solid) {
                        if let delivery { room.prepare(delivery) } else { room.retrieve(m) }
                    }
                }
            }
        }
    }
}
