import Foundation

public struct Place: Codable, Hashable, Identifiable, Sendable {
    public static let radiusRange = 50.0...3_000.0
    /// Longer names are cut when sent.
    public static let maxLabelLength = 80

    public var id: UUID
    /// What the partner sees, such as "At work" or "Shopping".
    public var label: String
    public var center: Point
    public var radius: Double

    public init(id: UUID = UUID(), label: String, center: Point, radius: Double) {
        self.id = id
        self.label = label
        self.center = center
        self.radius = radius
    }

    /// A position that is much less certain than the place is big says nothing about being there.
    static let maxUncertainty = 500.0

    func contains(_ fix: Fix) -> Bool {
        guard fix.accuracy <= max(radius, Self.maxUncertainty) else { return false }
        // GPS is poor indoors. Leaning towards the label is also the private choice.
        return center.distance(to: fix.point) <= radius + min(max(fix.accuracy, 0), 100)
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
    /// When false, every check waits for a tap.
    public var answersAutomatically = true

    public init() {}

    /// Shares nothing. For when the owner's own choices cannot be read.
    public static var closed: SharingSettings {
        var settings = SharingSettings()
        settings.precision = .nothing
        settings.answersAutomatically = false
        return settings
    }

    public func place(_ id: UUID) -> Place? { places.first { $0.id == id } }

    public func activePrivateTime(at date: Date) -> PrivateTime? {
        privateTime.flatMap { $0.isActive(at: date) ? $0 : nil }
    }

    /// Removes a place together with the routes that need it.
    public mutating func removePlace(_ id: UUID) {
        places.removeAll { $0.id == id }
        routes.removeAll { $0.from == id || $0.to == id }
    }
}
