"""Reads GTFS feeds, also the less tidy ones."""

import csv
import io
import zipfile
from collections import defaultdict
from collections.abc import Iterator
from datetime import date
from itertools import groupby, pairwise

# The order of the Vehicle enum in lib/core/trip.dart.
TRAIN, SUBWAY, TRAM, BUS, COACH, FERRY, PLANE = range(7)
VEHICLES = {0: TRAM, 1: SUBWAY, 2: TRAIN, 4: FERRY, 5: TRAM, 6: TRAM, 7: TRAM, 12: TRAM}
# The hundreds of the longer list of route types.
FAMILIES = {1: TRAIN, 2: COACH, 4: SUBWAY, 5: SUBWAY, 6: SUBWAY, 9: TRAM, 10: FERRY}
FAMILIES |= {11: PLANE, 12: FERRY, 13: TRAM, 14: TRAM}


def rows(feed: zipfile.ZipFile, name: str) -> Iterator[dict[str, str]]:
    if f"{name}.txt" not in feed.namelist():
        return
    with feed.open(f"{name}.txt") as raw:
        yield from csv.DictReader(io.TextIOWrapper(raw, "utf-8-sig"))


def seconds(clock: str) -> int:
    hours, minutes, secs = clock.split(":")
    return int(hours) * 3600 + int(minutes) * 60 + int(secs)


def vehicle(kind: int) -> int:
    return VEHICLES.get(kind, BUS) if kind < 100 else FAMILIES.get(kind // 100, BUS)


def ordinal(day: str) -> int:
    return date(int(day[:4]), int(day[4:6]), int(day[6:])).toordinal()


def service_days(feed: zipfile.ZipFile, first: int, last: int) -> dict[str, set[int]]:
    """The days from first to last on which each service runs."""
    days = defaultdict(set)
    for c in rows(feed, "calendar"):
        week = [c[f"{date(2024, 1, d):%A}".lower()] == "1" for d in range(1, 8)]
        start, end = ordinal(c["start_date"]), ordinal(c["end_date"])
        days[c["service_id"]] = {
            d for d in range(max(first, start), min(last, end) + 1) if week[(d - 1) % 7]
        }
    for c in rows(feed, "calendar_dates"):
        day = ordinal(c["date"])
        if first <= day <= last:
            change = set.add if c["exception_type"] == "1" else set.discard
            change(days[c["service_id"]], day)
    return days


def clocks(calls: list[dict[str, str]]) -> list[int] | None:
    """Arrival and departure of each call. Feeds may leave out those of small
    stops: they are spread between the calls before and after."""
    known = {}
    for i, c in enumerate(calls):
        given = c["arrival_time"].strip() or c["departure_time"].strip()
        if given:
            leaves = c["departure_time"].strip() or given
            known[i] = seconds(given), seconds(leaves)
    if 0 not in known or len(calls) - 1 not in known:
        return None
    times = [*known[0]]
    for a, b in pairwise(sorted(known)):
        start, end = known[a][1], known[b][0]
        for i in range(a + 1, b):
            times += [start + (end - start) * (i - a) // (b - a)] * 2
        times += known[b]
    return times


def trips(feed: zipfile.ZipFile) -> Iterator[tuple[str, list[dict[str, str]]]]:
    """The calls of each trip; those of one trip follow each other in every feed."""
    for trip, calls in groupby(rows(feed, "stop_times"), lambda c: c["trip_id"]):
        yield trip, sorted(calls, key=lambda c: int(c.get("stop_sequence") or 0))
