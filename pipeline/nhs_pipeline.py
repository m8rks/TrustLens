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
}
# Financial-year page links on each hub, e.g. "...-2026-27/"
YEAR_PAGE_PATTERNS = {
    "ae": re.compile(r"ae-attendances-and-emergency-admissions-(\d{4})-(\d{2})/?$"),
    "rtt": re.compile(r"rtt-data-(\d{4})-(\d{2})/?$"),
    "cancer": re.compile(r"(\d{4})-(\d{2})-monthly-cancer-waiting-times-statistics/?$"),
}

MONTHS = {m.lower(): i for i, m in enumerate(
    ["January", "February", "March", "April", "May", "June", "July",
     "August", "September", "October", "November", "December"], start=1)}
MONTH_ABBR = {k[:3]: v for k, v in MONTHS.items()}
MONTH_ABBR["sept"] = 9

USER_AGENT = "TrustLens-data-pipeline/1.0 (+open data reuse)"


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


DISCOVER = {"ae": ae_files, "cancer": cancer_files, "rtt": rtt_files}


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
        a["known"] += _num(row.get("Total"))
        for lo, hi, k in bins:
            v = _num(row.get(k))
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
        out[key] = {"month": latest, "higherIsBetter": higher_better,
                    "england": value(eng) if eng else None, "values": rows}
    return out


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


def select_sites(trust: str, rows: list[dict], hq_postcode: str | None, trust_name: str) -> list[dict]:
    """Hospital-like active sites of one trust, one per postcode (shortest name wins).
    A trust with none falls back to its headquarters."""
    best: dict[str, dict] = {}
    for r in rows:
        name = r.get("Name", "")
        if r.get("Status") != "Active" or not HOSPITAL_NAME.search(name) or NOT_A_HOSPITAL.search(name):
            continue
        pc = r.get("PostCode")
        if pc and (pc not in best or len(name) < len(best[pc]["name"])):
            best[pc] = {"code": r["OrgId"], "name": name, "trust": trust, "postcode": pc}
    if not best and hq_postcode:
        return [{"code": trust, "name": trust_name, "trust": trust, "postcode": hq_postcode}]
    return list(best.values())


def build_sites(orgs: dict[str, dict], log=print) -> list[dict]:
    wanted = sorted(c for c, o in orgs.items() if TRUST_CODE.match(c) and (o.get("ae") or o.get("rtt") or o.get("cancer")))
    sites: list[dict] = []
    for code in wanted:
        try:
            rows = trust_sites(code)
            detail = json.loads(fetch(f"{ORD}/{code}"))["Organisation"]
            hq = ((detail.get("GeoLoc") or {}).get("Location") or {}).get("PostCode")
        except Exception as exc:  # noqa: BLE001 - one bad trust shouldn't stop the rest
            log(f"Sites: {code} skipped ({exc})")
            continue
        sites.extend(select_sites(code, rows, hq, orgs[code]["name"]))
    where = geocode([s["postcode"] for s in sites])
    out = []
    for s in sites:
        if s["postcode"] in where:
            s["lat"], s["lon"] = where[s["postcode"]]
            out.append(s)
    log(f"Sites: {len(out)} hospital sites for {len(wanted)} trusts")
    return sorted(out, key=lambda s: s["code"])

# --------------------------------------------------------------------------- #
# Assembly
# --------------------------------------------------------------------------- #

def build(months: int, out_dir: Path, log=print) -> None:
    orgs: dict[str, dict] = {}
    sources: dict[str, dict] = {}

    def series(code: str, name: str) -> dict:
        o = orgs.setdefault(code, {"code": code, "name": name, "ae": [], "cancer": [], "rtt": []})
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

    if not orgs:
        raise SystemExit("No NHS England data files were found, so nothing was written. "
                         "See the lines above for what each statistics page returned.")
    org_dir = out_dir / "orgs"
    org_dir.mkdir(parents=True, exist_ok=True)
    index = []
    blobs: dict[str, str] = {}
    for code, o in orgs.items():
        for k in ("ae", "cancer", "rtt"):
            o[k].sort(key=lambda x: x["month"])
        blobs[code] = json.dumps(o, separators=(",", ":"), sort_keys=True)
        index.append({"code": code, "name": o["name"],
                      "has": [k for k in ("ae", "cancer", "rtt") if o[k]]})
    index.sort(key=lambda x: x["name"])

    # Hospital locations change rarely; a failure here keeps the previous file.
    try:
        site_list = build_sites(orgs, log)
        if site_list:
            (out_dir / "sites.json").write_text(json.dumps(site_list, separators=(",", ":")))
    except Exception as exc:  # noqa: BLE001
        log(f"Sites: skipped ({exc})")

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
