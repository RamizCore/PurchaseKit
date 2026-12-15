import RKPurchaseKit
import Testing

@Test("4.1.0 clients can still store the original public factories as functions")
func originalFactories() {
    let configure: ([String], FinishPolicy) -> PurchasesManager = PurchasesManager.configure
    let makeProduct = StoreProduct.init(productID:type:displayName:description:price:displayPrice:currencyCode:isFamilyShareable:isPurchased:subscriptionGroupID:subscriptionPeriod:introductoryOffer:promotionalOffers:winBackOffers:)
    let makeStatus = StoreSubscriptionStatus.init(state:groupID:transaction:willAutoRenew:autoRenewProductID:renewalDate:gracePeriodExpirationDate:isInBillingRetry:expirationReason:renewalInfoJWS:)
    // Keep this a compile-time check without configuring the process-wide singleton.
    _ = (configure, makeProduct, makeStatus)
}
