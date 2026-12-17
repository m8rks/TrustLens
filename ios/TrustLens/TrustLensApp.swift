import SwiftUI

@main
struct TrustLensApp: App {
    @State private var favourites = Favourites()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(favourites)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack { SearchView() }
                .tabItem { Label("Organisations", systemImage: "building.2") }
            NavigationStack { AreaLookupView() }
                .tabItem { Label("Local area", systemImage: "map") }
            NavigationStack { SettingsView() }
                .tabItem { Label("About", systemImage: "info.circle") }
        }
    }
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

    func remove(at offsets: IndexSet) {
        items.remove(atOffsets: offsets)
        save()
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(items), forKey: key)
    }
}
