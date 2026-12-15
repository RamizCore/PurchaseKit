public import Foundation
import StoreKit

/// A subscription included in a bundle, with its standalone price and subscription group.
public struct StoreBundledSubscription: Identifiable, Hashable, Sendable {
    public let id: String
    public let displayName: String
    public let description: String
    public let price: Decimal
    public let displayPrice: String
    public let isFamilyShareable: Bool
    public let subscriptionGroupID: String
    public let subscriptionGroupLevel: Int
    public let subscriptionGroupDisplayName: String

    public init(
        id: String, displayName: String, description: String, price: Decimal, displayPrice: String,
        isFamilyShareable: Bool, subscriptionGroupID: String, subscriptionGroupLevel: Int,
        subscriptionGroupDisplayName: String
    ) {
        self.id = id
        self.displayName = displayName
        self.description = description
        self.price = price
        self.displayPrice = displayPrice
        self.isFamilyShareable = isFamilyShareable
        self.subscriptionGroupID = subscriptionGroupID
        self.subscriptionGroupLevel = subscriptionGroupLevel
        self.subscriptionGroupDisplayName = subscriptionGroupDisplayName
    }
}

#if canImport(StoreKit, _version: 816.2.14)
@available(iOS 27.0, macOS 27.0, tvOS 27.0, watchOS 27.0, visionOS 27.0, *)
extension StoreBundledSubscription {
    init(_ subscription: Product.SubscriptionInfo.BundledSubscription) {
        self.init(
            id: subscription.id, displayName: subscription.displayName, description: subscription.description,
            price: subscription.price, displayPrice: subscription.displayPrice,
            isFamilyShareable: subscription.isFamilyShareable, subscriptionGroupID: subscription.subscriptionGroupID,
            subscriptionGroupLevel: subscription.subscriptionGroupLevel,
            subscriptionGroupDisplayName: subscription.subscriptionGroupDisplayName
        )
    }
}
#endif
