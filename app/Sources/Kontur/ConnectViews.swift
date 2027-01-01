import AppKit
import UniformTypeIdentifiers
import KonturCore
import SwiftUI

struct AgentsView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Label(konturText("LOKALE MCP-VERBINDUNG"), systemImage: "point.3.connected.trianglepath.dotted")
                        .font(.system(size: 11, weight: .medium)).tracking(0.8).foregroundStyle(skin.text)
                    Text(m.companion ? konturText("Mit Agent geöffnet") : konturText("Dein Plan im Chat")).font(
                        .system(size: 27, weight: .semibold)
                    ).tracking(-0.7)
                    Text(intro).font(.system(size: 14)).foregroundStyle(skin.text).lineSpacing(3)
                        .fixedSize(
                            horizontal: false, vertical: true)
                    if let expiry = m.expiry {
                        HStack {
                            Text(konturText("Freigabe bis"))
                            Text(expiry, style: .time)
                        }.fontWeight(.medium).foregroundStyle(skin.text)
                    }
                }
                Spacer()
                if !m.companion {
                    Action(konturText("Agent verbinden"), "plus", .solid) { m.panel = .connect }
                } else if m.book.isDemo {
                    Action(konturText("Auszug öffnen"), "doc", .solid) { m.chooseFile() }.disabled(m.loading)
                } else if m.expiry == nil {
                    Action(konturText("Freigabe prüfen"), "lock", .solid) { m.panel = .access }.disabled(m.loading)
                } else {
                    Action(konturText("Widerrufen"), "lock", .solid) { m.revoke() }
                }
            }.foregroundStyle(skin.text).padding(.vertical, 9)
            if m.expiry != nil { SessionReads() }
            if let input = m.proposal {
                HStack(spacing: 10) {
                    Blurb(
                        title: konturText("Vorschlag vom Agenten"),
                        copy: m.amount(input.target) + konturText(" im Monat · ") + input.pace.displayTitle)
                    Action(konturText("Verwerfen"), nil, .normal) { m.discardProposal() }
                    Action(konturText("Vergleichen"), "arrow.right", .solid) { m.panel = .proposal }
                }.padding(18).card(skin.wash, stroke: false)
            }
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(konturText("Eine Frage für deinen Agenten")).subheading()
                    Spacer()
                    CopyAction(title: konturText("Frage kopieren"), value: m.prompt, tag: "prompt")
                }
                Text(m.prompt).font(.system(size: 16, weight: .regular)).lineSpacing(5).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                Text(
                    konturText("Prüfe Ziel und Annahmen vor dem Kopieren. Die Frage wird erst übermittelt, wenn du sie im Chat absendest.")
                ).muted(12).fixedSize(horizontal: false, vertical: true)
            }.padding(21).card()
            HStack(spacing: 20) {
                Blurb(
                    title: konturText("Chat ohne Plugin"),
                    copy:
                        konturText("Gib eine einzige Rechnung mit deiner Frage weiter. Du siehst den gesamten Text vor dem Kopieren.")
                )
                Spacer()
                Action(konturText("Vorschau"), "doc.text", .outline) { m.panel = .brief }
            }.padding(18).card(skin.tile, stroke: false)
            HStack(alignment: .top, spacing: 30) {
                VStack(alignment: .leading, spacing: 13) {
                    Text(konturText("Was der Agent kann")).subheading()
                    ForEach(Array(Coach.tools.enumerated()), id: \.offset) { i, tool in
                        HStack(spacing: 10) {
                            Image(
                                systemName: [
                                    "chart.bar.xaxis", "arrow.left.arrow.right", "calendar", "slider.horizontal.3",
                                    "arrow.triangle.2.circlepath", "scope", "flag", "arrow.triangle.branch",
                                ][i]
                            ).frame(width: 18).foregroundStyle(skin.accent)
                            Text(
                                [
                                    konturText("Ausgaben gruppieren"), konturText("Veränderungen erklären"), konturText("Fixkosten erkennen"),
                                    konturText("Varianten vergleichen"), konturText("Ersatzkosten einrechnen"), konturText("Ein Sparziel simulieren"),
                                    konturText("Monatsziel nachverfolgen"), konturText("Kleine Änderungen kombinieren"),
                                ][i])
                        }.help(tool["name"] as? String ?? "")
                    }
                }.frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 14) {
                    Text(konturText("Deine Freigabe")).subheading()
                    Text(
                        KonturLanguage.english ? "Pick the tools for this session and allow 5 or 15 minutes. The agent receives summaries without merchant names, payment references or account numbers." : "Wähle die Werkzeuge für diese Sitzung und erlaube 5 oder 15 Minuten. Der Agent erhält Auswertungen ohne Namen, Buchungstexte oder Kontonummern."
                    ).lineSpacing(3)
                    Text(
                        konturText("Bereits übermittelte Auswertungen können im Chat bleiben. Jede Änderung an Quelle, Zielen oder Gruppen beendet den Zugriff auf private Daten.")
                    ).muted().lineSpacing(3)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.top, 6).fixedSize(horizontal: false, vertical: true)
        }
    }
    var intro: String {
        if !m.companion {
            return
                konturText("Verbinde Cumulus mit ChatGPT Desktop, Codex oder einem anderen lokalen MCP-Client. Ein Agent kann Varianten vorschlagen. Du entscheidest, welche du übernimmst.")
        }
        if m.book.isDemo {
            return
                konturText("Diese Sitzung verwendet erfundene Beispieldaten. Öffne für eine eigene Auswertung hier im verbundenen Fenster eine Datei.")
        }
        if m.expiry == nil {
            return konturText("Die Datei ist privat. Du entscheidest, ob die verbundene Sitzung ihre Auswertungen lesen darf.")
        }
        return
            konturText("Die aktuelle Sitzung kann Zusammenfassungen lesen und Vorschläge anzeigen. Deine Buchungen bleiben lokal.")
    }
}

struct CopyAction: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    let title: String
    let value: String
    let tag: String
    var body: some View {
        let done = m.copyID == tag
        Action(done ? konturText("Kopiert") : title, done ? "checkmark" : "doc.on.doc", .outline) { m.copy(value, tag: tag) }
    }
}

struct SourcesView: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject var m: Workspace
    @State private var target = false
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if let error = m.error {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.circle")
                    Text(error + konturText(" Die bisherige Auswertung bleibt erhalten.")).fixedSize(
                        horizontal: false, vertical: true)
                    Spacer()
                }.foregroundStyle(skin.signal).padding(15).card(skin.signal.opacity(0.24), stroke: false)
            }
            if m.pendingBook == nil {
                HStack {
                    if !m.companion {
                        Action(konturText("Bank verbinden"), "building.columns", .outline) {
                            m.revoke()
                            m.panel = .bank
                        }
                        MacDeviceButton(model:m,withTitle:true)
                        Action(cm("Paired reports","Gekoppelte Berichte"), "lock.icloud", .outline) {
                            m.revoke()
                            m.panel = .cloud
                        }
                    } else {
                        Action(konturText("Lokalen Stand öffnen"), "lock", .outline) { m.panel = .storage }
                    }
                    Spacer()
                    Text(m.companion ? konturText("Bankabruf in der eigenständigen App") : konturText("Optional · Lokal ohne Anmeldung"))
                        .muted(12)
                }
            }
            if let pending = m.pendingBook {
                DestinationCard(book: pending)
            } else {
                if let feedback = m.feedback {
                    Label(feedback, systemImage: "checkmark.circle").foregroundStyle(skin.accent)
                }
                HStack(spacing: 22) {
                    Image(systemName: target ? "square.and.arrow.down.fill" : "doc.text")
                        .font(.system(size: 28)).foregroundStyle(skin.accent)
                        .frame(width: 68, height: 78).background(skin.wash, in: RoundedRectangle(cornerRadius: 16))
                    VStack(alignment: .leading, spacing: 7) {
                        Text(m.loading ? konturText("Lese Datei …") : konturText("Auszug hier ablegen")).subheading()
                        Text(konturText("CSV, TSV, camt.053 oder Bank-JSON · bis 4 MB")).muted()
                        Button(konturText("Dateiformat ansehen")) { m.panel = .formats }.buttonStyle(.plain).foregroundStyle(
                            skin.accent
                        ).fontWeight(.medium)
                    }
                    Spacer()
                    Action(konturText("Datei öffnen"), "folder", .solid) { m.chooseFile() }.disabled(m.loading)
                }.padding(24).card(target ? skin.wash : skin.tile, stroke: false)
                    .dropDestination(for: URL.self) { urls, _ in
                        guard urls.count == 1, let file = urls.first, file.isFileURL, !m.loading else { return false }
                        m.load(file)
                        return true
                    } isTargeted: {
                        target = $0
                    }
            }
            HStack {
                Text(m.caption).subheading().lineLimit(1)
                Spacer()
                StatusPill(text: m.book.currency, symbol: "banknote", color: skin.quiet)
                if !m.book.isDemo {
                    Action(konturText("Buchungen"), "list.bullet", .light) { m.panel = .review }
                    Action(konturText("Konten"), "slider.horizontal.3", .outline) {
                        m.dismissError()
                        m.panel = .accounts
                    }
                    Action(konturText("Speicher"), "lock", .outline) {
                        m.dismissError()
                        m.panel = .storage
                    }
                }
            }
            VStack(spacing: 14) {
                HStack {
                    Text(m.visibleMonths).fontWeight(.medium)
                    Spacer()
                    Text((KonturLanguage.english ? "\(m.data.observedMonths) / 6 months with purchases" : "\(m.data.observedMonths) / 6 Monate mit Käufen")).muted()
                }
                HStack(spacing: 9) {
                    ForEach(0..<6, id: \.self) { i in
                        let count = m.data.counts[i]
                        VStack(alignment: .leading, spacing: 8) {
                            Text(m.month(m.data.months[i])).fontWeight(.semibold)
                            Text(
                                m.data.observedAccounts[i] == 0
                                    ? konturText("Keine Daten") : count == 1 ? konturText("1 Kauf") : (KonturLanguage.english ? "\(count) purchases" : "\(count) Käufe")
                            ).muted(12)
                            Capsule().fill(count > 0 ? skin.accent : skin.signal).frame(height: 4)
                        }.padding(11).background(skin.tile, in: RoundedRectangle(cornerRadius: 10))
                    }
                }
                HStack(alignment: .top) {
                    stat(konturText("Eingelesen"), m.book.inputCount)
                    stat(konturText("Doppelt / ersetzt"), m.data.duplicates)
                    stat(konturText("Vorgemerkt"), m.data.pending)
                    stat(konturText("Ungeklärt"), m.data.review)
                    stat(konturText("Außerhalb"), m.data.outside)
                    stat(konturText("Unsortiert"), m.data.unclassified)
                }
                Text(
                    (KonturLanguage.english ? "\(m.data.missingAccountMonths) missing monthly periods. Pending and unresolved entries are excluded. Uncategorized purchases count as spending. Even months with transactions can have gaps." : "\(m.data.missingAccountMonths) fehlende Monatsabschnitte. Vorgemerkte und ungeklärte Einträge sind ausgeschlossen. Unsortierte Käufe zählen zu den Ausgaben. Ein Monat mit Buchungen kann trotzdem Lücken enthalten.")
                ).muted(12).fixedSize(horizontal: false, vertical: true).lineSpacing(2)
            }.padding(20).card()
            HStack(alignment: .top, spacing: 28) {
                Blurb(
                    title: konturText("Mehrere Konten"),
                    copy:
                        konturText("Ergänze ein Konto mit dem nächsten Auszug oder füge ein weiteres hinzu. Wähle oben, welche Konten gemeinsam ausgewertet werden.")
                )
                Blurb(
                    title: konturText("Speichern ist freiwillig"),
                    copy:
                        konturText("Schließe die Sitzung oder speichere deinen Stand verschlüsselt auf diesem Mac. Der Zugriff für Agenten endet mit jeder Datenänderung.")
                )
            }
            HStack(spacing: 12) {
                if !m.companion && m.book.origin != .workspace {
                    Action(KonturLanguage.english ? "Export transactions" : "Buchungen exportieren",
                           "square.and.arrow.up", .solid) { m.panel = .takeout }.disabled(!m.canExport)
                }
                Action(konturText("Beispiel-CSV speichern"), "arrow.down.doc", .outline) { m.saveTemplate() }
            }
        }
    }
    func stat(_ name: String, _ n: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(name).muted(12)
            Text(String(n)).numeric(19, .semibold)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct BriefPanel: View {
    @Environment(\.konturPalette) private var skin
    @EnvironmentObject private var m: Workspace
    @State private var selection = 0
    @State private var consent = false
    var topic: ChatBrief.Topic {
        if selection == 1 { return .drivers }
        if selection == 2 { return .routine(m.combined) }
        if selection == 3, let input = m.experiment { return .habit(input) }
        return .plan
    }
    var body: some View {
        let preview = ChatBrief(m.data, goal: m.goal, topic: topic)
        if m.data.canCompare {
            Picker(konturText("Inhalt"), selection: $selection) {
                Text(konturText("Sparplan")).tag(0)
                Text(konturText("Veränderung")).tag(1)
                if m.combined.valid { Text(konturText("Kombination")).tag(2) }
                if m.experiment != nil { Text(konturText("Gewohnheit")).tag(3) }
            }.pickerStyle(.segmented).labelsHidden().onChange(of: selection) { _, _ in consent = false }
        }
        ScrollView {
            Text(preview.text).lineSpacing(3).frame(maxWidth: .infinity, alignment: .leading).padding(16)
        }.frame(height: 300).card(skin.tile, stroke: false)
        Text(
            konturText("Nur in die Zwischenablage dieses Macs. Wenn Cumulus weiterläuft, entfernt es die unveränderte Kopie nach zwei Minuten. Andere Apps können sie vorher lesen. Der Chat kann gesendete Inhalte behalten.")
        ).muted(13).fixedSize(horizontal: false, vertical: true)
        if !preview.demo {
            Toggle(konturText("Ich möchte diese Auswertung mit Beträgen kopieren."), isOn: $consent)
        }
        HStack {
            StatusPill(text: konturText("Kein Livezugriff"), symbol: "lock")
            Spacer()
            let tag = "brief-\(selection)"
            let done = m.copyID == tag
            Action(done ? konturText("Kopiert") : konturText("Frage mit Zahlen kopieren"), done ? "checkmark" : "doc.on.doc", .solid) {
                m.copy(preview.text, tag: tag, local: true)
            }.disabled(!consent && !preview.demo)
        }
    }
}

func toolLabel(_ name: String) -> String {
    switch name {
    case BoardTools.summary: cm("Read monthly income and spending", "Monatliche Einnahmen und Ausgaben lesen")
    case BoardTools.progress: cm("Read dashboards and progress", "Dashboards und Fortschritt lesen")
    case BoardTools.publish: cm("Create and update dashboards", "Dashboards erstellen und aktualisieren")
    case "spending_clusters": konturText("Ausgaben gruppieren")
    case "explain_changes": konturText("Veränderungen erklären")
    case "recurring_costs": konturText("Fixkosten erkennen")
    case "compare_strategies": konturText("Varianten vergleichen")
    case "simulate_habit": konturText("Ersatzkosten einrechnen")
    case "simulate_savings": konturText("Ein Sparziel simulieren")
    case "plan_progress": konturText("Monatsziel nachverfolgen")
    case "optimize_routine": konturText("Kleine Änderungen kombinieren")
    default: name
    }
}

struct ReadChoices: View {
    @Environment(\.konturPalette) private var skin
    @Binding var tools: Set<String>
    @Binding var minutes: Int
    private var en: Bool { KonturLanguage.english }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(en ? "Read access" : "Lesezugriff").fontWeight(.semibold)
                Spacer()
                Picker(en ? "Time limit" : "Zeitlimit", selection: $minutes) {
                    Text("5 min").tag(5)
                    Text("15 min").tag(15)
                }.pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 208), spacing: 14, alignment: .leading)],
                      alignment: .leading, spacing: 10) {
                ForEach(Coach.tools.compactMap { $0["name"] as? String }, id: \.self) { name in
                    Toggle(toolLabel(name), isOn: Binding(
                        get: { tools.contains(name) },
                        set: { selected in
                            if selected { tools.insert(name) } else { tools.remove(name) }
                        }
                    )).toggleStyle(.checkbox).help(name).font(.system(size: 13))
                }
            }
            let planning = !tools.isSubset(of: ["spending_clusters", "explain_changes", "recurring_costs"])
            Text(planning
                 ? (en ? "Includes your savings goal, protected categories and the selected planning results."
                       : "Enthält dein Sparziel, geschützte Kategorien und ausgewählte Planergebnisse.")
                 : (en ? "Summary tools use category totals, counts, patterns and changes."
                       : "Auswertungen verwenden Kategoriesummen, Häufigkeiten, Muster und Veränderungen."))
                .muted(12).fixedSize(horizontal: false, vertical: true)
            HStack {
                Text(en ? "\(tools.count) of \(Coach.toolNames.count) selected"
                        : "\(tools.count) von \(Coach.toolNames.count) ausgewählt").muted(12)
                Spacer()
                Button(tools.count == Coach.toolNames.count
                       ? (en ? "Clear" : "Auswahl aufheben") : (en ? "Select all" : "Alle auswählen")) {
                    tools = tools == Coach.toolNames ? [] : Coach.toolNames
                }.buttonStyle(.link)
            }
        }.padding(16).card(skin.tile, stroke: false)
    }
}

struct SessionReads: View {
    @EnvironmentObject private var m: Workspace
    @Environment(\.konturPalette) private var skin
    @State private var expanded = false
    private var en: Bool { KonturLanguage.english }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 2)) { _ in
            let items = m.share.recentReads
            let grant = m.share.grant
            if let grant {
                VStack(alignment: .leading, spacing: 9) {
                    Text(en ? "This session" : "Diese Sitzung").subheading()
                    Text(grant.allowedTools.sorted().map { toolLabel($0) }.joined(separator: " · "))
                        .muted(12).fixedSize(horizontal: false, vertical: true)
                    DisclosureGroup(isExpanded: $expanded) {
                        if items.isEmpty {
                            Text(en ? "No calls yet." : "Noch keine Aufrufe.").muted(12)
                        }
                        ForEach(Array(items.reversed().enumerated()), id: \.offset) { _, event in
                            HStack {
                                Text(event.time, style: .time).monospacedDigit()
                                Text(toolLabel(event.tool))
                                Spacer()
                                Text(event.allowed ? (en ? "Read" : "Gelesen") : (en ? "Blocked" : "Blockiert"))
                                    .foregroundStyle(event.allowed ? skin.accent : skin.signal)
                            }.font(.system(size: 12))
                        }
                    } label: {
                        Text(en ? "Recent tool calls (\(items.count))" : "Letzte Aufrufe (\(items.count))")
                    }
                    Text(en ? "The last 20 calls stay in memory until access ends. No questions or results are logged."
                            : "Die letzten 20 Aufrufe bleiben bis zum Ende der Freigabe im Speicher. Ohne Fragen oder Antworten.")
                        .muted(12).fixedSize(horizontal: false, vertical: true)
                }.padding(16).card(skin.tile, stroke: false)
            }
        }
    }
}

struct LocalJournalPanel: View {
    @EnvironmentObject private var m: Workspace
    @Environment(\.konturPalette) private var skin
    @State private var all = false
    @State private var json = true
    @State private var names = false
    @State private var issue: String?
    private var en: Bool { KonturLanguage.english }
    var body: some View {
        let selection = (try? Journal.localAccounts(m.notebook, all: all)) ?? []
        let rows = selection.reduce(0) { $0 + $1.book.rows.count }
        let currencies = Set(selection.map { $0.book.currency }).sorted().joined(separator: " · ")
        VStack(alignment: .leading, spacing: 16) {
            if m.portfolio.accounts.count > 1 {
                Picker(en ? "Scope" : "Umfang", selection: $all) {
                    Text(en ? "Selected accounts" : "Gewählte Konten").tag(false)
                    Text(en ? "All local accounts" : "Alle lokalen Konten").tag(true)
                }.pickerStyle(.segmented)
            }
            HStack {
                let rowLabel = en ? (rows == 1 ? "1 transaction" : "\(rows) transactions")
                    : (rows == 1 ? "1 Buchung" : "\(rows) Buchungen")
                let count = selection.count
                let accountLabel = en ? (count == 1 ? "1 account" : "\(count) accounts")
                    : (count == 1 ? "1 Konto" : "\(count) Konten")
                Text(rowLabel + " · " + accountLabel).subheading()
                Spacer()
                Text(currencies).muted(12)
            }
            Text(en ? "All imported dates, including pending items and rows for review. This file uses neutral account labels. It does not contain connection details or your saved plans."
                 : "Alle importierten Zeiträume inklusive Vormerkungen und Prüffällen. Die Datei enthält neutrale Kontokürzel. Verbindungsdaten und gespeicherte Pläne bleiben außen vor.")
                .muted().fixedSize(horizontal: false, vertical: true)
            Picker("Format", selection: $json) {
                Text(konturText("JSON · Daten")).tag(true)
                Text(konturText("CSV · Tabelle")).tag(false)
            }.pickerStyle(.segmented)
            Text(json ? "kontur.journal.v1" : "UTF-8 · CSV (;)").font(.system(size: 12, design: .monospaced))
            Toggle(konturText("Händlernamen einschließen"), isOn: $names)
            Text(konturText("Die Datei ist unverschlüsselt. Wähle einen privaten Ordner und beachte eine mögliche Cloud-Synchronisierung."))
                .foregroundStyle(skin.signal).fixedSize(horizontal: false, vertical: true)
            if let issue { Text(issue).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if m.book.isDemo { Text(konturText("Beispieldaten")).muted() }
                Spacer()
                Action(konturText("Datei sichern …"), "square.and.arrow.up", .solid) { save() }
                    .disabled(!m.canExport || rows == 0)
            }
        }
    }
    private func save() {
        guard m.canExport, m.panel == .takeout else { return }
        let day = String(Date().ISO8601Format().prefix(10))
        let ids = m.portfolio.accounts.map(\.id)
        do {
            let result = try Journal.encodeLocal(m.notebook, all: all, asOf: day, json: json, names: names)
            let p = NSSavePanel()
            p.allowedContentTypes = [json ? .json : .commaSeparatedText]
            p.nameFieldStringValue = (m.book.isDemo ? "kontur-sample-" : "kontur-journal-") + day + (json ? ".json" : ".csv")
            guard p.runModal() == .OK, let url = p.url else { return }
            guard m.canExport, m.panel == .takeout, ids == m.portfolio.accounts.map(\.id),
                  result == (try Journal.encodeLocal(m.notebook, all: all, asOf: day, json: json, names: names))
            else { throw SharedIssue.input }
            let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard fd >= 0 else { throw SharedIssue.input }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            do {
                try file.write(contentsOf: result)
                try file.synchronize()
                try file.close()
            } catch {
                try? file.truncate(atOffset: 0)
                try? file.close()
                throw error
            }
            m.exportCompleted()
        } catch {
            issue = konturText("Export fehlgeschlagen. Einen neuen Dateinamen und einen beschreibbaren Ordner wählen.")
        }
    }
}
