import XCTest

final class ProjectionModeUITests: XCTestCase {
    @MainActor
    func testProjectionModeAndOperatorNavigationRemainUsable() throws {
        let app = XCUIApplication()
        app.launchArguments = [
            "-presentation.projection-mode", "NO",
            "-navigation.trainer-mode", "YES"
        ]
        app.launch()

        let projectionToggle = app.buttons["projection-mode-toggle"]
        XCTAssertTrue(projectionToggle.waitForExistence(timeout: 10))
        projectionToggle.click()

        let operatorEntry = app.staticTexts["Régie des démos"]
        XCTAssertTrue(operatorEntry.waitForExistence(timeout: 5))
        operatorEntry.click()

        XCTAssertTrue(app.staticTexts["Régie du module 2"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.descendants(matching: .any)["demo-scenario-D9"].waitForExistence(timeout: 5))

        // Le bouton reste accessible à grande taille : le mode peut être quitté sans redémarrer.
        XCTAssertTrue(projectionToggle.isHittable)
        projectionToggle.click()
    }
}
