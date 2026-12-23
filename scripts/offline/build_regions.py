#!/usr/bin/env python3
"""Cuts the maps and packs the places of regions, and uploads both.

usage: build_regions.py REGION...

Needs go-pmtiles and `gh`, logged in. A region that fails keeps its old files.
"""

import json
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from datetime import UTC, datetime, timedelta
from functools import partial
from pathlib import Path

import publish
from regions import DOWNLOADS, shape_of

WORLD = "https://build.protomaps.com/{:%Y%m%d}.pmtiles"
# A release takes files up to 2 GiB. A map of a bigger region has everything but the
# closest zoom.
LIMIT = 2**31
ZOOMS = (15, 14, 13)
# The server turns away what does not say who it is.
HEADERS = {"User-Agent": "osm-transit-planner (+https://github.com/kuhyx)"}
CURL = (
    *("curl", "-fsSL", "--retry", "8", "--retry-all-errors", "--retry-delay", "20"),
    # A connection may go silent without an end.
    *("--connect-timeout", "30", "--speed-limit", "50000", "--speed-time", "60"),
)
# In seconds; most maps take one minute.
PATIENCE = 3600


def newest_world() -> str:
    for days in range(6):
        url = WORLD.format(datetime.now(UTC) - timedelta(days=days))
        request = urllib.request.Request(url, headers=HEADERS, method="HEAD")
        try:
            with urllib.request.urlopen(request, timeout=60):
                return url
        except urllib.error.HTTPError:
            continue
    raise SystemExit("no map of the world")


def cut(world: str, region: str, folder: Path) -> Path:
    outline, out = folder / "outline.geojson", folder / "map.pmtiles"
    outline.write_text(json.dumps(shape_of(region)))
    for zoom in ZOOMS:
        options = (f"--region={outline}", f"--maxzoom={zoom}")
        command = ("go-pmtiles", "extract", world, out, *options)
        subprocess.run(command, check=True, timeout=PATIENCE)
        if out.stat().st_size < LIMIT:
            break
    return out


def pack(region: str, folder: Path) -> Path:
    extract, out = folder / "region.osm.pbf", folder / "packed.places"
    url = DOWNLOADS + publish.owners()[region]["pbf"]
    subprocess.run([*CURL, "-o", extract, url], check=True)
    # In a process of its own, for its memory to be free again.
    script = Path(__file__).with_name("build_places.py")
    subprocess.run([sys.executable, script, region, extract, out], check=True)
    return out


def main(*regions: str) -> None:
    world, failed = newest_world(), []
    for region in regions:
        for part, make in (("map", partial(cut, world)), ("places", pack)):
            began = time.monotonic()
            with tempfile.TemporaryDirectory(dir=".") as folder:
                try:
                    publish.upload(part, {region: make(region, Path(folder))})
                except (OSError, subprocess.SubprocessError, SystemExit) as error:
                    print(f"{region}: no {part}: {error}")
                    failed.append(region)
            print(f"{region}: {part}, {time.monotonic() - began:.0f} s", flush=True)
    publish.write_manifest()
    if failed:
        raise SystemExit(f"failed: {' '.join(failed)}")


if __name__ == "__main__":
    main(*sys.argv[1:])
