#!/usr/bin/env python3
"""Uploads files for offline use to the GitHub releases the app downloads from.

usage: publish.py timetables FOLDER | manifest | clean

Every continent has a release for its maps, one for its places and one for its
timetables, as a release holds a thousand files at most. A file tells by its name
what it is and when it was made, so the manifest is made from the list of all files,
the newest of each: several builds may upload at once, and one that failed leaves its
regions as they were. A file less than half as big as the one before is not uploaded,
as something was missing when it was made (FORCE=1 uploads it all the same). `clean`
deletes the older files once nobody can be downloading them any more.

Needs `gh`, logged in. A change of any file format needs a new TAG, here and in
lib/core/offline/downloads.dart: older apps keep reading the old one.
"""

import gzip
import json
import os
import re
import subprocess
import sys
import tempfile
import time
from base64 import b64encode
from collections import defaultdict
from datetime import UTC, date, datetime, timedelta
from functools import cache
from pathlib import Path

from packing import Reader
from regions import catalogue

TAG = "offline-3"
REPO = "kuhyx/osm-transit-planner"
BRANCH = f"{TAG}-manifest"
MANIFEST = "manifest.json.gz"
ENDINGS = {"map": "pmtiles", "timetable": "bin.gz", "places": "places"}
NAME = re.compile(r"(.+)-(map|timetable|places)-(\d{8}-\d{4})(?:-(\d{8}))?\.")
MADE = "%Y%m%d-%H%M"
# Of the catalogue, what the app needs not know.
OURS = {"pbf", "mb", "feeds", "clip"}
# How long files stay after newer ones came.
GRACE = timedelta(days=2)
# Below this many bytes a file may shrink as it likes.
SMALL = 100_000
TRIES = 5
NOTES = """Maps, addresses and timetables by region, for use without the internet. \
The app downloads them by itself.

- `*.pmtiles`, `*.places`: © OpenStreetMap contributors, ODbL \
(https://www.openstreetmap.org/copyright), made by Protomaps and Geofabrik
- `*.bin.gz`: timetables collected by Transitous (https://transitous.org/sources) \
and at https://mkuran.pl/gtfs/
"""


def gh(*args: str) -> str | None:
    """What `gh` says, or None when it fails."""
    done = subprocess.run(["gh", *args], check=False, text=True, stdout=subprocess.PIPE)
    return None if done.returncode else done.stdout


def last_day(path: Path) -> date:
    """The last day a packed timetable knows."""
    data = Reader(gzip.decompress(path.read_bytes()))
    data.text()
    data.number()
    data.text()
    first, count = data.number(), data.number()
    return date(1970, 1, 1) + timedelta(days=first + count - 1)


@cache
def owners() -> dict[str, dict]:
    """The countries and regions of the catalogue, all with their continent."""
    known = catalogue()
    countries = {c["id"]: c for c in known["countries"]}
    regions = {
        r["id"]: {"continent": countries[r["country"]]["continent"]} | r
        if "country" in r
        else r
        for r in known["regions"]
    }
    return countries | regions


@cache
def sizes() -> dict[tuple[str, str], int]:
    """How big the newest file of each region and part is."""
    return {key: files[0]["size"] for key, files in versions(listed()).items()}


def shrunk(part: str, files: dict[str, Path]) -> list[str]:
    """The regions whose new file is so small that something must be missing."""
    if os.environ.get("FORCE"):
        return []
    return [
        region
        for region, path in files.items()
        if (before := sizes().get((region, part), 0)) > SMALL
        and path.stat().st_size * 2 < before
    ]


def upload(part: str, files: dict[str, Path]) -> None:
    """Adds the files of some regions of one continent, under names of their own."""
    bad = shrunk(part, files)
    if good := {region: path for region, path in files.items() if region not in bad}:
        add(part, good)
    if bad:
        raise SystemExit(f"far smaller than before, not uploaded: {', '.join(bad)}")


def add(part: str, files: dict[str, Path]) -> None:
    now = datetime.now(UTC)
    (tag,) = {f"{TAG}-{owners()[region]['continent']}-{part}" for region in files}
    with tempfile.TemporaryDirectory(dir=next(iter(files.values())).parent) as folder:
        named = []
        for region, path in files.items():
            until = f"-{last_day(path):%Y%m%d}" if part == "timetable" else ""
            name = f"{region}-{part}-{now.strftime(MADE)}{until}.{ENDINGS[part]}"
            named.append(Path(folder) / name)
            path.rename(named[-1])
        for path in named:
            send(tag, path)


def upload_timetables(folder: str) -> None:
    """All that build_timetable.py wrote."""
    by_continent = defaultdict(dict)
    for path in sorted(Path(folder).glob("*.bin.gz")):
        region = path.name.removesuffix(".bin.gz")
        by_continent[owners()[region]["continent"]][region] = path
    failed = []
    for files in by_continent.values():
        try:
            upload("timetable", files)
        except SystemExit as error:
            failed.append(str(error))
    if by_continent:
        write_manifest()
    if failed:
        raise SystemExit("\n".join(failed))


@cache
def number_of(tag: str) -> str:
    """The number of a release, which is made when it is not there."""
    for tried in range(TRIES):
        time.sleep(10 * tried)
        found = gh("api", f"repos/{REPO}/releases/tags/{tag}", "--jq", ".id")
        if found:
            return found.strip()
        # Another job may do the same: one of them wins.
        about = ("--title", tag, "--notes", NOTES, "--latest=false")
        gh("release", "create", tag, "--repo", REPO, *about)
    raise SystemExit(f"no release {tag}")


def send(tag: str, path: Path) -> None:
    """Uploads to a release. `gh release upload` asks GitHub four times for each file,
    which has a limit for each hour."""
    where = f"repos/{REPO}/releases/{number_of(tag)}/assets?name={path.name}"
    head = (
        f"Authorization: Bearer {(gh('auth', 'token') or '').strip()}\n"
        "Content-Type: application/octet-stream\n"
    )
    command = ("curl", "-fsS", "-o", "/dev/null", "-X", "POST", "-H", "@-", "-T", path)
    for tried in range(TRIES):
        # GitHub lets nobody upload too many files at once.
        time.sleep(60 * tried)
        url = f"https://uploads.github.com/{where}"
        if not subprocess.run(
            [*command, url], check=False, input=head, text=True
        ).returncode:
            return
        # A part of it may be there, in the way of the next try.
        gh("release", "delete-asset", tag, path.name, "--yes", "--repo", REPO)
    raise SystemExit(f"cannot upload to {tag}")


def listed() -> dict[str, list[dict]]:
    """The files in each release of the app's data, the newest first."""
    fields = "{id, name, size, state, created_at}"
    answer = gh(
        *("api", "--paginate", f"repos/{REPO}/releases?per_page=20", "--jq"),
        f".[] | {{tag: .tag_name, files: [.assets[] | {fields}]}}",
    )
    if answer is None:
        raise SystemExit("cannot read the releases")
    releases = defaultdict(list)
    for one in map(json.loads, answer.splitlines()):
        if one["tag"].startswith(TAG):
            # Builds that began at once made several of one tag, all but one empty.
            releases[one["tag"]] += one["files"]
    for files in releases.values():
        files.sort(key=lambda f: f["name"], reverse=True)
    return dict(releases)


def versions(releases: dict[str, list[dict]]) -> dict[tuple[str, str], list[dict]]:
    """The files of each region and part, the newest first."""
    found = defaultdict(list)
    for tag, files in releases.items():
        for one in files:
            name = NAME.match(one["name"])
            if name and one["state"] == "uploaded":
                region, part, made, until = name.groups()
                about = one | {"release": tag, "made": made, "until": until}
                found[region, part].append(about)
    for some in found.values():
        some.sort(key=lambda f: f["made"], reverse=True)
    return found


def made_since(moment: datetime) -> set[tuple[str, str]]:
    """The regions and parts with a file from after that."""
    found = versions(listed())
    return {
        key for key, files in found.items() if files[0]["made"] >= f"{moment:{MADE}}"
    }


def manifest(releases: dict[str, list[dict]]) -> dict[str, list]:
    """The catalogue with the files there are. A region without a map is left out:
    it would be on the device with a timetable only."""
    parts: dict[str, dict] = defaultdict(dict)
    for (region, part), (newest, *_) in versions(releases).items():
        about = {
            "file": newest["name"],
            "release": newest["release"],
            "size": newest["size"],
            "date": f"{datetime.strptime(newest['made'], MADE):%Y-%m-%dT%H:%M}",
        }
        if newest["until"]:
            about["until"] = date.fromisoformat(newest["until"]).isoformat()
        parts[region][part] = about
    known = catalogue()
    regions = [r for r in known["regions"] if "map" in parts.get(r["id"], ())]
    whole = {r.get("country") for r in regions}
    countries = [c for c in known["countries"] if c["id"] in whole]
    return {"continents": known["continents"]} | {
        kind: [
            {k: v for k, v in one.items() if k not in OURS}
            | {"parts": parts.get(one["id"], {})}
            for one in some
        ]
        for kind, some in (("countries", countries), ("regions", regions))
    }


def write_manifest() -> None:
    """Makes the manifest until no file has come meanwhile: whoever writes it last
    has seen all of them."""
    seen = None
    while seen != (found := versions(releases := listed())):
        seen = found
        made = manifest(releases)
        if not made["regions"]:
            raise SystemExit("nothing uploaded")
        text = json.dumps(made, ensure_ascii=False, separators=(",", ":"))
        put(gzip.compress(text.encode()))
        print(f"{len(made['regions'])} regions, {len(found)} files", flush=True)


def put(content: bytes) -> None:
    """Replaces the manifest, the only file of its branch, which has no history.

    In a release the app would be without one for a minute each time.
    """

    def git(what: str, method: str = "POST", **body: object) -> str | None:
        command = ("gh", "api", "-X", method, f"repos/{REPO}/git/{what}")
        options = (*command, "--input", "-", "--jq", ".sha // .object.sha")
        text = json.dumps(body)
        done = subprocess.run(
            options, check=False, input=text, stdout=subprocess.PIPE, text=True
        )
        return done.stdout.strip() if done.returncode == 0 else None

    for tried in range(TRIES):
        time.sleep(10 * tried)
        blob = git("blobs", content=b64encode(content).decode(), encoding="base64")
        file = {"path": MANIFEST, "mode": "100644", "type": "blob", "sha": blob}
        # Without the network one of these fails. A file whose sha is null is one to
        # delete: going on would leave the app without a manifest.
        tree = blob and git("trees", tree=[file])
        about = "What there is to download"
        commit = tree and git("commits", message=about, tree=tree)
        if commit and (
            git(f"refs/heads/{BRANCH}", "PATCH", sha=commit, force=True)
            or git("refs", ref=f"refs/heads/{BRANCH}", sha=commit)
        ):
            return
    raise SystemExit("cannot write the manifest")


def clean() -> None:
    releases = listed()
    now = datetime.now(UTC)

    def old(one: dict) -> bool:
        return now - datetime.fromisoformat(one["created_at"]) > GRACE

    needed = set()
    for (region, _), files in versions(releases).items():
        # Those from before the first one everybody has had the time to find.
        count = next((i for i, one in enumerate(files) if old(one)), len(files)) + 1
        needed |= {one["name"] for one in files[:count] if region in owners()}
    for files in releases.values():
        for one in files:
            if one["name"] not in needed and old(one):
                print(f"deleting {one['name']}")
                gh("api", "-X", "DELETE", f"repos/{REPO}/releases/assets/{one['id']}")


if __name__ == "__main__":
    commands = {
        "timetables": upload_timetables,
        "manifest": write_manifest,
        "clean": clean,
    }
    commands[sys.argv[1]](*sys.argv[2:])
