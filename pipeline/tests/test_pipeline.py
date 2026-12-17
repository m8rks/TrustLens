"""Tests for nhs_pipeline using fixtures copied from the real NHS England files
(headers verbatim, rows trimmed). Run: python3 -m unittest discover -s tests"""
import io
import sys
import unittest
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import nhs_pipeline as p  # noqa: E402

AE_CSV = """Period,Org Code,Parent Org,Org name,A&E attendances Type 1,A&E attendances Type 2,A&E attendances Other A&E Department,A&E attendances Booked Appointments Type 1,A&E attendances Booked Appointments Type 2,A&E attendances Booked Appointments Other Department,Attendances over 4hrs Type 1,Attendances over 4hrs Type 2,Attendances over 4hrs Other Department,Attendances over 4hrs Booked Appointments Type 1,Attendances over 4hrs Booked Appointments Type 2,Attendances over 4hrs Booked Appointments Other Department,Patients who have waited 4-12 hs from DTA to admission,Patients who have waited 12+ hrs from DTA to admission,Emergency admissions via A&E - Type 1,Emergency admissions via A&E - Type 2,Emergency admissions via A&E - Other A&E department,Other emergency admissions
MSitAE-NOVEMBER-2026,AAH,NHS ENGLAND SOUTH WEST,TETBURY HOSPITAL TRUST LTD,0,0,660,0,0,0,0,0,1,0,0,0,0,0,0,0,0,0
MSitAE-NOVEMBER-2026,RRK,NHS ENGLAND MIDLANDS,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,20000,0,5000,100,0,0,8000,0,200,20,0,0,1500,900,6000,0,0,3000
"""

CANCER_CSV = """Basis,Org_Code,Parent_Org,Org_Name,Standard_or_Item,Cancer_Type,Referral_Route_or_Stage,Treatment_Modality,Total,Within,After,Performance,Within_14_days,In_15_to_28_days,In_29_to_42_days,In_43_to_62_days,After_62_days,Within_31_days,In_32_to_38_days,In_39_to_48_days,In_49_to_62_days,In_63_to_76_days,In_77_to_90_days,In_91_to_104_days,After_104_days,In_15_to_16_days,In_17_to_21_days,In_22_to_28_days,After_28_days
Provider,Total,England,Total,FDS,ALL CANCERS,ALL ROUTES,,296250,231650,64600,0.78194,132253,99397,33163,18781,12656,0,0,0,0,0,0,0,0,0,0,0,0
Provider,RRK,Midlands,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,FDS,ALL CANCERS,ALL ROUTES,,4060,3408,652,0.839408,2585,823,324,182,146,0,0,0,0,0,0,0,0,0,0,0,0
Provider,RRK,Midlands,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,FDS,Suspected breast cancer,ALL ROUTES,,1128,1076,52,0.9539,1002,74,34,7,11,0,0,0,0,0,0,0,0,0,0,0,0
Provider,RRK,Midlands,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,31D,ALL CANCERS,ALL STAGES,,468,378,90,0.807692,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
Provider,RRK,Midlands,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,31D,ALL CANCERS,First Treatment,,158,153,5,0.968354,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
Provider,RRK,Midlands,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,62D,ALL CANCERS,ALL ROUTES,,298.5,223,75.5,0.747068,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
Provider,RRK,Midlands,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,62D,ALL CANCERS,Urgent Suspected Cancer,,283.5,150,133.5,0.5291,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0
"""


def rtt_csv() -> str:
    bins = [f"Gt {i:02d} To {i+1:02d} Weeks SUM 1" for i in range(0, 104)]
    header = ("Period,Provider Parent Org Code,Provider Parent Name,Provider Org Code,Provider Org Name,"
              "Commissioner Parent Org Code,Commissioner Parent Name,Commissioner Org Code,Commissioner Org Name,"
              "RTT Part Type,RTT Part Description,Treatment Function Code,Treatment Function Name,"
              + ",".join(bins) + ",Gt 104 Weeks SUM 1,Total,Patients with unknown clock start date,Total All")
    def row(comm, part, tf, values, unknown=0):
        vals = [0] * 105
        for idx, v in values.items():
            vals[idx] = v
        total = sum(vals)
        return (f"RTT-October-2026,Q1,PARENT,RRK,UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST,"
                f"C1,CP,{comm},COMM,{part},desc,{tf},tfname," + ",".join(map(str, vals)) + f",{total},{unknown},{total+unknown}")
    rows = [
        # two commissioners, incomplete, all specialties
        row("06Q", "Part_2", "C_999", {0: 10, 17: 5, 18: 4, 52: 3, 70: 2, 104: 1}, unknown=7),
        row("15E", "Part_2", "C_999", {5: 20, 60: 1}),
        # ignored: a specialty row, and admitted completed pathways
        row("06Q", "Part_2", "C_130", {0: 999}),
        row("06Q", "Part_1A", "C_999", {0: 999}),
        row("06Q", "Part_2A", "C_999", {0: 999}),
    ]
    return header + "\n" + "\n".join(rows) + "\n"


HUB_HTML = """<a href="https://www.england.nhs.uk/statistics/statistical-work-areas/ae-waiting-times-and-activity/ae-attendances-and-emergency-admissions-2026-27/">A&amp;E 2026-27</a>
<a href="https://www.england.nhs.uk/statistics/statistical-work-areas/ae-waiting-times-and-activity/ae-attendances-and-emergency-admissions-2025-26/">A&amp;E 2025-26</a>
<a href="https://www.england.nhs.uk/statistics/statistical-work-areas/ae-waiting-times-and-activity/ae-attendances-and-emergency-admissions-2024-25/">A&amp;E 2024-25</a>
<a href="https://www.england.nhs.uk/statistics/statistical-work-areas/ae-waiting-times-and-activity/data-quality/">Data Quality</a>"""

AE_YEAR_HTML = """
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/12/November-26-AE-by-provider-Lx3n7.xls">Monthly A&amp;E November 2026 (XLS, 421KB)</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/12/November-2026-CSV-Y76asW.csv">Monthly A&amp;E November 2026 (CSV, 28KB)</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/11/August-2026-Revised-12.11.26-CSV-28KB-Pq49Sq.csv">Monthly A&amp;E August 2026 (Revised 12.11.26) (CSV 28KB)</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/09/August-2026-CSV-old.csv">Monthly A&amp;E August 2026 (CSV, 28KB)</a>
"""

CANCER_YEAR_HTML = """
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/12/October-2026-Monthly-Combined-CSV-Provisional.csv">October 2026 Monthly Combined CSV Provisional</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/12/October-2026-Monthly-Combined-Workbook-Provisional-1.xlsx">October 2026 Monthly Combined Workbook Provisional</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/06/April-2026-Monthly-Combined-CSV-Provisional-New-ICB-Structure.csv">April 2026 Monthly Combined CSV Provisional New ICB Structure</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/07/April-2026-Monthly-Combined-CSV-Provisional-Old-ICB-Structure.csv">April 2026 Monthly Combined CSV Provisional</a>
"""

RTT_YEAR_HTML = """
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/12/Full-CSV-data-file-Oct26-ZIP-4M-OxlPCI.zip">Full CSV data file Oct26 (ZIP, 3M)</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/12/Incomplete-Provider-Oct26-XLSX-9M-OxlPCI.xlsx">Incomplete Provider Oct26 (XLSX, 9M)</a>
<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/11/Full-CSV-data-file-Sep26-ZIP-4M-x.zip">Full CSV data file Sep26 (ZIP, 3M)</a>
"""


class Discovery(unittest.TestCase):
    def test_year_pages_newest_first(self):
        pages = p.year_pages("ae", HUB_HTML)
        self.assertEqual(len(pages), 2)
        self.assertTrue(pages[0].endswith("2026-27/"))
        self.assertTrue(pages[1].endswith("2025-26/"))

    def test_ae_prefers_revised_csv(self):
        files = p.ae_files(p.links_on(AE_YEAR_HTML))
        self.assertEqual([f.month for f in files], ["2026-11", "2026-08"])
        self.assertIn("Revised", files[1].url)

    def test_cancer_csv_only_and_new_icb(self):
        files = p.cancer_files(p.links_on(CANCER_YEAR_HTML))
        self.assertEqual([f.month for f in files], ["2026-10", "2026-04"])
        self.assertIn("New-ICB", files[1].url)
        self.assertTrue(all(f.url.endswith(".csv") for f in files))

    def test_rtt_zip(self):
        files = p.rtt_files(p.links_on(RTT_YEAR_HTML))
        self.assertEqual([f.month for f in files], ["2026-10", "2026-09"])

    def test_month_from_text(self):
        self.assertEqual(p.month_from_text("Full CSV data file Sept26"), "2026-09")
        self.assertEqual(p.month_from_text("NOVEMBER 2026"), "2026-11")
        self.assertIsNone(p.month_from_text("Data Quality"))


class Parsers(unittest.TestCase):
    def test_ae(self):
        month, rows = p.parse_ae(AE_CSV)
        self.assertEqual(month, "2026-11")
        r = rows["RRK"]
        self.assertEqual(r["attendances"], 25100)
        self.assertEqual(r["over4h"], 8220)
        self.assertAlmostEqual(r["pct4h"], round((25100 - 8220) / 25100, 4))
        self.assertEqual(r["type1Attendances"], 20100)
        self.assertAlmostEqual(r["type1Pct4h"], round((20100 - 8020) / 20100, 4))
        self.assertEqual(r["dta12h"], 900)
        self.assertEqual(r["emergencyAdmissions"], 9000)
        eng = p.ae_england(rows)
        self.assertEqual(eng["attendances"], 25760)

    def test_cancer(self):
        rows = p.parse_cancer(CANCER_CSV)
        self.assertEqual(rows["RRK"]["fds"]["total"], 4060)
        self.assertAlmostEqual(rows["RRK"]["fds"]["pct"], 0.8394)
        self.assertAlmostEqual(rows["RRK"]["d31"]["pct"], 0.8077)
        self.assertAlmostEqual(rows["RRK"]["d62"]["pct"], 0.7471)
        self.assertIn("ENGLAND", rows)

    def test_rtt(self):
        data = io.BytesIO()
        with zipfile.ZipFile(data, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("20261031-RTT-October-2026-full-extract.csv", rtt_csv())
        month, rows = p.parse_rtt_zip(data.getvalue())
        self.assertEqual(month, "2026-10")
        r = rows["RRK"]
        # known = 10+5+4+3+2+1 + 20+1 = 46 ; unknown 7 -> waiting 53
        self.assertEqual(r["waiting"], 53)
        self.assertEqual(r["within18"], 35)            # bins 0,17 (upper<=18) and 5
        self.assertAlmostEqual(r["pct18"], round(35 / 46, 4))
        self.assertEqual(r["over52"], 3 + 2 + 1 + 1)   # bins 52,70,60 and >104
        self.assertEqual(r["over65"], 2 + 1)           # bins 70 and >104
        self.assertEqual(r["over78"], 1)
        self.assertEqual(rows["ENGLAND"]["waiting"], 53)


class Benchmarks(unittest.TestCase):
    def test_sorted_best_first_and_filtered(self):
        orgs = {
            "RAA": {"name": "A", "ae": [{"month": "2026-11", "pct4h": 0.70, "type1Attendances": 900, "dta12h": 10, "emergencyAdmissions": 1000}]},
            "RBB": {"name": "B", "ae": [{"month": "2026-11", "pct4h": 0.80, "type1Attendances": 900, "dta12h": 50, "emergencyAdmissions": 1000}]},
            "RCC": {"name": "Old month", "ae": [{"month": "2026-10", "pct4h": 0.99, "type1Attendances": 900, "dta12h": 0, "emergencyAdmissions": 1000}]},
            "NNF09": {"name": "Walk-in", "ae": [{"month": "2026-11", "pct4h": 1.0, "type1Attendances": 0, "dta12h": 0, "emergencyAdmissions": 0}]},
            "ENGLAND": {"name": "England", "ae": [{"month": "2026-11", "pct4h": 0.75, "type1Attendances": 1, "dta12h": 60, "emergencyAdmissions": 2000}]},
        }
        b = p.build_benchmarks(orgs)
        self.assertEqual([r["code"] for r in b["ae_pct4h"]["values"]], ["RBB", "RAA"])
        self.assertEqual(b["ae_pct4h"]["england"], 0.75)
        self.assertEqual([r["code"] for r in b["ae_dta12h_rate"]["values"]], ["RAA", "RBB"])  # lower is better
        self.assertNotIn("rtt_pct18", b)


class Sites(unittest.TestCase):
    def test_select_sites(self):
        rows = [  # real names from ODS (Dec 2026)
            {"OrgId": "A0T6V", "Name": "FAIRFIELD GEN HOSPITAL", "Status": "Active", "PostCode": "BL9 7TD"},
            {"OrgId": "A4C2G", "Name": "ROCHDALE INFIRMARY OPD", "Status": "Active", "PostCode": "OL12 0NB"},
            {"OrgId": "D1N9M", "Name": "ROCHDALE INFIRMARY ELECTIVE SURGICAL HUB", "Status": "Active", "PostCode": "OL12 0NB"},
            {"OrgId": "RM301", "Name": "ROCHDALE INFIRMARY", "Status": "Active", "PostCode": "OL12 0NB"},
            {"OrgId": "A2A6Y", "Name": "INDUSTRIAL ZONE FORMER YARDLEY GREEN HOSPITAL", "Status": "Active", "PostCode": "B9 5PX"},
            {"OrgId": "J1C6V", "Name": "QUEEN ELIZABETH HOSPITAL - COVID LOCAL VACCINATION SERVICE", "Status": "Active", "PostCode": "B15 2TH"},
            {"OrgId": "E4K6T", "Name": "SPIRE PARKWAY HOSPITAL", "Status": "Active", "PostCode": "B91 2PP"},
            {"OrgId": "RM399", "Name": "OLD HOSPITAL", "Status": "Inactive", "PostCode": "X1 1XX"},
        ]
        got = p.select_sites("RM3", rows, "M6 8HD", "NORTHERN CARE ALLIANCE")
        self.assertEqual(sorted(s["code"] for s in got), ["A0T6V", "RM301"])
        self.assertTrue(all(s["trust"] == "RM3" for s in got))

    def test_falls_back_to_headquarters(self):
        got = p.select_sites("RBB", [], "B1 1AA", "A TRUST")
        self.assertEqual(got, [{"code": "RBB", "name": "A TRUST", "trust": "RBB", "postcode": "B1 1AA"}])


class Build(unittest.TestCase):
    def test_build_end_to_end(self):
        import json, tempfile
        zbuf = io.BytesIO()
        with zipfile.ZipFile(zbuf, "w", zipfile.ZIP_DEFLATED) as zf:
            zf.writestr("x.csv", rtt_csv())
        files = {
            "ae": [p.DataFile("2026-11", "u-ae", "Monthly A&E November 2026 (CSV)")],
            "cancer": [p.DataFile("2026-10", "u-ca", "October 2026 Monthly Combined CSV Provisional")],
            "rtt": [p.DataFile("2026-10", "u-rtt", "Full CSV data file Oct26")],
        }
        blobs = {"u-ae": AE_CSV.encode(), "u-ca": CANCER_CSV.encode(), "u-rtt": zbuf.getvalue()}
        orig = (p.discover, p.fetch)
        orig_sites = p.build_sites
        p.build_sites = lambda orgs, log=None: [{"code": "RRK02", "name": "QE", "trust": "RRK", "postcode": "B15 2GW", "lat": 52.45, "lon": -1.94}]
        p.discover = lambda kind, months, log=None: files[kind]
        p.fetch = lambda url: blobs[url]
        try:
            with tempfile.TemporaryDirectory() as d:
                out = Path(d)
                p.build(13, out, log=lambda *_: None)
                rrk = json.loads((out / "orgs" / "RRK.json").read_text())
                self.assertEqual(rrk["ae"][0]["month"], "2026-11")
                self.assertTrue(rrk["cancer"][0]["provisional"])
                self.assertEqual(rrk["rtt"][0]["over52"], 7)
                eng = json.loads((out / "orgs" / "ENGLAND.json").read_text())
                self.assertEqual(eng["name"], "England")
                self.assertEqual({"ae", "cancer", "rtt"}, {k for k in ("ae", "cancer", "rtt") if eng[k]})
                self.assertEqual(json.loads((out / "sites.json").read_text())[0]["trust"], "RRK")
                bench = json.loads((out / "benchmarks.json").read_text())
                self.assertEqual([r["code"] for r in bench["ae_pct4h"]["values"]], ["RRK"])   # AAH: not a trust code
                self.assertEqual(bench["rtt_pct18"]["values"], [])                            # RRK list < 1000
                self.assertAlmostEqual(bench["cancer_d62"]["values"][0]["value"], 0.7471)
                self.assertFalse(bench["rtt_over52_share"]["higherIsBetter"])
                idx1 = (out / "index.json").read_text()
                p.build(13, out, log=lambda *_: None)   # unchanged data -> index untouched
                self.assertEqual(idx1, (out / "index.json").read_text())
        finally:
            p.discover, p.fetch = orig
            p.build_sites = orig_sites


if __name__ == "__main__":
    unittest.main()
