//
//  TransactionMetadataTests.swift
//  RKPurchaseKitTests
//

import Foundation
import StoreKit
import Testing
@testable import RKPurchaseKit

@Suite("Transaction metadata", .timeLimit(.minutes(1)))
struct TransactionMetadataTests {
    private let purchasedAt = Date(timeIntervalSince1970: 1_700_000_000)

    @Test("the 4.1.1 initializer references keep their function types")
    func preservesInitializerReferences() {
        let transactionInitializer: (
            UInt64, String, ProductType, Date, UInt64?, Date?, Date?, Date?, Bool, Int,
            UUID?, String?, String?, StoreTransaction.OwnershipType, StoreEnvironment,
            StoreTransaction.Reason, StoreTransaction.Offer?, StoreTransaction.RevocationReason?,
            StoreTransaction.RevocationType?, StoreTransaction.BillingPlanType?, String, Decimal?, String?
        ) -> StoreTransaction = StoreTransaction.init
        let offerInitializer: (
            String?, SubscriptionOffer.OfferType, SubscriptionOffer.PaymentMode?
        ) -> StoreTransaction.Offer = StoreTransaction.Offer.init
        let appPurchaseInitializer: (String, Date, String, StoreEnvironment, String?) -> AppPurchaseInfo = AppPurchaseInfo.init

        let offer = offerInitializer("offer", .promotional, .payAsYouGo)
        let transaction = transactionInitializer(
            1, "subscription", .autoRenewable, purchasedAt, nil, nil, nil, nil, false, 1,
            nil, nil, nil, .purchased, .sandbox, .purchase, offer, nil, nil, nil, "USA", nil, nil
        )
        let appPurchase = appPurchaseInitializer("1.0", purchasedAt, "2.0", .sandbox, nil)

        #expect(transaction.appTransactionID == nil)
        #expect(transaction.multiSeatInfo == nil)
        #expect(transaction.additionalTransactionReason == nil)
        #expect(transaction.commitmentInfo == nil)
        #expect(transaction.bundleProductID == nil)
        #expect(transaction.bundleSubscriptionGroupID == nil)
        #expect(transaction.bundleTransactionID == nil)
        #expect(transaction.bundleOriginalTransactionID == nil)
        #expect(transaction.previousOriginalTransactionID == nil)
        #expect(transaction.offer?.period == nil)
        #expect(appPurchase.appTransactionID == nil)
        #expect(appPurchase.storeType == nil)
    }

    @Test("mock metadata can be set and cleared independently of purchase data")
    func copiesTransactionMetadata() throws {
        let period = StoreSubscriptionPeriod(value: 3, unit: .month)
        let offer = StoreTransaction.Offer(id: "summer", type: .promotional, paymentMode: .payUpFront)
            .withPeriod(period)
        let transaction = StoreTransaction(
            id: 5,
            productID: "subscription",
            productType: .autoRenewable,
            purchaseDate: purchasedAt,
            originalID: 2,
            jwsRepresentation: "signed.transaction",
            offer: offer,
            revocationReason: .upgradedToBundle
        )
        let expiresAt = purchasedAt.addingTimeInterval(1_000_000)
        let commitment = StoreTransaction.CommitmentInfo(
            billingPeriodNumber: 3,
            totalBillingPeriods: 12,
            expirationDate: expiresAt,
            price: 49.90
        )
        let multiSeat = StoreTransaction.MultiSeatInfo(
            invitationManagement: .apple,
            priceTiers: [.init(price: 4.99, quantity: 2), .init(price: 2.99, quantity: 3)],
            revokedSeatQuantity: 1
        )

        let enriched = transaction
            .withAppTransactionID("app-transaction")
            .withCommitmentInfo(commitment)
            .withMultiSeatInfo(multiSeat)
            .withAdditionalTransactionReason(.seatAddition)
            .withBundleInfo(
                bundleProductID: "bundle",
                bundleSubscriptionGroupID: "bundle-group",
                bundleTransactionID: "bundle-purchase",
                bundleOriginalTransactionID: "original-bundle-purchase",
                previousOriginalTransactionID: 11
            )

        #expect(enriched.id == transaction.id)
        #expect(enriched.originalID == transaction.originalID)
        #expect(enriched.jwsRepresentation == transaction.jwsRepresentation)
        #expect(enriched.revocationReason == .upgradedToBundle)
        #expect(enriched.offer?.period == period)
        #expect(offer.withPeriod(nil).period == nil)
        #expect(enriched.appTransactionID == "app-transaction")
        #expect(enriched.additionalTransactionReason == .seatAddition)
        #expect(enriched.bundleProductID == "bundle")
        #expect(enriched.bundleSubscriptionGroupID == "bundle-group")
        #expect(enriched.bundleTransactionID == "bundle-purchase")
        #expect(enriched.bundleOriginalTransactionID == "original-bundle-purchase")
        #expect(enriched.previousOriginalTransactionID == 11)

        let mappedCommitment = try #require(enriched.commitmentInfo)
        #expect(mappedCommitment.billingPeriodNumber == 3)
        #expect(mappedCommitment.totalBillingPeriods == 12)
        #expect(mappedCommitment.expirationDate == expiresAt)
        #expect(mappedCommitment.price == 49.90)

        let mappedSeats = try #require(enriched.multiSeatInfo)
        #expect(mappedSeats.invitationManagement == .apple)
        #expect(mappedSeats.priceTiers.map(\.price) == [4.99, 2.99])
        #expect(mappedSeats.priceTiers.map(\.quantity) == [2, 3])
        #expect(mappedSeats.revokedSeatQuantity == 1)
        #expect(StoreTransaction.MultiSeatInfo(invitationManagement: .developer).priceTiers.isEmpty)
        #expect(StoreTransaction.MultiSeatInfo(invitationManagement: nil).revokedSeatQuantity == nil)

        let cleared = enriched
            .withAppTransactionID(nil)
            .withCommitmentInfo(nil)
            .withMultiSeatInfo(nil)
            .withAdditionalTransactionReason(nil)
            .withBundleInfo()
        #expect(cleared.appTransactionID == nil)
        #expect(cleared.commitmentInfo == nil)
        #expect(cleared.multiSeatInfo == nil)
        #expect(cleared.additionalTransactionReason == nil)
        #expect(cleared.bundleProductID == nil)
        #expect(cleared.bundleSubscriptionGroupID == nil)
        #expect(cleared.bundleTransactionID == nil)
        #expect(cleared.bundleOriginalTransactionID == nil)
        #expect(cleared.previousOriginalTransactionID == nil)
        #expect(cleared.offer == offer)
        #expect(transaction.appTransactionID == nil)
    }

    @Test("the app purchase can carry the same acquisition identifier and the store type")
    func copiesAppPurchaseMetadata() {
        let appPurchase = AppPurchaseInfo(
            originalAppVersion: "1.0",
            originalPurchaseDate: purchasedAt,
            appVersion: "2.0",
            environment: .sandbox,
            jwsRepresentation: "signed.app"
        )
        let enriched = appPurchase.withAppTransactionID("app-transaction").withStoreType(.education)
        let purchase = StoreTransaction(id: 1, productID: "pro", productType: .nonConsumable, purchaseDate: purchasedAt)
            .withAppTransactionID("app-transaction")

        #expect(enriched.appTransactionID == purchase.appTransactionID)
        #expect(enriched.storeType == .education)
        #expect(enriched.originalAppVersion == appPurchase.originalAppVersion)
        #expect(enriched.jwsRepresentation == appPurchase.jwsRepresentation)
        #expect(enriched.withAppTransactionID(nil).storeType == .education)
        #expect(enriched.withStoreType(nil).appTransactionID == "app-transaction")
        #expect(appPurchase.appTransactionID == nil)
        #expect(appPurchase.storeType == nil)
    }

    @Test("a direct purchase is preferred over a seat assignment and Family Sharing")
    func prefersDirectPurchase() {
        let family = transaction(id: 1, ownership: .familyShared, offset: 0)
        let assigned = transaction(id: 2, ownership: .assigned, offset: 60)
        let own = transaction(id: 3, ownership: .purchased, offset: 120)
        let revoked = transaction(id: 4, ownership: .purchased, offset: 0, revocationDate: purchasedAt)

        #expect(family.isFamilyShared)
        #expect(!family.isAssigned)
        #expect(assigned.isAssigned)
        #expect(!assigned.isFamilyShared)
        #expect(!own.isAssigned)
        #expect(StoreTransaction.preferredEntitlement(among: [family, assigned, own, revoked])?.id == own.id)
        #expect(StoreTransaction.preferredEntitlement(among: [revoked, own, assigned, family])?.id == own.id)
        #expect(StoreTransaction.preferredEntitlement(among: [revoked, family, assigned])?.id == assigned.id)
    }

    #if canImport(StoreKit, _version: 816.2.14)
    @Test("the new raw values match the SDK")
    func matchesStoreKit() {
        #expect(StoreTransaction.OwnershipType.assigned.rawValue == Transaction.OwnershipType.assigned.rawValue)
        #expect(StoreTransaction.RevocationReason.upgradedToBundle.rawValue == Transaction.RevocationReason.upgradedToBundle.rawValue)

        if #available(iOS 27.0, macOS 27.0, tvOS 27.0, watchOS 27.0, visionOS 27.0, *) {
            #expect(AppPurchaseInfo.StoreType.consumer.rawValue == AppTransaction.StoreType.consumer.rawValue)
            #expect(AppPurchaseInfo.StoreType.education.rawValue == AppTransaction.StoreType.education.rawValue)
            #expect(AppPurchaseInfo.StoreType.enterprise.rawValue == AppTransaction.StoreType.enterprise.rawValue)
        }
        if #available(iOS 27.3, macOS 27.3, tvOS 27.3, watchOS 27.3, visionOS 27.3, *) {
            #expect(StoreTransaction.AdditionalTransactionReason.seatAddition.rawValue == Transaction.AdditionalTransactionReason.seatAddition.rawValue)
            #expect(StoreTransaction.MultiSeatInfo.InvitationManagement.apple.rawValue == Transaction.MultiSeatInfo.InvitationManagement.apple.rawValue)
            #expect(StoreTransaction.MultiSeatInfo.InvitationManagement.developer.rawValue == Transaction.MultiSeatInfo.InvitationManagement.developer.rawValue)
        }
    }
    #endif

    private func transaction(
        id: UInt64,
        ownership: StoreTransaction.OwnershipType,
        offset: TimeInterval,
        revocationDate: Date? = nil
    ) -> StoreTransaction {
        StoreTransaction(
            id: id,
            productID: "pro",
            productType: .nonConsumable,
            purchaseDate: purchasedAt.addingTimeInterval(offset),
            revocationDate: revocationDate,
            ownershipType: ownership
        )
    }
}
