import Foundation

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
