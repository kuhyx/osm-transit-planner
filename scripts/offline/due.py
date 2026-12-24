#!/usr/bin/env python3
"""Tells which regions need a new map or new places.

usage: due.py

Prints the batches (see batches.py) that are due, as JSON. Poland gets new ones from
the 3rd of every month, all others from the 3rd of January, April, July and October.
A region is due until both its files are from after that day, so a night that ended
early or failed goes on the next night.
"""

import json
from datetime import UTC, datetime

from batches import maps
from publish import made_since, owners

DAY = 3
PARTS = ("map", "places")


def turn(now: datetime, months: int) -> datetime:
    """The last 3rd of a month to build on, when there is one every so many months."""
    month = now.year * 12 + now.month - 1 - (now.day < DAY)
    month -= month % months
    return datetime(month // 12, month % 12 + 1, DAY, tzinfo=UTC)


def fresh(now: datetime) -> set[tuple[str, str]]:
    """The regions and parts that need nothing new."""
    monthly, quarterly = made_since(turn(now, 1)), made_since(turn(now, 3))
    return {
        (region, part)
        for region, part in quarterly
        if owners().get(region, {}).get("country") != "poland"
        or (region, part) in monthly
    }


if __name__ == "__main__":
    done = fresh(datetime.now(UTC))
    due = [
        region
        for batch in maps()
        for region in batch
        if any((region, part) not in done for part in PARTS)
    ]
    # Without a name it would be the whole world.
    print(json.dumps([" ".join(batch) for batch in maps(*due)] if due else []))
