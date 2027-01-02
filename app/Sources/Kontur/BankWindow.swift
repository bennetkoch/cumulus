import KonturCore
import SwiftUI

/// A temporary read grant inside an open Mac sheet. Dropping this object drops
/// the signer and the session. It cannot be resumed from a backup or profile.
@MainActor final class BankWindow: ObservableObject {
    private struct Access {
        let client: EnableClient
        let account: EnableClient.Selected
        let session: UUID
        let local: UUID
        let destination: String
        var window: BankRefreshWindow
        let limit: ContinuousClock.Instant
        var due: ContinuousClock.Instant
    }
    private var access: Access?
    private var generation = UUID()
    private var request: Task<Void, Never>?
    @Published private(set) var end: Date?
    @Published private(set) var message: String?
    @Published private(set) var busy = false
    var active: Bool { end != nil }
    func begin(_ client: EnableClient, _ account: EnableClient.Selected, _ link: EnableClient.Link,
               _ local: UUID, _ destination: String) {
        stop()
        let start = Date()
        let window = BankRefreshWindow(start: start, consentEnds: link.validUntil)
        guard window.next < window.end else {
            message = cm("Renew your bank session before the next refresh.", "Erneuere vor dem nächsten Abruf die Bankfreigabe.")
            return
        }
        let now = ContinuousClock.now
        access = Access(client: client, account: account, session: link.sessionID, local: local,
                        destination: destination, window: window, limit: now.advanced(by: .seconds(86_400)),
                        due: now.advanced(by: .seconds(28_800)))
        end = window.end
        message = nil
    }
    func stop(_ explanation: String? = nil) {
        generation = UUID()
        request?.cancel()
        request = nil
        access = nil
        end = nil
        busy = false
        message = explanation
    }
    func tick(_ device: CumulusController, visible: @escaping @MainActor () -> Bool) {
        guard var grant = access else { return }
        guard !device.locked, device.bankDestination == grant.destination,
              let account = device.document?.notebook.portfolio.accounts.first(where: { $0.id == grant.local }),
              account.recognizes(grant.account.binding), device.step == .active || device.step == .offline,
              Date() < grant.window.end, ContinuousClock.now < grant.limit else {
            stop(cm("Refresh ended. Check your account and consent.", "Abruf beendet. Prüfe Konto und Freigabe."))
            return
        }
        guard !busy, visible(), !device.working, let version = device.version,
              ContinuousClock.now >= grant.due, grant.window.take(Date()) else { return }
        grant.due = ContinuousClock.now.advanced(by: .seconds(28_800))
        access = grant
        busy = true
        let current = generation
        request = Task { [weak self] in
            do {
                let fresh = try await grant.client.refresh(grant.account, session: grant.session)
                try Task.checkCancellation()
                guard let self, current == generation else { return }
                guard visible(), !device.locked, !device.working, device.version == version,
                      Date() < grant.window.end, ContinuousClock.now < grant.limit,
                      device.bankDestination == grant.destination else { throw CumulusIssue.stale }
                let candidate = try PersonalBankImport(book: fresh, binding: grant.account.binding,
                    current: device.document, version: version, refreshOnly: grant.local)
                guard await device.acceptBankImport(candidate) else { throw CumulusIssue.stale }
                guard current == generation else { return }
                message = cm("\(candidate.added) new entries", "\(candidate.added) neue Buchungen")
                busy = false
                request = nil
            } catch {
                guard let self, generation == current else { return }
                stop(cm("Refresh stopped. Check entries and access before trying again.",
                        "Abruf gestoppt. Prüfe vor dem nächsten Versuch Buchungen und Zugriff."))
            }
        }
    }
}

struct BankDelivery {
    let device: CumulusController
    let window: BankWindow
    let available: @MainActor () -> Bool
    let finish: @MainActor (Int) -> Void
}
