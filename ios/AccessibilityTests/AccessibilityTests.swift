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
            // For a person to look at: the audit can't tell whether a screen works with the largest text.
            open(screen, in: language, textSize: "AccessibilityXXXL")
            let app = open(screen, in: language, textSize: "L")
            let bars = [app.navigationBars.firstMatch, app.tabBars.firstMatch].filter(\.exists).map(\.frame)
            let hasMap = app.maps.firstMatch.exists
            try app.performAccessibilityAudit { issue in
                if self.isApples(issue, bars: bars, hasMap: hasMap) { return true }
                let element = issue.element.map { "type \($0.elementType.rawValue), \"\($0.label)\", \($0.frame)" }
                XCTFail("""
                    \(screen) in \(language): \(issue.compactDescription) [\(element ?? "no element")] \
                    \(issue.detailedDescription)
                    """)
                // Reported above, with more about where it is.
                return true
            }
        }
    }

    /// Starts the app on a screen, and attaches a picture of it.
    @discardableResult
    private func open(_ screen: String, in language: String, textSize: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DEMO"] = screen
        app.launchArguments = [
            "-AppleLanguages", "(\(language))", "-AppleLocale", "\(language)_SE",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(textSize)"
        ]
        app.launch()
        XCTAssert(app.buttons.firstMatch.waitForExistence(timeout: 60), "\(screen) in \(language) did not appear")
        let picture = XCTAttachment(screenshot: app.screenshot())
        picture.name = "\(screen)-\(language)-\(textSize)"
        picture.lifetime = .keepAlways
        add(picture)
        return app
    }

    /// What the app can't change, or what is not a problem.
    private func isApples(_ issue: XCUIAccessibilityAuditIssue, bars: [CGRect], hasMap: Bool) -> Bool {
        switch issue.auditType {
        case .contrast:
            // iOS's own blue, red and gray, which the app uses everywhere. iOS makes them darker for those who
            // turn on Increase Contrast.
            if issue.compactDescription.contains("nearly passed") { return true }
            // Text that is scrolled in under a bar fades out.
            guard let frame = issue.element?.frame else { return false }
            return bars.contains { $0.insetBy(dx: 0, dy: -20).intersects(frame) }
        case .hitRegion:
            // The link to the map's terms.
            return issue.detailedDescription.contains("MKAttributionLabel")
        case .elementDetection:
            // The names on the map.
            return hasMap && issue.element == nil
        case .textClipped:
            // One line, which scrolls sideways.
            return issue.element?.elementType == .textField
        default:
            return false
        }
    }
}
