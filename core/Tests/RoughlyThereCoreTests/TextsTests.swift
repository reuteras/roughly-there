import XCTest
@testable import RoughlyThereCore

final class TextsTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_766_400_000) // 10:40 UTC

    func testAnswersInSwedish() throws {
        let bundle = try XCTUnwrap(Texts.resources(in: "sv")), utc = try XCTUnwrap(TimeZone(identifier: "UTC"))
        func text(_ content: Answer.Content, after seconds: Double = 0) -> [String] {
            let text = AnswerText(Answer(content: content, madeAt: now), now: now + seconds, timeZone: utc,
                locale: Locale(identifier: "sv_SE"), bundle: bundle)
            return [text.title, text.detail]
        }
        let area = Area(containing: Point(latitude: 59.3, longitude: 18), sizeMeters: 2_000)
        var route = RouteStatus(from: "Hemma", to: "På jobbet", leftAt: now, usualMinutes: 30)
        XCTAssertEqual(text(.place(label: "På jobbet")), ["På jobbet", "Kl. 10:40"])
        XCTAssertEqual(text(.area(area)), ["Någonstans i det här området", "Cirka 2 km brett, kl. 10:40"])
        XCTAssertEqual(text(.exact(point: area.center, accuracy: 12)), ["På kartan", "Inom 12 m, kl. 10:40"])
        XCTAssertEqual(text(.privateTime(message: "Ute", area: area)),
            ["Ute", "Någonstans i ett område som är cirka 2 km brett"])
        XCTAssertEqual(text(.unavailable), ["Inte tillgänglig", ""])
        XCTAssertEqual(text(.onRoute(route)),
            ["Troligen på väg: Hemma → På jobbet", "Gick kl. 10:40, tar oftast 30 min"])
        XCTAssertEqual(text(.onRoute(route), after: 7_200), ["Ingen nyare position", "Lämnade Hemma kl. 10:40"])
        route.lastStation = "Slussen"
        route.lastStationAt = now + 300
        XCTAssertEqual(text(.onRoute(route)), ["På väg: Hemma → På jobbet",
            "Gick kl. 10:40, tar oftast 30 min. Senast nära Slussen, kl. 10:45"])
    }

    func testChoicesAndErrorsHaveSwedishTexts() throws {
        let bundle = try XCTUnwrap(Texts.resources(in: "sv"))
        for code in Texts.errors.keys {
            XCTAssertNotEqual(Texts.error(code, bundle: bundle), Texts.error(code), code)
        }
        for text in Precision.allCases.map(\.title) + PrivateTime.suggestedMessages {
            XCTAssertNotEqual(bundle.localizedString(forKey: text, value: text, table: nil), text)
        }
        XCTAssertNil(Texts.error("something_new"))
    }
}
