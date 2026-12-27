import XCTest
@testable import RoughlyThereCore

final class PlaceTests: XCTestCase {
    private let center = Point(latitude: 59.3326, longitude: 18.0649)

    private func place(_ length: Double, _ width: Double, _ angle: Double) -> Place {
        Place(label: "Work", center: center, radius: 50,
            rectangle: Place.Rectangle(length: length, width: width, angle: angle))
    }

    private func isInside(_ place: Place, east: Double, north: Double, accuracy: Double = 5) -> Bool {
        place.contains(Fix(point: center.moved(east: east, north: north), accuracy: accuracy, date: Date()))
    }

    func testARectangleIsLongInItsOwnDirection() {
        let north = place(400, 100, 0)
        XCTAssertTrue(isInside(north, east: 0, north: 190))
        XCTAssertFalse(isInside(north, east: 190, north: 0))
        let east = place(400, 100, 90)
        XCTAssertTrue(isInside(east, east: 190, north: 0))
        XCTAssertFalse(isInside(east, east: 0, north: 190))
    }

    func testTheAngleIsClockwiseFromNorth() {
        let northEast = place(400, 100, 45)
        XCTAssertTrue(isInside(northEast, east: 130, north: 130))
        XCTAssertTrue(isInside(northEast, east: -130, north: -130))
        XCTAssertFalse(isInside(northEast, east: 130, north: -130))
    }

    func testTheEdgeIsAsUnsureAsThePhone() {
        let north = place(400, 100, 0)
        XCTAssertFalse(isInside(north, east: 80, north: 0, accuracy: 10))
        XCTAssertTrue(isInside(north, east: 80, north: 0, accuracy: 40))
        XCTAssertFalse(isInside(north, east: 200, north: 0, accuracy: 400), "at most 100 m")
        XCTAssertFalse(isInside(north, east: 0, north: 0, accuracy: 600), "says nothing about being there")
        XCTAssertFalse(isInside(north, east: 80, north: 230, accuracy: 35), "a corner is rounded")
    }

    func testTheCornersAreOnTheEdgeAndInsideTheWatchedCircle() {
        let turned = place(300, 120, 30)
        XCTAssertEqual(turned.corners.count, 4)
        for corner in turned.corners {
            XCTAssertEqual(turned.distance(to: corner), 0, accuracy: 0.5)
            XCTAssertEqual(center.distance(to: corner), turned.outerRadius, accuracy: 1)
        }
        XCTAssertGreaterThan(turned.distance(to: center.moved(east: 200, north: 0)), 50)
        XCTAssertEqual(Place(label: "Gym", center: center, radius: 60).corners, [])

        var settings = SharingSettings()
        let gym = Place(label: "Gym", center: center, radius: 60)
        settings.places = [turned, gym]
        settings.routes = [Route(from: turned.id, to: gym.id, usualMinutes: 10)]
        XCTAssertEqual(WatchedRegion.needed(for: settings).map(\.radius), [turned.outerRadius, 100])
    }

    func testTheSmallestAreaWinsWhateverItsShape() {
        var settings = SharingSettings()
        var long = place(1_000, 50, 0)
        long.label = "Long"
        settings.places = [Place(label: "Round", center: center, radius: 150), long]
        let fix = Fix(point: center, accuracy: 5, date: Date())
        let answer = AnswerBuilder.answer(settings: settings, fix: fix, departure: nil, now: Date())
        XCTAssertEqual(answer.content, .place(label: "Long"))
    }

    func testAPlaceFromAnEarlierBuildIsStillACircle() throws {
        let old = """
            {"id":"\(UUID().uuidString)","label":"Home","center":{"latitude":59.3,"longitude":18.1},"radius":80}
            """
        let place = try JSONDecoder().decode(Place.self, from: Data(old.utf8))
        XCTAssertNil(place.rectangle)
        XCTAssertEqual(place.outerRadius, 80)
        let new = self.place(300, 120, 30)
        XCTAssertEqual(try JSONDecoder().decode(Place.self, from: JSONEncoder().encode(new)), new)
    }
}
