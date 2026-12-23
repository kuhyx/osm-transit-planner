"""The regions the app offers for download, and which points are in them."""

import json
from itertools import pairwise
from pathlib import Path

FOLDER = Path(__file__).parent


def catalogue() -> dict[str, list]:
    """The countries and regions, without what there is to download."""
    return json.loads((FOLDER / "regions.json").read_text())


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
        path = FOLDER / f"outlines/{region}.geojson"
        return cls(json.loads(path.read_text())["coordinates"])

    @property
    def box(self) -> list[float]:
        """West, south, east, north, in degrees."""
        ends = (self.west, self.south, self.east, self.north)
        return [round(v / 1e5, 5) for v in ends]

    def holds(self, at: tuple[int, int]) -> bool:
        lat, lon = at
        if not (self.south <= lat <= self.north and self.west <= lon <= self.east):
            return False
        inside = False
        for ring in self.rings:
            for (y0, x0), (y1, x1) in pairwise(ring):
                if (y0 > lat) != (y1 > lat):
                    inside ^= lon < x0 + (lat - y0) * (x1 - x0) / (y1 - y0)
        return inside
