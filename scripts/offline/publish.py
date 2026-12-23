#!/usr/bin/env python3
"""Uploads files for offline use to the GitHub release the app downloads from.

usage: publish.py upload PART REGION FILE --out ENTRIES
       publish.py merge ENTRIES

`upload` adds a file under a name of its own and notes it in the folder ENTRIES;
`merge` then writes the manifest from all notes. A part without a note, because
its job failed, stays as it was. The manifest is uploaded last, so it never
promises a file that is not there. Files the manifest before named stay one more
round: somebody may be downloading them.

Needs `gh`, logged in. A change of any file format needs a new release tag, here
and in lib/core/offline/downloads.dart: older apps keep reading the old one.
"""

import argparse
import gzip
import json
import shutil
import subprocess
import tempfile
from datetime import UTC, date, datetime, timedelta
from pathlib import Path

from packing import Reader
from regions import Outline, catalogue

TAG = "offline-2"
REPO = "kuhyx/osm-transit-planner"
MANIFEST = "manifest.json"
ENDINGS = {"map": "pmtiles", "timetable": "bin.gz", "places": "places"}
NOTES = """Maps, addresses and timetables by region, for use without the internet. \
The app downloads them by itself.

- `*.pmtiles`, `*.places`: © OpenStreetMap contributors, ODbL \
(https://www.openstreetmap.org/copyright), made by Protomaps and Geofabrik
- `*.bin.gz`: timetables collected by Transitous (https://transitous.org/sources) \
and at https://mkuran.pl/gtfs/
"""


def gh(*args: str, read: bool = False) -> str | None:
    """What `gh release` says, or None when it fails."""
    done = subprocess.run(
        ["gh", "release", *args, "--repo", REPO],
        check=False,
        text=True,
        stdout=subprocess.PIPE if read else None,
    )
    return None if done.returncode else done.stdout or ""


def last_day(path: Path) -> date:
    """The last day a packed timetable knows."""
    data = Reader(gzip.decompress(path.read_bytes()))
    data.text()
    data.number()
    data.text()
    first, count = data.number(), data.number()
    return date(1970, 1, 1) + timedelta(days=first + count - 1)


def upload(part: str, region: str, path: Path, out: Path, now: datetime) -> None:
    name = f"{region}-{part}-{now:%Y%m%d-%H%M}.{ENDINGS[part]}"
    about = {
        "file": name,
        "size": path.stat().st_size,
        "date": f"{now:%Y-%m-%dT%H:%M}",
    }
    if part == "timetable":
        about["until"] = last_day(path).isoformat()
    with tempfile.TemporaryDirectory() as folder:
        named = Path(folder) / name
        shutil.copy(path, named)
        if gh("upload", TAG, str(named), "--clobber") is None:
            raise SystemExit(f"cannot upload {name}")
    out.mkdir(parents=True, exist_ok=True)
    note = {"region": region, "part": part, "about": about}
    (out / f"{region}-{part}.json").write_text(json.dumps(note))


def names(manifest: dict[str, list]) -> set[str]:
    return {
        about["file"]
        for owner in (*manifest["countries"], *manifest["regions"])
        for about in owner["parts"].values()
    }


def merged(before: dict[str, list], notes: list[dict]) -> dict[str, list]:
    """The catalogue with the parts of before, and the new ones instead."""
    parts: dict[str, dict] = {
        owner["id"]: dict(owner["parts"])
        for owner in (*before["countries"], *before["regions"])
    }
    for note in notes:
        parts.setdefault(note["region"], {})[note["part"]] = note["about"]
    return {
        kind: [
            owner | {"box": Outline.of(owner["id"]).box, "parts": parts[owner["id"]]}
            for owner in owners
            if parts.get(owner["id"])
        ]
        for kind, owners in catalogue().items()
    }


def merge(entries: Path) -> None:
    notes = [json.loads(p.read_text()) for p in sorted(entries.rglob("*.json"))]
    if not notes:
        raise SystemExit("nothing new")
    listed = gh("view", TAG, "--json", "assets", "--jq", ".assets[].name", read=True)
    if listed is None:
        raise SystemExit("cannot read the release")
    assets = set(listed.split())
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / MANIFEST
        before: dict[str, list] = {"countries": [], "regions": []}
        if MANIFEST in assets:
            if gh("download", TAG, "--pattern", MANIFEST, "--dir", folder) is None:
                raise SystemExit("cannot read the manifest: old parts would get lost")
            before = json.loads(path.read_text())
        after = merged(before, notes)
        path.write_text(json.dumps(after, indent=1, ensure_ascii=False))
        if gh("upload", TAG, str(path), "--clobber") is None:
            raise SystemExit("cannot upload the manifest")
    for name in sorted(assets - names(before) - names(after) - {MANIFEST}):
        gh("delete-asset", TAG, name, "--yes")
    print(f"{len(notes)} new parts, {len(names(after))} in all")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    one = commands.add_parser("upload")
    one.add_argument("part", choices=ENDINGS)
    one.add_argument("region")
    one.add_argument("file", type=Path)
    one.add_argument("--out", type=Path, required=True)
    commands.add_parser("merge").add_argument("entries", type=Path)
    args = parser.parse_args()
    if gh("view", TAG, read=True) is None:
        # Several jobs may try at once: one of them wins.
        gh("create", TAG, "--title", "Offline data", "--notes", NOTES)
    if args.command == "merge":
        merge(args.entries)
    else:
        upload(args.part, args.region, args.file, args.out, datetime.now(UTC))


if __name__ == "__main__":
    main()
