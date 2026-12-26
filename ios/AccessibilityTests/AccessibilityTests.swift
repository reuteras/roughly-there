import XCTest

/// Apple's accessibility audit of each screen, with the sample content that the screenshots use: labels, contrast,
/// text that is cut off or doesn't grow, and small buttons. It sees only what is on the screen, without scrolling.
/// It doesn't replace trying the app with VoiceOver.
@MainActor
final class AccessibilityTests: XCTestCase {
    func testPairing() throws { try audit("pairing") }
    func testApprove() throws { try audit("approve") }
    func testSetup() throws { try audit("setup") }
    func testHome() throws { try audit("home") }
    func testPrivateTime() throws { try audit("private") }
    func testSharing() throws { try audit("sharing") }
    func testPlace() throws { try audit("place") }
    func testRoute() throws { try audit("route") }
    func testHistory() throws { try audit("history") }
    func testSettings() throws { try audit("settings") }

    private func audit(_ screen: String) throws {
        continueAfterFailure = true
        // Swedish too, since longer words are cut off sooner.
        for language in ["en", "sv"] {
            let app = XCUIApplication()
            app.launchEnvironment["DEMO"] = screen
            app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", "\(language)_SE"]
            app.launch()
            guard app.buttons.firstMatch.waitForExistence(timeout: 60) else {
                XCTFail("\(screen) in \(language) did not appear")
                continue
            }
            let picture = XCTAttachment(screenshot: app.screenshot())
            picture.name = "\(screen)-\(language)"
            add(picture)
            try app.performAccessibilityAudit { issue in
                let element = issue.element
                XCTFail("""
                    \(screen) in \(language): \(issue.compactDescription) \
                    [\(element.map { "type \($0.elementType.rawValue), \"\($0.label)\", \($0.frame)" } ?? "no element")] \
                    \(issue.detailedDescription)
                    """)
                // Reported above, with more about where it is.
                return true
            }
        }
    }
}
