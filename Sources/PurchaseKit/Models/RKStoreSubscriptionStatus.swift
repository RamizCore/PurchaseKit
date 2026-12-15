//
//  RKStoreSubscriptionStatus.swift
//  RKPurchaseKit
//
//  Created by Ramiz Kichibekov on 19.10.2026.
//

public import Foundation
import StoreKit

/// The renewal state of one subscription in a group, with what it will do next.
///
/// An entitlement only says "has access right now". A status also says why access ended
/// (billing failure, cancellation, refund), whether it is about to end, and what it renews
/// into — what a paywall, a "your payment failed" banner, or a win-back screen needs.
///
/// Mirrors `Product.SubscriptionInfo.Status`, which cannot be built outside StoreKit.
public struct StoreSubscriptionStatus: Sendable {

    // MARK: Nested types

    /// Where the subscription is in its lifecycle.
    ///
    /// A raw-value struct, the same pattern StoreKit uses, so a state Apple adds later does
    /// not break an exhaustive `switch`. The raw values are StoreKit's integers.
    public struct State: RawRepresentable, Hashable, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// Active and paid up.
        public static let subscribed = State(rawValue: 1)
        /// Ended: cancelled, or billing retry gave up.
        public static let expired = State(rawValue: 2)
        /// Renewal failed and the App Store is retrying the charge. Access is gone unless a
        /// grace period is configured.
        public static let inBillingRetryPeriod = State(rawValue: 3)
        /// Renewal failed but access continues while the App Store retries the charge.
        public static let inGracePeriod = State(rawValue: 4)
        /// Refunded or revoked by the App Store, or withdrawn by Family Sharing.
        public static let revoked = State(rawValue: 5)
    }

    /// Why a subscription expired or will expire.
    ///
    /// A raw-value struct for the same reason as ``State``; the raw values are StoreKit's
    /// integers.
    public struct ExpirationReason: RawRepresentable, Hashable, Sendable {
        public let rawValue: Int

        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// The customer turned auto-renew off.
        public static let autoRenewDisabled = ExpirationReason(rawValue: 1)
        /// The renewal could not be charged.
        public static let billingError = ExpirationReason(rawValue: 2)
        /// The customer did not agree to a price increase.
        public static let didNotConsentToPriceIncrease = ExpirationReason(rawValue: 3)
        /// The product was no longer for sale at renewal time.
        public static let productUnavailable = ExpirationReason(rawValue: 4)
        /// The subscription expired because it was removed from a bundle.
        public static let unbundled = ExpirationReason(rawValue: 6)
    }

    /// How a subscription with a commitment will renew at the end of the commitment.
    public struct CommitmentInfo: Hashable, Sendable {
        /// Product the subscription renews into after the commitment.
        public let autoRenewPreference: String
        /// Billing plan for the next commitment.
        public let renewalBillingPlanType: StoreTransaction.BillingPlanType
        /// When the subscription is due to renew at the end of the commitment.
        public let renewalDate: Date
        /// What the next commitment is due to cost, in the renewal currency.
        public let renewalPrice: Decimal
        /// Whether the subscription renews at the end of the commitment.
        public let willAutoRenew: Bool

        public init(
            autoRenewPreference: String,
            renewalBillingPlanType: StoreTransaction.BillingPlanType,
            renewalDate: Date,
            renewalPrice: Decimal,
            willAutoRenew: Bool
        ) {
            self.autoRenewPreference = autoRenewPreference
            self.renewalBillingPlanType = renewalBillingPlanType
            self.renewalDate = renewalDate
            self.renewalPrice = renewalPrice
            self.willAutoRenew = willAutoRenew
        }
    }

    /// Pricing for the next renewal of a multi-seat subscription.
    public struct MultiSeatInfo: Hashable, Sendable {
        /// The prices and quantities StoreKit reports for the next renewal.
        public let renewalPriceTiers: [StoreTransaction.MultiSeatInfo.PriceTier]

        public init(renewalPriceTiers: [StoreTransaction.MultiSeatInfo.PriceTier]) {
            self.renewalPriceTiers = renewalPriceTiers
        }
    }

    // MARK: Properties
    /// Where the subscription is in its lifecycle.
    public let state: State
    /// The subscription group this status belongs to.
    public let groupID: String
    /// The latest transaction of the subscription.
    public let transaction: StoreTransaction
    /// Whether the subscription is set to renew at the end of the current period.
    ///
    /// `false` while renewal information is missing or failed verification: claiming a
    /// renewal that cannot be confirmed would hide a cancellation.
    public let willAutoRenew: Bool
    /// The product the subscription renews into, which differs from
    /// ``StoreTransaction/productID`` after a scheduled upgrade or downgrade.
    public let autoRenewProductID: String?
    /// When the next renewal is due.
    public let renewalDate: Date?
    /// When the billing grace period ends, if the subscription is in one.
    public let gracePeriodExpirationDate: Date?
    /// Whether the App Store is still trying to charge a failed renewal.
    public let isInBillingRetry: Bool
    /// Why the subscription expired or will expire, if it did or will.
    public let expirationReason: ExpirationReason?
    /// The renewal information as the App Store signed it, for your server to verify.
    ///
    /// `nil` when it failed verification on the device, for the same reason the decoded
    /// renewal fields are then empty.
    public let renewalInfoJWS: String?

    /// The number of seats the subscription is set to renew with. Requires OS 27.3 and its SDK.
    public private(set) var renewalQuantity: Int?
    /// Pricing for a multi-seat renewal. Requires OS 27.3 and its SDK.
    public private(set) var multiSeatInfo: MultiSeatInfo?
    /// How the subscription will be billed on renewal. Available from OS 26.4.
    public private(set) var renewalBillingPlanType: StoreTransaction.BillingPlanType?
    /// Renewal details for the end of the current commitment. Available from OS 26.4.
    public private(set) var commitmentInfo: CommitmentInfo?
    /// Product ID of the bundle this subscription belongs to, if reported. Available from OS 27.
    public private(set) var bundleProductID: String?
    /// Subscription group ID of the bundle, if reported. Available from OS 27.
    public private(set) var bundleSubscriptionGroupID: String?
    /// Original transaction ID of the bundle, if reported. Available from OS 27.
    public private(set) var bundleOriginalTransactionID: String?
    /// Whether StoreKit indicates that the subscription will leave the bundle. Available from OS 27.
    public private(set) var willUnbundle: Bool?
    /// The offer that applies on renewal, if reported.
    public private(set) var offer: StoreTransaction.Offer?
    /// Identifier of the app transaction associated with this renewal, if reported.
    public private(set) var appTransactionID: String?
    /// The price StoreKit reports for the next renewal, in ``currencyCode``.
    public private(set) var renewalPrice: Decimal?
    /// ISO 4217 code of the currency ``renewalPrice`` is in.
    public private(set) var currencyCode: String?

    /// The current transaction's product tier in its group, if known. `1` is the highest tier.
    /// Product metadata is fetched only to compare distinct active products.
    public private(set) var subscriptionGroupLevel: Int?

    /// Whether the customer should have access right now.
    ///
    /// A grace period is active on purpose: the App Store keeps access open while it retries
    /// the charge, and cutting the customer off would undo that.
    public var isActive: Bool {
        state == .subscribed || state == .inGracePeriod
    }

    // MARK: Initial methods

    /// Creates a value that is not backed by StoreKit, for tests, previews and mock
    /// implementations of ``PurchasesProtocol``.
    public init(
        state: State,
        groupID: String,
        transaction: StoreTransaction,
        willAutoRenew: Bool = false,
        autoRenewProductID: String? = nil,
        renewalDate: Date? = nil,
        gracePeriodExpirationDate: Date? = nil,
        isInBillingRetry: Bool = false,
        expirationReason: ExpirationReason? = nil,
        renewalInfoJWS: String? = nil
    ) {
        self.state = state
        self.groupID = groupID
        self.transaction = transaction
        self.willAutoRenew = willAutoRenew
        self.autoRenewProductID = autoRenewProductID
        self.renewalDate = renewalDate
        self.gracePeriodExpirationDate = gracePeriodExpirationDate
        self.isInBillingRetry = isInBillingRetry
        self.expirationReason = expirationReason
        self.renewalInfoJWS = renewalInfoJWS
    }

    /// Reads a StoreKit status.
    ///
    /// Returns `nil` when the transaction fails verification: a status is a claim about
    /// access, and one built on an unverified transaction is a claim nobody signed. Renewal
    /// information is checked separately and, when unverified, contributes nothing rather
    /// than discarding an otherwise valid status.
    init?(_ status: Product.SubscriptionInfo.Status) {
        guard case .verified(let transaction) = status.transaction else {
            return nil
        }

        let renewalInfo: Product.SubscriptionInfo.RenewalInfo?
        if case .verified(let info) = status.renewalInfo {
            renewalInfo = info
        } else {
            renewalInfo = nil
        }

        self.init(
            state: State(rawValue: status.state.rawValue),
            // A status always belongs to an auto-renewable subscription, which always has a
            // group; the empty fallback only keeps the initializer total.
            groupID: transaction.subscriptionGroupID ?? "",
            transaction: StoreTransaction(transaction: transaction, jwsRepresentation: status.transaction.jwsRepresentation),
            willAutoRenew: renewalInfo?.willAutoRenew ?? false,
            autoRenewProductID: renewalInfo?.autoRenewPreference,
            renewalDate: renewalInfo?.renewalDate,
            gracePeriodExpirationDate: renewalInfo?.gracePeriodExpirationDate,
            isInBillingRetry: renewalInfo?.isInBillingRetry ?? false,
            expirationReason: renewalInfo?.expirationReason.map { ExpirationReason(rawValue: $0.rawValue) },
            renewalInfoJWS: renewalInfo == nil ? nil : status.renewalInfo.jwsRepresentation
        )

        guard let renewalInfo else { return }

        offer = renewalInfo.offer.map { offer in
            StoreTransaction.Offer(
                id: offer.id,
                type: SubscriptionOffer.OfferType(transactionRawValue: offer.type.rawValue),
                paymentMode: offer.paymentMode.map { SubscriptionOffer.PaymentMode(transactionRawValue: $0.rawValue) }
            ).withPeriod(offer.period.flatMap(StoreSubscriptionPeriod.init))
        }
        appTransactionID = renewalInfo.appTransactionID
        renewalPrice = renewalInfo.renewalPrice
        currencyCode = renewalInfo.currency?.identifier

        if #available(iOS 26.4, macOS 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *) {
            renewalBillingPlanType = renewalInfo.renewalBillingPlanType.map {
                StoreTransaction.BillingPlanType(rawValue: $0.rawValue)
            }
            commitmentInfo = renewalInfo.commitmentInfo.map { info in
                CommitmentInfo(
                    autoRenewPreference: info.autoRenewPreference,
                    renewalBillingPlanType: StoreTransaction.BillingPlanType(rawValue: info.renewalBillingPlanType.rawValue),
                    renewalDate: info.renewalDate,
                    renewalPrice: info.renewalPrice,
                    willAutoRenew: info.willAutoRenew
                )
            }
        }

        #if canImport(StoreKit, _version: 816.2.14)
        if #available(iOS 27.0, macOS 27.0, tvOS 27.0, watchOS 27.0, visionOS 27.0, *) {
            bundleProductID = renewalInfo.bundleProductID
            bundleSubscriptionGroupID = renewalInfo.bundleSubscriptionGroupID
            bundleOriginalTransactionID = renewalInfo.bundleOriginalTransactionID
            willUnbundle = renewalInfo.willUnbundle
        }

        if #available(iOS 27.3, macOS 27.3, tvOS 27.3, watchOS 27.3, visionOS 27.3, *) {
            renewalQuantity = renewalInfo.renewalQuantity
            multiSeatInfo = renewalInfo.multiSeatInfo.map { info in
                MultiSeatInfo(renewalPriceTiers: info.renewalPriceTiers.map {
                    StoreTransaction.MultiSeatInfo.PriceTier(price: $0.price, quantity: $0.quantity)
                })
            }
        }
        #endif
    }

    /// Returns a copy with the current product's service level for a test or preview.
    /// Level 1 is the highest. A missing or nonpositive value means unknown.
    public func withSubscriptionGroupLevel(_ level: Int?) -> StoreSubscriptionStatus {
        var status = self
        status.subscriptionGroupLevel = level.flatMap { $0 > 0 ? $0 : nil }
        return status
    }

    /// Returns a copy with the supplied seat quantity for a test or preview.
    public func withRenewalQuantity(_ value: Int?) -> Self {
        var status = self
        status.renewalQuantity = value
        return status
    }

    /// Returns a copy with the supplied multi-seat renewal pricing for a test or preview.
    public func withMultiSeatInfo(_ value: MultiSeatInfo?) -> Self {
        var status = self
        status.multiSeatInfo = value
        return status
    }

    /// Returns a copy with the supplied renewal billing plan for a test or preview.
    public func withRenewalBillingPlanType(_ value: StoreTransaction.BillingPlanType?) -> Self {
        var status = self
        status.renewalBillingPlanType = value
        return status
    }

    /// Returns a copy with the supplied commitment renewal details for a test or preview.
    public func withCommitmentInfo(_ value: CommitmentInfo?) -> Self {
        var status = self
        status.commitmentInfo = value
        return status
    }

    /// Returns a copy with the supplied bundle product ID for a test or preview.
    public func withBundleProductID(_ value: String?) -> Self {
        var status = self
        status.bundleProductID = value
        return status
    }

    /// Returns a copy with the supplied bundle subscription group ID for a test or preview.
    public func withBundleSubscriptionGroupID(_ value: String?) -> Self {
        var status = self
        status.bundleSubscriptionGroupID = value
        return status
    }

    /// Returns a copy with the supplied original bundle transaction ID for a test or preview.
    public func withBundleOriginalTransactionID(_ value: String?) -> Self {
        var status = self
        status.bundleOriginalTransactionID = value
        return status
    }

    /// Returns a copy with the supplied unbundling flag for a test or preview.
    public func withWillUnbundle(_ value: Bool?) -> Self {
        var status = self
        status.willUnbundle = value
        return status
    }

    /// Returns a copy with the supplied renewal offer for a test or preview.
    public func withOffer(_ value: StoreTransaction.Offer?) -> Self {
        var status = self
        status.offer = value
        return status
    }

    /// Returns a copy with the supplied app transaction ID for a test or preview.
    public func withAppTransactionID(_ value: String?) -> Self {
        var status = self
        status.appTransactionID = value
        return status
    }

    /// Returns a copy with the supplied renewal price for a test or preview.
    public func withRenewalPrice(_ value: Decimal?) -> Self {
        var status = self
        status.renewalPrice = value
        return status
    }

    /// Returns a copy with the supplied renewal currency code for a test or preview.
    public func withCurrencyCode(_ value: String?) -> Self {
        var status = self
        status.currencyCode = value
        return status
    }

    // MARK: Internal methods

    /// Picks the status that best describes the customer's access to a group.
    ///
    /// Active statuses grant access at their configured tier, including billing grace periods
    /// and Family Sharing. Within the top tier, or when any active tier is unknown, prefer
    /// subscribed, then grace period. With no access, prefer billing retry, expired, then
    /// revoked. Within the same state, prefer the later expiration date.
    static func best(of statuses: [StoreSubscriptionStatus]) -> StoreSubscriptionStatus? {
        let active = statuses.filter(\.isActive)
        let candidates = active.isEmpty
            ? statuses
            : StoreProduct.highestTierCandidates(in: active, groupLevel: \.subscriptionGroupLevel)

        return candidates.max { lhs, rhs in
            let lhsRank = lhs.accessRank
            let rhsRank = rhs.accessRank
            guard lhsRank == rhsRank else {
                return lhsRank < rhsRank
            }

            let lhsExpiration = lhs.transaction.expirationDate ?? .distantPast
            let rhsExpiration = rhs.transaction.expirationDate ?? .distantPast
            return lhsExpiration < rhsExpiration
        }
    }

    /// Higher means more access. An unknown state ranks below everything known, so a value
    /// this build cannot interpret never displaces one it can.
    private var accessRank: Int {
        switch state {
        case .subscribed: 5
        case .inGracePeriod: 4
        case .inBillingRetryPeriod: 3
        case .expired: 2
        case .revoked: 1
        default: 0
        }
    }
}
