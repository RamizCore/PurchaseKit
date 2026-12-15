//
//  RKStoreTransactionMetadata.swift
//  RKPurchaseKit
//

public import Foundation

extension StoreTransaction {
    /// More detail about why a transaction occurred.
    public struct AdditionalTransactionReason: RawRepresentable, Hashable, Sendable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        /// The subscriber bought additional seats for an existing subscription.
        public static let seatAddition = AdditionalTransactionReason(rawValue: "SEAT_ADDITION")
    }

    /// The commitment that applies to a subscription transaction.
    public struct CommitmentInfo: Hashable, Sendable {
        /// The billing period within the commitment that this transaction covers.
        public let billingPeriodNumber: UInt64
        /// The number of billing periods in the commitment.
        public let totalBillingPeriods: UInt64
        /// When the commitment ends.
        public let expirationDate: Date
        /// The price of the commitment in the transaction's currency.
        public let price: Decimal

        public init(billingPeriodNumber: UInt64, totalBillingPeriods: UInt64, expirationDate: Date, price: Decimal) {
            self.billingPeriodNumber = billingPeriodNumber
            self.totalBillingPeriods = totalBillingPeriods
            self.expirationDate = expirationDate
            self.price = price
        }
    }

    /// Invitation management, pricing, and seat revocation details for a multi-seat purchase.
    public struct MultiSeatInfo: Hashable, Sendable {
        /// Who manages invitations for this subscription.
        public struct InvitationManagement: RawRepresentable, Hashable, Sendable {
            public let rawValue: String

            public init(rawValue: String) {
                self.rawValue = rawValue
            }

            /// Apple manages the invitations.
            public static let apple = InvitationManagement(rawValue: "APPLE")
            /// The developer manages the invitations.
            public static let developer = InvitationManagement(rawValue: "DEVELOPER")
        }

        /// A price and the number of seats to which it applies.
        public struct PriceTier: Hashable, Sendable {
            /// Price per seat in the transaction's currency.
            public let price: Decimal
            /// Number of seats at this price.
            public let quantity: Int

            public init(price: Decimal, quantity: Int) {
                self.price = price
                self.quantity = quantity
            }
        }

        /// Who manages seat invitations. `nil` when StoreKit does not report it.
        public let invitationManagement: InvitationManagement?
        /// The price tiers StoreKit reports for this transaction.
        public let priceTiers: [PriceTier]
        /// Number of seats StoreKit revoked, if reported.
        public let revokedSeatQuantity: Int?

        public init(
            invitationManagement: InvitationManagement?,
            priceTiers: [PriceTier] = [],
            revokedSeatQuantity: Int? = nil
        ) {
            self.invitationManagement = invitationManagement
            self.priceTiers = priceTiers
            self.revokedSeatQuantity = revokedSeatQuantity
        }
    }
}
