"""Merge researched Pakistan charger files into the app's bundled dataset.

Reads every data_research/*.json (schema written by the research step),
drops planned/non-existent sites, de-duplicates records that describe the
same station, and writes assets/data/pk_chargers.json in the app's Charger
JSON format.

    python tool/merge_chargers.py
"""
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "data_research"
OUT = ROOT / "assets" / "data" / "pk_chargers.json"

# Pakistan bounding box (generous).
PK = (23.5, 37.2, 60.8, 77.9)  # lat_min, lat_max, lng_min, lng_max

COORD_RANK = {
    "official_locator": 0,
    "google_maps_link": 1,
    "ocm": 2,
    "osm": 3,
    "plugshare": 4,
    "geocoded_address": 5,
    "approximate": 9,
}

PLUG = {  # research label -> (app PlugType name, title, isDc)
    "ccs2": ("ccs", "CCS2", True),
    "ccs": ("ccs", "CCS2", True),
    "type 2": ("type2", "Type 2", False),
    "chademo": ("chademo", "CHAdeMO", True),
    "gb/t dc": ("gbt", "GB/T DC", True),
    "gb/t ac": ("gbt", "GB/T AC", False),
    "tesla": ("tesla", "Tesla / NACS", True),
    "other": ("other", "Other", None),
}

OPERATOR_ALIASES = [
    (r"\bpso\b|pakistan state oil", "PSO"),
    (r"hubco", "HUBCO Green"),
    (r"\bshell\b", "Shell"),
    (r"attock|\bapl\b", "Attock (APL)"),
    (r"total", "TotalEnergies"),
    (r"go green", "Go Green Avenue"),
    (r"indigost", "Indigost"),
    (r"\bbyd\b|mega motor", "BYD"),
    (r"aramco|\bgo\b petroleum|gas & oil|gas and oil", "GO"),
    (r"dewan", "Dewan A-Charge"),
    (r"zvolta", "zVolta"),
    (r"sarai", "Sarai"),
    (r"flash electric|flash ev", "Flash EV"),
    (r"gugo|\bevx\b", "EVX"),
    (r"nova spire|nha ev", "NHA EV Network"),
    (r"orbit energy", "Orbit Energy"),
    (r"inverex", "Inverex"),
    (r"solcraft|caltex", "Caltex / Solcraft"),
    (r"euro oil", "Euro Oil"),
    (r"hascol", "Hascol"),
]


def clean_operator(op):
    """'Independent (X)' -> None; strip company suffixes like '(Pvt) Ltd'."""
    if re.match(r"^\s*independent\b", op, re.I):
        return None
    op = re.sub(r"\((smc-)?pvt\)\s*ltd\.?|\bpvt\.?\s*ltd\.?|\bltd\.?$|\bllp\b", "", op, flags=re.I)
    op = re.sub(r"\s*\((government|hotel)\)", "", op, flags=re.I)
    # Drop a bracketed personal name (registry sole proprietors), keep the business.
    op = re.sub(r"\s*\((?:[A-Z][a-z]+\s){1,2}[A-Z][a-z]+\)\s*$", "", op)
    return re.sub(r"\s{2,}", " ", op).strip(" -/") or None


def norm_operator(op):
    if not op or op.strip().lower() in ("unknown", "n/a", "none"):
        return None
    low = op.lower()
    # HUBCO-run chargers at PSO/APL forecourts keep the CPO as operator.
    for pat, name in OPERATOR_ALIASES:
        if re.search(pat, low):
            return name
    return clean_operator(op.strip())


def dist_m(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * 6371008.8 * math.asin(min(1, math.sqrt(h)))


def name_tokens(s):
    return {t for t in re.findall(r"[a-z0-9]+", (s or "").lower()) if len(t) > 2 and t not in {"station", "charging", "charger", "filling", "service", "area", "the", "and", "pvt", "ltd"}}


def is_precise(r):
    cs = (r.get("coord_source") or "").lower()
    notes = (r.get("notes") or "").lower()
    if cs == "approximate" and "evraah" in notes and ("exact" in notes or "point" in notes or "precise" in notes):
        return True  # aggregator-provided exact points labelled approximate
    return cs != "approximate"


def rank(r):
    # Pins confirmed on Google Maps (reviews/photos checked) win: the user
    # wants stations exactly where Google Maps shows them.
    if r.get("_file", "").startswith("gmaps"):
        return -1
    cs = (r.get("coord_source") or "approximate").lower()
    if cs == "approximate" and is_precise(r):
        return 2
    return COORD_RANK.get(cs, 6)


REJECTED = []

# Google Maps rejections that mean "there is no working charger here".
NEGATIVE = re.compile(r"permanently closed|fake|no charger|not installed|not been installed|not in service|no machine|no working|nothing is at|removed", re.I)


def load():
    recs = []
    for f in sorted(SRC.glob("*.json")):
        if f.name == "home_chargers.json":
            # Home-charger classification: "home" verdicts become (or tag)
            # stations; other verdicts don't add anything.
            for r in json.loads(f.read_text(encoding="utf-8")):
                if (r.get("verdict") or "").lower() == "home":
                    r.update({"_file": "gmaps_home", "_home": True, "status": "operational",
                              "coord_source": "google_maps_link", "operator": None})
                    r.setdefault("notes", r.get("evidence"))
                    recs.append(r)
            continue
        try:
            data = json.loads(f.read_text(encoding="utf-8"))
        except Exception as e:  # noqa: BLE001
            print(f"skip {f.name}: {e}", file=sys.stderr)
            continue
        if isinstance(data, dict):  # Google Maps verification files
            for r in data.get("rejected") or []:
                r["_file"] = f.stem
                REJECTED.append(r)
            data = data.get("verified") or []
        for r in data:
            r["_file"] = f.stem
            recs.append(r)
    return recs


def contradicted(m):
    """True when Google Maps reviews say this spot has no working charger.
    Stations that were themselves verified on Google Maps are never dropped."""
    if any(fn.startswith("gmaps") for fn in m["_files"]):
        return None
    for r in REJECTED:
        if not NEGATIVE.search(r.get("reason") or ""):
            continue
        try:
            d = dist_m((m["lat"], m["lng"]), (float(r["lat"]), float(r["lng"])))
        except (KeyError, TypeError, ValueError):
            continue
        if d < 150:
            return r
    return None


def valid(r):
    try:
        lat, lng = float(r["lat"]), float(r["lng"])
    except (KeyError, TypeError, ValueError):
        return False
    if not (PK[0] <= lat <= PK[1] and PK[2] <= lng <= PK[3]):
        return False
    status = (r.get("status") or "unknown").lower()
    if status == "planned":
        return False
    # A registration with only a rough location is too unreliable to send
    # drivers to; it can be added later once confirmed.
    if status == "unknown" and not is_precise(r):
        return False
    return True


def same_station(a, b):
    d = dist_m((a["lat"], a["lng"]), (b["lat"], b["lng"]))
    if d < 60:
        return True
    ta, tb = name_tokens(a.get("name")), name_tokens(b.get("name"))
    overlap = len(ta & tb) / max(1, min(len(ta), len(tb)))
    if d < 250 and overlap >= 0.5:
        return True
    # Same named site where one source has only a rough coordinate.
    if d < 3000 and overlap >= 0.6 and (not is_precise(a) or not is_precise(b)):
        return True
    return False


def merge_group(g):
    g = sorted(g, key=rank)
    best = g[0]
    connectors = {}
    for r in g:
        for c in r.get("connectors") or []:
            key = (c.get("type") or "Other").strip().lower()
            plug = PLUG.get(key) or PLUG["other"]
            cur = connectors.get(plug[1])
            p = c.get("power_kw")
            n = c.get("count")
            if cur is None:
                connectors[plug[1]] = {"t": plug[0], "n": plug[1], "p": p, "q": n or 1, "d": plug[2]}
            else:
                if p and (cur["p"] is None or p > cur["p"]):
                    cur["p"] = p
                if n and n > (cur["q"] or 0):
                    cur["q"] = n
    # A generic 'Other' entry adds nothing once a source names the plug.
    if any(k != "Other" for k in connectors):
        connectors.pop("Other", None)
    home = any(r.get("_home") or r.get("home") for r in g)
    ops = [norm_operator(r.get("operator")) for r in g]
    operator = next((o for o in ops if o), None)
    statuses = [(r.get("status") or "unknown").lower() for r in g]
    status = "operational" if "operational" in statuses else "unknown"
    urls = []
    for r in g:
        for u in r.get("source_urls") or []:
            if u not in urls:
                urls.append(u)
    name = best.get("name") or (operator and f"{operator} charging station") or "EV charging station"
    address = next((r.get("address") for r in g if r.get("address")), None)
    city = next((r.get("city") for r in g if r.get("city")), None)
    hours = next((r.get("hours") for r in g if r.get("hours")), None)
    notes = best.get("notes")
    capacity = sum(c["q"] or 1 for c in connectors.values()) or None
    return {
        "name": name.strip(),
        "lat": round(float(best["lat"]), 6),
        "lng": round(float(best["lng"]), 6),
        "address": address,
        "city": city,
        "operator": operator,
        "connectors": list(connectors.values()),
        "capacity": capacity,
        "status": status,
        "hours": hours,
        "source": "Google Maps (verified)" if best.get("_file", "").startswith("gmaps") else "Volt research",
        "origin": "curated",
        "url": urls[0] if urls else None,
        "approx": not is_precise(best),
        **({"home": True} if home else {}),
        "notes": notes,
        "_sources": len(g),
        "_files": sorted({r["_file"] for r in g}),
    }


def main():
    recs = [r for r in load() if valid(r)]
    recs.sort(key=rank)
    groups = []
    for r in recs:
        for g in groups:
            if any(same_station(r, x) for x in g):
                g.append(r)
                break
        else:
            groups.append([r])
    merged = [merge_group(g) for g in groups]
    dropped = []
    kept = []
    for m in merged:
        r = contradicted(m)
        if r is None:
            kept.append(m)
        else:
            dropped.append(f'{m["name"]} ({m["city"]}): {r["reason"][:70]}')
    merged = kept
    for line in dropped:
        print("dropped:", line, file=sys.stderr)
    merged.sort(key=lambda m: (m["city"] or "~", m["name"]))
    for i, m in enumerate(merged):
        m["id"] = f"pk-{i + 1:04d}"
    stats = {
        "input_records": len(recs),
        "stations": len(merged),
        "approximate": sum(m["approx"] for m in merged),
        "multi_source": sum(m["_sources"] > 1 for m in merged),
        "google_verified": sum(any(fn.startswith("gmaps") for fn in m["_files"]) for m in merged),
        "dropped_by_google": len(dropped),
        "home_chargers": sum(1 for m in merged if m.get("home")),
    }
    by_op = {}
    for m in merged:
        by_op[m["operator"] or "Unknown"] = by_op.get(m["operator"] or "Unknown", 0) + 1
    out = [{k: v for k, v in m.items() if not k.startswith("_")} for m in merged]
    OUT.parent.mkdir(parents=True, exist_ok=True)
    OUT.write_text(json.dumps(out, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(json.dumps(stats))
    print(json.dumps(dict(sorted(by_op.items(), key=lambda kv: -kv[1])), ensure_ascii=False))


if __name__ == "__main__":
    main()
