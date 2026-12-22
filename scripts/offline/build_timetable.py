#!/usr/bin/env python3
"""Packs GTFS timetables into the file the app plans trips with offline.

usage: build_timetable.py OUT.bin.gz FEED.zip... [--bbox W,S,E,N]

Keeps every trip that calls inside the box, at its full length. The same trip
on many days is stored once, with the days it runs as bits.
"""

import argparse
import csv
import io
import re
import zipfile
from collections import defaultdict
from collections.abc import Iterator
from datetime import date
from itertools import pairwise

from packing import Pool, Writer, grid

VERSION = 1
ZONE = "Europe/Warsaw"
# The order of the Vehicle enum in lib/core/trip.dart.
TRAIN, SUBWAY, TRAM, BUS, COACH, FERRY, PLANE = range(7)
VEHICLES = {0: TRAM, 1: SUBWAY, 2: TRAIN, 3: BUS, 4: FERRY, 5: TRAM, 6: TRAM, 7: TRAM}
# "131 Batory (Px61)": the end is where the train is in the printed timetable.
TIMETABLE_PAGE = re.compile(r"\s+\(?[A-Z][a-z]?\d+[)}]?$")
# How far a simplified line may be from the real one: 1e-5 degrees each.
SHAPE_ERROR = 5


def rows(feed: zipfile.ZipFile, name: str) -> Iterator[dict[str, str]]:
    if f"{name}.txt" not in feed.namelist():
        return
    with feed.open(f"{name}.txt") as raw:
        yield from csv.DictReader(io.TextIOWrapper(raw, "utf-8-sig"))


def seconds(clock: str) -> int:
    hours, minutes, secs = clock.split(":")
    return int(hours) * 3600 + int(minutes) * 60 + int(secs)


def simplify(points: list, error: float) -> list:
    """Douglas-Peucker, without recursion."""
    keep = {0, len(points) - 1}
    todo = [(0, len(points) - 1)]
    while todo:
        first, last = todo.pop()
        (y0, x0), (y1, x1) = points[first], points[last]
        dy, dx = y1 - y0, (x1 - x0) * 0.6
        length = dx * dx + dy * dy
        worst, at = 0.0, 0
        for i in range(first + 1, last):
            py, px = points[i][0] - y0, (points[i][1] - x0) * 0.6
            t = min(1, max(0, (px * dx + py * dy) / length)) if length else 0
            off = (px - t * dx) ** 2 + (py - t * dy) ** 2
            if off > worst:
                worst, at = off, i
        if worst > error * error:
            keep |= {at}
            todo += [(first, at), (at, last)]
    return [points[i] for i in sorted(keep)]


class Timetable:
    def __init__(self, box: tuple[float, ...]) -> None:
        self.box = box
        self.agencies, self.lines, self.stops = Pool(), Pool(), Pool()
        self.profiles = Pool()
        # (line, headsign, stops, boarding rules) -> (start, profile, wheelchair) -> days
        self.patterns: dict = defaultdict(lambda: defaultdict(set))
        self.shapes: dict = {}
        self.span: tuple[int, int] | None = None

    def inside(self, at: tuple[int, int]) -> bool:
        west, south, east, north = (v * 1e5 for v in self.box)
        return south <= at[0] <= north and west <= at[1] <= east

    def add(self, feed: zipfile.ZipFile) -> None:
        agencies = {
            a.get("agency_id", ""): a["agency_name"] for a in rows(feed, "agency")
        }
        lines = {}
        for r in rows(feed, "routes"):
            kind = int(r["route_type"])
            lines[r["route_id"]] = (
                self.agencies.of(
                    agencies.get(r.get("agency_id", ""), next(iter(agencies.values())))
                ),
                VEHICLES.get(kind, BUS),
                r["route_short_name"] or r["route_long_name"],
                int(r.get("route_color") or "0", 16) + 1 if r.get("route_color") else 0,
                int(r["route_text_color"], 16) + 1 if r.get("route_text_color") else 0,
            )
        stops = {
            s["stop_id"]: (
                s["stop_name"],
                s.get("platform_code") or s.get("stop_code") or "",
                grid(s["stop_lat"], s["stop_lon"]),
                s.get("wheelchair_boarding") == "2",
            )
            for s in rows(feed, "stops")
        }
        days = defaultdict(set)
        for c in rows(feed, "calendar_dates"):
            if c["exception_type"] == "1":
                d = c["date"]
                days[c["service_id"]].add(
                    date(int(d[:4]), int(d[4:6]), int(d[6:])).toordinal()
                )
        # The first feed is the city's own: past its last day there is no city left.
        self.span = self.span or (
            min(set().union(*days.values())),
            max(set().union(*days.values())),
        )
        for service in days:
            days[service] = {
                d for d in days[service] if self.span[0] <= d <= self.span[1]
            }
        trips = {t["trip_id"]: t for t in rows(feed, "trips")}
        repeats = defaultdict(list)
        for f in rows(feed, "frequencies"):
            repeats[f["trip_id"]].append(
                (
                    seconds(f["start_time"]),
                    seconds(f["end_time"]),
                    int(f["headway_secs"]),
                )
            )
        wanted_shapes: dict = defaultdict(dict)
        for trip_id, calls in self._trips(feed):
            trip = trips[trip_id]
            line = lines[trip["route_id"]]
            if not days[trip["service_id"]]:
                continue
            places = [stops[c["stop_id"]] for c in calls]
            if len(calls) < 2 or not any(self.inside(p[2]) for p in places):
                continue
            # A train calls at a platform only this trip knows.
            places = [
                (p[0], c.get("platform") or p[1], p[2], p[3])
                for c, p in zip(calls, places, strict=True)
            ]
            ids = tuple(self.stops.of(p) for p in places)
            start = seconds(calls[0]["departure_time"])
            times = []
            for c in calls:
                times += [
                    seconds(c["arrival_time"]) - start,
                    seconds(c["departure_time"]) - start,
                ]
            times[0] = 0
            rules = tuple(
                (c.get("pickup_type") == "1") + 2 * (c.get("drop_off_type") == "1")
                for c in calls
            )
            name = line
            # Local lines have a number (R7, S2); "IC" says little without the train's.
            numbered = any(c.isdigit() for c in line[2]) or line[2] == "WKD"
            if line[1] == TRAIN and not numbered and trip.get("trip_short_name"):
                train = TIMETABLE_PAGE.sub("", trip["trip_short_name"])
                name = (*line[:2], f"{line[2]} {train}", *line[3:])
            key = (self.lines.of(name), trip.get("trip_headsign", ""), ids, rules)
            profile = self.profiles.of(tuple(times))
            wheelchair = trip.get("wheelchair_accessible") == "1"
            starts = (
                [start]
                if trip_id not in repeats
                else [s for a, b, every in repeats[trip_id] for s in range(a, b, every)]
            )
            for s in starts:
                self.patterns[key][(s, profile, wheelchair)] |= days[trip["service_id"]]
            shape = trip.get("shape_id")
            for i, hop in enumerate(pairwise(ids)):
                if shape and hop not in self.shapes:
                    self.shapes[hop] = None
                    wanted_shapes[shape][hop] = (
                        calls[i].get("shape_dist_traveled"),
                        calls[i + 1].get("shape_dist_traveled"),
                        places[i][2],
                        places[i + 1][2],
                    )
        self._cut_shapes(feed, wanted_shapes)

    @staticmethod
    def _trips(feed: zipfile.ZipFile) -> Iterator[tuple[str, list]]:
        """The calls of each trip; they come sorted in these feeds."""
        last, calls = None, []
        for call in rows(feed, "stop_times"):
            if call["trip_id"] != last:
                if last is not None:
                    yield last, calls
                last, calls = call["trip_id"], []
            calls.append(call)
        if last is not None:
            yield last, calls

    def _cut_shapes(self, feed: zipfile.ZipFile, wanted: dict) -> None:
        points = defaultdict(list)
        for p in rows(feed, "shapes"):
            if p["shape_id"] in wanted:
                at = grid(p["shape_pt_lat"], p["shape_pt_lon"])
                points[p["shape_id"]].append(
                    (at, float(p.get("shape_dist_traveled") or -1))
                )
        for shape, hops in wanted.items():
            line = points[shape]
            measured = line and line[-1][1] > 0
            nearest = 0
            for hop, (start, end, a, b) in hops.items():
                if not line:
                    continue
                if measured and start and end:
                    part = [p for p, d in line if float(start) < d < float(end)]
                else:
                    first = self._closest(line, a, nearest)
                    last = self._closest(line, b, first)
                    nearest = first
                    part = [p for p, _ in line[first + 1 : last]]
                self.shapes[hop] = simplify([a, *part, b], SHAPE_ERROR)[1:-1]

    @staticmethod
    def _closest(line: list, at: tuple[int, int], start: int) -> int:
        return min(
            range(start, len(line)),
            key=lambda i: (
                (line[i][0][0] - at[0]) ** 2 + ((line[i][0][1] - at[1]) * 0.6) ** 2
            ),
        )

    def write(self) -> Writer:
        first, count = self.span[0], self.span[1] - self.span[0] + 1
        services = Pool()
        out = Writer()
        out.text("OTP")
        out.number(VERSION)
        out.text(ZONE)
        out.number(first - date(1970, 1, 1).toordinal())
        out.number(count)
        out.number(len(self.agencies))
        for name in self.agencies:
            out.text(name)
        out.number(len(self.lines))
        for agency, vehicle, label, color, text in self.lines:
            out.number(agency)
            out.number(vehicle)
            out.text(label)
            out.number(color)
            out.number(text)
        out.number(len(self.stops))
        name, last = "", (0, 0)
        for stop in self.stops:
            out.text("" if stop[0] == name else stop[0])
            out.text(stop[1])
            out.position(stop[2], last)
            out.number(int(stop[3]))
            name, last = stop[0], stop[2]
        out.number(len(self.profiles))
        for times in self.profiles:
            out.number(len(times))
            for a, b in pairwise(times):
                # A few feeds have a call before the one it follows.
                out.number(max(0, b - a))
        body = Writer()
        body.number(len(self.patterns))
        for (line, headsign, stops, rules), trips in self.patterns.items():
            body.number(line)
            body.text(headsign)
            body.number(len(stops))
            at = 0
            for stop in stops:
                body.signed(stop - at)
                at = stop
            special = any(rules[1:-1])
            body.number(int(special))
            if special:
                for rule in rules:
                    body.number(rule)
            body.number(len(trips))
            before = 0
            for (start, profile, wheelchair), days in sorted(trips.items()):
                body.number(start - before)
                body.number(profile)
                body.number(services.of(frozenset(days)) * 2 + wheelchair)
                before = start
        out.number(len(services))
        for days in services:
            for week in range(0, count, 7):
                out.number(sum(1 << i for i in range(7) if first + week + i in days))
        out.data += body.data
        shapes = {hop: points for hop, points in self.shapes.items() if points}
        out.number(len(shapes))
        places = [s[2] for s in self.stops]
        for (a, b), points in shapes.items():
            out.number(a)
            out.number(b)
            out.number(len(points))
            last = places[a]
            for point in points:
                out.position(point, last)
                last = point
        return out


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out")
    parser.add_argument("feeds", nargs="+")
    parser.add_argument("--bbox", default="20.70,52.00,21.40,52.45")
    args = parser.parse_args()
    table = Timetable(tuple(map(float, args.bbox.split(","))))
    for path in args.feeds:
        with zipfile.ZipFile(path) as feed:
            table.add(feed)
    out = table.write()
    with open(args.out, "wb") as file:
        file.write(out.gzipped())
    trips = sum(map(len, table.patterns.values()))
    print(
        f"{len(table.stops)} stops, {len(table.lines)} lines, {len(table.patterns)} patterns, "
        f"{trips} trips, {len(table.profiles)} profiles, {len(table.shapes)} hops, "
        f"{len(out.data)} bytes"
    )


if __name__ == "__main__":
    main()
