import SwiftUI

/// Tab for looking up any postcode, or the user's current location.
struct AreaLookupView: View {
    @AppStorage("lastPostcode") private var lastPostcode = ""
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    @State private var input = ""
    @State private var result: Postcode?
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Text(mode == .simple ? "How healthy is your area?" : "Local population health")
                        .font(.title2.bold())
                    Text("Type a postcode or use your location.")
                        .font(.subheadline).opacity(0.9)
                    HStack(spacing: 8) {
                        TextField("Postcode, e.g. LS1 3EX", text: $input)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.search)
                            .onSubmit { Task { await lookup() } }
                            .padding(.horizontal, 14).padding(.vertical, 10)
                            .background(.white, in: Capsule())
                            .foregroundStyle(.black)
                        Button { Task { await lookup() } } label: {
                            Image(systemName: "magnifyingglass").font(.headline)
                                .frame(width: 42, height: 42)
                                .background(.white.opacity(0.2), in: Circle())
                        }
                        .accessibilityLabel("Look up postcode")
                        .disabled(input.trimmingCharacters(in: .whitespaces).count < 5)
                    }
                    Button { Task { await useLocation() } } label: {
                        Label("Use my location", systemImage: "location.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.white.opacity(0.18), in: Capsule())
                    }
                }
                .foregroundStyle(.white)
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                ModePicker()
                if busy { HStack { Spacer(); ProgressView(); Spacer() } }
                if let error { Card { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) } }
                if let result { AreaContent(postcode: result) }
            }
            .padding()
        }
        .background(Theme.page.ignoresSafeArea())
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
            self.error = "That postcode wasn\u{2019}t found. Check it and try again."
        }
    }

    private func useLocation() async {
        busy = true
        defer { busy = false }
        do {
            let loc = try await LocationProvider.shared.current()
            let pc = try await PostcodesClient.nearest(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude)
            input = pc.postcode
            result = pc
            lastPostcode = pc.postcode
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ModePicker()
                AreaContent(postcode: postcode)
            }
            .padding()
        }
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle(postcode.upperTierName ?? "Local area")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct AreaContent: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let postcode: Postcode
    @State private var indicators: [AreaIndicator] = []
    @State private var loading = true
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Card {
                Text(postcode.postcode).font(.title3.bold())
                VStack(spacing: 8) {
                    if let v = postcode.adminWard { row("Ward", v) }
                    if let v = postcode.adminDistrict { row(mode == .simple ? "Council" : "Local authority", v) }
                    if let v = postcode.adminCounty { row("County", v) }
                    if let v = postcode.icb { row(mode == .simple ? "Local NHS" : "Integrated care board", v.replacingOccurrences(of: "NHS ", with: "")) }
                    if let v = postcode.parliamentaryConstituency { row("Constituency", v) }
                }
                if let d = postcode.deprivationDecile { DeprivationScale(decile: d) }
            }

            SectionHeading(title: mode == .simple ? "Health in \(postcode.upperTierName ?? "the area")" : "Public health indicators",
                           subtitle: mode == .simple ? "Compared with England" : "\(postcode.upperTierName ?? "") vs England",
                           systemImage: "heart.text.square.fill")

            if loading {
                HStack { Spacer(); ProgressView(); Spacer() }
            } else if let error {
                Card { Text(error).foregroundStyle(.secondary) }
            } else if indicators.isEmpty {
                Card { Text("No public health data was found for this area.").foregroundStyle(.secondary) }
            }
            ForEach(indicators) { IndicatorCard(indicator: $0) }

            Text("Source: Office for Health Improvement and Disparities, Fingertips (latest period for each indicator). Better and worse compare with England and are not a test of statistical significance. Neighbourhood deprivation uses the Index of Multiple Deprivation 2019.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .task(id: postcode.postcode) { await load() }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func load() async {
        loading = true
        defer { loading = false }
        guard let code = postcode.upperTierCode else { error = "This postcode has no council code."; return }
        do {
            var result = try await FingertipsClient.indicators(areaCode: code, areaType: 502)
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

/// 10 boxes, most deprived on the left, with this neighbourhood's decile filled.
struct DeprivationScale: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let decile: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(mode == .simple ? "How deprived is this neighbourhood?" : "IMD 2019 decile (LSOA)")
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 3) {
                ForEach(1...10, id: \.self) { d in
                    RoundedRectangle(cornerRadius: 3)
                        .fill(d == decile ? Theme.blue : Theme.paleBlue)
                        .frame(height: d == decile ? 20 : 12)
                }
            }
            .frame(height: 20, alignment: .bottom)
            HStack {
                Text("Most deprived"); Spacer(); Text("Least deprived")
            }
            .font(.caption2).foregroundStyle(.secondary)
            Text(mode == .simple
                 ? "This neighbourhood is in group \(decile) of 10. Group 1 is the most deprived 10% of areas in England."
                 : "Decile \(decile) (1 = most deprived 10% of LSOAs in England).")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
    }
}

struct IndicatorCard: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let indicator: AreaIndicator

    private var iid: Int { Int(indicator.id.split(separator: "-")[0]) ?? 0 }
    private var simple: (name: String, about: String)? { AreaTerms.simple[iid] }

    var body: some View {
        Card(padding: 14) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode == .simple ? (simple?.name ?? indicator.name) : indicator.name)
                        .font(.headline)
                    Text(indicator.detail).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                badge
            }
            HStack(alignment: .firstTextBaseline) {
                Text(indicator.valueText + unitSuffix)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.blue)
                Spacer()
                if let eng = indicator.englandText {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text("England").font(.caption).foregroundStyle(.secondary)
                        Text(eng + unitSuffix).font(.headline.monospacedDigit())
                    }
                }
            }
            HStack(spacing: 12) {
                Label(directionText, systemImage: directionIcon)
                    .font(.caption.weight(.medium)).foregroundStyle(Theme.midBlue)
            }
            if mode == .simple, let about = simple?.about {
                Text(about).font(.subheadline).foregroundStyle(.secondary)
            } else if mode == .expert, !indicator.unit.isEmpty {
                Text("Unit: \(indicator.unit)").font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private var directionText: String {
        switch indicator.polarity {
        case .highIsGood: "Higher is better"
        case .lowIsGood: "Lower is better"
        case .neutral: mode == .simple ? "Neither higher nor lower is better" : "No polarity (context measure)"
        }
    }

    private var directionIcon: String {
        switch indicator.polarity {
        case .highIsGood: "arrow.up.circle"
        case .lowIsGood: "arrow.down.circle"
        case .neutral: "minus.circle"
        }
    }

    private var unitSuffix: String {
        switch indicator.unit {
        case "%": "%"
        case "Years": " yrs"
        default: ""
        }
    }

    @ViewBuilder private var badge: some View {
        switch indicator.comparison {
        case .better: chip("Better", "arrow.up.circle.fill", Theme.good)
        case .worse: chip("Worse", "exclamationmark.triangle.fill", Theme.warning)
        case .similar: chip("Similar", "equal.circle.fill", Theme.englandInk)
        case .higher: chip("Higher", "arrow.up.circle", Theme.englandInk)
        case .lower: chip("Lower", "arrow.down.circle", Theme.englandInk)
        case .unknown: EmptyView()
        }
    }

    private func chip(_ text: String, _ icon: String, _ color: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption.weight(.semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(color.opacity(0.12), in: Capsule())
    }
}
