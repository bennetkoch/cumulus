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

    // A verified purchase can be visible in currentEntitlements before
    // StoreKit publishes the subscription status for its group. Establish
    // the initial state first, then consume both status snapshots and
    // updates. Never count another test account or a previous transaction.
    @MainActor private final class RenewalProbe {
        private let purchase: StoreKit.Transaction
        private(set) var activated = false
        private(set) var cancelled = false

        init(_ purchase: StoreKit.Transaction) { self.purchase = purchase }

        func record(_ status: Product.SubscriptionInfo.Status) throws {
            guard status.state == .subscribed else { return }
            let transaction = try status.transaction.payloadValue
            guard transaction.id == purchase.id, transaction.productID == purchase.productID,
                transaction.environment == .xcode, transaction.appAccountToken == purchase.appAccountToken
            else { return }
            let details = try status.renewalInfo.payloadValue
            guard details.originalTransactionID == purchase.originalID else { return }
            if details.willAutoRenew { activated = true }
            else if activated { cancelled = true }
        }

        func wait(_ subscription: Product.SubscriptionInfo, forCancellation: Bool) async throws -> Bool {
            let clock = ContinuousClock()
            let stop = clock.now.advanced(by: .seconds(40))
            repeat {
                for status in try await subscription.status { try record(status) }
                if (forCancellation ? cancelled : activated) { return true }
                try await Task.sleep(for: .milliseconds(350))
            } while clock.now < stop
            return false
        }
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
            let subscription = try XCTUnwrap(item.subscription)
            let renewal = RenewalProbe(purchase)
            let observer = Task { @MainActor in
                for await status in Product.SubscriptionInfo.Status.updates {
                    if Task.isCancelled { return }
                    do { try renewal.record(status) }
                    catch { XCTFail("Unverified StoreKit update"); return }
                }
            }
            defer { observer.cancel() }
            await purchase.finish()
            let activeRenewal = try await renewal.wait(subscription, forCancellation: false)
            guard activeRenewal else { return XCTFail("The verified purchase never began renewing") }
            try session.disableAutoRenewForTransaction(identifier: id)
            let cancelled = try await renewal.wait(subscription, forCancellation: true)
            XCTAssertTrue(cancelled, "Verified renewal must switch off without ending the active subscription")
            let beforeEnd = try await current(item.id)
            XCTAssertEqual(beforeEnd?.id, purchase.id)
            try session.expireSubscription(productIdentifier: item.id)
            var expired = try await current(item.id)
            for _ in 0..<100 where expired != nil {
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
            await purchase.finish()
            try session.refundTransaction(identifier: id)
            var revoked = false
            for _ in 0..<160 {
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
