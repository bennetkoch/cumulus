import KonturCore
import SwiftUI

@MainActor private func boardNumber(_ value: String) -> AnyView {
    AnyView(Text(value).numeric(43, .bold).lineLimit(1).minimumScaleFactor(0.35))
}

@MainActor extension Workspace {
    /// File mode never receives a personal MCP grant. Only an explicit,
    /// reviewed import can change a dashboard in this notebook.
    var macSurface: BoardSurface {
        let expected = boardRevision
        return BoardSurface(notebook: notebook, book: book, number: boardNumber) { [weak self] change in
            guard let self else { throw BoardError.closed }
            try self.editBoard(change, expected: expected)
        }
    }

    /// The mirror contains a selection, never an authority to edit other
    /// documents. Device writes must match the encrypted copy on disk.
    func deviceSurface(_ controller: CumulusController, _ document: CumulusDocument) -> BoardSurface {
        let expected = controller.version
        return BoardSurface(notebook: document.notebook, book: book, number: boardNumber) { [weak controller] change in
            guard let controller else { throw BoardError.closed }
            try await controller.changeBoard(change, expected: expected)
        }
    }
}

struct MacExchange: View {
    let surface: BoardSurface
    let open: () -> Void
    var body: some View {
        BoardExchange(surface: surface) { name in
            AnyView(HorizonGlyph(name == "cirrus" ? .orbit : (name == "stratus" ? .papers : .stack)))
        } openBoards: { open() }
    }
}

struct MacAgentPage: View {
    @EnvironmentObject var m: Workspace
    @Environment(\.konturPalette) private var skin
    var body: some View {
        HStack(alignment: .top, spacing: 34) {
            MacExchange(surface: m.macSurface) { m.section = .lab }
                .id(m.boardRevision)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 15) {
                HorizonGlyph(.orbit).frame(width: 92, height: 66).accessibilityHidden(true)
                Text(cm("Let your agent update Cumulus", "Dein Agent schreibt in Cumulus"))
                    .font(.title2.bold()).tracking(-0.65)
                Text(cm("In your personal workspace, let an MCP client read selected totals and publish dashboards. Choose who can write and for how long.",
                        "Gib in deinem persönlichen Bereich einem MCP-Client Zugriff auf ausgewählte Summen und das Speichern von Dashboards. Du bestimmst, wer schreiben darf und wie lange."))
                    .lineSpacing(3).foregroundStyle(skin.quiet)
                Action(cm("Connect an agent", "Agent verbinden"), "arrow.up.right", .solid) { m.openDevices(at: .agents) }
                    .accessibilityIdentifier("open-personal-agent")
                Text(cm("Sample data and local files stay separate. Connecting an agent never imports files.",
                        "Beispieldaten und lokale Dateien bleiben getrennt. Das Verbinden eines Agenten importiert keine Dateien."))
                    .muted(13)
                Rule()
                ChatGPTLink(personal: false)
                Link(cm("MCP guide", "MCP-Anleitung"), destination: CumulusPage.agentAPI.url)
            }.fixedSize(horizontal: false, vertical: true).padding(23).card(skin.tile).frame(width: 345)
        }
    }
}

struct MacBoardShelf: View {
    @EnvironmentObject var m: Workspace
    @Environment(\.konturPalette) private var skin
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            BoardLibrary(surface: m.macSurface) { m.section = .agents }
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(alignment: .center, spacing: 18) {
                Text(m.book.isDemo ? cm("Sample workspace", "Beispielbereich") : cm("Local file", "Lokale Datei"))
                    .font(.headline)
                Text(m.book.isDemo
                     ? cm("Explore a sample reply. Changes here only last until you close the sample.",
                          "Sieh dir eine Beispielantwort an. Änderungen im Beispiel bleiben nur bis zum Schließen erhalten.")
                     : cm("Save your local file to keep these dashboards. The personal workspace has its own encrypted copy.",
                          "Speichere deine lokale Datei, um diese Dashboards zu behalten. Der persönliche Bereich verwendet eine eigene verschlüsselte Kopie."))
                    .fixedSize(horizontal: false, vertical: true).foregroundStyle(skin.quiet)
                if !m.companion {
                    if !m.book.isDemo {
                        Action(cm("Save file", "Datei speichern"), "lock", .solid) { m.panel = .storage }
                    }
                    Action(cm("Personal dashboards", "Eigene Dashboards"), "arrow.up.right", .outline) {
                        m.openDevices(at: .lab)
                    }
                }
            }.padding(20).card(skin.tile)
        }
    }
}
