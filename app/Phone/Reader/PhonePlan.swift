import KonturCore
import SwiftUI

extension MobileSnapshot {
    @MainActor func boardSurface(_ flow: PhoneFlow, _ model: CumulusController) -> BoardSurface {
        let version = model.version
        return BoardSurface(notebook: notebook, book: book) { text in
            AnyView(AirNumber(text: text, size: 44, context: cm("Recorded amount", "Erfasster Betrag")))
        } change: { edit in
            if isDemo {
                var demo = flow.sample
                guard demo.isExample else { throw BoardError.wrongScope }
                demo.notebook = try edit.applying(to: demo.notebook)
                flow.sample = demo
            } else {
                try await model.changeBoard(edit, expected: version)
            }
        }
    }
}

struct BoardsPhone: View {
    @EnvironmentObject private var flow: PhoneFlow
    @EnvironmentObject private var model: CumulusController
    let s: MobileSnapshot
    private var startOnProgress: Bool {
        #if DEBUG && targetEnvironment(simulator)
            return ProcessInfo.processInfo.environment["CUMULUS_CAPTURE"] == "scenario"
        #else
            return false
        #endif
    }
    var body: some View {
        BoardLibrary(surface: s.boardSurface(flow, model), startOnProgress: startOnProgress) { flow.navigate(.agent) }
    }
}

struct AgentPhone: View {
    @EnvironmentObject private var flow: PhoneFlow
    @EnvironmentObject private var model: CumulusController
    let s: MobileSnapshot
    var body: some View {
        BoardExchange(surface: s.boardSurface(flow, model)) { name in
            AnyView(PhoneCloud(name: name))
        } openBoards: {
            flow.navigate(.boards)
        }.id(model.version)
    }
}
