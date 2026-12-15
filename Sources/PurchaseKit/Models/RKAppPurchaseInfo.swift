//
//  RKAppPurchaseInfo.swift
//  RKPurchaseKit
//
//  Created by Ramiz Kichibekov on 19.10.2026.
//

public import Foundation
import StoreKit

/// How and when the customer got the app itself.
///
/// The usual reason to ask is a move from a paid app to free with in-app purchases: customers
/// who bought the app before the switch should keep what they paid for, and
/// ``originalAppVersion`` is what tells them apart.
///
/// Mirrors `AppTransaction`, which cannot be built outside StoreKit.
public struct AppPurchaseInfo: Sendable {

    /// Which type of App Store acquisition produced the app transaction.
    public struct StoreType: RawRepresentable, Hashable, Sendable {
        public let rawValue: String

        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        /// The customer acquired the app through the consumer App Store.
        public static let consumer = StoreType(rawValue: "CONSUMER")
        /// An educational organization acquired the app.
        public static let education = StoreType(rawValue: "EDUCATION")
        /// A business acquired the app.
        public static let enterprise = StoreType(rawValue: "ENTERPRISE")
    }

    // MARK: Properties
    /// The app version the customer first acquired: `CFBundleVersion` on iOS, visionOS,
    /// watchOS and tvOS, `CFBundleShortVersionString` on macOS.
    ///
    /// In the sandbox this is always `"1.0"`, so test the paid-to-free logic with a value
    /// built by hand rather than against the sandbox.
    public let originalAppVersion: String
    /// When the customer first acquired the app.
    public let originalPurchaseDate: Date
    /// The app version the transaction was signed for.
    public let appVersion: String
    /// The App Store environment that signed the transaction.
    public let environment: StoreEnvironment
    /// The app transaction as the App Store signed it, for your server to verify.
    public let jwsRepresentation: String?
    /// The app acquisition identifier shared with ``StoreTransaction/appTransactionID``.
    public private(set) var appTransactionID: String?
    /// Which type of App Store acquisition produced the transaction. `nil` on OS 26.
    public private(set) var storeType: StoreType?

    // MARK: Initial methods

    /// Creates a value that is not backed by StoreKit, for tests, previews and mocks.
    public init(
        originalAppVersion: String,
        originalPurchaseDate: Date,
        appVersion: String,
        environment: StoreEnvironment = .production,
        jwsRepresentation: String? = nil
    ) {
        self.originalAppVersion = originalAppVersion
        self.originalPurchaseDate = originalPurchaseDate
        self.appVersion = appVersion
        self.environment = environment
        self.jwsRepresentation = jwsRepresentation
    }

    /// Reads a verified StoreKit app transaction. Verification is the caller's job, as it is
    /// for ``StoreTransaction``.
    init(appTransaction: AppTransaction, jwsRepresentation: String?) {
        self.init(
            originalAppVersion: appTransaction.originalAppVersion,
            originalPurchaseDate: appTransaction.originalPurchaseDate,
            appVersion: appTransaction.appVersion,
            environment: StoreEnvironment(appTransaction.environment),
            jwsRepresentation: jwsRepresentation
        )
        appTransactionID = appTransaction.appTransactionID
        #if canImport(StoreKit, _version: 816.2.14)
        if #available(iOS 27.0, macOS 27.0, tvOS 27.0, watchOS 27.0, visionOS 27.0, *) {
            storeType = StoreType(rawValue: appTransaction.storeType.rawValue)
        }
        #endif
    }

    /// Returns a copy with the app acquisition identifier for a test or preview.
    public func withAppTransactionID(_ appTransactionID: String?) -> AppPurchaseInfo {
        var copy = self
        copy.appTransactionID = appTransactionID
        return copy
    }

    /// Returns a copy with the App Store acquisition type for a test or preview.
    public func withStoreType(_ storeType: StoreType?) -> AppPurchaseInfo {
        var copy = self
        copy.storeType = storeType
        return copy
    }
}
