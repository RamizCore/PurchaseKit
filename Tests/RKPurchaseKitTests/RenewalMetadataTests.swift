import Foundation
import StoreKit
import Testing
@testable import RKPurchaseKit

@Suite("Renewal metadata", .timeLimit(.minutes(1)))
struct RenewalMetadataTests {

    private let date = Date(timeIntervalSince1970: 1_700_000_000)

    private var status: StoreSubscriptionStatus {
        StoreSubscriptionStatus(
            state: .subscribed,
            groupID: "group.pro",
            transaction: StoreTransaction(
                id: 1,
                productID: "pro.monthly",
                productType: .autoRenewable,
                purchaseDate: date
            ),
            willAutoRenew: true
        )
    }

    @Test("new renewal details default to absent in the existing initializer")
    func defaultsAreAbsent() {
        let status = status

        #expect(status.renewalQuantity == nil)
        #expect(status.multiSeatInfo == nil)
        #expect(status.renewalBillingPlanType == nil)
        #expect(status.commitmentInfo == nil)
        #expect(status.bundleProductID == nil)
        #expect(status.bundleSubscriptionGroupID == nil)
        #expect(status.bundleOriginalTransactionID == nil)
        #expect(status.willUnbundle == nil)
        #expect(status.offer == nil)
        #expect(status.appTransactionID == nil)
        #expect(status.renewalPrice == nil)
        #expect(status.currencyCode == nil)
    }

    @Test("with-methods keep renewal metadata on a copy")
    func copiesWithRenewalMetadata() {
        let original = status
        let tiers = StoreSubscriptionStatus.MultiSeatInfo(renewalPriceTiers: [
            .init(price: 10, quantity: 3),
            .init(price: 8, quantity: 2)
        ])
        let commitment = StoreSubscriptionStatus.CommitmentInfo(
            autoRenewPreference: "pro.yearly",
            renewalBillingPlanType: .upFront,
            renewalDate: date,
            renewalPrice: 120,
            willAutoRenew: false
        )
        let offer = StoreTransaction.Offer(id: "stay", type: .retention, paymentMode: .payAsYouGo)

        let copy = original
            .withRenewalQuantity(5)
            .withMultiSeatInfo(tiers)
            .withRenewalBillingPlanType(.monthly)
            .withCommitmentInfo(commitment)
            .withBundleProductID("bundle.pro")
            .withBundleSubscriptionGroupID("group.bundle")
            .withBundleOriginalTransactionID("7123")
            .withWillUnbundle(false)
            .withOffer(offer)
            .withAppTransactionID("app-456")
            .withRenewalPrice(46)
            .withCurrencyCode("USD")

        #expect(copy.renewalQuantity == 5)
        #expect(copy.multiSeatInfo == tiers)
        #expect(copy.renewalBillingPlanType == .monthly)
        #expect(copy.commitmentInfo == commitment)
        #expect(copy.bundleProductID == "bundle.pro")
        #expect(copy.bundleSubscriptionGroupID == "group.bundle")
        #expect(copy.bundleOriginalTransactionID == "7123")
        #expect(copy.willUnbundle == false)
        #expect(copy.offer == offer)
        #expect(copy.appTransactionID == "app-456")
        #expect(copy.renewalPrice == 46)
        #expect(copy.currencyCode == "USD")
        #expect(copy.willAutoRenew)
        #expect(copy.transaction.id == original.transaction.id)
        #expect(original.renewalQuantity == nil)
        #expect(copy.withRenewalQuantity(nil).renewalQuantity == nil)
        #expect(copy.withWillUnbundle(nil).willUnbundle == nil)
    }

    @Test("retention and unbundling preserve the StoreKit raw values")
    func mapsRawValues() {
        typealias ExpirationReason = StoreSubscriptionStatus.ExpirationReason
        typealias StoreKitExpirationReason = Product.SubscriptionInfo.RenewalInfo.ExpirationReason

        #expect(SubscriptionOffer.OfferType(transactionRawValue: 5) == .retention)
        #expect(SubscriptionOffer.OfferType(transactionRawValue: 99).rawValue == "99")
        #expect(ExpirationReason(rawValue: 6) == .unbundled)
        #expect(ExpirationReason(rawValue: 99).rawValue == 99)

        #if canImport(StoreKit, _version: 816.2.14)
        if #available(iOS 27.0, macOS 27.0, tvOS 27.0, watchOS 27.0, visionOS 27.0, *) {
            #expect(ExpirationReason(rawValue: StoreKitExpirationReason.unbundled.rawValue) == .unbundled)
        }
        if #available(iOS 27.3, macOS 27.3, tvOS 27.3, watchOS 27.3, visionOS 27.3, *) {
            #expect(SubscriptionOffer.OfferType(transactionRawValue: Transaction.OfferType.retention.rawValue) == .retention)
        }
        #endif
    }
}
