#if os(macOS)
    import XCTest
    import Security
    @testable import KonturCore

    final class BankTests: XCTestCase, @unchecked Sendable {
        // The signer and provider are both test doubles. No real PEM or session is used.
        struct Stub: @unchecked Sendable {
            let pub: SecKey
            let app = UUID(), session = UUID(), account = UUID()
            let credential: Data
            init() throws {
                let attrs =
                    [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeySizeInBits as String: 2048]
                    as CFDictionary
                let key = try XCTUnwrap(SecKeyCreateRandomKey(attrs, nil))
                pub = try XCTUnwrap(SecKeyCopyPublicKey(key))
                let data = try XCTUnwrap(SecKeyCopyExternalRepresentation(key, nil) as Data?)
                credential = Data(
                    ("-----BEGIN RSA PRIVATE KEY-----\n" + data.base64EncodedString()
                        + "\n-----END RSA PRIVATE KEY-----\n").utf8)
            }
            func verify(_ r: URLRequest) throws {
                let url = try XCTUnwrap(r.url)
                XCTAssertEqual(url.host, "api.enablebanking.com")
                XCTAssertEqual(url.scheme, "https")
                XCTAssertFalse(r.httpShouldHandleCookies)
                XCTAssertEqual(r.value(forHTTPHeaderField: "Cache-Control"), "no-store")
                XCTAssertNil(r.value(forHTTPHeaderField: "psu-ip-address"))
                let header = try XCTUnwrap(r.value(forHTTPHeaderField: "Authorization"))
                XCTAssertTrue(header.hasPrefix("Bearer "))
                func bytes(_ part: Substring) throws -> Data {
                    var text = part.replacingOccurrences(of: "_", with: "/").replacingOccurrences(of: "-", with: "+")
                    while text.count % 4 != 0 { text += "=" }
                    return try XCTUnwrap(Data(base64Encoded: text))
                }
                let pieces = header.dropFirst(7).split(separator: ".")
                guard pieces.count == 3 else { throw BankIssue.credential }
                let message = Data(pieces.prefix(2).joined(separator: ".").utf8)
                XCTAssertTrue(
                    SecKeyVerifySignature(
                        pub, .rsaSignatureMessagePKCS1v15SHA256, message as CFData, try bytes(pieces[2]) as CFData,
                        nil))
                let h = try JSONSerialization.jsonObject(with: bytes(pieces[0])) as! Payload
                XCTAssertEqual(h["alg"] as? String, "RS256")
                XCTAssertEqual(h["kid"] as? String, app.uuidString.lowercased())
                let claims = try JSONSerialization.jsonObject(with: bytes(pieces[1])) as! Payload
                XCTAssertEqual(claims["iss"] as? String, "enablebanking.com")
                XCTAssertEqual(claims["aud"] as? String, "api.enablebanking.com")
                XCTAssertEqual((claims["exp"] as! Int) - (claims["iat"] as! Int), 120)
            }
            func response(_ body: Payload) throws -> Wire.Result {
                .init(code: 200, data: try JSONSerialization.data(withJSONObject: body))
            }
            func reply(_ request: URLRequest, mode: String) throws -> Wire.Result {
                try verify(request)
                let url = try XCTUnwrap(request.url)
                XCTAssertEqual(request.httpMethod, "GET")
                XCTAssertNil(request.httpBody)
                switch url.path {
                case "/application":
                    return try response([
                        "kid": app.uuidString, "active": mode != "inactive",
                        "environment": mode == "test" ? "SANDBOX" : "PRODUCTION",
                        "services": mode == "wrong" ? [] : ["AIS"],
                        "redirect_urls": ["https://owner.example.invalid/kontur/callback"],
                    ])
                case "/sessions/" + session.uuidString.lowercased():
                    return try response([
                        "status": mode == "paused" ? "REVOKED" : "AUTHORIZED",
                        "accounts": [account.uuidString],
                        "accounts_data": [["uid": account.uuidString, "identification_hash": "synthetic"]],
                        "aspsp": ["name": "Sample", "country": "DE"],
                        "psu_type": mode == "biz" ? "business" : "personal",
                        "access": [
                            "valid_until": mode == "expired"
                                ? "2021-03-10T00:00:00Z" : "2090-03-10T10:00:00.000000+00:00"
                        ],
                    ])
                case "/accounts/" + account.uuidString.lowercased() + "/details":
                    return try response([
                        "uid": account.uuidString, "usage": mode == "work" ? "ORGA" : "PRIV",
                        "cash_account_type": "CACC",
                        "identification_hash": mode == "different" ? "other" : "synthetic",
                        "currency": mode == "mixed" ? "XXX" : "EUR",
                        "account_id": ["iban": "example1234"],
                    ])
                case "/accounts/" + account.uuidString.lowercased() + "/transactions":
                    let q = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
                    func value(_ name: String) -> String? { q.first(where: { $0.name == name })?.value }
                    XCTAssertEqual(value("date_from"), "2024-09-01")
                    XCTAssertEqual(value("date_to"), mode == "liveWindow" ? "2025-03-19" : "2025-02-28")
                    XCTAssertEqual(value("transaction_status"), "BOOK")
                    let cursor = value("continuation_key")
                    let row: Payload = [
                        "transaction_amount": ["amount": "5.00", "currency": "EUR"],
                        "entry_reference": cursor == nil ? "one" : "two",
                        "booking_date": mode == "old" ? "2024-08-31" :
                            (mode == "liveWindow" && cursor != nil ? "2025-03-19" : "2025-02-18"), "credit_debit_indicator": "DBIT",
                        "status": "BOOK", "creditor": ["name": "Coffee"],
                    ]
                    if cursor == nil { return try response(["transactions": [row], "continuation_key": "A+B/=?&x"]) }
                    XCTAssertEqual(cursor, "A+B/=?&x")
                    if mode == "denied" { return .init(code: 403, data: Data()) }
                    if mode == "limited" { return .init(code: 429, data: Data()) }
                    return try response(["transactions": [row]])
                default:
                    XCTFail("Unexpected endpoint")
                    throw BankIssue.provider
                }
            }
            func client(_ mode: String = "") throws -> EnableClient {
                var api = try EnableClient(application: app, pem: credential)
                api.wire = Wire { r, _ in try reply(r, mode: mode) }
                return api
            }
        }
        actor Handshake {
            let mock: Stub
            var state: String?
            var wrong = false
            var exchanges = 0
            init(_ mock: Stub) { self.mock = mock }
            func reject() { wrong = true }
            func handle(_ r: URLRequest) throws -> Wire.Result {
                guard let url = r.url else { throw BankIssue.provider }
                if !["/aspsps", "/auth", "/sessions"].contains(url.path) { return try mock.reply(r, mode: "") }
                try mock.verify(r)
                if url.path == "/aspsps" {
                    XCTAssertEqual(r.httpMethod, "GET")
                    XCTAssertTrue(url.query?.contains("service=AIS") == true)
                    XCTAssertTrue(url.query?.contains("psu_type=personal") == true)
                    return try mock.response([
                        "aspsps": [
                            [
                                "name": "Sample", "country": "DE", "psu_types": ["personal"],
                                "maximum_consent_validity": 7200,
                            ],
                            [
                                "name": "Business", "country": "DE", "psu_types": ["business"],
                                "maximum_consent_validity": 120000,
                            ],
                        ]
                    ])
                }
                XCTAssertEqual(r.httpMethod, "POST")
                let body = try JSONSerialization.jsonObject(with: XCTUnwrap(r.httpBody)) as! Payload
                if url.path == "/auth" {
                    XCTAssertEqual(
                        Set(body.keys), ["access", "aspsp", "psu_type", "state", "redirect_url", "language"])
                    XCTAssertEqual(body["psu_type"] as? String, "personal")
                    state = body["state"] as? String
                    let id = UUID().uuidString
                    let route = wrong ? "another.invalid" : "auth.enablebanking.com"
                    return try mock.response([
                        "url": "https://" + route + "/ais/start?sessionid=" + id, "authorization_id": id,
                    ])
                }
                exchanges += 1
                XCTAssertEqual(body["code"] as? String, "example")
                XCTAssertEqual(Set(body.keys), ["code"])
                return try mock.response(["session_id": mock.session.uuidString])
            }
        }
        func testInteractiveHandoff() async throws {
            let mock = try Stub()
            let handshake = Handshake(mock)
            var client = try mock.client()
            client.wire = Wire { r, _ in try await handshake.handle(r) }
            let address = "https://owner.example.invalid/kontur/callback"
            for bad in [
                "http://owner.example.invalid/kontur/callback", address + "?next=true", address + "#anchor",
                "https://test@owner.example.invalid/kontur/callback", address + "/extra",
            ] {
                XCTAssertThrowsError(try EnableClient.redirect(bad))
            }
            let list = try await client.directory(country: "de", redirectURL: address)
            XCTAssertEqual(list.options.count, 1)
            let bank = list.options[0].bank
            let approval = try await client.start(bank, in: list)
            let value = await handshake.state
            let state = try XCTUnwrap(value)
            let callback = address + "?code=example&state=" + state
            for bad in [
                callback + "#fragment", callback + "&code=b", address + "?code=example&state=zzz",
                callback.replacingOccurrences(of: "owner.", with: "different."),
            ] {
                do {
                    _ = try await approval.finish(bad)
                    XCTFail()
                } catch BankIssue.callback {}
            }
            let link = try await approval.finish(callback)
            XCTAssertEqual(link.bank, bank)
            do {
                _ = try await approval.finish(callback)
                XCTFail()
            } catch BankIssue.callback {}
            let calls = await handshake.exchanges
            XCTAssertEqual(calls, 1)
            await handshake.reject()
            do {
                _ = try await client.start(bank, in: list)
                XCTFail()
            } catch BankIssue.provider {}
        }
        func testTransientPKCS8UsesSameSigningKey() async throws {
            let mock = try Stub()
            let input = Pipe()
            let output = Pipe()
            let convert = Process()
            convert.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
            convert.arguments = ["pkcs8", "-topk8", "-nocrypt"]
            convert.standardInput = input
            convert.standardOutput = output
            convert.standardError = FileHandle.nullDevice
            try convert.run()
            try input.fileHandleForWriting.write(contentsOf: mock.credential)
            try input.fileHandleForWriting.close()
            let pem = output.fileHandleForReading.readDataToEndOfFile()
            convert.waitUntilExit()
            guard convert.terminationStatus == 0, pem.starts(with: Data("-----BEGIN PRIVATE KEY-----".utf8))
            else { throw BankIssue.credential }
            var api = try EnableClient(application: mock.app, pem: pem)
            api.wire = Wire { request, _ in try mock.reply(request, mode: "") }
            let active = try await api.connect(mock.session)
            XCTAssertEqual(active.accounts.count, 1)
        }
        func testPersonalWindowRefreshAndRevocation() async throws {
            let mock = try Stub()
            let client = try mock.client("liveWindow")
            let link = try await client.connect(mock.session)
            let choice = try await client.identify(link.accounts[0])
            let now = try XCTUnwrap(Calendar(identifier: .gregorian)
                .date(from: DateComponents(year: 2025, month: 3, day: 19, hour: 12)))
            let book = try await client.recent(choice, now: now)
            XCTAssertEqual(book.rows.count, 2)
            XCTAssertEqual(book.lastMonth, "2025-02")
            XCTAssertEqual(book.reportingWindow(closedThrough: "2025-02").lastMonth, "2025-03")
            let initial = try PersonalBankImport(book: book, binding: choice.binding, current: nil, version: nil)
            let copied = try PersonalBankImport(book: book, binding: choice.binding, current: initial.document,
                version: UUID(), refreshOnly: initial.accountID)
            XCTAssertEqual(copied.added, 0)
            XCTAssertEqual(try copied.document.exportJSON(), try initial.document.exportJSON())
            for mode in ["paused", "expired", "different", "work", "biz"] {
                let revoked = try mock.client(mode)
                do {
                    _ = try await revoked.refresh(choice, session: link.sessionID)
                    XCTFail("Unverified access was accepted")
                } catch is BankIssue {}
            }
        }

        func testReadOnlyFlow() async throws {
            let mock = try Stub()
            let api = try mock.client()
            let active = try await api.connect(mock.session)
            let choice = try await api.identify(active.accounts[0])
            XCTAssertEqual(choice.tail, "•••• 1234")
            let book = try await api.statement(choice, through: "2025-02")
            XCTAssertEqual(book.expenses.count, 2)
            XCTAssertEqual(book.monthTotals.last, 1000)
            let n = Notebook(book, binding: choice.binding)
            XCTAssertTrue(n.portfolio.accounts[0].linked)
            let bytes = try JSONEncoder().encode(n)
            for item in ["synthetic", mock.session.uuidString, "example1234", mock.account.uuidString, "BEGIN RSA"] {
                XCTAssertNil(bytes.range(of: Data(item.utf8)))
            }
        }
        func testInvalidSources() async throws {
            let mock = try Stub()
            XCTAssertThrowsError(try EnableClient(application: mock.app, pem: Data("certificate".utf8)))
            let modes: [String: BankIssue] = [
                "inactive": .inactive, "test": .inactive, "wrong": .inactive, "expired": .consent, "biz": .consent,
                "paused": .consent, "different": .account, "work": .account, "mixed": .account, "old": .unexpected,
                "denied": .denied, "limited": .limit,
            ]
            for (mode, expected) in modes {
                let api = try mock.client(mode)
                do {
                    let link = try await api.connect(mock.session)
                    let account = try await api.identify(link.accounts[0])
                    _ = try await api.statement(account, through: "2025-02")
                    XCTFail(mode)
                } catch { XCTAssertEqual(error as? BankIssue, expected, mode) }
            }
        }
    }
#endif
