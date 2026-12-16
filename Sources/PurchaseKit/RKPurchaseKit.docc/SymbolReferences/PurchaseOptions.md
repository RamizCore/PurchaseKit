# ``PurchaseOptions``

Everything about a purchase besides the product: whose account it is for, how many, and which
offer applies.

## Overview

Pass options to ``PurchasesProtocol/purchase(productID:options:)``. Every field has a default,
and ``PurchaseOptions/none`` is a purchase with none of them set.

```swift
let options = PurchaseOptions(
    appAccountToken: user.id,
    quantity: 3
)
let (_, transaction) = try await PurchasesManager.shared
    .purchase(productID: "com.myapp.coins.100", options: options)
```

- ``appAccountToken`` – ties the transaction to an account in your system; it is signed into
  ``StoreTransaction/jwsRepresentation``.
- ``quantity`` – units of a consumable or non-renewing subscription, `1` by default.
- ``seats`` – the total after purchase, including the owner, from 1 through 100. Keep ``quantity`` at `1`.
- ``billingPlanType`` – the billing plan to purchase, such as monthly instalments for an
  annual commitment. Seat purchases use the up-front plan.
- ``suppressMultiSeatInvitationSheet`` – defer Apple's automatic invitation sheet so the
  owner can open it later.
- ``promotionalOffer`` – an offer ID and the compact JWS your server signed for it.
- ``winBackOfferID`` – use ``StoreProduct/winBackOffers`` for a default purchase.
  When specifying a plan or seats, select a win-back offer from the matching
  ``StorePricingTerms/subscriptionOffers``. An unavailable ID throws
  ``PurchasesError/Code/offerNotFound`` before the purchase sheet appears.
- ``introductoryOfferEligibilityJWS`` – a server-signed decision on whether this customer gets
  the introductory offer, overriding the App Store's own check.
- ``simulatesAskToBuyInSandbox`` – makes a sandbox purchase go through Ask to Buy, so you can
  test ``PurchasesError/Code/purchasePending`` and the later approval.

Signed values are produced on your server with your In-App Purchase key, never in the app:
the key must not ship in the binary. See <doc:Subscriptions> and <doc:GroupPurchases>.

## Topics

### Creating options
- ``init(appAccountToken:quantity:promotionalOffer:winBackOfferID:introductoryOfferEligibilityJWS:simulatesAskToBuyInSandbox:)``
- ``init(appAccountToken:seats:)``
- ``none``

### Account
- ``appAccountToken``

### Quantity
- ``quantity``

### Subscription plans and seats
- ``billingPlanType``
- ``seats``
- ``suppressMultiSeatInvitationSheet``

### Offers
- ``promotionalOffer``
- ``PromotionalOffer``
- ``winBackOfferID``
- ``introductoryOfferEligibilityJWS``

### Testing
- ``simulatesAskToBuyInSandbox``
