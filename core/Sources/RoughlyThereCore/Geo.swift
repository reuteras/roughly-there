import Foundation

public struct Point: Codable, Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    static let metersPerDegree = 111_320.0

    public func distance(to other: Point) -> Double {
        let toRadians = Double.pi / 180
        let dLat = (other.latitude - latitude) * toRadians
        let dLon = (other.longitude - longitude) * toRadians
        let h = pow(sin(dLat / 2), 2)
            + cos(latitude * toRadians) * cos(other.latitude * toRadians) * pow(sin(dLon / 2), 2)
        return 2 * 6_371_000 * asin(min(1, sqrt(h)))
    }

    /// Meters to another point. Accurate enough for a place.
    func offset(to other: Point) -> (east: Double, north: Double) {
        let degrees = (other.longitude - longitude).remainder(dividingBy: 360)
        return (degrees * cos(latitude * .pi / 180) * Self.metersPerDegree,
            (other.latitude - latitude) * Self.metersPerDegree)
    }

    func moved(east: Double, north: Double) -> Point {
        Point(latitude: latitude + north / Self.metersPerDegree,
            longitude: longitude + east / (Self.metersPerDegree * cos(latitude * .pi / 180)))
    }

    /// Distance to a straight segment. Accurate enough for a city-sized route.
    func distance(toSegmentFrom a: Point, to b: Point) -> Double {
        let scale = cos(latitude * .pi / 180)
        func local(_ p: Point) -> (x: Double, y: Double) {
            ((p.longitude - longitude) * scale * Self.metersPerDegree,
                (p.latitude - latitude) * Self.metersPerDegree)
        }
        let (p, q) = (local(a), local(b))
        let (dx, dy) = (q.x - p.x, q.y - p.y)
        let length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, -(p.x * dx + p.y * dy) / length))
        return hypot(p.x + t * dx, p.y + t * dy)
    }
}

/// A position as the phone measured it. Never leaves the phone as is, unless
/// the owner chose `Precision.exact`.
public struct Fix: Codable, Hashable, Sendable {
    public var point: Point
    public var accuracy: Double
    public var date: Date

    public init(point: Point, accuracy: Double, date: Date) {
        self.point = point
        self.accuracy = accuracy
        self.date = date
    }
}

/// How much of a position to share, finest first. The raw values of the levels that
/// existed first are kept, so that settings saved by an earlier version still read.
public enum Precision: String, Codable, CaseIterable, Comparable, Sendable {
    case exact
    case m100, m200, m500 = "block", km1, km2 = "neighbourhood", km10 = "city", km50 = "region"
    case nothing

    /// Side of the grid square, or nil when there is no square.
    public var cellMeters: Double? {
        switch self {
        case .exact, .nothing: nil
        case .m100: 100
        case .m200: 200
        case .m500: 500
        case .km1: 1_000
        case .km2: 2_000
        case .km10: 10_000
        case .km50: 50_000
        }
    }

    public var title: String {
        switch self {
        case .exact: String(localized: "Exact position", bundle: Texts.bundle)
        case .m100: String(localized: "Within 100 m", bundle: Texts.bundle)
        case .m200: String(localized: "Within 200 m", bundle: Texts.bundle)
        case .m500: String(localized: "Within 500 m", bundle: Texts.bundle)
        case .km1: String(localized: "Within 1 km", bundle: Texts.bundle)
        case .km2: String(localized: "Within 2 km", bundle: Texts.bundle)
        case .km10: String(localized: "Within 10 km", bundle: Texts.bundle)
        case .km50: String(localized: "Within 50 km", bundle: Texts.bundle)
        case .nothing: String(localized: "No position", bundle: Texts.bundle)
        }
    }

    private var rank: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (lhs: Precision, rhs: Precision) -> Bool {
        lhs.rank < rhs.rank
    }
}

/// A square of a fixed, worldwide grid. Asking again inside the same square gives
/// the same answer, so repeated checks cannot be averaged into a finer position.
public struct Area: Codable, Hashable, Sendable {
    public var center: Point
    public var sizeMeters: Double

    public init(center: Point, sizeMeters: Double) {
        self.center = center
        self.sizeMeters = sizeMeters
    }

    public init(containing point: Point, sizeMeters: Double) {
        let latStep = sizeMeters / Point.metersPerDegree
        let latitude = min(89, max(-89, (floor(point.latitude / latStep) + 0.5) * latStep))
        // Taken from the row, not the point, so that everyone in a row shares its columns.
        let lonStep = latStep / cos(latitude * .pi / 180)
        let longitude = (floor(point.longitude / lonStep) + 0.5) * lonStep
        self.init(center: Point(latitude: latitude, longitude: min(180, max(-180, longitude))),
            sizeMeters: sizeMeters)
    }
}
