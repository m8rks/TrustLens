import SwiftUI
import UserNotifications

@main
struct TrustLensApp: App {
    @State private var favourites = Favourites()
    @State private var store = DataStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(favourites)
                .environment(store)
                .tint(Theme.blue)
                .task {
                    await store.load()
                    // Remember what is published now, so a later notification only lists what is new.
                    await RefreshNotifier.checkForNewData(notify: false)
                }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { RefreshNotifier.schedule() }
        }
        .backgroundTask(.appRefresh(RefreshNotifier.taskID)) {
            await RefreshNotifier.handleBackgroundRefresh()
        }
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false

    var body: some View {
        TabView {
            NavigationStack { SearchView() }
                .tabItem { Label("Find", systemImage: "magnifyingglass") }
            NavigationStack { OrgMapView() }
                .tabItem { Label("Map", systemImage: "map.fill") }
            NavigationStack { AreaLookupView() }
                .tabItem { Label("Local area", systemImage: "chart.bar.doc.horizontal") }
            NavigationStack { SettingsView() }
                .tabItem { Label("More", systemImage: "ellipsis.circle") }
        }
        .fullScreenCover(isPresented: Binding(get: { !onboarded }, set: { onboarded = !$0 })) {
            OnboardingView { onboarded = true }
        }
    }
}

/// Pipeline files shared by every screen: organisation names, hospital sites and rankings.
@MainActor @Observable
final class DataStore {
    private(set) var names: [String: String] = [:]
    private(set) var sites: [HospitalSite] = []
    private(set) var benchmarks: [String: Benchmark] = [:]
    private(set) var loaded = false
    private(set) var error: String?
    private(set) var places: [Place] = []
    private(set) var placesState: PlacesState = .notLoaded

    enum PlacesState: Equatable { case notLoaded, loading, loaded, failed }

    /// The map file is ~1–2 MB, so it is only fetched when the Map tab opens.
    func loadPlaces() async {
        guard placesState == .notLoaded || placesState == .failed else { return }
        placesState = .loading
        if let p = try? await PerformanceClient.places(), !p.isEmpty {
            places = p
            placesState = .loaded
        } else if !sites.isEmpty {
            // Older data without places.json: show hospital sites only.
            places = sites.filter { $0.headquarters != true }.map {
                Place(code: $0.code, name: $0.name, kind: $0.ae == true ? .ae : .hospital, lat: $0.lat, lon: $0.lon, parent: $0.trust)
            }
            placesState = .loaded
        } else {
            placesState = .failed
        }
    }

    func load() async {
        async let index = try? PerformanceClient.index()
        async let sites = try? PerformanceClient.sites()
        async let benchmarks = try? PerformanceClient.benchmarks()
        if let idx = await index {
            names = Dictionary(idx.orgs.map { ($0.code, $0.name) }, uniquingKeysWith: { a, _ in a })
            error = nil
        } else {
            error = "Couldn\u{2019}t reach the NHS data. Check the data address in More."
        }
        self.sites = await sites ?? []
        self.benchmarks = await benchmarks ?? [:]
        loaded = true
    }

    func trustName(_ code: String) -> String { names[code] ?? code }

    /// Nearest hospital sites to a point, closest first.
    func nearest(lat: Double, lon: Double, limit: Int = 12) -> [NearbySite] {
        sites
            .map { site in
                NearbySite(site: site, trustName: trustName(site.trust),
                           miles: distanceMiles(lat, lon, site.lat, site.lon))
            }
            .sorted { $0.miles < $1.miles }
            .prefix(limit)
            .map { $0 }
    }

    /// Hospital sites whose name contains every word typed.
    func matchingSites(_ text: String, limit: Int = 20) -> [NearbySite] {
        let words = text.uppercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return [] }
        return sites
            .filter { site in
                let haystack = (site.name + " " + trustName(site.trust)).uppercased()
                return words.allSatisfy { haystack.contains($0) }
            }
            .prefix(limit)
            .map { NearbySite(site: $0, trustName: trustName($0.trust), miles: -1) }
    }
}

/// Great-circle distance in miles.
func distanceMiles(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
    let r = 3958.8
    let dLat = (lat2 - lat1) * .pi / 180, dLon = (lon2 - lon1) * .pi / 180
    let a = sin(dLat / 2) * sin(dLat / 2)
        + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
    return 2 * r * asin(min(1, sqrt(a)))
}

/// Saved organisations, kept in UserDefaults.
@Observable
final class Favourites {
    private(set) var items: [OrgSummary] = []
    private let key = "favourites"

    init() {
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([OrgSummary].self, from: data) {
            items = saved
        }
    }

    func contains(_ code: String) -> Bool { items.contains { $0.orgId == code } }

    func toggle(_ org: OrgSummary) {
        if contains(org.orgId) { items.removeAll { $0.orgId == org.orgId } } else { items.append(org) }
        save()
    }

    func remove(_ code: String) {
        items.removeAll { $0.orgId == code }
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: key)
    }
}
