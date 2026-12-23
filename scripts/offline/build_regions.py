#!/usr/bin/env python3
"""Cuts the maps and packs the places of regions, and uploads both.

usage: build_regions.py REGION...

Needs go-pmtiles and `gh`, logged in. A region that fails keeps its old files. The
app sees the new ones after `publish.py manifest`.
"""

import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from collections.abc import Callable
from concurrent.futures import ThreadPoolExecutor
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
# When GitHub runs a job again, what it made before is not older than this.
RECENT = timedelta(days=1)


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


def build(part: str, make: Callable[[str, Path], Path], regions: list[str]) -> list:
    """Makes and uploads one part of all regions; tells which failed."""
    failed = []
    for region in regions:
        began = time.monotonic()
        with tempfile.TemporaryDirectory(dir=".") as folder:
            try:
                publish.upload(part, {region: make(region, Path(folder))})
            except (OSError, subprocess.SubprocessError, SystemExit) as error:
                print(f"{region}: no {part}: {error}")
                failed.append(f"{region} {part}")
        print(f"{region}: {part}, {time.monotonic() - began:.0f} s", flush=True)
    return failed


def main(*regions: str) -> None:
    again = int(os.environ.get("GITHUB_RUN_ATTEMPT", "1")) > 1
    done = publish.made_since(datetime.now(UTC) - RECENT) if again else set()
    parts = {"map": partial(cut, newest_world()), "places": pack}
    # Maps wait for the network and places for the processor.
    with ThreadPoolExecutor() as pool:
        running = [
            pool.submit(
                build, part, make, [r for r in regions if (r, part) not in done]
            )
            for part, make in parts.items()
        ]
    if failed := [one for each in running for one in each.result()]:
        raise SystemExit(f"failed: {', '.join(failed)}")


if __name__ == "__main__":
    main(*sys.argv[1:])
