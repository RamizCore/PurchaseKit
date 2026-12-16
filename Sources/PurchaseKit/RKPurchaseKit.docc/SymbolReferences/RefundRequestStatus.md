# ``RefundRequestStatus``

How the customer left the refund sheet.

## Overview

The manager's `beginRefundRequest(for:in:)` takes a `UIWindowScene` on iOS, iPadOS,
Mac Catalyst and visionOS, or an `NSViewController` on macOS. Group subscriptions do
not support the in-app refund sheet. See <doc:GroupPurchases> for partial seat refunds.

- ``success`` – the customer submitted a request. It does not mean the refund was granted:
  the App Store decides later, and a granted refund arrives as a revoked transaction through
  ``PurchasesManager/transactionUpdates`` with ``StoreTransaction/revocationDate`` set.
- ``userCancelled`` – the customer closed the sheet without submitting.

## Topics

### Outcomes
- ``success``
- ``userCancelled``
