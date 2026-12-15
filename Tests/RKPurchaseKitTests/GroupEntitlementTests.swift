import Foundation
import Synchronization
import Testing
@testable import RKPurchaseKit

@Suite("Group access and redemptions", .timeLimit(.minutes(1)))
struct GroupEntitlementTests {
    private func charge(
        _ id: UInt64, seats: Int = 3, refunded: Int? = nil, originalID: UInt64 = 1,
        productID: String = "premium", environment: StoreEnvironment = .production,
        ownership: StoreTransaction.OwnershipType = .purchased, end: TimeInterval? = 200,
        revoked: Bool = false, upgraded: Bool = false
    ) -> StoreTransaction {
        StoreTransaction(
            id: id, productID: productID, productType: .autoRenewable, purchaseDate: Date(timeIntervalSince1970: 100),
            originalID: originalID, expirationDate: end.map(Date.init(timeIntervalSince1970:)),
            revocationDate: revoked ? Date(timeIntervalSince1970: 150) : nil, isUpgraded: upgraded,
            purchasedQuantity: seats, jwsRepresentation: "payload-\(id)", ownershipType: ownership,
            environment: environment
        )
        .withMultiSeatInfo(.init(invitationManagement: .apple, revokedSeatQuantity: refunded))
        .withAdditionalTransactionReason(.seatAddition)
    }

    private var product: StoreProduct {
        StoreProduct(productID: "premium", type: .autoRenewable, displayName: "Premium",
                     description: "", price: 10, displayPrice: "$10", currencyCode: "USD")
    }

    private static func stream(_ transactions: [StoreTransaction]) -> AsyncStream<StoreTransaction> {
        AsyncStream { continuation in
            for transaction in transactions { continuation.yield(transaction) }
            continuation.finish()
        }
    }

    @Test("Only charges in the same group and period count, with the latest refund applied once")
    func countSeats() {
        let owner = charge(1)
        let addition = charge(2, seats: 2)
        let other = [
            charge(3, originalID: 3), charge(4, productID: "basic"), charge(5, environment: .sandbox),
            charge(6, ownership: .assigned), charge(7, ownership: .familyShared), charge(8, end: 199),
            charge(9, revoked: true), charge(10, upgraded: true), charge(11).withMultiSeatInfo(nil)
        ]
        let charges = [owner, addition, owner] + other
        #expect(owner.activeSeatCount(in: charges) == 5)
        let adjusted = charges + [charge(2, seats: 2, refunded: 1)]
        #expect(owner.activeSeatCount(in: adjusted) == 4)
        #expect(owner.activeSeatCount(in: adjusted.reversed()) == 4)
        #expect(owner.activeSeatCount(in: charges + [charge(2, revoked: true)]) == 3)
        #expect(owner.activeSeatCount(in: other) == nil)
    }

    @Test("Missing and inconsistent seat data never produces a misleading total")
    func invalidCounts() {
        let owner = charge(1)
        #expect(charge(2, ownership: .assigned).activeSeatCount(in: [owner]) == nil)
        #expect(charge(2, end: nil).activeSeatCount(in: [owner]) == nil)
        for invalid in [charge(2, seats: 0), charge(2, refunded: -1), charge(2, refunded: 4), charge(2, seats: .max)] {
            #expect(owner.activeSeatCount(in: [owner, invalid]) == nil)
        }
    }

    @Test("One current seat addition recovers the base charge through the protocol")
    func includesVerifiedHistory() async {
        let owner = charge(1)
        let addition = charge(2, seats: 2)
        let prior = charge(3, end: 99)
        let manager = PurchasesManager(
            identifiers: ["premium"], finishing: .manual,
            verifiedEntitlements: { _ in Self.stream([addition]) },
            verifiedHistory: { id in
                #expect(id == "premium")
                return Self.stream([addition, owner, prior])
            }
        )
        let api: any PurchasesProtocol = manager
        let current = await api.currentEntitlements(for: "premium")
        #expect(current.map(\.id) == [1, 2])
        #expect(owner.activeSeatCount(in: current) == 5)
        #expect(await api.currentEntitlement(for: "premium")?.id == 2)
    }

    @Test("History cannot regrant access withdrawn while the lookup is suspended")
    func withdrawnDuringHistoryLookup() async {
        let owner = charge(1)
        let access = Mutex([charge(2, seats: 2)])
        let manager = PurchasesManager(
            identifiers: ["premium"], finishing: .manual,
            verifiedEntitlements: { _ in Self.stream(access.withLock { $0 }) },
            verifiedHistory: { _ in
                access.withLock { $0 = [] }
                return Self.stream([owner])
            }
        )
        await manager.applyProductCatalog([product])
        #expect(await manager.hasEntitlement(for: "premium"))
        #expect(await manager.currentEntitlements(for: "premium").isEmpty)
        #expect(await manager.productsCache["premium"]?.isPurchased == false)
    }

    @Test("Withdrawal of an assigned seat preserves independent grants without accessing history")
    func assignedAccess() async {
        let assigned = charge(1, ownership: .assigned)
        let personal = charge(2).withMultiSeatInfo(nil)
        let shared = charge(3, ownership: .familyShared)
        let revoked = charge(1, ownership: .assigned, revoked: true)
        let access = Mutex([assigned])
        let manager = PurchasesManager(
            identifiers: ["premium"], finishing: .manual,
            verifiedEntitlements: { _ in Self.stream(access.withLock { $0 }) },
            verifiedHistory: { _ in
                Issue.record("Unexpected history request")
                return Self.stream([])
            }
        )
        await manager.applyProductCatalog([product])
        #expect(await manager.currentEntitlements(for: "premium").first?.isAssigned == true)
        access.withLock { $0 = [assigned, personal] }
        #expect(await manager.currentEntitlement(for: "premium")?.id == personal.id)
        for remaining in [personal, shared] {
            access.withLock { $0 = [revoked, remaining] }
            #expect(await manager.currentEntitlements(for: "premium").map(\.id) == [remaining.id])
            #expect(await manager.productsCache["premium"]?.isPurchased == true)
        }
        access.withLock { $0 = [revoked] }
        #expect(await manager.currentEntitlements(for: "premium").isEmpty)
        #expect(await manager.productsCache["premium"]?.isPurchased == false)
    }

    @Test("Verified redemption honors the finish policy and announces access once",
          arguments: [FinishPolicy.automatic, .manual])
    func redemption(policy: FinishPolicy) async {
        let transaction = charge(1).withMultiSeatInfo(nil)
        let finishes = Mutex(0)
        let events: AsyncStream<PurchasedProductEvent>
        do {
            let manager = PurchasesManager(
                identifiers: ["premium"], finishing: policy,
                verifiedEntitlements: { _ in Self.stream([transaction]) }
            )
            await manager.applyProductCatalog([product])
            events = manager.purchasedProducts
            for _ in 0..<2 {
                let redeemed = await manager.completeRedemption(transaction) { finishes.withLock { $0 += 1 } }
                #expect(redeemed.jwsRepresentation == "payload-1")
            }
            #expect(await manager.productsCache["premium"]?.isPurchased == true)
        }
        #expect(finishes.withLock { $0 } == (policy == .automatic ? 2 : 0))
        var ids: [String] = []
        for await event in events { ids.append(event.product.productID) }
        #expect(ids == ["premium"])
    }
}
