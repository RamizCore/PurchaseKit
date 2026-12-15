import Foundation

extension StoreTransaction {
    /// Whether this transaction represents seats paid for by the current customer.
    /// An invited member has an individual grant and cannot manage the group.
    public var isGroupPurchase: Bool {
        ownershipType == .purchased && productType.isAutoRenewableSubscription && multiSeatInfo != nil
    }

    /// Paid seats in this transaction's billing period, including mid-period additions.
    ///
    /// Pass the complete result of ``PurchasesManager/currentEntitlements(for:)``.
    /// An expired period can still authorize access in billing grace, so current access
    /// comes from StoreKit. The expiration date identifies the period within that grant.
    /// Returns `nil` for an individual grant, missing period or invalid seat data.
    /// A scheduled reduction is reported separately by ``StoreSubscriptionStatus/renewalQuantity``.
    public func activeSeatCount(in currentEntitlements: [StoreTransaction]) -> Int? {
        guard isGroupPurchase, expirationDate != nil else { return nil }
        let charges = Self.uniqueGrants(currentEntitlements.filter { sharesGroupPeriod(with: $0) })
        guard !charges.isEmpty else { return nil }
        var total = 0
        for charge in charges {
            let revoked = charge.multiSeatInfo?.revokedSeatQuantity ?? 0
            guard charge.purchasedQuantity > 0, revoked >= 0, revoked <= charge.purchasedQuantity else { return nil }
            let (sum, overflow) = total.addingReportingOverflow(charge.purchasedQuantity - revoked)
            guard !overflow else { return nil }
            total = sum
        }
        return total
    }

    func sharesGroupPeriod(with other: StoreTransaction) -> Bool {
        isGroupPurchase && other.isGroupPurchase && originalID == other.originalID &&
            environment == other.environment && productID == other.productID &&
            expirationDate != nil && expirationDate == other.expirationDate
    }

    /// A refund can update an existing ID. Keep the most restrictive copy so a
    /// stale delivery cannot restore refunded seats or reactivate a revoked charge.
    static func uniqueGrants(_ transactions: [StoreTransaction]) -> [StoreTransaction] {
        var byID: [UInt64: StoreTransaction] = [:]
        for item in transactions {
            if let prior = byID[item.id] {
                if prior.revocationDate != nil || prior.isUpgraded { continue }
                if item.revocationDate == nil && !item.isUpgraded &&
                    (prior.multiSeatInfo?.revokedSeatQuantity ?? 0) >= (item.multiSeatInfo?.revokedSeatQuantity ?? 0) {
                    continue
                }
            }
            byID[item.id] = item
        }
        return byID.values.filter { $0.revocationDate == nil && !$0.isUpgraded }.sorted { $0.id < $1.id }
    }
}
