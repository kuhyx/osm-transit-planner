#!/usr/bin/env python3
"""Packs GTFS timetables into the file the app plans trips with offline.

usage: build_timetable.py FEEDS TRAINS.zip OUT

Writes OUT/ID.bin.gz for each region of regions.json from the feeds in the folder
FEEDS, and one for the country from TRAINS. A region keeps every trip that calls
inside it, at its full length. The same trip on many days is stored once, with
the days it runs as bits.
"""

import re
import sys
import zipfile
from collections import defaultdict
from concurrent.futures import ProcessPoolExecutor
from datetime import date, timedelta
from itertools import pairwise
from pathlib import Path

from gtfs import TRAIN, clocks, rows, seconds, service_days, trips, vehicle
from packing import Pool, Writer, grid
from regions import Outline, catalogue

VERSION = 1
ZONE = "Europe/Warsaw"
# How many days from today a file reaches at most.
REACH = 60
# "131 Batory (Px61)": the end is where the train is in the printed timetable.
TIMETABLE_PAGE = re.compile(r"\s+\(?[A-Z][a-z]?\d+[)}]?$")
# How far a simplified line may be from the real one: 1e-5 degrees each.
SHAPE_ERROR = 5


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
    def __init__(self, outline: Outline, first: int, last: int) -> None:
        self.outline = outline
        self.agencies, self.lines, self.stops = Pool(), Pool(), Pool()
        self.profiles = Pool()
        # (line, headsign, stops, boarding rules) -> (start, profile, wheelchair) -> days
        self.patterns: dict = defaultdict(lambda: defaultdict(set))
        self.shapes: dict = {}
        self.span = first, last
        # The last day of the feed with the most trips here.
        self.end = (0, last)

    def add(self, feed: zipfile.ZipFile) -> None:
        stops = {
            s["stop_id"]: (
                s["stop_name"],
                s.get("platform_code") or s.get("stop_code") or "",
                grid(s["stop_lat"], s["stop_lon"]),
                s.get("wheelchair_boarding") == "2",
            )
            for s in rows(feed, "stops")
            if s.get("stop_lat") and s.get("stop_lon")
        }
        inside = {i for i, s in stops.items() if self.outline.holds(s[2])}
        days = service_days(feed, *self.span) if inside else {}
        # The span starts yesterday, for the trips past midnight.
        last = max(set().union(*days.values()), default=0)
        if last <= self.span[0]:
            return
        agencies = {
            a.get("agency_id", ""): a["agency_name"] for a in rows(feed, "agency")
        }
        lines = {}
        for r in rows(feed, "routes"):
            color, text = r.get("route_color"), r.get("route_text_color")
            lines[r["route_id"]] = (
                self.agencies.of(
                    agencies.get(r.get("agency_id", ""), next(iter(agencies.values())))
                ),
                vehicle(int(r["route_type"])),
                r.get("route_short_name") or r.get("route_long_name") or "",
                int(color, 16) + 1 if color else 0,
                int(text, 16) + 1 if text else 0,
            )
        kept = 0
        about = {t["trip_id"]: t for t in rows(feed, "trips")}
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
        for trip_id, calls in trips(feed):
            trip = about.get(trip_id)
            if trip is None or not days.get(trip["service_id"]):
                continue
            calls = [c for c in calls if c["stop_id"] in stops]
            if len(calls) < 2 or not any(c["stop_id"] in inside for c in calls):
                continue
            times = clocks(calls)
            if times is None:
                continue
            kept += 1
            line = lines[trip["route_id"]]
            places = [stops[c["stop_id"]] for c in calls]
            # A train calls at a platform only this trip knows.
            places = [
                (p[0], c.get("platform") or p[1], p[2], p[3])
                for c, p in zip(calls, places, strict=True)
            ]
            ids = tuple(self.stops.of(p) for p in places)
            start = times[1]
            times = [t - start for t in times]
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
        self.end = max(self.end, (kept, last))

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

    def _drop_after(self, last: int) -> None:
        for key, runs in list(self.patterns.items()):
            short = {r: {d for d in days if d <= last} for r, days in runs.items()}
            self.patterns[key] = {r: days for r, days in short.items() if days}
            if not self.patterns[key]:
                del self.patterns[key]

    def write(self) -> Writer:
        first, last = self.span[0], self.end[1]
        count = last - first + 1
        self._drop_after(last)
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
        for agency, kind, label, color, text in self.lines:
            out.number(agency)
            out.number(kind)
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
        for (line, headsign, stops, rules), runs in self.patterns.items():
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
            body.number(len(runs))
            before = 0
            for (start, profile, wheelchair), days in sorted(runs.items()):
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


def pack(region: str, feeds: list[Path], out: Path) -> str:
    today = date.today()
    first, last = today - timedelta(days=1), today + timedelta(days=REACH)
    table = Timetable(Outline.of(region), first.toordinal(), last.toordinal())
    for path in feeds:
        with zipfile.ZipFile(path) as feed:
            table.add(feed)
    if not table.patterns:
        return f"{region}: nothing runs"
    data = table.write().gzipped()
    (out / f"{region}.bin.gz").write_bytes(data)
    runs = sum(map(len, table.patterns.values()))
    return (
        f"{region}: until {date.fromordinal(table.end[1])}, {len(table.stops)} stops,"
        f" {len(table.lines)} lines, {len(table.patterns)} patterns, {runs} trips,"
        f" {len(data)} bytes"
    )


def main(feeds: Path, trains: Path, out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    local = sorted(feeds.glob("*.zip"))
    known = catalogue()
    with ProcessPoolExecutor() as pool:
        jobs = [
            pool.submit(pack, c["id"], [trains], out) for c in known["countries"]
        ] + [pool.submit(pack, r["id"], local, out) for r in known["regions"]]
        for job in jobs:
            print(job.result(), flush=True)


if __name__ == "__main__":
    main(*map(Path, sys.argv[1:]))
