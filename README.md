# RKPurchaseKit

[![Swift versions](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FRamizCore%2FPurchaseKit%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/RamizCore/PurchaseKit)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2FRamizCore%2FPurchaseKit%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/RamizCore/PurchaseKit)
[![XERJ Corpus Hub contributor](https://hub.xerj.org/contributors/Ramiz69/badge.svg)](https://hub.xerj.org/contributors/Ramiz69)

RKPurchaseKit wraps StoreKit 2 with async purchase calls, verified transactions and
live entitlement updates for Swift apps.

[Release 4.2.0](https://github.com/RamizCore/PurchaseKit/releases/tag/4.2.0) ·
[Getting started](https://ramizcore.github.io/PurchaseKit/documentation/rkpurchasekit/gettingstarted/) ·
[Group Purchases](https://ramizcore.github.io/PurchaseKit/documentation/rkpurchasekit/grouppurchases/)

## 📦 Installation

### Swift Package Manager

Add the repository URL to your Xcode project.

```text
https://github.com/RamizCore/PurchaseKit.git
```

For Swift Package Manager, add this dependency to `Package.swift`.

```swift
.package(url: "https://github.com/RamizCore/PurchaseKit.git", from: "4.2.0")
```

### ✅ Features
- async/await API
- actor-based PurchasesManager
- Typed errors: StoreKit failures arrive as `PurchasesError` codes (`networkUnavailable`, `purchaseNotAllowed`, …), matched with `catch PurchasesError.purchaseCancelled`
- Purchase options: account token, quantity, promotional offers (server-signed JWS), win-back offers
- Subscription status: renewal info, grace period and billing retry, intro-offer eligibility, live status updates
- Dated entitlements: `currentEntitlement(for:)` returns the transaction behind an entitlement, e.g. to compute when a trial ends
- Group Purchases with Apple-managed invitations, seat pricing and seat entitlements (4.2.0)
- Monthly billing with an annual commitment, code redemption, and retention offer metadata (4.2.0)
- Subscription bundles and suites (`ProductType.isAutoRenewableSubscription`), with bundle component and renewal metadata in 4.2.0
- Server-verified purchases with manual finishing
- App purchase info (`AppTransaction`) for paid-to-free migrations
- Every model has a public initializer, so `PurchasesProtocol` is fully mockable
- DocC documentation
- Support for iOS, macOS, Mac Catalyst, tvOS, watchOS, visionOS (26 and later)

### 🔁 Subscription status

```swift
let purchases = PurchasesManager.shared

if let status = try await purchases.subscriptionStatus(inGroup: "com.myapp.subscriptions.premium"),
   status.transaction.ownershipType == .purchased {
    switch status.state {
    case .inGracePeriod, .inBillingRetryPeriod:
        showUpdatePaymentBanner()          // the renewal payment failed
    case .subscribed where status.renewalInfoJWS != nil && !status.willAutoRenew:
        showResubscribeHint()              // turned off auto-renew
    default:
        break
    }
}

Task {
    for await status in purchases.subscriptionStatusUpdates {
        await model.apply(status)          // renewals, expirations, plan changes
    }
}
```

When a customer has both a personal plan and a family-shared plan, the highest active
service level wins, including during a grace period. Level 1 is the highest. If levels
are equal or unavailable, `activeSubscription(inGroup:)` uses the latest expiration.
`subscriptionStatus(inGroup:)` prefers a paid period over grace, then the latest expiration.

Before showing a free trial, ask `isEligibleForIntroOffer(inGroup:)`. Promotional offers are
signed on your server and passed in `PurchaseOptions(promotionalOffer:)`; win-back offers come
from `StoreProduct.winBackOffers` and need no signature.

### Group Purchases in 4.2.0

Selling seats and presenting Apple's invitation and data-sharing consent sheets require the
Xcode 27.3 SDK and iOS, iPadOS, Mac Catalyst, or macOS 27.3 or later. The sheet methods have
`@available` annotations. Enable the sales UI when the OS supports it and
`product.supportsMultiSeatPurchase == true`. With a valid product, attempting a seat purchase
on an older OS or from an older SDK throws `PurchasesError(.unsupported)`. Invited members
can use their verified `.assigned` entitlement on every OS the package supports. They can
check ordinary access with `hasEntitlement(for:)` and recognize it with `transaction.isAssigned`.

To grow a group from three seats to five, pass the desired total (`seats: 5`). After the
purchase, use the complete entitlement list to count active seats.

```swift
let (_, addition) = try await purchases.purchase(
    productID: team.productID,
    options: PurchaseOptions(seats: 5)
)
let grants = await purchases.currentEntitlements(for: team.productID)
if let activeSeats = addition.activeSeatCount(in: grants) {
    print("Active seats", activeSeats)
}
```

`purchasedQuantity` describes one charge. In this example the mid-period charge covers two
extra seats, and `activeSeatCount(in:)` combines it with the three already paid for. It deducts
seats reported in `multiSeatInfo.revokedSeatQuantity` after a partial refund. Use
`StoreSubscriptionStatus.renewalQuantity` to show the number set for the next renewal.
`team.totalPrice(forSeats: 5)` gives the regular full-period price across the pricing tiers.
For example, three seats at $10 plus two at $8 cost $46 for the full period. Apple calculates
the prorated amount for the two added seats in the purchase confirmation.

For an active owner with `multiSeatInfo?.invitationManagement == .apple`, call
`presentMultiSeatInvitationSheet(for:from:)` with the presenting `UIViewController` or
`NSWindow`. The purchase can suppress the automatic invitation sheet by setting
`PurchaseOptions.suppressMultiSeatInvitationSheet`. The separate
`presentMultiSeatDataSharingConsentSheet(for:from:)` asks an eligible owner to share group data
with the developer. `.presented` reports that the sheet opened, and `.alreadyConsented` reports
that StoreKit skipped it because consent already exists.

See [Group Purchases](Sources/PurchaseKit/RKPurchaseKit.docc/GroupPurchases.md) for a Sandbox
checklist, fixture examples, and the server boundary.

### Other subscription APIs in 4.2.0

- On OS 26.4 and later, use `StoreProduct.pricingTerms` to display the monthly instalment
  and annual commitment total. Select an offered plan with `options.billingPlanType = .monthly`.
- With the Xcode 27.3 SDK, `presentOfferCodeRedeemSheet(from:options:)` returns a verified
  `StoreTransaction` on OS 27.0 and later on UIKit platforms that support the method and on
  macOS. With `.manual`, send its JWS to your server and finish after acceptance. Process
  sheet results, transaction updates, and unfinished transactions through one idempotent
  delivery path keyed by transaction ID. Apply later changes to an existing transaction,
  including refunds.
- `StoreTransaction.offer` and `StoreSubscriptionStatus.offer` can describe retention offers.
  `StoreProduct.bundledSubscriptions` lists the components of a subscription bundle. Bundles
  and suites both count as auto-renewable subscriptions.
- `appTransactionID` on app purchase info, transactions and renewal status associates the
  app acquisition with its purchases. Use `StoreTransaction.id` to identify a purchase and
  `appAccountToken` to associate it with a signed-in account in your service.
- Existing public initializers and mock conformers still compile. Build fixture values with
  public initializers and enrich them with methods such as `withPricingTerms(_:)`,
  `withMultiSeatInfo(_:)`, and `withRenewalQuantity(_:)`. Implement `currentEntitlements(for:)`
  in fixtures that need to return several charges for one product.

### Non-renewing subscriptions

StoreKit keeps the latest non-renewing transaction even after a pass expires. By default
RKPurchaseKit accepts it as in 4.1.0. To enforce a 30-day pass, supply the rule at launch.

```swift
PurchasesManager.configureWithNonRenewingEntitlement(identifiers: ["pass.30days"]) { transaction in
    Date.now < transaction.purchaseDate.addingTimeInterval(30 * 86_400)
}
```

Only verified, unrevoked non-renewing subscriptions reach this rule. Recheck access
when the app resumes or the pass expires. There is no background expiration timer.

### 🧾 Server-verified consumables

Consumables keep `isPurchased` false and never emit on `purchasedProducts`. Use the
transaction returned by each purchase and handle deferred purchases via `transactionUpdates`.

If your server credits purchases to an account, finish transactions only after it has
accepted them - a finished consumable is never redelivered:

```swift
PurchasesManager.configure(identifiers: ["com.myapp.coins.100"], finishing: .manual)

let (_, transaction) = try await PurchasesManager.shared
    .purchase(productID: "com.myapp.coins.100", appAccountToken: user.id)
try await api.creditPurchase(signed: transaction.jwsRepresentation!)
await PurchasesManager.shared.finish(transaction)
```

Also handle `transactionUpdates` (Ask to Buy, pending payments, replays at launch) and drain
`unfinishedTransactions()` at launch. The default finishing policy remains `.automatic`.
When upgrading from 4.1.0 or earlier, move any consumable credits out of
`purchasedProducts`. Deduplicate by transaction ID across all delivery paths.

### 🕶 visionOS

StoreKit has no scene-less purchase call on visionOS, so `purchase(productID:)` is not available there. Use `purchase(productID:confirmIn:)` and pass the scene the customer is interacting with:

```swift
let result = try await PurchasesManager.shared.purchase(productID: "pro.monthly", confirmIn: scene)
```

In SwiftUI, StoreKit's `PurchaseAction` from the environment resolves the scene for you.

### ⚠️ Migrating to 4.0

Call sites mostly compile unchanged. What breaks:

- **`ProductType` is a struct** with StoreKit's raw values, so a kind Apple adds later is no longer a breaking change. A `switch` over it needs a `default` branch; `ProductType.unknown` is gone (an unfamiliar kind keeps its raw value instead); `subscriptionBundle` and `subscriptionSuite` are new.
- **`PurchasesError` is a struct with a `code`**, like `CocoaError`. `catch PurchasesError.purchaseCancelled` still works; read details with `catch let error as PurchasesError where error.code == .invalidProductID` and `error.productID` / `error.offerID` / `error.underlyingError`. A `switch` goes over `error.code` and needs a `default` branch. Throw it as `PurchasesError(.invalidProductID, productID: id)`.
- **StoreKit errors are now `PurchasesError`.** A `catch let error as StoreKitError` no longer matches; catch the code instead (`.networkUnavailable`, `.purchaseNotAllowed`, …). The StoreKit error is kept as `underlyingError`.
- **`StoreTransaction(…)`** requires `productType:` after `productID:`.
- **`PurchasesProtocol` mocks** implement `purchase(productID:options:)` instead of `purchase(productID:)`, plus `subscriptionStatuses(inGroup:)`, `isEligibleForIntroOffer(inGroup:)` and `appPurchaseInfo()`. `ServerVerifiedPurchasesProtocol` no longer requires `purchase(productID:appAccountToken:)`; both short forms are extension methods now.
- **`StoreProduct(…)`** requires `currencyCode:` after `displayPrice:`.
- **`activeSubscriptions()`** now includes subscription bundles and suites.

See [Migrating to PurchaseKit 4](https://ramizcore.github.io/PurchaseKit/documentation/rkpurchasekit/migratingto4/) for code examples and the 4.2 upgrade checklist.

### ⚠️ Migrating to 3.0

**From 2.0** — one change affects you:

- **`purchase(productID:)` returns a `StoreTransaction`** instead of a raw `StoreKit.Transaction`. The fields you were reading are on it under the same names, and the raw value is still available as `.transaction`. `StoreKit.Transaction` has no public initializer, so while `purchase` returned one, a stand-in implementation could only throw and never represent a successful purchase — which defeated the point of having a protocol to mock.

**From 1.x** — everything in 2.0 applies as well:

- **Platforms** now start at iOS/macOS/tvOS/watchOS/visionOS **26**. Earlier releases are no longer supported; stay on 1.0.6 if you need them.
- **`StoreProduct.product` is now optional.** It is `nil` on values you build yourself, because `StoreKit.Product` cannot be constructed outside StoreKit. There is now a public initializer taking the fields directly, so `PurchasesProtocol` can be mocked in tests and previews.
- **`ProductType` gained `unknown`** and `PurchasesError` gained `unhandledPurchaseResult`. Exhaustive `switch` statements over either need a new branch. A StoreKit product type this SDK does not recognise now reports `unknown` instead of silently passing as `nonConsumable`.
- **`purchasedProducts` no longer replays past events.** Every access returns a fresh stream, so several observers can watch at once — previously two `for await` loops split the events between them and each missed the rest. Read current state with `hasEntitlement(for:)` or `requestProducts(includingCache:)` when a subscriber starts.
- **`requestProducts()` with no arguments** is now a distinct overload on `PurchasesProtocol`. Calls are unchanged; only a conformer that relied on the default implementation is affected, and that case no longer compiles rather than recursing forever at runtime.
- `PurchasesError` now conforms to `Equatable` and `LocalizedError`, and `PurchasesManager.resolved()` returns the singleton by throwing `notConfigured` instead of trapping like `shared`.

### 📱 Example app

Open [PaywallDemo](Examples/PaywallDemo) in Xcode and press Run to try purchases with
the local StoreKit configuration. The demo menu simulates group owners, assigned
members, monthly commitments and subscription recovery. The [automated tests](Examples/PaywallDemo/README.md#automated-tests)
cover local transactions, restoration and the paywall UI.

### 📚 Documentation

- 🧭 [Online documentation →](https://ramizcore.github.io/PurchaseKit/documentation/rkpurchasekit/)
- 🛠 In Xcode: `Product > Build Documentation`

### 📄 License

```text
MIT © Ramiz Kichibekov
```
