import Foundation

public struct Place: Codable, Hashable, Identifiable, Sendable {
    public static let radiusRange = 50.0...3_000.0
    public static let sideRange = 50.0...6_000.0
    /// Longer names are cut when sent.
    public static let maxLabelLength = 80

    public var id: UUID
    /// What the partner sees, such as "At work" or "Shopping".
    public var label: String
    public var center: Point
    /// Of the circle. Not used when there is a rectangle.
    public var radius: Double
    /// Instead of the circle.
    public var rectangle: Rectangle?

    /// A rectangle around the center, in meters.
    public struct Rectangle: Codable, Hashable, Sendable {
        public var length: Double
        public var width: Double
        /// Which way the length points, in degrees clockwise from north.
        public var angle: Double

        public init(length: Double, width: Double, angle: Double) {
            self.length = length
            self.width = width
            self.angle = angle
        }

        /// One to start with, as long as the circle.
        public static func covering(_ radius: Double) -> Rectangle {
            Rectangle(length: 2 * radius, width: max(sideRange.lowerBound, radius), angle: 0)
        }
    }

    public init(id: UUID = UUID(), label: String, center: Point, radius: Double, rectangle: Rectangle? = nil) {
        self.id = id
        self.label = label
        self.center = center
        self.radius = radius
        self.rectangle = rectangle
    }

    /// In square meters.
    var size: Double { rectangle.map { $0.length * $0.width } ?? .pi * radius * radius }

    /// Of the circle around the whole place. iOS can only watch circles.
    public var outerRadius: Double { rectangle.map { hypot($0.length, $0.width) / 2 } ?? radius }

    /// Of the rectangle, in order around it. Empty for a circle.
    public var corners: [Point] {
        guard let rectangle else { return [] }
        let (length, width) = (rectangle.length / 2, rectangle.width / 2)
        let (sine, cosine) = (sin(rectangle.angle * .pi / 180), cos(rectangle.angle * .pi / 180))
        return [(length, width), (length, -width), (-length, -width), (-length, width)].map { along, across in
            center.moved(east: along * sine + across * cosine, north: along * cosine - across * sine)
        }
    }

    /// Meters from the edge, or 0 inside.
    func distance(to point: Point) -> Double {
        guard let rectangle else { return max(0, center.distance(to: point) - radius) }
        let (east, north) = center.offset(to: point)
        let (sine, cosine) = (sin(rectangle.angle * .pi / 180), cos(rectangle.angle * .pi / 180))
        let along = abs(east * sine + north * cosine), across = abs(east * cosine - north * sine)
        return hypot(max(0, along - rectangle.length / 2), max(0, across - rectangle.width / 2))
    }

    /// A position that is much less certain than the place is big says nothing about being there.
    static let maxUncertainty = 500.0

    func contains(_ fix: Fix) -> Bool {
        let extent = rectangle.map { min($0.length, $0.width) / 2 } ?? radius
        guard fix.accuracy <= max(extent, Self.maxUncertainty) else { return false }
        // GPS is poor indoors. Leaning towards the label is also the private choice.
        return distance(to: fix.point) <= min(max(fix.accuracy, 0), 100)
    }
}

public struct Station: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var center: Point

    public init(id: UUID = UUID(), name: String, center: Point) {
        self.id = id
        self.name = name
        self.center = center
    }
}

public struct Route: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var from: UUID
    public var to: UUID
    public var stations: [Station]
    public var usualMinutes: Int
    public var bothWays: Bool

    public init(id: UUID = UUID(), from: UUID, to: UUID, stations: [Station] = [],
                usualMinutes: Int, bothWays: Bool = true) {
        self.id = id
        self.from = from
        self.to = to
        self.stations = stations
        self.usualMinutes = usualMinutes
        self.bothWays = bothWays
    }
}

/// A period with its own message and its own, coarser, precision.
public struct PrivateTime: Codable, Hashable, Sendable {
    public static let suggestedMessages = [
        String(localized: "Not available", bundle: Texts.bundle),
        String(localized: "Busy", bundle: Texts.bundle),
        String(localized: "Out", bundle: Texts.bundle),
        String(localized: "Shopping", bundle: Texts.bundle),
        String(localized: "Appointment", bundle: Texts.bundle),
        String(localized: "Need some time to myself", bundle: Texts.bundle)
    ]
    public static let maxMessageLength = 80
    static let finest = Precision.m500

    public var message: String
    public var precision: Precision
    public var start: Date
    public var end: Date

    public init(message: String, precision: Precision, start: Date, end: Date) {
        self.message = message
        self.precision = precision
        self.start = start
        self.end = end
    }

    public func isActive(at date: Date) -> Bool { start <= date && date < end }
}

/// Everything one person decides about their own sharing. Stays on the phone.
public struct SharingSettings: Codable, Hashable, Sendable {
    public var precision: Precision = .km2
    public var places: [Place] = []
    public var routes: [Route] = []
    public var privateTime: PrivateTime?
    /// The detail that a new private time starts with. Nil until the owner chooses one.
    public var usualPrivatePrecision: Precision?
    /// When false, every check waits for a tap.
    public var answersAutomatically = true
    /// Nil until the owner has chosen.
    private var exactRequests: Bool?
    /// Whether the partner's requests for the exact position reach the owner. Each one still needs a yes.
    public var allowsExactRequests: Bool {
        get { exactRequests ?? true }
        set { exactRequests = newValue }
    }

    public init() {}

    /// Shares nothing. For when the owner's own choices cannot be read.
    public static var closed: SharingSettings {
        var settings = SharingSettings()
        settings.precision = .nothing
        settings.answersAutomatically = false
        settings.allowsExactRequests = false
        return settings
    }

    public func place(_ id: UUID) -> Place? { places.first { $0.id == id } }

    public func activePrivateTime(at date: Date) -> PrivateTime? {
        privateTime.flatMap { $0.isActive(at: date) ? $0 : nil }
    }

    /// Private time can hide more than usual, never less.
    public var privateChoices: [Precision] { Precision.allCases.filter { $0 >= max(PrivateTime.finest, precision) } }

    /// What a new private time starts with, whatever its message is.
    public var privatePrecision: Precision { max(PrivateTime.finest, precision, usualPrivatePrecision ?? .km10) }

    /// Removes a place together with the routes that need it.
    public mutating func removePlace(_ id: UUID) {
        places.removeAll { $0.id == id }
        routes.removeAll { $0.from == id || $0.to == id }
    }
}
