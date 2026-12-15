import Foundation
import Synchronization
import Testing
@testable import RKPurchaseKit

@Suite("Purchase entitlements", .timeLimit(.minutes(1)))
struct PurchaseEntitlementTests {
    private let purchaseDate = Date(timeIntervalSince1970: 1_700_000_000)

    @Test(
        "repeat consumable purchases return their transactions without announcing access",
        arguments: [FinishPolicy.automatic, .manual]
    )
    func consumablePurchases(finishing: FinishPolicy) async throws {
        let coins = product("coins.100", type: .consumable)
        let premium = product("premium", type: .nonConsumable)
        let extra = product("extra", type: .nonConsumable)
        let events: AsyncStream<PurchasedProductEvent>
        weak var releasedManager: PurchasesManager?

        do {
            let manager = PurchasesManager(
                identifiers: [coins.productID, premium.productID, extra.productID],
                finishing: finishing
            )
            releasedManager = manager
            events = manager.purchasedProducts

            for id: UInt64 in [1, 2] {
                let signedPayload = "header.coins-\(id).signature"
                let purchase = await manager.recordPurchase(
                    coins,
                    transaction: transaction(id, for: coins, jwsRepresentation: signedPayload)
                )

                #expect(purchase.product.productID == coins.productID)
                #expect(!purchase.product.isPurchased)
                #expect(purchase.transaction.id == id)
                #expect(purchase.transaction.productID == coins.productID)
                #expect(purchase.transaction.jwsRepresentation == signedPayload)
                #expect(await manager.productsCache[coins.productID]?.isPurchased == false)
            }

            let unlocked = await manager.recordPurchase(premium, transaction: transaction(3, for: premium))
            #expect(unlocked.product.isPurchased)
            _ = await manager.recordPurchase(premium, transaction: transaction(4, for: premium))
            _ = await manager.recordPurchase(extra, transaction: transaction(5, for: extra))
        }

        // The real unlocks queue events synchronously. Manager deinit closes the stream so
        // the assertion can also fail promptly if a regression prevents those events.
        try #require(releasedManager == nil)
        var entitledProductIDs: [String] = []
        for await event in events {
            #expect(event.product.isPurchased)
            entitledProductIDs.append(event.product.productID)
        }
        #expect(entitledProductIDs == [premium.productID, extra.productID])
    }

    @Test("the app's rule sets access for a non-renewing subscription")
    func nonRenewingPurchaseUsesApplicationRule() async throws {
        let pass = product("season.pass", type: .nonRenewable)
        let license = product("premium", type: .nonConsumable)
        let cutoff = purchaseDate.addingTimeInterval(-30 * 24 * 60 * 60)
        let evaluatedTypes = Mutex<[ProductType]>([])
        let events: AsyncStream<PurchasedProductEvent>
        weak var releasedManager: PurchasesManager?

        do {
            let manager = PurchasesManager(
                identifiers: [pass.productID, license.productID],
                finishing: .automatic,
                nonRenewingEntitlement: { transaction in
                    evaluatedTypes.withLock { $0.append(transaction.productType) }
                    return transaction.purchaseDate >= cutoff
                }
            )
            releasedManager = manager
            events = manager.purchasedProducts

            let expired = StoreTransaction(
                id: 1,
                productID: pass.productID,
                productType: pass.type,
                purchaseDate: cutoff.addingTimeInterval(-1)
            )
            let expiredPurchase = await manager.recordPurchase(pass, transaction: expired)
            #expect(!expiredPurchase.product.isPurchased)
            #expect(await manager.productsCache[pass.productID]?.isPurchased == false)

            let active = await manager.recordPurchase(pass, transaction: transaction(2, for: pass))
            #expect(active.product.isPurchased)
            #expect(await manager.productsCache[pass.productID]?.isPurchased == true)

            let revoked = transaction(3, for: pass, revocationDate: purchaseDate)
            #expect(!manager.grantsEntitlement(revoked))

            let autoRenewing = product("monthly", type: .autoRenewable)
            let coins = product("coins.100", type: .consumable)
            #expect(manager.grantsEntitlement(transaction(4, for: license)))
            #expect(manager.grantsEntitlement(transaction(5, for: autoRenewing)))
            #expect(!manager.grantsEntitlement(transaction(6, for: coins)))

            _ = await manager.recordPurchase(license, transaction: transaction(7, for: license))
            #expect(evaluatedTypes.withLock { $0.allSatisfy { $0 == .nonRenewable } })
        }

        try #require(releasedManager == nil)
        var entitledProductIDs: [String] = []
        for await event in events {
            entitledProductIDs.append(event.product.productID)
        }
        #expect(entitledProductIDs == [pass.productID, license.productID])
    }

    @Test("without a rule, an unrevoked non-renewing purchase keeps its entitlement")
    func nonRenewingPurchaseWithoutRule() async {
        let pass = product("season.pass", type: .nonRenewable)
        let manager = PurchasesManager(identifiers: [pass.productID], finishing: .automatic)
        let unrevoked = transaction(1, for: pass)
        let revoked = transaction(2, for: pass, revocationDate: purchaseDate)

        #expect(manager.grantsEntitlement(unrevoked))
        #expect(!manager.grantsEntitlement(revoked))
        let purchase = await manager.recordPurchase(pass, transaction: unrevoked)
        #expect(purchase.product.isPurchased)
        #expect(await manager.productsCache[pass.productID]?.isPurchased == true)
    }

    @Test("an expired pass disappears from cached products and all entitlement queries")
    func passExpiresWhileAppIsOpen() async throws {
        let pass = product("season.pass", type: .nonRenewable)
        let license = product("lifetime", type: .nonConsumable)
        let coins = product("coins", type: .consumable)
        let transactions = [
            transaction(1, for: pass, jwsRepresentation: "pass.jws"),
            transaction(2, for: license),
            transaction(3, for: coins)
        ]
        let now = Mutex(purchaseDate)
        let manager = PurchasesManager(
            identifiers: [pass.productID, license.productID, coins.productID],
            finishing: .manual,
            nonRenewingEntitlement: { transaction in
                now.withLock { $0 < transaction.purchaseDate.addingTimeInterval(60) }
            },
            verifiedEntitlements: { productID in
                AsyncStream { continuation in
                    for transaction in transactions where productID == nil || productID == transaction.productID {
                        continuation.yield(transaction)
                    }
                    continuation.finish()
                }
            }
        )
        await manager.applyProductCatalog([pass, license, coins])
        let before = try await manager.requestProducts()
        #expect(before.filter(\.isPurchased).map(\.productID) == [pass.productID, license.productID])
        #expect(await manager.hasEntitlement(for: pass.productID))
        #expect(await manager.currentEntitlement(for: pass.productID)?.jwsRepresentation == "pass.jws")
        #expect(await manager.entitlementProductIDs() == [pass.productID, license.productID])

        now.withLock { $0 = $0.addingTimeInterval(60) }
        let after = try await manager.requestProducts()
        #expect(after.filter(\.isPurchased).map(\.productID) == [license.productID])
        #expect(await manager.entitlementProductIDs() == [license.productID])
        #expect(await manager.hasEntitlement(for: license.productID))
        for id in [pass.productID, coins.productID] {
            #expect(await !manager.hasEntitlement(for: id))
            #expect(await manager.currentEntitlement(for: id) == nil)
        }

        // Removing the license from the catalog must not revoke the customer's purchase.
        await manager.applyProductCatalog([pass, coins])
        #expect(try await manager.requestProducts().map(\.productID) == [pass.productID, coins.productID])
        #expect(await manager.hasEntitlement(for: license.productID))
        #expect(await manager.currentEntitlement(for: license.productID)?.id == 2)
    }

    @Test("a delayed refresh cannot restore a pass that expired during enumeration")
    func delayedRefresh() async throws {
        let pass = product("pass", type: .nonRenewable)
        let purchase = transaction(1, for: pass)
        let valid = Mutex(true)
        let sent = Mutex(false)
        let paused = AsyncStream<Void>.makeStream()
        let resume = AsyncStream<Void>.makeStream()
        let manager = PurchasesManager(
            identifiers: [pass.productID],
            finishing: .automatic,
            nonRenewingEntitlement: { _ in valid.withLock { $0 } },
            verifiedEntitlements: { id in
                if id != nil {
                    return AsyncStream { $0.yield(purchase); $0.finish() }
                }
                return AsyncStream(unfolding: {
                    if sent.withLock({ alreadySent in
                        defer { alreadySent = true }
                        return !alreadySent
                    }) { return purchase }
                    paused.continuation.finish()
                    for await _ in resume.stream {}
                    return nil
                })
            }
        )
        await manager.applyProductCatalog([pass])
        #expect(await manager.hasEntitlement(for: pass.productID))
        var events = manager.purchasedProducts.makeAsyncIterator()
        let refresh = Task { try await manager.requestProducts() }
        for await _ in paused.stream {}
        valid.withLock { $0 = false }
        #expect(await !manager.hasEntitlement(for: pass.productID))
        resume.continuation.finish()
        #expect(try await refresh.value.first?.isPurchased == false)
        #expect(await manager.productsCache[pass.productID]?.isPurchased == false)
        let lifetime = product("lifetime", type: .nonConsumable)
        _ = await manager.recordPurchase(lifetime, transaction: transaction(2, for: lifetime))
        #expect(await events.next()?.product.productID == lifetime.productID)
    }

    private func product(_ id: String, type: ProductType) -> StoreProduct {
        StoreProduct(
            productID: id,
            type: type,
            displayName: id,
            description: "",
            price: 0.99,
            displayPrice: "$0.99",
            currencyCode: "USD"
        )
    }

    private func transaction(
        _ id: UInt64,
        for product: StoreProduct,
        revocationDate: Date? = nil,
        jwsRepresentation: String? = nil
    ) -> StoreTransaction {
        StoreTransaction(
            id: id,
            productID: product.productID,
            productType: product.type,
            purchaseDate: purchaseDate,
            revocationDate: revocationDate,
            jwsRepresentation: jwsRepresentation
        )
    }
}
