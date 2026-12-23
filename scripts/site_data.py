#!/usr/bin/env python3
# /// script
# requires-python = ">=3.12"
# dependencies = ["pmtiles==3.4.1"]
# ///
"""Puts the data of the public page into OUT: the published offline files, with
the map cut to the middle of Warsaw.

usage: site_data.py OUT
"""

import gzip
import json
import math
import os
import shutil
import sys
import urllib.request
from pathlib import Path

from pmtiles.reader import MmapSource, Reader, all_tiles
from pmtiles.tile import zxy_to_tileid
from pmtiles.writer import Writer

RELEASES = "https://github.com/kuhyx/osm-transit-planner/releases/download"
LISTING = (
    "https://raw.githubusercontent.com/kuhyx/osm-transit-planner"
    "/offline-3-manifest/manifest.json.gz"
)
# The same box as siteBox in lib/site/site_data.dart.
WEST, SOUTH, EAST, NORTH = 20.85, 52.13, 21.15, 52.33
# Deeper zooms are drawn from these tiles; one more doubles the download.
MAX_ZOOM = 13


def get(url: str, to: Path) -> None:
    part = to.with_name(to.name + ".part")
    with urllib.request.urlopen(url, timeout=120) as answer, part.open("wb") as out:
        shutil.copyfileobj(answer, out)
    part.rename(to)


def tile(longitude: float, latitude: float, zoom: int) -> tuple[int, int]:
    size = 2**zoom
    y = (1 - math.asinh(math.tan(math.radians(latitude))) / math.pi) / 2
    return int((longitude + 180) / 360 * size), int(y * size)


def cut(source: Path, to: Path) -> None:
    with source.open("rb") as raw, to.open("wb") as out:
        read = MmapSource(raw)
        header = Reader(read).header()
        metadata = Reader(read).metadata()
        writer = Writer(out)
        found = []
        for (z, x, y), data in all_tiles(read):
            if z > MAX_ZOOM:
                continue
            (left, top), (right, bottom) = tile(WEST, NORTH, z), tile(EAST, SOUTH, z)
            if left <= x <= right and top <= y <= bottom:
                found.append((zxy_to_tileid(z, x, y), data))
        for number, data in sorted(found):
            writer.write_tile(number, data)
        box = {
            "min_lon_e7": int(WEST * 1e7),
            "min_lat_e7": int(SOUTH * 1e7),
            "max_lon_e7": int(EAST * 1e7),
            "max_lat_e7": int(NORTH * 1e7),
        }
        writer.finalize(header | box, metadata)


def main(out: Path) -> None:
    cache = Path(os.environ.get("XDG_CACHE_HOME", Path.home() / ".cache"))
    cache /= "osm-transit-planner-site"
    cache.mkdir(parents=True, exist_ok=True)
    out.mkdir(parents=True, exist_ok=True)

    listing = cache / "manifest.json.gz"
    get(LISTING, listing)
    manifest = json.loads(gzip.decompress(listing.read_bytes()))
    parts = {
        owner["id"]: owner["parts"]
        for owner in (*manifest["countries"], *manifest["regions"])
    }
    wanted = {
        "map.pmtiles": parts["warsaw"]["map"],
        "warsaw.places": parts["warsaw"]["places"],
        "timetable.bin.gz": parts["warsaw"]["timetable"],
        "trains.bin.gz": parts["poland"]["timetable"],
    }
    # The names of the release say what is inside: a new file has a new name.
    names = {listing.name, *(part["file"] for part in wanted.values())}
    for old in cache.iterdir():
        if old.name not in names:
            old.unlink()
    for name, part in wanted.items():
        kept = cache / part["file"]
        if not kept.exists() or kept.stat().st_size != part["size"]:
            get(f"{RELEASES}/{part['release']}/{part['file']}", kept)
        if name == "map.pmtiles":
            cut(kept, out / name)
        else:
            shutil.copy(kept, out / name)
    # All the page asks: how old the timetables are.
    about = {"timetable": {"date": wanted["timetable.bin.gz"]["date"]}}
    (out / "manifest.json").write_text(json.dumps(about))


if __name__ == "__main__":
    main(Path(sys.argv[1]))
