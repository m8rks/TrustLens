import SwiftUI

struct SearchView: View {
    @Environment(Favourites.self) private var favourites
    @State private var query = ""
    @State private var role: ODSClient.Role = .trust
    @State private var results: [OrgSummary] = []
    @State private var isSearching = false
    @State private var error: String?

    var body: some View {
        List {
            if query.isEmpty {
                if favourites.items.isEmpty {
                    ContentUnavailableView("Find an organisation",
                                           systemImage: "magnifyingglass",
                                           description: Text("Search by name, for example \u{201C}Leeds\u{201D} or \u{201C}Royal Free\u{201D}. Tap the star on an organisation to keep it here."))
                } else {
                    Section("Saved") {
                        ForEach(favourites.items) { org in
                            NavigationLink(value: org) { OrgRow(org: org) }
                        }
                        .onDelete { favourites.remove(at: $0) }
                    }
                }
            } else {
                Section {
                    Picker("Type", selection: $role) {
                        ForEach(ODSClient.Role.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
                if let error {
                    Text(error).foregroundStyle(.secondary)
                } else if results.isEmpty && !isSearching && query.count >= 3 {
                    Text("No active organisations match \u{201C}\(query)\u{201D}.").foregroundStyle(.secondary)
                }
                ForEach(results) { org in
                    NavigationLink(value: org) { OrgRow(org: org) }
                }
            }
        }
        .overlay { if isSearching { ProgressView() } }
        .navigationTitle("TrustLens")
        .searchable(text: $query, prompt: "Trust or GP practice name")
        .navigationDestination(for: OrgSummary.self) { OrgDetailView(summary: $0) }
        .task(id: "\(query)|\(role.rawValue)") { await search() }
    }

    private func search() async {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard q.count >= 3 else { results = []; return }
        try? await Task.sleep(for: .milliseconds(350))   // debounce typing
        guard !Task.isCancelled else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            results = try await ODSClient.search(q, role: role)
            error = nil
        } catch {
            if error is CancellationError || (error as? URLError)?.code == .cancelled { return }
            self.error = error.localizedDescription
        }
    }
}

struct OrgRow: View {
    let org: OrgSummary
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(org.name.orgDisplayName).font(.body)
            Text([org.orgId, org.postCode].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
