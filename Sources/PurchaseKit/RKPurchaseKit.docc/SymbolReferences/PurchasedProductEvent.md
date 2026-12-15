# ``PurchasedProductEvent``

A notification emitted on ``PurchasesManager/purchasedProducts`` when a purchase or restore grants new access.

Consumables never appear here. Credit them from the transaction returned by the purchase
or delivered through ``PurchasesManager/transactionUpdates`` for a deferred purchase.

Its ``PurchasedProductEvent/product`` is the ``StoreProduct`` that has just become entitled.

## Topics

### Properties

- ``PurchasedProductEvent/product``
