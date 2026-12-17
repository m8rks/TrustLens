import Foundation

enum AppConfig {
    /// Where the pipeline's JSON lives (the folder holding index.json and orgs/).
    /// Default: the `data` folder of the GitHub repo that runs the pipeline.
    /// Change it here, or at runtime in Settings.
    static let defaultDataBaseURL = "https://raw.githubusercontent.com/YOUR-GITHUB-USER/trustlens/main/data/"

    static var dataBaseURL: URL {
        let stored = UserDefaults.standard.string(forKey: "dataBaseURL") ?? ""
        let raw = stored.isEmpty ? defaultDataBaseURL : stored
        return URL(string: raw.hasSuffix("/") ? raw : raw + "/")!
    }
}

/// National targets for March 2027, from NHS England's Medium Term Planning
/// Framework 2026/27 to 2028/29. Update these when new planning guidance is published.
enum Targets {
    static let ae4h = 0.82           // A&E patients seen within 4 hours
    static let rtt18 = 0.70          // Waiting under 18 weeks (national; every trust at least 65%)
    static let cancerFDS = 0.80      // Told diagnosis outcome within 28 days
    static let cancer31 = 0.94       // Treatment within 31 days of decision to treat
    static let cancer62 = 0.80       // Treatment within 62 days of urgent referral
}
