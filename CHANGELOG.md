# Care Compass changes

## Name change (19 December 2026)

- The app is now called Care Compass on the home screen and inside the app. Folder, project, repository and bundle ID are unchanged.

## Version 4 (December 2026)

**Fixes**
- Each hospital now appears once, under the trust that runs it. Before, every trust that provides a service at a hospital (e.g. four at Blackpool Victoria) showed it as its own, and the host trust's entry could carry a department name such as "A & E Victoria Hospital". The host is chosen from the trust headquarters, the CQC "Hospital" registration, the <trust>01 site code and the number of site records.

**New**
- Hospital pages ("Services here"): what is provided at each site with CQC service ratings, phone, website, directions, the trust that runs it, and other trusts and companies providing services at the same address.
- Hospitals with an A&E show a red ambulance on the map and in search results.
- Care homes on the map, with their CQC rating, contacts and services.
- CQC ratings (overall and the five key questions) for trusts, hospitals, GP practices and care homes.
- Performance cards show the result, rank and a "better or worse than England" summary first; the definition, ranking and trend open from buttons.
- First-launch screen with the Simple or Expert choice; changeable in More, which explains what it changes.
- Feedback page: email (once an address is set in AppConfig.feedbackEmail) or public GitHub issues.
- Settings tab renamed More.

**Not possible with open data**
- Opening hours: only available through the NHS website's Service Search API, which needs a registered API key.
- Social media links: not published in any NHS dataset.
- Google reviews: need a paid Google API key and Google's terms don't allow storing them.

**Data files**
- `sites.json` entries gain `ae`, `guests`, `siteCodes` and `headquarters`.
- New `locations/<code>.json` for every hospital and care home.
- `orgs/<code>.json` gains `cqc`, `sites` (trusts) and `contact` (GP practices).
- `places.json` gains the kinds `ae` and `carehome`.

## Version 3 (December 2026)

**Fixes**
- Search box is always visible on the Find tab (the v2 one was hidden in the navigation bar on newer iOS).
- "Use my location" keeps trying for up to 20 seconds instead of giving up at once. In the Xcode Simulator, set a location first: Features > Location > Apple (or Custom Location).
- Waiting list "% within 18 weeks" was blank for every trust (the RTT file's own Total column is empty). It is now worked out from the weekly bands.

**New figures**
- Scans and tests (NHS England DM01): % waiting 6+ weeks with a ranking, waiting list, tests done, and the worst-waited tests.
- Hospital staff (NHS Digital workforce statistics): headcount, full-time equivalent, year-on-year change, trend, and the staff mix compared with England.
- GP practices (NHS Digital): registered patients, age profile, GPs, nurses, other clinical and admin staff, and patients per full-time GP ranked against every practice.

**New screens**
- Organisation pages are grouped into categories (A&E, Waiting lists, Cancer, Patients, Staff) with chips at the top.
- Map tab: hospitals, trust headquarters (mental health, community, ambulance and others), GP practices and pharmacies, each with its own icon and colour, filter chips, "show where I am", and a card linking to the figures.
- Notifications: Settings > Notifications > "Tell me when new figures arrive". Uses background app refresh, plus a "Send a test notification" button.

**Data files** (made by `pipeline/nhs_pipeline.py`)
- `orgs/<code>.json` gains `diag`, `diagTests`, `workforce`, `workforceLatest`, `orgType`, `benchmarkGroup` (trusts) and `gp` (GP practices).
- `benchmarks.json` gains `diag_pct6` and `gp_patients_per_gp`, and a `peers` field.
- New `places.json` for the map.
- Not yet included: bed numbers (KH03 is only published as Excel now).
