#!/usr/bin/env python3
"""Packs addresses and named places of OpenStreetMap for searching offline.

usage: build_places.py REGION EXTRACT.osm.pbf OUT.bin

A province has a million addresses, too many to read for every letter typed. The
file starts with all names, ready to be searched as one long text; the house
numbers follow in blocks of BLOCK streets near each other, and only those asked
for are read.
"""

import re
import sys
import unicodedata
from collections import defaultdict
from collections.abc import Callable, Iterable
from itertools import batched
from pathlib import Path

import osmium

from gtfs import latin
from packing import Pool, Writer, grid
from regions import Outline, catalogue
from zones import zones_of

VERSION = 2
BLOCK = 64
# The order of the kinds in lib/core/offline/offline_places.dart.
STOP, POI, AREA = range(3)
POI_KEYS = (
    "amenity",
    "shop",
    "tourism",
    "leisure",
    "office",
    "historic",
    "healthcare",
    "craft",
    "club",
    "aeroway",
    "building",
)
STATIONS = {"station", "halt", "stop", "tram_stop", "subway_entrance"}
AREAS = {"city", "town", "village", "suburb", "quarter", "neighbourhood", "hamlet"}
# Places of the same name closer than this are one, in 1e-5 degrees.
SAME = 500
CELL = 200
# Houses further apart than this are in another village of the same name.
VILLAGE = 2000
UNKNOWN = "?"
# How names in our letters are tagged, the best first.
OTHERS = ("name:en", "int_name", "name:pl")
ROMAN = re.compile(r"name:\w+(-Latn|_rm|_pinyin)")


def _folds() -> dict[int, str]:
    """How words are compared: without accents. lib/core/place.dart has the same."""
    whole = {"ł": "l", "ø": "o", "đ": "d", "ð": "d", "ħ": "h", "ŧ": "t", "ı": "i"}
    whole |= {"ß": "ss", "æ": "ae", "œ": "oe", "þ": "th"}
    folds = {ord(a): b for a, b in whole.items()} | dict.fromkeys(
        range(0x300, 0x370), ""
    )
    for i in (*range(0xE0, 0x250), *range(0x1E00, 0x1F00)):
        base = unicodedata.normalize("NFD", chr(i))[0]
        if base != chr(i) and base in "abcdefghijklmnopqrstuvwxyz":
            folds[i] = base
    return folds


FOLDS = _folds()
GAPS = re.compile(r"[\W_]+")


def kind_of(tags: osmium.osm.TagList) -> int | None:
    if tags.get("place") in AREAS:
        return AREA
    if (
        tags.get("highway") == "bus_stop"
        or tags.get("railway") in STATIONS
        or tags.get("public_transport") in {"platform", "station"}
    ):
        return STOP
    if any(key in tags for key in POI_KEYS):
        return POI
    return None


def position(o: osmium.osm.OSMObject) -> tuple[int, int] | None:
    if o.is_node():
        return grid(o.lat, o.lon)
    points = [n.location for n in o.nodes if n.location.valid()] if o.is_way() else []
    if not points:
        return None
    lats, lons = [p.lat for p in points], [p.lon for p in points]
    return grid((min(lats) + max(lats)) / 2, (min(lons) + max(lons)) / 2)


def distance(a: tuple[int, int], b: tuple[int, int]) -> float:
    return ((a[0] - b[0]) ** 2 + ((a[1] - b[1]) * 0.6) ** 2) ** 0.5


def clusters(houses: list[tuple[str, tuple]]) -> list[list[tuple[str, tuple]]]:
    """Takes apart the houses of villages that share their name."""
    cells = defaultdict(list)
    for house in houses:
        cells[house[1][0] // VILLAGE, house[1][1] // VILLAGE].append(house)
    found = []
    while cells:
        todo, village = [next(iter(cells))], []
        while todo:
            row, column = todo.pop()
            if (row, column) in cells:
                village += cells.pop((row, column))
                todo += [
                    (row + r, column + c) for r in range(-1, 2) for c in range(-1, 2)
                ]
        found.append(village)
    return found


def along_space(at: tuple[int, int]) -> int:
    """Close numbers for close places: the bits of both coordinates in turn."""
    y, x = at[0] + 9_000_000, at[1] + 18_000_000
    return sum((y >> i & 1) << 2 * i + 1 | (x >> i & 1) << 2 * i for i in range(26))


def lines(texts: Iterable[str]) -> str:
    return "\n".join(text.replace("\n", " ") for text in texts)


def plain(text: str) -> str:
    return GAPS.sub(" ", text.lower().translate(FOLDS)).strip()


def others(tags: osmium.osm.TagList) -> list[str]:
    """Other names of a place, in letters people here can read."""
    found = [tags[key] for key in OTHERS if key in tags]
    if not found and not latin(tags["name"]):
        found = [t.v for t in tags if ROMAN.match(t.k)]
    return [name for name in dict.fromkeys(found) if latin(name)]


class Places:
    def __init__(self, outline: Outline | None) -> None:
        self.outline = outline
        # (street, city) -> [(number, position)]
        self.streets: dict = defaultdict(list)
        # (name, kind) -> [(position, own address)]
        self.named: dict = defaultdict(list)
        # name -> its other ones
        self.others: dict[str, list[str]] = {}

    def read(self, path: str) -> None:
        wanted = osmium.filter.KeyFilter(
            "addr:housenumber",
            "place",
            "highway",
            "railway",
            "public_transport",
            *POI_KEYS,
        )
        for o in osmium.FileProcessor(path).with_locations().with_filter(wanted):
            tags = o.tags
            name = tags.get("name")
            kind = kind_of(tags) if name else None
            # Houses only say the name of their street: its own has the others.
            new = name and (kind == AREA or name not in self.others)
            if new and (known := others(tags)):
                self.others[name] = known
            number = tags.get("addr:housenumber")
            if kind is None and number is None:
                continue
            at = position(o)
            if at is None or (self.outline and not self.outline.holds(at)):
                continue
            address = self._address(tags)
            if number and address:
                for one in re.split(r"[;,]\s*", number):
                    self.streets[address].append((one, at))
            if kind is not None:
                self._name(name, kind, at, address)

    def _nearest(self, streets: list) -> Callable[[tuple[int, int]], tuple | None]:
        cells = defaultdict(list)
        for street in streets:
            for _, at in self.streets[street]:
                cells[at[0] // CELL, at[1] // CELL].append((at, street))

        def nearest(at: tuple[int, int]) -> tuple | None:
            row, column = at[0] // CELL, at[1] // CELL
            near = [
                found
                for r in range(row - 1, row + 2)
                for c in range(column - 1, column + 2)
                for found in cells.get((r, c), ())
            ]
            return min(near, key=lambda f: distance(f[0], at))[1] if near else None

        return nearest

    def _find_cities(self) -> None:
        """Many addresses leave out the city: it is the one of their neighbour."""
        nearest = self._nearest([s for s in self.streets if s[1] != UNKNOWN])
        for street in [s for s in self.streets if s[1] == UNKNOWN]:
            for number, at in self.streets.pop(street):
                near = nearest(at)
                city = (near[1] or near[0]) if near else ""
                self.streets[street[0], city].append((number, at))
        for places in self.named.values():
            places[:] = [(at, None if a and a[1] == UNKNOWN else a) for at, a in places]

    @staticmethod
    def _address(tags: osmium.osm.TagList) -> tuple[str, str] | None:
        """The street, or the village where houses have only a number."""
        city = tags.get("addr:city") or tags.get("addr:place") or UNKNOWN
        street = tags.get("addr:street") or tags.get("addr:place")
        return (street, "" if street == city else city) if street else None

    def _name(self, name: str, kind: int, at: tuple, address: tuple | None) -> None:
        same = self.named[name, kind]
        if all(distance(at, other) > SAME for other, _ in same):
            same.append((at, address))

    def _shown(self, name: str) -> str:
        """The name, with one that people here can read before it."""
        other = "" if latin(name) else self.others.get(name, [""])[0]
        return name if other in name else f"{other} ({name})"

    def _words(self, names: Iterable[str]) -> str:
        """What each can be found by: "wien/vienna/wieden"."""
        return lines(
            "/".join(dict.fromkeys(map(plain, (name, *self.others.get(name, ())))))
            for name in names
        )

    def write(self) -> bytes:
        self._find_cities()
        nearest = self._nearest(list(self.streets))
        named = sorted(
            (name, kind, at, address if address in self.streets else nearest(at))
            for (name, kind), places in self.named.items()
            for at, address in places
        )
        streets = []
        for address, houses in self.streets.items():
            for village in clusters(houses):
                houses_there: dict = {}
                for number, at in village:
                    houses_there.setdefault(number, at)
                inner = sorted(houses_there.items(), key=lambda n: _natural(n[0]))
                streets.append((inner[len(inner) // 2][1], address, inner))
        streets.sort(key=lambda s: (along_space(s[0]), s[1]))
        blocks = [_block(some) for some in batched(streets, BLOCK)]
        # Any village of the name does: it is only asked for its words.
        index = {address: i for i, (_, address, _) in enumerate(streets)}

        cities = Pool()
        for _, (_, city), _ in streets:
            cities.of(city)
        zones, numbers = zones_of([s[0] for s in streets] + [n[2] for n in named])
        head = Writer()
        head.text(zones[0])
        head.text(lines(map(self._shown, cities)))
        head.text(self._words(cities))
        names = [street for _, (street, _), _ in streets] + [n[0] for n in named]
        head.text(lines(map(self._shown, names)))
        head.text(self._words(names))
        head.number(len(streets))
        last = (0, 0)
        for middle, (_, city), _ in streets:
            head.number(cities.of(city))
            head.position(middle, last)
            last = middle
        for _, kind, at, address in named:
            head.number(kind)
            head.number(0 if address is None else index[address] + 1)
            head.position(at, last)
            last = at
        head.number(len(blocks))
        for (south, west, north, east), data in blocks:
            head.number(len(data))
            head.position((south, west), (0, 0))
            head.position((north, east), (south, west))
        # Versions of the app before this was here do not read so far.
        head.number(len(zones))
        for zone in zones:
            head.text(zone)
        if len(zones) > 1:
            for number in numbers:
                head.number(number)
        out = Writer()
        out.text("OTL")
        out.number(VERSION)
        packed = head.gzipped()
        out.data += len(packed).to_bytes(4, "little") + packed
        for _, data in blocks:
            out.data += data
        print(
            f"{len(streets)} streets, {sum(len(s[2]) for s in streets)} addresses,"
            f" {len(named)} places, {len(packed)} + {len(out.data) - len(packed)} bytes,"
            f" {' '.join(zones)}"
        )
        return bytes(out.data)


def _block(streets: tuple) -> tuple[tuple[int, ...], bytes]:
    """The house numbers of some streets, with the box they are in."""
    block = Writer()
    for middle, _, numbers in streets:
        block.number(len(numbers))
        last = middle
        for number, at in numbers:
            block.text(number)
            block.position(at, last)
            last = at
    lats, lons = zip(*(at for s in streets for _, at in s[2]), strict=True)
    return (min(lats), min(lons), max(lats), max(lons)), block.gzipped()


def _natural(number: str) -> tuple[int, str]:
    return int(re.match(r"\d*", number)[0] or 0), number


def main(region: str, extract: str, out: str) -> None:
    known = catalogue()
    (one,) = (r for r in known["countries"] + known["regions"] if r["id"] == region)
    places = Places(Outline.of(region) if one.get("clip") else None)
    places.read(extract)
    Path(out).write_bytes(places.write())


if __name__ == "__main__":
    main(*sys.argv[1:])
