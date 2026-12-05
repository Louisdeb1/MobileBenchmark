import XCTest

/// A round of "Trois minutes" played with simulated thumbs: auto-aim off, so every point
/// scored comes from the right stick, swept through eight directions. Pause and resume go through the real buttons.
/// Each simulated gesture takes the simulator many seconds, so the round may well be over
/// by the time the score is read: the result screen then gives it.
final class PrismeTouchTests: XCTestCase {
    @MainActor
    func testTheThumbsPlayARound() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launchArguments = ["-autoAim", "NO", "-renderScale", "0.7", "-fps", "60"]
        app.launch()

        let timed = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Trois minutes")).firstMatch
        XCTAssertTrue(timed.waitForExistence(timeout: 30), "the title screen is missing")
        attach("1 titre")
        timed.tap()

        let pause = app.buttons["Pause"]
        XCTAssertTrue(pause.waitForExistence(timeout: 10), "the round did not start")
        pause.tap()
        XCTAssertTrue(app.staticTexts["Pause"].waitForExistence(timeout: 10), "the pause menu did not open")
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Reprendre")).firstMatch.tap()
        XCTAssertTrue(pause.waitForExistence(timeout: 10), "the round did not resume")

        let screen = app.windows.firstMatch
        // Left thumb: a short move. Right thumb: a sweep through eight directions, firing all along.
        let left = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.18, dy: 0.72))
        left.press(forDuration: 0.1, thenDragTo: left.withOffset(CGVector(dx: 50, dy: -30)),
                   withVelocity: .fast, thenHoldForDuration: 1)
        let right = screen.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.72))
        for k in 0..<8 {
            let angle = Double(k) * .pi / 4
            right.press(forDuration: 0.1, thenDragTo: right.withOffset(CGVector(dx: 60 * cos(angle), dy: 60 * sin(angle))),
                        withVelocity: .fast, thenHoldForDuration: 5)
            if !pause.exists { break }  // the round is over
        }

        var points = -1
        if pause.exists {
            pause.tap()
            let line = app.staticTexts.matching(
                NSPredicate(format: "label BEGINSWITH %@ AND NOT (label CONTAINS %@)", "Score", "multiplicateur")).firstMatch
            XCTAssertTrue(line.waitForExistence(timeout: 10), "the pause menu shows no score")
            points = Self.digits(line.label)
            attach("2 pause")
        } else {
            XCTAssertTrue(app.staticTexts["Temps écoulé"].waitForExistence(timeout: 10),
                          "the round neither runs nor shows its result")
            let result = app.staticTexts.allElementsBoundByIndex.map(\.label)
                .first { !$0.isEmpty && $0.allSatisfy { $0.isNumber || $0.isWhitespace } }
            points = Self.digits(result ?? "")
            attach("2 fin de partie")
        }
        print("score \(points)")
        XCTAssertGreaterThan(points, 0, "the right stick scored nothing")
    }

    private static func digits(_ label: String) -> Int {
        Int(label.filter(\.isNumber)) ?? -1
    }

    @MainActor
    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
