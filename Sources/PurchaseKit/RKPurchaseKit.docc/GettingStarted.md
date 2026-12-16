# Getting Started

Configure RKPurchaseKit, load your products and use verified purchases to grant access.

---
## 1  Configure the SDK <a id="configure"></a>

Call **once** at app launch (e.g. inside
`application(_:didFinishLaunchingWithOptions:)`):

```swift
import RKPurchaseKit

PurchasesManager.configure(identifiers: [
    "com.myapp.pro",
    "com.myapp.consumable.coin",
    "com.myapp.sub.premium.monthly",
    "com.myapp.sub.premium.yearly"
])
```

> Important: Reading ``PurchasesManager/shared`` before configuration traps in every build.
> Use ``PurchasesManager/resolved()`` if your code can run before configuration and handle
> ``PurchasesError/Code/notConfigured``.

---
## 2  Fetch products <a id="fetch-products"></a>

```swift
let products: [StoreProduct] =
    try await PurchasesManager.shared.requestProducts()
```

The manager can return cached products while it refreshes access in the background.
With a custom rule for cached non-renewing subscriptions, it refreshes access before
returning. Pass `includingCache: false` to refresh the catalog. A product omitted from a
successful response disappears from the paywall even if the customer still has access.

---
## 3  Make a purchase <a id="purchase"></a>

```swift
do {
    let (product, transaction) = try await PurchasesManager.shared
                        .purchase(productID: "com.myapp.pro")
    print("🎉 Purchased:", product.displayName, "transaction", transaction.id)
} catch PurchasesError.purchaseCancelled {
    // user tapped “Cancel” – usually no error UI needed
} catch {
    // handle / log other errors
}
```

The call throws ``PurchasesError``, whose ``PurchasesError/code`` names the failure, including
StoreKit's own such as ``PurchasesError/Code/networkUnavailable``. Match a code in a `catch`
clause as above, or bind the error and compare its code:
`catch let error as PurchasesError where error.code == .purchasePending`.

To buy for an account, buy several units, or apply an offer, pass ``PurchaseOptions``:

```swift
let options = PurchaseOptions(appAccountToken: user.id, quantity: 3)
let result = try await PurchasesManager.shared
    .purchase(productID: "com.myapp.consumable.coin", options: options)
```

---
## 4  Listen to purchase events

```swift
Task {
    for await event in PurchasesManager.shared.purchasedProducts {
        // hop to the main actor if you update UI
        await MainActor.run {
            print("✅ Entitlement updated:", event.product.productID)
        }
    }
}
```

`purchasedProducts` emits when a purchase or restore grants new access. Consumables keep
`isPurchased` false. Credit each consumable using its purchase transaction, including
deferred purchases delivered through ``PurchasesManager/transactionUpdates``.

---
## 5  Restore past purchases

```swift
try await PurchasesManager.shared.restore()
```

Provide an explicit “Restore Purchases” button if required by App Store Review.

---
## 6  Gate features by entitlement

Use current entitlements to unlock features (no receipt parsing needed):

```swift
let hasPro = await PurchasesManager.shared.hasEntitlement(for: "com.myapp.pro")

if hasPro {
    // unlock premium UI
}
```
When the answer needs a date, ask for the transaction instead. A free trial unlocked through
a non-consumable is the typical case: its end is computed from the purchase date, which comes
from the App Store, so it survives a reinstall and is the same on every device of the account.
```swift
if let trial = await PurchasesManager.shared.currentEntitlement(for: "com.myapp.trial") {
    let trialEnds = trial.purchaseDate.addingTimeInterval(14 * 24 * 60 * 60)
}
```
Or quickly check all entitled product identifiers:
```swift
let ids = await PurchasesManager.shared.entitlementProductIDs()
```
For a group subscription, ``StoreTransaction/isAssigned`` identifies an invited member.
Check `ownershipType == .purchased` before offering billing controls. To count seats across
charges, read ``PurchasesManager/currentEntitlements(for:)`` and follow <doc:GroupPurchases>.

### Non-renewing subscriptions

StoreKit can return a finished non-renewing subscription after its access period ends.
By default the manager accepts that transaction, preserving the behavior of 4.1.0.
If the app sells a 30-day pass, configure its access rule at launch.

```swift
PurchasesManager.configureWithNonRenewingEntitlement(identifiers: ["pass.30days"]) { transaction in
    Date.now < transaction.purchaseDate.addingTimeInterval(30 * 86_400)
}
```

The rule runs only for verified, unrevoked non-renewing subscriptions. Check the
transaction's product ID if the app sells several passes. The manager evaluates the
rule when processing a purchase or reading or refreshing entitlements. Recheck access
when the app resumes or the pass expires while the app stays open.
---
## 7  Work with subscription groups

List all active auto-renewable subscriptions:
```swift
let active = await PurchasesManager.shared.activeSubscriptions()
```
Read the highest active service level in the group. Level 1 ranks highest, including
during a grace period. If levels are equal or unknown, the latest expiration wins.
```swift
if let subscription = await PurchasesManager.shared.activeSubscription(inGroup: "com.myapp.subscriptions.premium") {
    print("Active plan:", subscription.displayName)
}
```

Use ``StoreProduct/subscriptionGroupID`` for the group configured in App Store Connect.
When choosing a renewal status among equal or unknown service levels, the manager
prefers a paid period over grace, then compares expiration dates.
```swift
if let status = try await PurchasesManager.shared
    .subscriptionStatus(inGroup: "com.myapp.subscriptions.premium"),
   status.transaction.ownershipType == .purchased, status.state == .inGracePeriod {
    // ask the customer to update their payment method
}
```

<doc:Subscriptions> covers status, intro-offer eligibility, promotional and win-back offers.

---
## 8  Server-verified consumables <a id="server-verified"></a>

When your **server** credits a purchase to an account - coins, tokens, credits - the device
must not finish the transaction before the server has accepted it. A finished consumable is
never redelivered, so finishing first and then losing the request to your server leaves the
customer charged with nothing to show for it.

Configure manual finishing and buy for the signed-in account:

```swift
PurchasesManager.configure(identifiers: ["com.myapp.coins.100"], finishing: .manual)

let (_, transaction) = try await PurchasesManager.shared
    .purchase(productID: "com.myapp.coins.100", appAccountToken: user.id)

try await api.creditPurchase(signed: transaction.jwsRepresentation!) // your server verifies the JWS
await PurchasesManager.shared.finish(transaction)                    // only after it accepted
```

Purchases that complete outside the call - Ask to Buy approvals, pending payments, the
unfinished ones replayed at launch - arrive through ``PurchasesManager/transactionUpdates``.
Handle them the same way, and drain ``PurchasesManager/unfinishedTransactions()`` at launch
and after sign-in so nothing a previous run missed is left behind. Mock the whole flow
through ``ServerVerifiedPurchasesProtocol``.

---
## 9  Testing & mocking

Depend on PurchasesProtocol in your app code and inject a mock in tests:
```swift
struct PurchasesMock: PurchasesProtocol {
    func requestProducts(includingCache: Bool) async throws -> [StoreProduct] { [] }
    func purchase(
        productID: String,
        options: PurchaseOptions
    ) async throws -> (product: StoreProduct, transaction: StoreTransaction) {
        throw PurchasesError(.purchaseCancelled)
    }
    func restore() async throws { }
    func hasEntitlement(for productID: String) async -> Bool { false }
    func entitlementProductIDs() async -> Set<String> { [] }
    func activeSubscriptions() async -> [StoreProduct] { [] }
    func activeSubscription(inGroup groupID: String) async -> StoreProduct? { nil }
    func subscriptionStatuses(inGroup groupID: String) async throws -> [StoreSubscriptionStatus] { [] }
    func isEligibleForIntroOffer(inGroup groupID: String) async -> Bool { true }
    func appPurchaseInfo() async throws -> AppPurchaseInfo { throw PurchasesError(.unsupported) }
}
```
`purchase(productID:)` is not a requirement: it calls `purchase(productID:options:)` with
``PurchaseOptions/none``, so the mock above answers both.

``PurchasesProtocol/currentEntitlement(for:)`` defaults to `nil`. For a mock with active
access, return a matching ``StoreTransaction`` and keep the Boolean and identifier
queries consistent with it. For multiple charges, also implement
``PurchasesProtocol/currentEntitlements(for:)``. See <doc:GroupPurchases> for fixtures.

---
## 10  Concurrency notes

PurchasesManager is an actor, so its API is thread-safe by design.
Update UI on the main actor when reacting to events.
---
## Next steps

* Browse Quick Help in Xcode or open the full API map:
  <doc:PurchasesManager>.
* For unit tests, depend on ``PurchasesProtocol`` instead of the concrete manager.
* Check **Overview** for feature list and platform requirements.
* For upgrades from 3.x or an earlier 4.x release, read <doc:MigratingTo4>.

Happy shipping 🚀
