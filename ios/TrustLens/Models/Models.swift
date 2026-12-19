import SwiftUI

// MARK: - ODS (Organisation Data Service) ------------------------------------

/// One row of an ODS ORD search: /ORD/2-0-0/organisations?Name=...
struct OrgSummary: Codable, Identifiable, Hashable {
    let name: String
    let orgId: String
    let postCode: String?
    let primaryRoleDescription: String?

    var id: String { orgId }

    enum CodingKeys: String, CodingKey {
        case name = "Name", orgId = "OrgId", postCode = "PostCode"
        case primaryRoleDescription = "PrimaryRoleDescription"
    }
}

struct OrgSearchResponse: Codable {
    let organisations: [OrgSummary]
    enum CodingKeys: String, CodingKey { case organisations = "Organisations" }
}

/// The parts of /ORD/2-0-0/organisations/{code} that the app shows.
struct OrgDetail: Codable {
    let organisation: Organisation
    enum CodingKeys: String, CodingKey { case organisation = "Organisation" }

    struct Organisation: Codable {
        let name: String
        let status: String?
        let geoLoc: GeoLoc?
        let contacts: Contacts?
        enum CodingKeys: String, CodingKey {
            case name = "Name", status = "Status", geoLoc = "GeoLoc", contacts = "Contacts"
        }
    }
    struct GeoLoc: Codable {
        let location: Location
        enum CodingKeys: String, CodingKey { case location = "Location" }
    }
    struct Location: Codable {
        let addrLn1: String?, addrLn2: String?, addrLn3: String?, town: String?, postCode: String?
        enum CodingKeys: String, CodingKey {
            case addrLn1 = "AddrLn1", addrLn2 = "AddrLn2", addrLn3 = "AddrLn3", town = "Town", postCode = "PostCode"
        }
    }
    struct Contacts: Codable {
        let contact: [Contact]
        enum CodingKeys: String, CodingKey { case contact = "Contact" }
    }
    struct Contact: Codable {
        let type: String
        let value: String
    }

    var addressLines: [String] {
        guard let l = organisation.geoLoc?.location else { return [] }
        return [l.addrLn1, l.addrLn2, l.addrLn3, l.town, l.postCode].compactMap { $0 }.map(\.capitalizedAddress)
    }
    var postcode: String? { organisation.geoLoc?.location.postCode }
    var phone: String? { organisation.contacts?.contact.first { $0.type == "tel" }?.value }
    var website: URL? {
        guard let raw = organisation.contacts?.contact.first(where: { $0.type == "http" })?.value else { return nil }
        let lower = raw.lowercased()
        return URL(string: lower.hasPrefix("http") ? lower : "https://\(lower)")
    }
}

extension String {
    /// "UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST" -> "University Hospitals Birmingham NHS Foundation Trust"
    var orgDisplayName: String {
        let keepUpper: Set<String> = ["NHS", "GP", "UTC", "ICB", "PCN", "UK", "PHL", "HCA", "BMI"]
        let small: Set<String> = ["AND", "OF", "THE", "FOR"]
        return split(separator: " ").enumerated().map { index, word -> String in
            let upper = word.uppercased()
            if keepUpper.contains(upper) { return upper }
            if index > 0 && small.contains(upper) { return word.lowercased() }
            return word.capitalized
        }.joined(separator: " ")
    }

    /// "QUEEN ELIZABETH HOSPITAL" -> "Queen Elizabeth Hospital", but leaves postcodes alone.
    var capitalizedAddress: String {
        let isPostcode = range(of: #"^[A-Z]{1,2}\d[A-Z\d]? ?\d[A-Z]{2}$"#, options: .regularExpression) != nil
        return isPostcode ? self : capitalized
    }
}

// MARK: - Performance (JSON built by pipeline/nhs_pipeline.py) ---------------

struct DataIndex: Codable {
    let generated: String
    let sources: [String: SourceInfo]
    let orgs: [IndexEntry]

    struct SourceInfo: Codable { let latest: String; let url: String }
    struct IndexEntry: Codable { let code: String; let name: String; let has: [String] }
}

struct OrgPerformance: Codable {
    let code: String
    let name: String
    let ae: [AEMonth]
    let cancer: [CancerMonth]
    let rtt: [RTTMonth]
    let diag: [DiagMonth]
    let diagTests: [DiagTest]
    let workforce: [WorkforceMonth]
    let workforceLatest: WorkforceLatest?
    let orgType: String?
    let benchmarkGroup: String?
    let gp: GPStats?
    let cqc: CQCRating?
    let sites: [OrgSite]
    let contact: Contact?

    enum CodingKeys: String, CodingKey {
        case code, name, ae, cancer, rtt, diag, diagTests, workforce, workforceLatest, orgType, benchmarkGroup, gp
        case cqc, sites, contact
    }

    /// Every collection is optional in the file, so older data and GP practices both decode.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? code
        ae = try c.decodeIfPresent([AEMonth].self, forKey: .ae) ?? []
        cancer = try c.decodeIfPresent([CancerMonth].self, forKey: .cancer) ?? []
        rtt = try c.decodeIfPresent([RTTMonth].self, forKey: .rtt) ?? []
        diag = try c.decodeIfPresent([DiagMonth].self, forKey: .diag) ?? []
        diagTests = try c.decodeIfPresent([DiagTest].self, forKey: .diagTests) ?? []
        workforce = try c.decodeIfPresent([WorkforceMonth].self, forKey: .workforce) ?? []
        workforceLatest = try c.decodeIfPresent(WorkforceLatest.self, forKey: .workforceLatest)
        orgType = try c.decodeIfPresent(String.self, forKey: .orgType)
        benchmarkGroup = try c.decodeIfPresent(String.self, forKey: .benchmarkGroup)
        gp = try c.decodeIfPresent(GPStats.self, forKey: .gp)
        cqc = try c.decodeIfPresent(CQCRating.self, forKey: .cqc)
        sites = try c.decodeIfPresent([OrgSite].self, forKey: .sites) ?? []
        contact = try c.decodeIfPresent(Contact.self, forKey: .contact)
    }

    var hasHospitalFigures: Bool { !ae.isEmpty || !rtt.isEmpty || !cancer.isEmpty || !diag.isEmpty }
}

/// A hospital run by a trust (data/orgs/<trust>.json "sites").
struct OrgSite: Codable, Identifiable, Hashable {
    let code: String
    let name: String
    let ae: Bool
    var id: String { code }
}

struct Contact: Codable {
    let phone: String?
    let website: String?
}

/// Care Quality Commission rating (latest published).
struct CQCRating: Codable {
    let rating: String
    let date: String?
    let url: String?
    let domains: [Domain]
    let services: [Service]

    struct Domain: Codable, Identifiable { let domain: String; let rating: String; var id: String { domain } }
    struct Service: Codable, Identifiable { let service: String; let rating: String; let date: String?; var id: String { service } }
}

/// data/locations/<code>.json: what is provided at a hospital or care home, and by whom.
struct LocationDetail: Codable {
    let code: String
    let kind: String
    let name: String
    let trust: String?
    let trustName: String?
    let postcode: String?
    let address: String?
    let phone: String?
    let website: String?
    let serviceTypes: [String]
    let specialisms: [String]
    let cqc: CQCRating?
    let here: [Provider]

    struct Provider: Codable, Identifiable {
        let name: String?
        let provider: String
        let trust: String?
        let cqcId: String?
        let serviceTypes: [String]
        let specialisms: [String]
        let phone: String?
        let website: String?
        let rating: String?
        var id: String { (cqcId ?? "") + provider + (name ?? "") }
    }

    var hasAE: Bool { kind == "ae" }
    var isCareHome: Bool { kind == "carehome" }
}

/// Diagnostic tests (DM01): waiting list and waits of 6 weeks or more.
struct DiagMonth: Codable, Identifiable {
    let month: String
    let waiting: Int
    let over6: Int
    let pct6: Double?
    let activity: Int
    var id: String { month }
}

struct DiagTest: Codable, Identifiable {
    let test: String
    let waiting: Int
    let over6: Int
    let pct6: Double?
    var id: String { test }
}

/// NHS Digital hospital and community workforce, total staff per month.
struct WorkforceMonth: Codable, Identifiable {
    let month: String
    let fte: Double
    let headcount: Int
    var id: String { month }
}

struct WorkforceLatest: Codable {
    let month: String
    let fte: Double
    let headcount: Int
    let groups: [WorkforceGroup]
}

struct WorkforceGroup: Codable, Identifiable {
    let group: String
    let fte: Double
    let headcount: Int
    var id: String { group }
}

/// GP practice patients and staff (NHS Digital GP workforce and registered patients).
struct GPStats: Codable {
    let month: String
    let pcn: String?
    let icb: String?
    let patients: Int
    let male: Int
    let female: Int
    let ages: [AgeBand]
    let gpFte: Double
    let gpHeadcount: Int
    let nurseFte: Double
    let nurseHeadcount: Int
    let dpcFte: Double
    let dpcHeadcount: Int
    let adminFte: Double
    let adminHeadcount: Int
    let patientsPerGp: Double?
    let gpDataComplete: Bool?
    let patientsLatest: Int?
    let patientsMonth: String?

    struct AgeBand: Codable, Identifiable {
        let band: String
        let patients: Int
        var id: String { band }
        var label: String {
            switch band {
            case "0TO4": "0–4"
            case "5TO14": "5–14"
            case "15TO44": "15–44"
            case "45TO64": "45–64"
            case "65TO74": "65–74"
            case "75TO84": "75–84"
            case "85PLUS": "85+"
            default: band
            }
        }
    }
}

struct AEMonth: Codable, Identifiable {
    let month: String
    let attendances: Int
    let over4h: Int
    let pct4h: Double?
    let type1Attendances: Int
    let type1Pct4h: Double?
    let dta4to12h: Int
    let dta12h: Int
    let emergencyAdmissions: Int
    var id: String { month }
}

struct CancerStandard: Codable {
    let total: Double
    let within: Double
    let pct: Double?
}

struct CancerMonth: Codable, Identifiable {
    let month: String
    let provisional: Bool?
    let fds: CancerStandard?
    let d31: CancerStandard?
    let d62: CancerStandard?
    var id: String { month }
}

struct RTTMonth: Codable, Identifiable {
    let month: String
    let waiting: Int
    let within18: Int
    let pct18: Double?
    let over52: Int
    let over65: Int
    let over78: Int
    var id: String { month }
}

/// sites.json: hospital sites with map positions, made by the pipeline.
struct HospitalSite: Codable, Identifiable, Hashable {
    let code: String
    let name: String
    let trust: String
    let postcode: String?
    let lat: Double
    let lon: Double
    /// Has an A&E (emergency department).
    let ae: Bool?
    /// Not a hospital: the headquarters of a trust that runs none.
    let headquarters: Bool?
    var id: String { code }
}

/// A site with its distance from the user, for "hospitals near you".
struct NearbySite: Identifiable, Hashable {
    let site: HospitalSite
    let trustName: String
    let miles: Double
    var id: String { site.code }
}

/// benchmarks.json: every NHS trust's latest value for a metric, best first.
struct Benchmark: Codable {
    let month: String
    let higherIsBetter: Bool
    /// What is being ranked, e.g. "NHS trusts" or "GP practices".
    let peers: String?
    let england: Double?
    let values: [Entry]

    struct Entry: Codable, Identifiable {
        let code: String
        let name: String
        let value: Double
        var id: String { code }
    }

    /// 1-based rank of a trust (1 = best), or nil if it isn't in the list.
    func rank(of code: String) -> Int? {
        values.firstIndex { $0.code == code }.map { $0 + 1 }
    }
}

enum MonthFormat {
    private static let parser: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM"; f.locale = Locale(identifier: "en_GB"); return f
    }()
    private static let long: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "MMMM yyyy"; f.locale = Locale(identifier: "en_GB"); return f
    }()
    static func date(_ s: String) -> Date { parser.date(from: s) ?? .distantPast }
    static func label(_ s: String) -> String { long.string(from: date(s)) }
}

// MARK: - Local area -----------------------------------------------------------

/// The fields used from https://api.postcodes.io/postcodes/{postcode}
struct PostcodeResponse: Codable {
    let result: Postcode
}

struct Postcode: Codable {
    let postcode: String
    let latitude: Double?
    let longitude: Double?
    let adminDistrict: String?
    let adminCounty: String?
    let adminWard: String?
    let region: String?
    let icb: String?
    let parliamentaryConstituency: String?
    let indexOfMultipleDeprivation: Int?
    let codes: Codes

    struct Codes: Codable {
        let adminDistrict: String?
        let adminCounty: String?
        enum CodingKeys: String, CodingKey {
            case adminDistrict = "admin_district", adminCounty = "admin_county"
        }
    }

    enum CodingKeys: String, CodingKey {
        case postcode, latitude, longitude, region, icb, codes
        case adminDistrict = "admin_district", adminCounty = "admin_county", adminWard = "admin_ward"
        case parliamentaryConstituency = "parliamentary_constituency"
        case indexOfMultipleDeprivation = "index_of_multiple_deprivation"
    }

    /// Fingertips "Counties & UAs" (area type 502) code: the county in two-tier areas, else the district.
    var upperTierCode: String? {
        if let c = codes.adminCounty, !c.hasPrefix("E99") { return c }
        return codes.adminDistrict
    }
    var upperTierName: String? { adminCounty ?? adminDistrict }

    /// IMD 2019 rank of the postcode's neighbourhood (LSOA): 1 is most deprived of 32,844.
    var deprivationDecile: Int? {
        guard let r = indexOfMultipleDeprivation else { return nil }
        return min(10, Int((Double(r) / 32844.0 * 10).rounded(.up)))
    }
}

/// One indicator from Fingertips' latest_data endpoint (only the fields used).
struct FingertipsRow: Codable {
    let iid: Int
    let polarityId: Int
    let sex: Named
    let age: Named
    let grouping: [Grouping]
    let data: [DataPoint]

    struct Named: Codable { let name: String; enum CodingKeys: String, CodingKey { case name = "Name" } }
    struct Grouping: Codable {
        let comparatorId: Int
        let period: String?
        let comparatorData: DataPoint?
        enum CodingKeys: String, CodingKey {
            case comparatorId = "ComparatorId", period = "Period", comparatorData = "ComparatorData"
        }
    }
    struct DataPoint: Codable {
        let val: Double?
        let valF: String?
        enum CodingKeys: String, CodingKey { case val = "Val", valF = "ValF" }
    }
    enum CodingKeys: String, CodingKey {
        case iid = "IID", polarityId = "PolarityId", sex = "Sex", age = "Age", grouping = "Grouping", data = "Data"
    }
}

struct FingertipsMeta: Codable {
    let descriptive: Descriptive
    let unit: Unit?
    struct Descriptive: Codable { let name: String; enum CodingKeys: String, CodingKey { case name = "Name" } }
    struct Unit: Codable { let label: String?; enum CodingKeys: String, CodingKey { case label = "Label" } }
    enum CodingKeys: String, CodingKey { case descriptive = "Descriptive", unit = "Unit" }
}

/// What the Local area screen shows for one indicator.
struct AreaIndicator: Identifiable {
    let id: String
    let name: String
    let detail: String       // e.g. "Female · 2023 - 25"
    let unit: String
    let value: Double
    let valueText: String
    let england: Double?
    let englandText: String?
    let polarity: Polarity

    enum Polarity { case lowIsGood, highIsGood, neutral }

    /// Simple direction against England (not a significance test).
    var comparison: Comparison {
        guard let e = england, e > 0 else { return .unknown }
        let diff = (value - e) / e
        if abs(diff) < 0.03 { return .similar }
        switch polarity {
        case .neutral: return diff > 0 ? .higher : .lower
        case .lowIsGood: return diff < 0 ? .better : .worse
        case .highIsGood: return diff > 0 ? .better : .worse
        }
    }
    enum Comparison { case better, worse, similar, higher, lower, unknown }
}

// MARK: - Map places -------------------------------------------------------------

/// What kind of organisation a map pin is.
enum PlaceKind: String, CaseIterable, Identifiable, Codable {
    case ae, hospital, gp, pharmacy, carehome, mental, community, ambulance, acute, trust
    var id: String { rawValue }

    /// Hospitals with an A&E are shown with an ambulance.
    var emoji: String? { self == .ae ? "\u{1F691}" : nil }

    /// Hospitals, A&E hospitals and care homes have a directory page of their own.
    var hasLocationPage: Bool { self == .ae || self == .hospital || self == .carehome }

    func label(_ mode: TermMode) -> String {
        switch (self, mode) {
        case (.ae, _): "A&E"
        case (.hospital, _): "Hospitals"
        case (.carehome, _): "Care homes"
        case (.gp, .simple): "GP surgeries"
        case (.gp, .expert): "GP practices"
        case (.pharmacy, _): "Pharmacies"
        case (.mental, .simple): "Mental health"
        case (.mental, .expert): "Mental health trusts"
        case (.community, .simple): "Community health"
        case (.community, .expert): "Community trusts"
        case (.ambulance, .simple): "Ambulance services"
        case (.ambulance, .expert): "Ambulance trusts"
        case (.acute, _): "Hospital trust HQs"
        case (.trust, _): "Other NHS trusts"
        }
    }

    func singular(_ mode: TermMode) -> String {
        switch (self, mode) {
        case (.ae, _): "Hospital with A&E"
        case (.hospital, _): "Hospital"
        case (.carehome, _): "Care home"
        case (.gp, .simple): "GP surgery"
        case (.gp, .expert): "GP practice"
        case (.pharmacy, _): "Pharmacy"
        case (.mental, _): "Mental health trust"
        case (.community, _): "Community health trust"
        case (.ambulance, _): "Ambulance service"
        case (.acute, _): "Hospital trust headquarters"
        case (.trust, _): "NHS trust"
        }
    }

    var systemImage: String {
        switch self {
        case .ae: "cross.case.fill"
        case .hospital: "cross.fill"
        case .carehome: "house.and.flag.fill"
        case .gp: "stethoscope"
        case .pharmacy: "pills.fill"
        case .mental: "brain.head.profile"
        case .community: "figure.2.and.child.holdinghands"
        case .ambulance: "light.beacon.max.fill"
        case .acute: "building.2.fill"
        case .trust: "building.columns.fill"
        }
    }

    /// Fixed categorical colours (dataviz reference palette); the icon carries identity too.
    var color: Color {
        switch self {
        case .ae: Color(light: 0xEC4647, dark: 0xEB6263)         // red
        case .hospital: Color(light: 0x257DE0, dark: 0x338CED)   // blue
        case .gp: Color(light: 0x00A888, dark: 0x00B894)         // aqua
        case .pharmacy: Color(light: 0x008A17, dark: 0x0AAC23)   // green
        case .carehome: Color(light: 0xE24D8B, dark: 0xEE7FAC)   // magenta
        case .mental: Color(light: 0x6A4CE2, dark: 0x9887EF)     // violet
        case .community: Color(light: 0xF47230, dark: 0xE76624)  // orange
        case .ambulance: Color(light: 0xD28E05, dark: 0xF2A600)  // yellow
        case .acute, .trust: Color(light: 0x5B6675, dark: 0x8A94A3) // grey
        }
    }

    /// Bigger organisations win when there are too many pins to show.
    var priority: Int {
        switch self {
        case .ae, .hospital: 0
        case .ambulance, .mental, .community, .acute, .trust: 1
        case .gp: 2
        case .pharmacy, .carehome: 3
        }
    }

    /// ODS role text for the organisation page.
    var roleDescription: String {
        switch self {
        case .gp: "GP PRACTICE"
        case .pharmacy: "PHARMACY"
        case .carehome: "CARE HOME"
        default: "NHS TRUST"
        }
    }
}

struct Place: Identifiable, Hashable {
    let code: String
    let name: String
    let kind: PlaceKind
    let lat: Double
    let lon: Double
    /// For a hospital site, the trust that runs it.
    let parent: String?
    var id: String { code }
}

/// places.json: {"columns": [...], "places": [[code, name, kind, lat, lon, parent], ...]}
struct PlacesFile: Decodable {
    let places: [Place]

    private enum Keys: String, CodingKey { case places }

    init(from decoder: Decoder) throws {
        var rows = try decoder.container(keyedBy: Keys.self).nestedUnkeyedContainer(forKey: .places)
        var out: [Place] = []
        while !rows.isAtEnd {
            var r = try rows.nestedUnkeyedContainer()
            let code = try r.decode(String.self)
            let name = try r.decode(String.self)
            let kindRaw = try r.decode(String.self)
            let lat = try r.decode(Double.self)
            let lon = try r.decode(Double.self)
            let parent = (try? r.decodeIfPresent(String.self)) ?? nil
            guard let kind = PlaceKind(rawValue: kindRaw) else { continue }
            out.append(Place(code: code, name: name, kind: kind, lat: lat, lon: lon,
                             parent: parent?.isEmpty == false ? parent : nil))
        }
        places = out
    }
}
