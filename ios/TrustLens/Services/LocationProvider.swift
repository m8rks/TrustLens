import CoreLocation

enum LocationError: LocalizedError {
    case denied, unavailable
    var errorDescription: String? {
        switch self {
        case .denied: "Location access is off. You can turn it on in Settings > Privacy & Security > Location Services > TrustLens, or type a postcode instead."
        case .unavailable: "Your location couldn\u{2019}t be found. Try again, or type a postcode instead."
        }
    }
}

/// One-shot "where am I?" using approximate (1 km) accuracy, which is all a
/// nearest-hospital search needs.
@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    static let shared = LocationProvider()

    private let manager = CLLocationManager()
    private var authContinuation: CheckedContinuation<Void, Never>?
    private var locationContinuation: CheckedContinuation<CLLocation, Error>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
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
        return try await withCheckedThrowingContinuation { c in
            locationContinuation?.resume(throwing: LocationError.unavailable)
            locationContinuation = c
            manager.requestLocation()
        }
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
        guard let location = locations.last else { return }
        Task { @MainActor in
            self.locationContinuation?.resume(returning: location)
            self.locationContinuation = nil
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let denied = (error as? CLError)?.code == .denied
        Task { @MainActor in
            self.locationContinuation?.resume(throwing: denied ? LocationError.denied : LocationError.unavailable)
            self.locationContinuation = nil
        }
    }
}
