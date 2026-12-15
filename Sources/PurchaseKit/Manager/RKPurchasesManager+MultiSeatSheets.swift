//
//  RKPurchasesManager+MultiSeatSheets.swift
//  RKPurchaseKit
//

#if (os(iOS) || os(macOS)) && canImport(StoreKit, _version: 816.2.14)
import StoreKit

#if os(iOS)
public import UIKit
#elseif os(macOS)
public import AppKit
#endif

/// The result of requesting Apple's multi-seat data-sharing consent sheet.
public enum MultiSeatDataSharingConsentStatus: Equatable, Sendable {
    /// StoreKit presented the consent sheet.
    case presented
    /// The owner already gave consent, so the sheet was skipped.
    case alreadyConsented
}

extension PurchasesManager {

    #if os(iOS)
    /// Shows Apple's invitation sheet for a multi-seat subscription the customer owns.
    /// The manager checks the current entitlement before presenting the sheet.
    @available(iOS 27.3, macCatalyst 27.3, *)
    @MainActor
    public func presentMultiSeatInvitationSheet(for transaction: StoreTransaction, from controller: UIViewController) async throws {
        let originalID = try await appleManagedMultiSeatOriginalID(for: transaction)
        do {
            try await AppStore.presentMultiSeatInvitationSheet(from: controller, originalTransactionID: originalID)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }

    /// Shows Apple's data-sharing consent sheet when the subscription's owner is eligible.
    /// The manager checks the current entitlement and StoreKit's eligibility before presenting it.
    @available(iOS 27.3, macCatalyst 27.3, *)
    @MainActor
    @discardableResult
    public func presentMultiSeatDataSharingConsentSheet(
        for transaction: StoreTransaction,
        from controller: UIViewController
    ) async throws -> MultiSeatDataSharingConsentStatus {
        let originalID = try await appleManagedMultiSeatOriginalID(for: transaction)
        return try await Self.presentMultiSeatConsentSheet(originalTransactionID: originalID) {
            try await AppStore.presentMultiSeatDataSharingConsentSheet(from: controller, originalTransactionID: originalID)
        }
    }
    #elseif os(macOS)
    /// Shows Apple's invitation sheet for a multi-seat subscription the customer owns.
    /// The manager checks the current entitlement before presenting the sheet.
    @available(macOS 27.3, *)
    @MainActor
    public func presentMultiSeatInvitationSheet(for transaction: StoreTransaction, from window: NSWindow) async throws {
        let originalID = try await appleManagedMultiSeatOriginalID(for: transaction)
        do {
            try await AppStore.presentMultiSeatInvitationSheet(from: window, originalTransactionID: originalID)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }

    /// Shows Apple's data-sharing consent sheet when the subscription's owner is eligible.
    /// The manager checks the current entitlement and StoreKit's eligibility before presenting it.
    @available(macOS 27.3, *)
    @MainActor
    @discardableResult
    public func presentMultiSeatDataSharingConsentSheet(
        for transaction: StoreTransaction,
        from window: NSWindow
    ) async throws -> MultiSeatDataSharingConsentStatus {
        let originalID = try await appleManagedMultiSeatOriginalID(for: transaction)
        return try await Self.presentMultiSeatConsentSheet(originalTransactionID: originalID) {
            try await AppStore.presentMultiSeatDataSharingConsentSheet(from: window, originalTransactionID: originalID)
        }
    }
    #endif

    func appleManagedMultiSeatOriginalID(for transaction: StoreTransaction) async throws -> UInt64 {
        guard transaction.isUnrevokedPurchase else {
            throw PurchasesError(.notEntitled)
        }
        guard transaction.multiSeatInfo?.invitationManagement == .apple else {
            throw PurchasesError(.unsupported)
        }

        // StoreKit can report multiple entitlements for a product. The customer must still
        // own the same subscription, including when its latest transaction is a renewal.
        var ownsSubscription = false
        for await candidate in verifiedEntitlements(transaction.productID)
            where candidate.originalID == transaction.originalID && candidate.isUnrevokedPurchase {
            if candidate.multiSeatInfo?.invitationManagement == .apple {
                return candidate.originalID
            }
            ownsSubscription = true
        }

        throw PurchasesError(ownsSubscription ? .unsupported : .notEntitled)
    }

    @available(iOS 27.3, macOS 27.3, macCatalyst 27.3, *)
    @MainActor
    static func presentMultiSeatConsentSheet(
        originalTransactionID: UInt64,
        eligibility: (UInt64) async throws -> Product.SubscriptionInfo.MultiSeatDataSharingConsentEligibility =
            Product.SubscriptionInfo.multiSeatDataSharingConsentEligibility,
        present: () async throws -> Void
    ) async throws -> MultiSeatDataSharingConsentStatus {
        do {
            switch try await eligibility(originalTransactionID) {
            case .eligible:
                try await present()
                return .presented
            case .ineligible(.alreadyConsented):
                return .alreadyConsented
            case .ineligible(.noOwnedActiveSubscription):
                throw PurchasesError(.notEntitled)
            case .ineligible:
                throw PurchasesError(.unsupported)
            @unknown default:
                throw PurchasesError(.unsupported)
            }
        } catch {
            throw PurchasesError.mapping(error)
        }
    }
}

private extension StoreTransaction {
    var isUnrevokedPurchase: Bool {
        ownershipType == .purchased && revocationDate == nil && !isUpgraded
    }
}
#endif
