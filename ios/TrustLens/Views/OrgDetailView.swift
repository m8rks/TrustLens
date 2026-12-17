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
    var detailError: String?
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
        if detail == nil { detailError = "Couldn\u{2019}t load details from the NHS Organisation Data Service." }
        loaded = true
    }
}

struct OrgDetailView: View {
    @Environment(Favourites.self) private var favourites
    @State private var model: OrgDetailModel

    init(summary: OrgSummary) { _model = State(initialValue: OrgDetailModel(summary: summary)) }

    var body: some View {
        List {
            header
            if !model.loaded {
                Section { HStack { Spacer(); ProgressView(); Spacer() } }
            } else if let perf = model.performance {
                if !perf.ae.isEmpty { AESection(data: perf.ae, england: model.england?.ae ?? []) }
                if !perf.rtt.isEmpty { RTTSection(data: perf.rtt, england: model.england?.rtt ?? []) }
                if !perf.cancer.isEmpty { CancerSection(data: perf.cancer, england: model.england?.cancer ?? []) }
            } else {
                Section("Performance") {
                    Text(model.performanceError.map { "Performance data isn\u{2019}t available: \($0)" }
                         ?? "NHS England doesn\u{2019}t publish A&E, waiting list or cancer figures for this organisation.")
                        .foregroundStyle(.secondary)
                }
            }
            if let pc = model.postcode {
                Section("Local area") {
                    NavigationLink {
                        AreaView(postcode: pc)
                    } label: {
                        LabeledContent("Health of \(pc.upperTierName ?? "the area")", value: pc.postcode)
                    }
                }
            }
            Section {
                Text("Source: NHS England Statistical Work Areas and the NHS Organisation Data Service. Contains public sector information licensed under the Open Government Licence v3.0.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle(model.summary.name.orgDisplayName)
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

    @ViewBuilder private var header: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.summary.name.orgDisplayName).font(.title3.bold())
                Text(model.summary.orgId + (model.summary.primaryRoleDescription.map { " · \($0.capitalized)" } ?? ""))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            if let loc = model.location {
                Map(initialPosition: .region(.init(center: loc, latitudinalMeters: 3000, longitudinalMeters: 3000))) {
                    Marker(model.summary.name.orgDisplayName, coordinate: loc)
                }
                .frame(height: 160)
                .listRowInsets(EdgeInsets())
            }
            if let d = model.detail {
                if !d.addressLines.isEmpty {
                    Text(d.addressLines.joined(separator: ", ")).font(.subheadline)
                }
                if let phone = d.phone, let url = URL(string: "tel:\(phone.filter { !$0.isWhitespace })") {
                    Link(destination: url) { Label(phone, systemImage: "phone") }
                }
                if let web = d.website {
                    Link(destination: web) { Label(web.host() ?? "Website", systemImage: "safari") }
                }
            } else if let err = model.detailError {
                Text(err).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }
}
