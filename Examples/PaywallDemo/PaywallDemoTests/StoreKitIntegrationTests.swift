import Foundation
import RKPurchaseKit
import StoreKitTest
import Testing

/// Each case owns the host application's local StoreKit transaction database until it finishes.
@Suite(.serialized, .timeLimit(.minutes(2)))
struct StoreKitIntegrationTests {
    private final class BundleMarker {}

    private static let coins = "dev.purchasekit.coins.100"
    private static let monthly = "dev.purchasekit.premium.monthly"
    private static let localManager = PurchasesManager.configure(identifiers: [coins, monthly], finishing: .manual)

    private let session: SKTestSession
    private let manager: PurchasesManager

    init() async throws {
        try #require(ProcessInfo.processInfo.arguments.contains("-StoreKitIntegrationTests"))
        let configuration = try #require(Bundle(for: BundleMarker.self).url(
            forResource: "PaywallDemo", withExtension: "storekit"
        ))
        session = try SKTestSession(contentsOf: configuration)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        session.timeRate = .realTime
        // Static initialization starts the listeners once, after the session is installed.
        manager = Self.localManager
        let appPurchase = try await manager.appPurchaseInfo()
        try #require(appPurchase.environment == .xcode, "Purchases require local StoreKit testing.")
        #expect(appPurchase.appTransactionID != nil)
        if #available(iOS 27, *) {
            #expect(appPurchase.storeType == .consumer)
        }
    }

    /// Check both transitions in the local queue. A second purchase while the first
    /// is unfinished can redeliver it instead of creating a new transaction.
    private func deliver(_ transaction: StoreTransaction) async throws {
        try #require(transaction.environment == .xcode)
        try #require(transaction.jwsRepresentation?.isEmpty == false)
        try await waitForQueue(transaction.id, present: true)
        await manager.finish(transaction)
        try await waitForQueue(transaction.id, present: false)
    }

    private func waitForQueue(_ id: UInt64, present: Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while await manager.unfinishedTransactions().contains(where: { $0.id == id }) != present {
            try #require(ContinuousClock.now < deadline, "Timed out waiting for transaction \(id), expected present: \(present)")
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    @Test func consumableCanBePurchasedTwiceWithoutGrantingAnEntitlement() async throws {
        defer { session.clearTransactions() }
        let coins = Self.coins
        let catalog = try await manager.requestProducts(includingCache: false)
        try #require(catalog.first { $0.productID == coins }?.type == .consumable)

        let token = UUID()
        let options = PurchaseOptions(appAccountToken: token)
        let first = try await manager.purchase(productID: coins, options: options)
        try await deliver(first.transaction)
        let second = try await manager.purchase(productID: coins, options: options)
        try await deliver(second.transaction)

        #expect(first.transaction.id != second.transaction.id)
        for transaction in [first.transaction, second.transaction] {
            #expect(transaction.productID == coins)
            #expect(transaction.appAccountToken == token)
        }
        #expect(session.allTransactions().filter { $0.productIdentifier == coins }.count == 2)
        #expect(await manager.hasEntitlement(for: coins) == false)
    }

    @Test func subscriptionAppearsInStatusAndRestoredEntitlements() async throws {
        defer { session.clearTransactions() }
        let monthly = Self.monthly
        let products = try await manager.requestProducts(includingCache: false)
        let plan = try #require(products.first { $0.productID == monthly })
        let group = try #require(plan.subscriptionGroupID)
        #expect(await manager.hasEntitlement(for: monthly) == false)

        let purchase = try await manager.purchase(productID: monthly)
        try await deliver(purchase.transaction)
        try await manager.restore()
        let entitlement = await manager.currentEntitlement(for: monthly)
        #expect(entitlement?.id == purchase.transaction.id)
        #expect(await manager.currentEntitlements(for: monthly).map(\.id) == [purchase.transaction.id])
        let status = try await manager.subscriptionStatus(inGroup: group)
        #expect(status?.state == .subscribed)
        #expect(status?.transaction.originalID == purchase.transaction.originalID)
        #expect(status?.willAutoRenew == true)
        #expect(status?.renewalPrice == plan.price)
        #expect(status?.currencyCode == plan.currencyCode)
        #expect(status?.appTransactionID == purchase.transaction.appTransactionID)
    }
}
