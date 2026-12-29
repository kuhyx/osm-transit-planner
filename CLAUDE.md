# osm-transit-planner

Trip planner by public transport on an OpenStreetMap map: Flutter, Android + web.
Created by todoImplementer from todo note `f4ce0990`.

## Commands

- run: `./run.sh`
- test: `scripts/check_coverage.sh` (all tests + 100 % line coverage)
- lint: `fvm flutter analyze`
- deploy: `git -C ~/src/osm-transit-planner pull --ff-only && ~/src/osm-transit-planner/scripts/deploy.sh` (release build onto kuhy's app store, no phone attached; health = the store serves it)
- published apk without kuhy's phone: `EMULATOR_AVD=pixel6a_phone_apks EMULATOR_MEM_MB=3072 ~/.claude/scripts/emulator_run.sh boot` (its image runs no arm64 code since 2026-12-28, so build the same commit with `fvm flutter build apk --release --target-platform=android-x64`; it stops when `emulator_run.sh` was not called for 5 min; its software renderer crashes the emulator, not the app, at most first moves with a trip open: use a copy of the script with `-gpu host` instead of `-gpu swiftshader_indirect`), then `adb -s SERIAL install X.apk` and `am start -a android.intent.action.VIEW -d 'osmtransit://trip?...'`. For the calendar beside it: `tool/demo_apk.sh` and `tool/demo.dart` of `~/src/google-calendar-client`, `adb -s SERIAL reverse tcp:8099 tcp:8099`
- test-changed: `scripts/test_changed.sh`
- coverage: n/a: dropped (kuhy, 2026-11-27)
- coverage-gaps: n/a: dropped (kuhy, 2026-11-27)

## Rules

- Write the failing check first, then the code. Commit with a `Todo: f4ce0990` trailer.
- Line coverage stays at 100 % (kuhy's demand); no coverage-ignore comments.
- `lib/core` is logic without widgets, `lib/ui` the screens. Widgets come from
  `package:material_ui`, not `flutter/material`.
- The icon (`assets/icon`, Android and web files) is `pin-bus` of
  `~/src/testsAndMisc/python_pkg/app_icons`; change it there and generate again. The
  launcher name is `Transit`: that family allows letters only, 10 at most.
- Every text goes through `S` (`lib/core/strings.dart`), English and Polish.
- Address search falls back to Photon (fair use: only when Transitous has no
  exact match or the text has a house number).
- What is at a point of the map (a tap, a held point) is Nominatim's answer: it knows
  the building, Transitous only the nearest address points, often a neighbour's. Its
  policy: only on a user's action, at most one request a second.
- Search nearby (`lib/core/nearby.dart`, kinds in `place_type.dart`, screens
  `nearby_page.dart`, `nearby_panel.dart`, `spot_sheet.dart`) asks Overpass, only when
  the user submits: fair use is 10 000 questions a day. One question widens by itself
  from 1 to 5 and 25 km. `Planner.nearby` is null on the public page (`site_start.dart`).
- Reviews (`lib/core/reviews.dart`) are Mangrove's, without those it marks as generated.
  They are few (2026-12-29: 151 places in Warsaw). Google's may not be shown on a map
  that is not Google's, nor scraped, hence only a link (`googleReviews`).
- Companies (`lib/core/companies.dart`) come from firmy.ai's keyless MCP server:
  30 requests per 10 s; ask it only for what the map lacks nearby.
- Saved places (`takeout.dart`, `saved_*.dart`) come from a Google Takeout ZIP.
  Lists hold only links; most have no coordinates, just a place id, whose first
  half is an S2 cell near the place. `SavedPlaces.settle` then asks OSM by name.
  An `emoji.json` added to the ZIP gives the lists the emoji Google leaves out.
  The second half (`SavedPlace.id`) tells places apart: exact positions once known
  outlive a new export, which has rough ones or none (`0x0`).
  For a house number that rough one is good to some 20 m, so `settle` believes no
  other place than that, and looks an older exact one up again (number 15 stood at 11).
- Places saved or moved in the app (`save_sheet.dart`, `SavedPlace.own`) outlive an
  import too. kuhy left Google Maps, so the app holds the only copy: every deletion
  goes through `changeSaved`, which offers to undo it.
- Android code: `MainActivity.kt` says whether the network is metered and opens the
  share sheet. Android calls a VPN metered even on Wi-Fi unless it
  says otherwise, so there the Wi-Fi below it is asked. `DownloadService.kt` only
  shows the notification that keeps the app running; Dart downloads.
- Trips go to kuhy's own calendar app through `calendar_handoff` (`~/src/utils`) and
  to no other (kuhy, 2026-12-26: "ALL my existing AND future apps should use MY own
  calendar app"), so a browser shows no button for it.
- Such an event holds the trip as a link (`TripRoute` of `trip_map` in `~/src/utils`,
  which also draws the calendar's map). The calendar opens the link: `OpenTripActivity.kt`
  -> `MainActivity.kt` -> `handed_trip.dart` -> `Planner.openRoute`, which plans it again
  for that time. A change of the format has to read the links of old events.
- Trips that Google Maps put into the calendar come the same way, with the lines but
  without their ways, often months ahead. Timetables reach some 29 days (2026-12-29), so
  `Planner.openRoute` then shows the last such weekday that has one, and says so
  (`tooFar`, `StandInBanner`).
- A trip in stages is a `Journey` (`lib/core/journey.dart`, its
  times `journey_plan.dart`, screen `stages_panel.dart`);
  a trip in one go has none (`Planner.journey` is null). The times to leave and to
  arrive are those of each `Stage`. Planning goes from the last stage back (as late as
  the times allow), then from the first on (what is not possible comes later). After a
  time to leave, stages go on at once until there is a time to arrive. Street
  ways are asked for once and kept, which saves plans.
- Two times set in a row that cannot both be kept are a `Clash` (`JourneyPlan.clash`):
  the app never gives way in silence (kuhy, 2026-12-26). `clash_dialog.dart` opens by
  itself once and offers to move one (no later than) or the other (no earlier than);
  left as they are, a warning stays in the panel.
- Saved trips (`saved_trips.dart`, `save_trip.dart`) are journeys in the preferences,
  the only copy too: `offerUndo` after a deletion or a replacement. "My location" is
  saved as its address. One whose times are all over opens on the first day that has
  them all ahead (`Journey.upcoming`); the saved one keeps its day until saved again.
- The map's buttons and credits stay right above the sheet (`MapView.covered`), up to
  half the page; higher up the sheet covers them.
- `Tracking` (`lib/core/tracking.dart`): positions come as often as the device has them,
  the compass some 50 times a second. The beam (`here_marker.dart`) listens to the
  compass itself (`pointing`): never rebuild the page for it. `following` keeps the map
  at the dot until it is dragged or shows something else.
- `Underway` (`lib/core/underway.dart`): off the way for 3 s, the trip goes on from where
  he is, in the mode chosen, or on foot when no ride is quicker; without an answer
  the old one stays. `Way` is how far from a trip one may be (streets little, rides much),
  `Follower` the pace: 30 s between two questions, as Transitous counts them. Nothing
  changes under another page (`hereName` is null), before the time of the trip, or
  while he was never on it. A toast tells of it (`onNewWay`), and of a time to arrive
  that cannot be kept any more. Its tests walk through `test/town.dart`.
- To a place nearby Transitous has no rides, as one is there on foot sooner: then the
  walk opens (`walkInstead`), until the next place or a tap on a mode.
- Clock times go through `lib/core/zones.dart`: a `TZDateTime` never leaves it as an
  instant, as its `toLocal()` is UTC, not the zone of the device.
- `assets/emoji.tsv` (all emoji by category, English and Polish names) is made by
  `scripts/make_emoji.py`.
- Shared places (`lib/core/share.dart`) are short on purpose:
  `https://maps.google.com/?q=52.22970,21.01220`, and `&cid=` with
  `SavedPlace.id` as a decimal number only when the position is rough: that opens
  the right place even with a wrong position (both tried in a browser and in
  Google Maps 26.14 for Android). kuhy's calendar app
  (google-calendar-client, `lib/core/place.dart`) reads both and shows a map.
- `Inbox` (`lib/core/inbox.dart`): `adb push` a Takeout ZIP or a file
  `offline` to `/sdcard/Android/data/com.kuhy.osm_transit_planner/files/import`
  and the app imports it, or downloads the regions named in it by id (none: those
  on the device, else `warsaw`), when next opened. Push as `*.part`, then rename. If adb makes the folder, `chmod 777` it: the app cannot
  read it otherwise (tried on Android 16 and 17).
- Data is Transitous (`lib/core/transitous.dart`). Its policy: open source,
  non-commercial, at most 720 plans a day, contact in the User-Agent, link to
  sources. Never poll it or call it from tests; tests replay `test/fixtures`.
- Offline (`lib/core/offline`, Android only; hidden on the web): one file per part
  (timetable, places, map) and region of `scripts/offline/catalogue` (the world as
  Geofabrik divides it, made by `make_regions.py`); a country with several regions
  has its timetable itself, which comes with any of them (in Poland: the trains).
- `scripts/offline/build_on_pc.sh` packs them on kuhy's PC in the builds `batches.py`
  makes, one at a time (kuhy wants no GitHub Actions). The user timers
  `osm-offline-{poland,world,maps}` run it (timetables of Poland every night, of the
  world on Mondays, maps when `due.py` names some). `scripts/offline/install_timers.sh`,
  run from `~/src/osm-transit-planner`, links them from there, so a pull is enough
  after a change. By hand: `build_on_pc.sh maps japan kanto`; what a timer did:
  `journalctl --user -u osm-offline-poland`.
  `publish.py` uploads to releases `offline-3-CONTINENT-PART` and makes the manifest
  from the list of all files, so builds may run side by side. It is the only file of
  the branch `offline-3-manifest`: replaced in a release it was gone for a minute. A format
  change needs a new tag, in `publish.py`, `site_data.py` and `downloads.dart`:
  installed apps keep reading the old one.
- A region `within` another goes away once the bigger one is there. File names
  carry their date, so a half download only goes on with the same file.
- `FailoverSource` asks Transitous first and the files only when that fails or
  is slow. Files are read anew on an isolate for each answer, so widget tests
  that touch them need `tester.runAsync`.
- After a change of a packer run `scripts/offline/make_fixtures.py` (needs
  `osmium`); the tests read what the real packers wrote.
