# ``StoreTransaction``

Value type describing a completed transaction.

Normally the kit builds these for you from `StoreKit.Transaction`, and ``StoreTransaction/transaction`` carries the transaction it was read from. You can also build one directly, which `StoreKit.Transaction` does not allow — it has no public initializer — and that is what makes ``PurchasesProtocol/purchase(productID:options:)`` mockable: a stand-in can return a successful purchase instead of only being able to throw. ``StoreTransaction/transaction`` is `nil` on such a value.

## Properties

- ``StoreTransaction/transaction`` – the backing `StoreKit.Transaction`, `nil` when the value was not read from StoreKit
- ``StoreTransaction/id`` / ``StoreTransaction/originalID``
- ``StoreTransaction/productID``
- ``StoreTransaction/productType``
- ``StoreTransaction/purchaseDate`` / ``StoreTransaction/originalPurchaseDate``
- ``StoreTransaction/expirationDate`` – auto-renewable subscriptions only
- ``StoreTransaction/revocationDate`` – a revoked transaction is excluded from current access
- ``StoreTransaction/revocationReason`` / ``StoreTransaction/revocationType`` – why and how it was revoked
- ``StoreTransaction/isUpgraded``
- ``StoreTransaction/purchasedQuantity`` – the quantity for this purchase or seat-addition charge
- ``StoreTransaction/appAccountToken``
- ``StoreTransaction/appTransactionID`` – the related app acquisition identifier
- ``StoreTransaction/subscriptionGroupID``
- ``StoreTransaction/ownershipType`` / ``StoreTransaction/isFamilyShared`` / ``StoreTransaction/isAssigned`` – bought by this account, shared by a family member, or assigned as a seat
- ``StoreTransaction/environment`` – production, sandbox or Xcode
- ``StoreTransaction/reason`` – a purchase or a renewal
- ``StoreTransaction/offer`` – the offer applied to this transaction, if any
- ``StoreTransaction/billingPlanType`` – how the customer pays for the subscription
- ``StoreTransaction/commitmentInfo`` – the billing period within a subscription commitment
- ``StoreTransaction/multiSeatInfo`` – invitation management, price tiers, and any seat quantity revoked from the charge
- ``StoreTransaction/additionalTransactionReason`` – identifies a seat-addition charge when reported
- ``StoreTransaction/storefrontCountryCode``
- ``StoreTransaction/price`` / ``StoreTransaction/currencyCode`` – what the customer actually paid
- ``StoreTransaction/jwsRepresentation`` – the App Store's signed form, for your server to verify

> Tip: When only `id` and `productID` matter, the identity fields default sensibly — `originalID` falls back to `id` and `originalPurchaseDate` to `purchaseDate`. Every field added in 4.0 has a default too.

`revocationType` and `billingPlanType` come from StoreKit APIs added in OS 26.4. On earlier
26.x systems they are `nil`.

For Group Purchases, ``StoreTransaction/isGroupPurchase`` identifies a purchaser's group charge.
Use ``StoreTransaction/activeSeatCount(in:)`` with the verified current grants to account
for partial seat refunds. See <doc:GroupPurchases>.
For test and preview values, use the existing initializer with copy methods such as
``StoreTransaction/withMultiSeatInfo(_:)`` and ``StoreTransaction/withCommitmentInfo(_:)``.

## Open-ended kinds

``StoreTransaction/OwnershipType``, ``StoreEnvironment``, ``StoreTransaction/Reason``,
``StoreTransaction/RevocationReason``, ``StoreTransaction/RevocationType`` and
``StoreTransaction/BillingPlanType`` are `RawRepresentable` structs with static values, the
same shape StoreKit uses. A value a future StoreKit introduces is still representable, so
adding one is not a breaking change. Compare with `==` rather than `switch` exhaustively:

```swift
if transaction.environment == .sandbox {
    log("Sandbox purchase:", transaction.productID)
}
```

## Topics

### Subscription bundles

- ``StoreTransaction/bundleProductID``
- ``StoreTransaction/bundleSubscriptionGroupID``
- ``StoreTransaction/bundleTransactionID``
- ``StoreTransaction/bundleOriginalTransactionID``
- ``StoreTransaction/previousOriginalTransactionID``
- ``StoreTransaction/withBundleInfo(bundleProductID:bundleSubscriptionGroupID:bundleTransactionID:bundleOriginalTransactionID:previousOriginalTransactionID:)``

### Nested types

- ``StoreTransaction/Offer``
- ``StoreTransaction/OwnershipType``
- ``StoreTransaction/Reason``
- ``StoreTransaction/RevocationReason``
- ``StoreTransaction/RevocationType``
- ``StoreTransaction/BillingPlanType``
- ``StoreTransaction/CommitmentInfo``
- ``StoreTransaction/MultiSeatInfo``
- ``StoreTransaction/AdditionalTransactionReason``
