"""Reads GTFS feeds, also the less tidy ones."""

import csv
import io
import zipfile
from collections import defaultdict
from collections.abc import Container, Iterable, Iterator
from datetime import date
from functools import lru_cache
from itertools import chain, groupby, islice, pairwise
from operator import gt, itemgetter
from typing import NamedTuple

# The order of the Vehicle enum in lib/core/trip.dart.
TRAIN, SUBWAY, TRAM, BUS, COACH, FERRY, PLANE = range(7)
VEHICLES = {0: TRAM, 1: SUBWAY, 2: TRAIN, 4: FERRY, 5: TRAM, 6: TRAM, 7: TRAM, 12: TRAM}
# The hundreds of the longer list of route types.
FAMILIES = {1: TRAIN, 2: COACH, 4: SUBWAY, 5: SUBWAY, 6: SUBWAY, 9: TRAM, 10: FERRY}
FAMILIES |= {11: PLANE, 12: FERRY, 13: TRAM, 14: TRAM}


# How many more lines a field with line breaks in it may take.
LONGEST = 20
# How many lines are read at once.
MANY = 4096


class Call(NamedTuple):
    """A line of stop_times.txt."""

    trip: str
    stop: str
    arrival: str
    departure: str
    order: str
    pickup: str
    drop_off: str
    distance: str
    platform: str


CALL = (
    *("trip_id", "stop_id", "arrival_time", "departure_time", "stop_sequence"),
    *("pickup_type", "drop_off_type", "shape_dist_traveled", "platform"),
)


def mended(text: Iterable[str]) -> Iterator[str]:
    """The lines, without the quotes of one that opens a field and never closes it:
    all that follows would be in that field."""
    return chain.from_iterable(_mended(iter(text)))


def _mended(text: Iterator[str]) -> Iterator[Iterable[str]]:
    """Many lines at once, as nearly all are fine: a feed has millions."""
    while some := list(islice(text, MANY)):
        if 1 in [line.count('"') & 1 for line in some]:
            yield _mended_lines(chain(some, text))
            return
        yield some


def _mended_lines(text: Iterator[str]) -> Iterator[str]:
    ahead: list[str] = []
    while line := ahead.pop(0) if ahead else next(text, ""):
        if line.count('"') % 2:
            ahead += islice(text, LONGEST - len(ahead))
            ends = (i for i, other in enumerate(ahead, 1) if other.count('"') % 2)
            if end := next(ends, 0):
                yield line
                yield from ahead[:end]
                del ahead[:end]
                continue
            line = line.replace('"', "")
        yield line


def columns(feed: zipfile.ZipFile, name: str, *wanted: str) -> Iterator[tuple]:
    """These columns of each line; those that are not there are empty."""
    if f"{name}.txt" not in feed.namelist():
        return
    with feed.open(f"{name}.txt") as raw:
        text = io.TextIOWrapper(raw, "utf-8-sig", errors="replace", newline="")
        lines = csv.reader(mended(text))
        header = [title.strip() for title in next(lines, [])]
        # The last one is always empty: for the columns that are not there.
        full = len(header) + 1
        pick = itemgetter(
            *(header.index(w) if w in header else len(header) for w in wanted)
        )
        while some := list(islice(lines, MANY)):
            yield from [
                pick(line if len(line) >= full else line + [""] * (full - len(line)))
                for line in some
                if line
            ]


def rows(feed: zipfile.ZipFile, name: str) -> Iterator[dict[str, str]]:
    """Each line of a small table. Columns that are not there are not in it."""
    if f"{name}.txt" not in feed.namelist():
        return
    with feed.open(f"{name}.txt") as raw:
        text = io.TextIOWrapper(raw, "utf-8-sig", errors="replace", newline="")
        for line in csv.DictReader(mended(text), restval=""):
            yield {title.strip(): v for title, v in line.items() if title}


@lru_cache(200_000)
def seconds(clock: str) -> int:
    hours, minutes, secs = clock.split(":")
    return int(hours) * 3600 + int(minutes) * 60 + int(secs)


def vehicle(kind: int) -> int:
    return VEHICLES.get(kind, BUS) if kind < 100 else FAMILIES.get(kind // 100, BUS)


@lru_cache(10_000)
def ordinal(day: str) -> int:
    return date(int(day[:4]), int(day[4:6]), int(day[6:])).toordinal()


def service_days(
    feed: zipfile.ZipFile, first: int, last: int, *, lasting: bool = False
) -> dict[str, int]:
    """The days from first to last on which each service runs: a bit for each. In a
    lasting feed those that run until its end go on after it."""
    count = last - first + 1
    weekdays = [
        sum(1 << i for i in range(count) if (first + i - 1) % 7 == weekday)
        for weekday in range(7)
    ]
    names = [f"{date(2024, 1, d):%A}".lower() for d in range(1, 8)]
    days = defaultdict(int)
    weeks = list(rows(feed, "calendar"))
    never = max((c["end_date"] for c in weeks), default="") if lasting else None
    for c in weeks:
        start = max(0, ordinal(c["start_date"]) - first)
        end = min(count, ordinal(c["end_date"]) - first + 1)
        if c["end_date"] == never:
            end = count
        if start < end:
            week = sum(
                all_of_them
                for name, all_of_them in zip(names, weekdays, strict=True)
                if c[name] == "1"
            )
            days[c["service_id"]] = week & ((1 << end) - (1 << start))
    for service, day, change in columns(
        feed, "calendar_dates", "service_id", "date", "exception_type"
    ):
        at = ordinal(day) - first
        if 0 <= at < count:
            if change == "1":
                days[service] |= 1 << at
            else:
                days[service] &= ~(1 << at)
    return days


def clocks(calls: list[Call]) -> list[int] | None:
    """Arrival and departure of each call. Feeds may leave out those of small
    stops: they are spread between the calls before and after."""
    known = {}
    for i, c in enumerate(calls):
        given = c.arrival.strip() or c.departure.strip()
        if given:
            known[i] = seconds(given), seconds(c.departure.strip() or given)
    if 0 not in known or len(calls) - 1 not in known:
        return None
    if len(known) == len(calls):
        return [time for both in known.values() for time in both]
    times = [*known[0]]
    for a, b in pairwise(sorted(known)):
        start, end = known[a][1], known[b][0]
        for i in range(a + 1, b):
            times += [start + (end - start) * (i - a) // (b - a)] * 2
        times += known[b]
    return times


def trips(
    feed: zipfile.ZipFile, wanted: Container[str]
) -> Iterator[tuple[str, list[Call]]]:
    """The calls of each wanted trip; those of one trip follow each other in every
    feed."""
    for trip, some in groupby(columns(feed, "stop_times", *CALL), itemgetter(0)):
        if trip in wanted:
            calls = list(map(Call._make, some))
            order = [int(c.order or 0) for c in calls]
            if any(map(gt, order, order[1:])):
                calls.sort(key=lambda c: int(c.order or 0))
            yield trip, calls


def latin(text: str) -> bool:
    """Whether people who read English or Polish can read it."""
    return all(c < "ʰ" or not c.isalpha() for c in text)


def english(feed: zipfile.ZipFile) -> dict[str, str]:
    """The English names of stops with another alphabet: by number and by name."""
    names = {}
    for t in rows(feed, "translations"):
        # The older kind of table has neither languages nor fields of others.
        if t.get("language", t.get("lang", "")).lower() != "en":
            continue
        if t.get("table_name", "stops") != "stops":
            continue
        if t.get("field_name", "stop_name") != "stop_name":
            continue
        key = t.get("record_id") or t.get("field_value") or t.get("trans_id")
        if key and t.get("translation"):
            names[key] = t["translation"]
    return names
