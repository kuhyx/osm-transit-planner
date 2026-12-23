"""The regions the app offers for download, and which points are in them."""

import json
import os
import time
import urllib.request
from collections import defaultdict
from functools import cache, cached_property
from itertools import pairwise
from pathlib import Path

FOLDER = Path(__file__).parent
# The edges of an outline are kept by strips of this height, in 1e-5 degrees.
STRIP = 1000
DOWNLOADS = "https://download.geofabrik.de/"
TRIES = 5


def catalogue() -> dict[str, list]:
    """The continents, countries and regions, without what there is to download."""
    everything: dict[str, list] = {"continents": [], "countries": [], "regions": []}
    for path in sorted((FOLDER / "catalogue").glob("*.json")):
        for kind, some in json.loads(path.read_text()).items():
            everything[kind] += some
    return everything


def index() -> bytes:
    for tried in range(TRIES):
        time.sleep(20 * tried)
        try:
            url = DOWNLOADS + "index-v1.json"
            with urllib.request.urlopen(url, timeout=120) as answer:
                return answer.read()
        except OSError as error:
            print(f"{url}: {error}", flush=True)
    raise SystemExit("cannot read the outlines")


@cache
def geofabrik() -> dict[str, dict]:
    """The extracts of Geofabrik, with their outlines. A name like us/texas, which
    is no good for a file, is us-texas here."""
    kept = FOLDER / "outlines/index-v1.json"
    if not kept.exists():
        # Several processes may do this at once.
        part = kept.with_name(f"{kept.name}.{os.getpid()}.part")
        part.write_bytes(index())
        part.rename(kept)
    areas = {}
    for one in json.loads(kept.read_text())["features"]:
        about = one["properties"]
        pbf = about["urls"].get("pbf", "")
        areas[about["id"].replace("/", "-")] = {
            "name": about["name"],
            "parent": about.get("parent"),
            "codes": about.get("iso3166-1:alpha2") or [],
            "pbf": pbf.removeprefix(DOWNLOADS),
            "shape": one["geometry"],
        }
    return areas


def shape_of(region: str) -> dict:
    """The outline as GeoJSON: our own, or Geofabrik's."""
    path = FOLDER / f"outlines/{region}.geojson"
    return (
        json.loads(path.read_text()) if path.exists() else geofabrik()[region]["shape"]
    )


class Outline:
    """The border of a region: rings of (latitude, longitude) in 1e-5 degrees."""

    def __init__(self, polygons: list) -> None:
        self.rings = [
            [(lat * 1e5, lon * 1e5) for lon, lat in ring]
            for polygon in polygons
            for ring in polygon
        ]
        lats, lons = zip(*(p for ring in self.rings for p in ring), strict=True)
        self.south, self.north = min(lats), max(lats)
        self.west, self.east = min(lons), max(lons)

    @classmethod
    def of(cls, region: str) -> "Outline":
        shape = shape_of(region)
        # A plain polygon is one of many.
        nested = shape["type"] == "MultiPolygon"
        return cls(shape["coordinates"] if nested else [shape["coordinates"]])

    @property
    def box(self) -> list[float]:
        """West, south, east, north, in degrees."""
        ends = (self.west, self.south, self.east, self.north)
        return [round(v / 1e5, 5) for v in ends]

    @cached_property
    def _edges(self) -> dict[int, list[tuple]]:
        """The edges by the strips they cross: a point is compared with few."""
        strips = defaultdict(list)
        for ring in self.rings:
            for (y0, x0), (y1, x1) in pairwise(ring):
                low, high = sorted((y0, y1))
                for strip in range(int(low // STRIP), int(high // STRIP) + 1):
                    strips[strip].append((y0, x0, y1, x1))
        return dict(strips)

    def holds(self, at: tuple[int, int]) -> bool:
        lat, lon = at
        if not (self.south <= lat <= self.north and self.west <= lon <= self.east):
            return False
        inside = False
        for y0, x0, y1, x1 in self._edges.get(lat // STRIP, ()):
            if (y0 > lat) != (y1 > lat):
                inside ^= lon < x0 + (lat - y0) * (x1 - x0) / (y1 - y0)
        return inside
