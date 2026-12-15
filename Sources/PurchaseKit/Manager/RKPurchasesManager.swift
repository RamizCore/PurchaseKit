//
//  RKPurchasesManager.swift
//  RKPurchaseKit
//
//  Created by Ramiz Kichibekov on 11.05.2025.
//

import Foundation
import StoreKit
import Synchronization
#if os(visionOS)
public import UIKit
#endif

/// ``PurchasesManager`` – entry point to `RKPurchaseKit`.
///
/// The manager is an `actor` and is therefore safe to use from concurrent contexts.
/// It holds a product cache, listens for `Transaction.updates` and subscription status
/// updates, and exposes a simple API for fetching products, purchasing, restoring, and
/// querying current entitlements and subscription state.
/// See <doc:PurchasesManager> for the overview.
///
/// Split across files by topic: subscriptions live in `RKPurchasesManager+Subscriptions.swift`
/// and the scene-based App Store sheets in `RKPurchasesManager+StoreSheets.swift`. The state
/// they share is therefore `internal` rather than `private`.
public actor PurchasesManager: ServerVerifiedPurchasesProtocol {

    // MARK: Properties

    /// Global singleton configured via ``configure(identifiers:finishing:)``.
    public nonisolated static var shared: PurchasesManager {
        guard let instance = storage.withLock({ $0 }) else {
            fatalError("❗️ PurchasesManager.configure(identifiers:) must be called before first use.")
        }

        return instance
    }
    /// The configured singleton, without trapping when there is none.
    ///
    /// ``shared`` is the convenient form and treats a missing configuration as a programmer
    /// error. Use this where the caller can react instead — a plug-in surface, or a path
    /// that may run before ``configure(identifiers:finishing:)``.
    ///
    /// - Throws: ``PurchasesError/Code/notConfigured``.
    public nonisolated static func resolved() throws -> PurchasesManager {
        guard let instance = storage.withLock({ $0 }) else {
            throw PurchasesError(.notConfigured)
        }

        return instance
    }
    /// Async stream of purchase events emitted when a product becomes entitled.
    ///
    /// You can `for await` this stream to reactively update UI or unlock features.
    /// Consumables never grant an entitlement. Use the transaction returned by
    /// `purchase` or delivered through ``transactionUpdates`` to credit each purchase.
    ///
    /// Every access returns a fresh stream that receives every event, so several observers
    /// can watch at once. Reading this once and iterating the result twice does not: a
    /// single `AsyncStream` splits its events between iterators. Events are not replayed,
    /// so read the current state with ``hasEntitlement(for:)`` or ``requestProducts(includingCache:)``
    /// when a subscriber starts.
    public nonisolated var purchasedProducts: AsyncStream<PurchasedProductEvent> {
        broadcaster.makeStream()
    }
    /// Every verified transaction StoreKit delivers outside a purchase call.
    ///
    /// Under ``FinishPolicy/manual`` these arrive unfinished: forward each to your server
    /// and call ``finish(_:)`` once it has been accepted. Under ``FinishPolicy/automatic``
    /// they are already finished and the stream is informational.
    ///
    /// Each access returns a fresh stream; events are not replayed and a slow subscriber
    /// drops the oldest. Nothing is lost under ``FinishPolicy/manual``: an unfinished
    /// transaction stays in StoreKit and ``unfinishedTransactions()`` returns it.
    public nonisolated var transactionUpdates: AsyncStream<StoreTransaction> {
        transactionBroadcaster.makeStream()
    }
    /// Every renewal status StoreKit reports while the app runs: renewals, expirations,
    /// billing failures, plan changes, refunds.
    ///
    /// Same delivery rules as ``purchasedProducts``: every access returns a fresh stream,
    /// events are not replayed, and a slow subscriber drops the oldest. Read the current
    /// state with ``PurchasesProtocol/subscriptionStatus(inGroup:)`` when a subscriber
    /// starts. Statuses whose transaction fails verification are not delivered.
    public nonisolated var subscriptionStatusUpdates: AsyncStream<StoreSubscriptionStatus> {
        statusBroadcaster.makeStream()
    }
    /// Who finishes transactions, fixed at ``configure(identifiers:finishing:)``.
    public nonisolated let finishPolicy: FinishPolicy
    private let nonRenewingEntitlement: (@Sendable (StoreTransaction) -> Bool)?
    /// A nil ID reads the complete list. A specific ID keeps the lookup scoped to one product.
    typealias EntitlementSource = @Sendable (String?) -> any AsyncSequence<StoreTransaction, Never>
    let verifiedEntitlements: EntitlementSource
    typealias HistorySource = @Sendable (String) -> any AsyncSequence<StoreTransaction, Never>
    private let verifiedHistory: HistorySource
    /// Configured identifiers StoreKit did not return on the last successful fetch by
    /// ``requestProducts(includingCache:)``.
    ///
    /// `Product.products(for:)` drops an unknown identifier silently instead of failing, so a
    /// typo or a product that is not yet "Ready to Submit" otherwise shows up only as a
    /// paywall that is one row short. Empty until the first fetch.
    public private(set) var unavailableProductIDs: Set<String> = []
    private let identifiers: [String]
    var productsCache: [String: StoreProduct] = [:]
    private let broadcaster = EventBroadcaster<PurchasedProductEvent>()
    private let transactionBroadcaster = EventBroadcaster<StoreTransaction>()
    private let statusBroadcaster = EventBroadcaster<StoreSubscriptionStatus>()
    private var updateListenerTask: Task<Void, Never>?
    private var statusListenerTask: Task<Void, Never>?
    /// Backing store for ``shared``.
    ///
    /// `nonisolated(unsafe)` opted the singleton out of the compiler's checking without
    /// putting anything in its place: `configure(identifiers:)` wrote this while other
    /// threads read it through ``shared``, which ThreadSanitizer reports as a data race, and
    /// racing reference-count traffic on an unsynchronised reference can leave a dangling
    /// one. A mutex makes the access checked and lets configure's test-and-set be atomic.
    private static let storage = Mutex<PurchasesManager?>(nil)

    // MARK: Initial methods

    init(
        identifiers: [String],
        finishing finishPolicy: FinishPolicy,
        nonRenewingEntitlement: (@Sendable (StoreTransaction) -> Bool)? = nil,
        verifiedEntitlements: @escaping EntitlementSource = PurchasesManager.storeKitEntitlements,
        verifiedHistory: @escaping HistorySource = PurchasesManager.storeKitHistory
    ) {
        self.finishPolicy = finishPolicy
        self.nonRenewingEntitlement = nonRenewingEntitlement
        self.verifiedEntitlements = verifiedEntitlements
        self.verifiedHistory = verifiedHistory
        // Keep the caller's order but drop repeats: the order is what `requestProducts`
        // returns, and a duplicated identifier would surface the same product twice.
        var seen: Set<String> = []
        self.identifiers = identifiers.filter { seen.insert($0).inserted }
    }

    deinit {
        updateListenerTask?.cancel()
        statusListenerTask?.cancel()
        broadcaster.finish()
        transactionBroadcaster.finish()
        statusBroadcaster.finish()
    }

    // MARK: Public methods

    /// Creates the singleton and starts the StoreKit transaction listener.
    ///
    /// - Parameters:
    ///   - identifiers: Product IDs registered in App Store Connect.
    ///   - finishing: Who finishes transactions. Use ``FinishPolicy/manual`` when your server
    ///     credits purchases, so nothing is finished before the server has accepted it.
    /// - Returns: The configured singleton instance.
    @discardableResult
    public nonisolated static func configure(
        identifiers: [String],
        finishing: FinishPolicy = .automatic
    ) -> PurchasesManager {
        configureWithNonRenewingEntitlement(identifiers: identifiers, finishing: finishing, rule: nil)
    }
    /// Configures the manager with the app's access rule for non-renewing subscriptions.
    ///
    /// StoreKit can still return a finished non-renewing subscription after the app's
    /// access period ends. The rule runs synchronously on verified, unrevoked transactions
    /// of that type. Return `true` while the customer should have access. Pass `nil` to
    /// accept StoreKit's entitlement list as in 4.1.0.
    ///
    /// The rule runs on purchase and when entitlements are read or refreshed. If a pass
    /// expires while the app stays open, check ``hasEntitlement(for:)`` again at the cutoff.
    @discardableResult
    public nonisolated static func configureWithNonRenewingEntitlement(
        identifiers: [String],
        finishing: FinishPolicy = .automatic,
        rule: (@Sendable (StoreTransaction) -> Bool)?
    ) -> PurchasesManager {
        // Test and set under one lock. Checking `instance == nil` and assigning separately is
        // a check-then-act on unsynchronised memory: two concurrent calls could both pass the
        // check, and the precondition that is supposed to forbid that would not fire.
        let instance = storage.withLock { stored -> PurchasesManager in
            precondition(
                stored == nil,
                "PurchasesManager.configure(_:) has already been called. Double configuration is not allowed."
            )
            let instance = PurchasesManager(
                identifiers: identifiers,
                finishing: finishing,
                nonRenewingEntitlement: rule
            )
            stored = instance

            return instance
        }
        Task.detached {
            await instance.startListener()
            await instance.startStatusListener()
        }

        return instance
    }
    /// Fetches products from StoreKit (optionally returns cache first).
    ///
    /// If cache is used, entitlements are refreshed in the background. When a custom
    /// non-renewing subscription policy applies to cached products, their flags are
    /// refreshed before returning. A successful fetch updates ``unavailableProductIDs``.
    ///
    /// - Throws: ``PurchasesError`` if StoreKit lookup fails.
    public func requestProducts(includingCache: Bool = true) async throws -> [StoreProduct] {
        if includingCache {
            let cachedProducts = configuredProducts
            if !cachedProducts.isEmpty {
                if nonRenewingEntitlement != nil, cachedProducts.contains(where: { $0.type == .nonRenewable }) {
                    await refreshEntitlements()
                    return configuredProducts
                }
                Task { await self.refreshEntitlements() }
                return cachedProducts
            }
        }
        let storeProducts: [Product]
        do {
            storeProducts = try await Product.products(for: identifiers)
        } catch {
            throw PurchasesError.mapping(error)
        }
        applyProductCatalog(storeProducts.map { map($0, false) })
        await updateCustomerProductStatus()

        return configuredProducts
    }
    #if !os(visionOS)
    /// Performs a purchase flow for the given product identifier with `options` applied.
    ///
    /// The one purchase path: `purchase(productID:)` and `purchase(productID:appAccountToken:)`
    /// are protocol conveniences that build the options and land here.
    ///
    /// With an ``PurchaseOptions/appAccountToken`` StoreKit signs the token into the
    /// transaction, so a server can refuse to credit a purchase made for a different account.
    /// Under ``FinishPolicy/manual`` the returned transaction is unfinished: send
    /// ``StoreTransaction/jwsRepresentation`` to the server, then call ``finish(_:)``.
    ///
    /// Not available on visionOS, where StoreKit has no purchase call without a scene to
    /// present the confirmation in. Use `purchase(productID:options:confirmIn:)` there.
    ///
    /// - Throws: ``PurchasesError``; StoreKit's own errors are translated into its codes.
    public func purchase(
        productID: String,
        options: PurchaseOptions
    ) async throws -> (product: StoreProduct, transaction: StoreTransaction) {
        do {
            let product = try await storeKitProduct(for: productID)
            // Resolved before StoreKit is asked, so an unknown win-back offer fails by name
            // instead of the sheet appearing at full price.
            let storeKitOptions = try options.storeKitOptions(for: product)

            return try await finishPurchase(try await product.purchase(options: storeKitOptions), of: product)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }
    #endif

    #if os(visionOS)
    /// Performs a purchase flow for the given product identifier with `options` applied,
    /// presenting the App Store confirmation in `scene`.
    ///
    /// visionOS has no purchase call without a scene: `Product.purchase(options:)` is
    /// unavailable there, because a spatial app can show several windows and the system has
    /// to be told which one owns the confirmation sheet. Pass the scene the customer
    /// interacted with. In SwiftUI, prefer StoreKit's `PurchaseAction` from the environment,
    /// which resolves the scene for you.
    ///
    /// The one purchase path on visionOS: `purchase(productID:confirmIn:)` and
    /// `purchase(productID:appAccountToken:confirmIn:)` are protocol conveniences that land
    /// here.
    ///
    /// Runs on the main actor because StoreKit presents UI in `scene`; the entitlement
    /// bookkeeping afterwards still happens on this actor.
    ///
    /// - Throws: ``PurchasesError``; StoreKit's own errors are translated into its codes.
    @MainActor
    public func purchase(
        productID: String,
        options: PurchaseOptions,
        confirmIn scene: UIScene
    ) async throws -> (product: StoreProduct, transaction: StoreTransaction) {
        do {
            let product = try await storeKitProduct(for: productID)
            // Resolved before StoreKit is asked, so an unknown win-back offer fails by name
            // instead of the sheet appearing at full price.
            let storeKitOptions = try options.storeKitOptions(for: product)
            let result = try await product.purchase(confirmIn: scene, options: storeKitOptions)

            return try await finishPurchase(result, of: product)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }
    #endif
    /// Finishes `transaction`, telling the App Store it has been delivered.
    ///
    /// Call under ``FinishPolicy/manual`` after your server has accepted the transaction.
    /// A value built by the kit carries its StoreKit transaction; one you built yourself is
    /// looked up in `Transaction.unfinished` by ``StoreTransaction/id``. Finishing a
    /// transaction that is already finished does nothing.
    public func finish(_ transaction: StoreTransaction) async {
        if let storeKitTransaction = transaction.transaction {
            await storeKitTransaction.finish()
        } else {
            for await result in Transaction.unfinished {
                guard let unfinished = try? checkVerified(result), unfinished.id == transaction.id else {
                    continue
                }

                await unfinished.finish()
                break
            }
        }
        await refreshEntitlements()
    }
    /// Verified transactions StoreKit still holds as unfinished.
    ///
    /// Under ``FinishPolicy/manual`` this is the list of purchases the server has not yet
    /// accepted. Read it at launch and after sign-in. Transactions that fail verification
    /// are left out: a server that checks the signature would reject them anyway.
    public func unfinishedTransactions() async -> [StoreTransaction] {
        var transactions: [StoreTransaction] = []
        for await result in Transaction.unfinished {
            guard let transaction = try? checkVerified(result) else { continue }

            transactions.append(StoreTransaction(transaction: transaction, jwsRepresentation: result.jwsRepresentation))
        }

        return transactions
    }
    /// Settles a purchase result: verifies and finishes the transaction, updates the cache
    /// and emits the event. Shared by every purchase entry point so they cannot drift apart.
    private func finishPurchase(
        _ purchaseResult: Product.PurchaseResult,
        of product: Product
    ) async throws -> (product: StoreProduct, transaction: StoreTransaction) {
        switch purchaseResult {
        case .success(let result):
            let transaction = try checkVerified(result)
            // Under `.manual` the app finishes once its server has credited the purchase.
            // Finishing here first would lose a consumable for good if that request then fails:
            // a finished consumable is never redelivered.
            if finishPolicy == .automatic {
                await transaction.finish()
            }
            return recordPurchase(
                StoreProduct(product: product, isPurchased: false),
                transaction: StoreTransaction(transaction: transaction, jwsRepresentation: result.jwsRepresentation)
            )
        case .userCancelled:
            throw PurchasesError(.purchaseCancelled)
        case .pending:
            throw PurchasesError(.purchasePending)
        default:
            // `Product.PurchaseResult` is non-frozen, so a StoreKit release can add a case
            // this SDK predates.
            throw PurchasesError(.unhandledPurchaseResult)
        }
    }
    /// Process a direct offer-code result without duplicating it on transactionUpdates.
    /// StoreKit can redeliver an unfinished transaction on a subsequent launch.
    func processRedemption(_ result: VerificationResult<Transaction>) async throws -> StoreTransaction {
        let transaction = try checkVerified(result)
        let stored = StoreTransaction(transaction: transaction, jwsRepresentation: result.jwsRepresentation)
        return await completeRedemption(stored) { await transaction.finish() }
    }

    func completeRedemption(
        _ verified: StoreTransaction,
        finish: @Sendable () async -> Void
    ) async -> StoreTransaction {
        if finishPolicy == .automatic { await finish() }
        await refreshEntitlements()
        return verified
    }

    /// Record every completed purchase, emitting only a transition into access.
    func recordPurchase(
        _ product: StoreProduct,
        transaction: StoreTransaction
    ) -> (product: StoreProduct, transaction: StoreTransaction) {
        // The listener may already have granted access while finish() was suspended.
        let wasEntitled = productsCache[product.productID]?.isPurchased ?? false
        let purchased = product.setPurchasingFlag(grantsEntitlement(transaction))
        productsCache[product.productID] = purchased
        if purchased.isPurchased && !wasEntitled {
            broadcaster.yield(PurchasedProductEvent(product: purchased))
        }

        return (purchased, transaction)
    }

    /// Applies to a verified purchase or a verified current entitlement, never to history.
    nonisolated func grantsEntitlement(_ transaction: StoreTransaction) -> Bool {
        guard transaction.revocationDate == nil, !transaction.isUpgraded, transaction.productType != .consumable else {
            return false
        }
        guard transaction.productType == .nonRenewable else { return true }

        return nonRenewingEntitlement?(transaction) ?? true
    }

    private nonisolated static func storeKitEntitlements(
        _ productID: String?
    ) -> any AsyncSequence<StoreTransaction, Never> {
        let results = productID.map { Transaction.currentEntitlements(for: $0) } ?? Transaction.currentEntitlements
        return results.compactMap(verifiedTransaction)
    }

    private nonisolated static func storeKitHistory(_ productID: String) -> any AsyncSequence<StoreTransaction, Never> {
        Transaction.all(for: productID).compactMap(verifiedTransaction)
    }

    private nonisolated static func verifiedTransaction(_ result: VerificationResult<Transaction>) -> StoreTransaction? {
        guard case .verified(let transaction) = result else { return nil }
        return StoreTransaction(transaction: transaction, jwsRepresentation: result.jwsRepresentation)
    }
    /// Syncs with the App Store and refreshes current entitlements.
    ///
    /// - Throws: ``PurchasesError``; a dismissed sign-in prompt is
    ///   ``PurchasesError/Code/purchaseCancelled``.
    public func restore() async throws {
        do {
            try await AppStore.sync()
        } catch {
            throw PurchasesError.mapping(error)
        }
        await refreshEntitlements()
    }
    /// Returns `true` if the user currently has an active entitlement for `productID`.
    ///
    /// Always resolved against `Transaction.currentEntitlements(for:)`, and the cached flag is
    /// brought into line with the answer in both directions.
    public func hasEntitlement(for productID: String) async -> Bool {
        // StoreKit is asked every time. A cached `false` may only mean the entitlement has not
        // been read yet — a purchase made on another device, or a cold start before the first
        // refresh. A cached `true` used to be taken at face value, but it can outlive the
        // entitlement too: a revocation StoreKit never announces through `Transaction.updates`,
        // such as a cleared `SKTestSession`, left the product looking purchased for as long as
        // the process ran.
        //
        // Asked per product: scanning every entitlement to find one cost a full walk of the
        // customer's purchases on every check. A product can hold several entitlements (a
        // family-shared one beside an own purchase), so one valid grant is enough.
        var isEntitled = false
        for await transaction in verifiedEntitlements(productID) where grantsEntitlement(transaction) {
            isEntitled = true
            break
        }
        syncCachedFlag(for: productID, isEntitled: isEntitled)

        return isEntitled
    }
    /// Returns the transaction that currently entitles the customer to `productID`, or `nil`
    /// when nothing does.
    ///
    /// Reads `Transaction.currentEntitlements(for:)` and, like ``hasEntitlement(for:)``,
    /// brings the cached flag into line with the answer. The manager prefers the customer's
    /// own purchase, then an assigned seat, then Family Sharing. Among equal grants, the
    /// earliest ``StoreTransaction/purchaseDate`` wins.
    public func currentEntitlement(for productID: String) async -> StoreTransaction? {
        // Every entitlement is collected rather than stopping at the first, unlike
        // `hasEntitlement(for:)`: which one is returned matters here, and StoreKit's order
        // is unspecified.
        let candidates = await entitlementCandidates(for: productID)
        let entitlement = StoreTransaction.preferredEntitlement(among: candidates.filter(grantsEntitlement))
        syncCachedFlag(for: productID, isEntitled: entitlement != nil)

        return entitlement
    }

    /// Reads current access first. When the owner has added seats, StoreKit can
    /// return only the latest charge. Include verified charges for that same period.
    /// Purchase history alone can never establish access.
    public func currentEntitlements(for productID: String) async -> [StoreTransaction] {
        var grants = await entitlementCandidates(for: productID).filter(grantsEntitlement)
        let additions = grants.filter { $0.isGroupPurchase && $0.additionalTransactionReason == .seatAddition }
        if !additions.isEmpty {
            var charges: [StoreTransaction] = []
            for await transaction in verifiedHistory(productID) {
                if additions.contains(where: { $0.sharesGroupPeriod(with: transaction) }) {
                    charges.append(transaction)
                }
            }
            // Access can expire or be withdrawn while reading the history.
            grants = await entitlementCandidates(for: productID).filter(grantsEntitlement)
            let owners = grants.filter { $0.isGroupPurchase && $0.additionalTransactionReason == .seatAddition }
            grants += charges.filter { charge in owners.contains { $0.sharesGroupPeriod(with: charge) } }
        }
        let current = StoreTransaction.uniqueGrants(grants)
        syncCachedFlag(for: productID, isEntitled: !current.isEmpty)
        return current
    }
    /// Sets the cached product's flag to `isEntitled`, emitting a
    /// ``PurchasedProductEvent`` only when the product has just become entitled.
    private func syncCachedFlag(for productID: String, isEntitled: Bool) {
        guard let cached = productsCache[productID], cached.isPurchased != isEntitled else { return }

        let updated = cached.setPurchasingFlag(isEntitled)
        productsCache[productID] = updated
        if isEntitled {
            broadcaster.yield(PurchasedProductEvent(product: updated))
        }
    }
    /// Returns the set of product identifiers for which the user has an active entitlement.
    public func entitlementProductIDs() async -> Set<String> {
        let candidates = await entitlementCandidates(for: nil)
        return entitledIDs(in: candidates)
    }

    /// Evaluate time-dependent access after enumeration, since a pass can expire mid-read.
    private func entitlementCandidates(for productID: String?) async -> [StoreTransaction] {
        var candidates: [StoreTransaction] = []
        for await transaction in verifiedEntitlements(productID) {
            candidates.append(transaction)
        }
        return candidates
    }

    private func entitledIDs(in candidates: [StoreTransaction]) -> Set<String> {
        Set(candidates.compactMap { grantsEntitlement($0) ? $0.productID : nil })
    }
    /// Returns how and when the customer got the app itself.
    ///
    /// - Throws: ``PurchasesError/Code/verificationFailed`` if the app transaction fails
    ///   verification, or another ``PurchasesError`` if StoreKit cannot read it.
    public nonisolated func appPurchaseInfo() async throws -> AppPurchaseInfo {
        do {
            let result = try await AppTransaction.shared

            return AppPurchaseInfo(appTransaction: try checkVerified(result), jwsRepresentation: result.jwsRepresentation)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }
    /// The ISO 3166-1 alpha-3 country code of the App Store storefront the customer uses, or
    /// `nil` when StoreKit cannot tell (no account signed in, no connection).
    ///
    /// Prices and the availability of a product follow the storefront, not the device
    /// region, so this is the value to branch on for storefront-specific offers or copy.
    public nonisolated func currentStorefrontCountryCode() async -> String? {
        await Storefront.current?.countryCode
    }

    // MARK: Internal and private methods

    /// Cached products for the configured identifiers, in the order passed to
    /// ``configure(identifiers:finishing:)``.
    ///
    /// The cache also holds historical entitlement metadata and products outside the
    /// configured catalog.
    var configuredProducts: [StoreProduct] {
        identifiers.compactMap { availableCachedProduct(for: $0) }
    }

    /// Records a successful catalog fetch while preserving cached entitlement metadata.
    func applyProductCatalog(_ products: [StoreProduct]) {
        unavailableProductIDs = Set(identifiers).subtracting(products.map(\.productID))
        for product in products {
            let isPurchased = productsCache[product.productID]?.isPurchased ?? false
            productsCache[product.productID] = product.setPurchasingFlag(isPurchased)
        }
    }

    private func startListener() {
        guard updateListenerTask == nil else { return }

        // `self` is captured weakly and re-acquired per update. Wrapping an isolated call
        // in a plain `Task { ... }` captures it strongly instead, and because
        // `Transaction.updates` never ends, that kept the actor alive forever: `deinit` was
        // unreachable, so the cancel and finish it performs could never run.
        updateListenerTask = Task { [weak self] in
            for await result in Transaction.updates {
                guard let self else { return }

                await self.handle(result)
            }
        }
    }
    /// Starts relaying `Product.SubscriptionInfo.Status.updates` to
    /// ``subscriptionStatusUpdates``.
    ///
    /// A second task rather than a branch of the transaction listener: the two sequences are
    /// independent and never end, so one loop cannot wait on both. Same weak-`self` capture,
    /// for the same reason as ``startListener()``.
    private func startStatusListener() {
        guard statusListenerTask == nil else { return }

        statusListenerTask = Task { [weak self] in
            for await status in Product.SubscriptionInfo.Status.updates {
                guard let self else { return }
                // An unverified transaction makes the status a claim nobody signed; dropping
                // it matches what `subscriptionStatuses(inGroup:)` returns for the same input.
                guard let mapped = StoreSubscriptionStatus(status) else { continue }

                for enriched in await self.enrichSubscriptionStatuses([mapped]) {
                    self.statusBroadcaster.yield(enriched)
                }
            }
        }
    }

    @discardableResult
    func cache(_ product: Product, purchased: Bool = false) -> StoreProduct {
        let stored = map(product, purchased)
        productsCache[product.id] = stored

        return stored
    }

    private func map(_ product: Product, _ isPurchased: Bool) -> StoreProduct {
        StoreProduct(product: product, isPurchased: isPurchased)
    }
    /// Verifies StoreKit's `VerificationResult` and returns the signed value.
    ///
    /// `nonisolated` because it reads no state, so the calls that touch nothing else on the
    /// actor need not hop onto it.
    nonisolated func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .verified(let signed): signed
        case .unverified: throw PurchasesError(.verificationFailed)
        }
    }
    private func updateCustomerProductStatus() async {
        await refreshEntitlements()
    }
    /// Finishes one live transaction update and rebuilds entitlement state.
    private func handle(_ result: VerificationResult<Transaction>) async {
        guard let transaction = try? checkVerified(result) else { return }

        // Same rule as a purchase: under `.manual` the app finishes after its server has
        // accepted the transaction. Ask to Buy approvals and payments that completed later
        // arrive only here, so finishing them unconditionally would skip the server entirely.
        if finishPolicy == .automatic {
            await transaction.finish()
        }
        transactionBroadcaster.yield(StoreTransaction(transaction: transaction, jwsRepresentation: result.jwsRepresentation))
        // `Transaction.updates` also delivers revocations: refunds, a family-sharing grant
        // being withdrawn, an entitlement expiring. Marking the product purchased could only
        // ever set the flag to `true`, so a refund arrived here as a purchase — and emitted a
        // `PurchasedProductEvent` for it. Rebuilding from `currentEntitlements` moves the
        // flag in both directions.
        await refreshEntitlements()
    }
    /// Rebuilds the entitlement state from `Transaction.currentEntitlements`.
    ///
    /// Collects the entitled identifiers, caching any product not seen before, then applies
    /// the difference against the cache. Flags move in both directions, and
    /// ``purchasedProducts`` only emits for a product that has actually become entitled.
    private func refreshEntitlements() async {
        let candidates = await entitlementCandidates(for: nil)
        var entitled = entitledIDs(in: candidates)
        if entitled.contains(where: { productsCache[$0] == nil }) {
            await cacheMissingProducts(entitled)
            // Metadata lookup can also suspend across the cutoff. Keep this final
            // evaluation and the cache/event writes in the same actor turn.
            if nonRenewingEntitlement != nil {
                entitled = entitledIDs(in: candidates)
            }
        }

        // Apply the difference rather than clearing every flag and setting it again. The
        // clear-then-reapply pass left every entitled product looking newly purchased on each
        // refresh, so the event stream repeated itself for products the subscriber already
        // knew about — and it never cleared a flag that had genuinely gone away.
        for productID in productsCache.keys.sorted() {
            syncCachedFlag(for: productID, isEntitled: entitled.contains(productID))
        }
    }
    /// Caches every product in `productIDs` that the cache does not hold yet, with one
    /// `Product.products(for:)` request.
    ///
    /// Entitlements used to be resolved one product per request, so a customer with many
    /// purchases cost as many round trips on every refresh. A failed fetch leaves the cache as
    /// it was; the next refresh tries again.
    ///
    /// - Parameter purchased: The flag to cache new products with.
    func cacheMissingProducts(_ productIDs: Set<String>, purchased: Bool = false) async {
        let missing = productIDs.filter { productsCache[$0] == nil }
        guard !missing.isEmpty, let fetched = try? await Product.products(for: missing) else { return }

        // Re-checked after the suspension: another call on this actor may have cached one of
        // these meanwhile, and its flag is newer than the one this call was given.
        for product in fetched where productsCache[product.id] == nil {
            cache(product, purchased: purchased)
        }
    }
    /// Returns a cached StoreKit product unless the last catalog fetch omitted it.
    private func storeKitProduct(for productID: String) async throws -> Product {
        if let product = availableCachedProduct(for: productID)?.product {
            return product
        }

        guard let fetched = try await Product.products(for: [productID]).first else {
            throw PurchasesError(.invalidProductID, productID: productID)
        }

        return fetched
    }

    /// Cached metadata remains available to entitlement readers even when sales stop.
    func availableCachedProduct(for productID: String) -> StoreProduct? {
        guard !unavailableProductIDs.contains(productID) else { return nil }

        return productsCache[productID]
    }
}
