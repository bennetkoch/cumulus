import Foundation

public enum BankIssue: String, LocalizedError {
    case credential = "Wähle den privaten RSA-Schlüssel deiner eigenen Anwendung und prüfe die Application ID."
    case inactive = "Es wird eine aktive persönliche Produktionsanwendung mit AIS benötigt."
    case consent =
        "Keine aktive persönliche API-Sitzung. Die Kontoliste im Control Panel ersetzt die Bankfreigabe nicht."
    case denied = "Für diesen Zugriff fehlt die Freigabe. Prüfe Anwendung, Konto und Ablaufdatum."
    case limit = "Das Abruflimit der Bank wurde erreicht. Bitte später erneut versuchen."
    case account = "Das Konto konnte nicht eindeutig zugeordnet werden. Prüfe Kontotyp, Identität und Währung."
    case provider = "Keine gültige Antwort von Enable Banking. Der bisherige Stand bleibt erhalten."
    case country = "Bitte einen zweistelligen Ländercode verwenden."
    case callback = "Die private Rückkehradresse, die Anfrage oder die Freigabe ist ungültig oder abgelaufen."
    case unexpected = "Die Bank hat Buchungen außerhalb des angefragten Zeitraums geliefert."
    public var errorDescription: String? { rawValue }
}

#if os(macOS)
    import CryptoKit
    import Security

    /// A single owner's local AIS adapter. No payment operation, arbitrary URL
    /// or API to return the signing key. The app never bundles a provider key.
    public struct EnableClient: Sendable {
        private let provider: UUID
        private let signer: Signer
        var wire = Wire.direct
        final class Signer: @unchecked Sendable {
            private let key: SecKey
            init(_ key: SecKey) throws {
                guard SecKeyGetBlockSize(key) >= 256, SecKeyGetBlockSize(key) <= 1024,
                    SecKeyIsAlgorithmSupported(key, .sign, .rsaSignatureMessagePKCS1v15SHA256)
                else { throw BankIssue.credential }
                self.key = key
            }
            func sign(_ bytes: Data) throws -> Data {
                guard
                    let signature = SecKeyCreateSignature(
                        key, .rsaSignatureMessagePKCS1v15SHA256, bytes as CFData, nil)
                else { throw BankIssue.credential }
                return signature as Data
            }
        }
        public init(application: UUID, file: URL) throws {
            guard file.isFileURL,
                let info = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey]),
                info.isRegularFile == true, info.isSymbolicLink != true,
                let size = info.fileSize, (1...24000).contains(size),
                let pem = try? Importer.readData(file)
            else { throw BankIssue.credential }
            try self.init(application: application, pem: pem)
        }
        init(application: UUID, pem: Data) throws {
            guard pem.count <= 24000, let value = String(data: pem, encoding: .ascii) else {
                throw BankIssue.credential
            }
            let lines = value.split(whereSeparator: \.isNewline)
            guard let first = lines.first, let last = lines.last, lines.count >= 3,
                (first == "-----BEGIN RSA PRIVATE KEY-----" && last == "-----END RSA PRIVATE KEY-----")
                    || (first == "-----BEGIN PRIVATE KEY-----" && last == "-----END PRIVATE KEY-----"),
                let der = Data(base64Encoded: lines.dropFirst().dropLast().joined())
            else { throw BankIssue.credential }
            let attrs =
                [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary
            if let k = SecKeyCreateWithData(der as CFData, attrs, nil) {
                self.signer = try Signer(k)
            } else {
                var format = SecExternalFormat.formatUnknown
                var type = SecExternalItemType.itemTypePrivateKey
                var items: CFArray?
                // nil keychain means transient SecKey objects only. Encrypted PEM is rejected above.
                let code = SecItemImport(pem as CFData, "pem" as CFString, &format, &type, [], nil, nil, &items)
                guard code == errSecSuccess, let array = items as? [SecKey], array.count == 1,
                    let k = array.first
                else { throw BankIssue.credential }
                self.signer = try Signer(k)
            }
            provider = application
        }
        private func jwt() throws -> String {
            func url64(_ data: Data) -> String {
                data.base64EncodedString().replacingOccurrences(of: "+", with: "-")
                    .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
            }
            let iat = Int(Date().timeIntervalSince1970)
            let head = try JSONSerialization.data(withJSONObject: [
                "alg": "RS256", "typ": "JWT", "kid": provider.uuidString.lowercased(),
            ])
            let body: Payload = [
                "iss": "enablebanking.com", "aud": "api.enablebanking.com", "iat": iat, "exp": iat + 120,
            ]
            let text = try url64(head) + "." + url64(JSONSerialization.data(withJSONObject: body))
            return try text + "." + url64(signer.sign(Data(text.utf8)))
        }
        private enum Path {
            case application
            case session(UUID)
            case details(UUID)
            case transactions(UUID)
            case banks, authorize, exchange
            var value: String {
                switch self {
                case .application: "/application"
                case .session(let id): "/sessions/" + id.uuidString.lowercased()
                case .details(let id): "/accounts/" + id.uuidString.lowercased() + "/details"
                case .transactions(let id): "/accounts/" + id.uuidString.lowercased() + "/transactions"
                case .banks: "/aspsps"
                case .authorize: "/auth"
                case .exchange: "/sessions"
                }
            }
            var post: Bool {
                switch self {
                case .authorize, .exchange: true
                default: false
                }
            }
        }

        private func call(_ target: Path, query: [URLQueryItem] = [], payload: Data? = nil) async throws -> Data {
            var address = URLComponents()
            address.scheme = "https"
            address.host = "api.enablebanking.com"
            address.path = target.value
            if !query.isEmpty {
                address.queryItems = query
                address.percentEncodedQuery = address.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
            }
            guard let endpoint = address.url, target.post == (payload != nil) else { throw BankIssue.provider }
            var r = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 28)
            r.httpMethod = target.post ? "POST" : "GET"
            r.httpShouldHandleCookies = false
            r.setValue("Bearer " + (try jwt()), forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Accept")
            r.setValue("no-store", forHTTPHeaderField: "Cache-Control")
            if let payload {
                r.setValue("application/json", forHTTPHeaderField: "Content-Type")
                r.httpBody = payload
            }
            let result: Wire.Result
            do { result = try await wire.send(r, Importer.limit) } catch is CancellationError {
                throw CancellationError()
            } catch { throw BankIssue.provider }
            switch result.code {
            case 200: return result.data
            case 401: throw BankIssue.credential
            case 403: throw BankIssue.denied
            case 404: throw BankIssue.consent
            case 429: throw BankIssue.limit
            default: throw BankIssue.provider
            }
        }
        private func decoded<T: Decodable>(
            _ type: T.Type, _ target: Path, query: [URLQueryItem] = [], payload: Data? = nil
        ) async throws -> T {
            let data = try await call(target, query: query, payload: payload)
            guard let model = try? JSONDecoder().decode(type, from: data) else { throw BankIssue.provider }
            return model
        }
        private struct App: Decodable {
            let kid: UUID, environment: String, active: Bool, services: [String], redirect_urls: [String]
        }
        private func checkedApp() async throws -> App {
            let app = try await decoded(App.self, .application)
            guard app.kid == provider, app.environment == "PRODUCTION", app.active, app.services.contains("AIS")
            else { throw BankIssue.inactive }
            return app
        }
        public struct Bank: Codable, Hashable, Sendable {
            public let name: String, country: String
        }
        public struct Link: Sendable {
            public let bank: Bank, validUntil: Date, accounts: [Resource]
            public let sessionID: UUID
        }
        public struct Resource: Identifiable, Sendable {
            public let id: UUID
            fileprivate let app: UUID, source: String, expires: Date
            public var shortID: String { String(id.uuidString.suffix(4)) }
        }
        private struct Session: Decodable {
            struct Item: Decodable { let uid: UUID?, identification_hash: String }
            struct Access: Decodable { let valid_until: String }
            let status: String, accounts: [UUID], accounts_data: [Item], aspsp: Bank, psu_type: String, access: Access
        }
        private static func date(_ value: String) -> Date? {
            let iso = ISO8601DateFormatter()
            if let date = iso.date(from: value) { return date }
            iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return iso.date(from: value)
        }
        public func connect(_ session: UUID) async throws -> Link {
            _ = try await checkedApp()
            return try await sessionData(session)
        }
        private func sessionData(_ id: UUID) async throws -> Link {
            let info = try await decoded(Session.self, .session(id))
            guard info.status == "AUTHORIZED", info.psu_type == "personal",
                let date = Self.date(info.access.valid_until), date > Date(),
                (1...100).contains(info.accounts.count), Set(info.accounts).count == info.accounts.count,
                info.aspsp.name.count <= 160, !info.aspsp.name.isEmpty
            else { throw BankIssue.consent }
            var items = [Resource]()
            for uid in info.accounts {
                let matching = info.accounts_data.filter { $0.uid == uid }
                guard matching.count == 1, let hash = matching.first?.identification_hash,
                    !hash.isEmpty, hash.utf8.count <= 4096
                else { throw BankIssue.account }
                items.append(Resource(id: uid, app: provider, source: hash, expires: date))
            }
            return Link(bank: info.aspsp, validUntil: date, accounts: items, sessionID: id)
        }
        public struct Selected: Sendable {
            public let type: String, currency: String, tail: String, binding: String
            fileprivate let resource: Resource
        }
        public func identify(_ item: Resource) async throws -> Selected {
            guard item.app == provider, item.expires > Date() else { throw BankIssue.consent }
            struct Details: Decodable {
                struct Number: Decodable { let iban: String? }
                let uid: UUID?, usage: String?, cash_account_type: String, currency: String,
                    identification_hash: String, account_id: Number?
            }
            let data = try await decoded(Details.self, .details(item.id))
            guard data.uid == nil || data.uid == item.id, item.source == data.identification_hash,
                data.usage == nil || data.usage == "PRIV", Importer.currencies.contains(data.currency),
                data.cash_account_type.range(of: #"^[A-Z0-9]{3,8}\z"#, options: .regularExpression) != nil
            else { throw BankIssue.account }
            let suffix = String((data.account_id?.iban ?? "").suffix(4))
            let tail =
                suffix.count == 4 && suffix.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) })
                ? "•••• " + suffix : ""
            let binding = Importer.digest(["enable-ais-v1", item.source, data.currency])
            return Selected(
                type: data.cash_account_type, currency: data.currency, tail: tail, binding: binding, resource: item)
        }
        public func statement(_ choice: Selected, through: String = Book.previousMonth) async throws -> Book {
            guard !through.isEmpty, through == Book.shift(through, 0), through <= Book.previousMonth,
                choice.resource.app == provider, choice.resource.expires > Date()
            else { throw BankIssue.consent }
            let first = Book.shift(through, -5) + "-01"
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = TimeZone(secondsFromGMT: 0)!
            let parts = through.split(separator: "-").compactMap { Int($0) }
            guard let date = cal.date(from: DateComponents(year: parts[0], month: parts[1], day: 1)),
                let range = cal.range(of: .day, in: .month, for: date)
            else { throw BankIssue.provider }
            let last = through + "-" + String(range.count)
            return try await read(choice, first: first, last: last, closed: through)
        }

        /// Recheck the live grant, application and selected resource before every
        /// refresh. A replacement UID or a different account hash needs review.
        public func refresh(_ choice: Selected, session: UUID) async throws -> Book {
            let link = try await connect(session)
            try Task.checkCancellation()
            guard let resource = link.accounts.first(where: { $0.id == choice.resource.id }),
                  resource.source == choice.resource.source, resource.app == choice.resource.app
            else { throw BankIssue.account }
            let verified = try await identify(resource)
            guard verified.binding == choice.binding, verified.currency == choice.currency,
                  verified.type == choice.type else { throw BankIssue.account }
            return try await recent(verified)
        }

        public func recent(_ choice: Selected) async throws -> Book {
            try await recent(choice, now: Date())
        }

        func recent(_ choice: Selected, now: Date) async throws -> Book {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withFullDate]
            formatter.timeZone = TimeZone.current
            let today = formatter.string(from: now)
            let closed = Book.shift(String(today.prefix(7)), -1)
            guard !closed.isEmpty else { throw BankIssue.unexpected }
            return try await read(choice, first: Book.shift(closed, -5) + "-01", last: today, closed: closed)
        }

        private func read(_ choice: Selected, first: String, last: String, closed: String) async throws -> Book {
            guard choice.resource.app == provider, choice.resource.expires > Date() else { throw BankIssue.consent }
            let book = try await EnablePages.collect(through: String(last.prefix(7))) { cursor in
                guard choice.resource.expires > Date() else { throw BankIssue.consent }
                var q = [
                    URLQueryItem(name: "date_from", value: first), URLQueryItem(name: "date_to", value: last),
                    URLQueryItem(name: "transaction_status", value: "BOOK"),
                ]
                if let cursor { q.append(.init(name: "continuation_key", value: cursor)) }
                return try await call(.transactions(choice.resource.id), query: q)
            }
            guard book.currency == choice.currency else { throw BankIssue.account }
            guard book.rows.allSatisfy({ $0.date >= first && $0.date <= last }) else { throw BankIssue.unexpected }
            guard choice.resource.expires > Date() else { throw BankIssue.consent }
            // Only a dashboard may display the open month. Do not silently
            // widen the six closed months of an existing legacy grant.
            if book.lastMonth > closed {
                return Book(origin: .enable, currency: book.currency, rows: book.rows,
                            duplicates: book.duplicates, lastMonth: closed)
            }
            return book
        }

        public struct Directory: Sendable {
            public struct Option: Identifiable, Sendable {
                public let bank: Bank
                public var id: Bank { bank }
                fileprivate let maximum: Int
            }
            public let options: [Option]
            public let redirect: URL
            fileprivate let application: UUID
        }
        static func redirect(_ text: String) throws -> URL {
            guard text.utf8.count <= 320, let address = URLComponents(string: text), address.scheme == "https",
                let domain = address.host,
                domain.range(of: #"^(?:[a-z0-9][a-z0-9-]{0,62}\.)+[a-z]{2,63}\z"#, options: .regularExpression)
                    != nil,
                address.port == nil, address.user == nil, address.password == nil, address.fragment == nil,
                address.query == nil, address.percentEncodedPath == "/kontur/callback", let url = address.url,
                url.absoluteString == text, text == "https://" + domain + "/kontur/callback"
            else { throw BankIssue.callback }
            return url
        }
        public func directory(country: String, redirectURL: String) async throws -> Directory {
            let code = country.trimmingCharacters(in: .whitespaces).uppercased()
            guard code.range(of: #"^[A-Z]{2}\z"#, options: .regularExpression) != nil else { throw BankIssue.country }
            let address = try Self.redirect(redirectURL)
            let app = try await checkedApp()
            guard app.redirect_urls.contains(address.absoluteString) else { throw BankIssue.callback }
            struct List: Decodable {
                struct Row: Decodable {
                    let name: String, country: String, psu_types: [String], maximum_consent_validity: Int
                }
                let aspsps: [Row]
            }
            let list = try await decoded(
                List.self, .banks,
                query: [
                    .init(name: "country", value: code), .init(name: "psu_type", value: "personal"),
                    .init(name: "service", value: "AIS"),
                ])
            var seen = Set<Bank>()
            let options: [Directory.Option] = list.aspsps.compactMap { row in
                guard row.country == code, row.psu_types.contains("personal"), row.maximum_consent_validity > 900,
                    !row.name.isEmpty, row.name.utf8.count <= 256,
                    !row.name.unicodeScalars.contains(where: {
                        $0.properties.isBidiControl || CharacterSet.controlCharacters.contains($0)
                    })
                else { return nil }
                let bank = Bank(name: row.name, country: code)
                guard seen.insert(bank).inserted else { return nil }
                return .init(bank: bank, maximum: row.maximum_consent_validity)
            }
            guard !options.isEmpty else { throw BankIssue.country }
            return Directory(
                options: options.sorted { $0.bank.name < $1.bank.name }, redirect: address, application: provider)
        }
        public func start(_ selection: Bank, in list: Directory) async throws -> Approval {
            guard list.application == provider, let match = list.options.first(where: { $0.bank == selection })
            else { throw BankIssue.account }
            let state = UUID().uuidString.lowercased() + UUID().uuidString.lowercased()
            let end = Date().addingTimeInterval(TimeInterval(min(match.maximum - 120, 90 * 86400)))
            let payload: Payload = [
                "access": ["valid_until": ISO8601DateFormatter().string(from: end)],
                "aspsp": ["name": selection.name, "country": selection.country], "psu_type": "personal",
                "state": state, "redirect_url": list.redirect.absoluteString, "language": "de",
            ]
            struct Result: Decodable { let url: String, authorization_id: UUID }
            let result = try await decoded(
                Result.self, .authorize, payload: JSONSerialization.data(withJSONObject: payload))
            guard let url = URLComponents(string: result.url), url.scheme == "https",
                url.host == "auth.enablebanking.com",
                url.port == nil, url.user == nil, url.password == nil, url.fragment == nil,
                url.percentEncodedPath == "/ais/start",
                let link = url.url, let query = url.queryItems, query.count == 1, query[0].name == "sessionid",
                UUID(uuidString: query[0].value ?? "") == result.authorization_id
            else { throw BankIssue.provider }
            return Approval(client: self, state: state, redirect: list.redirect, bank: selection, launch: link)
        }
        public actor Approval {
            private var state: String?
            private let client: EnableClient, redirect: URL, bank: Bank
            public nonisolated let launch: URL
            private let until = ContinuousClock.now.advanced(by: .seconds(600))
            fileprivate init(client: EnableClient, state: String, redirect: URL, bank: Bank, launch: URL) {
                self.client = client
                self.state = state
                self.redirect = redirect
                self.bank = bank
                self.launch = launch
            }
            public func finish(_ response: String) async throws -> Link {
                guard let state, ContinuousClock.now < until, response.utf8.count < 8192,
                    let u = URLComponents(string: response), u.fragment == nil, let query = u.queryItems,
                    query.count == 2, Set(query.map(\.name)) == ["state", "code"],
                    query.first(where: { $0.name == "state" })?.value == state,
                    let code = query.first(where: { $0.name == "code" })?.value, (1...4096).contains(code.utf8.count),
                    !code.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
                else { throw BankIssue.callback }
                var address = u
                address.query = nil
                guard address.string == redirect.absoluteString else { throw BankIssue.callback }
                self.state = nil
                struct Payload: Decodable { let session_id: UUID }
                let login = try await client.decoded(
                    Payload.self, .exchange, payload: JSONSerialization.data(withJSONObject: ["code": code]))
                let link = try await client.sessionData(login.session_id)
                guard link.bank == bank else { throw BankIssue.consent }
                return link
            }
        }
    }
#endif
