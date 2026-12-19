#!/usr/bin/env python3
"""
TrustLens data pipeline.

Downloads NHS England monthly performance statistics and turns them into small
JSON files, one per provider organisation, that the iOS app reads.

Sources (all published by NHS England under the Open Government Licence v3.0):
  * A&E Attendances and Emergency Admissions  - monthly CSV per month
  * Cancer Waiting Times                      - "Monthly Combined CSV" per month
  * Referral to Treatment (RTT) Waiting Times - "Full CSV data file" (zip) per month

NHS England file names carry random suffixes, so links are discovered by reading
each collection's hub page, then its financial-year pages.

Standard library only. Usage:
    python3 nhs_pipeline.py --out ../data --months 13
"""
from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import re
import sys
import time
import urllib.parse
import urllib.request
import zipfile
from dataclasses import dataclass
from datetime import datetime, timezone
from html.parser import HTMLParser
from pathlib import Path
from typing import Callable, Iterable

BASE = "https://www.england.nhs.uk"
HUBS = {
    "ae": f"{BASE}/statistics/statistical-work-areas/ae-waiting-times-and-activity/",
    "rtt": f"{BASE}/statistics/statistical-work-areas/rtt-waiting-times/",
    "cancer": f"{BASE}/statistics/statistical-work-areas/cancer-waiting-times/monthly-data-and-summaries/",
    "diag": f"{BASE}/statistics/statistical-work-areas/diagnostics-waiting-times-and-activity/"
            "monthly-diagnostics-waiting-times-and-activity/",
}
# Financial-year page links on each hub, e.g. "...-2026-27/"
YEAR_PAGE_PATTERNS = {
    "ae": re.compile(r"ae-attendances-and-emergency-admissions-(\d{4})-(\d{2})/?$"),
    "rtt": re.compile(r"rtt-data-(\d{4})-(\d{2})/?$"),
    "cancer": re.compile(r"(\d{4})-(\d{2})-monthly-cancer-waiting-times-statistics/?$"),
    "diag": re.compile(r"monthly-diagnostics-data-(\d{4})-(\d{2})/?$"),
}

MONTHS = {m.lower(): i for i, m in enumerate(
    ["January", "February", "March", "April", "May", "June", "July",
     "August", "September", "October", "November", "December"], start=1)}
MONTH_ABBR = {k[:3]: v for k, v in MONTHS.items()}
MONTH_ABBR["sept"] = 9

# digital.nhs.uk turns away clients that don't look like a browser.
USER_AGENT = "Mozilla/5.0 (compatible; TrustLens-data-pipeline/1.0; +open data reuse)"


# --------------------------------------------------------------------------- #
# HTTP and HTML helpers
# --------------------------------------------------------------------------- #

def fetch(url: str, retries: int = 3) -> bytes:
    last: Exception | None = None
    for attempt in range(retries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=120) as resp:
                return resp.read()
        except Exception as exc:  # noqa: BLE001 - retry anything transient
            last = exc
            time.sleep(2 * (attempt + 1))
    raise RuntimeError(f"Failed to fetch {url}: {last}")


class LinkParser(HTMLParser):
    """Collects (text, href) for every <a> on a page."""

    def __init__(self) -> None:
        super().__init__()
        self.links: list[tuple[str, str]] = []
        self._href: str | None = None
        self._text: list[str] = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self._href = dict(attrs).get("href")
            self._text = []

    def handle_data(self, data):
        if self._href is not None:
            self._text.append(data)

    def handle_endtag(self, tag):
        if tag == "a" and self._href is not None:
            text = " ".join("".join(self._text).split())
            self.links.append((text, self._href))
            self._href = None


def links_on(html: str) -> list[tuple[str, str]]:
    p = LinkParser()
    p.feed(html)
    return p.links


# --------------------------------------------------------------------------- #
# Link discovery
# --------------------------------------------------------------------------- #

@dataclass
class DataFile:
    month: str  # "YYYY-MM"
    url: str
    label: str


def year_pages(kind: str, hub_html: str, count: int = 2) -> list[str]:
    """Newest `count` financial-year pages linked from a hub page."""
    pat = YEAR_PAGE_PATTERNS[kind]
    found: dict[int, str] = {}
    for _, href in links_on(hub_html):
        m = pat.search(href.split("?")[0])
        if m:
            found[int(m.group(1))] = href
    return [found[y] for y in sorted(found, reverse=True)[:count]]


def month_from_text(text: str) -> str | None:
    """'Monthly A&E November 2026 (CSV, 28KB)' -> '2026-11'; 'Oct26' -> '2026-10'."""
    m = re.search(r"\b(January|February|March|April|May|June|July|August|September|"
                  r"October|November|December)\s+(\d{4})\b", text, re.I)
    if m:
        return f"{int(m.group(2)):04d}-{MONTHS[m.group(1).lower()]:02d}"
    m = re.search(r"\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sept?|Oct|Nov|Dec)[a-z]*[\s-]?(\d{2})\b", text, re.I)
    if m:
        return f"20{m.group(2)}-{MONTH_ABBR[m.group(1).lower()]:02d}"
    return None


def pick_files(links: Iterable[tuple[str, str]], is_wanted: Callable[[str, str], bool],
               prefer: Callable[[str], int]) -> list[DataFile]:
    """One file per month: among matching links, keep the one `prefer` scores highest."""
    best: dict[str, DataFile] = {}
    for text, href in links:
        if not is_wanted(text, href):
            continue
        month = month_from_text(text)
        if not month:
            continue
        url = href if href.startswith("http") else BASE + href
        cand = DataFile(month, url, text)
        cur = best.get(month)
        if cur is None or prefer(text) > prefer(cur.label):
            best[month] = cand
    return [best[m] for m in sorted(best, reverse=True)]


def ae_files(links) -> list[DataFile]:
    return pick_files(
        links,
        lambda t, h: h.lower().endswith(".csv") and "monthly a&e" in t.lower(),
        lambda t: 1 if "revised" in t.lower() else 0,
    )


def cancer_files(links) -> list[DataFile]:
    def prefer(t: str) -> int:
        t = t.lower()
        score = 0 if "provisional" in t else 2       # finalised beats provisional
        score += 0 if "old icb" in t else 1          # current ICB structure
        return score
    return pick_files(
        links,
        lambda t, h: h.lower().endswith(".csv") and "monthly combined csv" in t.lower(),
        prefer,
    )


def rtt_files(links) -> list[DataFile]:
    return pick_files(
        links,
        lambda t, h: h.lower().endswith(".zip") and "full csv data file" in t.lower(),
        lambda t: 1 if "revised" in t.lower() else 0,
    )


DISCOVER = {"ae": ae_files, "cancer": cancer_files, "rtt": rtt_files, "diag": lambda links: diag_files(links)}


def discover(kind: str, months: int, log=print) -> list[DataFile]:
    hub = fetch(HUBS[kind]).decode("utf-8", "replace")
    pages = year_pages(kind, hub)
    log(f"{kind}: hub page {len(hub):,} characters, {len(links_on(hub))} links, {len(pages)} year pages")
    if not pages:
        log(f"{kind}: no year pages found. Start of the hub page was: {' '.join(hub[:400].split())}")
    files: dict[str, DataFile] = {}
    for page in pages:
        html = fetch(page).decode("utf-8", "replace")
        found = DISCOVER[kind](links_on(html))
        log(f"{kind}: {page} -> {len(found)} data files")
        for f in found:
            files.setdefault(f.month, f)
    return [files[m] for m in sorted(files, reverse=True)[:months]]


# --------------------------------------------------------------------------- #
# Parsers: each returns {org_code: {"name": str, **metrics}} for one month
# --------------------------------------------------------------------------- #

def _num(v: str | None) -> float:
    if v is None:
        return 0.0
    v = v.strip().replace(",", "")
    if v in ("", "-", "*"):
        return 0.0
    try:
        return float(v)
    except ValueError:
        return 0.0


def _pct(num: float, den: float) -> float | None:
    return round(num / den, 4) if den else None


def parse_ae(text: str) -> tuple[str | None, dict[str, dict]]:
    """Monthly A&E CSV. Returns (month, rows by org)."""
    reader = csv.DictReader(io.StringIO(text))
    out: dict[str, dict] = {}
    month = None
    for row in reader:
        code = (row.get("Org Code") or "").strip()
        if not code or code.upper() == "TOTAL":
            continue
        if month is None:
            month = month_from_text((row.get("Period") or "").replace("MSitAE-", "").replace("-", " "))
        att = {k: _num(row.get(k)) for k in row if k and k.startswith("A&E attendances")}
        over = {k: _num(row.get(k)) for k in row if k and k.startswith("Attendances over 4hrs")}
        total_att, total_over = sum(att.values()), sum(over.values())
        t1_att = _num(row.get("A&E attendances Type 1")) + _num(row.get("A&E attendances Booked Appointments Type 1"))
        t1_over = _num(row.get("Attendances over 4hrs Type 1")) + _num(row.get("Attendances over 4hrs Booked Appointments Type 1"))
        emergency = sum(_num(row.get(k)) for k in row if k and k.lower().startswith(("emergency admissions", "other emergency admissions")))
        out[code] = {
            "name": (row.get("Org name") or "").strip(),
            "attendances": int(total_att),
            "over4h": int(total_over),
            "pct4h": _pct(total_att - total_over, total_att),
            "type1Attendances": int(t1_att),
            "type1Pct4h": _pct(t1_att - t1_over, t1_att),
            "dta4to12h": int(_num(row.get("Patients who have waited 4-12 hs from DTA to admission"))),
            "dta12h": int(_num(row.get("Patients who have waited 12+ hrs from DTA to admission"))),
            "emergencyAdmissions": int(emergency),
        }
    return month, out


CANCER_STANDARDS = {
    # key in output: (Standard_or_Item, Referral_Route_or_Stage)
    "fds": ("FDS", "ALL ROUTES"),
    "d31": ("31D", "ALL STAGES"),
    "d62": ("62D", "ALL ROUTES"),
}


def parse_cancer(text: str) -> dict[str, dict]:
    """Cancer Waiting Times monthly combined CSV (provider basis, all cancers)."""
    reader = csv.DictReader(io.StringIO(text))
    out: dict[str, dict] = {}
    for row in reader:
        if (row.get("Basis") or "").strip() != "Provider":
            continue
        if (row.get("Cancer_Type") or "").strip().upper() != "ALL CANCERS":
            continue
        code = (row.get("Org_Code") or "").strip()
        code = "ENGLAND" if code.lower() == "total" else code
        std = (row.get("Standard_or_Item") or "").strip()
        route = (row.get("Referral_Route_or_Stage") or "").strip()
        for key, (s, r) in CANCER_STANDARDS.items():
            if std == s and route.upper() == r:
                total, within = _num(row.get("Total")), _num(row.get("Within"))
                entry = out.setdefault(code, {"name": (row.get("Org_Name") or "").strip()})
                entry[key] = {"total": total, "within": within, "pct": _pct(within, total)}
    return out


_BIN = re.compile(r"Gt (\d+) To (\d+) Weeks SUM 1", re.I)
_OVER104 = re.compile(r"Gt 104 Weeks SUM 1", re.I)


def parse_rtt_rows(rows: Iterable[dict]) -> tuple[str | None, dict[str, dict]]:
    """RTT full extract rows -> incomplete pathways per provider (all specialties)."""
    agg: dict[str, dict] = {}
    month = None
    bins: list[tuple[int, int, str]] | None = None
    over104: str | None = None
    for row in rows:
        if bins is None:
            bins = []
            for k in row:
                m = _BIN.fullmatch(k.strip()) if k else None
                if m:
                    bins.append((int(m.group(1)), int(m.group(2)), k))
                elif k and _OVER104.fullmatch(k.strip()):
                    over104 = k
        if (row.get("RTT Part Type") or "").strip() != "Part_2":
            continue
        if (row.get("Treatment Function Code") or "").strip() != "C_999":
            continue
        if month is None:
            month = month_from_text((row.get("Period") or "").replace("RTT-", "").replace("-", " "))
        code = (row.get("Provider Org Code") or "").strip()
        a = agg.setdefault(code, {"name": (row.get("Provider Org Name") or "").strip(),
                                  "waiting": 0.0, "known": 0.0, "within18": 0.0,
                                  "over52": 0.0, "over65": 0.0, "over78": 0.0})
        a["waiting"] += _num(row.get("Total All"))
        # Pathways with a known clock start = every weekly bin plus 104+ weeks.
        # (The file's own "Total" column is blank in recent extracts.)
        for lo, hi, k in bins:
            v = _num(row.get(k))
            a["known"] += v
            if hi <= 18:
                a["within18"] += v
            if lo >= 52:
                a["over52"] += v
            if lo >= 65:
                a["over65"] += v
            if lo >= 78:
                a["over78"] += v
        if over104:
            v = _num(row.get(over104))
            a["known"] += v
            a["over52"] += v
            a["over65"] += v
            a["over78"] += v
    out = {}
    for code, a in agg.items():
        out[code] = {
            "name": a["name"],
            "waiting": int(a["waiting"]),
            "within18": int(a["within18"]),
            "pct18": _pct(a["within18"], a["known"]),
            "over52": int(a["over52"]),
            "over65": int(a["over65"]),
            "over78": int(a["over78"]),
        }
    if agg:
        tot = {k: sum(a[k] for a in agg.values()) for k in ("waiting", "known", "within18", "over52", "over65", "over78")}
        out["ENGLAND"] = {"name": "England", "waiting": int(tot["waiting"]), "within18": int(tot["within18"]),
                          "pct18": _pct(tot["within18"], tot["known"]), "over52": int(tot["over52"]),
                          "over65": int(tot["over65"]), "over78": int(tot["over78"])}
    return month, out


def parse_rtt_zip(data: bytes) -> tuple[str | None, dict[str, dict]]:
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        name = next(n for n in zf.namelist() if n.lower().endswith(".csv"))
        with zf.open(name) as fh:
            text = io.TextIOWrapper(fh, encoding="utf-8-sig", errors="replace", newline="")
            return parse_rtt_rows(csv.DictReader(text))


def ae_england(rows: dict[str, dict]) -> dict:
    att = sum(r["attendances"] for r in rows.values())
    over = sum(r["over4h"] for r in rows.values())
    t1 = sum(r["type1Attendances"] for r in rows.values())
    t1_over = sum(r["type1Attendances"] * (1 - (r["type1Pct4h"] or 0)) for r in rows.values())
    return {"name": "England", "attendances": att, "over4h": over, "pct4h": _pct(att - over, att),
            "type1Attendances": t1, "type1Pct4h": _pct(t1 - t1_over, t1),
            "dta4to12h": sum(r["dta4to12h"] for r in rows.values()),
            "dta12h": sum(r["dta12h"] for r in rows.values()),
            "emergencyAdmissions": sum(r["emergencyAdmissions"] for r in rows.values())}



# --------------------------------------------------------------------------- #
# Diagnostics (DM01): waiting list and 6-week waits per provider
# --------------------------------------------------------------------------- #

_DIAG_BIN = re.compile(r"^\s*(\d+)\s*(?:<\s*\d+\s*Weeks?|\+\s*Weeks?)\s*$", re.I)
DIAG_TESTS = {
    "MRI": "MRI", "CT": "CT", "NON_OBSTETRIC_ULTRASOUND": "Ultrasound",
    "ECHOCARDIOGRAPHY": "Heart scan (echo)", "COLONOSCOPY": "Colonoscopy",
    "GASTROSCOPY": "Gastroscopy", "AUDIOLOGY_ASSESSMENTS": "Hearing test",
    "DEXA_SCAN": "Bone density (DEXA)", "CYSTOSCOPY": "Cystoscopy",
    "FLEXI_SIGMOIDOSCOPY": "Flexible sigmoidoscopy", "SLEEP_STUDIES": "Sleep study",
}


def diag_files(links) -> list[DataFile]:
    """'DM01-OCTOBER-2026-full-extract_HHJF49-1.zip' links on a financial-year page."""
    best: dict[str, DataFile] = {}
    for text, href in links:
        h = href.lower().split("?")[0]
        if not (h.endswith(".zip") and "full-extract" in h):
            continue
        month = month_from_text(text) or month_from_text(href.rsplit("/", 1)[-1].replace("-", " "))
        if not month:
            continue
        url = href if href.startswith("http") else BASE + href
        best.setdefault(month, DataFile(month, url, text))
    return [best[m] for m in sorted(best, reverse=True)]


def parse_diag_rows(rows: Iterable[dict]) -> tuple[str | None, dict[str, dict]]:
    """DM01 full extract (provider x commissioner x test) -> totals per provider.
    over6 = patients waiting 6 weeks or more (the '06 < 07 Weeks' column onwards)."""
    agg: dict[str, dict] = {}
    month = None
    bins: list[tuple[int, str]] | None = None
    for row in rows:
        if bins is None:
            bins = [(int(m.group(1)), k) for k in row if k and (m := _DIAG_BIN.match(k))]
        code = (row.get("Provider Org Code") or "").strip()
        if not code:
            continue
        test = (row.get("Diagnostic Tests") or "").strip().upper()
        if month is None:
            month = month_from_text((row.get("Period") or "").replace("DM01-", "").replace("-", " "))
        a = agg.setdefault(code, {"name": (row.get("Provider Org Name") or "").strip(),
                                  "waiting": 0.0, "over6": 0.0, "activity": 0.0, "tests": {}})
        waiting = _num(row.get("Total WL"))
        over6 = sum(_num(row.get(k)) for lo, k in bins if lo >= 6)
        if test == "TOTAL":
            a["waiting"] += waiting
            a["over6"] += over6
            a["activity"] += _num(row.get("Total Activity"))
        elif test in DIAG_TESTS:
            t = a["tests"].setdefault(DIAG_TESTS[test], [0.0, 0.0])
            t[0] += waiting
            t[1] += over6
    out = {}
    for code, a in agg.items():
        out[code] = _diag_record(a)
    if agg:
        eng = {"name": "England", "waiting": 0.0, "over6": 0.0, "activity": 0.0, "tests": {}}
        for a in agg.values():
            for k in ("waiting", "over6", "activity"):
                eng[k] += a[k]
            for t, (w, o) in a["tests"].items():
                e = eng["tests"].setdefault(t, [0.0, 0.0])
                e[0] += w
                e[1] += o
        out["ENGLAND"] = _diag_record(eng)
    return month, out


def _diag_record(a: dict) -> dict:
    tests = [{"test": t, "waiting": int(w), "over6": int(o), "pct6": _pct(o, w)}
             for t, (w, o) in sorted(a["tests"].items(), key=lambda kv: -kv[1][0]) if w > 0]
    return {"name": a["name"], "waiting": int(a["waiting"]), "over6": int(a["over6"]),
            "pct6": _pct(a["over6"], a["waiting"]), "activity": int(a["activity"]), "tests": tests}


def parse_diag_zip(data: bytes) -> tuple[str | None, dict[str, dict]]:
    with zipfile.ZipFile(io.BytesIO(data)) as zf:
        name = next(n for n in zf.namelist() if n.lower().endswith(".csv"))
        with zf.open(name) as fh:
            text = io.TextIOWrapper(fh, encoding="utf-8-sig", errors="replace", newline="")
            return parse_diag_rows(csv.DictReader(text))


# --------------------------------------------------------------------------- #
# NHS Digital publications (workforce, GP practices)
# --------------------------------------------------------------------------- #

DIGITAL = "https://digital.nhs.uk"
DIGITAL_SERIES = "/data-and-information/publications/statistical/"


def digital_month_pages(series: str, hub_html: str) -> list[tuple[str, str]]:
    """Month pages of an NHS Digital series, newest first: [(YYYY-MM, url)].
    Future months are listed as empty placeholder pages, so callers try several."""
    found: dict[str, str] = {}
    for _, href in links_on(hub_html):
        path = href.split("?")[0].split("#")[0].rstrip("/")
        if f"{DIGITAL_SERIES}{series}/" not in path:
            continue
        month = month_from_text(path.rsplit("/", 1)[-1].replace("-", " "))
        if month:
            found.setdefault(month, path if path.startswith("http") else DIGITAL + path)
    return sorted(found.items(), reverse=True)


def find_digital_file(series: str, wanted: re.Pattern, log=print, tries: int = 8) -> tuple[str, str] | None:
    """Newest (month, file url) in a series whose link text or href matches `wanted`."""
    hub = fetch(DIGITAL + DIGITAL_SERIES + series).decode("utf-8", "replace")
    pages = digital_month_pages(series, hub)
    log(f"{series}: {len(pages)} month pages")
    for month, page in pages[:tries]:
        html = fetch(page).decode("utf-8", "replace")
        for text, href in links_on(html):
            if wanted.search(urllib.parse.unquote(href)) or wanted.search(text):
                return month, href if href.startswith("http") else DIGITAL + href
    log(f"{series}: no file matching {wanted.pattern}")
    return None


def _zip_csv(data: bytes, wanted: Callable[[str], bool]) -> Iterable[dict]:
    zf = zipfile.ZipFile(io.BytesIO(data))
    name = next(n for n in zf.namelist() if n.lower().endswith(".csv") and wanted(n))
    fh = zf.open(name)
    return csv.DictReader(io.TextIOWrapper(fh, encoding="utf-8-sig", errors="replace", newline=""))


def _norm(s: str | None) -> str:
    return " ".join((s or "").replace("&amp;", "&").lower().split())


# Staff groups shown in the app, in display order.
WORKFORCE_GROUPS = ["doctors", "nurses", "midwives", "ambulance", "stt", "support", "infrastructure"]
_WF_STAFF_GROUP = {
    "nurses & health visitors": "nurses", "midwives": "midwives", "ambulance staff": "ambulance",
    "scientific, therapeutic & technical staff": "stt",
}
_WF_MAIN = {
    "professionally qualified clinical staff": "clinical",
    "support to clinical staff": "support",
    "nhs infrastructure support": "infrastructure",
}
CLUSTER_KIND = {
    "acute": "acute", "ambulance": "ambulance", "mental health": "mental",
    "community provider trust": "community",
}


def parse_workforce_rows(rows: Iterable[dict], months: int = 13) -> dict[str, dict]:
    """NHS HCHS workforce 'Core 1. Staff group ... org' CSV ->
    {code: {"name", "cluster", "benchmarkGroup", "series": [{month, fte, headcount}],
            "latest": {month, fte, headcount, groups: [{group, fte, headcount}]}}}.
    Only organisations (and England) are kept; regions and ICS areas are skipped."""
    raw: dict[str, dict[str, dict[str, list[float]]]] = {}
    meta: dict[str, dict] = {}
    for r in rows:
        level = _norm(r.get("DATA_LEVEL"))
        if level == "national":
            code = "ENGLAND"
        elif level == "organisation":
            code = (r.get("ORG_CODE") or "").strip()
        else:
            continue
        if not code:
            continue
        month = (r.get("DATA_MONTH") or "")[:7]
        main, group = _norm(r.get("MAIN_STAFF_GROUP")), _norm(r.get("STAFF_GROUP_1"))
        if main == "all staff groups" and group == "all staff groups":
            key = "total"
        elif group == "all staff groups":
            key = _WF_MAIN.get(main)
        elif group.startswith("hchs doctor"):
            key = "doctors_all" if ("all grades" in group or group == "hchs doctors") else "doctors_grades"
        else:
            key = _WF_STAFF_GROUP.get(group)
        if not key:
            continue
        cell = raw.setdefault(code, {}).setdefault(month, {}).setdefault(key, [0.0, 0.0])
        cell[0] += _num(r.get("FTE"))
        cell[1] += _num(r.get("HEADCOUNT"))
        if code not in meta:
            meta[code] = {"name": "England" if code == "ENGLAND" else (r.get("ORG_NAME") or "").strip(),
                          "cluster": (r.get("CLUSTER_GROUP") or "").strip(),
                          "benchmarkGroup": (r.get("BENCHMARK_GROUP") or "").strip()}
    all_months = sorted({m for by_month in raw.values() for m in by_month})
    keep = set(all_months[-months:])
    latest_month = all_months[-1] if all_months else None
    out: dict[str, dict] = {}
    for code, by_month in raw.items():
        series = [{"month": m, "fte": round(v["total"][0], 1), "headcount": int(v["total"][1])}
                  for m, v in sorted(by_month.items()) if m in keep and "total" in v and v["total"][0] > 0]
        if not series or series[-1]["month"] != latest_month:
            continue                                   # closed or merged organisation
        v = by_month[latest_month]
        doctors = v.get("doctors_all") or v.get("doctors_grades")
        groups = []
        for g in WORKFORCE_GROUPS:
            cell = doctors if g == "doctors" else v.get(g)
            if cell and cell[0] > 0:
                groups.append({"group": g, "fte": round(cell[0], 1), "headcount": int(cell[1])})
        out[code] = {**meta[code], "series": series,
                     "latest": {**series[-1], "groups": groups}}
    return out


GP_AGE_BANDS = ["0TO4", "5TO14", "15TO44", "45TO64", "65TO74", "75TO84", "85PLUS"]


def parse_gp_workforce_rows(rows: Iterable[dict]) -> dict[str, dict]:
    """GP workforce 'Practice Level - Detailed' CSV -> per practice patients and staff."""
    out: dict[str, dict] = {}
    for r in rows:
        code = (r.get("PRAC_CODE") or "").strip()
        if not code:
            continue
        n = lambda k: _num(r.get(k))  # noqa: E731
        gp_fte = n("TOTAL_GP_FTE")
        patients = n("TOTAL_PATIENTS")
        out[code] = {
            "name": (r.get("PRAC_NAME") or "").strip(),
            "pcn": (r.get("PCN_NAME") or "").strip() or None,
            "icb": (r.get("ICB_NAME") or "").strip() or None,
            "patients": int(patients),
            "male": int(n("TOTAL_MALE")), "female": int(n("TOTAL_FEMALE")),
            "ages": [{"band": b, "patients": int(n(f"MALE_PATIENTS_{b}") + n(f"FEMALE_PATIENTS_{b}"))}
                     for b in GP_AGE_BANDS],
            "gpFte": round(gp_fte, 1), "gpHeadcount": int(n("TOTAL_GP_HC")),
            "nurseFte": round(n("TOTAL_NURSES_FTE"), 1), "nurseHeadcount": int(n("TOTAL_NURSES_HC")),
            "dpcFte": round(n("TOTAL_DPC_FTE"), 1), "dpcHeadcount": int(n("TOTAL_DPC_HC")),
            "adminFte": round(n("TOTAL_ADMIN_FTE"), 1), "adminHeadcount": int(n("TOTAL_ADMIN_HC")),
            "patientsPerGp": round(patients / gp_fte) if gp_fte >= 0.5 else None,
            "gpDataComplete": _norm(r.get("GP_SOURCE")).startswith("fully provided"),
        }
    return out


def parse_gp_patients_rows(rows: Iterable[dict]) -> dict[str, dict]:
    """'Patients registered at a GP practice' totals CSV -> {code: {patients, postcode, month}}."""
    out = {}
    for r in rows:
        if (r.get("TYPE") or "").strip() != "GP" or (r.get("SEX") or "").strip() != "ALL":
            continue
        code = (r.get("CODE") or "").strip()
        out[code] = {"patients": int(_num(r.get("NUMBER_OF_PATIENTS"))),
                     "postcode": (r.get("POSTCODE") or "").strip() or None,
                     "month": (r.get("EXTRACT_DATE") or "")[:7]}
    return out


# --------------------------------------------------------------------------- #
# Map places: hospital sites, trust headquarters, GP practices, pharmacies
# --------------------------------------------------------------------------- #

ODS_REPORT = "https://www.odsdatasearchandexport.nhs.uk/api/getReport?report="


def parse_ods_report(text: str) -> list[dict]:
    """ODS 'epraccur'-style CSV (no header): code, name, ..., postcode (col 10), close date (col 12)."""
    out = []
    for row in csv.reader(io.StringIO(text)):
        if len(row) < 12 or row[11].strip():          # closed
            continue
        if len(row) > 12 and row[12].strip().upper() not in ("", "ACTIVE", "A"):
            continue
        out.append({"code": row[0].strip(), "name": row[1].strip(), "postcode": row[9].strip()})
    return out


def trust_kind(code: str, name: str, cluster: str | None, has_sites: bool) -> str:
    kind = CLUSTER_KIND.get(_norm(cluster))
    if kind:
        return kind
    n = name.upper()
    if "AMBULANCE" in n:
        return "ambulance"
    if "MENTAL HEALTH" in n or "PARTNERSHIP" in n or "PSYCHIATR" in n:
        return "mental"
    if "COMMUNITY" in n:
        return "community"
    return "acute" if has_sites else "trust"


def build_places(sites: list[dict], orgs: dict[str, dict], gp_postcodes: dict[str, str],
                 log=print, care_homes: Iterable[tuple[str, str, str]] = ()) -> list[list]:
    """Compact rows [code, name, kind, lat, lon, parent] for the app's map.
    Kinds: ae (hospital with an A&E), hospital, trust headquarters by type, gp, pharmacy, carehome."""
    hospitals = [s for s in sites if not s.get("headquarters")]
    places: list[list] = [[s["code"], s["name"], "ae" if s.get("ae") else "hospital", s["lat"], s["lon"], s["trust"]]
                          for s in hospitals]
    seen = {p[0] for p in places}
    with_sites = {s["trust"] for s in hospitals}
    pending: list[tuple[str, str, str, str, str]] = []   # code, name, kind, postcode, parent

    try:
        trusts = parse_ods_report(fetch(ODS_REPORT + "etr").decode("utf-8-sig", "replace"))
        log(f"Places: {len(trusts)} NHS trusts")
    except Exception as exc:  # noqa: BLE001
        trusts = []
        log(f"Places: trust list skipped ({exc})")
    for t in trusts:
        if not TRUST_CODE.match(t["code"]):
            continue
        o = orgs.get(t["code"], {})
        kind = trust_kind(t["code"], t["name"], o.get("orgType"), t["code"] in with_sites)
        if kind == "acute" and t["code"] in with_sites:
            continue                                       # its hospitals are already on the map
        pending.append((t["code"], t["name"], kind, t["postcode"], ""))

    for code, pc in gp_postcodes.items():
        name = (orgs.get(code) or {}).get("name") or code
        pending.append((code, name, "gp", pc, ""))

    try:
        pharmacies = parse_ods_report(fetch(ODS_REPORT + "edispensary").decode("utf-8-sig", "replace"))
        log(f"Places: {len(pharmacies)} pharmacies")
    except Exception as exc:  # noqa: BLE001
        pharmacies = []
        log(f"Places: pharmacies skipped ({exc})")
    for ph in pharmacies:
        if ph["code"].startswith("F"):                     # community pharmacy contractors
            pending.append((ph["code"], ph["name"], "pharmacy", ph["postcode"], ""))

    for code, name, pc in care_homes:
        pending.append((code, name.upper(), "carehome", pc, ""))

    where = geocode([p[3] for p in pending])
    for code, name, kind, pc, parent in pending:
        if code in seen or pc not in where:
            continue
        seen.add(code)
        lat, lon = where[pc]
        places.append([code, name, kind, lat, lon, parent])
    counts: dict[str, int] = {}
    for p in places:
        counts[p[2]] = counts.get(p[2], 0) + 1
    log(f"Places: {len(places)} on the map {counts}")
    return sorted(places, key=lambda p: p[0])


# --------------------------------------------------------------------------- #
# Benchmarks: every NHS trust's latest value for each headline metric
# --------------------------------------------------------------------------- #

TRUST_CODE = re.compile(r"^[RT][A-Z0-9]{2}$")   # NHS trusts have 3-character codes starting R or T


def _share(num, den):
    return round(num / den, 4) if den else None


# key: (collection, value function, include function, higher is better)
BENCHMARKS = {
    "ae_pct4h": ("ae", lambda m: m.get("pct4h"), lambda m: m.get("type1Attendances", 0) > 0, True),
    "ae_type1_pct4h": ("ae", lambda m: m.get("type1Pct4h"), lambda m: m.get("type1Attendances", 0) >= 500, True),
    "ae_dta12h_rate": ("ae", lambda m: _share(m.get("dta12h", 0), m.get("emergencyAdmissions", 0)),
                       lambda m: m.get("type1Attendances", 0) >= 500 and m.get("emergencyAdmissions", 0) >= 200, False),
    "rtt_pct18": ("rtt", lambda m: m.get("pct18"), lambda m: m.get("waiting", 0) >= 1000, True),
    "rtt_over52_share": ("rtt", lambda m: _share(m.get("over52", 0), m.get("waiting", 0)),
                         lambda m: m.get("waiting", 0) >= 1000, False),
    "cancer_fds": ("cancer", lambda m: (m.get("fds") or {}).get("pct"), lambda m: (m.get("fds") or {}).get("total", 0) >= 20, True),
    "cancer_d62": ("cancer", lambda m: (m.get("d62") or {}).get("pct"), lambda m: (m.get("d62") or {}).get("total", 0) >= 20, True),
    "cancer_d31": ("cancer", lambda m: (m.get("d31") or {}).get("pct"), lambda m: (m.get("d31") or {}).get("total", 0) >= 20, True),
    "diag_pct6": ("diag", lambda m: m.get("pct6"), lambda m: m.get("waiting", 0) >= 500, False),
}


def build_benchmarks(orgs: dict[str, dict]) -> dict:
    out = {}
    for key, (coll, value, include, higher_better) in BENCHMARKS.items():
        months = [o[coll][-1]["month"] for o in orgs.values() if o.get(coll)]
        if not months:
            continue
        latest = max(months)
        rows = []
        for code, o in orgs.items():
            if not TRUST_CODE.match(code) or not o.get(coll):
                continue
            m = o[coll][-1]
            if m["month"] != latest or not include(m):
                continue
            v = value(m)
            if v is not None:
                rows.append({"code": code, "name": o["name"], "value": v})
        rows.sort(key=lambda r: r["value"], reverse=higher_better)   # best first
        eng = next((m for m in (orgs.get("ENGLAND") or {}).get(coll, []) if m["month"] == latest), None)
        out[key] = {"month": latest, "higherIsBetter": higher_better, "peers": "NHS trusts",
                    "england": value(eng) if eng else None, "values": rows}
    out.update(build_gp_benchmarks(orgs))
    return out


def build_gp_benchmarks(orgs: dict[str, dict]) -> dict:
    """Patients per full-time GP, across practices whose GP data was fully provided."""
    gps = [(c, o) for c, o in orgs.items() if o.get("gp")]
    if not gps:
        return {}
    rows = [{"code": c, "name": o["name"], "value": o["gp"]["patientsPerGp"]} for c, o in gps
            if o["gp"].get("patientsPerGp") and o["gp"].get("gpDataComplete") and o["gp"]["patients"] >= 1000]
    rows.sort(key=lambda r: r["value"])
    patients = sum(o["gp"]["patients"] for _, o in gps)
    fte = sum(o["gp"]["gpFte"] for _, o in gps)
    return {"gp_patients_per_gp": {"month": max(o["gp"]["month"] for _, o in gps), "higherIsBetter": False,
                                   "peers": "GP practices", "england": round(patients / fte) if fte else None,
                                   "values": rows}}


# --------------------------------------------------------------------------- #
# Hospital sites with map positions, for "hospitals near me"
# --------------------------------------------------------------------------- #

ORD = "https://directory.spineservices.nhs.uk/ORD/2-0-0/organisations"
HOSPITAL_NAME = re.compile(r"HOSPITAL|INFIRMARY|URGENT TREATMENT CENTRE|\bUTC\b", re.I)
NOT_A_HOSPITAL = re.compile(
    r"FORMER|VACCINATION|\bOPD\b|OUTPATIENT|ANTI ?COAG|LIBRE|\bWARD\b|DEPARTMENT|CLINIC|PHARMACY|ESTATE|"
    r"RESIDENCE|ACCOMMODATION|STAFF|LABORATOR|PATHOLOGY|\bSPIRE\b|NUFFIELD|\bBMI\b|CIRCLE|HUB|SERVICE|UNIT\b|"
    r"\bMOBILE\b|\bVAN\b|DIALYSIS|MORTUARY|CAR PARK|HOSPITAL AT HOME|VIRTUAL", re.I)


def post_json(url: str, payload: dict) -> dict:
    req = urllib.request.Request(url, data=json.dumps(payload).encode(), method="POST",
                                 headers={"User-Agent": USER_AGENT, "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=120) as resp:
        return json.loads(resp.read())


def trust_sites(trust: str) -> list[dict]:
    """Sites operated by a trust (ODS relationship RE6)."""
    data = json.loads(fetch(f"{ORD}?RelTypeId=RE6&TargetOrgId={trust}&RelStatus=active&Limit=1000"))
    return data.get("Organisations", [])


def geocode(postcodes: list[str]) -> dict[str, tuple[float, float]]:
    """postcodes.io bulk lookup, 100 at a time."""
    found: dict[str, tuple[float, float]] = {}
    unique = sorted(set(p for p in postcodes if p))
    for i in range(0, len(unique), 100):
        result = post_json("https://api.postcodes.io/postcodes", {"postcodes": unique[i:i + 100]})
        for item in result.get("result", []):
            r = item.get("result")
            if r and r.get("latitude") is not None:
                found[item["query"]] = (round(r["latitude"], 5), round(r["longitude"], 5))
    return found


AE_NAME = re.compile(r"\bA ?& ?E\b|ACCIDENT (?:AND|&) EMERGENCY|EMERGENCY DEPARTMENT", re.I)
# Department-style names (the plain hospital name is preferred over these).
DEPT_NAME = re.compile(r"\bA ?& ?E\b|ACCIDENT|EMERGENCY|ADMISSION|ASSESSMENT|SURGICAL|MEDICAL|DAY CASE|DAY SURGERY|"
                       r"THEATRE|MATERNITY|ENDOSCOPY|IMAGING|X-?RAY|SCANNER|\bMRI\b|\bCT\b|RADIOLOGY|DIABETES", re.I)


def pc_key(pc: str | None) -> str:
    return (pc or "").replace(" ", "").upper()


def fetch_trust_sites(orgs: dict[str, dict], log=print) -> tuple[list[dict], dict[str, str]]:
    """Every active ODS site record (RE6 'operated by') of each trust with NHS England data,
    plus each trust's headquarters postcode."""
    wanted = sorted(c for c, o in orgs.items() if TRUST_CODE.match(c) and (o.get("ae") or o.get("rtt") or o.get("cancer")))
    records: list[dict] = []
    hq: dict[str, str] = {}
    for code in wanted:
        try:
            rows = trust_sites(code)
            detail = json.loads(fetch(f"{ORD}/{code}"))["Organisation"]
            hq[code] = ((detail.get("GeoLoc") or {}).get("Location") or {}).get("PostCode") or ""
        except Exception as exc:  # noqa: BLE001 - one bad trust shouldn't stop the rest
            log(f"Sites: {code} skipped ({exc})")
            continue
        for r in rows:
            if r.get("Status") == "Active" and r.get("PostCode"):
                records.append({"code": r["OrgId"], "name": r.get("Name", ""), "trust": code, "postcode": r["PostCode"]})
    log(f"Sites: {len(records)} ODS site records for {len(hq)} trusts")
    return records, hq


def group_sites(records: list[dict], hq: dict[str, str], names: dict[str, str],
                cqc_dir: dict | None = None, cqc_loc: dict | None = None,
                ae_trusts: Iterable[str] = ()) -> list[dict]:
    """One entry per hospital, under the trust that runs it.

    Every trust that provides a service at a hospital registers its own ODS site there,
    with the same name and postcode (e.g. four trusts at Blackpool Victoria). So site
    records are grouped by postcode and the host is chosen by, in order of weight: the
    trust whose headquarters is there, the trust whose site CQC lists as a 'Hospital',
    a site code of <trust>01, and the number of its records at that postcode.
    The other trusts become 'guests' that also provide services there."""
    cqc_dir, cqc_loc, ae_trusts = cqc_dir or {}, cqc_loc or {}, set(ae_trusts)
    by_pc: dict[str, list[dict]] = {}
    for r in records:
        by_pc.setdefault(pc_key(r["postcode"]), []).append(r)

    def is_hosp(r):
        return bool(HOSPITAL_NAME.search(r["name"])) and not NOT_A_HOSPITAL.search(r["name"])

    def cqc_hospital(r):
        return "Hospital" in (cqc_dir.get(r["code"]) or {}).get("serviceTypes", [])

    out: list[dict] = []
    hosts: set[str] = set()
    for key in sorted(by_pc):
        recs = by_pc[key]
        if not any(is_hosp(r) or cqc_hospital(r) for r in recs):
            continue
        trusts = sorted({r["trust"] for r in recs})

        def score(t: str) -> int:
            mine = [r for r in recs if r["trust"] == t]
            s = len(mine)
            if pc_key(hq.get(t)) == key:
                s += 100
            if any(cqc_hospital(r) for r in mine):
                s += 50
            if any(r["code"] == t + "01" for r in mine):
                s += 20
            if any(is_hosp(r) for r in mine):
                s += 10
            return s

        host = max(trusts, key=score)
        mine = [r for r in recs if r["trust"] == host]
        named = [r for r in mine if cqc_hospital(r)]
        if named:
            best = min(named, key=lambda r: r["code"])
            name = cqc_dir[best["code"]]["name"].upper()
        else:
            pool = ([r for r in mine if is_hosp(r) and not DEPT_NAME.search(r["name"])]
                    or [r for r in mine if is_hosp(r)] or mine)
            best = min(pool, key=lambda r: (len(r["name"]), r["code"]))
            name = best["name"]
        ae = host in ae_trusts and (
            any(AE_NAME.search(r["name"]) for r in mine)
            or any("Urgent and emergency services" in (cqc_loc.get(r["code"]) or {}).get("services", {}) for r in mine))
        guests = [t for t in trusts if t != host]
        out.append({"code": best["code"], "name": name, "trust": host, "postcode": best["postcode"],
                    "ae": ae, "guests": guests, "siteCodes": sorted(r["code"] for r in recs)})
        hosts.add(host)
    # A trust that runs no hospital (e.g. community or mental health) can still be found by its headquarters.
    for t, pc in hq.items():
        if t not in hosts and pc:
            out.append({"code": t, "name": names.get(t, t), "trust": t, "postcode": pc, "ae": False,
                        "guests": [], "siteCodes": [t], "headquarters": True})
    return sorted(out, key=lambda s: s["code"])


def build_sites(orgs: dict[str, dict], cqc: "CQC | None" = None, log=print) -> list[dict]:
    records, hq = fetch_trust_sites(orgs, log)
    ae_trusts = {c for c, o in orgs.items() if o.get("ae") and o["ae"][-1].get("type1Attendances", 0) > 0}
    sites = group_sites(records, hq, {c: o["name"] for c, o in orgs.items()},
                        cqc.directory if cqc else None, cqc.locations if cqc else None, ae_trusts)
    where = geocode([s["postcode"] for s in sites])
    out = []
    for s in sites:
        if s["postcode"] in where:
            s["lat"], s["lon"] = where[s["postcode"]]
            out.append(s)
    log(f"Sites: {len(out)} hospitals ({sum(s['ae'] for s in out)} with A&E) for {len(hq)} trusts")
    return out


# --------------------------------------------------------------------------- #
# CQC: care directory (contacts, service types) and latest ratings
# --------------------------------------------------------------------------- #

CQC_PAGE = "https://www.cqc.org.uk/about-us/transparency/using-cqc-data"
_ODS_T = "{urn:oasis:names:tc:opendocument:xmlns:table:1.0}"
CQC_DOMAINS = ["Safe", "Effective", "Caring", "Responsive", "Well-led"]


@dataclass
class CQC:
    directory: dict      # CQC location ID -> contact details and service types
    locations: dict      # CQC location ID -> ratings
    providers: dict      # CQC provider ID -> ratings
    published: str | None = None


def cqc_links(html: str) -> dict[str, str]:
    found = {}
    for _, href in links_on(html):
        h = href.split("?")[0]
        url = h if h.startswith("http") else "https://www.cqc.org.uk" + h
        if re.search(r"CQC_directory\.csv$", h, re.I):
            found.setdefault("directory", url)
        elif re.search(r"Latest_ratings\.ods$", h, re.I):
            found.setdefault("ratings", url)
    return found


def _phone(v: str | None) -> str | None:
    digits = re.sub(r"\D", "", v or "")
    if not digits:
        return None
    return digits if digits.startswith("0") else "0" + digits    # the CSV drops the leading zero


def _website(v: str | None) -> str | None:
    v = (v or "").strip()
    if not v:
        return None
    return v if v.lower().startswith("http") else "https://" + v


def parse_cqc_directory(text: str) -> dict[str, dict]:
    """'CQC care directory' CSV (a few preamble lines, then the header row)."""
    lines = text.splitlines()
    start = next((i for i, line in enumerate(lines) if line.startswith("Name,")), 0)
    out = {}
    for r in csv.DictReader(io.StringIO("\n".join(lines[start:]))):
        loc = (r.get("CQC Location ID (for office use only)") or "").strip()
        if not loc:
            continue
        split = lambda v: [s.strip() for s in (v or "").split("|") if s.strip()]  # noqa: E731
        out[loc] = {
            "name": (r.get("Name") or "").strip(),
            "address": (r.get("Address") or "").strip() or None,
            "postcode": (r.get("Postcode") or "").strip(),
            "phone": _phone(r.get("Phone number")),
            "website": _website(r.get("Service's website (if available)")),
            "serviceTypes": split(r.get("Service types")),
            "specialisms": split(r.get("Specialisms/services")),
            "provider": (r.get("Provider name") or "").strip(),
            "providerId": (r.get("CQC Provider ID (for office use only)") or "").strip(),
            "url": (r.get("Location URL") or "").strip() or None,
        }
    return out


def ods_rows(data: bytes, sheets: set[str]) -> Iterable[tuple[str, list[str]]]:
    """Rows of the named sheets of an OpenDocument spreadsheet, streamed (stdlib only)."""
    import xml.etree.ElementTree as ET
    with zipfile.ZipFile(io.BytesIO(data)) as zf, zf.open("content.xml") as fh:
        table = None
        for event, el in ET.iterparse(fh, events=("start", "end")):
            if el.tag == _ODS_T + "table":
                if event == "start":
                    table = el.get(_ODS_T + "name")
                else:
                    table = None
                    el.clear()
            elif event == "end" and el.tag == _ODS_T + "table-row":
                if table in sheets:
                    cells: list[str] = []
                    for c in el:
                        if c.tag not in (_ODS_T + "table-cell", _ODS_T + "covered-table-cell"):
                            continue
                        rep = int(c.get(_ODS_T + "number-columns-repeated", "1"))
                        v = " ".join(t.strip() for t in c.itertext() if t.strip())
                        if v or rep <= 50:                     # skip the long run of empty cells at a row's end
                            cells.extend([v] * rep)
                    if any(cells):
                        yield table, cells
                el.clear()


def _iso_date(v: str) -> str | None:
    m = re.match(r"(\d{1,2})/(\d{1,2})/(\d{4})", v or "")
    if m:
        return f"{m.group(3)}-{int(m.group(2)):02d}-{int(m.group(1)):02d}"
    m = re.match(r"(\d{4})-(\d{2})-(\d{2})", v or "")
    return m.group(0) if m else None


def parse_cqc_ratings(rows: Iterable[tuple[str, list[str]]]) -> tuple[dict, dict]:
    """'Latest ratings' sheets (one row per service group x domain) -> locations, providers."""
    headers: dict[str, list[str]] = {}
    locations: dict[str, dict] = {}
    providers: dict[str, dict] = {}
    for sheet, cells in rows:
        if sheet not in headers:
            if cells and cells[0] in ("Location ID", "Provider ID"):
                headers[sheet] = cells
            continue
        r = dict(zip(headers[sheet], cells))
        is_loc = sheet == "Locations"
        key = r.get("Location ID" if is_loc else "Provider ID", "").strip()
        if not key:
            continue
        rec = (locations if is_loc else providers).setdefault(key, {
            "odsCode": (r.get("Location ODS Code" if is_loc else "Provider ODS Code") or "").strip() or None,
            "name": (r.get("Location Name" if is_loc else "Provider Name") or "").strip(),
            "postcode": (r.get("Location Post Code" if is_loc else "Provider Post Code") or "").strip(),
            "providerId": (r.get("Provider ID") or "").strip() if is_loc else None,
            "url": (r.get("URL") or "").strip() or None,
            "rating": None, "date": None, "domains": {}, "services": {},
        })
        group, domain = (r.get("Service / Population Group") or "").strip(), (r.get("Domain") or "").strip()
        rating, date = (r.get("Latest Rating") or "").strip(), _iso_date(r.get("Publication Date") or "")
        if not rating:
            continue
        if group == "Overall":
            if domain == "Overall":
                rec["rating"], rec["date"] = rating, date
            elif domain in CQC_DOMAINS:
                rec["domains"][domain] = rating
        elif domain == "Overall":
            rec["services"][group] = {"rating": rating, "date": date}
    return locations, providers


def load_cqc(log=print) -> CQC | None:
    links = cqc_links(fetch(CQC_PAGE).decode("utf-8", "replace"))
    log(f"CQC: links {sorted(links)}")
    if "directory" not in links:
        return None
    directory = parse_cqc_directory(fetch(links["directory"]).decode("utf-8-sig", "replace"))
    locations, providers = {}, {}
    if "ratings" in links:
        try:
            locations, providers = parse_cqc_ratings(ods_rows(fetch(links["ratings"]), {"Locations", "Providers"}))
        except Exception as exc:  # noqa: BLE001
            log(f"CQC ratings: skipped ({exc})")
    log(f"CQC: {len(directory)} directory locations, {len(locations)} rated locations, {len(providers)} rated providers")
    m = re.search(r"(\d{1,2})_([A-Za-z]+)_(\d{4})", links["directory"])
    published = month_from_text(f"{m.group(2)} {m.group(3)}") if m else None
    return CQC(directory, locations, providers, published)


def cqc_summary(rec: dict | None) -> dict | None:
    """The rating block the app shows."""
    if not rec or not rec.get("rating"):
        return None
    return {"rating": rec["rating"], "date": rec["date"], "url": rec.get("url"),
            "domains": [{"domain": d, "rating": rec["domains"][d]} for d in CQC_DOMAINS if d in rec["domains"]],
            "services": [{"service": s, **v} for s, v in sorted(rec["services"].items())]}


CARE_HOME = re.compile(r"\b(Residential|Nursing) homes?\b", re.I)


def location_files(sites: list[dict], cqc: CQC | None, names: dict[str, str]) -> dict[str, dict]:
    """data/locations/<code>.json: a directory page for each hospital (and care home),
    listing everyone CQC registers at that address and what they provide."""
    directory = cqc.directory if cqc else {}
    ratings = cqc.locations if cqc else {}
    by_pc: dict[str, list[tuple[str, dict]]] = {}
    for loc_id, d in directory.items():
        by_pc.setdefault(pc_key(d["postcode"]), []).append((loc_id, d))
    out: dict[str, dict] = {}
    for s in sites:
        if s.get("headquarters"):
            continue
        host = directory.get(s["code"]) or {}
        here = []
        listed_trusts = set()
        for loc_id, d in sorted(by_pc.get(pc_key(s["postcode"]), []), key=lambda x: x[1]["name"]):
            if loc_id == s["code"]:
                continue
            trust = d["providerId"] if TRUST_CODE.match(d["providerId"]) else None
            if trust:
                listed_trusts.add(trust)
            here.append({"name": d["name"], "provider": d["provider"], "trust": trust, "cqcId": loc_id,
                         "serviceTypes": d["serviceTypes"], "specialisms": d["specialisms"],
                         "phone": d["phone"], "website": d["website"],
                         "rating": (ratings.get(loc_id) or {}).get("rating")})
        for t in s["guests"]:
            if t not in listed_trusts:
                here.append({"name": None, "provider": names.get(t, t), "trust": t, "cqcId": None,
                             "serviceTypes": [], "specialisms": [], "phone": None, "website": None, "rating": None})
        out[s["code"]] = {
            "code": s["code"], "kind": "ae" if s["ae"] else "hospital", "name": s["name"],
            "trust": s["trust"], "trustName": names.get(s["trust"], s["trust"]),
            "postcode": s["postcode"], "address": host.get("address"),
            "phone": host.get("phone"), "website": host.get("website"),
            "serviceTypes": host.get("serviceTypes", []), "specialisms": host.get("specialisms", []),
            "cqc": cqc_summary(ratings.get(s["code"])), "here": here,
        }
    for loc_id, d in directory.items():
        if any(CARE_HOME.search(t) for t in d["serviceTypes"]):
            out[loc_id] = {
                "code": loc_id, "kind": "carehome", "name": d["name"], "trust": None, "trustName": d["provider"],
                "postcode": d["postcode"], "address": d["address"], "phone": d["phone"], "website": d["website"],
                "serviceTypes": d["serviceTypes"], "specialisms": d["specialisms"],
                "cqc": cqc_summary(ratings.get(loc_id)), "here": [],
            }
    return out


def attach_cqc(orgs: dict[str, dict], cqc: CQC) -> int:
    """CQC ratings for NHS trusts (provider) and GP practices (location), matched on ODS code."""
    n = 0
    # NHS trusts' CQC Provider ID is their ODS code; the "Provider ODS Code" column is often blank.
    by_ods_provider = {(p.get("odsCode") or pid): p for pid, p in cqc.providers.items()}
    by_ods_location = {}
    for loc_id, l in cqc.locations.items():
        if l.get("odsCode"):
            by_ods_location[l["odsCode"]] = (loc_id, l)
    for code, o in orgs.items():
        if TRUST_CODE.match(code) and code in by_ods_provider:
            o["cqc"] = cqc_summary(by_ods_provider[code])
        elif o.get("gp") and code in by_ods_location:
            loc_id, l = by_ods_location[code]
            o["cqc"] = cqc_summary(l)
            d = cqc.directory.get(loc_id) or {}
            if d.get("phone") or d.get("website"):
                o["contact"] = {"phone": d.get("phone"), "website": d.get("website")}
        else:
            continue
        n += o["cqc"] is not None
    return n

# --------------------------------------------------------------------------- #
# Assembly
# --------------------------------------------------------------------------- #

def build(months: int, out_dir: Path, log=print) -> None:
    orgs: dict[str, dict] = {}
    sources: dict[str, dict] = {}

    def series(code: str, name: str) -> dict:
        o = orgs.setdefault(code, {"code": code, "name": name, "ae": [], "cancer": [], "rtt": [], "diag": []})
        if name and (not o["name"] or code == "ENGLAND"):
            o["name"] = name
        return o

    # A&E
    ae = discover("ae", months, log)
    log(f"A&E: {len(ae)} months")
    for f in ae:
        month, rows = parse_ae(fetch(f.url).decode("utf-8-sig", "replace"))
        month = month or f.month
        rows["ENGLAND"] = ae_england(rows)
        for code, r in rows.items():
            series(code, r.pop("name"))["ae"].append({"month": month, **r})
    if ae:
        sources["ae"] = {"latest": ae[0].month, "url": ae[0].url}

    # Cancer
    ca = discover("cancer", months, log)
    log(f"Cancer: {len(ca)} months")
    for f in ca:
        rows = parse_cancer(fetch(f.url).decode("utf-8-sig", "replace"))
        for code, r in rows.items():
            name = "England" if code == "ENGLAND" else r.pop("name")
            r.pop("name", None)
            series(code, name)["cancer"].append({"month": f.month, "provisional": "provisional" in f.label.lower(), **r})
    if ca:
        sources["cancer"] = {"latest": ca[0].month, "url": ca[0].url}

    # RTT
    rt = discover("rtt", months, log)
    log(f"RTT: {len(rt)} months")
    for f in rt:
        month, rows = parse_rtt_zip(fetch(f.url))
        month = month or f.month
        for code, r in rows.items():
            series(code, r.pop("name"))["rtt"].append({"month": month, **r})
    if rt:
        sources["rtt"] = {"latest": rt[0].month, "url": rt[0].url}

    # The newer sources below are optional: if one fails, the rest still publish.
    # Diagnostics (DM01)
    try:
        dg = discover("diag", months, log)
        log(f"Diagnostics: {len(dg)} months")
        latest_tests = None
        for f in dg:
            month, rows = parse_diag_zip(fetch(f.url))
            month = month or f.month
            for code, r in rows.items():
                tests = r.pop("tests")
                o = series(code, r.pop("name"))
                o["diag"].append({"month": month, **r})
                if f is dg[0]:
                    o["diagTests"] = tests
        if dg:
            sources["diag"] = {"latest": dg[0].month, "url": dg[0].url}
    except Exception as exc:  # noqa: BLE001
        log(f"Diagnostics: skipped ({exc})")

    # Trust workforce (NHS Digital, monthly)
    try:
        found = find_digital_file("nhs-workforce-statistics",
                                  re.compile(r"Trusts and core organisations\s*-\s*CSV data files", re.I), log)
        if found:
            _, url = found
            wf = parse_workforce_rows(_zip_csv(fetch(url), lambda n: "core 1." in n.lower()), months)
            kept = 0
            for code, w in wf.items():
                if code != "ENGLAND" and not TRUST_CODE.match(code):
                    continue
                o = series(code, w["name"].upper() if code != "ENGLAND" else "England")
                o["workforce"] = w["series"]
                o["workforceLatest"] = w["latest"]
                if w["cluster"] and w["cluster"].upper() != "N/A":
                    o["orgType"] = w["cluster"]
                    o["benchmarkGroup"] = w["benchmarkGroup"]
                kept += 1
            latest = max((w["latest"]["month"] for w in wf.values()), default=None)
            log(f"Workforce: {kept} organisations, latest {latest}")
            if latest:
                sources["workforce"] = {"latest": latest, "url": url}
    except Exception as exc:  # noqa: BLE001
        log(f"Workforce: skipped ({exc})")

    # GP practices: staff and patients (NHS Digital, monthly)
    gp_postcodes: dict[str, str] = {}
    try:
        found = find_digital_file("general-and-personal-medical-services",
                                  re.compile(r"GPWPracticeCSV.*\.zip", re.I), log)
        patients: dict[str, dict] = {}
        try:
            pfound = find_digital_file("patients-registered-at-a-gp-practice",
                                       re.compile(r"gp-reg-pat-prac-all\.zip", re.I), log)
            if pfound:
                patients = parse_gp_patients_rows(_zip_csv(fetch(pfound[1]), lambda n: "prac-all" in n.lower()))
                pm = max((v["month"] for v in patients.values()), default=None)
                if pm:
                    sources["gpPatients"] = {"latest": pm, "url": pfound[1]}
        except Exception as exc:  # noqa: BLE001
            log(f"GP patients: skipped ({exc})")
        if found:
            month, url = found
            gpw = parse_gp_workforce_rows(_zip_csv(fetch(url), lambda n: "detailed" in n.lower()))
            for code, g in gpw.items():
                name = g.pop("name")
                p = patients.get(code)
                if p:
                    g["patientsLatest"], g["patientsMonth"] = p["patients"], p["month"]
                    if p["postcode"]:
                        gp_postcodes[code] = p["postcode"]
                series(code, name)["gp"] = {"month": month, **g}
            log(f"GP practices: {len(gpw)} ({len(gp_postcodes)} with postcodes)")
            sources["gp"] = {"latest": month, "url": url}
    except Exception as exc:  # noqa: BLE001
        log(f"GP practices: skipped ({exc})")

    if not orgs:
        raise SystemExit("No NHS England data files were found, so nothing was written. "
                         "See the lines above for what each statistics page returned.")
    # CQC ratings, contact details and the services at each address (optional).
    cqc = None
    try:
        cqc = load_cqc(log)
        if cqc:
            log(f"CQC: ratings attached to {attach_cqc(orgs, cqc)} organisations")
            if cqc.published:
                sources["cqc"] = {"latest": cqc.published, "url": CQC_PAGE}
    except Exception as exc:  # noqa: BLE001
        log(f"CQC: skipped ({exc})")

    # Hospitals, one per site under the trust that runs it. A failure keeps the previous file.
    site_list: list[dict] = []
    try:
        site_list = build_sites(orgs, cqc, log)
        if site_list:
            (out_dir / "sites.json").write_text(json.dumps(site_list, separators=(",", ":")))
    except Exception as exc:  # noqa: BLE001
        log(f"Sites: skipped ({exc})")
    if not site_list and (out_dir / "sites.json").exists():
        site_list = json.loads((out_dir / "sites.json").read_text())
    for st in site_list:
        if not st.get("headquarters") and st["trust"] in orgs:
            orgs[st["trust"]].setdefault("sites", []).append(
                {"code": st["code"], "name": st["name"], "ae": bool(st.get("ae"))})
    names = {c: o["name"] for c, o in orgs.items()}
    locations = location_files(site_list, cqc, names) if site_list else {}

    org_dir = out_dir / "orgs"
    org_dir.mkdir(parents=True, exist_ok=True)
    index = []
    blobs: dict[str, str] = {}
    for code, o in orgs.items():
        for k in ("ae", "cancer", "rtt", "diag"):
            o[k].sort(key=lambda x: x["month"])
        blobs[code] = json.dumps(o, separators=(",", ":"), sort_keys=True)
        index.append({"code": code, "name": o["name"],
                      "has": [k for k in ("ae", "cancer", "rtt", "diag", "workforce", "gp") if o.get(k)]})
    index.sort(key=lambda x: x["name"])

    # Everything for the map, in one compact file.
    try:
        care_homes = [(c, l["name"], l["postcode"]) for c, l in locations.items() if l["kind"] == "carehome"]
        places = build_places(site_list, orgs, gp_postcodes, log, care_homes)
        if places:
            (out_dir / "places.json").write_text(json.dumps(
                {"columns": ["code", "name", "kind", "lat", "lon", "parent"], "places": places},
                separators=(",", ":")))
    except Exception as exc:  # noqa: BLE001
        log(f"Places: skipped ({exc})")

    if locations:
        loc_dir = out_dir / "locations"
        loc_dir.mkdir(parents=True, exist_ok=True)
        for old in loc_dir.glob("*.json"):
            if old.stem not in locations:
                old.unlink()
        for code, loc in locations.items():
            (loc_dir / f"{code}.json").write_text(json.dumps(loc, separators=(",", ":"), sort_keys=True))
        log(f"Locations: {len(locations)} directory pages")

    # Keep the old timestamp when nothing changed, so scheduled runs don't commit noise.
    digest = hashlib.sha256("".join(blobs[c] for c in sorted(blobs)).encode()).hexdigest()[:16]
    generated = datetime.now(timezone.utc).replace(microsecond=0).isoformat()
    index_path = out_dir / "index.json"
    if index_path.exists():
        try:
            prev = json.loads(index_path.read_text())
            if prev.get("dataHash") == digest:
                log("No data changes")
                return
        except ValueError:
            pass
    for code, blob in blobs.items():
        (org_dir / f"{code}.json").write_text(blob)
    (out_dir / "benchmarks.json").write_text(json.dumps(build_benchmarks(orgs), separators=(",", ":")))
    index_path.write_text(json.dumps(
        {"generated": generated, "dataHash": digest, "sources": sources,
         "licence": "Contains public sector information licensed under the Open Government Licence v3.0.",
         "orgs": index}, separators=(",", ":")))
    log(f"Wrote {len(orgs)} organisations to {out_dir}")


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--out", default="data", type=Path)
    ap.add_argument("--months", default=13, type=int)
    args = ap.parse_args(argv)
    build(args.months, args.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
