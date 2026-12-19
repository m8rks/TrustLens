import SwiftUI
import MapKit

@MainActor @Observable
final class OrgDetailModel {
    let summary: OrgSummary
    var detail: OrgDetail?
    var performance: OrgPerformance?
    var england: OrgPerformance?
    var location: CLLocationCoordinate2D?
    var postcode: Postcode?
    var performanceError: String?
    var loaded = false

    init(summary: OrgSummary) { self.summary = summary }

    func load() async {
        async let d = try? ODSClient.organisation(summary.orgId)
        async let e = try? PerformanceClient.organisation("ENGLAND")
        do {
            performance = try await PerformanceClient.organisation(summary.orgId)
            performanceError = nil
        } catch {
            performanceError = error.localizedDescription
        }
        detail = await d
        england = await e
        if let pc = detail?.postcode ?? summary.postCode, let result = try? await PostcodesClient.lookup(pc) {
            postcode = result
            if let lat = result.latitude, let lon = result.longitude {
                location = .init(latitude: lat, longitude: lon)
            }
        }
        loaded = true
    }
}

struct OrgDetailView: View {
    @Environment(Favourites.self) private var favourites
    @Environment(DataStore.self) private var store
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    @State private var model: OrgDetailModel
    @State private var category: OrgCategory?

    init(summary: OrgSummary) { _model = State(initialValue: OrgDetailModel(summary: summary)) }

    private var name: String { (model.detail?.organisation.name ?? model.summary.name).orgDisplayName }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                hero

                if !model.loaded {
                    HStack { Spacer(); ProgressView("Loading the latest figures\u{2026}"); Spacer() }.padding(.top, 30)
                } else if let perf = model.performance {
                    let cats = OrgCategory.available(perf)
                    if cats.count > 1 {
                        CategoryChips(categories: cats, selection: $category)
                    }
                    figures(perf, showing: cats.contains(category ?? .all) ? (category ?? .all) : .all)
                } else {
                    Card {
                        Label(model.performanceError.map { "Figures couldn\u{2019}t be loaded: \($0)" }
                              ?? (mode == .simple
                                  ? "There are no published NHS figures for this organisation in Care Compass yet. Pharmacies and some smaller providers aren\u{2019}t covered."
                                  : "Not present in the A&E, RTT, Cancer, DM01, HCHS workforce or GP workforce returns."),
                              systemImage: "info.circle")
                            .foregroundStyle(.secondary)
                    }
                }

                if let pc = model.postcode {
                    SectionHeading(title: mode == .simple ? "The local area" : "Population health",
                                   subtitle: pc.upperTierName, systemImage: "map.fill")
                    NavigationLink {
                        AreaView(postcode: pc)
                    } label: {
                        Card(padding: 14) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(mode == .simple ? "How healthy is \(pc.upperTierName ?? "the area")?" : "Public health profile: \(pc.upperTierName ?? "local authority")")
                                        .font(.headline).foregroundStyle(.primary)
                                    Text(mode == .simple ? "Life expectancy, smoking, obesity and more, compared with England"
                                         : "OHID Fingertips indicators vs England")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }

                Text("Sources: NHS England statistics and the NHS Organisation Data Service. Contains public sector information licensed under the Open Government Licence v3.0.")
                    .font(.caption).foregroundStyle(.secondary)
                    .padding(.top, 8)
            }
            .padding()
        }
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            Button {
                favourites.toggle(model.summary)
            } label: {
                Image(systemName: favourites.contains(model.summary.orgId) ? "star.fill" : "star")
            }
            .accessibilityLabel(favourites.contains(model.summary.orgId) ? "Remove from saved" : "Save")
        }
        .task { if !model.loaded { await model.load() } }
        .refreshable { await model.load() }
    }

    // MARK: Figures, grouped into categories

    @ViewBuilder
    private func figures(_ perf: OrgPerformance, showing: OrgCategory) -> some View {
        let code = model.summary.orgId
        let eng = model.england
        let show = { (c: OrgCategory) in showing == .all || showing == c }
        if show(.about) {
            if let cqc = perf.cqc {
                CQCCard(rating: cqc, subject: perf.gp != nil ? "this practice" : "this trust")
            }
            if !perf.sites.isEmpty {
                SectionHeading(title: mode == .simple ? "Hospitals it runs" : "Sites (host trust)",
                               subtitle: mode == .simple ? "Tap one to see the services there" : "Services, providers on site and CQC location ratings",
                               systemImage: "building.2.fill")
                ForEach(perf.sites) { site in
                    NavigationLink(value: LocationRef(code: site.code, name: site.name)) {
                        Card(padding: 14) {
                            HStack(spacing: 12) {
                                PlacePin(kind: site.ae ? .ae : .hospital, selected: false)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(site.name.orgDisplayName).font(.headline).foregroundStyle(.primary)
                                    Text(site.ae ? "Has an A&E" : "Hospital").font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        if show(.urgent), !perf.ae.isEmpty {
            AESection(code: code, data: perf.ae, england: eng?.ae ?? [], benchmarks: store.benchmarks)
        }
        if show(.planned), !perf.rtt.isEmpty {
            RTTSection(code: code, data: perf.rtt, england: eng?.rtt ?? [], benchmarks: store.benchmarks)
        }
        if show(.planned), !perf.diag.isEmpty {
            DiagSection(code: code, data: perf.diag, tests: perf.diagTests, england: eng?.diag ?? [], benchmarks: store.benchmarks)
        }
        if show(.cancer), !perf.cancer.isEmpty {
            CancerSection(code: code, data: perf.cancer, england: eng?.cancer ?? [], benchmarks: store.benchmarks)
        }
        if show(.patients), let gp = perf.gp {
            GPPatientsSection(gp: gp)
        }
        if show(.staff), let gp = perf.gp {
            GPStaffSection(code: code, gp: gp, benchmarks: store.benchmarks)
        }
        if show(.staff), let latest = perf.workforceLatest {
            WorkforceSection(series: perf.workforce, latest: latest, england: eng?.workforceLatest, orgType: perf.orgType)
        }
    }

    // MARK: Hero card

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let loc = model.location {
                Map(initialPosition: .region(.init(center: loc, latitudinalMeters: 4000, longitudinalMeters: 4000)),
                    interactionModes: []) {
                    Marker(name, systemImage: "cross.fill", coordinate: loc).tint(Theme.blue)
                }
                .frame(height: 140)
            }
            VStack(alignment: .leading, spacing: 10) {
                Text(name).font(.title2.bold())
                Text(model.summary.orgId + (model.summary.primaryRoleDescription.map { " · \($0.capitalized)" } ?? ""))
                    .font(.subheadline).opacity(0.85)
                if let d = model.detail, !d.addressLines.isEmpty {
                    Text(d.addressLines.joined(separator: ", ")).font(.footnote).opacity(0.85)
                }
                HStack(spacing: 10) {
                    if let phone = model.detail?.phone ?? model.performance?.contact?.phone,
                       let url = URL(string: "tel:\(phone.filter { !$0.isWhitespace })") {
                        heroButton("Call", "phone.fill", url)
                    }
                    if let web = model.detail?.website ?? model.performance?.contact?.website.flatMap({ URL(string: $0) }) {
                        heroButton("Website", "safari.fill", web)
                    }
                    if let loc = model.location,
                       let url = URL(string: "http://maps.apple.com/?ll=\(loc.latitude),\(loc.longitude)&q=\(name.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                        heroButton("Directions", "arrow.triangle.turn.up.right.circle.fill", url)
                    }
                }
            }
            .foregroundStyle(.white)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.heroGradient)
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .shadow(color: Theme.deepBlue.opacity(0.15), radius: 14, y: 6)
    }

    private func heroButton(_ title: String, _ image: String, _ url: URL) -> some View {
        Link(destination: url) {
            Label(title, systemImage: image)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.white.opacity(0.18), in: Capsule())
        }
    }
}

// MARK: - Categories ------------------------------------------------------------------------

enum OrgCategory: String, CaseIterable, Identifiable {
    case all, about, urgent, planned, cancer, patients, staff
    var id: String { rawValue }

    func title(_ mode: TermMode) -> String {
        switch (self, mode) {
        case (.all, _): "All"
        case (.about, _): "About"
        case (.urgent, .simple): "A&E"
        case (.urgent, .expert): "Urgent & emergency"
        case (.planned, .simple): "Waiting lists"
        case (.planned, .expert): "Elective & diagnostics"
        case (.cancer, _): "Cancer"
        case (.patients, _): "Patients"
        case (.staff, .simple): "Staff"
        case (.staff, .expert): "Workforce"
        }
    }

    var systemImage: String {
        switch self {
        case .all: "square.grid.2x2"
        case .about: "info.circle"
        case .urgent: "cross.case.fill"
        case .planned: "calendar.badge.clock"
        case .cancer: "stethoscope"
        case .patients: "person.2.fill"
        case .staff: "person.3.fill"
        }
    }

    /// Only the categories this organisation has figures for.
    static func available(_ p: OrgPerformance) -> [OrgCategory] {
        var out: [OrgCategory] = [.all]
        if p.cqc != nil || !p.sites.isEmpty { out.append(.about) }
        if !p.ae.isEmpty { out.append(.urgent) }
        if !p.rtt.isEmpty || !p.diag.isEmpty { out.append(.planned) }
        if !p.cancer.isEmpty { out.append(.cancer) }
        if p.gp != nil { out.append(.patients) }
        if p.gp != nil || p.workforceLatest != nil { out.append(.staff) }
        return out
    }
}

struct CategoryChips: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let categories: [OrgCategory]
    @Binding var selection: OrgCategory?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(categories) { c in
                    let on = (selection ?? .all) == c
                    Button {
                        withAnimation(.snappy) { selection = c }
                    } label: {
                        Label(c.title(mode), systemImage: c.systemImage)
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(on ? AnyShapeStyle(Theme.heroGradient) : AnyShapeStyle(Theme.card), in: Capsule())
                            .foregroundStyle(on ? Color.white : Theme.midBlue)
                            .overlay(Capsule().strokeBorder(Theme.blue.opacity(on ? 0 : 0.25)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.vertical, 2)
        }
    }
}
