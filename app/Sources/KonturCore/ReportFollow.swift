import Foundation

/// Permission belongs to this encrypted device record. Never include it in
/// CumulusDocument, a backup, an agent projection or a server request.
struct ReportFollow: Codable, Equatable, Sendable {
    let scope: String
    let floor: SharedReport.Revision

    static func scope(_ state: DeviceWorkspace) throws -> String {
        guard let doc = state.document, !doc.isExample else { throw CumulusIssue.empty }
        var keys = [String]()
        for a in doc.notebook.portfolio.accounts {
            guard let binding = a.binding, a.book.origin == .workspace else { throw CumulusIssue.account }
            keys.append(Importer.digest([a.id.uuidString, a.book.currency, binding]))
        }
        guard !keys.isEmpty, Set(keys).count == keys.count else { throw CumulusIssue.account }
        if let session = state.session {
            guard let cursor = state.cursor, cursor.owner == session.owner, cursor.workspace == state.workspace,
                  session.endpoint.mode == .selfHosted else { throw CumulusIssue.pending }
        }
        let level = doc.reportDetails == nil ? "owner-follow-v1" : "owner-follow-details-v1"
        return Importer.digest([level, state.workspace.uuidString,
            state.session?.owner.uuidString ?? "", state.session?.endpoint.origin ?? "",
            state.automatic ? "sync" : "local"] + keys.sorted())
    }

    /// The service has independent clocks for data, rules, edits and the reporting day.
    /// A previous version in any dimension requires the owner to review it.
    func accepts(_ value: SharedReport.Revision) -> Bool {
        value.seq >= floor.seq && value.base >= floor.base && value.edition >= floor.edition
            && value.day >= floor.day
    }
}

extension DeviceWorkspace {
    mutating func follow(_ incoming: CumulusDocument, revision: SharedReport.Revision, enable: Bool)
        throws -> CumulusDocument.ReportChanges {
        guard let doc = document else { throw CumulusIssue.empty }
        let target = try ReportFollow.scope(self)
        if !enable {
            guard let follow = reportFollow, follow.scope == target, follow.accepts(revision) else {
                throw CumulusIssue.stale
            }
        }
        // Never let enabling this preference silently approve a pending first import.
        let result = try doc.mergingOwnerSnapshot(incoming, unattended: !enable)
        if !result.changes.isEmpty {
            guard !enable, reportFollow?.floor != revision else { throw CumulusIssue.stale }
            try change(result.document)
        }
        reportFollow = ReportFollow(scope: target, floor: revision)
        return result.changes
    }
}
