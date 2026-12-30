import Foundation
import SwiftUI
import UniformTypeIdentifiers

/// Application links follow the user's language. No account data, server
/// address or tracking parameter is appended to the public URL.
public enum CumulusPage: Sendable {
    case setup, privacy, support, agentAPI

    public var url: URL { localized(KonturLanguage.shared.current) }

    func localized(_ language: KonturLanguage.Choice) -> URL {
        let home = URL(string: "https://bennetkoch.github.io/kontur-mac/")!
        let base = language == .de ? home.appendingPathComponent("de", isDirectory: true) : home
        switch self {
        case .setup: return base.appendingPathComponent("setup", isDirectory: true)
        case .privacy: return base.appendingPathComponent("privacy", isDirectory: true)
        case .support: return base.appendingPathComponent("support", isDirectory: true)
        case .agentAPI: return URL(string: "#api", relativeTo: base)!.absoluteURL
        }
    }
}

/// A one-purpose convenience file for another installation. There is no
/// document, identity, token or encryption key in this type. A file does not
/// authenticate a server or authorize a connection.
struct ServerSettingsFile: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.json] }
    private static let limit = 1024
    private static let format = "cumulus.setup.v1"
    let endpoint: SyncEndpoint

    init(sharing endpoint: SyncEndpoint) throws {
        guard endpoint.mode == .selfHosted, endpoint.origin.hasPrefix("https://"),
            endpoint.publishable.range(of: #"^sb_publishable_[a-zA-Z0-9_-]{10,160}\z"#, options: .regularExpression) != nil
        else { throw CumulusIssue.credential }
        self.endpoint = endpoint
    }

    var content: Data {
        get throws {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            var data = try encoder.encode([
                "format": Self.format, "origin": endpoint.origin, "publishable": endpoint.publishable,
            ])
            data.append(10)
            guard data.count <= Self.limit else { throw CumulusIssue.invalid }
            return data
        }
    }

    init(reading bytes: Data) throws {
        guard bytes.count <= Self.limit,
            let fields = try? JSONDecoder().decode([String: String].self, from: bytes),
            fields["format"] == Self.format, fields.count == 3,
            let origin = fields["origin"], let key = fields["publishable"]
        else { throw CumulusIssue.invalid }
        try self.init(sharing: SyncEndpoint(url: origin, publishable: key))
        // Require the single spelling emitted by the clients and CLI. Also
        // rejects duplicate fields and disguised hostnames before preview.
        let expected = try content
        guard bytes == expected || bytes == expected.dropLast() else { throw CumulusIssue.invalid }
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CumulusIssue.invalid }
        try self.init(reading: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: try content)
    }

    static func read(from url: URL) throws -> Self {
        guard url.isFileURL else { throw CumulusIssue.invalid }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let meta = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard meta.isRegularFile == true, meta.isSymbolicLink != true, let size = meta.fileSize,
            (1...limit).contains(size)
        else { throw CumulusIssue.invalid }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        guard let bytes = try handle.read(upToCount: limit + 1), bytes.count == size else {
            throw CumulusIssue.invalid
        }
        return try Self(reading: bytes)
    }
}

/// While reading or reviewing, the parent hides the previous destination.
/// Only an explicit confirmation can copy the new settings into the form.
enum ServerSettingsStage {
    case idle
    case reading(URL)
    case review(ServerSettingsFile)

    var file: URL? {
        if case .reading(let url) = self { url } else { nil }
    }
    var active: Bool {
        if case .idle = self { false } else { true }
    }
}

struct ServerSettingsImport: View {
    @Binding var stage: ServerSettingsStage
    let use: (SyncEndpoint) -> Void
    @Environment(\.konturPalette) private var skin
    @State private var choosing = false
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if case .review(let ready) = stage {
                Text(cm("Check this server", "Server prüfen")).font(.headline)
                Text(verbatim: ready.endpoint.origin)
                    .font(.system(.callout, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled).accessibilityIdentifier("setup-origin")
                Text(cm(
                    "Compare the entire address with your project. Only use settings you trust. Nothing has connected yet.",
                    "Vergleiche die ganze Adresse mit deinem Projekt. Übernimm nur vertraute Einstellungen. Noch besteht keine Verbindung."
                )).font(.footnote)
                Button(cm("Use these settings", "Einstellungen übernehmen")) {
                    stage = .idle
                    use(ready.endpoint)
                }.buttonStyle(.bordered).controlSize(.large).accessibilityIdentifier("accept-setup")
                Button(cm("Cancel", "Abbrechen")) { stage = .idle }
                    .frame(minHeight: 44).accessibilityIdentifier("cancel-setup")
            } else {
                Button {
                    choosing = true
                    failed = false
                } label: {
                    Label(cm("Open setup file", "Einrichtungsdatei öffnen"), systemImage: "doc.badge.plus")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 44, alignment: .leading)
                }.accessibilityIdentifier("import-setup").disabled(stage.active)
                if stage.active { ProgressView() }
                if failed {
                    Text(cm(
                        "Choose a Cumulus setup file. You can also enter the server and public key below.",
                        "Wähle eine Cumulus-Einrichtungsdatei. Du kannst Server und öffentlichen Schlüssel auch unten eingeben."
                    )).font(.footnote).foregroundStyle(skin.signal)
                }
            }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.json]) { result in
            if case .success(let url) = result { stage = .reading(url) }
            else if case .failure(let error) = result { failed = (error as NSError).code != NSUserCancelledError }
        }
        .task(id: stage.file) {
            guard let url = stage.file else { return }
            let candidate = await Task.detached(priority: .userInitiated) {
                try? ServerSettingsFile.read(from: url)
            }.value
            guard !Task.isCancelled, stage.file == url else { return }
            failed = candidate == nil
            stage = candidate.map(ServerSettingsStage.review) ?? .idle
        }
    }
}

struct ServerSettingsExport: View {
    let settings: ServerSettingsFile
    @Environment(\.konturPalette) private var skin
    @State private var exporting = false
    @State private var notice: String?

    var body: some View {
        DisclosureGroup(cm("Set up another device", "Weiteres Gerät einrichten")) {
            VStack(alignment: .leading, spacing: 10) {
                Text(cm(
                    "Only the server address and public key go into this file. Open it in Sync on your other device. Sign in there and enter the recovery key separately.",
                    "Die Datei enthält nur die Serveradresse und den öffentlichen Schlüssel. Öffne sie auf dem anderen Gerät unter Sync. Melde dich dort an und gib den Wiederherstellungsschlüssel separat ein."
                )).font(.footnote).foregroundStyle(skin.quiet)
                Button {
                    notice = nil
                    exporting = true
                } label: {
                    Label(cm("Save setup file", "Einrichtungsdatei sichern"), systemImage: "square.and.arrow.up")
                        .fixedSize(horizontal: false, vertical: true).frame(minHeight: 44)
                }.accessibilityIdentifier("export-setup")
                if let notice { Text(notice).font(.footnote) }
            }.padding(.top, 8)
        }
        .fileExporter(isPresented: $exporting, document: settings, contentType: .json, defaultFilename: "Cumulus Setup") { result in
            switch result {
            case .success: notice = cm("Setup file saved.", "Einrichtungsdatei gesichert.")
            case .failure: notice = cm("Setup file wasn’t saved.", "Einrichtungsdatei wurde nicht gesichert.")
            }
        }
    }
}
