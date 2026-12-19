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
                f"C1,CP,{comm},COMM,{part},desc,{tf},tfname," + ",".join(map(str, vals)) + f",,{unknown},{total+unknown}")  # "Total" blank, as in real extracts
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


def diag_csv() -> str:
    bins = [f"{i:02d} < {i+1:02d} {'Week' if i == 0 else 'Weeks'}" for i in range(13)] + ["13+ Weeks"]
    header = ('"Period","Provider Parent Org Code","Provider Parent Name","Provider Org Code","Provider Org Name",'
              '"Commissioner Parent Org Code","Commissioner Parent Name","Commissioner Org Code","Commissioner Org Name",'
              '"Diagnostic Tests Sort Order","Diagnostic Tests",' + ",".join(f'"{b}"' for b in bins)
              + ',"Total WL","Waiting List Activity","Planned Activity","Unscheduled Activity","Total Activity"')
    def row(comm, test, values, activity):
        vals = [0] * 14
        for i, v in values.items():
            vals[i] = v
        cells = ["DM01-OCTOBER-2026", "Q1", "P", "RRK", "UNIVERSITY HOSPITALS BIRMINGHAM NHS FOUNDATION TRUST",
                 "Q1", "P", comm, "C", "1", test] + [str(v) for v in vals] + [str(sum(vals)), "0", "0", "0", str(activity)]
        return ",".join(f'"{c}"' for c in cells)
    rows = [row("06Q", "MRI", {0: 50, 6: 5, 13: 5}, 100), row("06Q", "TOTAL", {0: 80, 5: 10, 6: 5, 13: 5}, 300),
            row("15E", "TOTAL", {1: 18, 7: 2}, 50)]
    return header + "\n" + "\n".join(rows) + "\n"


WORKFORCE_CSV = """\ufeffDATA_MONTH,DATA_LEVEL,NHSE_REGION_CODE,NHSE_REGION_NAME,ICS_CODE,ICS_NAME,ORG_CODE,ORG_NAME,CLUSTER_GROUP,BENCHMARK_GROUP,MAIN_STAFF_GROUP,STAFF_GROUP_1,FTE,HEADCOUNT
2026-08-31,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,All staff groups,All staff groups,22000,23700
2026-09-30,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,All staff groups,All staff groups,22234.72745,23898
2026-09-30,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,Professionally qualified clinical staff,All staff groups,13379.43071,14463
2026-09-30,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,Professionally qualified clinical staff,HCHS doctors (All grades),4000,4300
2026-09-30,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,Professionally qualified clinical staff,Consultant,1500,1600
2026-09-30,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,Professionally qualified clinical staff,Nurses &amp; health visitors,7000,7500
2026-09-30,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,Support to clinical staff,All staff groups,5000,5300
2026-09-30,Organisation,Y56,London,QKK,South East London,RJ1,Guy's and St Thomas' NHS Foundation Trust,Acute,Acute - Teaching,NHS infrastructure support,All staff groups,3800,4100
2026-09-30,NHS England region,Y56,London,,,Y56,London,N/A,N/A,All staff groups,All staff groups,200000,210000
2026-09-30,National,,,,,,England,N/A,N/A,All staff groups,All staff groups,1400000,1500000
2025-09-30,Organisation,,,,,5LA,Old PCT,PCT,Primary Care Trust,All staff groups,All staff groups,10,10
"""

GPW_HEADER = ("PRAC_CODE,PRAC_NAME,PCN_CODE,PCN_NAME,SUB_ICB_CODE,SUB_ICB_NAME,ICB_CODE,ICB_NAME,REGION_CODE,REGION_NAME,"
              "TOTAL_PATIENTS,TOTAL_MALE,TOTAL_FEMALE,TOTAL_UNKNOWN_GENDER,"
              + ",".join(f"{s}_PATIENTS_{b}" for s in ("MALE", "FEMALE") for b in p.GP_AGE_BANDS)
              + ",GP_SOURCE,NURSE_SOURCE,DPC_SOURCE,ADMIN_SOURCE,TOTAL_GP_HC,TOTAL_GP_FTE,TOTAL_NURSES_HC,TOTAL_NURSES_FTE,"
              "TOTAL_DPC_HC,TOTAL_DPC_FTE,TOTAL_ADMIN_HC,TOTAL_ADMIN_FTE")
GPW_CSV = "\ufeff" + GPW_HEADER + "\n" + "\n".join([
    "A81001,THE DENSHAM SURGERY,U1,STOCKTON PCN,16C,S,QHM,NHS North East ICB,Y63,NE,3645,1807,1838,0,"
    + ",".join(["100"] * 14) + ",Fully provided,Fully provided,Fully provided,Fully provided,4,2.5,4,1,2,1.5,6,5",
    "A81002,QUEENS PARK MEDICAL CENTRE,U2,NORTH STOCKTON PCN,16C,S,QHM,NHS North East ICB,Y63,NE,18303,9014,9289,0,"
    + ",".join(["1000"] * 14) + ",Fully provided,Fully provided,Fully provided,Fully provided,12,9,6,5,8,7,20,18",
]) + "\n"

GP_PATIENTS_CSV = """PUBLICATION,EXTRACT_DATE,TYPE,SUB_ICB_LOCATION_CODE,ONS_SUB_ICB_LOCATION_CODE,CODE,POSTCODE,SEX,AGE,NUMBER_OF_PATIENTS
GP_PRAC_PAT_LIST,2026-12-01,GP,16C,E38000247,A81001,TS18 1HU,ALL,ALL,3650
GP_PRAC_PAT_LIST,2026-12-01,GP,16C,E38000247,A81002,TS18 2AW,ALL,ALL,18310
"""

ODS_ETR = """"RJ1","GUY'S AND ST THOMAS' NHS FOUNDATION TRUST","Y56","QKK","GUY'S HOSPITAL","","","LONDON","","SE1 9RT","19930401","","ACTIVE"
"RX9","EAST MIDLANDS AMBULANCE SERVICE NHS TRUST","Y60","QJ2","1 HORIZON PLACE","","","NOTTINGHAM","","NG8 6PY","19990401","","ACTIVE"
"RXX","CLOSED TRUST","Y60","QJ2","","","","","","NG1 1AA","19990401","20200331","INACTIVE"
"""

WF_YEAR_HTML = """<a href="/data-and-information/publications/statistical/nhs-workforce-statistics/october-2026">October 2026</a>
<a href="/data-and-information/publications/statistical/nhs-workforce-statistics/september-2026">September 2026</a>
<a href="/data-and-information/publications/statistical/other-series/june-2026">x</a>"""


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


CQC_DIRECTORY_CSV = """CQC care directory
,
This data was produced on 16 December 2026,
,
Name,Also known as,Address,Postcode,Phone number,Service's website (if available),Service types,Date of latest check,Specialisms/services,Provider name,Local authority,Region,Location URL,CQC Location ID (for office use only),CQC Provider ID (for office use only)
Blackpool Victoria Hospital,,"Whinney Heys Road,Blackpool",FY3 8NR,1253655520,https://www.bfwh.nhs.uk,Hospital|Blood and transplant service|Diagnosis/screening,28/Aug/2026 - 00:00,Services for everyone,Blackpool Teaching Hospitals NHS Foundation Trust,Blackpool,North West,https://www.cqc.org.uk/location/RXL01,RXL01,RXL
Blackpool Victoria Hospital,,"Whinney Heys Road,Blackpool",FY3 8NR,1253300000,,Doctors/GPs,,Services for everyone,Lancashire Teaching Hospitals NHS Foundation Trust,Blackpool,North West,https://www.cqc.org.uk/location/RXN08,RXN08,RXN
Urgent Care Centre Blackpool,,"Blackpool Victoria Hospital,Whinney Heys Road",FY3 8NR,3001231144,,Doctors/GPs|Urgent care centres,10/Jul/2019,Services for everyone,FCMS (NW) Limited,Blackpool,North West,https://www.cqc.org.uk/location/1-351801300,1-351801300,1-199791135
Sea View Care Home,,"1 Promenade,Blackpool",FY1 1AA,1253111111,www.seaview.example,Residential homes,01/Jan/2026,Dementia|Caring for adults over 65 yrs,Sea View Ltd,Blackpool,North West,https://www.cqc.org.uk/location/1-555,1-555,1-556
"""

BLACKPOOL_RECORDS = [   # ODS RE6 site records at FY3 8NR (Dec 2026), plus one elsewhere
    {"code": "RXL01", "name": "BLACKPOOL VICTORIA HOSPITAL", "trust": "RXL", "postcode": "FY3 8NR"},
    {"code": "O4I6D", "name": "A & E VICTORIA HOSPITAL", "trust": "RXL", "postcode": "FY3 8NR"},
    {"code": "RXLA2", "name": "SURGICAL ADMISSIONS UNIT", "trust": "RXL", "postcode": "FY3 8NR"},
    {"code": "R0A84", "name": "BLACKPOOL VICTORIA HOSPITAL", "trust": "R0A", "postcode": "FY3 8NR"},
    {"code": "RW5GJ", "name": "BLACKPOOL VICTORIA HOSPITAL", "trust": "RW5", "postcode": "FY3 8NR"},
    {"code": "RXN08", "name": "BLACKPOOL VICTORIA HOSPITAL", "trust": "RXN", "postcode": "FY3 8NR"},
    {"code": "RXL07", "name": "CLIFTON HOSPITAL", "trust": "RXL", "postcode": "FY8 1PB"},
    {"code": "R0A02", "name": "MANCHESTER ROYAL INFIRMARY", "trust": "R0A", "postcode": "M13 9WL"},
]
BLACKPOOL_HQ = {"RXL": "FY3 8NR", "R0A": "M13 9WL", "RW5": "PR5 6AW", "RXN": "PR2 9HT", "RYY": "ME1 1AA"}


def tiny_ods(sheets: dict) -> bytes:
    """A minimal OpenDocument spreadsheet: {sheet name: [rows of strings]}."""
    t = "urn:oasis:names:tc:opendocument:xmlns:table:1.0"
    x = "urn:oasis:names:tc:opendocument:xmlns:text:1.0"
    from xml.sax.saxutils import escape
    body = ""
    for name, rows in sheets.items():
        body += f'<table:table table:name="{name}">'
        for row in rows:
            body += "<table:table-row>" + "".join(
                f"<table:table-cell><text:p>{escape(v)}</text:p></table:table-cell>" for v in row)
            body += '<table:table-cell table:number-columns-repeated="1000"/></table:table-row>'
        body += "</table:table>"
    xml = (f'<office:document-content xmlns:office="urn:oasis:names:tc:opendocument:xmlns:office:1.0" '
           f'xmlns:table="{t}" xmlns:text="{x}"><office:body><office:spreadsheet>{body}'
           f"</office:spreadsheet></office:body></office:document-content>")
    b = io.BytesIO()
    with zipfile.ZipFile(b, "w") as zf:
        zf.writestr("mimetype", "application/vnd.oasis.opendocument.spreadsheet")
        zf.writestr("content.xml", xml)
    return b.getvalue()


LOC_HEADER = ["Location ID", "Location ODS Code", "Location Name", "Care Home?", "Location Type",
              "Location Primary Inspection Category", "Location Street Address", "Location Address Line 2",
              "Location City", "Location Post Code", "Location Local Authority", "Location Region",
              "Location NHS Region", "Location ONSPD CCG Code", "Location ONSPD CCG", "Location Commissioning CCG Code",
              "Location Commissioning CCG Name", "Service / Population Group", "Domain", "Latest Rating",
              "Publication Date", "Report Type", "Inherited Rating (Y/N)", "URL", "Provider ID", "Provider Name",
              "Brand ID", "Brand Name"]
PROV_HEADER = ["Provider ID", "Provider ODS Code", "Provider Name", "Provider Type", "Provider Primary Inspection Category",
               "Provider Street Address", "Provider Address Line 2", "Provider City", "Provider Post Code",
               "Provider Local Authority", "Provider Region", "Provider NHS Region", "Service / Population Group",
               "Domain", "Latest Rating", "Publication Date", "Report Type", "Inherited Rating (Y/N)", "URL",
               "Brand ID", "Brand Name"]


def loc_row(loc, ods, name, pc, group, domain, rating, date, prov="RXL"):
    r = dict.fromkeys(LOC_HEADER, "")
    r.update({"Location ID": loc, "Location ODS Code": ods, "Location Name": name, "Location Post Code": pc,
              "Service / Population Group": group, "Domain": domain, "Latest Rating": rating,
              "Publication Date": date, "URL": f"https://www.cqc.org.uk/location/{loc}", "Provider ID": prov})
    return [r[h] for h in LOC_HEADER]


def prov_row(prov, ods, name, group, domain, rating, date):
    r = dict.fromkeys(PROV_HEADER, "")
    r.update({"Provider ID": prov, "Provider ODS Code": ods, "Provider Name": name, "Service / Population Group": group,
              "Domain": domain, "Latest Rating": rating, "Publication Date": date})
    return [r[h] for h in PROV_HEADER]


RATINGS_ODS = tiny_ods({
    "README": [["About this file"]],
    "Locations": [LOC_HEADER,
                  loc_row("RXL01", "RXL01", "Blackpool Victoria Hospital", "FY3 8NR", "Overall", "Overall", "Requires improvement", "28/08/2026"),
                  loc_row("RXL01", "RXL01", "Blackpool Victoria Hospital", "FY3 8NR", "Overall", "Responsive", "Inadequate", "28/08/2026"),
                  loc_row("RXL01", "RXL01", "Blackpool Victoria Hospital", "FY3 8NR", "Urgent and emergency services", "Overall", "Requires improvement", "28/08/2026"),
                  loc_row("RXL01", "RXL01", "Blackpool Victoria Hospital", "FY3 8NR", "Medical care", "Overall", "Good", "29/06/2026"),
                  loc_row("1-901", "A81002", "Queens Park Medical Centre", "TS18 2AW", "Overall", "Overall", "Good", "01/02/2025", prov="1-902"),
                  loc_row("1-555", "", "Sea View Care Home", "FY1 1AA", "Overall", "Overall", "Outstanding", "05/05/2025", prov="1-556")],
    "Providers": [PROV_HEADER,
                  prov_row("RXL", "RXL", "Blackpool Teaching Hospitals NHS Foundation Trust", "Overall", "Overall", "Requires improvement", "19/01/2022"),
                  prov_row("RXL", "RXL", "Blackpool Teaching Hospitals NHS Foundation Trust", "Overall", "Safe", "Requires improvement", "19/01/2022")],
})

CQC_PAGE_HTML = """<a href="/system/files/2026-12/16_December_2026_CQC_directory.csv">CQC care directory - csv</a>
<a href="/system/files/2026-12/16_December_2026_CQC_directory.zip">CQC care directory - zip</a>
<a href="https://www.cqc.org.uk/system/files/2026-12/01_December_2026_Latest_ratings.ods">Care directory with ratings</a>"""


class Sites(unittest.TestCase):
    def test_blackpool_victoria_is_one_hospital_run_by_blackpool(self):
        cqc_dir = p.parse_cqc_directory(CQC_DIRECTORY_CSV)
        got = p.group_sites(BLACKPOOL_RECORDS, BLACKPOOL_HQ, {"RYY": "KENT COMMUNITY"}, cqc_dir, {}, ae_trusts={"RXL"})
        bv = [s for s in got if s["postcode"] == "FY3 8NR"]
        self.assertEqual(len(bv), 1)
        self.assertEqual(bv[0]["trust"], "RXL")
        self.assertEqual(bv[0]["code"], "RXL01")
        self.assertEqual(bv[0]["name"], "BLACKPOOL VICTORIA HOSPITAL")
        self.assertEqual(bv[0]["guests"], ["R0A", "RW5", "RXN"])
        self.assertTrue(bv[0]["ae"])                                   # "A & E VICTORIA HOSPITAL" sub-site
        clifton = next(s for s in got if s["code"] == "RXL07")
        self.assertFalse(clifton["ae"])
        hq = next(s for s in got if s["trust"] == "RYY")             # runs no hospital: headquarters only
        self.assertTrue(hq["headquarters"])
        self.assertIn("RW5", {s["trust"] for s in got})               # RW5 isn't a host: falls back to its HQ

    def test_host_without_cqc_uses_hq_and_plain_name(self):
        got = p.group_sites(BLACKPOOL_RECORDS, BLACKPOOL_HQ, {}, {}, {}, ae_trusts=set())
        bv = next(s for s in got if s["postcode"] == "FY3 8NR")
        self.assertEqual((bv["trust"], bv["code"]), ("RXL", "RXL01"))   # not "A & E VICTORIA HOSPITAL"
        self.assertFalse(bv["ae"])                                       # no type 1 A&E data

    def test_cqc_files(self):
        d = p.parse_cqc_directory(CQC_DIRECTORY_CSV)
        self.assertEqual(d["RXL01"]["phone"], "01253655520")
        self.assertEqual(d["1-555"]["website"], "https://www.seaview.example")
        self.assertEqual(d["RXL01"]["serviceTypes"][0], "Hospital")
        locs, provs = p.parse_cqc_ratings(p.ods_rows(RATINGS_ODS, {"Locations", "Providers"}))
        r = locs["RXL01"]
        self.assertEqual((r["rating"], r["date"]), ("Requires improvement", "2026-08-28"))
        self.assertEqual(r["domains"], {"Responsive": "Inadequate"})
        self.assertEqual(r["services"]["Medical care"]["rating"], "Good")
        self.assertEqual(provs["RXL"]["rating"], "Requires improvement")
        self.assertEqual(p.cqc_links(CQC_PAGE_HTML)["ratings"],
                         "https://www.cqc.org.uk/system/files/2026-12/01_December_2026_Latest_ratings.ods")

    def test_location_files(self):
        d = p.parse_cqc_directory(CQC_DIRECTORY_CSV)
        locs, provs = p.parse_cqc_ratings(p.ods_rows(RATINGS_ODS, {"Locations", "Providers"}))
        cqc = p.CQC(d, locs, provs)
        sites = p.group_sites(BLACKPOOL_RECORDS, BLACKPOOL_HQ, {}, d, locs, ae_trusts={"RXL"})
        files = p.location_files(sites, cqc, {"RXL": "BLACKPOOL TEACHING", "R0A": "MANCHESTER UNIVERSITY", "RW5": "L&SC"})
        bv = files["RXL01"]
        self.assertEqual(bv["kind"], "ae")
        self.assertEqual(bv["phone"], "01253655520")
        self.assertEqual(bv["cqc"]["rating"], "Requires improvement")
        self.assertEqual([s["service"] for s in bv["cqc"]["services"]], ["Medical care", "Urgent and emergency services"])
        providers = [h["provider"] for h in bv["here"]]
        self.assertIn("FCMS (NW) Limited", providers)                  # independent provider at the same address
        self.assertIn("Lancashire Teaching Hospitals NHS Foundation Trust", providers)
        self.assertIn("MANCHESTER UNIVERSITY", providers)              # guest trust not in the CQC file
        self.assertEqual(files["1-555"]["kind"], "carehome")
        self.assertEqual(files["1-555"]["cqc"]["rating"], "Outstanding")


class NewSources(unittest.TestCase):
    def test_diag(self):
        month, rows = p.parse_diag_rows(__import__("csv").DictReader(io.StringIO(diag_csv())))
        self.assertEqual(month, "2026-10")
        r = rows["RRK"]
        self.assertEqual(r["waiting"], 100 + 20)
        self.assertEqual(r["over6"], 5 + 5 + 2)          # 6-7 weeks, 13+ and 7-8 weeks; 5-6 weeks excluded
        self.assertAlmostEqual(r["pct6"], round(12 / 120, 4))
        self.assertEqual(r["activity"], 350)
        self.assertEqual(r["tests"][0], {"test": "MRI", "waiting": 60, "over6": 10, "pct6": round(10 / 60, 4)})
        self.assertEqual(rows["ENGLAND"]["waiting"], 120)

    def test_diag_files(self):
        html = '<a href="https://www.england.nhs.uk/statistics/wp-content/uploads/sites/2/2026/12/DM01-OCTOBER-2026-full-extract_HHJF49-1.zip">DM01 October 2026 CSV extract (ZIP)</a>' \
               '<a href="/x/DM01-SEPTEMBER-2026-full-extract_BT5O0T.zip">Full extract</a><a href="/x/Provider-October-2026.xls">Provider</a>'
        files = p.diag_files(p.links_on(html))
        self.assertEqual([f.month for f in files], ["2026-10", "2026-09"])

    def test_workforce(self):
        wf = p.parse_workforce_rows(__import__("csv").DictReader(io.StringIO(WORKFORCE_CSV.lstrip("\ufeff"))))
        self.assertEqual(set(wf), {"RJ1", "ENGLAND"})     # region and closed PCT dropped
        rj1 = wf["RJ1"]
        self.assertEqual(rj1["cluster"], "Acute")
        self.assertEqual([m["month"] for m in rj1["series"]], ["2026-08", "2026-09"])
        groups = {g["group"]: g["fte"] for g in rj1["latest"]["groups"]}
        self.assertEqual(groups, {"doctors": 4000, "nurses": 7000, "support": 5000, "infrastructure": 3800})
        self.assertEqual(rj1["latest"]["headcount"], 23898)

    def test_gp(self):
        gp = p.parse_gp_workforce_rows(__import__("csv").DictReader(io.StringIO(GPW_CSV.lstrip("\ufeff"))))
        a = gp["A81001"]
        self.assertEqual(a["patients"], 3645)
        self.assertEqual(a["gpFte"], 2.5)
        self.assertEqual(a["patientsPerGp"], round(3645 / 2.5))
        self.assertEqual(a["ages"][0], {"band": "0TO4", "patients": 200})
        self.assertTrue(a["gpDataComplete"])
        pats = p.parse_gp_patients_rows(__import__("csv").DictReader(io.StringIO(GP_PATIENTS_CSV)))
        self.assertEqual(pats["A81002"], {"patients": 18310, "postcode": "TS18 2AW", "month": "2026-12"})

    def test_ods_report_and_kind(self):
        rows = p.parse_ods_report(ODS_ETR)
        self.assertEqual([r["code"] for r in rows], ["RJ1", "RX9"])
        self.assertEqual(rows[0]["postcode"], "SE1 9RT")
        self.assertEqual(p.trust_kind("RX9", "EAST MIDLANDS AMBULANCE SERVICE NHS TRUST", None, False), "ambulance")
        self.assertEqual(p.trust_kind("RJ1", "X", "Acute", True), "acute")
        self.assertEqual(p.trust_kind("RXT", "X", "Mental Health", False), "mental")

    def test_digital_month_pages(self):
        pages = p.digital_month_pages("nhs-workforce-statistics", WF_YEAR_HTML)
        self.assertEqual([m for m, _ in pages], ["2026-10", "2026-09"])
        self.assertTrue(pages[0][1].startswith("https://digital.nhs.uk/"))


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
            "diag": [p.DataFile("2026-10", "u-dg", "DM01 October 2026")],
        }
        def zipped(name, text):
            b = io.BytesIO()
            with zipfile.ZipFile(b, "w") as zf:
                zf.writestr(name, text)
            return b.getvalue()
        blobs = {"u-ae": AE_CSV.encode(), "u-ca": CANCER_CSV.encode(), "u-rtt": zbuf.getvalue(),
                 "u-dg": zipped("DM01-OCTOBER-2026-full-extract.csv", diag_csv()),
                 "u-wf": zipped("Core 1. Staff group - England, NHSE region, ICS and org, Sep-26.csv", WORKFORCE_CSV),
                 "u-gpw": zipped("1 General Practice \u2013 November 2026 Practice Level - Detailed.csv", GPW_CSV),
                 "u-gpp": zipped("gp-reg-pat-prac-all.csv", GP_PATIENTS_CSV),
                 p.ODS_REPORT + "etr": ODS_ETR.encode(),
                 p.CQC_PAGE: CQC_PAGE_HTML.encode(),
                 "https://www.cqc.org.uk/system/files/2026-12/16_December_2026_CQC_directory.csv": CQC_DIRECTORY_CSV.encode(),
                 "https://www.cqc.org.uk/system/files/2026-12/01_December_2026_Latest_ratings.ods": RATINGS_ODS}
        digital = {"nhs-workforce-statistics": ("2026-09", "u-wf"),
                   "general-and-personal-medical-services": ("2026-11", "u-gpw"),
                   "patients-registered-at-a-gp-practice": ("2026-12", "u-gpp")}
        orig_extra = (p.find_digital_file, p.geocode)
        p.find_digital_file = lambda series, wanted, log=None: digital[series]
        p.geocode = lambda pcs: {pc: (51.5, -0.1) for pc in pcs}
        orig = (p.discover, p.fetch)
        orig_sites = p.build_sites
        p.build_sites = lambda orgs, cqc=None, log=None: [
            {"code": "RRK02", "name": "QE", "trust": "RRK", "postcode": "B15 2GW", "lat": 52.45, "lon": -1.94,
             "ae": True, "guests": ["RJ1"], "siteCodes": ["RRK02"]}]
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
                self.assertEqual(rrk["diag"][0]["over6"], 12)
                self.assertEqual(rrk["diagTests"][0]["test"], "MRI")
                self.assertEqual(bench["diag_pct6"]["values"], [])                          # list < 500
                self.assertFalse(bench["diag_pct6"]["higherIsBetter"])
                rj1 = json.loads((out / "orgs" / "RJ1.json").read_text())
                self.assertEqual(rj1["orgType"], "Acute")
                self.assertEqual(rj1["workforceLatest"]["fte"], 22234.7)
                self.assertEqual(eng["workforce"][-1]["fte"], 1400000)
                gp = json.loads((out / "orgs" / "A81002.json").read_text())
                self.assertEqual(gp["gp"]["patientsLatest"], 18310)
                self.assertEqual(gp["gp"]["month"], "2026-11")
                self.assertEqual([r["code"] for r in bench["gp_patients_per_gp"]["values"]], ["A81001", "A81002"])
                self.assertEqual(bench["gp_patients_per_gp"]["peers"], "GP practices")
                places = json.loads((out / "places.json").read_text())["places"]
                kinds = {pl[0]: pl[2] for pl in places}
                self.assertEqual(kinds, {"RRK02": "ae", "RJ1": "acute", "RX9": "ambulance",
                                         "A81001": "gp", "A81002": "gp", "1-555": "carehome"})
                self.assertEqual(rrk["sites"], [{"code": "RRK02", "name": "QE", "ae": True}])
                self.assertEqual(gp["cqc"]["rating"], "Good")
                loc = json.loads((out / "locations" / "RRK02.json").read_text())
                self.assertEqual(loc["here"][0]["trust"], "RJ1")
                self.assertTrue((out / "locations" / "1-555.json").exists())
                index = json.loads((out / "index.json").read_text())
                self.assertEqual(set(index["sources"]), {"ae", "cancer", "rtt", "diag", "workforce", "gp", "gpPatients", "cqc"})
                idx1 = (out / "index.json").read_text()
                p.build(13, out, log=lambda *_: None)   # unchanged data -> index untouched
                self.assertEqual(idx1, (out / "index.json").read_text())
        finally:
            p.discover, p.fetch = orig
            p.build_sites = orig_sites
            p.find_digital_file, p.geocode = orig_extra


if __name__ == "__main__":
    unittest.main()
