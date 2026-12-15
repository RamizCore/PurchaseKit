//
//  StoreSheetsTests.swift
//  RKPurchaseKitTests
//

#if (os(iOS) || os(macOS)) && canImport(StoreKit, _version: 816.2.14)
import Foundation
import StoreKit
import Testing
@testable import RKPurchaseKit

@Suite("Store sheets", .timeLimit(.minutes(1)))
struct StoreSheetsTests {
    @Test("A current renewal is found by its original transaction ID")
    func verifiesCurrentRenewal() async throws {
        let purchase = transaction(id: 10, originalID: 10)
        let renewal = transaction(id: 11, originalID: 10)
        let anotherPurchase = transaction(id: 90, originalID: 90)
        let manager = manager(entitlements: [anotherPurchase, renewal])

        #expect(try await manager.appleManagedMultiSeatOriginalID(for: purchase) == 10)
    }

    @Test("A different purchase in the same group and product does not qualify")
    func excludesOtherOriginalTransaction() async {
        let purchase = transaction(id: 10, originalID: 10)
        let anotherPurchase = transaction(id: 90, originalID: 90)
        let manager = manager(entitlements: [anotherPurchase])

        await #expect(throws: PurchasesError(.notEntitled)) {
            try await manager.appleManagedMultiSeatOriginalID(for: purchase)
        }
    }

    @Test("Only the active purchaser can manage seats")
    func excludesNonOwnersAndInactiveTransactions() async {
        let purchase = transaction(id: 10, originalID: 10)
        let disqualified = [
            transaction(id: 11, originalID: 10, ownership: .assigned),
            transaction(id: 12, originalID: 10, ownership: .familyShared),
            transaction(id: 13, originalID: 10, revoked: true),
            transaction(id: 14, originalID: 10, upgraded: true)
        ]

        let stalePurchaseManager = manager(entitlements: disqualified)
        await #expect(throws: PurchasesError(.notEntitled)) {
            try await stalePurchaseManager.appleManagedMultiSeatOriginalID(for: purchase)
        }

        let activePurchaseManager = manager(entitlements: [purchase])
        for transaction in disqualified {
            await #expect(throws: PurchasesError(.notEntitled)) {
                try await activePurchaseManager.appleManagedMultiSeatOriginalID(for: transaction)
            }
        }
    }

    @Test("The subscription must use Apple-managed invitations")
    func requiresAppleManagement() async {
        let purchase = transaction(id: 10, originalID: 10)
        let developerManaged = transaction(id: 11, originalID: 10, management: .developer)
        let ordinary = transaction(id: 12, originalID: 10, management: nil)
        let manager = manager(entitlements: [developerManaged, ordinary])

        for transaction in [purchase, developerManaged, ordinary] {
            await #expect(throws: PurchasesError(.unsupported)) {
                try await manager.appleManagedMultiSeatOriginalID(for: transaction)
            }
        }
    }

    @Test("StoreKit eligibility is checked using the original transaction ID")
    @MainActor
    func consentPresentation() async throws {
        guard #available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *) else { return }

        var didPresent = false
        let status = try await PurchasesManager.presentMultiSeatConsentSheet(originalTransactionID: 10) { originalID in
            #expect(originalID == 10)
            return .eligible
        } present: {
            didPresent = true
        }

        #expect(status == .presented)
        #expect(didPresent)
    }

    @Test("An owner who has already consented sees no second sheet")
    @MainActor
    func alreadyConsented() async throws {
        guard #available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *) else { return }

        let status = try await PurchasesManager.presentMultiSeatConsentSheet(originalTransactionID: 10) { _ in
            .ineligible(.alreadyConsented)
        } present: {
            Issue.record("An already-consented subscription cannot present the sheet.")
        }

        #expect(status == .alreadyConsented)
    }

    @Test("StoreKit distinguishes ownership from platform or management support")
    @MainActor
    func ineligibleConsent() async {
        guard #available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *) else { return }

        let failures: [(Product.SubscriptionInfo.MultiSeatDataSharingConsentEligibility, PurchasesError.Code)] = [
            (.ineligible(.noOwnedActiveSubscription), .notEntitled),
            (.ineligible(.notAppleManaged), .unsupported)
        ]
        for (eligibility, code) in failures {
            await #expect(throws: PurchasesError(code)) {
                try await PurchasesManager.presentMultiSeatConsentSheet(originalTransactionID: 10) { _ in
                    eligibility
                } present: {
                    Issue.record("An ineligible subscription cannot present the sheet.")
                }
            }
        }
    }

    private func manager(entitlements: [StoreTransaction]) -> PurchasesManager {
        PurchasesManager(identifiers: ["team"], finishing: .manual, verifiedEntitlements: { productID in
            AsyncStream { continuation in
                for transaction in entitlements where transaction.productID == productID {
                    continuation.yield(transaction)
                }
                continuation.finish()
            }
        })
    }

    private func transaction(
        id: UInt64,
        originalID: UInt64,
        ownership: StoreTransaction.OwnershipType = .purchased,
        management: StoreTransaction.MultiSeatInfo.InvitationManagement? = .apple,
        revoked: Bool = false,
        upgraded: Bool = false
    ) -> StoreTransaction {
        let purchaseDate = Date(timeIntervalSince1970: 1_700_000_000)
        return StoreTransaction(
            id: id,
            productID: "team",
            productType: .autoRenewable,
            purchaseDate: purchaseDate,
            originalID: originalID,
            revocationDate: revoked ? purchaseDate : nil,
            isUpgraded: upgraded,
            subscriptionGroupID: "team-group",
            ownershipType: ownership
        ).withMultiSeatInfo(management.map { .init(invitationManagement: $0) })
    }
}
#endif
