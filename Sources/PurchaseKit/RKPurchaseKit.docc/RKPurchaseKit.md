# ``RKPurchaseKit``

@Metadata {
    @DisplayName("PurchaseKit")
    @SupportedLanguage(swift)
    @Available(iOS, introduced: "26.0")
    @Available(tvOS, introduced: "26.0")
    @Available(macOS, introduced: "26.0")
    @Available(macCatalyst, introduced: "26.0")
    @Available(watchOS, introduced: "26.0")
    @Available(visionOS, introduced: "26.0")
    @PageColor(green)
}

`RKPurchaseKit` is a lightweight, actor-based convenience layer on top of **StoreKit 2**.

@Links(visualStyle: detailedGrid) {
    - <doc:GettingStarted>
    - <doc:Subscriptions>
    - <doc:GroupPurchases>
    - <doc:MigratingTo4>
}

## Features

- Actor-based, Swift Concurrency–first API
- Product caching with entitlement refreshes
- Purchase & restore flows with typed errors - StoreKit's own errors arrive as ``PurchasesError`` codes, matched with `catch PurchasesError.purchaseCancelled`
- **Purchase options**: account token, quantity, promotional and win-back offers - ``PurchaseOptions``
- Live transaction listening via `AsyncStream`
- **Entitlement helpers**:
  - ``PurchasesManager/hasEntitlement(for:)``
  - ``PurchasesManager/currentEntitlement(for:)`` - the entitling transaction, with its dates
  - ``PurchasesManager/currentEntitlements(for:)`` for all grants, including seat additions
  - ``PurchasesManager/entitlementProductIDs()``
  - ``PurchasesManager/activeSubscriptions()``
  - ``PurchasesManager/activeSubscription(inGroup:)``
- **Subscription status**: renewal info, grace period and billing retry, intro-offer
  eligibility and live status updates - ``StoreSubscriptionStatus``,
  ``PurchasesManager/subscriptionStatusUpdates``
- **Group Purchases** with Apple-managed invitations, seat-based pricing, and current and
  scheduled renewal quantities in 4.2.0. See <doc:GroupPurchases>.
- Simple value model: ``StoreProduct`` (with ``StoreProduct/subscriptionGroupID``, price
  currency, subscription period and ``SubscriptionOffer``s) and ``StoreTransaction``
- **Server-verified consumables**: buy with an `appAccountToken`, send
  ``StoreTransaction/jwsRepresentation`` to your server and finish only after it accepts -
  ``FinishPolicy/manual``, ``ServerVerifiedPurchasesProtocol``
- App purchase info from `AppTransaction` - ``AppPurchaseInfo``
- Mockable through ``PurchasesProtocol``: every model has a public initializer

## Requirements

- iOS 26 / iPadOS 26 / Mac Catalyst 26 / macOS 26 / tvOS 26 / watchOS 26 / visionOS 26
- Swift 6.2 tools or later (Xcode 26), StoreKit 2
- The Xcode 27.3 SDK enables the new StoreKit APIs for Group Purchases, offer-code redemption
  with a returned transaction, and bundle metadata. Each feature has its own runtime
  requirements. See <doc:GroupPurchases> and <doc:Subscriptions>.
- OS 26.4 adds subscription pricing terms and billing plans. Optional StoreKit fields such
  as ``StoreTransaction/revocationType`` and ``StoreTransaction/billingPlanType`` are `nil`
  on earlier systems.

## Notes

- Entitlement state is derived from `Transaction.currentEntitlements` and reflected in ``StoreProduct/isPurchased``.
- The manager refreshes entitlements after fetching products and after ``PurchasesManager/restore()``.
- When you update UI from callbacks or streams, hop to `MainActor`.
- For upgrades from 3.x or an earlier 4.x release, start with <doc:MigratingTo4>.

## Topics

### Essentials

- <doc:GettingStarted>
- <doc:Subscriptions>
- <doc:GroupPurchases>
- <doc:MigratingTo4>

### Purchasing

- ``PurchasesManager``
- ``PurchasesProtocol``
- ``ServerVerifiedPurchasesProtocol``
- ``PurchaseOptions``
- ``FinishPolicy``
- ``PurchasesError``

### Products and transactions

- ``StoreProduct``
- ``StoreBundledSubscription``
- ``StorePricingTerms``
- ``ProductType``
- ``StoreTransaction``
- ``StoreEnvironment``
- ``PurchasedProductEvent``
- ``AppPurchaseInfo``
- ``RefundRequestStatus``

### Subscriptions

- ``StoreSubscriptionStatus``
- ``SubscriptionOffer``
- ``StoreSubscriptionPeriod``
