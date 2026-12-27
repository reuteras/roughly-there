import Foundation

/// Leaving a place that a route starts from. Kept until arrival or until it is too old.
public struct Departure: Codable, Hashable, Sendable {
    public var place: UUID
    public var leftAt: Date
    public var lastStation: UUID?
    public var lastStationAt: Date?

    public init(place: UUID, leftAt: Date) {
        self.place = place
        self.leftAt = leftAt
    }
}

public struct RouteStatus: Codable, Hashable, Sendable {
    public var from: String
    public var to: String
    public var leftAt: Date
    public var usualMinutes: Int
    public var lastStation: String?
    public var lastStationAt: Date?
}

enum RouteEngine {
    /// Further from the line than this and the route is no longer a fair guess.
    static let corridorMeters = 1_500.0

    /// Subways run late, so allow half the usual time extra, and at least 15 minutes.
    static func deadline(leftAt: Date, usualMinutes: Int) -> Date {
        leftAt.addingTimeInterval(Double(usualMinutes + max(15, usualMinutes / 2)) * 60)
    }

    static func status(settings: SharingSettings, departure: Departure?, fix: Fix?, now: Date) -> RouteStatus? {
        guard let departure, departure.leftAt <= now, let from = settings.place(departure.place) else { return nil }

        var candidates = settings.routes.compactMap { route -> (route: Route, to: Place)? in
            let end: UUID
            if route.from == from.id {
                end = route.to
            } else if route.bothWays, route.to == from.id {
                end = route.from
            } else {
                return nil
            }
            guard let to = settings.place(end),
                now < deadline(leftAt: departure.leftAt, usualMinutes: route.usualMinutes) else { return nil }
            if let fix {
                var line = [from.center] + route.stations.map(\.center) + [to.center]
                if route.to == from.id { line = [from.center] + route.stations.reversed().map(\.center) + [to.center] }
                let distances = zip(line, line.dropFirst()).map { fix.point.distance(toSegmentFrom: $0, to: $1) }
                guard let off = distances.min(), off <= corridorMeters + max(0, fix.accuracy) else { return nil }
            }
            return (route, to)
        }
        let station = departure.lastStation
        let confirmed = candidates.filter { $0.route.stations.contains { $0.id == station } }
        if !confirmed.isEmpty { candidates = confirmed }
        // Two possible destinations: don't guess.
        guard candidates.count == 1, let match = candidates.first else { return nil }

        let name = match.route.stations.first { $0.id == station }?.name
        func short(_ text: String) -> String { String(text.prefix(Place.maxLabelLength)) }
        return RouteStatus(from: short(from.label), to: short(match.to.label), leftAt: departure.leftAt,
            usualMinutes: match.route.usualMinutes, lastStation: name.map(short),
            lastStationAt: name == nil ? nil : departure.lastStationAt)
    }
}

/// The areas iOS wakes the app for. It allows 20 per app, so only routes use them.
public struct WatchedRegion: Hashable, Sendable {
    public static let limit = 20

    public enum Kind: String, Sendable { case place, station }
    public var kind: Kind
    public var id: UUID
    public var center: Point
    public var radius: Double

    public var identifier: String { "\(kind.rawValue):\(id.uuidString)" }

    public static func parse(_ identifier: String) -> (kind: Kind, id: UUID)? {
        let parts = identifier.split(separator: ":")
        guard parts.count == 2, let kind = Kind(rawValue: String(parts[0])),
            let id = UUID(uuidString: String(parts[1])) else { return nil }
        return (kind, id)
    }

    /// Ends of routes first: without them a route cannot start.
    public static func needed(for settings: SharingSettings) -> [WatchedRegion] {
        let ends = Set(settings.routes.flatMap { [$0.from, $0.to] })
        let places = settings.places.filter { ends.contains($0.id) }.map {
            WatchedRegion(kind: .place, id: $0.id, center: $0.center, radius: max(100, $0.outerRadius))
        }
        let stations = settings.routes.flatMap(\.stations).map {
            WatchedRegion(kind: .station, id: $0.id, center: $0.center, radius: 150)
        }
        return places + stations
    }
}
