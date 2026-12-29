import CryptoKit
import KonturCore
import SwiftUI

@MainActor final class CloudRoom: ObservableObject {
    enum Phase { case project, code, connect, ready, paired }
    @Published var reference = ""
    @Published var publishable = ""
    @Published var email = ""
    @Published var code = ""
    @Published var create = false
    @Published var phase = Phase.project
    @Published var offer: Pairing.Reply?
    @Published var error: String?
    @Published var busy = false
    @Published var reading: PrivateStore.Reading?
    @Published var feedback: String?
    private var session: CloudSession?
    private var connection: PrivateStore?
    private var operation: Task<Void, Never>?
    private var deadline: Task<Void, Never>?
    var settings: CloudProject? { try? CloudProject(project: reference, publishable: publishable) }
    var template: String? {
        guard let sql = Bundle.main.url(forResource: "setup", withExtension: "sql"),
            let base = try? String(contentsOf: sql, encoding: .utf8)
        else { return nil }
        return try? CloudProject.ownerSetup(base: base)
    }
    func run(_ work: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        error = nil
        feedback = nil
        operation = Task {
            defer {
                busy = false
                operation = nil
            }
            do { try await work() } catch let failure as CloudIssue { self.error = konturText(failure.rawValue) } catch let
                failure as VaultIssue
            { self.error = konturText(failure.rawValue) } catch CheckpointIssue.conflict {
                self.error = konturText(CloudIssue.stale.rawValue)
            } catch { self.error = konturText(CloudIssue.snapshot.rawValue) }
        }
    }
    func requestCode() {
        run { [self] in
            guard let settings else { throw CloudIssue.project }
            try await settings.sendCode(to: email, createOwner: create)
            try Task.checkCancellation()
            phase = .code
        }
    }
    func login() {
        run { [self] in
            guard let settings else { throw CloudIssue.project }
            let input = code
            code = ""
            let grant = try await settings.verify(input, email: email)
            if Task.isCancelled {
                try? await grant.end()
                return
            }
            session = grant
            phase = .connect
            deadline = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(900)) } catch { return }
                self?.close()
            }
            if !create { try await readNow() }
        }
    }
    private func readNow() async throws {
        guard let session else { throw CloudIssue.owner }
        let tag = session.purpose
        let key = try await Task.detached(priority: .userInitiated) { try DeviceKeys.key(tag, create: true) }.value
        try Task.checkCancellation()
        let store = try session.store(key: key)
        let result = try await store.read(minimumRevision: UserDefaults.standard.integer(forKey: tag))
        try Task.checkCancellation()
        try accept(result)
        connection = store
        phase = .ready
    }
    private func accept(_ next: PrivateStore.Reading) throws {
        guard let session else { throw CloudIssue.owner }
        let prefs = UserDefaults.standard
        guard next.revision >= prefs.integer(forKey: session.purpose) else { throw CloudIssue.stale }
        prefs.set(next.revision, forKey: session.purpose)
        reading = next
    }
    func read() { run { [self] in try await readNow() } }
    func replace(_ snapshot: Checkpoint?) {
        run { [self] in
            guard let connection, let reading else { throw CloudIssue.snapshot }
            if let snapshot, snapshot.data.demo != (reading.snapshot?.data.demo ?? snapshot.data.demo) {
                throw CloudIssue.snapshot
            }
            let result = try await connection.replace(snapshot, after: reading.revision)
            try Task.checkCancellation()
            let verified = try await connection.read(minimumRevision: result.revision)
            guard verified.revision == result.revision, verified.snapshot?.goal == snapshot?.goal,
                verified.snapshot?.data == snapshot?.data
            else { throw CloudIssue.stale }
            try accept(verified)
            feedback =
                snapshot == nil
                ? konturText("Kopie entfernt und durch erneutes Lesen geprüft.")
                : konturText("Gespeichert, erneut geladen und auf diesem Mac entschlüsselt.")
        }
    }
    func pair(_ request: String) {
        run { [self] in
            guard let session, let reading, reading.snapshot != nil else { throw CloudIssue.snapshot }
            let tag = session.purpose
            let key = try await Task.detached { try DeviceKeys.key(tag, create: false) }.value
            try Task.checkCancellation()
            offer = try Pairing.seal(for: request, session: session, key: key, revision: reading.revision)
        }
    }
    func close() {
        offer = nil
        operation?.cancel()
        deadline?.cancel()
        if let previous = session { Task { try? await previous.end() } }
        session = nil
        connection = nil
        phase = .project
        email = ""
        code = ""
        publishable = ""
        reference = ""
        create = false
        error = nil
        reading = nil
        feedback = nil
    }
}

struct CloudPanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @StateObject private var room = CloudRoom()
    @State private var replace = false
    @State private var clear = false
    @State private var request = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                StatusPill(text: "Optional", symbol: "lock")
                Text(konturText("Eigenes Supabase-Projekt")).fontWeight(.medium)
                Spacer()
                if room.busy {
                    ProgressView().controlSize(.small)
                } else if room.phase != .project {
                    Button(room.phase == .code ? konturText("Zurück") : konturText("Abmelden")) { room.close() }
                        .buttonStyle(.plain).foregroundStyle(skin.accent)
                }
            }
            if let error = room.error {
                Text(error).foregroundStyle(skin.signal).fixedSize(horizontal: false, vertical: true)
            }
            if let success = room.feedback {
                Text(success).foregroundStyle(skin.accent).fixedSize(horizontal: false, vertical: true)
            }
            switch room.phase {
            case .project: project
            case .code: verify
            case .connect: setup
            case .ready: summary
            case .paired: pair
            }
        }.textFieldStyle(.roundedBorder).disabled(room.busy)
            .onDisappear { room.close() }.interactiveDismissDisabled(room.busy)
    }
    @ViewBuilder var pair: some View {
        if let reply = room.offer {
            Text(konturText("2   Verschlüsselte Antwort")).subheading()
            Text(
                konturText("Füge die Antwort auf dem iPhone ein. Bestätige dort nur, wenn diese zweite Prüffolge übereinstimmt.")
            ).fixedSize(horizontal: false, vertical: true)
            Text(reply.fingerprint).font(.system(size: 24, weight: .medium, design: .monospaced))
            CopyAction(title: konturText("Antwort kopieren"), value: reply.packet, tag: "link")
        } else {
            Text(konturText("1   Anfrage vom iPhone")).subheading()
            Text(
                konturText("In Cumulus auf dem iPhone „Verbinden“ öffnen und die Anfrage kopieren. Vergleiche danach die Prüffolge auf beiden Geräten.")
            ).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            TextField(konturText("Anfrage mit K1.…"), text: $request).controlSize(.large)
            if let fingerprint = try? Pairing.recipient(request) {
                Text(fingerprint).font(.system(size: 24, weight: .medium, design: .monospaced))
                Text(
                    konturText("Nur für dein eigenes Gerät. Damit kann es nach der Anmeldung auch spätere Auswertungen dieses Projekts entschlüsseln.")
                ).muted().fixedSize(horizontal: false, vertical: true)
                Action(konturText("Folge stimmt · Antwort erstellen"), "lock", .solid) { room.pair(request) }
            }
        }
        Button(konturText("Zurück zur Auswertung")) {
            request = ""
            room.offer = nil
            room.phase = .ready
        }.buttonStyle(.plain)
    }
    @ViewBuilder var project: some View {
        Text(
            konturText("Cumulus kann eine verschlüsselte Auswertung samt Ziel ablegen. Händler, Buchungslisten und Bankzugänge bleiben lokal. Für die Analyse selbst brauchst du keine Cloud.")
        ).muted(14).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        Toggle(konturText("Zum ersten Mal ein eigenes Projekt verbinden"), isOn: $room.create)
        if room.create {
            VStack(alignment: .leading, spacing: 8) {
                Link(
                    konturText("1   Neues Projekt in einer Free-Organisation öffnen ↗"),
                    destination: URL(string: "https://supabase.com/dashboard/new")!)
                Text(
                    konturText("Wähle eine EU-Region und prüfe vor dem Erstellen den Free-Tarif. Bei Inaktivität kann das Projekt pausieren. Verwende ein leeres, privates Projekt.")
                ).muted(12)
                Text("2   Authentication → Email Templates").fontWeight(.medium)
                Text(
                    konturText("Füge {{ .Token }} in die Vorlagen „Magic link or OTP“ und „Confirm sign up“ ein. Verwende deine Team-Adresse. Standardversand ist begrenzt.")
                ).muted(12)
                Text(konturText("3   Kopiere die URL und den Publishable Key aus „Connect“.")).fontWeight(.medium)
            }.font(.system(size: 13)).lineSpacing(2).fixedSize(horizontal: false, vertical: true).padding(15).card(
                skin.tile, stroke: false)
        }
        VStack(spacing: 9) {
            TextField(konturText("Projekt-URL oder Projekt-ID"), text: $room.reference)
            SecureField("sb_publishable_…", text: $room.publishable)
            TextField(konturText("E-Mail-Adresse im eigenen Projekt"), text: $room.email)
        }.controlSize(.large)
        HStack {
            Text(
                room.create
                    ? konturText("Erstellt dein Auth-Konto im gewählten Projekt und sendet einen Code.")
                    : konturText("Nur für einen vorhandenen Zugang. Die Anmeldung gilt für diese Ansicht.")
            ).muted(12).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Action(konturText("Code anfordern"), "envelope", .solid) { room.requestCode() }.disabled(
                room.settings == nil || room.email.isEmpty)
        }
    }
    @ViewBuilder var verify: some View {
        Text(
            konturText("Öffne die E-Mail deines Supabase-Projekts und gib den Einmalcode ein. Wenn du nur einen Link erhalten hast, prüfe die Vorlagen in deinem Projekt.")
        ).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
        SecureField(konturText("Einmalcode"), text: $room.code).controlSize(.large).onSubmit { room.login() }
        HStack {
            Spacer()
            Action(konturText("Anmelden"), "checkmark", .solid) { room.login() }.disabled(room.code.count < 6)
        }
    }
    @ViewBuilder var setup: some View {
        Text(konturText("Der Zugang ist bestätigt.")).subheading()
        Text(
            konturText("Bei der ersten Einrichtung unter Authentication → Users prüfen, dass nur dein Konto angelegt ist. Dann weitere Registrierungen deaktivieren.")
        ).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        Text(
            konturText("Führe die Vorlage einmal im SQL Editor des neuen Projekts aus. Sie richtet eine Tabelle mit Zeilenschutz ein und reserviert eine Zeile für den einzigen bestätigten Nutzer.")
        ).muted().lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        if let sql = room.template {
            HStack {
                CopyAction(title: konturText("SQL kopieren"), value: sql, tag: "provision")
                if let ref = room.settings?.reference,
                    let link = URL(string: "https://supabase.com/dashboard/project/" + ref + "/sql/new")
                {
                    Link(konturText("SQL Editor öffnen ↗"), destination: link)
                }
                Spacer()
            }
        } else {
            Text(konturText(CloudIssue.setup.rawValue)).muted()
        }
        HStack {
            Text(konturText("Schon eingerichtet? Direkt prüfen.")).muted()
            Spacer()
            Action(konturText("Verbindung prüfen"), "arrow.right", .solid) { room.read() }
        }
    }
    @ViewBuilder var summary: some View {
        if let reading = room.reading {
            VStack(alignment: .leading, spacing: 10) {
                Text((KonturLanguage.english ? "Snapshot \(reading.revision)" : "Stand \(reading.revision)")).subheading()
                if let report = reading.snapshot {
                    let cur = report.data.currency
                    Text(
                        (KonturLanguage.english ? "\(report.data.accountCount) accounts · \(cur) · through " : "\(report.data.accountCount) Konten · \(cur) · bis ")
                            + m.month(report.data.months[5], year: true))
                    Text(
                        konturText("Ziel ") + String(format: "%.2f", Double(report.goal.target) / 100) + " " + cur
                            + (report.data.demo ? konturText(" · Beispiel") : ""))
                    if cur == m.book.currency && !m.book.isDemo && !report.data.demo && report.goal != m.goal {
                        Action(konturText("Nur das Ziel übernehmen"), "arrow.down", .outline) {
                            m.update(report.goal)
                            m.panel = nil
                        }
                    }
                } else {
                    Text(konturText("Der Speicherplatz ist leer.")).muted()
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(18).card(skin.tile, stroke: false)
            Text(
                konturText("Du überträgst die aktuelle Auswahl und dein Ziel, verschlüsselt mit einem eigenen Schlüssel aus dem macOS-Schlüsselbund. Es wird nur ein Stand gespeichert.")
            ).muted().lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            if clear || replace {
                Text(
                    clear
                        ? konturText("Diesen verschlüsselten Stand aus dem Projekt löschen?")
                        : konturText("Den gespeicherten Stand durch die aktuelle Auswahl ersetzen?")
                ).fontWeight(.medium)
                HStack {
                    Action(konturText("Abbrechen"), nil, .light) {
                        clear = false
                        replace = false
                    }
                    Spacer()
                    Action(clear ? konturText("Kopie löschen") : konturText("Ersetzen"), nil, .solid) {
                        room.replace(clear ? nil : Checkpoint(data: m.data, goal: m.goal))
                        clear = false
                        replace = false
                    }
                }
            } else {
                if reading.snapshot != nil {
                    Action(konturText("iPhone verbinden"), "iphone", .outline) {
                        request = ""
                        room.offer = nil
                        room.phase = .paired
                    }
                }
                HStack {
                    Action(konturText("Aktualisieren"), "arrow.clockwise", .outline) { room.read() }
                    if reading.snapshot != nil {
                        Action(konturText("Löschen"), "trash", .light) { clear = true }
                    }
                    Spacer()
                    Action(m.book.isDemo ? konturText("Beispiel sichern") : konturText("Auswertung sichern"), "lock", .solid) {
                        if reading.snapshot != nil {
                            replace = true
                        } else {
                            room.replace(Checkpoint(data: m.data, goal: m.goal))
                        }
                    }.disabled(reading.snapshot.map { $0.data.demo != m.book.isDemo } ?? false)
                }
            }
        }
    }
}
