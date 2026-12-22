#!/usr/bin/env python3
"""Shrinks recorded Transitous answers to what the app reads.

Usage: trim_fixture.py FILE...  (rewrites in place)
Drops unread fields and thins long line shapes; every kept value is as recorded.
"""

import json
import pathlib
import sys

KEEP = set(
    ["itineraries", "direct", "legs", "from", "to", "legGeometry", "points", "precision", "length", "intermediateStops", "name", "stopId", "lat", "lon", "tz", "track", "scheduledTrack", "arrival", "departure", "scheduledArrival", "scheduledDeparture", "startTime", "endTime", "scheduledStartTime", "scheduledEndTime", "duration", "transfers", "distance", "mode", "realTime", "cancelled", "headsign", "agencyName", "displayName", "routeId", "routeColor", "routeTextColor", "routeShortName", "routeLongName", "alerts", "headerText", "previousPageCursor", "nextPageCursor", "stopTimes", "place"]
)
MAX_POINTS = 60


def decode(text):
    values, shift, value = [], 0, 0
    for char in text:
        byte = ord(char) - 63
        value |= (byte & 31) << shift
        shift += 5
        if byte < 32:
            values.append(~(value >> 1) if value & 1 else value >> 1)
            shift = value = 0
    points, lat, lon = [], 0, 0
    for i in range(0, len(values), 2):
        lat, lon = lat + values[i], lon + values[i + 1]
        points.append((lat, lon))
    return points


def encode(points):
    out, last = [], (0, 0)
    for point in points:
        for now, before in zip(point, last):
            delta = now - before
            value = ~(delta << 1) if delta < 0 else delta << 1
            while value >= 32:
                out.append(chr((value & 31 | 32) + 63))
                value >>= 5
            out.append(chr(value + 63))
        last = point
    return "".join(out)


def thin(text):
    points = decode(text)
    assert encode(points) == text
    step = -(-len(points) // MAX_POINTS) or 1
    return encode(points[:-1][::step] + points[-1:])


def trim(node):
    if isinstance(node, list):
        return [trim(item) for item in node]
    if not isinstance(node, dict):
        return node
    kept = {key: trim(value) for key, value in node.items() if key in KEEP}
    if "points" in kept:
        kept["points"] = thin(kept["points"])
        kept.pop("length", None)
    return kept


for name in sys.argv[1:]:
    path = pathlib.Path(name)
    data = trim(json.loads(path.read_text()))
    path.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
