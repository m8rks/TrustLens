import SwiftUI

/// Tab for looking up any postcode.
struct AreaLookupView: View {
    @AppStorage("lastPostcode") private var lastPostcode = ""
    @State private var input = ""
    @State private var result: Postcode?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        List {
            Section {
                HStack {
                    TextField("Postcode, e.g. LS1 3EX", text: $input)
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                        .submitLabel(.search)
                        .onSubmit { Task { await lookup() } }
                    if busy { ProgressView() } else {
                        Button("Look up") { Task { await lookup() } }
                            .disabled(input.trimmingCharacters(in: .whitespaces).count < 5)
                    }
                }
                if let error { Text(error).foregroundStyle(.secondary) }
            } footer: {
                Text("Shows public health statistics for the council area that covers this postcode.")
            }
            if let result {
                AreaContent(postcode: result)
            }
        }
        .navigationTitle("Local area")
        .task {
            if result == nil && !lastPostcode.isEmpty {
                input = lastPostcode
                await lookup()
            }
        }
    }

    private func lookup() async {
        busy = true
        defer { busy = false }
        do {
            result = try await PostcodesClient.lookup(input)
            lastPostcode = input
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Pushed from an organisation's page, for the area around its main site.
struct AreaView: View {
    let postcode: Postcode
    var body: some View {
        List { AreaContent(postcode: postcode) }
            .navigationTitle(postcode.upperTierName ?? "Local area")
            .navigationBarTitleDisplayMode(.inline)
    }
}

struct AreaContent: View {
    let postcode: Postcode
    @State private var indicators: [AreaIndicator] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        Section("Where") {
            LabeledContent("Postcode", value: postcode.postcode)
            if let v = postcode.adminWard { LabeledContent("Ward", value: v) }
            if let v = postcode.adminDistrict { LabeledContent("Council", value: v) }
            if let v = postcode.adminCounty { LabeledContent("County", value: v) }
            if let v = postcode.icb { LabeledContent("Integrated care board", value: v.replacingOccurrences(of: "NHS ", with: "")) }
            if let v = postcode.parliamentaryConstituency { LabeledContent("Constituency", value: v) }
            if let d = postcode.deprivationDecile {
                LabeledContent("Neighbourhood deprivation") {
                    Text("Decile \(d) of 10").foregroundStyle(d <= 3 ? Color.orange : Color.secondary)
                }
            }
        }
        Section {
            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if let error {
                Text(error).foregroundStyle(.secondary)
            } else if indicators.isEmpty {
                Text("No public health data was found for this area.").foregroundStyle(.secondary)
            }
            ForEach(indicators) { IndicatorRow(indicator: $0) }
        } header: {
            Text("Health of \(postcode.upperTierName ?? "the area")")
        } footer: {
            Text("Source: Office for Health Improvement and Disparities, Fingertips (latest published period for each indicator). Arrows compare with England and are not a test of statistical significance. Deprivation decile 1 is the most deprived 10% of neighbourhoods (IMD 2019).")
        }
        .task(id: postcode.postcode) { await load() }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard let code = postcode.upperTierCode else { error = "This postcode has no council code."; return }
        do {
            var result = try await FingertipsClient.indicators(areaCode: code, areaType: 502)
            // Fall back to the district level (type 501) if the county code isn't recognised.
            if result.isEmpty, let district = postcode.codes.adminDistrict, district != code {
                result = try await FingertipsClient.indicators(areaCode: district, areaType: 501)
            }
            indicators = result
            error = nil
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            self.error = "Couldn\u{2019}t load public health data: \(error.localizedDescription)"
        }
    }
}

struct IndicatorRow: View {
    let indicator: AreaIndicator

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(indicator.name).font(.subheadline)
                Spacer()
                Text(indicator.valueText + unitSuffix).font(.headline.monospacedDigit())
            }
            HStack {
                Text(indicator.detail).font(.caption).foregroundStyle(.secondary)
                Spacer()
                if let eng = indicator.englandText {
                    badge
                    Text("England \(eng)\(unitSuffix)").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var unitSuffix: String {
        switch indicator.unit {
        case "%": return "%"
        case "Years": return " yrs"
        default: return ""
        }
    }

    @ViewBuilder private var badge: some View {
        switch indicator.comparison {
        case .better: Label("Better", systemImage: "arrow.up.circle.fill").labelStyle(.iconOnly).foregroundStyle(.green)
        case .worse: Label("Worse", systemImage: "arrow.down.circle.fill").labelStyle(.iconOnly).foregroundStyle(.orange)
        case .similar: Label("Similar", systemImage: "equal.circle").labelStyle(.iconOnly).foregroundStyle(.secondary)
        case .higher: Label("Higher", systemImage: "arrow.up.circle").labelStyle(.iconOnly).foregroundStyle(.secondary)
        case .lower: Label("Lower", systemImage: "arrow.down.circle").labelStyle(.iconOnly).foregroundStyle(.secondary)
        case .unknown: EmptyView()
        }
    }
}
