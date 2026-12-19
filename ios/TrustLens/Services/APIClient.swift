import Foundation

enum APIError: LocalizedError {
    case badStatus(Int, URL)
    case notFound(String)

    var errorDescription: String? {
        switch self {
        case .badStatus(let code, let url): return "The server returned \(code) for \(url.host() ?? url.absoluteString)."
        case .notFound(let what): return "\(what) was not found."
        }
    }
}

/// Thin JSON client over URLSession with an on-disk cache, so the app opens
/// instantly on later launches and still shows the last data when offline.
struct HTTP {
    static let shared = HTTP()

    private let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.requestCachePolicy = .useProtocolCachePolicy
        config.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 100 << 20)
        config.timeoutIntervalForRequest = 30
        return URLSession(configuration: config)
    }()

    func get<T: Decodable>(_ type: T.Type, from url: URL, allowStale: Bool = true, fresh: Bool = false) async throws -> T {
        var request = URLRequest(url: url)
        if fresh { request.cachePolicy = .reloadIgnoringLocalCacheData }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        do {
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                if http.statusCode == 404 { throw APIError.notFound(url.lastPathComponent) }
                throw APIError.badStatus(http.statusCode, url)
            }
            return try JSONDecoder().decode(T.self, from: data)
        } catch let error as URLError where allowStale && error.code != .cancelled {
            // Offline: fall back to whatever is cached, however old.
            request.cachePolicy = .returnCacheDataDontLoad
            if let cached = session.configuration.urlCache?.cachedResponse(for: request) {
                return try JSONDecoder().decode(T.self, from: cached.data)
            }
            throw error
        }
    }
}

// MARK: - ODS ------------------------------------------------------------------

/// NHS Organisation Data Service, ORD API (open, no key).
/// NHS England plans to retire ORD in favour of its FHIR R4 API (announced for Sept 2027).
enum ODSClient {
    static let base = URL(string: "https://directory.spineservices.nhs.uk/ORD/2-0-0/organisations")!

    /// Role filters the search offers.
    enum Role: String, CaseIterable, Identifiable {
        case trust = "RO197", gpPractice = "RO76"
        var id: String { rawValue }
        var label: String {
            switch self { case .trust: "NHS trusts"; case .gpPractice: "GP practices" }
        }
        /// GP practices have "Prescribing cost centre" as their primary role, so filter on the secondary one.
        var queryName: String { self == .trust ? "PrimaryRoleId" : "NonPrimaryRoleId" }
    }

    static func search(_ name: String, role: Role) async throws -> [OrgSummary] {
        var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        c.queryItems = [
            .init(name: "Name", value: name),
            .init(name: role.queryName, value: role.rawValue),
            .init(name: "Status", value: "Active"),
            .init(name: "Limit", value: "50"),
        ]
        return try await HTTP.shared.get(OrgSearchResponse.self, from: c.url!).organisations
    }

    static func organisation(_ code: String) async throws -> OrgDetail {
        try await HTTP.shared.get(OrgDetail.self, from: base.appending(path: code))
    }
}

// MARK: - NHS England performance (pipeline output) ------------------------------

enum PerformanceClient {
    static func index(fresh: Bool = false) async throws -> DataIndex {
        try await HTTP.shared.get(DataIndex.self, from: AppConfig.dataBaseURL.appending(path: "index.json"),
                                  allowStale: !fresh, fresh: fresh)
    }

    static func sites() async throws -> [HospitalSite] {
        try await HTTP.shared.get([HospitalSite].self, from: AppConfig.dataBaseURL.appending(path: "sites.json"))
    }

    /// Every organisation on the map (hospital sites, trust HQs, GP practices, pharmacies).
    static func places() async throws -> [Place] {
        try await HTTP.shared.get(PlacesFile.self, from: AppConfig.dataBaseURL.appending(path: "places.json")).places
    }

    /// The directory page for a hospital or care home: services there, by whom, contacts and CQC rating.
    static func location(_ code: String) async throws -> LocationDetail {
        try await HTTP.shared.get(LocationDetail.self, from: AppConfig.dataBaseURL.appending(path: "locations/\(code).json"))
    }

    /// Every trust's latest figure for each headline metric, keyed by Metric raw value.
    static func benchmarks() async throws -> [String: Benchmark] {
        try await HTTP.shared.get([String: Benchmark].self, from: AppConfig.dataBaseURL.appending(path: "benchmarks.json"))
    }

    /// Returns nil when the organisation is not in any NHS England collection
    /// (e.g. a GP practice or a mental-health-only trust).
    static func organisation(_ code: String) async throws -> OrgPerformance? {
        do {
            return try await HTTP.shared.get(OrgPerformance.self,
                                             from: AppConfig.dataBaseURL.appending(path: "orgs/\(code).json"))
        } catch APIError.notFound {
            return nil
        }
    }
}

// MARK: - Local area ---------------------------------------------------------------

enum PostcodesClient {
    static func lookup(_ postcode: String) async throws -> Postcode {
        let clean = postcode.replacingOccurrences(of: " ", with: "").uppercased()
        let url = URL(string: "https://api.postcodes.io/postcodes/")!.appending(path: clean)
        do {
            return try await HTTP.shared.get(PostcodeResponse.self, from: url).result
        } catch APIError.notFound {
            throw APIError.notFound("Postcode \(postcode)")
        }
    }
}

extension PostcodesClient {
    struct Point: Codable { let latitude: Double?; let longitude: Double? }
    private struct OutcodeResponse: Codable { let result: Point }
    private struct NearestResponse: Codable { let result: [Postcode]? }

    /// Full ("LS9 7TF") or partial ("LS9") postcode to a map position.
    static func position(of text: String) async throws -> (lat: Double, lon: Double) {
        let clean = text.replacingOccurrences(of: " ", with: "").uppercased()
        if clean.count <= 4 {
            let url = URL(string: "https://api.postcodes.io/outcodes/")!.appending(path: clean)
            let p = try await HTTP.shared.get(OutcodeResponse.self, from: url).result
            guard let lat = p.latitude, let lon = p.longitude else { throw APIError.notFound("Postcode area \(text)") }
            return (lat, lon)
        }
        let p = try await lookup(text)
        guard let lat = p.latitude, let lon = p.longitude else { throw APIError.notFound("Postcode \(text)") }
        return (lat, lon)
    }

    /// The postcode nearest a map position (for GPS).
    static func nearest(lat: Double, lon: Double) async throws -> Postcode {
        var c = URLComponents(string: "https://api.postcodes.io/postcodes")!
        c.queryItems = [.init(name: "lat", value: String(lat)), .init(name: "lon", value: String(lon)),
                        .init(name: "limit", value: "1"), .init(name: "radius", value: "2000")]
        guard let first = try await HTTP.shared.get(NearestResponse.self, from: c.url!).result?.first else {
            throw APIError.notFound("A postcode near you")
        }
        return first
    }

    /// Looks like a UK postcode or postcode district ("LS9", "LS9 7TF")?
    static func looksLikePostcode(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces).uppercased()
        return t.range(of: #"^[A-Z]{1,2}\d[A-Z\d]?( ?\d[A-Z]{2})?$"#, options: .regularExpression) != nil
    }
}

/// OHID Fingertips public health API (open, no key).
enum FingertipsClient {
    static let base = URL(string: "https://fingertips.phe.org.uk/api/")!

    /// Indicators shown on the Local area screen. Names and units come from the API,
    /// so this list can be edited freely.
    static let indicatorIDs: [Int] = [
        90366,  // Life expectancy at birth
        90362,  // Healthy life expectancy at birth
        108,    // Under 75 mortality rate from all causes
        40401,  // Under 75 mortality rate from cardiovascular disease
        40501,  // Under 75 mortality rate from cancer
        92196,  // Infant mortality rate
        92443,  // Smoking prevalence in adults
        93881,  // Obesity prevalence in adults
        20601,  // Reception prevalence of overweight (including obesity)
        93014,  // Percentage of physically active adults
        241,    // Diabetes: QOF prevalence
        848,    // Depression: QOF prevalence
        22401,  // Emergency hospital admissions due to falls, 65+
        93553,  // Deprivation score (IMD 2019)
    ]

    /// Area type 502 = counties and unitary authorities (from April 2023).
    static func indicators(areaCode: String, areaType: Int = 502) async throws -> [AreaIndicator] {
        let ids = indicatorIDs.map(String.init).joined(separator: ",")
        var data = URLComponents(url: base.appending(path: "latest_data/specific_indicators_for_single_area"),
                                 resolvingAgainstBaseURL: false)!
        data.queryItems = [.init(name: "area_type_id", value: String(areaType)),
                           .init(name: "area_code", value: areaCode),
                           .init(name: "indicator_ids", value: ids)]
        var meta = URLComponents(url: base.appending(path: "indicator_metadata/by_indicator_id"),
                                 resolvingAgainstBaseURL: false)!
        meta.queryItems = [.init(name: "indicator_ids", value: ids)]

        let dataURL = data.url!
        let metaURL = meta.url!
        async let rowsTask = HTTP.shared.get([FingertipsRow].self, from: dataURL)
        async let metaTask = HTTP.shared.get([String: FingertipsMeta].self, from: metaURL)
        let (rows, metadata) = try await (rowsTask, metaTask)
        return build(rows: rows, metadata: metadata)
    }

    static func build(rows: [FingertipsRow], metadata: [String: FingertipsMeta]) -> [AreaIndicator] {
        // Keep one row per indicator and sex; show "Persons" alone when it exists.
        var seen = Set<String>()
        let hasPersons = Set(rows.filter { $0.sex.name == "Persons" }.map(\.iid))
        var out: [AreaIndicator] = []
        for row in rows {
            guard let point = row.data.first, let val = point.val, val >= 0 else { continue }
            if hasPersons.contains(row.iid) && row.sex.name != "Persons" { continue }
            let key = "\(row.iid)-\(row.sex.name)"
            guard seen.insert(key).inserted else { continue }
            let england = row.grouping.first { $0.comparatorId == 4 }
            let engVal = england?.comparatorData?.val.flatMap { $0 >= 0 ? $0 : nil }
            let period = row.grouping.first?.period ?? ""
            let m = metadata[String(row.iid)]
            out.append(AreaIndicator(
                id: key,
                name: m?.descriptive.name ?? "Indicator \(row.iid)",
                detail: [row.sex.name == "Persons" ? nil : row.sex.name, row.age.name, period]
                    .compactMap { $0 }.joined(separator: " · "),
                unit: m?.unit?.label ?? "",
                value: val,
                valueText: point.valF ?? String(format: "%.1f", val),
                england: engVal,
                englandText: engVal == nil ? nil : england?.comparatorData?.valF,
                polarity: row.polarityId == 0 ? .lowIsGood : row.polarityId == 1 ? .highIsGood : .neutral
            ))
        }
        let order = Dictionary(uniqueKeysWithValues: indicatorIDs.enumerated().map { ($1, $0) })
        return out.sorted {
            let a = order[Int($0.id.split(separator: "-")[0]) ?? 0] ?? 99
            let b = order[Int($1.id.split(separator: "-")[0]) ?? 0] ?? 99
            return a == b ? $0.detail < $1.detail : a < b
        }
    }
}
