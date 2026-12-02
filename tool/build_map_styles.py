"""Builds Volt's bundled MapLibre styles from OpenFreeMap's "Liberty" style.

  * volt_day.json   - Liberty (colourful, clear road hierarchy, 3D buildings)
                      with small readability tweaks.
  * volt_night.json - the same detailed layer set recoloured for dark mode:
                      roads get a clear brightness hierarchy, motorways are
                      amber, buildings and labels stay readable.
  * volt_satellite.json - Esri imagery + road and label overlays.

    python tool/build_map_styles.py
"""
import copy
import json
import re
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets" / "map"
LIBERTY = "https://tiles.openfreemap.org/styles/liberty"


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": "VoltEV/1.0 (style build)"})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.loads(r.read().decode("utf-8"))


# --------------------------------------------------------------------- night
BG = "#0d1218"
HALO = "#0b0f14"

ROAD = {
    "casing": "#070a0e",
    "path": "#2b3441",
    "service": "#28313d",
    "minor": "#34404e",
    "secondary": "#4b5869",
    "primary": "#617084",
    "motorway": "#b98c4c",
    "motorway_casing": "#4d3a20",
    "motorway_link": "#a07a44",
    "rail": "#3d4652",
}


def night_color(layer_id, ltype, key):
    """Colour for a paint key of a Liberty layer in dark mode (None = keep)."""
    i = layer_id
    if ltype == "background":
        return BG
    if key in ("text-halo-color",):
        return HALO
    if ltype == "symbol" and key == "text-color":
        if i.startswith("label_city") or i.startswith("label_country"):
            return "#eef2f6"
        if i.startswith("label_town"):
            return "#dde3ea"
        if i.startswith("label_village"):
            return "#c6cfd9"
        if i.startswith("label_"):
            return "#aab5c1"
        if "water" in i:
            return "#6f9cc4"
        if i.startswith("highway-name"):
            return "#aeb8c3"
        if i.startswith("poi") or i == "airport":
            return "#9aa6b3"
        return "#b4bec9"
    if i == "park":
        return "#122a1f"
    if i == "park_outline":
        return "#18382a"
    if i.startswith("landuse_residential"):
        return "rgba(30,38,48,0.55)"
    if i == "landcover_wood":
        return "rgba(22,52,36,0.55)"
    if i == "landcover_grass":
        return "rgba(24,56,38,0.45)"
    if i == "landcover_ice":
        return "#1c2630"
    if i == "landcover_sand":
        return "#2a291e"
    if i in ("landuse_pitch", "landuse_track"):
        return "#173023"
    if i == "landuse_cemetery":
        return "#16271b"
    if i == "landuse_hospital":
        return "#2b1b24"
    if i == "landuse_school":
        return "#23271b"
    if i.startswith("waterway"):
        return "#1f4a6e"
    if i == "water":
        return "#0f2a40"
    if i == "aeroway_fill":
        return "#1a2129"
    if i.startswith("aeroway"):
        return "#2b3440"
    if i == "building":
        return "#1f2732"
    if i == "building-3d":
        return "#283240"
    if i.startswith("boundary"):
        return "#566170"
    # roads, tunnels and bridges
    if "rail" in i:
        return ROAD["rail"]
    if "casing" in i:
        return ROAD["motorway_casing"] if "motorway" in i and "link" not in i else ROAD["casing"]
    if "path" in i or "pedestrian" in i:
        return ROAD["path"]
    if "service" in i or "track" in i:
        return ROAD["service"]
    if "motorway_link" in i:
        return ROAD["motorway_link"]
    if "motorway" in i:
        return ROAD["motorway"]
    if "trunk" in i or "primary" in i:
        return ROAD["primary"]
    if "secondary" in i or "tertiary" in i or i.endswith("_link") or i == "road_link":
        return ROAD["secondary"]
    if "minor" in i or "street" in i:
        return ROAD["minor"]
    if i == "road_area_pattern":
        return None
    return None


def build_night(lib):
    s = copy.deepcopy(lib)
    s["name"] = "Volt Night"
    for layer in s["layers"]:
        ltype, lid = layer["type"], layer["id"]
        paint = layer.setdefault("paint", {})
        if ltype == "raster":  # natural-earth relief: keep it faint
            paint["raster-opacity"] = 0.12
            paint["raster-brightness-max"] = 0.35
            continue
        if lid == "road_area_pattern":
            layer.setdefault("layout", {})["visibility"] = "none"
            continue
        for key in list(paint.keys()):
            if key.endswith("-color"):
                c = night_color(lid, ltype, key)
                if c is not None:
                    paint[key] = c
        if ltype == "symbol" and "text-color" in paint:
            paint["text-halo-color"] = HALO
            paint["text-halo-width"] = 1.4
        if ltype == "symbol" and lid.startswith("poi"):
            paint["icon-opacity"] = 0.8
        if lid == "building-3d":
            paint["fill-extrusion-opacity"] = 0.85
        if lid == "building":
            paint["fill-outline-color"] = "#2a3441"
    return s


# ----------------------------------------------------------------------- day
def build_day(lib):
    s = copy.deepcopy(lib)
    s["name"] = "Volt Day"
    for layer in s["layers"]:
        lid, paint = layer["id"], layer.setdefault("paint", {})
        # Slightly stronger casings so minor streets separate from the ground.
        if lid in ("road_minor_casing", "road_service_track_casing", "bridge_street_casing"):
            paint["line-color"] = "#c2bfbb"
        if lid == "building":
            paint["fill-outline-color"] = "#cfc8bf"
        if lid == "building-3d":
            paint["fill-extrusion-opacity"] = 0.75
        if layer["type"] == "symbol" and "text-halo-color" in paint:
            paint["text-halo-width"] = max(paint.get("text-halo-width", 1) if isinstance(paint.get("text-halo-width"), (int, float)) else 1, 1.3)
    return s


# ----------------------------------------------------------------- satellite
def build_satellite(lib):
    esri = "https://server.arcgisonline.com/ArcGIS/rest/services"
    return {
        "version": 8,
        "name": "Volt Satellite",
        "glyphs": lib["glyphs"],
        "sources": {
            "imagery": {"type": "raster", "tiles": [f"{esri}/World_Imagery/MapServer/tile/{{z}}/{{y}}/{{x}}"],
                        "tileSize": 256, "maxzoom": 19, "attribution": "© Esri, Maxar, Earthstar Geographics"},
            "roads": {"type": "raster", "tiles": [f"{esri}/Reference/World_Transportation/MapServer/tile/{{z}}/{{y}}/{{x}}"],
                      "tileSize": 256, "maxzoom": 19},
            "labels": {"type": "raster", "tiles": [f"{esri}/Reference/World_Boundaries_and_Places/MapServer/tile/{{z}}/{{y}}/{{x}}"],
                       "tileSize": 256, "maxzoom": 19},
        },
        "layers": [
            {"id": "background", "type": "background", "paint": {"background-color": "#0b0f0b"}},
            {"id": "imagery", "type": "raster", "source": "imagery"},
            {"id": "roads", "type": "raster", "source": "roads", "paint": {"raster-opacity": 0.85}},
            {"id": "labels", "type": "raster", "source": "labels"},
        ],
    }


def main():
    lib = fetch(LIBERTY)
    OUT.mkdir(parents=True, exist_ok=True)
    for name, style in (("volt_day", build_day(lib)), ("volt_night", build_night(lib)), ("volt_satellite", build_satellite(lib))):
        (OUT / f"{name}.json").write_text(json.dumps(style, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        print(name, len(style["layers"]), "layers")


if __name__ == "__main__":
    sys.exit(main())
