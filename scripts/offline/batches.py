#!/usr/bin/env python3
"""Divides the world into the jobs of a workflow.

usage: batches.py map|timetable [ID...]

Prints a JSON list of texts, each with the regions or countries one job is to do.
An ID is a continent, country or region; without any it is the whole world.
Europe comes first.
"""

import json
import sys
from collections.abc import Iterable

from fetch_feeds import is_of, listed
from publish import owners
from regions import catalogue

# How much a job downloads, in megabytes: takes it less than two hours.
MAP, TIMETABLE = 1500, 600


def wanted(one: dict, ids: tuple[str, ...]) -> bool:
    about = {one["id"], one.get("country"), owners()[one["id"]]["continent"]}
    return not ids or not about.isdisjoint(ids)


def in_order(some: Iterable[dict]) -> list[dict]:
    continents = [c["id"] for c in catalogue()["continents"]]
    return sorted(
        some, key=lambda one: continents.index(owners()[one["id"]]["continent"])
    )


def maps(*ids: str) -> list[list[str]]:
    batches, full = [], MAP
    for region in in_order(r for r in catalogue()["regions"] if wanted(r, ids)):
        if full + region["mb"] > MAP:
            batches.append([])
            full = 0
        batches[-1].append(region["id"])
        full += region["mb"]
    return batches


def timetables(*ids: str) -> list[list[str]]:
    """Countries that share feeds are in one job, which gets those only once."""
    feeds = listed()
    groups: list[tuple[set[str], list[str]]] = []
    for one in in_order(o for o in owners().values() if "feeds" in o):
        own = {name for name in feeds if is_of(name, one)}
        # What runs in all of Europe is small.
        real = {name for name in own if not name.startswith("eu_")}
        if not (real or own) or not wanted(one, ids):
            continue
        same = [g for g in groups if g[0] & real]
        for group in same[1:]:
            groups.remove(group)
            same[0][0].update(group[0])
            same[0][1].extend(group[1])
        if same:
            same[0][0].update(real)
            same[0][1].append(one["id"])
        else:
            groups.append((real, [one["id"]]))
    batches, full = [], TIMETABLE
    for names, countries in groups:
        size = sum(feeds[name] for name in names) / 1e6
        if full + size > TIMETABLE:
            batches.append([])
            full = 0
        batches[-1] += countries
        full += size
    return batches


if __name__ == "__main__":
    make = {"map": maps, "timetable": timetables}[sys.argv[1]]
    print(json.dumps([" ".join(batch) for batch in make(*sys.argv[2:])]))
