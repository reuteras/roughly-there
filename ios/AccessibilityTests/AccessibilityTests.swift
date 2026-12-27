import XCTest

/// Apple's accessibility audit of each screen, with the sample content that the screenshots use: labels, contrast,
/// text that doesn't grow, and small buttons. It sees only what is on the screen, without scrolling.
/// It doesn't replace trying the app with VoiceOver, or looking at the pictures with the largest text.
@MainActor
final class AccessibilityTests: XCTestCase {
    func testPairing() throws { try audit("pairing") }
    func testApprove() throws { try audit("approve") }
    func testSetup() throws { try audit("setup") }
    func testHome() throws { try audit("home") }
    func testExactRequest() throws { try audit("exact") }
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
            let app = open(screen, in: language, textSize: "L")
            // Later than the first text, so that the whole screen is there.
            XCTAssert(app.buttons.firstMatch.waitForExistence(timeout: 60), "\(screen) in \(language) has no button")
            let bars = [app.navigationBars.firstMatch, app.tabBars.firstMatch].filter(\.exists).map(\.frame)
            var fading = textsNearBars(in: app, bars: bars)
            let hasMap = app.maps.firstMatch.exists
            try app.performAccessibilityAudit { issue in
                if self.isApples(issue, bars: bars, hasMap: hasMap) { return true }
                // The audit doesn't always say which element it is about. Then there can be as many as there are
                // texts that fade out.
                if issue.auditType == .contrast, issue.element == nil, fading > 0 {
                    fading -= 1
                    return true
                }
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

    private func isNear(_ frame: CGRect, _ bars: [CGRect]) -> Bool {
        bars.contains { $0.insetBy(dx: 0, dy: -20).intersects(frame) }
    }

    /// How many texts and buttons are next to a bar or under it, without those that belong to the bar.
    private func textsNearBars(in app: XCUIApplication, bars: [CGRect]) -> Int {
        let ofBars = [app.navigationBars, app.tabBars].flatMap { bar in
            [bar.staticTexts, bar.buttons].flatMap { $0.allElementsBoundByIndex.map(\.label) }
        }
        return [app.staticTexts, app.buttons].flatMap(\.allElementsBoundByIndex)
            .filter { !ofBars.contains($0.label) && isNear($0.frame, bars) }.count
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
            return isNear(frame, bars)
        case .hitRegion:
            // The link to the map's terms.
            return issue.detailedDescription.contains("MKAttributionLabel")
        case .elementDetection:
            // The names on the map.
            return hasMap && issue.element == nil
        case .textClipped:
            // Reported for rows that wrap as they should. The pictures show whether text is cut off.
            return true
        case .dynamicType:
            // iOS limits how much the buttons in a bar grow, and text that is pushed off the screen by larger text
            // is reported too. Text of a fixed size is "unsupported", not "partially".
            return issue.compactDescription.contains("partially unsupported")
        default:
            return false
        }
    }
}

/// Pictures of whole screens with the largest text, for a person to look at: the audit can't tell whether they work.
@MainActor
final class LargeTextPictures: XCTestCase {
    func testPairing() { scroll("pairing") }
    func testApprove() { scroll("approve") }
    func testSetup() { scroll("setup") }
    func testHome() { scroll("home") }
    func testExactRequest() { scroll("exact") }
    func testPrivateTime() { scroll("private") }
    func testSharing() { scroll("sharing") }
    func testPlace() { scroll("place") }
    func testRoute() { scroll("route") }
    func testHistory() { scroll("history") }
    func testSettings() { scroll("settings") }

    private func scroll(_ screen: String) {
        for language in ["en", "sv"] {
            let app = open(screen, in: language, textSize: "AccessibilityXXXL")
            for page in 2...5 {
                // In the margin, since a map would move instead.
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.8))
                start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -500)))
                attach(app, name: "\(screen)-\(language)-large-\(page)")
            }
        }
    }
}

@MainActor
private extension XCTestCase {
    /// Starts the app on a screen, and attaches a picture of it.
    func open(_ screen: String, in language: String, textSize: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DEMO"] = screen
        app.launchArguments = [
            "-AppleLanguages", "(\(language))", "-AppleLocale", "\(language)_SE",
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategory\(textSize)"
        ]
        app.launch()
        XCTAssert(app.staticTexts.firstMatch.waitForExistence(timeout: 60), "\(screen) in \(language) did not appear")
        attach(app, name: "\(screen)-\(language)-\(textSize)")
        return app
    }

    func attach(_ app: XCUIApplication, name: String) {
        let picture = XCTAttachment(screenshot: app.screenshot(), quality: .medium)
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}
