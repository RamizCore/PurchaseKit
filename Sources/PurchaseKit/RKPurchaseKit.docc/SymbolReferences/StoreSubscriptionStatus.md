# ``StoreSubscriptionStatus``

The renewal state of a subscription group for the current customer.

## Overview

``PurchasesManager/subscriptionStatuses(inGroup:)`` returns one status per subscription the
customer holds in a group - usually one, more with Family Sharing.
``PurchasesProtocol/subscriptionStatus(inGroup:)`` prefers the highest service level that
grants access, including subscriptions in a grace period. For equal or unavailable levels,
it prefers subscribed, then grace period, billing retry, expired and revoked. For equal
states, the later expiration date wins.

Use the status for what an entitlement check cannot tell you: that the subscription will not
renew, that a payment is failing, or which plan it renews into.

```swift
guard let status = try await PurchasesManager.shared
    .subscriptionStatus(inGroup: "com.myapp.subscriptions.premium") else {
    showPaywall()
    return
}

guard status.transaction.ownershipType == .purchased else { return }
switch status.state {
case .inGracePeriod, .inBillingRetryPeriod:
    showUpdatePaymentBanner(until: status.gracePeriodExpirationDate)
case .subscribed where status.renewalInfoJWS != nil && !status.willAutoRenew:
    showResubscribeHint(endingOn: status.transaction.expirationDate)
default:
    break
}
```

``isActive`` is `true` while the customer should have access: subscribed or in a grace
period. During a billing retry period without a grace period, the App Store has already
withdrawn the entitlement.

The renewal fields come from the signed renewal info. If it fails verification they read as
`nil` or `false` rather than trusting unverified data; a status whose transaction fails
verification is left out entirely.

Check ``renewalInfoJWS`` before interpreting a live `willAutoRenew == false` as a
cancellation. For a bundle, ``willUnbundle`` distinguishes an upcoming departure
(`true`), a confirmed continuation (`false`) and missing information (`nil`).

``State`` and ``ExpirationReason`` are `RawRepresentable` structs, so a `switch` over them
needs a `default` branch and a future StoreKit value does not break your build.

See <doc:Subscriptions>.

Use ``renewalQuantity`` and ``multiSeatInfo`` for the scheduled seat count and seat pricing
at renewal. Use current entitlements for the active seat count. See <doc:GroupPurchases>.
The public initializer still builds a fixture with the original fields. Copy methods such
as ``withRenewalQuantity(_:)`` and ``withCommitmentInfo(_:)`` add the details needed in a test.

## Topics

### State
- ``state``
- ``isActive``
- ``State``

### Subscription
- ``groupID``
- ``subscriptionGroupLevel``
- ``withSubscriptionGroupLevel(_:)``
- ``transaction``

### Renewal
- ``willAutoRenew``
- ``autoRenewProductID``
- ``renewalDate``
- ``renewalQuantity``
- ``multiSeatInfo``
- ``renewalBillingPlanType``
- ``commitmentInfo``
- ``renewalPrice``
- ``currencyCode``
- ``offer``
- ``expirationReason``
- ``ExpirationReason``

### Subscription bundles
- ``bundleProductID``
- ``bundleSubscriptionGroupID``
- ``bundleOriginalTransactionID``
- ``willUnbundle``

### Billing problems
- ``isInBillingRetry``
- ``gracePeriodExpirationDate``

### Server verification
- ``renewalInfoJWS``
- ``appTransactionID``
