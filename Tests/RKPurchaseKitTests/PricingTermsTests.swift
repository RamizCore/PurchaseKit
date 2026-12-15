import Foundation
import Testing
@testable import RKPurchaseKit

@Suite("Subscription pricing terms", .timeLimit(.minutes(1)))
struct PricingTermsTests {
    let month = StoreSubscriptionPeriod(value: 1, unit: .month)
    private var product: StoreProduct {
        StoreProduct(
            productID: "team", type: .autoRenewable, displayName: "Team", description: "",
            price: 10, displayPrice: "$10.00", currencyCode: "USD"
        )
    }

    private func tier(_ minimum: Int, _ maximum: Int?, _ price: Decimal) -> StorePricingTerms.PriceTier {
        .init(
            minimumSeats: minimum, maximumSeats: maximum,
            billingInfo: .init(price: price, displayPrice: price.description, period: month)
        )
    }

    private func group(_ tiers: [StorePricingTerms.PriceTier]) -> StorePricingTerms {
        StorePricingTerms(billingPlanType: .upFront, pricingModel: .seatBased(tiers))
    }

    @Test("Seat prices accumulate across inclusive tier boundaries")
    func calculatesGraduatedPrice() {
        let terms = group([tier(4, nil, 8), tier(1, 3, 10)])
        #expect(terms.totalPrice(forSeats: 1) == 10)
        #expect(terms.totalPrice(forSeats: 3) == 30)
        #expect(terms.totalPrice(forSeats: 4) == 38)
        #expect(terms.totalPrice(forSeats: 5) == 46)
        let fractional = group([tier(1, 5, 9.99), tier(6, 10, 7.99)])
        #expect(fractional.totalPrice(forSeats: 8) == 73.92)
        #expect(fractional.totalPrice(forSeats: 11) == nil)
    }

    @Test("No subtotal escapes for invalid or uncovered seat ranges")
    func validatesRanges() {
        let invalid = [
            group([]), group([tier(2, nil, 1)]),
            group([tier(1, 2, 10), tier(4, nil, 8)]),
            group([tier(1, 3, 10), tier(3, nil, 8)]),
            group([tier(1, 0, 10)]), group([tier(1, nil, -1)]),
            group([tier(1, nil, 10), tier(4, nil, 8)]),
            group([tier(1, nil, .nan)]), group([tier(1, 3, 10)])
        ]
        for terms in invalid {
            #expect(terms.totalPrice(forSeats: 5) == nil)
        }
        let valid = group([tier(1, nil, 1)])
        #expect(valid.totalPrice(forSeats: .min) == nil)
        #expect(valid.totalPrice(forSeats: 0) == nil)
        #expect(valid.totalPrice(forSeats: .max) == Decimal(Int.max))
        #expect(group([tier(1, nil, .greatestFiniteMagnitude)]).totalPrice(forSeats: 10) == nil)
    }

    @Test("Only prices for the same known billing period can be added")
    func validatesPeriods() {
        let periods: [StoreSubscriptionPeriod?] = [nil, .init(value: 0, unit: .month), .init(value: 1, unit: .year)]
        for period in periods {
            let other = StorePricingTerms.PriceTier(
                minimumSeats: 2, maximumSeats: nil,
                billingInfo: .init(price: 9, displayPrice: "$9", period: period)
            )
            #expect(group([tier(1, 1, 10), other]).totalPrice(forSeats: 2) == nil)
        }
    }

    @Test("Quotes require reported support and an unambiguous up-front seat plan")
    func selectsGroupPricing() {
        let seats = group([tier(1, nil, 10)])
        let unknown = StorePricingTerms(billingPlanType: .upFront, pricingModel: .unknown)
        let futurePlan = StorePricingTerms(billingPlanType: .init(rawValue: "future"), pricingModel: seats.pricingModel)
        #expect(unknown.totalPrice(forSeats: 3) == nil)
        #expect(futurePlan.totalPrice(forSeats: 3) == nil)

        let catalog = product.withPricingTerms([seats])
        #expect(catalog.supportsMultiSeatPurchase == nil)
        #expect(catalog.totalPrice(forSeats: 3) == nil)
        #expect(catalog.withMultiSeatPurchaseSupport(false).totalPrice(forSeats: 3) == nil)
        let supported = catalog.withMultiSeatPurchaseSupport(true)
        #expect(supported.totalPrice(forSeats: 3) == 30)
        #expect(supported.withPricingTerms([unknown]).totalPrice(forSeats: 3) == nil)
        #expect(supported.withPricingTerms([seats, seats]).totalPrice(forSeats: 3) == nil)
    }

    @Test("Commitment totals and plan-specific offers survive product copies")
    func preservesPlanAndBundleDetails() {
        let offer = SubscriptionOffer(
            id: "monthly.promo", type: .promotional, paymentMode: .payAsYouGo,
            price: 4, displayPrice: "$4", period: month, periodCount: 3
        )
        let billing = StorePricingTerms.BillingInfo(price: 6, displayPrice: "$6", period: month)
        let commitment = StorePricingTerms.CommitmentInfo(
            price: 72, displayPrice: "$72", period: .init(value: 1, unit: .year)
        )
        let plan = StorePricingTerms(
            billingPlanType: .monthly, pricingModel: .singlePrice(billingInfo: billing, commitmentInfo: commitment),
            subscriptionOffers: [offer]
        )
        let component = StoreBundledSubscription(
            id: "pro", displayName: "Pro", description: "Full access", price: 8, displayPrice: "$8",
            isFamilyShareable: true, subscriptionGroupID: "pro-group", subscriptionGroupLevel: 2,
            subscriptionGroupDisplayName: "Professional"
        )
        let fixture = product.withPricingTerms([plan]).withBundledSubscriptions([component])
        let purchased = fixture.setPurchasingFlag(true)
        #expect(purchased.pricingTerms == [plan])
        #expect(purchased.pricingTerms.first?.subscriptionOffers == [offer])
        #expect(purchased.promotionalOffers.isEmpty)
        #expect(purchased.bundledSubscriptions == [component])
        #expect(product.pricingTerms.isEmpty)
        #expect(product.bundledSubscriptions.isEmpty)
        #expect(plan.totalPrice(forSeats: 1) == nil)
    }
}
