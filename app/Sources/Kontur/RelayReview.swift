import AppKit
import KonturCore
import SwiftUI

/// The MCP worker is serial. No UI thread waits on a remote caller.
/// Every request has a single-use answer, bound to one grant and deadline.
final class RelayDecision: @unchecked Sendable {
    let grant: UUID
    let name: String
    let draft: BoardRequest?
    private let signal = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var allowed: Bool?
    private let end = ContinuousClock.now.advanced(by: .seconds(32))
    var expired: Bool { ContinuousClock.now >= end }

    init(grant: UUID, name: String, draft: BoardRequest?) {
        self.grant = grant
        self.name = name
        self.draft = draft
    }
    func decide(_ yes: Bool) {
        lock.lock()
        defer { lock.unlock() }
        guard allowed == nil else { return }
        allowed = yes && !expired
        signal.signal()
    }
    func result() -> Bool {
        guard !Thread.isMainThread, signal.wait(timeout: .now() + 32) == .success else {
            decide(false)
            return false
        }
        return lock.withLock { allowed == true && !expired }
    }
}

struct RelayReview: View {
    @Environment(\.konturPalette) private var skin
    @ObservedObject var access: PersonalConsent
    let item: RelayDecision
    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(cm("Did you request this?", "Kommt diese Anfrage von dir?")).font(.headline)
            Text(toolLabel(item.name)).fontWeight(.semibold)
            if let change = item.draft {
                Text(change.expected == BoardRequest.create
                     ? cm("Save a new dashboard", "Neues Dashboard speichern")
                     : cm("Replace one dashboard", "Ein Dashboard ersetzen"))
                Text(verbatim: change.draft.title).font(.headline).lineLimit(3)
                Text(verbatim: change.draft.id + " · " + change.draft.currency).font(.caption.monospaced())
                DisclosureGroup(cm("Review all blocks", "Alle Bausteine prüfen")) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 9) {
                            ForEach(Array(change.draft.blocks.enumerated()), id: \.offset) { _, block in
                                Text(verbatim: [
                                    block.kind.rawValue, block.measure?.rawValue, block.category?.displayTitle,
                                    block.amount.map { KonturLanguage.amount($0, unit: change.draft.currency, full: true) },
                                    block.start, block.text,
                                ].compactMap { $0 }.joined(separator: " · "))
                                .fixedSize(horizontal: false, vertical: true)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(height: 145)
                }
            }
            Text(cm("This request came through your tunnel. The caller cannot be verified. No answer within 32 seconds means no access.",
                    "Die Anfrage kam über deinen Tunnel. Der Absender ist nicht überprüfbar. Ohne Bestätigung innerhalb von 32 Sekunden wird sie abgelehnt."))
                .foregroundStyle(skin.quiet).fixedSize(horizontal: false, vertical: true)
            HStack {
                Action(cm("Deny", "Ablehnen"), "xmark", .outline) { access.decide(item, allow: false) }
                Action(cm("Allow once", "Einmal erlauben"), "checkmark", .solid) { access.decide(item, allow: true) }
            }
        }.padding(16).card(skin.tile).id(ObjectIdentifier(item))
    }
}
