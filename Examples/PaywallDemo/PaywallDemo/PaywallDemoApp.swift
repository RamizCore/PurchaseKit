//
//  PaywallDemoApp.swift
//  PaywallDemo
//

import RKPurchaseKit
import SwiftUI

@main
struct PaywallDemoApp: App {
    // The hosted test creates SKTestSession before the first StoreKit listener or request.
    private let isStoreKitTestHost = ProcessInfo.processInfo.arguments.contains("-StoreKitIntegrationTests")

    init() {
        guard !isStoreKitTestHost else { return }
        // Configure once, as early as possible. Besides naming the products, this starts the
        // kit's transaction listener: purchases approved while the app was closed (Ask to
        // Buy, renewals, purchases on another device) are delivered as soon as it launches.
        // Calling it twice is a programmer error and traps.
        PurchasesManager.configure(identifiers: Catalog.all)
    }

    var body: some Scene {
        WindowGroup {
            if isStoreKitTestHost {
                Color.clear
            } else {
                RootView()
            }
        }
    }
}
