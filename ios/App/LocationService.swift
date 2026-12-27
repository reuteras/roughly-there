import CoreLocation
import RoughlyThereCore

@MainActor
final class LocationService: NSObject, CLLocationManagerDelegate {
    enum Event { case left(UUID), arrived(UUID), passed(UUID) }

    var onEvent: (Event) -> Void = { _ in }
    var onAuthorization: (CLAuthorizationStatus) -> Void = { _ in }
    var onLocationPush: (LocationPushAddress) -> Void = { _ in }

    private let manager = CLLocationManager()
    private let finder = PositionFinder(inBackground: true)
    private let exactFinder = PositionFinder(inBackground: false, exact: true)

    override init() {
        super.init()
        manager.delegate = self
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

    func currentFix() async -> Fix? {
        #if DEBUG
        // A simulator in CI has no position, and the screenshots should show a map.
        if AppDelegate.isDemo { return Demo.position }
        #endif
        return await finder.currentFix()
    }

    /// For the owner to look at, before saying yes to a request for the exact position.
    func exactFix() async -> Fix? {
        #if DEBUG
        if AppDelegate.isDemo { return Demo.position }
        #endif
        return await exactFinder.currentFix(timeout: .seconds(20))
    }

    /// Asks Apple for the address that starts the extension. It works only with "Always".
    func updateLocationPush() {
        guard status == .authorizedAlways else {
            manager.stopMonitoringLocationPushes()
            return onLocationPush(.notAllowed)
        }
        manager.startMonitoringLocationPushes { token, error in
            if let error { Log.push.error("No location push: \(error.localizedDescription, privacy: .public)") }
            // Without an address nothing changes: it is asked for again at the next launch.
            guard let token else { return }
            Task { @MainActor in
                // The permission may have changed while Apple answered.
                if self.status == .authorizedAlways { self.onLocationPush(.token(token.hex)) }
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

    // CLLocationManager calls its delegate on the thread that made it: the main one.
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
