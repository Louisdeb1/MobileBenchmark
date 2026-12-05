import XCTest

/// Plays the first sheet the way a player does, with a finger on the simulator's screen:
/// table of contents, sheet 1, one stroke on the paper, release, three stars.
final class TraceTouchTests: XCTestCase {
    @MainActor
    func testAFingerStrokeSolvesTheFirstSheet() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = XCUIApplication()
        app.launch()

        let tile = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Feuille 1,")).firstMatch
        XCTAssertTrue(tile.waitForExistence(timeout: 30), "the first sheet's tile is missing")
        tile.tap()

        let board = app.descendants(matching: .any).matching(identifier: "board").firstMatch
        XCTAssertTrue(board.waitForExistence(timeout: 10), "the drawing sheet is missing")
        let gauge = app.descendants(matching: .any)["Encre restante"]
        XCTAssertTrue(gauge.waitForExistence(timeout: 5), "the ink gauge is missing")
        let inkBefore = Self.inkLeft(gauge)
        XCTAssertGreaterThan(inkBefore, 0, "the ink gauge reads \(String(describing: gauge.value))")
        attach(app, "1 feuille 1")

        // The sheet is 140 × 100 units, centred in the board with 10 points of margin (see `Viewport`).
        let size = board.frame.size
        print("board frame \(board.frame), window \(app.windows.firstMatch.frame)")
        let scale = min((size.width - 20) / 140, (size.height - 20) / 100)
        let origin = CGPoint(x: (size.width - 140 * scale) / 2, y: (size.height - 100 * scale) / 2)
        func spot(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
            board.coordinate(withNormalizedOffset: CGVector(dx: (origin.x + x * scale) / size.width,
                                                            dy: (origin.y + y * scale) / size.height))
        }

        // A straight slope under the marble, 64 units of ink, par 75.
        spot(19, 28).press(forDuration: 0.3, thenDragTo: spot(78, 52), withVelocity: .slow, thenHoldForDuration: 0.2)
        let inkAfter = Self.inkLeft(gauge)
        print("ink left: \(inkBefore) before, \(inkAfter) after the stroke")
        XCTAssertLessThan(inkAfter, inkBefore - 50, "the finger did not leave a stroke")
        attach(app, "2 trait au doigt")

        app.buttons["Lâcher la bille"].tap()
        XCTAssertTrue(app.staticTexts["Réussi"].waitForExistence(timeout: 30), "the marble did not reach the ring")
        XCTAssertTrue(app.descendants(matching: .any)["3 étoiles sur 3"].waitForExistence(timeout: 5),
                      "the sheet was won with fewer than three stars")
        attach(app, "3 réussi")
    }

    /// The gauge reads "137 sur 200".
    @MainActor
    private static func inkLeft(_ gauge: XCUIElement) -> Int {
        let value = gauge.value as? String ?? ""
        return Int(value.split(separator: " ").first ?? "") ?? -1
    }

    @MainActor
    private func attach(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }
}
