import CoreLocation

enum LocationError: LocalizedError {
    case denied, unavailable
    var errorDescription: String? {
        switch self {
        case .denied: "Location access is off. You can turn it on in Settings > Privacy & Security > Location Services > Care Compass, or type a postcode instead."
        case .unavailable: "Your location couldn\u{2019}t be found. Try again outdoors or with Wi-Fi on, or type a postcode instead. (In the Xcode Simulator, choose Features > Location > Apple, or a custom location, first.)"
        }
    }
}

/// "Where am I?" for the nearest-hospital search and the map.
///
/// v2 used `requestLocation()`, which gives up at once with "location unknown"
/// when the first fix is slow (always the case in the Simulator until a
/// location is set). This version keeps updates running until a usable fix
/// arrives or 20 seconds pass, and falls back to the last known position.
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    static let shared = LocationProvider()

    private let manager = CLLocationManager()
    private var authContinuation: CheckedContinuation<Void, Never>?
    private var waiters: [CheckedContinuation<CLLocation, Error>] = []
    private var timeoutTask: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    var isAuthorized: Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
    }

    func current() async throws -> CLLocation {
        if manager.authorizationStatus == .notDetermined {
            await withCheckedContinuation { c in
                authContinuation = c
                manager.requestWhenInUseAuthorization()
            }
        }
        switch manager.authorizationStatus {
        case .denied, .restricted: throw LocationError.denied
        default: break
        }
        // A fix from the last two minutes is good enough.
        if let recent = manager.location, recent.timestamp.timeIntervalSinceNow > -120 {
            return recent
        }
        return try await withCheckedThrowingContinuation { c in
            waiters.append(c)
            guard waiters.count == 1 else { return }
            manager.startUpdatingLocation()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(20))
                guard !Task.isCancelled, let self else { return }
                if let last = self.manager.location { self.finish(.success(last)) }
                else { self.finish(.failure(LocationError.unavailable)) }
            }
        }
    }

    private func finish(_ result: Result<CLLocation, Error>) {
        manager.stopUpdatingLocation()
        timeoutTask?.cancel()
        timeoutTask = nil
        let pending = waiters
        waiters = []
        for w in pending { w.resume(with: result) }
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            guard status != .notDetermined else { return }
            self.authContinuation?.resume()
            self.authContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, location.horizontalAccuracy >= 0 else { return }
        Task { @MainActor in
            guard !self.waiters.isEmpty else { return }
            self.finish(.success(location))
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let code = (error as? CLError)?.code
        Task { @MainActor in
            switch code {
            case .denied: self.finish(.failure(LocationError.denied))
            // "Location unknown" is temporary: keep waiting for a fix until the timeout.
            case .locationUnknown: break
            default: self.finish(.failure(LocationError.unavailable))
            }
        }
    }
}
