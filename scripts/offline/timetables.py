"""Collects the trips of a country from its feeds."""

import re
import zipfile
from collections import defaultdict
from itertools import pairwise

import shapes
from gtfs import (
    TRAIN,
    Call,
    clocks,
    columns,
    english,
    latin,
    rows,
    seconds,
    service_days,
    trips,
    vehicle,
)
from packing import Pool, grid
from regions import Outline

# "131 Batory (Px61)": the end is where the train is in the printed timetable.
TIMETABLE_PAGE = re.compile(r"\s+\(?[A-Z][a-z]?\d+[)}]?$")
# Stops of two feeds closer than this may be the same: about 300 m.
SAME_STOP = 300


def near(a: tuple[int, int], b: tuple[int, int]) -> bool:
    return abs(a[0] - b[0]) < SAME_STOP and abs(a[1] - b[1]) < SAME_STOP * 1.6


def label_of(line: tuple, train: str) -> str:
    """Local lines have a number (R7, S2); "IC" says little without the train's."""
    label = line[2]
    if line[1] != TRAIN or not train or label == "WKD":
        return label
    if any(c.isdigit() for c in label):
        return label
    train = TIMETABLE_PAGE.sub("", train)
    return train if train.startswith(label) else f"{label} {train}".strip()


class Timetables:
    """The trips of a country, to write the file of each of its regions from."""

    def __init__(self, regions: list[dict], first: int, last: int) -> None:
        self.regions = [r["id"] for r in regions]
        self.outlines = [Outline.of(region) for region in self.regions]
        # The bits of the regions that are no part of another.
        self.whole = sum(1 << i for i, r in enumerate(regions) if "within" not in r)
        self.lines, self.stops, self.profiles, self.zones = (Pool() for _ in range(4))
        # The regions each stop is in, as bits.
        self.inside: list[int] = []
        # (line, headsign, stops, boarding rules, zone)
        # -> (start, profile, wheelchair) -> days, as bits
        self.patterns: dict = defaultdict(lambda: defaultdict(int))
        self.shapes: dict = {}
        self.first, self.count = first, last - first + 1
        # (start, profile) -> [(feed, first stop, last stop, days)]
        self._seen: dict = defaultdict(list)
        self._feeds = 0

    def _regions_at(self, at: tuple[int, int]) -> int:
        return sum(1 << i for i, o in enumerate(self.outlines) if o.holds(at))

    def _stops_of(self, feed: zipfile.ZipFile) -> dict[str, tuple]:
        other = english(feed)
        stops = {}
        for s in rows(feed, "stops"):
            if not (s.get("stop_lat") and s.get("stop_lon")):
                continue
            name = s.get("stop_name", "")
            if not latin(name):
                translated = other.get(s["stop_id"]) or other.get(name)
                name = f"{translated} ({name})" if translated else name
            stops[s["stop_id"]] = (
                name,
                s.get("platform_code") or s.get("stop_code") or "",
                grid(s["stop_lat"], s["stop_lon"]),
                s.get("wheelchair_boarding") == "2",
            )
        return stops

    def _lines_of(self, feed: zipfile.ZipFile) -> dict[str, tuple[tuple, int]]:
        """What to show of each route, and the number of its zone."""
        agencies = {
            a.get("agency_id", ""): (
                a.get("agency_name", ""),
                a.get("agency_timezone", ""),
            )
            for a in rows(feed, "agency")
        }
        only = next(iter(agencies.values()), ("", ""))
        lines = {}
        for r in rows(feed, "routes"):
            color, text = r.get("route_color"), r.get("route_text_color")
            agency, zone = agencies.get(r.get("agency_id", ""), only)
            line = (
                agency,
                vehicle(int(r["route_type"] or 3)),
                r.get("route_short_name") or r.get("route_long_name") or "",
                int(color, 16) + 1 if color else 0,
                int(text, 16) + 1 if text else 0,
            )
            lines[r["route_id"]] = line, self.zones.of(zone)
        return lines

    def _new_days(self, run: tuple, ends: tuple, days: int) -> int:
        """The days without those on which another feed has the same trip."""
        same = self._seen[run]
        for feed, first, last, others in same:
            if (
                feed != self._feeds
                and others & days
                and near(first, ends[0])
                and near(last, ends[1])
            ):
                days &= ~others
        if days:
            same.append((self._feeds, *ends, days))
        return days

    def add(self, feed: zipfile.ZipFile, *, lasting: bool = False) -> None:
        stops = self._stops_of(feed)
        inside = {i: self._regions_at(s[2]) for i, s in stops.items()}
        inside = {i: where for i, where in inside.items() if where}
        last = self.first + self.count - 1
        days = service_days(feed, self.first, last, lasting=lasting)
        # The first day is yesterday, for the trips past midnight.
        if not inside or not any(d >> 1 for d in days.values()):
            return
        self._feeds += 1
        lines = self._lines_of(feed)
        about = {
            trip: rest
            for trip, *rest in columns(
                feed,
                "trips",
                *("trip_id", "route_id", "service_id", "trip_headsign"),
                *("trip_short_name", "wheelchair_accessible", "shape_id"),
            )
            if days.get(rest[1]) and rest[0] in lines
        }
        repeats = defaultdict(list)
        for f in rows(feed, "frequencies"):
            every = int(f["headway_secs"] or 0)
            if every > 0:
                span = range(seconds(f["start_time"]), seconds(f["end_time"]), every)
                repeats[f["trip_id"]] += span
        wanted: dict = defaultdict(dict)
        for trip, calls in trips(feed):
            if trip not in about:
                continue
            calls = [c for c in calls if c.stop in stops]
            if len(calls) > 1 and any(c.stop in inside for c in calls):
                places = [stops[c.stop] for c in calls]
                hops = self._add_trip(about[trip], calls, places, days, lines, repeats)
                for i, hop in hops:
                    ends = calls[i].distance, calls[i + 1].distance
                    wanted[about[trip][5]][hop] = (
                        *ends,
                        places[i][2],
                        places[i + 1][2],
                    )
        self.shapes |= shapes.cut(feed, wanted)

    def _add_trip(
        self,
        about: list[str],
        calls: list[Call],
        places: list[tuple],
        days: dict[str, int],
        lines: dict[str, tuple[tuple, int]],
        repeats: dict[str, list[int]],
    ) -> list[tuple[int, tuple[int, int]]]:
        """Keeps a trip; gives the hops between its stops that need a shape."""
        route, service, headsign, train, wheelchair, shape = about
        times = clocks(calls)
        if times is None:
            return []
        ids = []
        for call, (name, platform, at, blocked) in zip(calls, places, strict=True):
            # A train calls at a platform only this trip knows.
            stop = self.stops.of((name, call.platform or platform, at, blocked))
            if stop == len(self.inside):
                self.inside.append(self._regions_at(at))
            ids.append(stop)
        start = times[1]
        times = [t - start for t in times]
        times[0] = 0
        rules = tuple((c.pickup == "1") + 2 * (c.drop_off == "1") for c in calls)
        line, zone = lines[route]
        line = (*line[:2], label_of(line, train), *line[3:])
        key = self.lines.of(line), headsign, tuple(ids), rules, zone
        profile = self.profiles.of(tuple(times))
        ends = places[0][2], places[-1][2]
        for s in repeats.get(calls[0].trip, [start]):
            left = self._new_days((s, profile), ends, days[service])
            if left:
                self.patterns[key][s, profile, wheelchair == "1"] |= left
        fresh = []
        if shape:
            for i, hop in enumerate(pairwise(ids)):
                if hop not in self.shapes:
                    self.shapes[hop] = None
                    fresh.append((i, hop))
        return fresh

    def files(self) -> dict[str, list[tuple]]:
        """The patterns that go into the file of each region, and of the country
        under an empty name."""
        kinds = [line[1] for line in self.lines]
        found: dict[str, list[tuple]] = defaultdict(list)
        for key in self.patterns:
            where = 0
            for stop in key[2]:
                where |= self.inside[stop]
            if kinds[key[0]] == TRAIN and (where & self.whole).bit_count() > 1:
                found[""].append(key)
                continue
            for i, region in enumerate(self.regions):
                if where >> i & 1:
                    found[region].append(key)
        return found
