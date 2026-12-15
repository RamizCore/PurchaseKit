//
//  RKPurchasesManager+Subscriptions.swift
//  RKPurchaseKit
//
//  Created by Ramiz Kichibekov on 19.10.2026.
//

import Foundation
import StoreKit

/// Active subscriptions, renewal status and introductory-offer eligibility.
extension PurchasesManager {

    // MARK: Public methods

    /// Returns all active auto-renewable subscriptions mapped to ``StoreProduct``.
    ///
    /// "Auto-renewable" is ``ProductType/isAutoRenewableSubscription``, so subscription
    /// bundles and suites count; comparing against ``ProductType/autoRenewable`` alone made a
    /// bundle subscriber look unsubscribed. Products not cached yet are fetched from StoreKit,
    /// all in one request, and cached.
    public func activeSubscriptions() async -> [StoreProduct] {
        await entitledSubscriptionProducts().map(\.product)
    }
    /// Returns the best active subscription for the given subscription group.
    ///
    /// If multiple entitlements from the same group are present, the highest service tier
    /// wins. The latest expiration wins among equal tiers or when any active tier is unknown.
    /// Bundles and suites count, as in ``activeSubscriptions()``.
    /// - Parameter groupID: Subscription group identifier as configured in App Store Connect.
    public func activeSubscription(inGroup groupID: String) async -> StoreProduct? {
        let candidates: [(product: StoreProduct, expirationDate: Date?)] =
            await entitledSubscriptionProducts().compactMap { product, transaction in
                guard product.subscriptionGroupID == groupID else { return nil }
                return (product, transaction.expirationDate)
            }

        return Self.bestActiveSubscription(among: candidates)
    }
    /// Returns every renewal status StoreKit holds for a subscription group.
    ///
    /// Statuses whose transaction fails verification are left out; renewal information that
    /// fails verification only empties the renewal fields. See
    /// ``StoreSubscriptionStatus`` for the rules.
    ///
    /// - Parameter groupID: Subscription group identifier as configured in App Store Connect.
    /// - Throws: ``PurchasesError``; StoreKit's own errors are translated into its codes.
    public nonisolated func subscriptionStatuses(inGroup groupID: String) async throws -> [StoreSubscriptionStatus] {
        do {
            let statuses = try await Product.SubscriptionInfo.status(for: groupID)
                .compactMap(StoreSubscriptionStatus.init)
            return await enrichSubscriptionStatuses(statuses)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }
    /// Returns whether the customer may still redeem an introductory offer in the group.
    ///
    /// Asked of StoreKit every time rather than cached: redeeming an offer on another device
    /// ends eligibility here too, and a stale `true` would advertise a trial the purchase
    /// sheet then refuses.
    ///
    /// - Parameter groupID: Subscription group identifier as configured in App Store Connect.
    public nonisolated func isEligibleForIntroOffer(inGroup groupID: String) async -> Bool {
        await Product.SubscriptionInfo.isEligibleForIntroOffer(for: groupID)
    }

    // MARK: Internal and private methods

    static func bestActiveSubscription(
        among candidates: [(product: StoreProduct, expirationDate: Date?)]
    ) -> StoreProduct? {
        StoreProduct.highestTierCandidates(in: candidates, groupLevel: \.product.subscriptionGroupLevel).max { lhs, rhs in
            switch (lhs.expirationDate, rhs.expirationDate) {
            case let (left?, right?): return left < right
            case (.none, .some): return true
            default: return false
            }
        }?.product
    }

    /// Adds the current transaction's tier when available. Fetch product metadata only when
    /// distinct active products compete, without changing the configured product catalogue.
    func enrichSubscriptionStatuses(_ statuses: [StoreSubscriptionStatus]) async -> [StoreSubscriptionStatus] {
        var groupLevels: [String: Int] = [:]
        for id in statuses.lazy.map(\.transaction.productID) {
            groupLevels[id] = productsCache[id]?.subscriptionGroupLevel
        }

        let activeProductIDs = Set(statuses.lazy.filter(\.isActive).map(\.transaction.productID))
        let missing = activeProductIDs.subtracting(groupLevels.keys)
        if activeProductIDs.count > 1, !missing.isEmpty,
           let products = try? await Product.products(for: missing) {
            for product in products {
                groupLevels[product.id] = StoreProduct.subscriptionGroupLevel(for: product)
            }
        }

        return statuses.map { status in
            guard let level = groupLevels[status.transaction.productID] else { return status }
            return status.withSubscriptionGroupLevel(level)
        }
    }

    /// The current, unrevoked auto-renewable entitlements paired with their products, in StoreKit's order.
    ///
    /// Shared by the two active-subscription queries so they read entitlements the same way.
    /// Products the cache does not hold are fetched in one request and cached as purchased -
    /// each has an entitlement this very moment. One that StoreKit does not return is left
    /// out rather than guessed at.
    private func entitledSubscriptionProducts() async -> [(product: StoreProduct, transaction: StoreTransaction)] {
        var transactions: [StoreTransaction] = []
        for await transaction in verifiedEntitlements(nil) {
            guard transaction.productType.isAutoRenewableSubscription, grantsEntitlement(transaction)
            else { continue }

            transactions.append(transaction)
        }
        await cacheMissingProducts(Set(transactions.map(\.productID)), purchased: true)

        return transactions.compactMap { transaction in
            productsCache[transaction.productID].map { (product: $0.setPurchasingFlag(true), transaction: transaction) }
        }
    }
}
