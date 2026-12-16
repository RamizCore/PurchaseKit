# ``AppPurchaseInfo``

How and when the customer got the app itself, read from StoreKit's `AppTransaction`.

## Overview

Use it to reward customers who paid for the app before it moved to in-app purchases:
``originalAppVersion`` is the version they first downloaded.

```swift
let info = try await PurchasesManager.shared.appPurchaseInfo()
if info.originalAppVersion.compare("2.0", options: .numeric) == .orderedAscending {
    unlockLegacyPro()
}
```

On iOS and visionOS, ``originalAppVersion`` and ``appVersion`` are the build number
(`CFBundleVersion`); on macOS they are the marketing version (`CFBundleShortVersionString`).
In the sandbox the original version is always `"1.0"`.

Send ``jwsRepresentation`` to your server when the decision should not rest on the device.
Use ``appTransactionID`` to relate this app acquisition to the identifier carried by
``StoreTransaction/appTransactionID`` and ``StoreSubscriptionStatus/appTransactionID``.
The manager reads the identifier on every supported OS. The public initializer leaves it
`nil` until a test or preview supplies one with ``withAppTransactionID(_:)``.

With the Xcode 27.3 SDK on OS 27 or later, ``storeType`` identifies a consumer, education
or enterprise acquisition. On OS 26 it stays `nil`. Treat that value as unknown.

## Topics

### Purchase
- ``originalAppVersion``
- ``originalPurchaseDate``
- ``appVersion``
- ``appTransactionID``

### Environment
- ``environment``
- ``storeType``
- ``StoreType``

### Tests and previews
- ``withAppTransactionID(_:)``
- ``withStoreType(_:)``

### Server verification
- ``jwsRepresentation``
