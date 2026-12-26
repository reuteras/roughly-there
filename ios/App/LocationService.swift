import CoreLocation
import RoughlyThereCore

@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    enum Event { case left(UUID), arrived(UUID), passed(UUID) }

    var onEvent: (Event) -> Void = { _ in }
    var onAuthorization: (CLAuthorizationStatus) -> Void = { _ in }

    private let manager = CLLocationManager()
    private var waiting: [UUID: CheckedContinuation<Fix?, Never>] = [:]
    private var retrying = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        // Without this, a check that wakes the app would get no position.
        manager.allowsBackgroundLocationUpdates = true
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }
    /// Precise Location is off in iOS: positions are kilometres off, and places can't be watched.
    var isApproximate: Bool {
        (status == .authorizedAlways || status == .authorizedWhenInUse)
            && manager.accuracyAuthorization == .reducedAccuracy
    }

    /// iOS shows "While Using" first, and "Always" only when asked again.
    func askPermission(always: Bool) {
        if always, status == .authorizedWhenInUse {
            manager.requestAlwaysAuthorization()
        } else if status == .notDetermined {
            manager.requestWhenInUseAuthorization()
        }
    }

    func currentFix(timeout: Duration = .seconds(10)) async -> Fix? {
        #if DEBUG
        // A simulator in CI has no position, and the screenshots should show a map.
        if AppDelegate.isDemo { return Demo.position }
        #endif
        guard status == .authorizedAlways || status == .authorizedWhenInUse else { return nil }
        if let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -30, recent.horizontalAccuracy >= 0,
            recent.horizontalAccuracy < 100 { return Self.fix(recent) }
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

    func watch(_ regions: [WatchedRegion]) {
        let wanted = status == .authorizedAlways ? Array(regions.prefix(WatchedRegion.limit)) : []
        let current = manager.monitoredRegions.compactMap { $0 as? CLCircularRegion }
        let matches = { (old: CLCircularRegion, new: WatchedRegion) in
            old.identifier == new.identifier && old.radius == new.radius
                && old.center.latitude == new.center.latitude && old.center.longitude == new.center.longitude
        }
        for old in current where !wanted.contains(where: { matches(old, $0) }) { manager.stopMonitoring(for: old) }
        for new in wanted where !current.contains(where: { matches($0, new) }) {
            let region = CLCircularRegion(center: new.center.coordinate, radius: new.radius, identifier: new.identifier)
            region.notifyOnExit = new.kind == .place
            manager.startMonitoring(for: region)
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

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Log.location.info("Location permission: \(manager.authorizationStatus.rawValue, privacy: .public)")
        MainActor.assumeIsolated { onAuthorization(manager.authorizationStatus) }
    }

    nonisolated func locationManager(_: CLLocationManager, didEnterRegion region: CLRegion) {
        MainActor.assumeIsolated {
            guard let (kind, id) = WatchedRegion.parse(region.identifier) else { return }
            // Where the person is: .debug only, which iOS doesn't store.
            Log.location.debug("Entered a watched \(kind == .place ? "place" : "station", privacy: .public)")
            onEvent(kind == .place ? .arrived(id) : .passed(id))
        }
    }

    nonisolated func locationManager(_: CLLocationManager, didExitRegion region: CLRegion) {
        MainActor.assumeIsolated {
            guard let (kind, id) = WatchedRegion.parse(region.identifier), kind == .place else { return }
            Log.location.debug("Left a watched place")
            onEvent(.left(id))
        }
    }
}

extension Point {
    init(_ coordinate: CLLocationCoordinate2D) {
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}
