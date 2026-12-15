import Foundation
import StoreKit
import Testing
@testable import RKPurchaseKit

@Suite("Purchase plan options", .timeLimit(.minutes(1)))
struct PurchasePlanOptionsTests {
    private let monthly = StorePricingTerms(
        billingPlanType: .monthly,
        pricingModel: .singlePrice(
            billingInfo: .init(price: 5, displayPrice: "$5", period: .init(value: 1, unit: .month)),
            commitmentInfo: .init(price: 60, displayPrice: "$60", period: .init(value: 1, unit: .year))
        ),
        subscriptionOffers: [
            .init(id: "monthly.promo", type: .promotional, paymentMode: .payAsYouGo, price: 3,
                  displayPrice: "$3", period: .init(value: 1, unit: .month), periodCount: 2)
        ]
    )
    private let group = StorePricingTerms(
        billingPlanType: .upFront,
        pricingModel: .seatBased([
            .init(minimumSeats: 1, maximumSeats: nil, billingInfo: .init(
                price: 40, displayPrice: "$40", period: .init(value: 1, unit: .year)
            ))
        ])
    )
    private let individual = StorePricingTerms(
        billingPlanType: .upFront,
        pricingModel: .singlePrice(
            billingInfo: .init(price: 50, displayPrice: "$50", period: .init(value: 1, unit: .year)),
            commitmentInfo: .init(price: 50, displayPrice: "$50", period: .init(value: 1, unit: .year))
        )
    )

    @Test("legacy initializer references and the new convenience forms")
    func initializerReferences() {
        let original = PurchaseOptions.init(
            appAccountToken:quantity:promotionalOffer:winBackOfferID:introductoryOfferEligibilityJWS:simulatesAskToBuyInSandbox:
        )
        let inferred = PurchaseOptions.init
        let plain = original(nil, 1, nil, nil, nil, false)
        #expect(plain == .none)
        #expect(inferred(nil, 1, nil, nil, nil, false) == plain)
        #expect(plain.seats == nil)
        #expect(plain.billingPlanType == nil)
        #expect(!plain.suppressMultiSeatInvitationSheet)
        #expect(PurchaseOptions(seats: 5).seats == 5)

        let token = UUID()
        var groupOptions = PurchaseOptions(appAccountToken: token, seats: 5)
        groupOptions.seats = 6
        groupOptions.billingPlanType = .upFront
        groupOptions.suppressMultiSeatInvitationSheet = true
        #expect(groupOptions.appAccountToken == token)
        #expect(groupOptions.seats == 6)
        #expect(groupOptions.suppressMultiSeatInvitationSheet)
        #expect(groupOptions != PurchaseOptions(appAccountToken: token))
    }

    @available(iOS 26.4, macOS 26.4, macCatalyst 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)
    @Test("a monthly plan and its promotional offer both reach StoreKit")
    func monthlyPlanWithPromo() throws {
        let offer = PurchaseOptions.PromotionalOffer(offerID: "monthly.promo", compactJWS: "plan.jws.signature")
        var options = PurchaseOptions(promotionalOffer: offer)
        options.billingPlanType = .monthly

        let translated = try options.storeKitOptions(pricingTerms: [individual, monthly], supportsMultiSeatPurchase: nil) { _ in [] }

        var expected: Set<Product.PurchaseOption> = [.billingPlanType(.monthly)]
        expected.formUnion(Product.PurchaseOption.promotionalOffer(offer.offerID, compactJWS: offer.compactJWS))
        #expect(translated == expected)
    }

    @available(iOS 26.4, macOS 26.4, macCatalyst 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)
    @Test("plan availability and promotional offers are checked for the requested purchase")
    func rejectsUnavailablePlanAndOffer() {
        var options = PurchaseOptions()
        options.billingPlanType = .monthly
        #expect(throws: PurchasesError(.billingPlanUnavailable)) {
            try options.storeKitOptions(pricingTerms: [individual], supportsMultiSeatPurchase: nil) { _ in [] }
        }

        options.billingPlanType = .upFront
        options.promotionalOffer = .init(offerID: "monthly.promo", compactJWS: "plan.jws.signature")
        #expect(throws: PurchasesError(.invalidOffer, offerID: "monthly.promo")) {
            try options.storeKitOptions(pricingTerms: [individual, monthly], supportsMultiSeatPurchase: nil) { _ in [] }
        }
    }

    @available(iOS 26.4, macOS 26.4, macCatalyst 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)
    @Test("a plan-specific win-back identifier is resolved only against the selected plan")
    func scopesWinBackLookupToSelectedPlan() {
        var options = PurchaseOptions(winBackOfferID: "upfront.winback")
        options.billingPlanType = .upFront

        #expect(throws: PurchasesError(.offerNotFound, offerID: "upfront.winback")) {
            try options.storeKitOptions(pricingTerms: [group, monthly, individual], supportsMultiSeatPurchase: nil) { index in
                #expect(index == 2)
                return []
            }
        }
    }

    @available(iOS 26.4, macOS 26.4, macCatalyst 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)
    @Test("missing multi-seat support metadata cannot silently switch to an individual purchase")
    func requiresMultiSeatAvailability() {
        var suppressesSheet = PurchaseOptions()
        suppressesSheet.suppressMultiSeatInvitationSheet = true

        for options in [PurchaseOptions(seats: 5), suppressesSheet] {
            #expect(throws: PurchasesError(.unsupported)) {
                try options.storeKitOptions(pricingTerms: [group], supportsMultiSeatPurchase: nil) { _ in [] }
            }
        }
    }

    #if canImport(StoreKit, _version: 816.2.14) && (os(iOS) || os(macOS))
    @available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *)
    @Test("seat boundaries, an explicit up-front plan and sheet suppression reach StoreKit", arguments: [1, 100])
    func translatesSeats(seats: Int) throws {
        let token = UUID()
        var options = PurchaseOptions(appAccountToken: token, seats: seats)
        options.billingPlanType = .upFront
        options.suppressMultiSeatInvitationSheet = true

        let translated = try options.storeKitOptions(pricingTerms: [individual, group], supportsMultiSeatPurchase: true) { index in
            #expect(index == 1)
            return []
        }

        #expect(translated == [.appAccountToken(token), .seats(seats), .billingPlanType(.upFront), .multiSeatInvitationSheetSuppressed(true)])

        let seatsOnly = try PurchaseOptions(seats: seats).storeKitOptions(
            pricingTerms: [individual, group], supportsMultiSeatPurchase: true
        ) { _ in [] }
        #expect(seatsOnly == [.seats(seats)])
    }

    @available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *)
    @Test("seat counts outside 1 through 100 fail", arguments: [Int.min, 0, 101, Int.max])
    func rejectsOutOfBoundsSeats(seats: Int) {
        #expect(throws: PurchasesError(.invalidQuantity)) {
            try PurchaseOptions(seats: seats).storeKitOptions(pricingTerms: [group], supportsMultiSeatPurchase: true) { _ in [] }
        }
    }

    @available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *)
    @Test("seats cannot be bought with a unit quantity or on a monthly plan")
    func rejectsSeatConflicts() {
        var hasQuantity = PurchaseOptions(seats: 5)
        hasQuantity.quantity = 3
        var hasMonthlyPlan = PurchaseOptions(seats: 5)
        hasMonthlyPlan.billingPlanType = .monthly
        var suppressesWithoutSeats = PurchaseOptions()
        suppressesWithoutSeats.suppressMultiSeatInvitationSheet = true

        for options in [hasQuantity, hasMonthlyPlan, suppressesWithoutSeats] {
            #expect(throws: PurchasesError(.invalidPurchaseOptions)) {
                try options.storeKitOptions(pricingTerms: [monthly, group], supportsMultiSeatPurchase: true) { _ in [] }
            }
        }
    }

    @available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *)
    @Test("an individual up-front plan cannot substitute for seat-based pricing")
    func rejectsMissingSeatBasedPlan() {
        let options = PurchaseOptions(seats: 5)
        #expect(throws: PurchasesError(.billingPlanUnavailable)) {
            try options.storeKitOptions(pricingTerms: [individual], supportsMultiSeatPurchase: true) { _ in [] }
        }
        #expect(throws: PurchasesError(.multiSeatPurchaseDisabled)) {
            try options.storeKitOptions(pricingTerms: [group], supportsMultiSeatPurchase: false) { _ in [] }
        }
    }
    #endif

    #if canImport(StoreKit, _version: 816.2.14)
    @available(iOS 27.3, macOS 27.3, macCatalyst 27.3, tvOS 27.3, watchOS 27.3, visionOS 27.3, *)
    @Test("StoreKit seat reduction and disabled purchasing are distinct failures")
    func mapsStoreKitMultiSeatErrors() {
        let disabled = Product.PurchaseError.multiSeatPurchaseDisabled
        let reduction = Product.PurchaseError.seatReductionNotAllowed
        #expect(PurchasesError.mapping(disabled) == PurchasesError(.multiSeatPurchaseDisabled, underlyingError: disabled))
        #expect(PurchasesError.mapping(reduction) == PurchasesError(.seatReductionNotAllowed, underlyingError: reduction))
    }
    #endif
}
