//
//  GroupPurchaseViews.swift
//  PaywallDemo
//

import RKPurchaseKit
import SwiftUI
import UIKit

extension StoreProduct {
    /// These terms describe one monthly payment and the full commitment.
    var monthlyCommitment: String? {
        for terms in pricingTerms where terms.billingPlanType == .monthly {
            if case let .singlePrice(billing, commitment) = terms.pricingModel,
               let bill = billing.period, let term = commitment.period {
                let duration = term.value == 1 ? "1 \(OfferText.period(term))" : OfferText.period(term)
                return "\(billing.displayPrice) per \(OfferText.period(bill)) for \(duration). Total commitment: \(commitment.displayPrice)."
            }
        }
        return nil
    }

    var requiresMonthlyCommitment: Bool {
        monthlyCommitment != nil && !pricingTerms.contains { $0.billingPlanType == .upFront }
    }

    func groupPeriodPrice(seats: Int) -> String? {
        guard let total = totalPrice(forSeats: seats),
              let terms = pricingTerms.first(where: {
                  $0.billingPlanType == .upFront && $0.totalPrice(forSeats: seats) != nil
              }),
              case let .seatBased(tiers) = terms.pricingModel,
              let period = tiers.first?.billingInfo.period else { return nil }
        let style = product?.priceFormatStyle
            ?? Decimal.FormatStyle.Currency(code: currencyCode, locale: Locale(identifier: "en_US"))
        return "\(total.formatted(style)) per \(OfferText.period(period))"
    }
}

struct GroupOwnerView: View {
    let model: PaywallModel
    let product: StoreProduct
    let addSeats: () -> Void
    @State private var presenter = UIViewController()
    @State private var inviting = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Your Group", systemImage: "person.3.fill")
                .font(.title3.bold())
                .accessibilityAddTraits(.isHeader)
            if let count = model.currentSeats {
                Text(seatSummary("Active now", count: count, product: product))
                    .accessibilityIdentifier("group.currentSeats")
            }
            if let status = model.ownerStatus {
                if status.willAutoRenew, let seats = status.renewalQuantity {
                    let renewalProduct = model.plans.first {
                        $0.productID == (status.autoRenewProductID ?? product.productID)
                    }
                    if let price = status.renewalPrice, let currency = status.currencyCode {
                        let amount = price.formatted(.currency(code: currency))
                        Text("At renewal: \(seatLabel(seats)) · \(amount)")
                            .accessibilityIdentifier("group.renewalSeats")
                    } else {
                        Text(seatSummary("At renewal", count: seats, product: renewalProduct))
                            .accessibilityIdentifier("group.renewalSeats")
                    }
                } else if !status.willAutoRenew {
                    Text("Auto-renew is off.")
                        .accessibilityIdentifier("group.renewalSeats")
                }
            }
            Button("Manage Invitations", systemImage: "person.badge.plus") {
                inviting = true
                Task {
                    await model.invite(from: presenter)
                    inviting = false
                }
            }
            .disabled(inviting)
            .accessibilityIdentifier("group.invite")
            if let count = model.currentSeats, count < Checkout.maximumSeats,
               model.banner?.isRecoverable != true,
               product.supportsMultiSeatPurchase == true,
               product.totalPrice(forSeats: count + 1) != nil {
                Button("Add Seats", systemImage: "plus", action: addSeats)
                    .accessibilityIdentifier("group.addSeats")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(.background.secondary, in: .rect(cornerRadius: 20))
        .background { InvitationPresenter(controller: presenter).frame(width: 0, height: 0) }
    }

    private func seatLabel(_ count: Int) -> String {
        count == 1 ? "1 seat" : "\(count) seats"
    }

    private func seatSummary(_ title: String, count: Int, product: StoreProduct?) -> String {
        let seats = seatLabel(count)
        guard let price = product?.groupPeriodPrice(seats: count) else { return "\(title): \(seats)" }
        return "\(title): \(seats) · \(price) at current prices"
    }
}

/// Presents Apple's controller-based sheet from the window containing this view.
private struct InvitationPresenter: UIViewControllerRepresentable {
    let controller: UIViewController
    func makeUIViewController(context: Context) -> UIViewController { controller }
    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}
}

enum Checkout: Identifiable {
    /// StoreKit accepts up to 100 seats per subscription.
    static let maximumSeats = 100

    case group(StoreProduct, currentSeats: Int)
    case commitment(StoreProduct)

    var product: StoreProduct {
        switch self {
        case let .group(product, _), let .commitment(product): product
        }
    }

    var id: String {
        switch self {
        case let .group(product, count): "group-\(product.productID)-\(count)"
        case let .commitment(product): "commitment-\(product.productID)"
        }
    }
}

struct CheckoutView: View {
    let checkout: Checkout
    let buy: (PurchaseOptions) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var targetSeats: Int

    init(checkout: Checkout, buy: @escaping (PurchaseOptions) -> Void) {
        self.checkout = checkout
        self.buy = buy
        if case let .group(_, currentSeats) = checkout {
            _targetSeats = State(initialValue: max(2, currentSeats + 1))
        } else {
            _targetSeats = State(initialValue: 1)
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section(checkout.product.displayName) {
                    switch checkout {
                    case let .group(product, current):
                        Stepper(
                            "Total seats: \(targetSeats)",
                            onIncrement: targetSeats < Checkout.maximumSeats && product.totalPrice(forSeats: targetSeats + 1) != nil
                                ? { targetSeats += 1 } : nil,
                            onDecrement: targetSeats > max(2, current + 1) ? { targetSeats -= 1 } : nil
                        )
                        .accessibilityIdentifier("group.selection")
                        .accessibilityValue(Text("\(targetSeats)"))
                        if let total = product.groupPeriodPrice(seats: targetSeats) {
                            Text("Full billing period: \(total)")
                                .accessibilityIdentifier("group.periodTotal")
                        }
                        if current > 0 {
                            Text("Due today for the additional seats: Apple calculates the prorated charge and shows it before you confirm.")
                                .accessibilityIdentifier("group.proration")
                        }
                    case let .commitment(product):
                        if let terms = product.monthlyCommitment {
                            Text(terms).accessibilityIdentifier("billing.commitment")
                        }
                    }
                }
                Section {
                    Button("Continue to Purchase") {
                        var options = PurchaseOptions.none
                        switch checkout {
                        case .group:
                            options.seats = targetSeats
                        case .commitment:
                            options.billingPlanType = .monthly
                        }
                        buy(options)
                        dismiss()
                    }
                    .disabled(!canPurchase)
                    .accessibilityIdentifier(confirmIdentifier)
                }
            }
            .navigationTitle(checkoutTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var checkoutTitle: String {
        switch checkout {
        case let .group(_, count): count > 0 ? "Add Seats" : "Group Purchase"
        case .commitment: "Monthly Payments"
        }
    }

    private var confirmIdentifier: String {
        switch checkout {
        case .group: "group.confirm"
        case .commitment: "billing.confirm"
        }
    }

    private var canPurchase: Bool {
        switch checkout {
        case let .group(product, current): targetSeats >= 2 && targetSeats > current && product.totalPrice(forSeats: targetSeats) != nil
        case let .commitment(product): product.monthlyCommitment != nil
        }
    }
}
