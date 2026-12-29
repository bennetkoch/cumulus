import Foundation
import SwiftUI

#if os(iOS) || os(macOS)
    import StoreKit

    @MainActor public final class CumulusBilling: ObservableObject {
        public static let productID = "com.bennetkoch.cumulus.cloud.monthly"
        @Published public private(set) var product: Product?
        @Published public private(set) var status: String?
        @Published public private(set) var waiting = false
        public init() {}
        public func load() async {
            guard product == nil else { return }
            do {
                let fetched = try await Product.products(for: [Self.productID]).first { $0.id == Self.productID }
                guard let item = fetched, item.type == .autoRenewable,
                    item.subscription?.subscriptionPeriod.unit == .month,
                    item.subscription?.subscriptionPeriod.value == 1,
                    item.priceFormatStyle.currencyCode == "EUR", item.price > 0, item.price <= 5
                else {
                    status = cm(
                        "No subscription is currently offered in this store.",
                        "In diesem Store wird zurzeit kein Abo angeboten.")
                    return
                }
                product = item
            } catch { status = cm("The App Store is unavailable.", "Der App Store ist nicht erreichbar.") }
        }
        /// An appAccountToken is issued by the database for this specific member.
        /// The server independently verifies the JWS before any access is granted.
        func accept(_ result: VerificationResult<StoreKit.Transaction>, model: CumulusController) async throws
            -> Bool
        {
            guard case .verified(let transaction) = result,
                transaction.productID == Self.productID,
                let token = model.access?.store_token, transaction.appAccountToken == token,
                transaction.ownershipType == .purchased
            else { throw CumulusIssue.receipt }
            guard transaction.revocationDate == nil, transaction.expirationDate.map({ $0 > Date() }) == true,
                !transaction.isUpgraded
            else {
                // Also forward signed revocations. A delayed server notification
                // should not keep a refunded subscription active on another device.
                try await model.recordPurchase(result.jwsRepresentation, requireActive: false)
                await transaction.finish()
                return false
            }
            try await model.recordPurchase(result.jwsRepresentation)
            await transaction.finish()
            status = cm("Cloud access confirmed.", "Cloud-Zugang bestätigt.")
            return true
        }
        public func buy(_ model: CumulusController) async {
            guard !waiting, let product, model.endpoint?.mode == .managed, let account = model.access?.store_token,
                model.access?.write == false
            else { return }
            waiting = true
            status = nil
            defer { waiting = false }
            do {
                switch try await product.purchase(options: [.appAccountToken(account)]) {
                case .success(let verification): _ = try await accept(verification, model: model)
                case .pending: status = cm("Waiting for purchase approval.", "Die Kaufbestätigung steht noch aus.")
                case .userCancelled: break
                @unknown default: throw CumulusIssue.receipt
                }
            } catch { status = CumulusIssue.receipt.text }
        }
        public func restore(_ model: CumulusController) async {
            guard !waiting else { return }
            guard !model.locked, model.endpoint?.mode == .managed, model.access?.store_token != nil else {
                status = cm("Sign in to Cumulus Cloud first.", "Melde dich zuerst bei Cumulus Cloud an.")
                return
            }
            waiting = true
            status = nil
            defer { waiting = false }
            do {
                try await AppStore.sync()
                for await result in StoreKit.Transaction.currentEntitlements {
                    if case .verified(let t) = result, t.productID == Self.productID,
                        try await accept(result, model: model)
                    {
                        return
                    }
                }
                status = cm(
                    "No active subscription was found for this Apple Account.",
                    "Für diesen Apple Account wurde kein aktives Abo gefunden.")
            } catch { status = CumulusIssue.receipt.text }
        }
        public func listen(_ model: CumulusController) async {
            for await result in StoreKit.Transaction.updates where !Task.isCancelled {
                guard case .verified(let t) = result, t.productID == Self.productID,
                    model.access?.store_token == t.appAccountToken,
                    !model.locked
                else { continue }
                do { _ = try await accept(result, model: model) } catch { status = CumulusIssue.receipt.text }
            }
        }
        public func resume(_ model: CumulusController) async {
            guard model.access?.store_token != nil else { return }
            for await result in StoreKit.Transaction.unfinished {
                if case .verified(let t) = result, t.productID == Self.productID,
                    t.appAccountToken == model.access?.store_token
                {
                    do { _ = try await accept(result, model: model) } catch { status = CumulusIssue.receipt.text }
                }
            }
        }
    }

#endif

#if os(iOS)
    struct CumulusPaywall: View {
        @ObservedObject var model: CumulusController
        @EnvironmentObject var store: CumulusBilling
        @State private var manage = false
        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Label("Cumulus Cloud", systemImage: "icloud").font(.headline)
                Text(
                    cm(
                        "Encrypted syncing for your devices. All offline tools and self-hosting remain free.",
                        "Verschlüsselter Abgleich deiner Geräte. Alle Offline-Funktionen und Self-Hosting bleiben kostenlos."
                    ))
                if model.access?.write == true {
                    Label(cm("Active", "Aktiv"), systemImage: "checkmark.circle")
                } else if let product = store.product {
                    Text(
                        cm(
                            "One month, \(product.displayPrice). Automatically renews each month until canceled in your Apple Account.",
                            "Ein Monat für \(product.displayPrice). Verlängert sich monatlich, bis du in deinem Apple Account kündigst."
                        )
                    )
                    .font(.subheadline)
                    Button(
                        cm(
                            "Subscribe for \(product.displayPrice) per month",
                            "Für \(product.displayPrice) pro Monat abonnieren")
                    ) {
                        Task { await store.buy(model) }
                    }.cloudPrimary().controlSize(.large)
                }
                Button(cm("Restore purchases", "Käufe wiederherstellen")) { Task { await store.restore(model) } }
                Button(cm("Manage or cancel", "Verwalten oder kündigen")) { manage = true }
                if let text = store.status { Text(text).font(.footnote).accessibilityLabel(text) }
                HStack {
                    Link(
                        cm("Terms of use", "Nutzungsbedingungen"),
                        destination: URL(
                            string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                    Link(
                        cm("Privacy", "Datenschutz"),
                        destination: URL(string: "https://bennetkoch.github.io/kontur-mac/privacy/")!)
                }.font(.footnote)
            }
            .disabled(store.waiting)
            .manageSubscriptionsSheet(isPresented: $manage)
            .task {
                await store.load()
                await store.resume(model)
            }
        }
    }
#endif
