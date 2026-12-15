//
//  StoreProductTests.swift
//  RKPurchaseKitTests
//
//  Created by Ramiz Kichibekov on 11.05.2025.
//

import Foundation
import Testing
@testable import RKPurchaseKit

/// Covers the initializer that lets a ``StoreProduct`` exist without StoreKit behind it.
@Suite("StoreProduct", .timeLimit(.minutes(1)))
struct StoreProductTests {

    private func makeSubscription(isPurchased: Bool = false) -> StoreProduct {
        StoreProduct(
            productID: "pro.monthly",
            type: .autoRenewable,
            displayName: "Pro Monthly",
            description: "Everything, billed monthly",
            price: 4.99,
            displayPrice: "$4.99",
            currencyCode: "USD",
            isFamilyShareable: true,
            isPurchased: isPurchased,
            subscriptionGroupID: "group.pro"
        )
    }

    /// `StoreKit.Product` has no public initializer, so before this initializer existed a
    /// `StoreProduct` could not be built in a test or a preview at all.
    @Test("can be constructed without StoreKit")
    func buildsWithoutStoreKit() {
        let product = makeSubscription(isPurchased: true)

        #expect(product.product == nil)
        #expect(product.productID == "pro.monthly")
        #expect(product.type == .autoRenewable)
        #expect(product.displayName == "Pro Monthly")
        #expect(product.description == "Everything, billed monthly")
        #expect(product.price == 4.99)
        #expect(product.displayPrice == "$4.99")
        #expect(product.isFamilyShareable)
        #expect(product.isPurchased)
        #expect(product.subscriptionGroupID == "group.pro")
        #expect(product.currencyCode == "USD")
    }

    @Test("subscription details can be supplied")
    func buildsSubscriptionDetails() {
        let month = StoreSubscriptionPeriod(value: 1, unit: .month)
        let trial = SubscriptionOffer(
            id: nil,
            type: .introductory,
            paymentMode: .freeTrial,
            price: 0,
            displayPrice: "$0.00",
            period: StoreSubscriptionPeriod(value: 1, unit: .week),
            periodCount: 1
        )
        let comeBack = SubscriptionOffer(
            id: "winback.half",
            type: .winBack,
            paymentMode: .payAsYouGo,
            price: 2.49,
            displayPrice: "$2.49",
            period: month,
            periodCount: 3
        )

        let product = StoreProduct(
            productID: "pro.monthly",
            type: .autoRenewable,
            displayName: "Pro Monthly",
            description: "Everything, billed monthly",
            price: 4.99,
            displayPrice: "$4.99",
            currencyCode: "USD",
            subscriptionGroupID: "group.pro",
            subscriptionPeriod: month,
            introductoryOffer: trial,
            promotionalOffers: [],
            winBackOffers: [comeBack]
        )

        #expect(product.subscriptionPeriod == month)
        #expect(product.introductoryOffer == trial)
        #expect(product.promotionalOffers.isEmpty)
        #expect(product.winBackOffers == [comeBack])
    }

    @Test("optional details default to absent")
    func appliesDefaults() {
        let product = StoreProduct(
            productID: "tip.small",
            type: .consumable,
            displayName: "Small Tip",
            description: "Thanks",
            price: 0.99,
            displayPrice: "$0.99",
            currencyCode: "USD"
        )

        #expect(!product.isFamilyShareable)
        #expect(!product.isPurchased)
        #expect(product.subscriptionGroupID == nil)
        #expect(product.subscriptionPeriod == nil)
        #expect(product.introductoryOffer == nil)
        #expect(product.promotionalOffers.isEmpty)
        #expect(product.winBackOffers.isEmpty)
    }

    /// `setPurchasingFlag` used to rebuild the value from its backing `StoreKit.Product`,
    /// which a synthesized product does not have. It now copies and adjusts instead.
    @Test("the entitlement flag moves on a product with no StoreKit backing", arguments: [true, false])
    func updatesFlagWithoutStoreKit(startingPurchased: Bool) {
        let product = makeSubscription(isPurchased: startingPurchased)

        let updated = product.setPurchasingFlag(!startingPurchased)

        #expect(updated.isPurchased == !startingPurchased)
        #expect(product.isPurchased == startingPurchased, "the original value must not change")
    }

    @Test("only the entitlement flag changes")
    func preservesEveryOtherField() {
        let product = makeSubscription()

        let updated = product.setPurchasingFlag(true)

        #expect(updated.productID == product.productID)
        #expect(updated.type == product.type)
        #expect(updated.displayName == product.displayName)
        #expect(updated.description == product.description)
        #expect(updated.price == product.price)
        #expect(updated.displayPrice == product.displayPrice)
        #expect(updated.isFamilyShareable == product.isFamilyShareable)
        #expect(updated.subscriptionGroupID == product.subscriptionGroupID)
        #expect(updated.currencyCode == product.currencyCode)
    }

    @Test("an event can be built around a product")
    func wrapsIntoEvent() {
        let product = makeSubscription(isPurchased: true)

        let event = PurchasedProductEvent(product: product)

        #expect(event.product.productID == product.productID)
        #expect(event.product.isPurchased)
    }
}

@Suite("activeSubscription(inGroup:)", .timeLimit(.minutes(1)))
struct ActiveSubscriptionTests {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func candidate(
        _ id: String,
        groupLevel: Int?,
        expiresIn interval: TimeInterval?
    ) -> (product: StoreProduct, expirationDate: Date?) {
        let product = StoreProduct(
            productID: id,
            type: .autoRenewable,
            displayName: id,
            description: "Subscription",
            price: 4.99,
            displayPrice: "$4.99",
            currencyCode: "USD",
            subscriptionGroupID: "group.pro"
        ).withSubscriptionGroupLevel(groupLevel)
        return (product, interval.map { now.addingTimeInterval($0) })
    }

    @Test("identical levels and expiration dates preserve the original product order")
    func preservesProductOrderOnTie() {
        let first = candidate("z", groupLevel: 1, expiresIn: 60)
        let second = candidate("a", groupLevel: 1, expiresIn: 60)
        #expect(PurchasesManager.bestActiveSubscription(among: [first, second])?.productID == "z")
    }

    @Test("the highest active tier wins over later expiration")
    func prefersHigherTier() {
        let higher = candidate("pro", groupLevel: 1, expiresIn: -60)
        let lower = candidate("basic", groupLevel: 2, expiresIn: 86_400)

        #expect(PurchasesManager.bestActiveSubscription(among: [higher, lower])?.productID == "pro")
        #expect(PurchasesManager.bestActiveSubscription(among: [lower, higher])?.productID == "pro")
    }

    @Test("a shared higher tier beats a longer personal subscription in the same group")
    func activeSubscriptionFromEntitlements() async {
        let pro = candidate("pro", groupLevel: 1, expiresIn: 60)
        let basic = candidate("basic", groupLevel: 2, expiresIn: 3_600)
        let transactions = [
            StoreTransaction(
                id: 1, productID: "basic", productType: .autoRenewable,
                purchaseDate: now, expirationDate: basic.expirationDate
            ),
            StoreTransaction(
                id: 2, productID: "pro", productType: .autoRenewable,
                purchaseDate: now, expirationDate: pro.expirationDate, ownershipType: .familyShared
            )
        ]
        let manager = PurchasesManager(
            identifiers: ["basic", "pro"],
            finishing: .automatic,
            verifiedEntitlements: { _ in
                AsyncStream { continuation in
                    for transaction in transactions { continuation.yield(transaction) }
                    continuation.finish()
                }
            }
        )
        await manager.applyProductCatalog([basic.product, pro.product])

        let active = await manager.activeSubscription(inGroup: "group.pro")
        #expect(active?.productID == "pro")
        #expect(active?.isPurchased == true)
        #expect(await manager.activeSubscription(inGroup: "other") == nil)
        #expect(await manager.activeSubscriptions().map(\.productID) == ["basic", "pro"])
    }

    @Test("the latest expiration wins among plans of the same tier")
    func prefersLaterExpirationWithinTier() {
        let undated = candidate("pro.undated", groupLevel: 1, expiresIn: nil)
        let monthly = candidate("pro.monthly", groupLevel: 1, expiresIn: 3_600)
        let annual = candidate("pro.annual", groupLevel: 1, expiresIn: 86_400)

        #expect(PurchasesManager.bestActiveSubscription(among: [undated, monthly, annual])?.productID == "pro.annual")
    }

    @Test("any unknown active tier makes the entire selection fall back", arguments: [nil, 0] as [Int?])
    func partiallyKnownTiersFallBack(groupLevel: Int?) {
        let higher = candidate("pro", groupLevel: 1, expiresIn: 60)
        let unknown = candidate("unknown", groupLevel: groupLevel, expiresIn: 3_600)
        let lower = candidate("basic", groupLevel: 2, expiresIn: 86_400)

        for candidates in [[higher, unknown, lower], [unknown, lower, higher], [lower, higher, unknown]] {
            #expect(PurchasesManager.bestActiveSubscription(among: candidates)?.productID == "basic")
        }
    }
}
