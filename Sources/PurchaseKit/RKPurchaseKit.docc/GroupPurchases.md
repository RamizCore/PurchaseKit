# Group Purchases

Sell subscription seats, invite members through Apple, and read the seats active in the current billing period.

## Overview

To sell seats in RKPurchaseKit 4.2.0, build with the Xcode 27.3 SDK and run on iOS, iPadOS,
Mac Catalyst, or macOS 27.3 or later. Check ``StoreProduct/supportsMultiSeatPurchase`` before
offering the purchase. The invitation and consent methods are annotated with `@available` for
these platforms. On a valid product, a seat purchase on earlier OS versions or with an earlier
SDK throws ``PurchasesError/Code/unsupported``.

Verified seat assignments grant access on every supported OS, starting at 26.0. Check access
with ``PurchasesManager/hasEntitlement(for:)`` and use ``StoreTransaction/isAssigned`` to
recognize an invited member's transaction. ``PurchasesManager/currentEntitlement(for:)`` prefers
a direct purchase, then an assigned seat, then a Family Sharing entitlement. Only an active
owner can use the invitation and consent sheets for the group.

## Add seats to an existing purchase

``PurchaseOptions/seats`` sets the total after purchase. For an owner with three seats who
wants two more, pass five. The valid range is 1 through 100. Seat purchases use the up-front
billing plan and leave `quantity` at its default of `1`.

```swift
let options = PurchaseOptions(seats: 5)
let (_, addition) = try await purchases.purchase(productID: team.productID, options: options)
let grants = await purchases.currentEntitlements(for: team.productID)
if let activeSeats = addition.activeSeatCount(in: grants) {
    print("Active seats", activeSeats)
}
```

``StoreProduct/totalPrice(forSeats:)`` adds the prices across tiers for a full billing period.
If seats 1–3 cost $10 each and seats 4–5 cost $8 each, the full-period price for five is $46.
Format that amount using the product's currency. A `nil` total means the catalog did not
provide a usable seat price. Apple calculates the prorated charge for a mid-period addition
and shows it in the purchase confirmation.

The new charge can report ``StoreTransaction/purchasedQuantity`` of `2` with
``StoreTransaction/additionalTransactionReason`` of `.seatAddition`. Pass the complete result
of ``PurchasesManager/currentEntitlements(for:)`` to ``StoreTransaction/activeSeatCount(in:)``.
The manager reads current access from StoreKit and can recover separate verified charges for
the same period when StoreKit returns only the latest addition. The count combines charges for
the same subscription and billing period, counting each transaction ID once. It deducts
`multiSeatInfo.revokedSeatQuantity` after a partial refund and excludes fully revoked or
upgraded charges. A `nil` count means the owner or billing period could not be established or
the supplied seat data was invalid. A seat assignment grants the member individual access.

``StoreSubscriptionStatus/renewalQuantity`` is the seat count scheduled for the **next**
renewal. For example, an owner may still have five active seats this period with three set to
renew. Keep these values separate in your UI and refresh them when observing transaction and
subscription updates. Renewal pricing, when available, is in `status.multiSeatInfo?.renewalPriceTiers`.

StoreKit [does not accept in-app refund requests for group subscriptions](https://developer.apple.com/documentation/storekit/managing-the-life-cycle-of-multiseat-subscriptions).
Hide the refund button for group owners and assigned members. Observe
``PurchasesManager/transactionUpdates`` for refunds that change the number of seats
without ending access.

## Present the system sheets

For Apple-managed groups, ``PurchaseOptions/suppressMultiSeatInvitationSheet`` can defer the
automatic invitation sheet after purchase. Open it later with
`presentMultiSeatInvitationSheet(for:from:)`. Pass a `UIViewController` on
iOS, iPadOS, or Mac Catalyst, or an `NSWindow` on macOS. The manager checks that the customer
still owns an active entitlement for the same subscription and that Apple manages invitations.

```swift
try await purchases.presentMultiSeatInvitationSheet(for: ownerTransaction, from: presenter)
```

`presentMultiSeatDataSharingConsentSheet(for:from:)` uses the same presenting
types and checks the owner's eligibility with StoreKit. It asks permission to share group data
with the developer. `MultiSeatDataSharingConsentStatus.presented` means StoreKit displayed
the sheet. `.alreadyConsented` means StoreKit skipped it
because it already had consent. The invitation sheet is the flow for inviting members.

If the customer no longer owns the subscription, the manager throws
``PurchasesError/Code/notEntitled``. If Apple does not manage invitations for the group,
it throws ``PurchasesError/Code/unsupported``. A member can use assigned access without
the owner granting data-sharing consent.

## Build previews and mocks

Keep using the existing public initializers and add synthetic metadata with copy methods. For
example, make an owner transaction and a scheduled renewal for a preview.

```swift
let owner = StoreTransaction(
    id: 1,
    productID: "com.myapp.team",
    productType: .autoRenewable,
    purchaseDate: .now,
    expirationDate: .now.addingTimeInterval(30 * 86_400),
    purchasedQuantity: 5
).withMultiSeatInfo(.init(invitationManagement: .apple))

let renewal = StoreSubscriptionStatus(
    state: .subscribed, groupID: "com.myapp.plans", transaction: owner, willAutoRenew: true
).withRenewalQuantity(3)
```

Use ``StoreProduct/withMultiSeatPurchaseSupport(_:)`` and ``StoreProduct/withPricingTerms(_:)``
for catalog fixtures. The default ``PurchasesProtocol/currentEntitlements(for:)`` wraps the
single transaction returned by ``PurchasesProtocol/currentEntitlement(for:)``. Implement the
plural method on a mock that represents an owner with several charges.

## Check the flow in Sandbox

1. Use a Sandbox product configured for Group Purchases with Apple-managed invitations in
   App Store Connect. Build with Xcode 27.3 and run on a supported OS 27.3 or later. Turn off
   the scheme's local StoreKit configuration for this run.
2. With an owner account, buy three seats and increase the total to five in the same billing
   period. Compare the app's full-period price with the prorated charge on Apple's confirmation
   sheet, and check the active count after the purchase.
3. Use a separate Sandbox account to accept an invitation. Check its `.assigned` entitlement
   and owner-only controls, including on an earlier supported OS if available. On the owner
   account, open the invitation sheet and check the eligible and already-consented paths of
   the data-sharing consent sheet.
4. Check that the next renewal quantity and the active count are shown separately when the
   owner schedules a reduction. If the Sandbox setup can produce a partial seat refund, check
   the reported revoked quantity and the resulting count. Mock fixtures can exercise refund
   and renewal states independently of the system sheets.

## Verify purchases on your server

Use verified StoreKit entitlements for local access. For server-side billing and entitlements,
verify signed transactions and renewal info with the App Store Server Library. Apply purchase
and refund updates idempotently by transaction ID. Apple's invitation sheet handles Apple's
group invitations. Your backend owns any access or accounting records in your service.
