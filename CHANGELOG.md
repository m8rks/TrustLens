# TrustLens changes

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
