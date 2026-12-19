import SwiftUI

/// Find an organisation by hospital or trust name, by postcode, or by GPS.
struct SearchView: View {
    @Environment(Favourites.self) private var favourites
    @Environment(DataStore.self) private var store
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple

    @State private var query = ""
    @State private var kind: Kind = .hospitals
    @State private var hospitalMatches: [NearbySite] = []
    @State private var orgMatches: [OrgSummary] = []
    @State private var nearby: [NearbySite] = []
    @State private var nearbyLabel = ""
    @State private var busy = false
    @State private var locating = false
    @State private var error: String?
    @FocusState private var fieldFocused: Bool

    enum Kind: String, CaseIterable, Identifiable {
        case hospitals, gp
        var id: String { rawValue }
        var label: String { self == .hospitals ? "Hospitals & trusts" : "GP practices" }
    }

    private var trimmed: String { query.trimmingCharacters(in: .whitespaces) }
    private var isPostcode: Bool { PostcodesClient.looksLikePostcode(trimmed) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero
                Picker("Search for", selection: $kind) {
                    ForEach(Kind.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)

                if let error {
                    Card { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
                }
                if busy { HStack { Spacer(); ProgressView(); Spacer() } }

                if !nearby.isEmpty {
                    SectionHeading(title: "Nearest hospitals", subtitle: nearbyLabel, systemImage: "location.fill")
                    ForEach(nearby) { SiteRow(site: $0) }
                }

                if !trimmed.isEmpty && !isPostcode {
                    if !hospitalMatches.isEmpty {
                        SectionHeading(title: "Hospitals", subtitle: nil, systemImage: "building.2.fill")
                        ForEach(hospitalMatches) { SiteRow(site: $0) }
                    }
                    if !orgMatches.isEmpty {
                        SectionHeading(title: kind == .gp ? "GP practices" : "NHS trusts", subtitle: nil,
                                       systemImage: kind == .gp ? "stethoscope" : "cross.case.fill")
                        ForEach(orgMatches) { OrgCardRow(org: $0) }
                    }
                    if !busy && hospitalMatches.isEmpty && orgMatches.isEmpty && error == nil && trimmed.count >= 3 {
                        Card {
                            Text("Nothing matches \u{201C}\(trimmed)\u{201D}. Try part of the name, such as \u{201C}James\u{201D} or \u{201C}Royal Free\u{201D}, or a postcode.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if trimmed.isEmpty && nearby.isEmpty {
                    if favourites.items.isEmpty {
                        Card {
                            Label("Tap the star on any organisation to keep it here.", systemImage: "star")
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        SectionHeading(title: "Saved", subtitle: nil, systemImage: "star.fill")
                        ForEach(favourites.items) { OrgCardRow(org: $0) }
                    }
                }
            }
            .padding()
        }
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle("Care Compass")
        .scrollDismissesKeyboard(.interactively)
        .navigationDestination(for: OrgSummary.self) { OrgDetailView(summary: $0) }
        .navigationDestination(for: LocationRef.self) { LocationView(ref: $0) }
        .task(id: "\(query)|\(kind.rawValue)|\(store.sites.count)") { await search(debounce: true) }
    }

    // MARK: Hero

    private var hero: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(mode == .simple ? "How is your hospital doing?" : "NHS provider performance")
                .font(.title2.bold())
            Text(mode == .simple
                 ? "Search for a hospital or NHS trust by name, type a postcode, or use your location to find the nearest."
                 : "Search by trust or site name, postcode or current location. Data: NHS England monthly statistics.")
                .font(.subheadline)
                .opacity(0.9)
            searchField
            Button {
                Task { await useLocation() }
            } label: {
                HStack {
                    if locating { ProgressView().tint(Theme.deepBlue) } else { Image(systemName: "location.fill") }
                    Text("Use my location")
                }
                .font(.headline)
                .padding(.horizontal, 16).padding(.vertical, 10)
                .background(.white, in: Capsule())
                .foregroundStyle(Theme.deepBlue)
            }
            .disabled(locating)
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    /// A search box that is always visible (the navigation-bar search field
    /// from v2 was hidden on newer iOS layouts).
    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.secondary)
            TextField("Search", text: $query,
                      prompt: Text(kind == .gp ? "Practice name or postcode" : "Hospital, trust or postcode")
                        .foregroundStyle(Color.secondary))
                .textInputAutocapitalization(.words)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .focused($fieldFocused)
                .onSubmit { Task { await search(debounce: false) } }
            if !query.isEmpty {
                Button { query = ""; nearby = [] } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Color.secondary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: Actions

    private func search(debounce: Bool) async {
        let q = trimmed
        error = nil
        if q.isEmpty { hospitalMatches = []; orgMatches = []; return }
        if debounce {
            try? await Task.sleep(for: .milliseconds(400))
            guard !Task.isCancelled else { return }
        }

        if isPostcode {
            guard q.count >= 2 else { return }
            busy = true
            defer { busy = false }
            do {
                let p = try await PostcodesClient.position(of: q)
                showNearby(lat: p.lat, lon: p.lon, label: "Closest to \(q.uppercased())")
            } catch {
                if !isCancellation(error) { self.error = "That postcode wasn\u{2019}t found. Check it and try again." }
            }
            return
        }

        nearby = []
        hospitalMatches = kind == .hospitals ? store.matchingSites(q) : []
        guard q.count >= 3 else { orgMatches = []; return }
        busy = true
        defer { busy = false }
        do {
            orgMatches = try await ODSClient.search(q, role: kind == .gp ? .gpPractice : .trust)
        } catch {
            if !isCancellation(error) {
                orgMatches = []
                self.error = "Search isn\u{2019}t working right now (\(error.localizedDescription)). Check your internet connection."
            }
        }
    }

    private func useLocation() async {
        locating = true
        defer { locating = false }
        error = nil
        do {
            let loc = try await LocationProvider.shared.current()
            query = ""
            fieldFocused = false
            showNearby(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, label: "Closest to where you are now")
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func showNearby(lat: Double, lon: Double, label: String) {
        if store.sites.isEmpty {
            error = store.loaded
                ? "Hospital locations aren\u{2019}t in the NHS data yet. Run the \u{201C}Update NHS data\u{201D} job on GitHub again to add them."
                : "Still loading hospital locations. Try again in a moment."
            nearby = []
            return
        }
        nearby = store.nearest(lat: lat, lon: lon)
        nearbyLabel = label
    }

    private func isCancellation(_ error: Error) -> Bool {
        error is CancellationError || (error as? URLError)?.code == .cancelled
    }
}

// MARK: - Rows

/// A hospital (opens its "services here" page) or, for a trust that runs no hospital, its headquarters.
struct SiteRow: View {
    let site: NearbySite

    var body: some View {
        Group {
            if site.site.headquarters == true {
                NavigationLink(value: OrgSummary(name: site.trustName, orgId: site.site.trust,
                                                 postCode: nil, primaryRoleDescription: "NHS TRUST")) { row }
            } else {
                NavigationLink(value: LocationRef(code: site.site.code, name: site.site.name)) { row }
            }
        }
        .buttonStyle(.plain)
    }

    private var row: some View {
        Card(padding: 14) {
            HStack(spacing: 12) {
                PlacePin(kind: site.site.ae == true ? .ae : (site.site.headquarters == true ? .trust : .hospital), selected: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(site.site.name.orgDisplayName).font(.headline).foregroundStyle(.primary)
                    Text((site.site.headquarters == true ? "Headquarters of " : "Run by ") + site.trustName.orgDisplayName)
                        .font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(2)
                    if site.site.ae == true {
                        Text("Has an A&E").font(.caption.weight(.semibold)).foregroundStyle(PlaceKind.ae.color)
                    }
                }
                Spacer()
                if site.miles >= 0 {
                    Text(site.miles < 10 ? String(format: "%.1f mi", site.miles) : String(format: "%.0f mi", site.miles))
                        .font(.subheadline.weight(.semibold).monospacedDigit())
                        .foregroundStyle(Theme.aqua)
                }
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
            }
        }
    }
}

/// An NHS trust or GP practice from the ODS search or the saved list.
struct OrgCardRow: View {
    let org: OrgSummary

    var body: some View {
        NavigationLink(value: org) {
            Card(padding: 14) {
                HStack(spacing: 12) {
                    Image(systemName: org.primaryRoleDescription?.contains("TRUST") == true ? "cross.case.circle.fill" : "stethoscope.circle.fill")
                        .font(.title)
                        .foregroundStyle(Theme.midBlue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(org.name.orgDisplayName).font(.headline).foregroundStyle(.primary)
                        Text([org.orgId, org.postCode].compactMap { $0 }.joined(separator: " · "))
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}
