# PaywallDemo

A small SwiftUI paywall built on [RKPurchaseKit](../../README.md) 4.2. It shows that a paywall
has more to say than "subscribed or not": the App Store reports five subscription states, and
each one deserves its own screen.

| State | Access | What the paywall does |
|---|---|---|
| Subscribed | yes | Shows the renewal date and marks the current plan. |
| Grace period | yes | "Payment issue, update by <date>". Access is kept; the purchase button becomes *Update Payment Method*. |
| Billing retry | no | "Premium is paused". No plans are offered (that would sell a duplicate subscription); one button opens Apple's subscription settings. |
| Expired | no | Depends on the reason: cancelled by the customer → win-back offer; billing error → "your payment didn't go through" plus a promotional offer; declined price increase → its own message. |
| Revoked | no | "Access removed": the purchase was refunded. |

| New customer | Grace period | Billing retry | Expired, cancelled |
|---|---|---|---|
| ![New customer with a free trial](Screenshots/1-new-customer.png) | ![Grace period](Screenshots/2-grace-period.png) | ![Billing retry](Screenshots/3-billing-retry.png) | ![Expired with a win-back offer](Screenshots/4-expired-win-back.png) |

The screenshots are taken in demo mode (see below).

## Run it

1. Open `PaywallDemo.xcodeproj` in Xcode 26 or later.
2. Pick an iPhone simulator and press **Run**.

The shared `PaywallDemo` scheme loads `PaywallDemo.storekit` in its Run action, so StoreKit
serves the products locally. There is no App Store Connect setup, no sandbox account and no
signing team to choose. The file defines:

- the **Premium** subscription group: *Premium Monthly* ($4.99/month, with a promotional offer
  and a win-back offer) and *Premium Yearly* ($39.99/year, with a 3-day free trial),
- **100 Coins**, a consumable,
- **Lifetime Unlock**, a non-consumable,
- Billing Grace Period turned on.

An app installed and launched outside Xcode (for example through `simctl` or TestFlight)
uses the App Store in Live mode. If it finds none of these products, the "No Products"
screen offers a way into demo mode.

### Automated tests

Select an iPhone simulator running iOS 27.3 or later in Xcode 27.3 or later and press
**Test** (⌘U). The shared scheme runs both test targets. From the repository root, with
`SIMULATOR_UDID` set to the simulator identifier, run

```sh
xcodebuild test -project Examples/PaywallDemo/PaywallDemo.xcodeproj \
  -scheme PaywallDemo -destination "platform=iOS Simulator,id=$SIMULATOR_UDID" \
  -parallel-testing-enabled NO
```

The hosted integration tests load the bundled `PaywallDemo.storekit` into `SKTestSession`
before configuring the manager. They require a verified `.xcode` app transaction, then check
two consumable purchases and subscription restoration. With `.manual` finishing, each
transaction must enter the unfinished queue and leave it after `finish(_:)`.
UI tests use simulated customer data for invitations, assigned access and monthly billing.
No Sandbox account is needed.

### Demo mode

The theater-mask menu in the toolbar switches the paywall between **Live StoreKit** and a
simulated customer in each state: new customer, subscribed, grace period, billing retry,
expired (cancelled), expired (billing error), revoked, group owner and assigned member. Demo mode swaps
`PurchasesManager.shared` for `DemoPurchases`, a mock that conforms to `PurchasesProtocol`
and is built entirely from the kit's public model initializers. The screen code is identical
in both modes.

The mock behaves, it does not just pose: buying a plan subscribes, and *Update Payment
Method* pretends the customer fixed their card, so a grace-period or billing-retry banner
turns into "Premium is active" through `subscriptionStatusUpdates`, the same way a real
recovery arrives.

The menu also has **Simulate Ask to Buy**, which sets
`PurchaseOptions.simulatesAskToBuyInSandbox` on every purchase to show the pending message.

To start in a given state, pass a launch argument, for example in the scheme's Run options or
with `simctl launch`:

```text
-DemoScenario gracePeriod
```

Values: `live`, `newCustomer`, `subscribed`, `gracePeriod`, `billingRetry`,
`expiredCancelled`, `expiredBillingError`, `revoked`, `groupOwner`, `assignedMember`.

The same mock drives the SwiftUI previews in `PaywallView.swift`, one per state.

### Try group purchases and monthly instalments

| Start in demo mode | What to try |
|---|---|
| **New Customer** | Buy an individual plan, or choose **Buy for a Group** below Premium Monthly. The group selector shows the total for all seats over one billing period. A successful group purchase opens the owner view. |
| **Group Owner** | Compare the three active seats ($10.97/month at current prices) with the two scheduled for renewal ($7.98/month). **Add Seats** starts at four seats and shows the full monthly price of $13.96. Apple calculates the mid-period charge in the purchase confirmation. **Manage Invitations** previews where the system invitation sheet opens. |
| **Assigned Member** | Premium is unlocked through the organizer. The member sees the shared access message and features. Billing and invitation controls belong to the owner. |
| **New Customer** | Choose **Pay Monthly with a Commitment** below Premium Yearly. The review shows $3.99 per month and a total commitment of $47.88 for one year. Continuing passes `PurchaseOptions.billingPlanType = .monthly`. |

These group prices and billing terms are simulated fixtures. In Live StoreKit the app reads the returned product's pricing terms, active entitlements and verified renewal information. Group purchase controls require seat pricing from the store. On iOS 27.3 or later with a compatible SDK, the owner can open Apple's invitation sheet for an Apple-managed group transaction. Demo mode displays an explanation of the sheet and creates no invitations.

### Reproduce the states with real StoreKit

With the app running from Xcode in **Live StoreKit** mode:

1. Buy a plan in the app.
2. Open `PaywallDemo.storekit` and turn on **Editor → Enable Billing Retry on Renewal**. With
   **Editor → Subscription Renewal Rate** set to a fast rate, the next renewal fails within
   seconds. Billing Grace Period is already on in this file, so the subscription first enters
   the **grace period**, then **billing retry** once the grace period ends.
3. Open **Debug → StoreKit → Manage Transactions** to drive the rest from the transaction
   list: resolve the billing issue to recover the subscription, cancel it to let it **expire**
   with `autoRenewDisabled`, or refund it to see it **revoked**.

The paywall listens to `subscriptionStatusUpdates`, `purchasedProducts` and live
`transactionUpdates`. A seat refund can change the count while access remains active.

## Where each API is used

| API | Where |
|---|---|
| `PurchasesManager.configure(identifiers:)` | `PaywallDemoApp.swift`, once at launch |
| `PurchasesProtocol` | `PurchasesBackend.swift` refines it with the two streams and `showManageSubscriptions(in:groupID:)`; `DemoPurchases.swift` conforms |
| `requestProducts(includingCache: false)` | `PaywallModel.load()` |
| `StoreProduct.displayPrice`, `subscriptionPeriod`, `introductoryOffer` | `ProductViews.swift`, phrased by `OfferText.swift` ("3 days free, then $39.99/year") |
| `isEligibleForIntroOffer(inGroup:)` | `PaywallModel.refreshStatus()`; the trial is advertised only to eligible customers |
| `subscriptionStatus(inGroup:)`, `StoreSubscriptionStatus` | `PaywallModel.refreshStatus()`, decided in `SubscriptionBanner.swift` |
| `subscriptionStatusUpdates`, `purchasedProducts`, `transactionUpdates` | `PaywallModel.observeChanges()` |
| `purchase(productID:options:)`, `PurchaseOptions` | `PaywallModel.purchase(_:offer:)`: win-back (`winBackOfferID`), promotional (`promotionalOffer`), Ask to Buy (`simulatesAskToBuyInSandbox`) |
| `catch PurchasesError.purchaseCancelled` / `.purchasePending` | `PaywallModel.purchase(_:offer:)`: cancel is silent, pending shows a message, anything else shows `localizedDescription` |
| `pricingTerms`, `supportsMultiSeatPurchase`, `totalPrice(forSeats:)` | `GroupPurchaseViews.swift` shows instalments, commitments and the full-period seat price |
| `currentEntitlements(for:)`, `activeSeatCount(in:)`, `renewalQuantity` | `PaywallModel.swift` and `GroupOwnerView` distinguish current access from the next renewal |
| `presentMultiSeatInvitationSheet(for:from:)` | `PurchasesBackend.swift` presents invitations for the owner's Apple-managed group |
| `restore()` | `PaywallModel.restore()` |
| `showManageSubscriptions(in:groupID:)` | `PaywallModel.manageSubscription()`, from the grace-period and billing-retry banners |
| `entitlementProductIDs()` | `PaywallModel.refreshStatus()`, for the lifetime unlock |

Promotional offers need a signature from your server, made with your In-App Purchase key,
which must never ship in an app. `PromotionalOfferSigner` in `PaywallModel.swift` marks that
spot: in demo mode it returns a placeholder, in live mode it explains what is missing. See
[Subscriptions](../../Sources/PurchaseKit/RKPurchaseKit.docc/Subscriptions.md) for the full
flow.
