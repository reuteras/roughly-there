import CoreLocation
import RoughlyThereCore

/// Finds where the phone is, once, for the app and its location push extension.
@MainActor
final class PositionFinder: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var waiting: [UUID: CheckedContinuation<Fix?, Never>] = [:]
    private var retrying = false
    private let isExact: Bool

    /// - Parameter inBackground: for the app, which gets no position when a check wakes it without this. An
    ///   extension has no background modes, and iOS stops it if it tries.
    /// - Parameter exact: for the best position that the phone can find, and always a new one.
    init(inBackground: Bool, exact: Bool = false) {
        isExact = exact
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = exact ? kCLLocationAccuracyBest : kCLLocationAccuracyNearestTenMeters
        if inBackground { manager.allowsBackgroundLocationUpdates = true }
    }

    func currentFix(timeout: Duration = .seconds(10)) async -> Fix? {
        let status = manager.authorizationStatus
        guard status == .authorizedAlways || status == .authorizedWhenInUse else { return nil }
        if !isExact, let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -30,
            (0..<100).contains(recent.horizontalAccuracy) { return Self.fix(recent) }
        let id = UUID()
        return await withCheckedContinuation { continuation in
            waiting[id] = continuation
            manager.requestLocation()
            Task {
                try? await Task.sleep(for: timeout)
                let last = manager.location.map(Self.fix)
                guard let continuation = waiting.removeValue(forKey: id) else { return }
                Log.location.notice("No new position in time; using \(last == nil ? "none" : "the last known")")
                continuation.resume(returning: last)
            }
        }
    }

    private static func fix(_ location: CLLocation) -> Fix {
        Fix(point: Point(location.coordinate), accuracy: location.horizontalAccuracy, date: location.timestamp)
    }

    private func finish(_ fix: Fix?) {
        let all = waiting
        waiting = [:]
        all.values.forEach { $0.resume(returning: fix) }
    }

    // CLLocationManager calls its delegate on the thread that made it: the main one.
    nonisolated func locationManager(_: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        MainActor.assumeIsolated { finish(locations.last.map(Self.fix)) }
    }

    nonisolated func locationManager(_: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            // "Unknown" means no position yet, such as indoors or just after start. Ask again
            // until currentFix's time is up, which then uses the last known position.
            // iOS can say so at once, so wait between tries: asking in a loop blocks the app.
            if (error as? CLError)?.code == .locationUnknown, !waiting.isEmpty {
                guard !retrying else { return }
                retrying = true
                Log.location.notice("No position yet; asking again shortly")
                Task {
                    try? await Task.sleep(for: .seconds(2))
                    retrying = false
                    if !waiting.isEmpty { manager.requestLocation() }
                }
                return
            }
            Log.location.error("No position: \(error.localizedDescription, privacy: .public)")
            finish(nil)
        }
    }
}

extension Point {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
