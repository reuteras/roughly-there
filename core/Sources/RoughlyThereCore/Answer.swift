import Foundation

/// What the partner receives, and all they receive.
public struct Answer: Codable, Hashable, Sendable {
    public enum Content: Codable, Hashable, Sendable {
        /// The outline is nil when the owner shares no positions, and from earlier versions of the app.
        case place(label: String, outline: PlaceOutline? = nil)
        case area(Area)
        case exact(point: Point, accuracy: Double)
        case onRoute(RouteStatus)
        case privateTime(message: String, area: Area?)
        case unavailable
    }

    public var content: Content
    public var madeAt: Date

    public init(content: Content, madeAt: Date) {
        self.content = content
        self.madeAt = madeAt
    }
}

extension Answer {
    static let maxTextLength = 200

    /// Whether this could come from the app. A changed one can send anything, and the
    /// map and the number formatting stop the app on impossible values.
    var isPlausible: Bool {
        guard (0...4_102_444_800).contains(madeAt.timeIntervalSince1970) else { return false }
        switch content {
        case .place(let label, let outline): return Self.isShort(label) && outline?.isPlausible != false
        case .area(let area): return area.isPlausible
        case .exact(let point, let accuracy): return point.isPlausible && (0...1_000_000).contains(accuracy)
        case .onRoute(let route): return route.isPlausible
        case .privateTime(let message, let area): return Self.isShort(message) && area?.isPlausible != false
        case .unavailable: return true
        }
    }

    static func isShort(_ text: String) -> Bool { text.utf8.count <= maxTextLength * 25 && text.count <= maxTextLength }
}

extension Point {
    /// The map ends at 85 degrees.
    var isPlausible: Bool { (-85...85).contains(latitude) && (-180...180).contains(longitude) }
}

private extension Area {
    var isPlausible: Bool { center.isPlausible && (1...100_000).contains(sizeMeters) }
}

private extension RouteStatus {
    var isPlausible: Bool {
        [from, to, lastStation ?? ""].allSatisfy(Answer.isShort) && (0...1_440).contains(usualMinutes)
            && [leftAt, lastStationAt ?? leftAt].allSatisfy { (0...4_102_444_800).contains($0.timeIntervalSince1970) }
    }
}

public struct Deposit: Hashable, Sendable {
    public var answer: Answer
    public var expiresAt: Date
}

public enum AnswerBuilder {
    static let maxFixAge: TimeInterval = 5 * 60
    static let maxExactFixAge: TimeInterval = 2 * 60

    /// The one place where a position is turned into something to share.
    public static func answer(settings: SharingSettings, fix: Fix?, departure: Departure?, now: Date) -> Answer {
        let fix = fix.flatMap { now.timeIntervalSince($0.date) <= maxFixAge && $0.accuracy >= 0 ? $0 : nil }
        return Answer(content: content(settings: settings, fix: fix, departure: departure, now: now), madeAt: now)
    }

    /// The exact position, also inside a place. Only for a request that the owner has said yes to, never by itself.
    /// - Returns: nil without a new position, and in private time, which never shows more than usual.
    public static func exact(settings: SharingSettings, fix: Fix?, now: Date) -> Answer? {
        guard settings.activePrivateTime(at: now) == nil, let fix, fix.accuracy >= 0,
            now.timeIntervalSince(fix.date) <= maxExactFixAge else { return nil }
        return Answer(content: .exact(point: fix.point, accuracy: fix.accuracy), madeAt: now)
    }

    private static func content(settings: SharingSettings, fix: Fix?, departure: Departure?,
                                now: Date) -> Answer.Content {
        if let period = settings.activePrivateTime(at: now) {
            // Private time can hide more than usual, never less.
            let precision = max(PrivateTime.finest, period.precision, settings.precision)
            return .privateTime(message: period.message, area: fix.flatMap { area(of: $0, precision) })
        }
        if let fix, let place = settings.places.filter({ $0.contains(fix) }).min(by: { $0.size < $1.size }) {
            // The place as it was drawn, never the position in it.
            return .place(label: String(place.label.prefix(Place.maxLabelLength)),
                outline: settings.precision == .nothing ? nil : place.outline)
        }
        if let route = RouteEngine.status(settings: settings, departure: departure, fix: fix, now: now) {
            return .onRoute(route)
        }
        guard let fix else { return .unavailable }
        if settings.precision == .exact {
            return .exact(point: fix.point, accuracy: fix.accuracy)
        }
        return area(of: fix, settings.precision).map { .area($0) } ?? .unavailable
    }

    /// The chosen square, or the next one that is as wide as the uncertainty. A smaller one would look more certain
    /// than the phone is, such as when Precise Location is off in iOS. Nil when not even the largest is enough.
    private static func area(of fix: Fix, _ precision: Precision) -> Area? {
        guard precision.cellMeters != nil else { return nil }
        let size = Precision.allCases.lazy.filter { $0 >= precision }.compactMap(\.cellMeters)
            .first { $0 >= 2 * fix.accuracy }
        return size.map { Area(containing: fix.point, sizeMeters: $0) }
    }

    /// Left with the server, encrypted, for when the phone cannot be reached.
    /// Nil means that nothing may be stored there.
    /// - Parameter canNotify: whether the owner would see that a check was made.
    public static func deposit(
        settings: SharingSettings, departure: Departure?, canNotify: Bool, now: Date
    ) -> Deposit? {
        guard settings.answersAutomatically, canNotify else { return nil }
        if let period = settings.activePrivateTime(at: now) {
            return Deposit(answer: Answer(content: .privateTime(message: period.message, area: nil), madeAt: now),
                expiresAt: period.end)
        }
        guard var route = RouteEngine.status(settings: settings, departure: departure, fix: nil, now: now) else {
            return nil
        }
        var expiresAt = RouteEngine.deadline(leftAt: route.leftAt, usualMinutes: route.usualMinutes)
            .addingTimeInterval(2 * 3600)
        if let next = settings.privateTime, next.start > now { expiresAt = min(expiresAt, next.start) }
        if route.lastStation == nil { route.lastStationAt = nil }
        return Deposit(answer: Answer(content: .onRoute(route), madeAt: now), expiresAt: expiresAt)
    }
}

/// How an answer reads on the partner's screen.
public struct AnswerText: Hashable, Sendable {
    public var title: String
    public var detail: String

    public init(_ answer: Answer, now: Date) {
        self.init(answer, now: now, timeZone: .current, locale: .current, bundle: Texts.bundle)
    }

    init(_ answer: Answer, now: Date, timeZone: TimeZone, locale: Locale, bundle: Bundle) {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        let time = formatter.string(from: answer.madeAt)

        switch answer.content {
        case .place(let label, _):
            (title, detail) = (label, String(localized: "At \(time)", bundle: bundle))
        case .area(let area):
            title = String(localized: "Somewhere in this area", bundle: bundle)
            detail = String(localized: "About \(Self.size(area)) wide, at \(time)", bundle: bundle)
        case .exact(_, let accuracy):
            title = String(localized: "On the map", bundle: bundle)
            detail = String(localized: "Within \(Int(accuracy.rounded())) m, at \(time)", bundle: bundle)
        case .privateTime(let message, let area):
            title = message
            detail = area.map {
                String(localized: "Somewhere in an area about \(Self.size($0)) wide", bundle: bundle)
            } ?? ""
        case .unavailable:
            (title, detail) = (String(localized: "Not available", bundle: bundle), "")
        case .onRoute(let route):
            let left = formatter.string(from: route.leftAt)
            let seen = route.lastStation.map { station in
                let time = formatter.string(from: route.lastStationAt ?? route.leftAt)
                return String(localized: "Last seen near \(station), \(time)", bundle: bundle)
            }
            if now >= RouteEngine.deadline(leftAt: route.leftAt, usualMinutes: route.usualMinutes) {
                // Say what is known. A late train is no reason for alarm.
                title = String(localized: "No newer position", bundle: bundle)
                detail = seen ?? String(localized: "Left \(route.from) \(left)", bundle: bundle)
            } else {
                title = seen == nil
                    ? String(localized: "Probably on route: \(route.from) → \(route.to)", bundle: bundle)
                    : String(localized: "On route: \(route.from) → \(route.to)", bundle: bundle)
                let usual = String(localized: "Left \(left), usually \(route.usualMinutes) min", bundle: bundle)
                detail = [usual, seen].compactMap { $0 }.joined(separator: ". ")
            }
        }
    }

    private static func size(_ area: Area) -> String {
        area.sizeMeters < 1_000 ? "\(Int(area.sizeMeters)) m" : "\(Int(area.sizeMeters / 1_000)) km"
    }
}
