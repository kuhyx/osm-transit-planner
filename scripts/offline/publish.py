#!/usr/bin/env python3
"""Uploads files for offline use to the GitHub release the app downloads from.

usage: publish.py map|timetable|places FILE

The manifest is uploaded last, so it never promises a file that is not there.
Needs `gh`, logged in. A change of any file format needs a new release tag, here
and in lib/core/offline/downloads.dart: older apps keep reading the old one.
"""

import argparse
import gzip
import json
import subprocess
import tempfile
from datetime import UTC, date, datetime, timedelta
from pathlib import Path

from packing import Reader

TAG = "offline-1"
REPO = "kuhyx/osm-transit-planner"
NOTES = """Maps and timetables of Warsaw and around, for use without the internet. \
The app downloads them by itself.

- `warsaw.pmtiles`, `places.bin.gz`: © OpenStreetMap contributors, ODbL \
(https://www.openstreetmap.org/copyright), made by Protomaps and Geofabrik
- `timetable.bin.gz`: ZTM Warszawa, WKD and PKP PLK, collected at https://mkuran.pl/gtfs/
"""


def gh(*args: str) -> bool:
    return (
        subprocess.run(["gh", "release", *args, "--repo", REPO], check=False).returncode
        == 0
    )


def last_day(path: Path) -> date:
    """The last day a packed timetable knows."""
    data = Reader(gzip.decompress(path.read_bytes()))
    data.text()
    data.number()
    data.text()
    first, count = data.number(), data.number()
    return date(1970, 1, 1) + timedelta(days=first + count - 1)


def entry(part: str, path: Path, today: date) -> dict[str, str | int]:
    about: dict[str, str | int] = {
        "file": path.name,
        "size": path.stat().st_size,
        "date": today.isoformat(),
    }
    if part == "timetable":
        about["until"] = last_day(path).isoformat()
    return about


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("part", choices=["map", "timetable", "places"])
    parser.add_argument("file", type=Path)
    args = parser.parse_args()
    fresh = not gh("view", TAG)
    if fresh and not gh("create", TAG, "--title", "Offline data", "--notes", NOTES):
        raise SystemExit("cannot create the release")
    with tempfile.TemporaryDirectory() as folder:
        manifest = Path(folder) / "manifest.json"
        if not fresh and not gh(
            "download", TAG, "--pattern", manifest.name, "--dir", folder
        ):
            raise SystemExit("cannot read the manifest: the other parts would get lost")
        parts = {} if fresh else json.loads(manifest.read_text())
        parts[args.part] = entry(args.part, args.file, datetime.now(UTC).date())
        manifest.write_text(json.dumps(parts, indent=1))
        for path in (args.file, manifest):
            if not gh("upload", TAG, str(path), "--clobber"):
                raise SystemExit(f"cannot upload {path.name}")


if __name__ == "__main__":
    main()
