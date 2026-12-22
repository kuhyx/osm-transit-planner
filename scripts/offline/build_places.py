#!/usr/bin/env python3
"""Packs addresses and named places of OpenStreetMap for searching offline.

usage: build_places.py OUT.bin.gz EXTRACT.osm.pbf [--bbox W,S,E,N]
"""

import argparse
import re
from collections import defaultdict
from collections.abc import Callable
from pathlib import Path

import osmium
from packing import Pool, Writer, grid

VERSION = 1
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
UNKNOWN = "?"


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


class Places:
    def __init__(self, box: tuple[float, ...]) -> None:
        self.box = [v * 1e5 for v in box]
        self.cities = Pool()
        # (street, city) -> number -> position
        self.streets: dict = defaultdict(dict)
        # (name, kind) -> [(position, own address)]
        self.named: dict = defaultdict(list)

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
            kind = kind_of(tags) if "name" in tags else None
            number = tags.get("addr:housenumber")
            if kind is None and number is None:
                continue
            at = position(o)
            west, south, east, north = self.box
            if at is None or not (south <= at[0] <= north and west <= at[1] <= east):
                continue
            address = self._address(tags)
            if number and address:
                for one in re.split(r"[;,]\s*", number):
                    self.streets[address].setdefault(one, at)
            if kind is not None:
                self._name(tags["name"], kind, at, address)

    def _nearest(self, streets: list) -> Callable[[tuple[int, int]], tuple | None]:
        cells = defaultdict(list)
        for street in streets:
            for at in self.streets[street].values():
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
            for number, at in self.streets.pop(street).items():
                near = nearest(at)
                city = (near[1] or near[0]) if near else ""
                self.streets[street[0], city].setdefault(number, at)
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

    def write(self) -> Writer:
        self._find_cities()
        streets = sorted(self.streets)
        index = {street: i for i, street in enumerate(streets)}
        street_near = self._nearest(streets)
        for _, city in streets:
            self.cities.of(city)
        out = Writer()
        out.text("OTL")
        out.number(VERSION)
        out.number(len(self.cities))
        for city in self.cities:
            out.text(city)
        out.number(len(streets))
        last = (0, 0)
        for street in streets:
            out.text(street[0])
            out.number(self.cities.of(street[1]))
            numbers = sorted(self.streets[street].items(), key=lambda n: _natural(n[0]))
            out.number(len(numbers))
            for number, at in numbers:
                out.text(number)
                out.position(at, last)
                last = at
        named = sorted(
            (name, kind, *p) for (name, kind), ps in self.named.items() for p in ps
        )
        out.number(len(named))
        for name, kind, at, address in named:
            out.text(name)
            out.number(kind)
            street = address if address in index else street_near(at)
            out.number(0 if street is None else index[street] + 1)
            out.position(at, last)
            last = at
        print(
            f"{len(streets)} streets, {sum(map(len, self.streets.values()))} addresses,"
            f" {len(named)} places, {len(out.data)} bytes"
        )
        return out


def _natural(number: str) -> tuple[int, str]:
    return int(re.match(r"\d*", number)[0] or 0), number


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out")
    parser.add_argument("extract")
    parser.add_argument("--bbox", default="20.70,52.00,21.40,52.45")
    args = parser.parse_args()
    places = Places(tuple(map(float, args.bbox.split(","))))
    places.read(args.extract)
    Path(args.out).write_bytes(places.write().gzipped())


if __name__ == "__main__":
    main()
