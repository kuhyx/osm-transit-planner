#!/usr/bin/env python3
"""Packs GTFS timetables into the files the app plans trips with offline.

usage: build_timetable.py FEEDS OUT COUNTRY...

Writes OUT/ID.bin.gz for each region of these countries, from their feeds in the
folder FEEDS, and one for the country. A region keeps every trip that calls inside
it, at its full length; trains that call in several regions are in the file of the
country, which comes with any of them. The same trip on many days is stored once,
with the days it runs as bits.
"""

import csv
import sys
import zipfile
from concurrent.futures import ProcessPoolExecutor
from datetime import date, timedelta
from pathlib import Path

from fetch_feeds import is_of
from regions import catalogue
from timetables import Timetables
from write_timetable import write

# How many days from today a file reaches at most.
REACH = 60


def order(path: Path) -> tuple[bool, int]:
    """Of two feeds with the same trip the first is taken: one that knows the way
    of its lines, or the bigger one."""
    with zipfile.ZipFile(path) as feed:
        return "shapes.txt" not in feed.namelist(), -path.stat().st_size


def pack(country: str, regions: list[dict], feeds: list[Path], out: Path) -> str:
    today = date.today()
    first, last = today - timedelta(days=1), today + timedelta(days=REACH)
    table = Timetables(regions, first.toordinal(), last.toordinal())
    said = []
    lasting = (feeds[0].parent / "lasting.txt").read_text().split() if feeds else []
    for path in sorted(feeds, key=order):
        try:
            with zipfile.ZipFile(path) as feed:
                table.add(feed, lasting=path.name in lasting)
        except (ValueError, LookupError, csv.Error, zipfile.BadZipFile) as error:
            # What was read until then is good.
            said.append(f"::warning::{path.name}: {error!r}")
    files = table.files()
    for region in [r["id"] for r in regions] + [""] * (len(regions) > 1):
        name = region or country
        if region not in files:
            said.append(f"{name}: nothing runs")
            continue
        packed, about = write(table, files.pop(region))
        data = packed.gzipped()
        (out / f"{name}.bin.gz").write_bytes(data)
        said.append(f"{name}: {about}, {len(data)} bytes")
    return "\n".join(said)


def main(feeds: Path, out: Path, *wanted: str) -> None:
    out.mkdir(parents=True, exist_ok=True)
    known_ones = catalogue()
    with ProcessPoolExecutor() as pool:
        jobs, failed = {}, []
        for country in wanted:
            (one,) = (
                c
                for c in (*known_ones["countries"], *known_ones["regions"])
                if c["id"] == country
            )
            inner = [r for r in known_ones["regions"] if r.get("country") == country]
            own = [p for p in feeds.glob("*.zip") if is_of(p.name, one)]
            jobs[country] = pool.submit(pack, country, inner or [one], own, out)
        for country, job in jobs.items():
            if error := job.exception():
                failed.append(f"{country}: {error!r}")
            else:
                print(job.result(), flush=True)
    if failed:
        raise SystemExit("\n".join(failed))


if __name__ == "__main__":
    main(*map(Path, sys.argv[1:3]), *sys.argv[3:])
