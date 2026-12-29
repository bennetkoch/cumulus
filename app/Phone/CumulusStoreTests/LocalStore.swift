import KonturCore
import StoreKit
import StoreKitTest
import XCTest

@MainActor final class LocalStore: XCTestCase {
    private func current(_ product: String) async throws -> StoreKit.Transaction? {
        for await result in StoreKit.Transaction.currentEntitlements {
            let item = try result.payloadValue
            if item.productID == product { return item }
        }
        return nil
    }

    private func localSession() throws -> SKTestSession {
        let config = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Cloud", withExtension: "storekit"))
        let session = try SKTestSession(contentsOf: config)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        session.storefront = "DEU"
        return session
    }

    func testLocalSubscriptionLifecycle() async throws {
        #if targetEnvironment(simulator) || os(macOS)
            let session = try localSession()
            defer { session.clearTransactions() }
            let store = CumulusBilling()
            await store.load()
            let item = try XCTUnwrap(store.product)
            XCTAssertEqual(item.id, CumulusBilling.productID)
            XCTAssertEqual(item.price, Decimal(299) / 100)
            XCTAssertEqual(item.subscription?.subscriptionPeriod.unit, .month)
            let owner = UUID()
            let purchase = try await session.buyProduct(identifier: item.id, options: [.appAccountToken(owner)])
            guard purchase.environment == .xcode else { return XCTFail("Expected an Xcode test transaction") }
            XCTAssertEqual(purchase.appAccountToken, owner)
            XCTAssertNotNil(purchase.expirationDate)
            // StoreKit can return from buyProduct before the entitlement sequence
            // is up to date. Poll that same verified sequence used by restore().
            var active = try await current(item.id)
            for _ in 0..<40 where active == nil {
                try await Task.sleep(for: .milliseconds(150))
                active = try await current(item.id)
            }
            let restored = try XCTUnwrap(active)
            XCTAssertEqual(restored.appAccountToken, owner)
            XCTAssertEqual(restored.originalID, purchase.originalID)
            // No active purchase can grant access to a signed-out workspace.
            let disconnected = CumulusController()
            await store.restore(disconnected)
            XCTAssertEqual(store.status, cm("Sign in to Cumulus Cloud first.", "Melde dich zuerst bei Cumulus Cloud an."))
            XCTAssertNil(disconnected.access)

            // Turning off renewal leaves access intact through the paid period.
            let id = try XCTUnwrap(session.allTransactions().first { UInt64($0.identifier) == purchase.id }?.identifier)
            try session.disableAutoRenewForTransaction(identifier: id)
            var disabled = false
            for _ in 0..<40 {
                let entries = try await item.subscription?.status ?? []
                for entry in entries where entry.state == .subscribed {
                    let renewal = try entry.renewalInfo.payloadValue
                    if renewal.originalTransactionID == purchase.originalID && !renewal.willAutoRenew {
                        disabled = true
                    }
                }
                if disabled { break }
                try await Task.sleep(for: .milliseconds(150))
            }
            XCTAssertTrue(disabled)
            let beforeEnd = try await current(item.id)
            XCTAssertEqual(beforeEnd?.id, purchase.id)
            try session.expireSubscription(productIdentifier: item.id)
            var expired = try await current(item.id)
            for _ in 0..<20 where expired != nil {
                try await Task.sleep(for: .milliseconds(100))
                expired = try await current(item.id)
            }
            XCTAssertNil(expired)
        #else
            throw XCTSkip("Xcode-local purchases require a simulator.")
        #endif
    }

    func testLocalRefundEndsEntitlement() async throws {
        #if targetEnvironment(simulator) || os(macOS)
            let session = try localSession()
            defer { session.clearTransactions() }
            let account = UUID()
            let item = CumulusBilling.productID
            let purchase = try await session.buyProduct(identifier: item, options: [.appAccountToken(account)])
            guard purchase.environment == .xcode else { return XCTFail("Expected an Xcode test transaction") }
            XCTAssertEqual(purchase.appAccountToken, account)
            let id = try XCTUnwrap(session.allTransactions().first { UInt64($0.identifier) == purchase.id }?.identifier)
            try session.refundTransaction(identifier: id)
            var revoked = false
            for _ in 0..<40 {
                if let result = await StoreKit.Transaction.latest(for: item) {
                    let verified = try result.payloadValue
                    if verified.originalID == purchase.originalID, verified.revocationDate != nil,
                        try await current(item) == nil {
                        revoked = true
                        break
                    }
                }
                try await Task.sleep(for: .milliseconds(150))
            }
            XCTAssertTrue(revoked, "A refunded transaction must be revoked and absent from current entitlements")
        #else
            throw XCTSkip("Xcode-local refunds require a simulator.")
        #endif
    }
}
