import XCTest
@testable import RoughlyThereCore

final class AnswerTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_766_400_000) // 10:40 UTC
    let work = Place(label: "Work", center: Point(latitude: 59.3326, longitude: 18.0649), radius: 200)
    let home = Place(label: "Home", center: Point(latitude: 59.2930, longitude: 18.0830), radius: 80)
    let slussen = Station(name: "Slussen", center: Point(latitude: 59.3195, longitude: 18.0722))

    func fix(_ latitude: Double, _ longitude: Double, accuracy: Double = 10, age: Double = 0) -> Fix {
        Fix(point: Point(latitude: latitude, longitude: longitude), accuracy: accuracy, date: now - age)
    }

    func commute() -> SharingSettings {
        var settings = SharingSettings()
        settings.places = [work, home]
        settings.routes = [Route(from: home.id, to: work.id, stations: [slussen], usualMinutes: 30)]
        return settings
    }

    func content(_ settings: SharingSettings, _ fix: Fix?, _ departure: Departure? = nil) -> Answer.Content {
        AnswerBuilder.answer(settings: settings, fix: fix, departure: departure, now: now).content
    }

    func testAtWorkSharesTheSameWhereverInItEvenWithExactPrecision() throws {
        var settings = commute()
        settings.precision = .exact
        let answer = AnswerBuilder.answer(settings: settings, fix: fix(59.3331, 18.0655), departure: nil, now: now)
        XCTAssertEqual(answer.content, .place(label: "Work", outline: work.outline))
        XCTAssertEqual(content(settings, fix(59.3320, 18.0640)), answer.content)
        let json = try XCTUnwrap(String(bytes: JSONEncoder().encode(answer), encoding: .utf8))
        XCTAssertFalse(json.contains("59.3331") || json.contains("18.0655"), json)
    }

    func testAPlaceIsOnlyANameWhenNoPositionIsShared() throws {
        var settings = commute()
        settings.precision = .nothing
        let answer = AnswerBuilder.answer(settings: settings, fix: fix(59.3331, 18.0655), departure: nil, now: now)
        XCTAssertEqual(answer.content, .place(label: "Work"))
        let json = try XCTUnwrap(String(bytes: JSONEncoder().encode(answer), encoding: .utf8))
        XCTAssertFalse(json.contains("59.3") || json.contains("latitude"), json)
    }

    func testSizeOfAPlaceDecidesWhatCountsAsInside() {
        var settings = SharingSettings()
        let outside = fix(59.3380, 18.0649) // 600 m north
        settings.places = [work]
        XCTAssertNotEqual(content(settings, outside),
            .place(label: "Work", outline: settings.places[0].outline))
        settings.places[0].radius = 800
        XCTAssertEqual(content(settings, outside), .place(label: "Work", outline: settings.places[0].outline))
    }

    func testSmallestPlaceWins() {
        var settings = SharingSettings()
        settings.places = [Place(label: "Mall", center: work.center, radius: 500),
            Place(label: "Gym", center: work.center, radius: 50)]
        XCTAssertEqual(content(settings, fix(59.3326, 18.0649)),
            .place(label: "Gym", outline: settings.places[1].outline))
    }

    func testGridGivesTheSameAnswerAnywhereInASquare() {
        for precision in Precision.allCases {
            guard let size = precision.cellMeters else { continue }
            let area = Area(containing: Point(latitude: 59.31, longitude: 18.05), sizeMeters: size)
            for (north, east) in [(-0.49, -0.49), (0.49, 0.49), (0.0, 0.3)] {
                let point = Point(
                    latitude: area.center.latitude + north * size / Point.metersPerDegree,
                    longitude: area.center.longitude
                        + east * size / Point.metersPerDegree / cos(area.center.latitude * .pi / 180))
                XCTAssertEqual(Area(containing: point, sizeMeters: size), area)
                XCTAssertLessThan(area.center.distance(to: point), size)
            }
        }
    }

    func testLevelsGrowAndSettingsFromBeforeStillRead() throws {
        let sizes = Precision.allCases.compactMap(\.cellMeters)
        XCTAssertEqual(sizes, [100, 200, 500, 1_000, 2_000, 10_000, 50_000])
        XCTAssertEqual(Precision.allCases.first, .exact)
        XCTAssertEqual(Precision.allCases.last, .nothing)
        let saved = #"["block","neighbourhood","city","region"]"#
        let levels = try JSONDecoder().decode([Precision].self, from: Data(saved.utf8))
        XCTAssertEqual(levels, [.m500, .km2, .km10, .km50])
    }

    func testNoPositionMeansNoPosition() {
        var settings = SharingSettings()
        settings.precision = .nothing
        XCTAssertEqual(content(settings, fix(59.3, 18)), .unavailable)
    }

    func testAnUncertainPositionIsNeverShownAsASmallSquare() {
        var settings = SharingSettings()
        settings.precision = .m100
        for (accuracy, size) in [(50.0, 100.0), (65, 200), (3_000, 10_000), (25_000, 50_000)] {
            let fix = fix(59.3, 18, accuracy: accuracy)
            XCTAssertEqual(content(settings, fix), .area(Area(containing: fix.point, sizeMeters: size)))
        }
        XCTAssertEqual(content(settings, fix(59.3, 18, accuracy: 26_000)), .unavailable)
        // Never smaller than chosen, and still nothing when nothing is chosen.
        settings.precision = .km2
        let certain = fix(59.3, 18)
        XCTAssertEqual(content(settings, certain), .area(Area(containing: certain.point, sizeMeters: 2_000)))
        settings.precision = .nothing
        XCTAssertEqual(content(settings, fix(59.3, 18, accuracy: 3_000)), .unavailable)
    }

    func testAnUncertainPositionIsNotAtAPlace() {
        var settings = commute()
        XCTAssertEqual(content(settings, fix(59.3326, 18.0649, accuracy: 500)),
            .place(label: "Work", outline: work.outline))
        let uncertain = fix(59.3326, 18.0649, accuracy: 3_000)
        XCTAssertEqual(content(settings, uncertain), .area(Area(containing: uncertain.point, sizeMeters: 10_000)))
        settings.places[0].radius = 3_000
        XCTAssertEqual(content(settings, uncertain),
            .place(label: "Work", outline: settings.places[0].outline))
    }

    func testOldFixIsNotUsed() {
        XCTAssertEqual(content(commute(), fix(59.3326, 18.0649, age: 600)), .unavailable)
    }

    func testPrivateTimeStartsWithTheChosenDetailButNeverAFinerOne() throws {
        var settings = SharingSettings()
        XCTAssertEqual(settings.privatePrecision, .km10)
        settings.usualPrivatePrecision = .m500
        XCTAssertEqual(settings.privatePrecision, .km2, "the usual detail")
        settings.precision = .exact
        XCTAssertEqual(settings.privatePrecision, .m500)
        XCTAssertEqual(settings.privateChoices, [.m500, .km1, .km2, .km10, .km50, .nothing])
        settings.usualPrivatePrecision = .m100
        XCTAssertEqual(settings.privatePrecision, .m500)
        settings.precision = .nothing
        XCTAssertEqual([settings.privatePrecision], settings.privateChoices)

        // Settings from before there was a choice.
        let old = Data(#"{"precision":"block","places":[],"routes":[],"answersAutomatically":true}"#.utf8)
        XCTAssertNil(try JSONDecoder().decode(SharingSettings.self, from: old).usualPrivatePrecision)
    }

    func testPrivateTimeHidesPlacesAndRoutesAndNeverSharpens() {
        var settings = commute()
        settings.precision = .km10
        settings.privateTime = PrivateTime(message: "Busy", precision: .m500, start: now - 60, end: now + 60)
        let here = fix(59.3326, 18.0649)
        XCTAssertEqual(content(settings, here, Departure(place: home.id, leftAt: now - 60)),
            .privateTime(message: "Busy", area: Area(containing: here.point, sizeMeters: 10_000)))
        settings.precision = .exact
        settings.privateTime?.precision = .exact
        XCTAssertEqual(content(settings, here),
            .privateTime(message: "Busy", area: Area(containing: here.point, sizeMeters: 500)))
        settings.privateTime?.precision = .nothing
        XCTAssertEqual(content(settings, here), .privateTime(message: "Busy", area: nil))
        settings.privateTime?.end = now
        XCTAssertEqual(content(settings, here), .place(label: "Work", outline: work.outline))
    }

    func testRouteIsAGuessUntilAStationConfirmsIt() throws {
        var departure = Departure(place: work.id, leftAt: now - 600)
        let guess = AnswerBuilder.answer(settings: commute(), fix: nil, departure: departure, now: now)
        let utc = try XCTUnwrap(TimeZone(identifier: "UTC")), locale = Locale(identifier: "sv_SE")
        var text = AnswerText(guess, now: now, timeZone: utc, locale: locale, bundle: Texts.bundle)
        XCTAssertEqual(text.title, "Probably on route: Work → Home")
        XCTAssertEqual(text.detail, "Left 10:30, usually 30 min")

        departure.lastStation = slussen.id
        departure.lastStationAt = now - 120
        let confirmed = AnswerBuilder.answer(settings: commute(), fix: nil, departure: departure, now: now)
        text = AnswerText(confirmed, now: now, timeZone: utc, locale: locale, bundle: Texts.bundle)
        XCTAssertEqual(text.title, "On route: Work → Home")

        text = AnswerText(confirmed, now: now + 3600, timeZone: utc, locale: locale, bundle: Texts.bundle)
        XCTAssertEqual(text.title, "No newer position")
        XCTAssertEqual(text.detail, "Last seen near Slussen, 10:38")
    }

    func testRouteEndsOffTheLineAndAfterItsTime() {
        let departure = Departure(place: work.id, leftAt: now - 600)
        guard case .onRoute = content(commute(), fix(59.3150, 18.0740), departure) else {
            return XCTFail("on the line")
        }
        guard case .area = content(commute(), fix(59.3600, 17.9000), departure) else { return XCTFail("far away") }
        XCTAssertEqual(content(commute(), nil, Departure(place: work.id, leftAt: now - 46 * 60)), .unavailable)
    }

    func testTwoPossibleDestinationsAreNotGuessed() {
        var settings = commute()
        let gym = Place(label: "Gym", center: Point(latitude: 59.34, longitude: 18.03), radius: 60)
        settings.places.append(gym)
        settings.routes.append(Route(from: work.id, to: gym.id, usualMinutes: 15))
        var departure = Departure(place: work.id, leftAt: now - 60)
        XCTAssertEqual(content(settings, nil, departure), .unavailable)
        departure.lastStation = slussen.id
        guard case .onRoute(let route) = content(settings, nil, departure) else {
            return XCTFail("the station settles it")
        }
        XCTAssertEqual(route.to, "Home")
    }

    func testDepositFollowsTheSameRules() {
        var settings = commute()
        let departure = Departure(place: work.id, leftAt: now)
        XCTAssertNil(AnswerBuilder.deposit(settings: settings, departure: nil, canNotify: true, now: now))
        XCTAssertNotNil(AnswerBuilder.deposit(settings: settings, departure: departure, canNotify: true, now: now))

        settings.privateTime = PrivateTime(message: "Busy", precision: .km10, start: now + 600, end: now + 1200)
        let first = AnswerBuilder.deposit(settings: settings, departure: departure, canNotify: true, now: now)
        XCTAssertEqual(first?.expiresAt, now + 600)
        let later = AnswerBuilder.deposit(settings: settings, departure: departure, canNotify: true, now: now + 600)
        XCTAssertEqual(later?.answer.content, .privateTime(message: "Busy", area: nil))
        XCTAssertEqual(later?.expiresAt, now + 1200)

        settings.answersAutomatically = false
        XCTAssertNil(AnswerBuilder.deposit(settings: settings, departure: departure, canNotify: true, now: now))
    }

    func testRemovingAPlaceRemovesItsRoutes() {
        var settings = commute()
        XCTAssertEqual(WatchedRegion.needed(for: settings).count, 3)
        settings.removePlace(home.id)
        XCTAssertTrue(settings.routes.isEmpty)
        XCTAssertTrue(WatchedRegion.needed(for: settings).isEmpty)
    }
}
