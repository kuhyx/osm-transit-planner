#!/usr/bin/env python3
"""Gets the timetables of some countries collected by Transitous, only the changed
ones.

usage: fetch_feeds.py FEEDS COUNTRY...

A feed that cannot be had stays as it was the last time. FEEDS/lasting.txt names
those that are still right after their last day, as Transitous found.
"""

import os
import re
import sys
import time
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from email.utils import formatdate, parsedate_to_datetime
from http.client import HTTPException
from pathlib import Path
from urllib.parse import quote, unquote

from regions import catalogue

SOURCE = "https://api.transitous.org/gtfs/"
FEED = re.compile(r'href="([^"/]+\.gtfs\.zip)".*?(\d+)\s*$', re.MULTILINE)
LASTING = re.compile(r"path: (\S+\.gtfs\.zip)\n +extend_calendar: true")
# With the numbers and platforms of the trains, which that of Transitous has not.
BETTER = {
    "pl_Polish-Trains.gtfs.zip": "https://mkuran.pl/gtfs/polish_trains.zip",
}
# Seconds before each try: a name not found or a dropped line is fine at once, a
# server that turns us away needs longer.
WAITS = (0, 1, 20, 40)
# Most feeds are small: one after the other nearly all the time went to asking.
AT_ONCE = 6
HEADERS = {"User-Agent": "osm-transit-planner/0.1.0 (+https://github.com/kuhyx)"}


def is_of(feed: str, country: dict) -> bool:
    """Whether a feed, like de_DELFI.gtfs.zip or us-ca_BART.gtfs.zip, is of there."""
    code = feed.split("_")[0].split("-")[0]
    everywhere = code == "eu" and country["continent"] == "europe"
    return everywhere or code in country["feeds"]


def ask(url: str, since: float | None = None) -> tuple[bytes, str]:
    headers = dict(HEADERS)
    if since is not None:
        headers["If-Modified-Since"] = formatdate(since, usegmt=True)
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=300) as answer:
        return answer.read(), answer.headers["Last-Modified"]


def fetch(name: str, to: Path) -> str:
    for wait in WAITS:
        time.sleep(wait)
        try:
            data, changed = ask(
                BETTER.get(name) or SOURCE + quote(name),
                to.stat().st_mtime if to.exists() else None,
            )
            break
        except (OSError, HTTPException) as error:
            code = getattr(error, "code", None)
            if code == 304:
                return "same"
            print(f"{name}: {error!r}", flush=True)
            if code == 404:
                return "failed"
    else:
        return "failed"
    part = to.with_name(to.name + ".part")
    part.write_bytes(data)
    stamp = parsedate_to_datetime(changed).timestamp()
    part.rename(to)
    os.utime(to, (stamp, stamp))
    return "new"


def listed() -> dict[str, int]:
    """All feeds, with their size in bytes."""
    # Some names are cut in the middle of a letter; the links are plain ASCII.
    listing = ask(SOURCE)[0].decode(errors="replace")
    feeds = {unquote(name): int(size) for name, size in FEED.findall(listing)}
    if not feeds:
        raise SystemExit("no timetables listed")
    return feeds


def main(out: Path, *wanted: str) -> None:
    out.mkdir(parents=True, exist_ok=True)
    known = catalogue()
    countries = [
        c for c in (*known["countries"], *known["regions"]) if c["id"] in wanted
    ]
    lasting = LASTING.findall(ask(SOURCE + "config.yml")[0].decode())
    if not lasting:
        raise SystemExit("no lasting timetables named")
    (out / "lasting.txt").write_text("\n".join(lasting))
    names = {n for n in listed() if any(is_of(n, c) for c in countries)}
    for old in out.glob("*.zip"):
        if old.name not in names:
            old.unlink()
    with ThreadPoolExecutor(AT_ONCE) as pool:
        results = list(pool.map(lambda name: fetch(name, out / name), sorted(names)))
    print({r: results.count(r) for r in set(results)})


if __name__ == "__main__":
    main(Path(sys.argv[1]), *sys.argv[2:])
