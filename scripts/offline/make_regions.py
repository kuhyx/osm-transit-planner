#!/usr/bin/env python3
"""Writes the folder catalogue: every country and region the app offers for download.

usage: make_regions.py   (after a change here, or when Geofabrik has new extracts)

Geofabrik's extracts decide how the world is divided: a country is one region, or
has the regions Geofabrik cut it into. England is too big for one: its counties
are regions of the United Kingdom. Names of countries come from Unicode's CLDR,
the others from names.txt.
"""

import json
import time
import urllib.request
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor

from regions import DOWNLOADS, FOLDER, Outline, geofabrik

CLDR = (
    "https://raw.githubusercontent.com/unicode-org/cldr-json/main/cldr-json/"
    "cldr-localenames-full/main/{}/territories.json"
)
CONTINENTS = {
    "europe": ("Europa", "Europe"),
    "asia": ("Azja", "Asia"),
    "africa": ("Afryka", "Africa"),
    "north-america": ("Ameryka Północna", "North America"),
    "central-america": ("Ameryka Środkowa i Karaiby", "Central America, Caribbean"),
    "south-america": ("Ameryka Południowa", "South America"),
    "australia-oceania": ("Australia i Oceania", "Australia and Oceania"),
    "antarctica": ("Antarktyda", "Antarctica"),
}
# Extracts made of others.
COMPOSITE = {
    *("dach", "alps", "sea", "great-britain", "britain-and-ireland"),
    *("us-south", "us-west", "us-midwest", "us-northeast", "us-pacific"),
    *("south-africa-and-lesotho", "crimean-fed-district"),
}
# Where they belong here, though Geofabrik has them in another country or region.
ELSEWHERE = {
    "bermuda": "north-america",
    "falklands": "south-america",
    "guadeloupe": "central-america",
    "martinique": "central-america",
    "guyane": "south-america",
    "mayotte": "africa",
    "reunion": "africa",
    "kaliningrad": "russia",
}
# The bigger region that has all of this one.
WITHIN = {
    "berlin": "brandenburg",
    "bremen": "niedersachsen",
    "praha": "stredocesky",
    "beijing": "hebei",
    "tianjin": "hebei",
    "hong-kong": "guangdong",
    "macau": "guangdong",
    "act": "new-south-wales",
    "kaliningrad": "northwestern-fed-district",
}
# The first letters of the feeds at Transitous, where they are not the ISO code.
FEEDS = {
    "azores": ["pt"],
    "bermuda": ["bm"],
    "canary-islands": ["es"],
    "china": ["cn", "hk", "mo"],
    "falklands": ["fk"],
    "gcc-states": ["qa", "ae", "om", "bh", "kw", "sa"],
    "guadeloupe": ["gp", "fr"],
    "guernsey-jersey": ["gg", "je", "gb"],
    "guyane": ["gf", "fr"],
    "ireland-and-northern-ireland": ["ie", "gb"],
    "isle-of-man": ["im", "gb"],
    "italy": ["it", "sm", "va"],
    "liechtenstein": ["li", "ch"],
    "kosovo": ["xk"],
    "martinique": ["mq", "fr"],
    "mayotte": ["yt", "fr"],
    "monaco": ["mc", "fr"],
    "morocco": ["ma", "eh"],
    "reunion": ["re", "fr"],
    "russia": ["ru"],
    "united-kingdom": ["gb"],
    "us": ["us", "pr"],
    "american-oceania": ["as", "gu", "mp", "us"],
    "caribbean": ["bb", "tt", "aw", "cw", "ky", "ag", "lc", "gd", "vc", "dm", "kn"],
}
# Islands Geofabrik has only in its extract of all of Central America:
# west, south, east, north.
CARIBBEAN = [
    (-81.5, 19.2, -79.7, 19.8),
    (-72.6, 21.1, -71.0, 22.0),
    (-64.9, 16.6, -61.5, 18.8),
    (-61.6, 15.15, -61.2, 15.7),
    (-62.0, 11.6, -59.3, 14.15),
    (-61.95, 10.0, -60.4, 11.5),
    (-70.2, 11.95, -68.1, 12.7),
]


def cldr(language: str) -> dict[str, str]:
    with urllib.request.urlopen(CLDR.format(language), timeout=60) as answer:
        names = json.load(answer)["main"][language]
    return names["localeDisplayNames"]["territories"]


def megabytes(region: dict) -> int:
    request = urllib.request.Request(DOWNLOADS + region["pbf"], method="HEAD")
    for last in (False, False, True):
        try:
            with urllib.request.urlopen(request, timeout=60) as answer:
                return round(int(answer.headers["Content-Length"]) / 1e6)
        except OSError:
            if last:
                raise
            time.sleep(5)
    raise AssertionError


def box_of(shape: dict) -> list[float]:
    return Outline(shape["coordinates"]).box


def island(west: float, south: float, east: float, north: float) -> list:
    corners = [(west, south), (east, south), (east, north), (west, north)]
    return [[list(c) for c in (*corners, corners[0])]]


def main() -> None:
    kept = json.loads((FOLDER / "catalogue/poland.json").read_text())["regions"]
    known = {o["id"]: o["name"] for o in kept}
    languages = {language: cldr(language) for language in ("pl", "en")}
    for line in (FOLDER / "names.txt").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        key, names = line.split(": ", 1)
        pl, _, en = names.partition(" | ")
        known[key] = {"pl": pl} | ({"en": en} if en else {})

    areas = geofabrik()
    children = defaultdict(list)
    for key, area in areas.items():
        parent = area["parent"]
        if key not in COMPOSITE:
            children[ELSEWHERE.get(key, parent)].append(key)
    children["europe"].append("russia")

    def about(key: str, *, by_code: bool) -> dict:
        area = areas[key]
        codes = area["codes"]
        name = {"pl": area["name"], "en": area["name"]}
        if by_code and len(codes) == 1:
            name = {n: names[codes[0]] for n, names in languages.items()}
        return {
            "id": key,
            "name": name | known.get(key, {}),
            "box": box_of(area["shape"]),
            "pbf": area["pbf"],
        }

    countries, regions = [], []
    for continent in CONTINENTS:
        for key in sorted(children[continent]) or [continent]:
            codes = [c.lower() for c in areas[key]["codes"]]
            here = {"continent": continent, "feeds": FEEDS.get(key, codes)}
            inner = [
                part
                for child in sorted(children[key])
                for part in (sorted(children[child]) if child == "england" else [child])
            ]
            if key == "poland":
                one = about(key, by_code=True)
                del one["pbf"]
                countries.append(one | here)
                for region in kept:
                    source = region.get("within", region["id"])
                    box = Outline.of(region["id"]).box
                    regions.append(
                        region
                        | {"box": box, "pbf": areas[source]["pbf"]}
                        | ({"clip": True} if "within" in region else {})
                    )
            elif inner:
                one = about(key, by_code=True)
                del one["pbf"]
                countries.append(one | here)
                regions += [
                    about(part, by_code=False)
                    | {"country": key}
                    | ({"within": WITHIN[part]} if part in WITHIN else {})
                    for part in inner
                ]
            else:
                regions.append(about(key, by_code=True) | here | {"single": True})
        if continent == "central-america":
            shape = {"type": "MultiPolygon"}
            shape["coordinates"] = [island(*box) for box in CARIBBEAN]
            (FOLDER / "outlines/caribbean.geojson").write_text(json.dumps(shape))
            regions.append(
                {
                    "id": "caribbean",
                    "name": known["caribbean"],
                    "box": box_of(shape),
                    "pbf": areas["central-america"]["pbf"],
                    "clip": True,
                    "continent": continent,
                    "feeds": FEEDS["caribbean"],
                    "single": True,
                }
            )
    with ThreadPoolExecutor(4) as pool:
        for region, size in zip(regions, pool.map(megabytes, regions), strict=True):
            region["mb"] = size
    continents = [
        {"id": key, "name": {"pl": pl, "en": en}}
        for key, (pl, en) in CONTINENTS.items()
    ]
    # A file for each continent and each country with regions.
    files = {"continents": {"continents": continents}}
    for kind, all_of_it in (("countries", countries), ("regions", regions)):
        for one in all_of_it:
            owner = one.get("country") or one["continent"]
            files.setdefault(owner, {}).setdefault(kind, []).append(one)
    for old in (FOLDER / "catalogue").glob("*.json"):
        old.unlink()
    for owner, inside in files.items():
        # One line each: short enough to read, and to see what changed.
        text = ",\n".join(
            f'"{kind}": [\n'
            + ",\n".join(json.dumps(one, ensure_ascii=False) for one in some)
            + "\n]"
            for kind, some in inside.items()
        )
        (FOLDER / f"catalogue/{owner}.json").write_text(f"{{\n{text}\n}}\n")
    unknown = {n for n in known if n not in areas and n != "warsaw"} - {"caribbean"}
    print(f"{len(countries)} countries, {len(regions)} regions; no such: {unknown}")


if __name__ == "__main__":
    main()
