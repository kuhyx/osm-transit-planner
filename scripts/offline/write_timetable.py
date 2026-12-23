"""Writes timetables as the app reads them (lib/core/offline/timetable.dart)."""

from collections import Counter, defaultdict
from datetime import date
from itertools import pairwise

from packing import Pool, Writer
from timetables import Timetables
from zones import known, noon, zones_of

VERSION = 1
# A file ends with the last day on which at least this part of the usual trips run.
USUAL = 0.4
DAY = 24 * 3600


def _end(table: Timetables, keys: list[tuple]) -> int:
    """How many days to keep: while about as many trips run as usual."""
    same = Counter(days for key in keys for days in table.patterns[key].values())
    daily = [
        sum(n for days, n in same.items() if days >> i & 1) for i in range(table.count)
    ]
    return max(
        (
            i + 1
            for i, n in enumerate(daily)
            if n and n >= USUAL * max(daily[i % 7 :: 7])
        ),
        default=0,
    )


def _shifts(
    table: Timetables, zone: str, clock: str, count: int
) -> list[tuple[int, int]]:
    """How much later than the clock of the file one of a feed is, and on
    which days."""
    shifts: dict[int, int] = defaultdict(int)
    for i in range(count):
        day = table.first + i
        late = noon(zone, day) - noon(clock, day) if known(zone) else 0
        shifts[late] |= 1 << i
    return list(shifts.items())


def _runs(table: Timetables, key: tuple, shifts: list[tuple[int, int]]) -> list[tuple]:
    """The runs of a pattern by the clock of the file, ordered by their start."""
    runs: dict[tuple, int] = defaultdict(int)
    for (start, *rest), days in table.patterns[key].items():
        for late, some in shifts:
            left, at = days & some, start + late
            if at < 0:
                left, at = left >> 1, at + DAY
            if left:
                runs[at, *rest] |= left
    return sorted(runs.items())


def write(table: Timetables, keys: list[tuple]) -> tuple[Writer, str]:
    """A file with these patterns, and what is in it."""
    count = _end(table, keys)
    all_stops, all_lines = list(table.stops), list(table.lines)
    stops, lines, profiles, agencies, services = (Pool() for _ in range(5))
    for _, _, along, _, _ in keys:
        for stop in along:
            stops.of(stop)
    places = [all_stops[stop] for stop in stops]
    zones, zone_numbers = zones_of([p[2] for p in places])
    shifts = [_shifts(table, z, zones[0], count) for z in table.zones]

    body = Writer()
    kept = 0
    shapes: dict = {}
    patterns = 0
    for key in keys:
        line, headsign, along, rules, zone = key
        runs = _runs(table, key, shifts[zone])
        if not runs:
            continue
        patterns += 1
        kept += len(runs)
        body.number(lines.of(line))
        body.text(headsign)
        body.number(len(along))
        numbers = [stops[stop] for stop in along]
        at = 0
        for stop in numbers:
            body.signed(stop - at)
            at = stop
        special = any(rules[1:-1])
        body.number(int(special))
        if special:
            for rule in rules:
                body.number(rule)
        body.number(len(runs))
        before = 0
        for (start, profile, wheelchair), days in runs:
            body.number(start - before)
            body.number(profiles.of(profile))
            body.number(services.of(days) * 2 + wheelchair)
            before = start
        for hop in pairwise(along):
            if table.shapes.get(hop):
                shapes[hop] = table.shapes[hop]

    out = Writer()
    out.text("OTP")
    out.number(VERSION)
    out.text(zones[0])
    out.number(table.first - date(1970, 1, 1).toordinal())
    out.number(count)
    for line in lines:
        agencies.of(all_lines[line][0])
    out.number(len(agencies))
    for name in agencies:
        out.text(name)
    out.number(len(lines))
    for line in lines:
        agency, kind, label, color, text = all_lines[line]
        out.number(agencies[agency])
        out.number(kind)
        out.text(label)
        out.number(color)
        out.number(text)
    out.number(len(places))
    name, last = "", (0, 0)
    for stop in places:
        out.text("" if stop[0] == name else stop[0])
        out.text(stop[1])
        out.position(stop[2], last)
        out.number(int(stop[3]))
        name, last = stop[0], stop[2]
    out.number(len(profiles))
    all_profiles = list(table.profiles)
    for profile in profiles:
        times = all_profiles[profile]
        out.number(len(times))
        for a, b in pairwise(times):
            # A few feeds have a call before the one it follows.
            out.number(max(0, b - a))
    out.number(len(services))
    for days in services:
        for week in range(0, count, 7):
            out.number(days >> week & 0x7F)
    out.number(patterns)
    out.data += body.data
    out.number(len(shapes))
    for (a, b), points in shapes.items():
        out.number(stops[a])
        out.number(stops[b])
        out.number(len(points))
        last = all_stops[a][2]
        for point in points:
            out.position(point, last)
            last = point
    # Versions of the app before this was here do not read so far.
    out.number(len(zones))
    for zone in zones:
        out.text(zone)
    if len(zones) > 1:
        for number in zone_numbers:
            out.number(number)
    until = date.fromordinal(table.first + count - 1)
    return out, (
        f"until {until}, {len(places)} stops, {len(lines)} lines,"
        f" {patterns} patterns, {kept} trips, {len(shapes)} shapes,"
        f" {' '.join(zones)}"
    )
