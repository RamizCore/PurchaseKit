public import Foundation
import StoreKit

/// The billing plan, prices and offers the App Store provides together for a subscription.
public struct StorePricingTerms: Hashable, Sendable {
    /// A charge for one billing period, in the product's currency.
    public struct BillingInfo: Hashable, Sendable {
        public let price: Decimal
        public let displayPrice: String
        /// The length of one billing period. An unfamiliar StoreKit unit yields `nil`.
        public let period: StoreSubscriptionPeriod?

        public init(price: Decimal, displayPrice: String, period: StoreSubscriptionPeriod?) {
            self.price = price
            self.displayPrice = displayPrice
            self.period = period
        }
    }

    /// The total price and duration of the commitment for an individual plan.
    public struct CommitmentInfo: Hashable, Sendable {
        public let price: Decimal
        public let displayPrice: String
        public let period: StoreSubscriptionPeriod?

        public init(price: Decimal, displayPrice: String, period: StoreSubscriptionPeriod?) {
            self.price = price
            self.displayPrice = displayPrice
            self.period = period
        }
    }

    /// A range of seat numbers sharing the same per-seat charge for one billing period.
    public struct PriceTier: Hashable, Sendable {
        public let minimumSeats: Int
        /// The last seat in this tier, inclusive. An open-ended tier has no maximum.
        public let maximumSeats: Int?
        public let billingInfo: BillingInfo

        public init(minimumSeats: Int, maximumSeats: Int?, billingInfo: BillingInfo) {
            self.minimumSeats = minimumSeats
            self.maximumSeats = maximumSeats
            self.billingInfo = billingInfo
        }
    }

    public enum PricingModel: Hashable, Sendable {
        case singlePrice(billingInfo: BillingInfo, commitmentInfo: CommitmentInfo)
        case seatBased([PriceTier])
        /// A model introduced by a newer version of StoreKit.
        case unknown
    }

    public let billingPlanType: StoreTransaction.BillingPlanType
    public let pricingModel: PricingModel
    /// Offers configured specifically for this plan.
    public let subscriptionOffers: [SubscriptionOffer]

    public init(
        billingPlanType: StoreTransaction.BillingPlanType,
        pricingModel: PricingModel,
        subscriptionOffers: [SubscriptionOffer] = []
    ) {
        self.billingPlanType = billingPlanType
        self.pricingModel = pricingModel
        self.subscriptionOffers = subscriptionOffers
    }

    /// The regular price for all requested seats over a full billing period.
    ///
    /// StoreKit determines the prorated charge when a purchaser adds seats mid-period.
    /// Returns `nil` for an unsupported plan, incomplete tiers or an unrepresentable total.
    public func totalPrice(forSeats seats: Int) -> Decimal? {
        guard seats > 0, billingPlanType == .upFront, case .seatBased(let tiers) = pricingModel,
              let period = tiers.first?.billingInfo.period, period.value > 0 else { return nil }

        var previousMaximum = 0
        var total = Decimal.zero
        for tier in tiers.sorted(by: { $0.minimumSeats < $1.minimumSeats }) {
            let maximum = tier.maximumSeats ?? Int.max
            guard previousMaximum < Int.max, tier.minimumSeats == previousMaximum + 1,
                  maximum >= tier.minimumSeats, tier.billingInfo.period == period,
                  !tier.billingInfo.price.isNaN, tier.billingInfo.price >= 0 else { return nil }

            if tier.minimumSeats <= seats {
                var count = Decimal(min(maximum, seats) - tier.minimumSeats + 1)
                var price = tier.billingInfo.price
                var subtotal = Decimal.zero
                var sum = Decimal.zero
                guard NSDecimalMultiply(&subtotal, &price, &count, .plain) == .noError,
                      NSDecimalAdd(&sum, &total, &subtotal, .plain) == .noError else { return nil }
                total = sum
            }
            previousMaximum = maximum
        }
        return previousMaximum >= seats ? total : nil
    }
}

@available(iOS 26.4, macOS 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)
extension StorePricingTerms {
    init(_ terms: Product.SubscriptionInfo.PricingTerms) {
        billingPlanType = .init(rawValue: terms.billingPlanType.rawValue)
        subscriptionOffers = terms.subscriptionOffers.compactMap(SubscriptionOffer.init)
        #if canImport(StoreKit, _version: 816.2.14)
        if #available(iOS 27.3, macOS 27.3, tvOS 27.3, watchOS 27.3, visionOS 27.3, *) {
            switch terms.pricingModel {
            case .singlePrice(let single):
                pricingModel = .singlePrice(
                    billingInfo: BillingInfo(single.billingInfo),
                    commitmentInfo: CommitmentInfo(single.commitmentInfo)
                )
            case .seatBased(let pricing):
                pricingModel = .seatBased(pricing.priceTiers.map { tier in
                    PriceTier(
                        minimumSeats: tier.minimumSeats, maximumSeats: tier.maximumSeats,
                        billingInfo: BillingInfo(tier.billingInfo)
                    )
                })
            @unknown default:
                pricingModel = .unknown
            }
            return
        }
        #endif
        pricingModel = .singlePrice(
            billingInfo: BillingInfo(
                price: terms.billingPrice, displayPrice: terms.billingDisplayPrice,
                period: StoreSubscriptionPeriod(terms.billingPeriod)
            ),
            commitmentInfo: CommitmentInfo(terms.commitmentInfo)
        )
    }
}

@available(iOS 26.4, macOS 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)
private extension StorePricingTerms.CommitmentInfo {
    init(_ commitment: Product.SubscriptionInfo.CommitmentInfo) {
        self.init(price: commitment.price, displayPrice: commitment.displayPrice, period: StoreSubscriptionPeriod(commitment.period))
    }
}

#if canImport(StoreKit, _version: 816.2.14)
@available(iOS 27.3, macOS 27.3, tvOS 27.3, watchOS 27.3, visionOS 27.3, *)
private extension StorePricingTerms.BillingInfo {
    init(_ billing: Product.SubscriptionInfo.BillingInfo) {
        self.init(price: billing.price, displayPrice: billing.displayPrice, period: StoreSubscriptionPeriod(billing.period))
    }
}
#endif
