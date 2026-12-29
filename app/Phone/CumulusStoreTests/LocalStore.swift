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

    func testLocalSubscriptionLifecycle() async throws {
        #if targetEnvironment(simulator) || os(macOS)
            let config = try XCTUnwrap(Bundle(for: Self.self).url(forResource: "Cloud", withExtension: "storekit"))
            let session = try SKTestSession(contentsOf: config)
            session.resetToDefaultState()
            session.clearTransactions()
            session.disableDialogs = true
            session.storefront = "DEU"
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
            // A valid Apple transaction cannot activate the wrong Cumulus workspace.
            await store.restore(CumulusController())
            XCTAssertNotEqual(store.status, "Cloud access confirmed.")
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
}
