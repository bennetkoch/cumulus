import Foundation

/// An integration supplies a read function already bound to one consent, account
/// and fixed date window. Never forward the opaque continuation value to an agent.
public enum EnablePages {
    public static let maxPages = 50

    public static func collect(
        through: String = Book.previousMonth,
        fetch: (_ continuation: String?) async throws -> Data
    ) async throws -> Book {
        var seen = Set<String>()
        var token: String?
        var bytes = 0
        var rows = [Importer.Raw]()
        for _ in 0..<maxPages {
            try Task.checkCancellation()
            let data: Data
            do { data = try await fetch(token) } catch is CancellationError { throw CancellationError() } catch let
                error as BankIssue
            { throw error } catch {
                throw ImportFailure.pagination
            }
            try Task.checkCancellation()
            guard data.count <= Importer.limit - bytes else { throw ImportFailure.size }
            bytes += data.count
            guard var page = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                let items = page["transactions"] as? [[String: Any]], items.count <= 12000 - rows.count
            else { throw ImportFailure.format }
            let next = page.removeValue(forKey: "continuation_key")
            let normalized = try JSONSerialization.data(withJSONObject: page)
            rows.append(contentsOf: try Importer.banking(normalized))
            if next == nil || next is NSNull {
                return try Importer.fold(rows, banking: true, through: through)
            }
            guard let key = next as? String, !key.isEmpty, key.utf8.count <= 4096,
                !key.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains),
                seen.insert(key).inserted
            else { throw ImportFailure.pagination }
            token = key
        }
        throw ImportFailure.pagination
    }
}
