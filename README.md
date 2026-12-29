# OSM Transit

Plans trips by bus, tram, metro, train and coach on an OpenStreetMap map.
Flutter app for Android and the web, in English and Polish.

- Search for addresses, stops and places, hold a point on the map, or start
  from where you are. Home, work and recent places are remembered.
- Compare trips: total time, lines in their own colours, walking, live delays
  and later departures of the same trip.
- Leave now, depart at or arrive by a set time; choose vehicles; sort; ask for
  wheelchair access.
- Open a trip for every step: platforms, stops on the way, the next vehicles
  and the departure board of a stop.
- Car, walking and cycling times next to public transport.
- Your position on the map, with its accuracy and the way your phone points; the map
  goes along with you after a tap on "My location".
- Leave the way of your trip and a new one is found from where you are.
- Tap the map to see which address is there, and go to it.
- Search near you with the magnifier on the map: for a name ("zabka") or for a kind of
  place, such as restaurants, pharmacies or cash machines. The nearest come first, also
  as pins on the map, with whether they are open. Tap one for its opening hours, phone,
  website, reviews and the way there.
- Trips in stages: walk to a friend, stay for an hour, drive on to the cinema. Each
  stage has its own way to travel and its own times: leave at, arrive by, or both.
  Save such a trip and open it again from the bookmark button on the map.
- Add a trip to your calendar, with every step in the notes and a map. A tap on that
  map opens the trip here again. The stages become separate events, one by one or
  all at once. This needs
  [Calendar](https://github.com/kuhyx/google-calendar-client) on Android.
- Save places: hold a point on the map or tap the bookmark next to a place, then
  pick a list or make one with its own emoji, chosen by category or by name. Tap a
  saved place to move it to another list or delete it.
- Share a place: tap a saved place or an end of the trip, or hold a point on the
  map. Others get its name and a link that opens in Google Maps.
- Your saved places from Google Maps on the map: lists with their emoji,
  favourites, starred places, home and work. Google has no way to read them
  directly, so export them once with
  [Google Takeout](https://takeout.google.com) and open the ZIP in the app
  (bookmark button). They stay on your device.
- Maps and timetables offline (Android): with the download button choose any
  country of the world, or only a region of the bigger ones (a voivodeship, a US
  state, a French region). Without internet the app then uses them by itself: map,
  address search, trips and departures, at the planned times and with estimated
  walks. Downloads go on in the background and pick up where they stopped. Where no
  operator publishes timetables there is only the map and the search.

## Data

Map: [OpenStreetMap](https://www.openstreetmap.org/copyright).
Timetables, live times, routing and address search:
[Transitous](https://transitous.org), a free community service
([sources](https://transitous.org/sources/)). Addresses it misses come from
[Photon](https://photon.komoot.io), also on OpenStreetMap data.

Most companies are not on OpenStreetMap. What the map does not know nearby is
looked up by name in the Polish company register (KRS) through
[firmy.ai](https://firmy.ai/mcp), which then receives the text you typed. The
company is shown at its registered office, which may differ from where it works.
Sole traders are not in that register.

The search near you asks [Overpass](https://overpass-api.de), which reads
OpenStreetMap; it receives what you look for and where you are. Reviews come from
[Mangrove](https://mangrove.reviews) (CC BY 4.0), which receives the area of the places
found. That collection is open but small: most places have no review in it. Google allows
its own reviews to be shown only by itself, so a button opens them there.

Transitous is for open-source, non-commercial apps and asks for at most 720
trip plans a day. The OpenStreetMap tile server is for light use too. Before
many people use this app, move it to your own servers.

The files for offline use are in the
[releases](https://github.com/kuhyx/osm-transit-planner/releases) that start with
`offline-3`, listed by the only file of the branch `offline-3-manifest`:
the map is cut from [Protomaps](https://protomaps.com), addresses come from
[Geofabrik](https://download.geofabrik.de), timetables from the feeds
[Transitous](https://transitous.org/sources/) collects, and those of PKP PLK
from [mkuran.pl](https://mkuran.pl/gtfs/). A PC at home
(`scripts/offline/build_on_pc.sh`) packs new timetables every night for Poland and
every week for all other countries, new maps and addresses every month for Poland
and four times a year for the others.

Ticket prices and crowding are not shown: the open data does not have them.

## Development

Needs [fvm](https://fvm.app); the Flutter version is in `.fvmrc`.

    ./run.sh                    # open in Chrome
    scripts/check_coverage.sh   # all tests; fails below 100 % line coverage
    fvm flutter analyze

`scripts/offline` packs and publishes the files for offline use;
`make_fixtures.py` there makes the tiny city of the offline tests (needs
`pip install osmium`).

`scripts/trim_fixture.py` shrinks newly recorded server answers in
`test/fixtures`.

Licence: MIT.
