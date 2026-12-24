"""The lines vehicles drive along, cut at the stops."""

from bisect import bisect_left, bisect_right
from collections.abc import Iterator
from itertools import groupby, pairwise
from operator import itemgetter
from zipfile import ZipFile

from gtfs import columns
from packing import grid

# How far a simplified line may be from the real one: 1e-5 degrees each.
SHAPE_ERROR = 5
COLUMNS = (
    *("shape_id", "shape_pt_lat", "shape_pt_lon", "shape_dist_traveled"),
    "shape_pt_sequence",
)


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


def closest(line: list, at: tuple[int, int], start: int) -> int:
    return min(
        range(start, len(line)),
        key=lambda i: (
            (line[i][0][0] - at[0]) ** 2 + ((line[i][0][1] - at[1]) * 0.6) ** 2
        ),
    )


def cut(feed: ZipFile, wanted: dict[str, dict]) -> Iterator[tuple[tuple, list]]:
    """The points between two stops, by the hops of each shape: (its number)
    -> (way at the start, at the end, first stop, last stop)."""
    for shape, some in groupby(columns(feed, "shapes", *COLUMNS), itemgetter(0)):
        if shape not in wanted:
            continue
        line = [
            (grid(lat, lon), float(way or -1))
            for _, lat, lon, way, _ in sorted(some, key=lambda p: int(p[4] or 0))
        ]
        measured = line[-1][1] > 0
        ways = [way for _, way in line]
        rising = all(a <= b for a, b in pairwise(ways))
        nearest = 0
        for hop, (start, end, a, b) in wanted[shape].items():
            if measured and start and end:
                low, high = float(start), float(end)
                if rising:
                    inner = line[bisect_right(ways, low) : bisect_left(ways, high)]
                    part = [p for p, _ in inner]
                else:
                    part = [p for p, d in line if low < d < high]
            else:
                first = closest(line, a, nearest)
                last = closest(line, b, first)
                nearest = first
                part = [p for p, _ in line[first + 1 : last]]
            yield hop, simplify([a, *part, b], SHAPE_ERROR)[1:-1]
