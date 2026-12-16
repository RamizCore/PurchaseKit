# Subscriptions

Read renewal state, react to billing problems, and sell introductory, promotional and
win-back offers. For subscriptions sold by seat, see <doc:GroupPurchases>.

## Overview

An entitlement check answers one question: may the customer use the feature right now? A
subscription app usually needs more - whether the subscription will renew, whether a payment
is failing, which offer this customer may see. ``StoreSubscriptionStatus``, ``SubscriptionOffer``
and ``PurchaseOptions`` cover that ground.

The examples use one subscription group:

```swift
let groupID = "com.myapp.subscriptions.premium"
```

The group ID is configured in App Store Connect and available as
``StoreProduct/subscriptionGroupID``.

## Read the subscription status

``PurchasesProtocol/subscriptionStatus(inGroup:)`` returns the status that matters most for a
group, or `nil` when the customer has never subscribed to it:

```swift
let status = try await PurchasesManager.shared.subscriptionStatus(inGroup: groupID)

if let status {
    print(status.state.rawValue, status.isActive)
    if status.renewalInfoJWS != nil {
        print("Auto-renew enabled", status.willAutoRenew)
        if status.willAutoRenew, let date = status.renewalDate {
            print("Next renewal", date)
        }
    }
}
```

``StoreSubscriptionStatus/isActive`` follows the App Store's rule for access: subscribed or in a
grace period. ``StoreSubscriptionStatus/transaction`` is the latest transaction behind the status,
so its ``StoreTransaction/expirationDate`` and ``StoreTransaction/offer`` describe the current
period.

The kit verifies renewal information separately. If ``StoreSubscriptionStatus/renewalInfoJWS``
is missing from a live status, the renewal preference is unknown. A verified transaction
can still grant access.

When ``StoreSubscriptionStatus/autoRenewProductID`` is present and differs from the transaction's
``StoreTransaction/productID``, the customer has scheduled an upgrade, downgrade or
crossgrade that takes effect at the next renewal.

With Family Sharing a customer can hold more than one status in a group. A shared Pro
plan at level 1 takes priority over a personal Basic plan at level 2, even if Basic
expires later or Pro is in a grace period. When any active level is missing, the manager
falls back to the same selection rules as for equal levels. The product with the latest
expiration wins. For the status, a paid period takes precedence over a grace period
before comparing expiration dates. Read all statuses with
``PurchasesManager/subscriptionStatuses(inGroup:)``.

## Show billing problems

When a renewal payment fails, the App Store retries it for up to 60 days. If you enabled
Billing Grace Period in App Store Connect, the customer keeps access for the first part of
that window. Show payment controls only to the purchaser. An invited member can check
access through their own entitlement.

```swift
guard let status, status.transaction.ownershipType == .purchased else { return }
switch status.state {
case .inGracePeriod:
    // Still has access. Ask them to fix the payment method before it ends.
    showBanner("Update your payment method to keep Premium",
               until: status.gracePeriodExpirationDate)
case .inBillingRetryPeriod:
    // Access is gone, but the subscription can still recover.
    showBanner("Your payment did not go through")
default:
    break
}
```

On iOS and visionOS, send the customer to the system's subscription screen with the manager's
`showManageSubscriptions(in:groupID:)`, passing the window scene that presents it.
On macOS 27.3 and later, use `showManageSubscriptions(from:groupID:)` with an `NSWindow`
when building with the Xcode 27.3 SDK.

``StoreSubscriptionStatus/expirationReason`` says why an expired subscription ended - turned off
by the customer, a billing error, a declined price increase, or a product no longer sold - so
the win-back message can match the reason.

## Check introductory-offer eligibility

``StoreProduct/introductoryOffer`` describes the trial or intro price that is configured; it
does not say whether this customer may have it. A customer who has already redeemed an
introductory offer in the group is not eligible again:

```swift
let eligible = await PurchasesManager.shared.isEligibleForIntroOffer(inGroup: groupID)

if eligible, let intro = product.introductoryOffer, intro.paymentMode == .freeTrial {
    buyButton.title = "Start free trial"
} else {
    buyButton.title = "Subscribe for \(product.displayPrice)"
}
```

If your server decides eligibility itself - for example, one trial per account across
devices and Apple IDs - it can sign that decision. Pass the signed value in
``PurchaseOptions/introductoryOfferEligibilityJWS`` and the App Store applies it instead of its
own check.

## Sell a promotional offer

Promotional offers are for existing or lapsed subscribers, and each purchase needs a signature
that only your server can produce. The app never holds the In-App Purchase key:

1. The app asks your server for a signature for the offer it wants to present, sending
   ``SubscriptionOffer/id`` and the product ID.
2. The server checks the customer may have the offer and signs a compact JWS with your
   In-App Purchase key, using the App Store Server Library.
3. The app passes the JWS in ``PurchaseOptions/promotionalOffer``.

```swift
guard let offer = product.promotionalOffers.first, let offerID = offer.id else { return }

let jws = try await api.signPromotionalOffer(offerID: offerID, productID: product.productID)
let options = PurchaseOptions(
    appAccountToken: user.id,
    promotionalOffer: PurchaseOptions.PromotionalOffer(offerID: offerID, compactJWS: jws)
)
let (_, transaction) = try await PurchasesManager.shared
    .purchase(productID: product.productID, options: options)
```

A rejected offer throws ``PurchasesError/Code/ineligibleForOffer`` or ``PurchasesError/Code/invalidOffer``.

## Win back lapsed subscribers

Win-back offers are configured in App Store Connect for customers whose subscription has
ended. StoreKit decides eligibility itself, and ``StoreProduct/winBackOffers`` lists only the
offers this customer can redeem right now. Unlike promotional offers, they need no signature:

```swift
let product = try await PurchasesManager.shared
    .requestProducts(includingCache: false)
    .first { $0.productID == "com.myapp.sub.premium.monthly" }

if let product, let offer = product.winBackOffers.first, let offerID = offer.id {
    let options = PurchaseOptions(winBackOfferID: offerID)
    _ = try await PurchasesManager.shared.purchase(productID: product.productID, options: options)
}
```

Fetch with `includingCache: false` before showing a win-back screen: eligibility is evaluated
when StoreKit returns the product, and a cached product can be stale. An ID the product does
not offer throws ``PurchasesError/Code/offerNotFound`` before the purchase sheet appears.

## Offer monthly billing with an annual commitment

On OS 26.4 or later, read ``StoreProduct/pricingTerms`` for the billing plans StoreKit
offers. For a `.monthly` plan with an annual commitment, `.singlePrice` carries the price
and period of one instalment in `billingInfo` and the full commitment price and duration
in `commitmentInfo`. Show both values using their localized `displayPrice` fields. A
monthly payment schedule can cover a year-long commitment.

```swift
guard let plan = product.pricingTerms.first(where: { $0.billingPlanType == .monthly }),
      case let .singlePrice(billing, commitment) = plan.pricingModel else { return }

// For example, show "$6/month, $72 total for one year" for these terms.
showPlan(billing: billing, commitment: commitment)

// In the purchase action for this plan:
var options = PurchaseOptions()
options.billingPlanType = .monthly
let (_, transaction) = try await purchases.purchase(productID: product.productID, options: options)
```

Use ``StorePricingTerms/subscriptionOffers`` for offers available on the selected plan.
``StoreTransaction/commitmentInfo`` describes the transaction's position within the active
commitment. ``StoreSubscriptionStatus/commitmentInfo`` describes the renewal at the end
of the commitment. The status's ``StoreSubscriptionStatus/renewalBillingPlanType``
describes the upcoming subscription renewal.

## Redeem offer codes

The scene-based `presentOfferCodeRedeemSheet(in:)` on iOS and visionOS delivers a successful
redemption through the transaction listener. With the Xcode 27.3 SDK, the overload
`presentOfferCodeRedeemSheet(from:options:)` returns a verified ``StoreTransaction`` on iOS,
iPadOS, Mac Catalyst, visionOS, and macOS 27.0 or later. Pass a `UIViewController` on UIKit
or `NSWindow` on macOS. `options` is a `Set<RedeemOption>` and defaults to `[]`.

The manager applies its finishing policy to the returned transaction. When configured with
``FinishPolicy/manual``, send its signed JWS to your server and finish after acceptance.

```swift
let transaction = try await purchases.presentOfferCodeRedeemSheet(from: presenter)
if let signed = transaction.jwsRepresentation {
    try await api.acceptTransaction(signed: signed)
    await purchases.finish(transaction)
}
```

Use the same idempotent processing for the sheet result, ``PurchasesManager/transactionUpdates``,
and ``PurchasesManager/unfinishedTransactions()``. A direct redemption result is returned to
the caller and can be redelivered as unfinished after relaunch. Deduplicate credit or delivery
by ``StoreTransaction/id`` and still apply later revisions such as refunds to the existing record.

## Read retention and bundle metadata

``StoreTransaction/offer`` and ``StoreSubscriptionStatus/offer`` can contain an offer whose
type is `.retention`. Use the transaction offer to display the current terms, including the
period when reported, and the status offer to display the offer reported for renewal.

``ProductType/isAutoRenewableSubscription`` recognizes subscription bundles and suites.
``StoreProduct/bundledSubscriptions`` lists the standalone product and group details of the
components in a subscription bundle from OS 27.0 with the Xcode 27.3 SDK. StoreKit returns an
empty list for suites. The same SDK exposes bundle transaction IDs and original transaction
IDs on supported OS versions. On OS 27.0 and later, verified renewal information can also show
`bundleProductID`, `bundleOriginalTransactionID`, and `willUnbundle`. An expiration reason of
`.unbundled` says that a component left the bundle.

## Observe status changes

Renewals, expirations, billing failures and plan changes happen while the app is not running
a purchase. ``PurchasesManager/subscriptionStatusUpdates`` delivers each new status:

```swift
Task {
    for await status in PurchasesManager.shared.subscriptionStatusUpdates {
        await MainActor.run { model.apply(status) }
    }
}
```

Like ``PurchasesManager/purchasedProducts``, every access returns a fresh stream and events
are not replayed, so read the current state with
``PurchasesProtocol/subscriptionStatus(inGroup:)`` when a subscriber starts.

## Verify on your server

Decisions with money attached belong on a server. ``StoreSubscriptionStatus/renewalInfoJWS`` and
``StoreTransaction/jwsRepresentation`` are the App Store's signed forms; send those rather
than the decoded fields, which only say what the device read.

``AppPurchaseInfo/appTransactionID``, ``StoreTransaction/appTransactionID``, and
``StoreSubscriptionStatus/appTransactionID`` identify the related acquisition of the app when
StoreKit reports them. For processing a specific in-app transaction, use ``StoreTransaction/id``.
For mapping the purchase to an account in your own service, use ``StoreTransaction/appAccountToken``.
