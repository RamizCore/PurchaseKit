//
//  RKPurchasesManager+StoreSheets.swift
//  RKPurchaseKit
//
//  Created by Ramiz Kichibekov on 19.10.2026.
//

#if os(iOS) || os(visionOS) || os(macOS)
#if canImport(StoreKit, _version: 816.2.14)
public import StoreKit
#else
import StoreKit
#endif

#if os(iOS) || os(visionOS)
public import UIKit
#elseif os(macOS)
public import AppKit
#endif

/// Wrappers around StoreKit's App Store sheets.
///
/// These methods run on the main actor to present system UI. StoreKit errors are translated
/// into ``PurchasesError``.
extension PurchasesManager {

    // MARK: UIKit

    #if os(iOS) || os(visionOS)
    /// Shows the system's manage-subscriptions sheet.
    ///
    /// - Parameters:
    ///   - scene: The window scene that presents the sheet.
    ///   - groupID: A subscription group to focus the sheet on, or `nil` for all of the
    ///     customer's subscriptions to this app.
    /// - Throws: ``PurchasesError``; StoreKit's own errors are translated into its codes.
    @MainActor
    public func showManageSubscriptions(in scene: UIWindowScene, groupID: String? = nil) async throws {
        do {
            if let groupID {
                try await AppStore.showManageSubscriptions(in: scene, subscriptionGroupID: groupID)
            } else {
                try await AppStore.showManageSubscriptions(in: scene)
            }
        } catch {
            throw PurchasesError.mapping(error)
        }
    }

    /// Shows the refund request sheet for a transaction.
    ///
    /// The result says what the customer did with the sheet, not whether Apple grants the
    /// refund. A granted refund arrives later as a revoked transaction, which the transaction
    /// listener applies to the entitlement state on its own.
    ///
    /// - Parameters:
    ///   - transactionID: ``StoreTransaction/id`` of the purchase to refund.
    ///   - scene: The window scene that presents the sheet.
    /// - Returns: Whether the customer submitted the request.
    /// - Throws: ``PurchasesError``; StoreKit's own errors are translated into its codes.
    @MainActor
    public func beginRefundRequest(for transactionID: UInt64, in scene: UIWindowScene) async throws -> RefundRequestStatus {
        do {
            return RefundRequestStatus(try await Transaction.beginRefundRequest(for: transactionID, in: scene))
        } catch {
            throw PurchasesError.mapping(error)
        }
    }

    /// Shows the sheet for redeeming an offer code.
    ///
    /// A redeemed code produces a transaction that arrives through the transaction listener,
    /// not as a return value, so ``purchasedProducts`` and ``transactionUpdates`` report it
    /// like a purchase made on another device.
    ///
    /// - Parameter scene: The window scene that presents the sheet.
    /// - Throws: ``PurchasesError``; StoreKit's own errors are translated into its codes.
    @MainActor
    public func presentOfferCodeRedeemSheet(in scene: UIWindowScene) async throws {
        do {
            try await AppStore.presentOfferCodeRedeemSheet(in: scene)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }

    #if canImport(StoreKit, _version: 816.2.14)
    /// Shows the offer-code redemption sheet and returns the verified transaction.
    /// The manager applies its ``FinishPolicy`` to the transaction.
    @available(iOS 27.0, macCatalyst 27.0, visionOS 27.0, *)
    @MainActor
    public func presentOfferCodeRedeemSheet(
        from controller: UIViewController,
        options: Set<RedeemOption> = []
    ) async throws -> StoreTransaction {
        do {
            let result = try await AppStore.presentOfferCodeRedeemSheet(from: controller, options: options)
            return try await processRedemption(result)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }
    #endif
    #endif

    // MARK: AppKit

    #if os(macOS)
    /// Shows the refund request sheet for a transaction from a macOS view controller.
    /// The result reports whether the customer submitted the request.
    @MainActor
    public func beginRefundRequest(
        for transactionID: UInt64,
        in controller: NSViewController
    ) async throws -> RefundRequestStatus {
        do {
            return RefundRequestStatus(try await Transaction.beginRefundRequest(for: transactionID, in: controller))
        } catch {
            throw PurchasesError.mapping(error)
        }
    }

    #if canImport(StoreKit, _version: 816.2.14)
    /// Shows the system's manage-subscriptions sheet from a macOS window.
    /// Pass `groupID` to focus the sheet on one subscription group.
    @available(macOS 27.3, *)
    @MainActor
    public func showManageSubscriptions(from window: NSWindow, groupID: String? = nil) async throws {
        do {
            if let groupID {
                try await AppStore.showManageSubscriptions(from: window, subscriptionGroupID: groupID)
            } else {
                try await AppStore.showManageSubscriptions(from: window)
            }
        } catch {
            throw PurchasesError.mapping(error)
        }
    }

    /// Shows the offer-code redemption sheet and returns the verified transaction.
    /// The manager applies its ``FinishPolicy`` to the transaction.
    @available(macOS 27.0, *)
    @MainActor
    public func presentOfferCodeRedeemSheet(
        from window: NSWindow,
        options: Set<RedeemOption> = []
    ) async throws -> StoreTransaction {
        do {
            let result = try await AppStore.presentOfferCodeRedeemSheet(from: window, options: options)
            return try await processRedemption(result)
        } catch {
            throw PurchasesError.mapping(error)
        }
    }
    #endif
    #endif
}
#endif
