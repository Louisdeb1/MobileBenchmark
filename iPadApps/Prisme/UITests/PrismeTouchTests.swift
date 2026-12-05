import XCTest

/// A round of "Trois minutes" played with simulated thumbs: auto-aim off, so every point
/// scored comes from the right stick. Then pause, resume and give up, through the real buttons.
final class PrismeTouchTests: XCTestCase {
    @MainActor
    func testTheThumbsPlayARound() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-autoAim", "NO"]
        app.launch()

        let timed = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Trois minutes")).firstMatch
        XCTAssertTrue(timed.waitForExistence(timeout: 30), "the title screen is missing")
        attach("1 titre")
        timed.tap()

        let score = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Score ")).firstMatch
        let clock = app.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@", "Temps restant")).firstMatch
        XCTAssertTrue(score.waitForExistence(timeout: 10), "the score is missing")
        XCTAssertTrue(clock.waitForExistence(timeout: 5), "the clock is missing")
        let timeAtStart = Self.firstNumber(in: clock.label)

        let screen = app.windows.firstMatch
        // Left thumb: a short move.
        let left = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.72))
        left.press(forDuration: 0.1, thenDragTo: left.withOffset(CGVector(dx: 50, dy: -30)),
                   withVelocity: .slow, thenHoldForDuration: 1.5)
        // Right thumb: aim and fire in four directions.
        let right = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.72))
        for (dx, dy) in [(0.0, -60.0), (60.0, 0.0), (0.0, 60.0), (-60.0, 0.0)] {
            right.press(forDuration: 0.1, thenDragTo: right.withOffset(CGVector(dx: dx, dy: dy)),
                        withVelocity: .fast, thenHoldForDuration: 3)
        }
        attach("2 en jeu")
        let points = Self.firstNumber(in: score.label)
        let timeLeft = Self.firstNumber(in: clock.label)
        print("score \(points), clock \(timeAtStart) s then \(timeLeft) s")
        XCTAssertGreaterThan(points, 0, "the right stick scored nothing")
        XCTAssertLessThan(timeLeft, timeAtStart, "the clock did not run")

        app.buttons["Pause"].tap()
        XCTAssertTrue(app.staticTexts["Pause"].waitForExistence(timeout: 5), "the pause menu did not open")
        attach("3 pause")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Reprendre")).firstMatch.tap()
        XCTAssertTrue(app.buttons["Pause"].waitForExistence(timeout: 5), "the round did not resume")

        // Give up: the menu button, then the confirmation.
        app.buttons["Pause"].tap()
        XCTAssertTrue(app.staticTexts["Pause"].waitForExistence(timeout: 5), "the pause menu did not reopen")
        for _ in 0..<3 where !timed.exists {
            let quit = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Abandonner"))
            quit.allElementsBoundByIndex.filter(\.isHittable).last?.tap()
            _ = timed.waitForExistence(timeout: 3)
        }
        XCTAssertTrue(timed.exists, "giving up did not lead back to the title")
    }

    private static func firstNumber(in label: String) -> Int {
        let digits = label.drop(while: { !$0.isNumber }).prefix(while: \.isNumber)
        return Int(digits) ?? -1
    }

    @MainActor
    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
