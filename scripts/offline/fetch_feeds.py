#!/usr/bin/env python3
"""Gets the timetables of Poland collected by Transitous, only the changed ones.

usage: fetch_feeds.py FEEDS

The trains are left out: mkuran.pl has them with their numbers and platforms.
A feed that cannot be had stays as it was the last time.
"""

import os
import re
import sys
import urllib.error
import urllib.request
from email.utils import formatdate, parsedate_to_datetime
from pathlib import Path
from urllib.parse import quote, unquote

SOURCE = "https://api.transitous.org/gtfs/"
FEED = re.compile(r'href="(pl_[^"/]+\.gtfs\.zip)"')
TRAINS = "pl_Polish-Trains.gtfs.zip"
HEADERS = {"User-Agent": "osm-transit-planner/0.1.0 (+https://github.com/kuhyx)"}


def ask(url: str, since: float | None = None) -> tuple[bytes, str]:
    headers = dict(HEADERS)
    if since is not None:
        headers["If-Modified-Since"] = formatdate(since, usegmt=True)
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=120) as answer:
        return answer.read(), answer.headers["Last-Modified"]


def fetch(name: str, to: Path) -> str:
    try:
        data, changed = ask(
            SOURCE + quote(name), to.stat().st_mtime if to.exists() else None
        )
    except urllib.error.HTTPError as error:
        if error.code == 304:
            return "same"
        print(f"{name}: {error}")
        return "failed"
    except OSError as error:
        print(f"{name}: {error}")
        return "failed"
    part = to.with_name(to.name + ".part")
    part.write_bytes(data)
    stamp = parsedate_to_datetime(changed).timestamp()
    part.rename(to)
    os.utime(to, (stamp, stamp))
    return "new"


def main(out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    # Some names are cut in the middle of a letter; the links are plain ASCII.
    listing = ask(SOURCE)[0].decode(errors="replace")
    names = {unquote(name) for name in FEED.findall(listing)} - {TRAINS}
    if not names:
        raise SystemExit("no timetables listed")
    for old in out.glob("*.zip"):
        if old.name not in names:
            old.unlink()
    results = [fetch(name, out / name) for name in sorted(names)]
    print({r: results.count(r) for r in set(results)})


if __name__ == "__main__":
    main(Path(sys.argv[1]))
