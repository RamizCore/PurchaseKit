import Testing
@testable import RKPurchaseKit

@Suite("Product catalog")
struct ProductCatalogTests {
    @Test("a partial response hides the omitted product from the catalog and purchase cache")
    func partialResponse() async {
        let manager = PurchasesManager(identifiers: ["a", "b", "a"], finishing: .automatic)
        let a = product("a")
        let b = product("b")

        await manager.applyProductCatalog([b, a])
        #expect(await manager.configuredProducts.map(\.productID) == ["a", "b"])
        #expect(await manager.unavailableProductIDs.isEmpty)
        #expect(await manager.availableCachedProduct(for: "b") != nil)

        await manager.applyProductCatalog([a])

        #expect(await manager.unavailableProductIDs == ["b"])
        #expect(await manager.productsCache["b"] != nil)
        #expect(await manager.availableCachedProduct(for: "b") == nil)
        #expect(await manager.configuredProducts.map(\.productID) == ["a"])
    }

    @Test("a reappearing product uses fresh metadata and retains its purchase flag")
    func reappearingProduct() async {
        let manager = PurchasesManager(identifiers: ["a", "b"], finishing: .automatic)
        let a = product("a")
        let b = product("b")
        await manager.applyProductCatalog([a, b])
        await manager.seedEntitlementCache(with: [b])
        await manager.applyProductCatalog([a])

        await manager.applyProductCatalog([product("b", displayName: "Updated B"), a])

        #expect(await manager.configuredProducts.map(\.productID) == ["a", "b"])
        #expect(await manager.unavailableProductIDs.isEmpty)
        let availableB = await manager.availableCachedProduct(for: "b")
        #expect(availableB?.displayName == "Updated B")
        #expect(availableB?.isPurchased == true)
    }

    @Test("an empty response hides every configured product and preserves entitlement metadata")
    func emptyResponse() async {
        let manager = PurchasesManager(identifiers: ["a", "b"], finishing: .automatic)
        let b = product("b")
        await manager.applyProductCatalog([product("a"), b])
        await manager.seedEntitlementCache(with: [b, product("legacy")])

        await manager.applyProductCatalog([])

        #expect(await manager.configuredProducts.isEmpty)
        #expect(await manager.unavailableProductIDs == ["a", "b"])
        #expect(await manager.availableCachedProduct(for: "a") == nil)
        #expect(await manager.availableCachedProduct(for: "b") == nil)
        #expect(await manager.productsCache["b"]?.isPurchased == true)
        #expect(await manager.productsCache["legacy"]?.isPurchased == true)
        #expect(await manager.availableCachedProduct(for: "legacy")?.isPurchased == true)
    }

    private func product(_ id: String, displayName: String? = nil) -> StoreProduct {
        StoreProduct(
            productID: id,
            type: .nonConsumable,
            displayName: displayName ?? id,
            description: "",
            price: 1,
            displayPrice: "$1.00",
            currencyCode: "USD"
        )
    }
}

private extension PurchasesManager {
    func seedEntitlementCache(with products: [StoreProduct]) {
        for product in products {
            productsCache[product.productID] = product.setPurchasingFlag(true)
        }
    }
}
