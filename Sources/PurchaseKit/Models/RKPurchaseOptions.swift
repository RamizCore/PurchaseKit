//
//  RKPurchaseOptions.swift
//  RKPurchaseKit
//
//  Created by Ramiz Kichibekov on 19.10.2026.
//

public import Foundation
import StoreKit

/// Everything a purchase can carry besides the product: an account token, a quantity, an
/// offer, and sandbox switches.
///
/// One value instead of a growing list of `purchase` overloads, so a new option is a new
/// defaulted property rather than another protocol requirement every mock has to implement.
/// Pass ``none`` for a plain purchase.
public struct PurchaseOptions: Sendable, Equatable {

    /// A promotional offer signed by your server.
    ///
    /// The signature is a compact JWS your server creates with its In-App Purchase key. The
    /// key must never ship in the app, which is why the kit takes the finished signature
    /// rather than the parts to make one.
    public struct PromotionalOffer: Sendable, Hashable {
        /// The promotional offer identifier from App Store Connect.
        public var offerID: String
        /// The compact JWS your server signed for this offer.
        public var compactJWS: String

        public init(offerID: String, compactJWS: String) {
            self.offerID = offerID
            self.compactJWS = compactJWS
        }
    }

    // MARK: Properties
    /// A UUID that ties the purchase to an account on your server.
    ///
    /// The App Store stores it in the signed transaction, so a server can credit the right
    /// account from the JWS alone.
    public var appAccountToken: UUID?
    /// How many units to buy for a consumable or non-renewing subscription.
    public var quantity: Int
    /// A server-signed promotional offer to apply.
    public var promotionalOffer: PromotionalOffer?
    /// The identifier of a win-back offer for the selected plan or the default purchase.
    ///
    /// The purchase throws ``PurchasesError/Code/offerNotFound`` if the offer is unavailable
    /// for the requested purchase.
    public var winBackOfferID: String?
    /// A compact JWS from your server that overrides the App Store's own introductory offer
    /// eligibility decision for this purchase.
    public var introductoryOfferEligibilityJWS: String?
    /// Makes the sandbox treat the purchase as an Ask to Buy request, so the pending path can
    /// be tested. Ignored in production.
    public var simulatesAskToBuyInSandbox: Bool
    /// The total number of seats the subscription will have after the purchase, from 1 to 100.
    /// `nil` leaves the seat count unspecified. Requires OS 27.3 on iOS, iPadOS, Mac Catalyst
    /// or macOS and a product that supports multiseat purchases.
    public var seats: Int? = nil
    /// Selects an available subscription billing plan from OS 26.4. A seat purchase requires
    /// the up-front plan. `nil` uses the default for the purchase.
    public var billingPlanType: StoreTransaction.BillingPlanType? = nil
    /// Suppresses the invitation sheet after a seat purchase with Apple-hosted invitations.
    public var suppressMultiSeatInvitationSheet: Bool = false

    // MARK: Initial methods

    public init(
        appAccountToken: UUID? = nil,
        quantity: Int = 1,
        promotionalOffer: PromotionalOffer? = nil,
        winBackOfferID: String? = nil,
        introductoryOfferEligibilityJWS: String? = nil,
        simulatesAskToBuyInSandbox: Bool = false
    ) {
        self.appAccountToken = appAccountToken
        self.quantity = quantity
        self.promotionalOffer = promotionalOffer
        self.winBackOfferID = winBackOfferID
        self.introductoryOfferEligibilityJWS = introductoryOfferEligibilityJWS
        self.simulatesAskToBuyInSandbox = simulatesAskToBuyInSandbox
    }

    // Preserve the original initializer when clients reference `PurchaseOptions.init` without a type.
    /// Creates options for a group purchase with the requested total number of seats.
    @_disfavoredOverload
    public init(appAccountToken: UUID? = nil, seats: Int) {
        self.init(appAccountToken: appAccountToken)
        self.seats = seats
    }

    /// A plain purchase: one unit, no token, no offer.
    public static let none = PurchaseOptions()

    // MARK: Internal methods

    /// Validates the requested plan and offers before translating them into StoreKit options.
    func storeKitOptions(for product: Product) throws -> Set<Product.PurchaseOption> {
        guard seats != nil || billingPlanType != nil || suppressMultiSeatInvitationSheet else {
            return try storeKitOptions(winBackOffers: product.subscription?.winBackOffers ?? [])
        }

        guard #available(iOS 26.4, macOS 26.4, macCatalyst 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *) else {
            throw PurchasesError(.unsupported)
        }
        var supportsMultiSeatPurchase: Bool?
        #if canImport(StoreKit, _version: 816.2.14) && (os(iOS) || os(macOS))
        if #available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *) {
            supportsMultiSeatPurchase = product.supportsMultiSeatPurchase
        }
        #endif

        let terms = product.subscription?.pricingTerms ?? []
        return try storeKitOptions(
            pricingTerms: terms.map(StorePricingTerms.init),
            supportsMultiSeatPurchase: supportsMultiSeatPurchase,
            winBackOffersForPlan: { terms[$0][offers: .winBack] }
        )
    }

    /// Uses only the terms and offers for the requested pricing model, even when two terms
    /// share the same up-front billing plan type.
    @available(iOS 26.4, macOS 26.4, macCatalyst 26.4, tvOS 26.4, watchOS 26.4, visionOS 26.4, *)
    func storeKitOptions(
        pricingTerms: [StorePricingTerms],
        supportsMultiSeatPurchase: Bool?,
        winBackOffersForPlan: (Int) -> [Product.SubscriptionOffer]
    ) throws -> Set<Product.PurchaseOption> {
        var options = try multiSeatOptions(supported: supportsMultiSeatPurchase)
        guard quantity == 1 else {
            throw PurchasesError(.invalidPurchaseOptions)
        }
        let requestedPlan = billingPlanType ?? .upFront
        guard let index = pricingTerms.firstIndex(where: { terms in
            guard terms.billingPlanType == requestedPlan else { return false }
            switch terms.pricingModel {
            case .singlePrice: return seats == nil
            case .seatBased: return seats != nil
            case .unknown: return false
            }
        }) else {
            throw PurchasesError(.billingPlanUnavailable)
        }

        if let promotionalOffer {
            guard winBackOfferID == nil else {
                throw PurchasesError(.invalidPurchaseOptions)
            }
            guard pricingTerms[index].subscriptionOffers.contains(where: {
                $0.type == .promotional && $0.id == promotionalOffer.offerID
            }) else {
                throw PurchasesError(.invalidOffer, offerID: promotionalOffer.offerID)
            }
        }
        if let billingPlanType {
            options.insert(.billingPlanType(.init(rawValue: billingPlanType.rawValue)))
        }
        options.formUnion(try storeKitOptions(winBackOffers: winBackOffersForPlan(index)))
        return options
    }

    private func multiSeatOptions(supported: Bool?) throws -> Set<Product.PurchaseOption> {
        guard seats != nil || suppressMultiSeatInvitationSheet else { return [] }

        #if canImport(StoreKit, _version: 816.2.14) && (os(iOS) || os(macOS))
        if #available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *), let supported {
            guard let seats, quantity == 1, billingPlanType == nil || billingPlanType == .upFront else {
                throw PurchasesError(.invalidPurchaseOptions)
            }
            guard (1...100).contains(seats) else { throw PurchasesError(.invalidQuantity) }
            guard supported else { throw PurchasesError(.multiSeatPurchaseDisabled) }

            var options: Set<Product.PurchaseOption> = [.seats(seats)]
            if suppressMultiSeatInvitationSheet {
                options.insert(.multiSeatInvitationSheetSuppressed(true))
            }
            return options
        }
        #endif
        throw PurchasesError(.unsupported)
    }

    /// Translates the options available on the original purchase path, using the supplied
    /// win-back offers to resolve the identifier before contacting the App Store.
    func storeKitOptions(winBackOffers: [Product.SubscriptionOffer]) throws -> Set<Product.PurchaseOption> {
        var options: Set<Product.PurchaseOption> = []

        if let appAccountToken {
            options.insert(.appAccountToken(appAccountToken))
        }
        // StoreKit's default is one; leaving the option out keeps the set identical to a
        // plain purchase, which is what an unchanged default should mean.
        if quantity != 1 {
            options.insert(.quantity(quantity))
        }
        if let promotionalOffer {
            // The JWS variant: the signature-based one is deprecated in OS 26, and its key
            // material is exactly what should stay on the server.
            options.formUnion(Product.PurchaseOption.promotionalOffer(promotionalOffer.offerID, compactJWS: promotionalOffer.compactJWS))
        }
        if let winBackOfferID {
            // StoreKit wants the offer itself. Failing here, by name, beats letting the
            // purchase go through at full price because the offer was silently dropped.
            guard let offer = winBackOffers.first(where: { $0.id == winBackOfferID }) else {
                throw PurchasesError(.offerNotFound, offerID: winBackOfferID)
            }
            options.insert(.winBackOffer(offer))
        }
        if let introductoryOfferEligibilityJWS {
            options.insert(.introductoryOfferEligibility(compactJWS: introductoryOfferEligibilityJWS))
        }
        if simulatesAskToBuyInSandbox {
            options.insert(.simulatesAskToBuyInSandbox(true))
        }

        return options
    }
}
