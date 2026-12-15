import Foundation
import Testing
import XCUIAutomation

@MainActor
@Suite(.serialized, .timeLimit(.minutes(2)))
struct PaywallScenarioTests {
    @Test func ownerManagesInvitationsAndAddsASeat() throws {
        let app = launch("groupOwner")
        defer { app.terminate() }
        let current = app.staticTexts["group.currentSeats"]
        try #require(current.waitForExistence(timeout: 15))
        #expect(current.label.contains("3 seats"))
        #expect(current.label.contains("$10.97"))
        let renewal = app.staticTexts["group.renewalSeats"]
        #expect(renewal.label.contains("2 seats"))
        #expect(renewal.label.contains("$7.98"))

        try tapScrolling(to: app.buttons["group.invite"], in: app)
        let invitations = app.alerts["Group Invitations"]
        try #require(invitations.waitForExistence(timeout: 5))
        invitations.buttons["Done"].tap()
        try tapScrolling(to: app.buttons["group.addSeats"], in: app)
        let total = app.staticTexts["group.periodTotal"]
        try #require(total.waitForExistence(timeout: 5))
        #expect(total.label.contains("$13.96"))
        #expect(app.staticTexts["group.proration"].exists)
        app.buttons["group.confirm"].tap()

        let fourSeats = NSPredicate(format: "label CONTAINS %@", "4 seats")
        for id in ["group.currentSeats", "group.renewalSeats"] {
            let updated = app.staticTexts.matching(identifier: id).matching(fourSeats).firstMatch
            #expect(updated.waitForExistence(timeout: 10))
        }
    }

    @Test func assignedMemberHasAccessWithoutOrganizerOrPurchaseControls() throws {
        let app = launch("assignedMember")
        defer { app.terminate() }
        let access = app.staticTexts["group.assigned"]
        try #require(access.waitForExistence(timeout: 15))
        #expect(access.label.contains("Premium access through your group"))
        for id in ["plan.purchase", "group.invite", "group.addSeats", "billing.selectCommitment"] {
            #expect(!app.buttons[id].exists)
        }
    }

    @Test func customerReviewsMonthlyPriceAndFullCommitmentBeforeBuying() throws {
        let app = launch("newCustomer")
        defer { app.terminate() }
        try #require(app.buttons["plan.purchase"].waitForExistence(timeout: 15))
        try tapScrolling(to: app.buttons["billing.selectCommitment"], in: app)
        let terms = app.staticTexts["billing.commitment"]
        try #require(terms.waitForExistence(timeout: 5))
        #expect(terms.label.contains("$3.99 per month for 1 year"))
        #expect(terms.label.contains("$47.88"))
        app.buttons["billing.confirm"].tap()

        // The purchased plan keeps its commitment visible after the checkout closes.
        try #require(app.buttons["billing.confirm"].waitForNonExistence(timeout: 5))
        #expect(terms.waitForExistence(timeout: 10))
        #expect(!app.buttons["billing.selectCommitment"].exists)
    }

    private func launch(_ scenario: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-DemoScenario", scenario, "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launch()
        return app
    }

    private func tapScrolling(to button: XCUIElement, in app: XCUIApplication) throws {
        for _ in 0..<6 {
            if button.exists && button.isHittable { break }
            app.swipeUp()
        }
        try #require(button.exists && button.isHittable)
        button.tap()
    }
}
