#!/usr/bin/env python3
"""Packs a tiny made-up country for the tests: test/fixtures/offline.

usage: make_fixtures.py   (after a change of a packer or of this city)

Trams go from Wolska to Centrum and Rondo, buses from there to Idzikowskiego;
the timetable is that of 2026-12-22 to 28. The trains of the country have a file
of their own, that of 2026-12-20 to 31. Białystok is another region. Trains from
Portugal go on to Spain, where the clocks are an hour ahead; "abroad" has places in
three countries, two of them with other alphabets.
"""

import tempfile
import zipfile
from datetime import date
from pathlib import Path

import build_places
from regions import Outline
from timetables import Timetables
from write_timetable import write

FIXTURES = Path(__file__).parents[2] / "test/fixtures/offline"

CITY = {
    "agency": "agency_id,agency_name,agency_timezone\n1,ZTM Warszawa,Europe/Warsaw\n",
    "routes": """route_id,agency_id,route_type,route_short_name,route_long_name,route_color,route_text_color
T1,1,0,1,,D61E1E,FFFFFF
B2,1,3,2,,,
B3,1,3,3,,,
N1,1,3,N1,,,
M1,1,1,M1,,1470BD,FFFFFF
""",
    "stops": """stop_id,stop_name,stop_code,stop_lat,stop_lon,wheelchair_boarding
w1,Wolska,01,52.2292,20.9530,1
c1,Centrum,01,52.2200,20.9900,1
c2,Centrum,02,52.2203,20.9905,1
r1,Rondo,01,52.2100,21.0100,2
r2,Rondo,02,52.2120,21.0130,1
i1,Idzikowskiego,01,52.1890,21.0355,1
i2,Dolna,01,52.1850,21.0400,1
m1,Plac,,52.2300,21.0100,1
""",
    "calendar_dates": "service_id,date,exception_type\n"
    + "".join(f"week,202612{d},1\n" for d in (22, 23, 24, 28))
    + "".join(f"end,202612{d},1\n" for d in (25, 26, 27))
    + "eve,20261224,1\neve,20261223,2\n",
    "frequencies": "trip_id,start_time,end_time,headway_secs\nm,6:00:00,22:00:00,600\n",
    "shapes": """shape_id,shape_pt_lat,shape_pt_lon,shape_dist_traveled
s2,52.2203,20.9905,0
s2,52.2200,21.0005,0.7
s2,52.21995,21.0055,1.0
s2,52.2199,21.0105,1.3
s2,52.2120,21.0130,2.2
s2,52.1890,21.0355,5.2
""",
}

RAIL = {
    "agency": "agency_id,agency_name,agency_timezone\n2,PKP Intercity,Europe/Warsaw\n",
    "routes": """route_id,agency_id,route_type,route_short_name,route_long_name
IC,2,2,IC,
R7,2,106,R7,
""",
    "stops": """stop_id,stop_name,stop_lat,stop_lon
lodz,Łódź Fabryczna,51.7700,19.4700
waw,Warszawa Centralna,52.2205,20.9890
east,Warszawa Wschodnia,52.2520,21.0520
bia,Białystok,53.1300,23.1300
""",
    "calendar": "service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,"
    "start_date,end_date\nall,1,1,1,1,1,1,1,20261201,20261231\n",
    "shapes": """shape_id,shape_pt_lat,shape_pt_lon
r,52.2205,20.9890
r,52.2300,21.0300
r,52.2520,21.0520
""",
}


BORDER = {
    "agency": "agency_id,agency_name,agency_timezone\n"
    "1,CP,Europe/Lisbon\n2,Renfe,Europe/Madrid\n",
    "routes": """route_id,agency_id,route_type,route_short_name,route_long_name
C,1,2,Celta,
M,2,2,MD,
""",
    "stops": """stop_id,stop_name,stop_lat,stop_lon
porto,Porto,41.1488,-8.5855
valenca,Valença,42.0252,-8.6360
vigo,Vigo,42.2340,-8.7120
""",
    "calendar": "service_id,monday,tuesday,wednesday,thursday,friday,saturday,sunday,"
    "start_date,end_date\nall,1,1,1,1,1,1,1,20261201,20261231\n",
    "calendar_dates": "service_id,date,exception_type\neve,20261224,1\n",
}


def clock(seconds: int) -> str:
    return f"{seconds // 3600}:{seconds // 60 % 60:02}:{seconds % 60:02}"


class Feed:
    """The trips.txt and stop_times.txt of a feed."""

    def __init__(self) -> None:
        self.trips = (
            "trip_id,route_id,service_id,trip_headsign,trip_short_name,"
            "wheelchair_accessible,shape_id\n"
        )
        self.times = (
            "trip_id,arrival_time,departure_time,stop_id,pickup_type,drop_off_type,"
            "platform,shape_dist_traveled\n"
        )

    def trip(self, about: str, start: str, calls: list) -> None:
        """Each call is (stop, minutes from the start[, rest of the columns])."""
        self.trips += about + "\n"
        hours, minutes = map(int, start.split(":"))
        for stop, after, *rest in calls:
            at = clock((hours * 60 + minutes + after) * 60)
            columns = rest[0] if rest else ",,,"
            self.times += f"{about.split(',')[0]},{at},{at},{stop},{columns}\n"

    def save(self, path: Path, tables: dict[str, str]) -> None:
        with zipfile.ZipFile(path, "w") as file:
            for name, text in tables.items():
                file.writestr(f"{name}.txt", text)
            file.writestr("trips.txt", self.trips)
            file.writestr("stop_times.txt", self.times)


def city() -> Feed:
    feed = Feed()
    for service in ("week", "end"):
        for i in range(73):
            # Every other tram is a low one.
            feed.trip(
                f"t{service}{i},T1,{service},Rondo,,{1 + i % 2},",
                f"{5 + i // 4}:{i % 4 * 15:02}",
                [("w1", 0), ("c1", 10), ("r1", 15)],
            )
        for i in range(55):
            feed.trip(
                f"b{service}{i},B2,{service},Dolna,,1,s2",
                f"{5 + i // 3}:{i % 3 * 20 + 5:02}",
                [
                    ("c2", 0, ",,,0"),
                    ("r2", 6, ",,,2.2"),
                    ("i1", 16, ",,,5.2"),
                    ("i2", 20),
                ],
            )
    # Leaves after the bus of 12:05 and overtakes it.
    feed.trip(
        "fast,B2,week,Dolna,,1,s2",
        "12:07",
        [("c2", 0), ("r2", 3), ("i1", 8), ("i2", 10)],
    )
    feed.trip(
        "eve,B3,eve,Dolna,,,",
        "12:00",
        [("w1", 0), ("c1", 10, "1,,,"), ("r1", 20, ",1,,"), ("i1", 40), ("i2", 45)],
    )
    for service in ("week", "end"):
        feed.trip(
            f"n{service},N1,{service},Dolna,,1,", "24:30", [("w1", 0), ("i1", 30)]
        )
    feed.trip("m,M1,week,Plac,,1,", "6:00", [("c1", 0), ("m1", 3)])
    feed.trip("m2,M1,end,Plac,,1,", "10:00", [("c1", 0), ("m1", 3)])
    feed.trip("none,B3,never,Dolna,,,", "9:00", [("w1", 0), ("i1", 9)])
    return feed


def rail() -> Feed:
    feed = Feed()
    feed.trip(
        "ic,IC,all,Białystok,131 Batory (Px61),1,r",
        "10:00",
        [("lodz", 0), ("waw", 90, ",,III/5,"), ("east", 100), ("bia", 220)],
    )
    feed.trip("r,R7,all,Warszawa Wschodnia,,1,r", "8:00", [("waw", 0), ("east", 9)])
    feed.trip("far,R7,all,Białystok,,1,", "8:00", [("lodz", 0), ("bia", 300)])
    return feed


def border() -> Feed:
    feed = Feed()
    feed.trip("c,C,all,Valença,,1,", "8:00", [("porto", 0), ("valenca", 120)])
    # By the clock of Madrid.
    feed.trip("m,M,all,Vigo,,1,", "11:30", [("valenca", 0), ("vigo", 30)])
    feed.trip("n,M,eve,Vigo,,1,", "0:30", [("valenca", 0), ("vigo", 30)])
    return feed


def node(number: int, lat: float, lon: float, **tags: str) -> str:
    inside = "".join(
        f'<tag k="{k.replace("__", ":")}" v="{v}"/>' for k, v in tags.items()
    )
    return f'<node id="{number}" version="1" lat="{lat}" lon="{lon}">{inside}</node>\n'


def places() -> str:
    warsaw = {"addr__city": "Warszawa"}
    street = "addr__street"
    number = "addr__housenumber"
    nodes = [
        (52.2292, 20.9518, {street: "Wolska", number: "117", **warsaw}),
        (52.2293, 20.9510, {street: "Wolska", number: "119;121", **warsaw}),
        (52.1893, 21.0360, {street: "Idzikowskiego", number: "4", **warsaw}),
        # Whose city is left out: that of the neighbour.
        (52.1895, 21.0365, {street: "Idzikowskiego", number: "10"}),
        (52.1897, 21.0370, {street: "Idzikowskiego", number: "10/16"}),
        (52.2500, 21.0300, {street: "11 Listopada", number: "5", **warsaw}),
        (52.1500, 20.8500, {"addr__place": "Reguły", number: "3"}),
        (52.2200, 20.9900, {"name": "Centrum", "railway": "tram_stop"}),
        (52.2203, 20.9905, {"name": "Centrum", "highway": "bus_stop"}),
        (52.2280, 20.9905, {"name": "Centrum", "highway": "bus_stop"}),
        (52.2290, 20.9530, {"name": "Bar Wolska", "amenity": "bar"}),
        (52.2350, 20.9600, {"name": "Wola", "place": "suburb"}),
        (52.4000, 21.3500, {"name": "Las", "leisure": "park"}),
        (53.1300, 23.1300, {"name": "Białystok", "place": "city"}),
        (52.2480, 21.0290, {"name": "Turn", "highway": "turning_circle"}),
        (52.2495, 21.0290, {}),
        (52.2505, 21.0310, {}),
    ]
    cinema = (
        '<way id="1" version="1"><nd ref="16"/><nd ref="17"/>'
        '<tag k="name" v="Kino Muranów"/><tag k="amenity" v="cinema"/></way>'
    )
    return extract(nodes, cinema)


def extract(nodes: list[tuple], ways: str = "") -> str:
    body = "".join(
        node(i, lat, lon, **tags) for i, (lat, lon, tags) in enumerate(nodes, 1)
    )
    return f'<osm version="0.6" generator="made up">\n{body}{ways}</osm>\n'


def abroad() -> str:
    def named(name: str, **more: str) -> dict[str, str]:
        return {"name": name} | {f"name__{k}": v for k, v in more.items()}

    def house(street: str, number: str, city: str) -> dict[str, str]:
        found = {"addr__street": street, "addr__housenumber": number}
        return found | {"addr__city": city}

    vienna = named("Wien", en="Vienna", pl="Wiedeń")
    kyiv = named("Київ", en="Kyiv", pl="Kijów")
    return extract(
        [
            (48.2085, 16.3721, house("Große Straße", "1", "Wien")),
            (48.2090, 16.3721, house("Große Straße", "3", "Wien")),
            (48.2082, 16.3738, vienna | {"place": "city"}),
            (50.4501, 30.5234, house("Хрещатик", "22", "Київ")),
            (50.4501, 30.5230, named("Хрещатик", en="Khreshchatyk") | {"highway": "x"}),
            (50.4500, 30.5236, kyiv | {"place": "city"}),
            (
                35.6812,
                139.7671,
                named("東京駅", ja_rm="Tōkyō-eki") | {"railway": "halt"},
            ),
            (35.7000, 139.7000, named("神社") | {"tourism": "yes"}),
        ]
    )


def pack(region: str, feed: Feed, tables: dict[str, str], days: tuple) -> bytes:
    first, last = (date(2026, 12, day).toordinal() for day in days)
    table = Timetables([{"id": region}], first, last)
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "feed.zip"
        feed.save(path, tables)
        with zipfile.ZipFile(path) as file:
            table.add(file)
    packed, about = write(table, table.files()[region])
    print(f"{region}: {about}")
    return packed.gzipped()


def main() -> None:
    FIXTURES.mkdir(parents=True, exist_ok=True)
    files = {
        "warsaw.bin.gz": pack("warsaw", city(), CITY, (22, 31)),
        "poland.bin.gz": pack("poland", rail(), RAIL, (20, 31)),
        "portugal.bin.gz": pack("portugal", border(), BORDER, (20, 31)),
    }
    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder) / "country.osm"
        path.write_text(places())
        for region in ("warsaw", "podlaskie"):
            found = build_places.Places(Outline.of(region))
            found.read(str(path))
            files[f"{region}.places"] = found.write()
        path.write_text(abroad())
        found = build_places.Places(None)
        found.read(str(path))
        files["abroad.places"] = found.write()
    for name, data in files.items():
        (FIXTURES / name).write_bytes(data)


if __name__ == "__main__":
    main()
