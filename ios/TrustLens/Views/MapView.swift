import SwiftUI
import MapKit

/// Every NHS organisation on a map, with a different icon and colour for each type.
struct OrgMapView: View {
    @Environment(DataStore.self) private var store
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    @AppStorage("mapHiddenKinds") private var hiddenKindsRaw = "pharmacy"

    @State private var position: MapCameraPosition = .region(OrgMapView.england)
    @State private var region: MKCoordinateRegion = OrgMapView.england
    @State private var selected: Place?
    @State private var userLocation: CLLocationCoordinate2D?
    @State private var locating = false
    @State private var message: String?
    @State private var visible: [Place] = []
    @State private var hiddenCount = 0

    static let england = MKCoordinateRegion(center: .init(latitude: 52.9, longitude: -1.5),
                                            span: .init(latitudeDelta: 7.5, longitudeDelta: 7.5))
    /// More pins than this makes the map slow and unreadable.
    private static let maxPins = 300

    private var hiddenKinds: Set<PlaceKind> {
        Set(hiddenKindsRaw.split(separator: ",").compactMap { PlaceKind(rawValue: String($0)) })
    }

    var body: some View {
        Map(position: $position) {
            if userLocation != nil { UserAnnotation() }
            ForEach(visible) { place in
                Annotation(place.name.orgDisplayName, coordinate: .init(latitude: place.lat, longitude: place.lon), anchor: .center) {
                    Button {
                        withAnimation(.snappy) { selected = place }
                    } label: {
                        PlacePin(kind: place.kind, selected: selected?.code == place.code)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(place.name.orgDisplayName), \(place.kind.label(mode))")
                }
                .annotationTitles(selected?.code == place.code ? .visible : .hidden)
            }
        }
        .mapStyle(.standard(pointsOfInterest: .excludingAll))
        .mapControls { MapCompass(); MapScaleView() }
        .onMapCameraChange(frequency: .onEnd) { context in
            region = context.region
            refresh()
        }
        .safeAreaInset(edge: .top) { filterBar }
        .safeAreaInset(edge: .bottom) { bottomPanel }
        .overlay(alignment: .topTrailing) { locateButton }
        .navigationTitle("Map")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(for: OrgSummary.self) {
            OrgDetailView(summary: $0).toolbar(.visible, for: .navigationBar)
        }
        .navigationDestination(for: LocationRef.self) {
            LocationView(ref: $0).toolbar(.visible, for: .navigationBar)
        }
        .task {
            await store.loadPlaces()
            refresh()
            if LocationProvider.shared.isAuthorized { await locate(silently: true) }
        }
        .onChange(of: hiddenKindsRaw) { refresh() }
    }

    // MARK: Pins in view

    private func refresh() {
        let hidden = hiddenKinds
        let r = region
        let latHalf = r.span.latitudeDelta / 2, lonHalf = r.span.longitudeDelta / 2
        var inView = store.places.filter { p in
            !hidden.contains(p.kind)
                && abs(p.lat - r.center.latitude) <= latHalf
                && abs(p.lon - r.center.longitude) <= lonHalf
        }
        let total = inView.count
        if inView.count > Self.maxPins {
            // Keep the bigger organisations; spread the rest evenly so no area is left blank.
            inView.sort { ($0.kind.priority, $0.code) < ($1.kind.priority, $1.code) }
            let top = inView.filter { $0.kind.priority <= 1 }
            if top.count >= Self.maxPins {
                inView = stride(from: 0, to: top.count, by: max(1, top.count / Self.maxPins)).map { top[$0] }
            } else {
                let rest = inView.filter { $0.kind.priority > 1 }
                let room = Self.maxPins - top.count
                inView = top + stride(from: 0, to: rest.count, by: max(1, rest.count / room)).prefix(room).map { rest[$0] }
            }
        }
        if let s = selected, !inView.contains(s) { inView.append(s) }
        visible = inView
        hiddenCount = total - min(total, inView.count)
    }

    // MARK: Controls

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableKinds) { kind in
                    let on = !hiddenKinds.contains(kind)
                    Button {
                        var h = hiddenKinds
                        if on { h.insert(kind) } else { h.remove(kind) }
                        hiddenKindsRaw = h.map(\.rawValue).sorted().joined(separator: ",")
                    } label: {
                        HStack(spacing: 6) {
                            PlacePin(kind: kind, selected: false)
                                .scaleEffect(0.85)
                                .saturation(on ? 1 : 0)
                                .opacity(on ? 1 : 0.6)
                            Text(kind.label(mode)).font(.subheadline.weight(.medium))
                                .foregroundStyle(on ? Color.primary : Color.secondary)
                        }
                        .padding(.leading, 4).padding(.trailing, 12).padding(.vertical, 4)
                        .background(.regularMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(on ? kind.color.opacity(0.6) : Color.clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(kind.label(mode)), \(on ? "shown" : "hidden")")
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    /// Only offer filters for types that are in the data.
    private var availableKinds: [PlaceKind] {
        let present = Set(store.places.map(\.kind))
        return PlaceKind.allCases.filter { present.contains($0) }
    }

    private var locateButton: some View {
        Button {
            Task { await locate(silently: false) }
        } label: {
            Group {
                if locating { ProgressView() } else { Image(systemName: "location.fill").font(.title3) }
            }
            .frame(width: 44, height: 44)
            .background(.regularMaterial, in: Circle())
            .foregroundStyle(Theme.blue)
        }
        .accessibilityLabel("Show where I am")
        .padding(.trailing)
        .padding(.top, 60)
    }

    @ViewBuilder
    private var bottomPanel: some View {
        VStack(spacing: 8) {
            if let message {
                Text(message).font(.footnote)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .onTapGesture { self.message = nil }
            }
            switch store.placesState {
            case .loading, .notLoaded:
                Label("Loading NHS organisations\u{2026}", systemImage: "hourglass").font(.footnote)
                    .padding(10).background(.regularMaterial, in: Capsule())
            case .failed:
                Label("The map data couldn\u{2019}t be loaded. Check your connection.", systemImage: "wifi.exclamationmark")
                    .font(.footnote).padding(10).background(.regularMaterial, in: Capsule())
            case .loaded:
                if let selected {
                    PlaceCard(place: selected, userLocation: userLocation) { self.selected = nil }
                } else if hiddenCount > 0 {
                    Label("Zoom in to see all \((visible.count + hiddenCount).formatted()) places here", systemImage: "plus.magnifyingglass")
                        .font(.footnote).padding(10).background(.regularMaterial, in: Capsule())
                }
            }
        }
        .padding(.horizontal)
        .padding(.bottom, 8)
    }

    private func locate(silently: Bool) async {
        locating = true
        defer { locating = false }
        do {
            let loc = try await LocationProvider.shared.current()
            userLocation = loc.coordinate
            let r = MKCoordinateRegion(center: loc.coordinate, latitudinalMeters: 6000, longitudinalMeters: 6000)
            withAnimation { position = .region(r) }
            region = r
            refresh()
        } catch {
            if !silently { message = error.localizedDescription }
        }
    }
}

/// A round pin: white icon on the type's colour.
struct PlacePin: View {
    let kind: PlaceKind
    let selected: Bool

    var body: some View {
        let size: CGFloat = selected ? 34 : (kind == .ae ? 28 : 24)
        Group {
            if let emoji = kind.emoji {
                // A&E: a red ambulance on white, ringed in red, so it stands out.
                Text(emoji)
                    .font(.system(size: size * 0.55))
                    .frame(width: size, height: size)
                    .background(.white, in: Circle())
                    .overlay(Circle().strokeBorder(kind.color, lineWidth: 2.5))
            } else {
                Image(systemName: kind.systemImage)
                    .font(.system(size: selected ? 15 : 11, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(kind.color, in: Circle())
                    .overlay(Circle().strokeBorder(.white, lineWidth: 2))
            }
        }
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        .contentShape(Circle().inset(by: -8))
    }
}

/// Details of the tapped pin, with a link to its figures.
struct PlaceCard: View {
    @Environment(DataStore.self) private var store
    @AppStorage(TermMode.storageKey) private var mode: TermMode = .simple
    let place: Place
    let userLocation: CLLocationCoordinate2D?
    let close: () -> Void

    private var target: OrgSummary {
        if place.kind == .hospital || place.kind == .ae, let trust = place.parent {
            return OrgSummary(name: store.trustName(trust), orgId: trust, postCode: nil, primaryRoleDescription: "NHS TRUST")
        }
        return OrgSummary(name: place.name, orgId: place.code, postCode: nil, primaryRoleDescription: place.kind.roleDescription)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                PlacePin(kind: place.kind, selected: true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(place.name.orgDisplayName).font(.headline)
                    Text(subtitle).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }
                Spacer()
                Button(action: close) {
                    Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
                }
                .accessibilityLabel("Close")
            }
            HStack(spacing: 10) {
                if place.kind.hasLocationPage {
                    NavigationLink(value: LocationRef(code: place.code, name: place.name)) {
                        Label(place.kind == .carehome ? "Details" : "Services here", systemImage: "list.bullet.rectangle.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Theme.heroGradient, in: Capsule())
                            .foregroundStyle(.white)
                    }
                } else if place.kind != .pharmacy {
                    NavigationLink(value: target) {
                        Label("See figures", systemImage: "chart.bar.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Theme.heroGradient, in: Capsule())
                            .foregroundStyle(.white)
                    }
                }
                if let url = URL(string: "http://maps.apple.com/?ll=\(place.lat),\(place.lon)&q=\(place.name.orgDisplayName.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")") {
                    Link(destination: url) {
                        Label("Directions", systemImage: "arrow.triangle.turn.up.right.circle.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .background(Theme.paleBlue, in: Capsule())
                            .foregroundStyle(Theme.deepBlue)
                    }
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var subtitle: String {
        var parts = [place.kind.singular(mode)]
        if place.kind == .hospital || place.kind == .ae, let trust = place.parent {
            parts.append("Run by \(store.trustName(trust).orgDisplayName)")
        }
        if let u = userLocation {
            let miles = distanceMiles(u.latitude, u.longitude, place.lat, place.lon)
            parts.append(miles < 10 ? String(format: "%.1f miles away", miles) : String(format: "%.0f miles away", miles))
        }
        return parts.joined(separator: " · ")
    }
}
