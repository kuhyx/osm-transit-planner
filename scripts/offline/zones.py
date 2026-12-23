"""Which clock people use at a place."""

from collections import Counter
from collections.abc import Sequence
from datetime import UTC, date, datetime, timedelta
from functools import cache
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError

import tzfpy

# People and timetables there use the clock of Beijing.
SAME = {"Asia/Urumqi": "Asia/Shanghai"}
# How far ahead the clocks are compared.
YEAR = 366


@cache
def noon(zone: str, day: int) -> int:
    """When it is noon there on a day, in seconds from noon in Greenwich."""
    local = datetime.combine(date.fromordinal(day), datetime.min.time())
    local += timedelta(hours=12)
    there = local.replace(tzinfo=ZoneInfo(zone))
    return int((there - local.replace(tzinfo=UTC)).total_seconds())


@cache
def clock(zone: str) -> tuple[int, ...]:
    today = date.today().toordinal()
    return tuple(noon(zone, today + i) for i in range(YEAR))


def known(zone: str) -> bool:
    try:
        ZoneInfo(zone)
    except (ZoneInfoNotFoundError, ValueError, OSError):
        return False
    return True


def zone_at(at: tuple[int, int]) -> str:
    """The zone of a position in 1e-5 degrees."""
    name = tzfpy.get_tz(at[1] / 1e5, at[0] / 1e5)
    return SAME.get(name, name) or "Etc/UTC"


def zones_of(places: Sequence[tuple[int, int]]) -> tuple[list[str], list[int]]:
    """The zones of some positions, the most common first, and the number of the
    one of each. Those whose clocks show the same are one."""
    names = [zone_at(at) for at in places]
    first: dict[tuple, str] = {}
    for name, _ in Counter(names).most_common():
        first.setdefault(clock(name), name)
    order = {name: i for i, name in enumerate(first.values())}
    number = {name: order[first[clock(name)]] for name in set(names)}
    return list(order) or ["Etc/UTC"], [number[name] for name in names]
