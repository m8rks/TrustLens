# Care Compass

> The app is called **Care Compass** (renamed from TrustLens in December 2026). The project folder, Xcode project, GitHub repository and data address keep the name TrustLens, so nothing needs moving.

An iPhone app that shows how an NHS organisation is performing, and the health of the area around it.

- **Find** a hospital or NHS trust by name, by postcode, or with your location (nearest hospitals with distances). GP practices can be searched by name.
- **Simple or Expert wording**: plain English with explanations, or NHS and social care terminology with technical definitions. Switch on any data screen or in Settings.
- **Rankings**: for each headline measure, the trust's position among all NHS trusts ("12th of 121"), a bar chart of every trust with this one highlighted, and whether higher or lower is better.
- **Trust page**: address, map, phone and website, then the latest month and a 13-month trend, compared with England and the March 2027 national targets, for:
  - **A&E**: % seen within 4 hours (all types and major A&E), attendances, 12-hour waits from decision to admit, emergency admissions
  - **Waiting list (RTT)**: % waiting under 18 weeks, list size, 52+ and 65+ week waits
  - **Cancer**: 28-day Faster Diagnosis Standard, 62-day and 31-day standards
- **Local area**: for the trust's postcode or any postcode you type: council, ICB, constituency, neighbourhood deprivation decile, and public health indicators against England (life expectancy, healthy life expectancy, under-75 mortality, smoking, obesity, child weight, physical activity, diabetes, depression, falls, infant mortality, deprivation score).
- Save organisations with the star. Data is cached, so the last figures still show offline.

## How it fits together

```
NHS England statistics pages ──► pipeline/nhs_pipeline.py ──► data/index.json
 (CSV and zip files, monthly)      (GitHub Actions, daily)      data/orgs/<ODS code>.json
ODS trust sites + postcodes.io ──►                         ──► data/benchmarks.json (every trust, per measure)
                                                                data/sites.json (hospital sites with positions)
                                                                        │
ODS API, postcodes.io, Fingertips ─────────── called directly ──► iOS app (SwiftUI + Swift Charts)
```

NHS England publishes its statistics as files, not an API, and the waiting list file covers every provider, commissioner and specialty in one large CSV each month. So a small Python job turns them into one tiny JSON file per organisation (a few KB), and the app downloads only the one it needs. The other three sources are proper JSON APIs, so the app calls them directly.

| Source | Used for | Access |
|---|---|---|
| [NHS England A&E Attendances and Emergency Admissions](https://www.england.nhs.uk/statistics/statistical-work-areas/ae-waiting-times-and-activity/) | A&E | Monthly CSV, via pipeline |
| [NHS England RTT Waiting Times](https://www.england.nhs.uk/statistics/statistical-work-areas/rtt-waiting-times/) | Waiting list | Monthly "Full CSV data file" zip, via pipeline |
| [NHS England Cancer Waiting Times](https://www.england.nhs.uk/statistics/statistical-work-areas/cancer-waiting-times/) | Cancer | Monthly "Combined CSV", via pipeline |
| [ODS ORD API](https://digital.nhs.uk/services/organisation-data-service/organisation-data-service-apis) | Search, address, contact | Open JSON API, no key |
| [postcodes.io](https://postcodes.io) | Postcode → council, ICB, map position, deprivation | Open JSON API, no key |
| [OHID Fingertips API](https://fingertips.phe.org.uk/api) | Local public health indicators | Open JSON API, no key |

All of this data is published under the Open Government Licence v3.0, which allows reuse in an app with attribution (the app shows it).

## Setting it up

**New to GitHub or Xcode? Follow [SETUP.md](SETUP.md) instead, which goes click by click.**

You need a Mac with Xcode 16 or later, and a GitHub account.

### 1. Host the data (once)

1. Create a GitHub repository (for example `trustlens`) and push this whole folder to it.
2. In the repository, open **Actions**, pick **Update NHS data**, and press **Run workflow**. It takes a few minutes: it downloads 13 months of each collection and commits a `data/` folder. After that it runs daily on its own and only commits when NHS England publishes something new.
3. Your data address is `https://raw.githubusercontent.com/<your-user>/trustlens/main/data/`.
   This only works if the repository is **public**. The data is public statistics, so that is usually fine. For a private repository, publish `data/` somewhere public instead (GitHub Pages, an S3 bucket, Cloudflare R2).

You can also run the pipeline on your Mac: `python3 pipeline/nhs_pipeline.py --out data` (Python 3.10+, no packages needed).

### 2. Build the app

```bash
brew install xcodegen
cd ios
xcodegen            # creates TrustLens.xcodeproj
open TrustLens.xcodeproj
```

1. In `TrustLens/AppConfig.swift`, set `defaultDataBaseURL` to your data address from step 1. (You can also paste it into the app's About tab.)
2. In Xcode, select the TrustLens target → **Signing & Capabilities** → choose your team, and change the bundle identifier from `com.example.trustlens` to your own.
3. Pick a simulator or your iPhone and press Run.

Without XcodeGen: create a new iOS App project in Xcode called TrustLens (SwiftUI, iOS 17), delete its generated `ContentView.swift` and `TrustLensApp.swift`, and drag the `ios/TrustLens` folder in.

## How the numbers are worked out

- **A&E 4 hours**: (all attendances − attendances over 4 hours) ÷ all attendances, across Type 1, Type 2 and other departments including booked appointments. This matches NHS England's headline measure. "Major A&E" uses Type 1 only.
- **RTT**: incomplete pathways (patients still waiting), all specialties, summed across commissioners. % under 18 weeks uses patients with a known clock start, as NHS England does. 52+ week waits include the over-104-week group.
- **Cancer**: provider-based figures, all cancers: FDS all routes, 62-day all routes, 31-day all stages. Recent months are provisional.
- **England comparison**: A&E and RTT England figures are totals of all providers in the file. Cancer uses NHS England's own England row.
- **Rankings** include NHS trusts only (3-character codes starting R or T) in the latest month, with small volumes left out so they don't distort the picture: A&E rankings need a type 1 department, RTT at least 1,000 people waiting, and cancer at least 20 patients for that standard. Rank 1 is best: highest for percentages met, lowest for long waits.
- **Long waits are shown as rates** for ranking (12-hour waits per 100 emergency admissions; 52-week waits as a share of the list), so big and small trusts compare fairly.
- **Hospital sites** come from ODS sites operated by each trust, filtered to names containing "hospital", "infirmary" or "urgent treatment centre". The filter isn't perfect, so the odd clinic may appear or a site may be missing. A trust with no matching site falls back to its headquarters address.
- **Local area arrows**: higher or lower than England by more than 3%, coloured by whether higher is better for that indicator. This is a simple comparison, not a significance test.
- **Targets** (in `AppConfig.swift`) are from NHS England's [Medium Term Planning Framework 2026/27 to 2028/29](https://www.england.nhs.uk/long-read/medium-term-planning-framework-delivering-change-together-2026-27-to-2028-29/): A&E 82%, RTT 70% nationally (at least 65% for every trust), cancer FDS 80%, 62-day 80%, 31-day 94%, all by March 2027.

## Tests

```bash
cd pipeline && python3 -m unittest discover -s tests
```

The tests use the real column headers of each NHS England file (checked against the December 2026 releases) and run the whole build with the downloads swapped out.

## Things to know

- **Not checked in Xcode yet.** The Swift code was written without a Mac, so expect to fix a small compile error or two on the first build.
- **The pipeline has not been run against the live files end to end** from where it was written. Its link discovery and parsers were checked against the real pages and file headers, so the first Actions run is the real test: if it fails, the log will say which file.
- NHS England changes file layouts now and then (for example when standards change). If a collection stops updating, check the parser for that file.
- The ODS ORD API is due to be retired in favour of NHS England's FHIR R4 API, currently planned for September 2027.
- Don't use NHS logos or call the app "NHS ..." if you publish it: the NHS identity rules don't allow it for independent apps.

## Ideas for later

Ambulance response times (Ambulance Quality Indicators, by ambulance trust), diagnostics waits (DM01), bed occupancy, CQC ratings (needs a free CQC API key), GP appointment data, a home screen widget for a saved trust, and comparison with peer trusts.
