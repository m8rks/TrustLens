import SwiftUI

/// Navigation value for a hospital or care home directory page.
struct LocationRef: Hashable {
    let code: String
    let name: String
}

/// "Services at this site": who provides what at a hospital or care home, with contacts,
/// CQC ratings and a link to the trust's performance.
struct LocationView: View {
    @Environment(DataStore.self) private var store
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let ref: LocationRef

    @State private var detail: LocationDetail?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let d = detail {
                    hero(d)
                    if d.hasAE { aeCard }
                    if let trust = d.trust {
                        trustLink(code: trust, name: d.trustName ?? store.trustName(trust))
                    }
                    if !d.serviceTypes.isEmpty || !(d.cqc?.services.isEmpty ?? true) {
                        servicesCard(d)
                    }
                    if let cqc = d.cqc { CQCCard(rating: cqc, subject: d.isCareHome ? "this care home" : "this hospital") }
                    if !d.here.isEmpty { alsoHere(d) }
                    hoursNote(d)
                } else if let error {
                    Card { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
                } else {
                    HStack { Spacer(); ProgressView("Loading\u{2026}"); Spacer() }.padding(.top, 40)
                }
                Text("Sources: Care Quality Commission care directory and ratings, NHS Organisation Data Service. Contains public sector information licensed under the Open Government Licence v3.0.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding()
        }
        .background(Theme.page.ignoresSafeArea())
        .navigationTitle(ref.name.orgDisplayName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            guard detail == nil else { return }
            do { detail = try await PerformanceClient.location(ref.code) }
            catch { self.error = "This page isn\u{2019}t available yet. It appears after the next data update." }
        }
    }

    // MARK: Parts

    private func hero(_ d: LocationDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if d.hasAE {
                    Text("\u{1F691} A&E").font(.caption.weight(.bold))
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(.white, in: Capsule())
                        .foregroundStyle(PlaceKind.ae.color)
                }
                Text(d.isCareHome ? "Care home" : "Hospital").font(.caption.weight(.semibold)).opacity(0.85)
            }
            Text(d.name.orgDisplayName).font(.title2.bold())
            if let address = d.address ?? d.postcode {
                Text([address, d.address == nil ? nil : d.postcode].compactMap { $0 }.joined(separator: ", "))
                    .font(.footnote).opacity(0.85)
            }
            if d.isCareHome, let owner = d.trustName {
                Text("Run by \(owner)").font(.footnote).opacity(0.85)
            }
            HStack(spacing: 10) {
                if let phone = d.phone, let url = URL(string: "tel:\(phone)") { pill("Call", "phone.fill", url) }
                if let web = d.website, let url = URL(string: web) { pill("Website", "safari.fill", url) }
                if let url = URL(string: "http://maps.apple.com/?q=\([d.name.orgDisplayName, d.postcode ?? ""].joined(separator: " ").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    pill("Directions", "arrow.triangle.turn.up.right.circle.fill", url)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func pill(_ title: String, _ image: String, _ url: URL) -> some View {
        Link(destination: url) {
            Label(title, systemImage: image)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(.white.opacity(0.18), in: Capsule())
        }
    }

    private var aeCard: some View {
        Card(padding: 14) {
            Label {
                Text(mode == .simple
                     ? "This hospital has an A&E (emergency department). Call 999 in a life-threatening emergency. If it\u{2019}s urgent but not life-threatening, call or go online to NHS 111 first."
                     : "Type 1 emergency department on site (A&E sub-site in ODS or CQC urgent and emergency services rating). Major EDs operate 24/7.")
                    .font(.subheadline)
            } icon: {
                Text("\u{1F691}")
            }
        }
    }

    private func trustLink(code: String, name: String) -> some View {
        NavigationLink(value: OrgSummary(name: name, orgId: code, postCode: nil, primaryRoleDescription: "NHS TRUST")) {
            Card(padding: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(mode == .simple ? "Run by" : "Host trust").font(.caption).foregroundStyle(.secondary)
                        Text(name.orgDisplayName).font(.headline).foregroundStyle(.primary)
                        Text(mode == .simple ? "See how this trust is performing: A&E, waiting lists, cancer, staff"
                             : "Trust performance, workforce and CQC provider rating")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func servicesCard(_ d: LocationDetail) -> some View {
        Card {
            Label(mode == .simple ? "Services here" : "Registered services", systemImage: "list.bullet.rectangle")
                .font(.headline)
            if let services = d.cqc?.services, !services.isEmpty {
                ForEach(services) { s in
                    HStack {
                        Text(s.service).font(.subheadline)
                        Spacer()
                        CQCChip(rating: s.rating, compact: true)
                    }
                }
                Text(mode == .simple ? "The coloured labels are the CQC inspection ratings for each service."
                     : "Core service ratings from the latest CQC inspection.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            let tags = d.serviceTypes + (mode == .expert ? d.specialisms : [])
            if !tags.isEmpty {
                FlowTags(tags: tags)
            }
        }
    }

    private func alsoHere(_ d: LocationDetail) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeading(title: mode == .simple ? "Other services at this address" : "Other providers on site",
                           subtitle: mode == .simple ? "Run by other NHS trusts or companies" : "CQC-registered locations and other trusts\u{2019} ODS sites",
                           systemImage: "building.2.fill")
            ForEach(d.here) { p in
                Card(padding: 14) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text((p.name ?? p.provider).orgDisplayName).font(.headline)
                            if p.name != nil { Text(p.provider.orgDisplayName).font(.subheadline).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        if let r = p.rating { CQCChip(rating: r, compact: true) }
                    }
                    if !p.serviceTypes.isEmpty { FlowTags(tags: p.serviceTypes) }
                    HStack(spacing: 14) {
                        if let phone = p.phone, let url = URL(string: "tel:\(phone)") {
                            Link(destination: url) { Label(phone, systemImage: "phone.fill") }
                        }
                        if let web = p.website, let url = URL(string: web) {
                            Link(destination: url) { Label("Website", systemImage: "safari") }
                        }
                        if let trust = p.trust {
                            NavigationLink(value: OrgSummary(name: p.provider, orgId: trust, postCode: nil, primaryRoleDescription: "NHS TRUST")) {
                                Label("Trust", systemImage: "chart.bar")
                            }
                        }
                    }
                    .font(.footnote.weight(.semibold))
                }
            }
        }
    }

    private func hoursNote(_ d: LocationDetail) -> some View {
        Card(padding: 14) {
            Label(d.isCareHome
                  ? "Visiting times aren\u{2019}t published as open data. Call the home to check."
                  : "Opening hours for hospital departments and clinics aren\u{2019}t published as open data. Check the website or call before you go. A&E departments don\u{2019}t need an appointment.",
                  systemImage: "clock")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }
}

// MARK: - CQC rating pieces -------------------------------------------------------------------

/// A CQC rating label with an icon, so the colour isn't the only signal.
struct CQCChip: View {
    let rating: String
    var compact = false

    var body: some View {
        Label(compact ? short : rating, systemImage: icon)
            .font((compact ? Font.caption : .subheadline).weight(.semibold))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
            .accessibilityLabel("CQC rating: \(rating)")
    }

    private var key: String { rating.lowercased() }
    private var short: String { key.hasPrefix("requires") ? "Requires improvement" : rating }
    private var color: Color {
        if key.hasPrefix("outstanding") || key.hasPrefix("good") { return Theme.good }
        if key.hasPrefix("requires") { return Theme.warning }
        if key.hasPrefix("inadequate") { return Theme.critical }
        return .secondary
    }
    private var icon: String {
        if key.hasPrefix("outstanding") { return "star.fill" }
        if key.hasPrefix("good") { return "checkmark.circle.fill" }
        if key.hasPrefix("requires") { return "exclamationmark.triangle.fill" }
        if key.hasPrefix("inadequate") { return "xmark.octagon.fill" }
        return "questionmark.circle"
    }
}

/// Overall CQC rating with the five key questions.
struct CQCCard: View {
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let rating: CQCRating
    let subject: String

    var body: some View {
        Card {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(mode == .simple ? "Inspection rating" : "CQC overall rating").font(.headline)
                    if let date = rating.date {
                        Text("Care Quality Commission, published \(Self.format(date))").font(.caption).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                CQCChip(rating: rating.rating)
            }
            Text(mode == .simple
                 ? "The Care Quality Commission inspects health and care services in England and rates \(subject) Outstanding, Good, Requires improvement or Inadequate."
                 : "Ratings: Outstanding, Good, Requires improvement, Inadequate. Older inspections may not reflect current performance.")
                .font(.footnote).foregroundStyle(.secondary)
            if !rating.domains.isEmpty {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 8) {
                    ForEach(rating.domains) { d in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode == .simple ? Self.simpleDomain(d.domain) : d.domain).font(.caption).foregroundStyle(.secondary)
                            CQCChip(rating: d.rating, compact: true)
                        }
                    }
                }
            }
            if let s = rating.url, let url = URL(string: s) {
                Link(destination: url) { Label("Read the inspection report", systemImage: "doc.text") }
                    .font(.footnote.weight(.semibold))
            }
        }
    }

    static func simpleDomain(_ d: String) -> String {
        switch d {
        case "Safe": "Is it safe?"
        case "Effective": "Does care work well?"
        case "Caring": "Are staff caring?"
        case "Responsive": "Does it meet people\u{2019}s needs?"
        case "Well-led": "Is it well run?"
        default: d
        }
    }

    static func format(_ iso: String) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_GB")
        guard let d = f.date(from: iso) else { return iso }
        return d.formatted(.dateTime.day().month(.wide).year())
    }
}

/// Small rounded tags that wrap onto new lines.
struct FlowTags: View {
    let tags: [String]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(tags, id: \.self) { t in
                Text(t).font(.caption)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Theme.paleBlue, in: Capsule())
                    .foregroundStyle(Theme.deepBlue)
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, maxX: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += rowHeight + spacing; rowHeight = 0 }
            x += s.width + spacing
            maxX = max(maxX, x - spacing)
            rowHeight = max(rowHeight, s.height)
        }
        return CGSize(width: min(maxX, width), height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowHeight: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX && x + s.width > bounds.maxX { x = bounds.minX; y += rowHeight + spacing; rowHeight = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowHeight = max(rowHeight, s.height)
        }
    }
}
