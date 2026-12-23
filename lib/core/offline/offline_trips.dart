import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/router.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

const _hour = 3600;

/// Marks the pages that come from here, so that the next one does too.
const offlineCursor = 'offline:';

/// Answers a [PlanQuery] from downloaded timetables.
PlanPage planOffline(Timetable table, PlanQuery query, {String? cursor}) {
  final day = table.dayOf(query.time);
  if (table.knownDay(day) == null) {
    throw const ApiException('no timetable for this day');
  }
  final router = Router(
    table,
    query.from,
    query.to,
    vehicles: query.vehicles,
    wheelchair: query.wheelchair,
  );
  final time = query.time.millisecondsSinceEpoch ~/ 1000;
  final parts = cursor?.substring(offlineCursor.length).split(':');
  final (found, end) = switch (parts) {
    null when query.arriveBy => (_before(router, time, time), null),
    null => _after(router, time),
    ['after', final from] => _after(router, int.parse(from)),
    _ => (_before(router, int.parse(parts[1]), int.tryParse(parts[2])), null),
  };
  final later = end ?? found.firstOrNull?.start;
  final first = found.lastOrNull;
  final earlier = first == null
      ? null
      : end == null
      ? '${first.start - 60}:${first.end - 1}'
      : '${parts == null ? time - 60 : first.start - 60}:';
  return PlanPage(
    trips: [for (final j in found) _itinerary(table, query, j)],
    earlier: earlier == null ? null : '${offlineCursor}before:$earlier',
    later: later == null ? null : '${offlineCursor}after:${later + 60}',
    offline: true,
  );
}

/// The trips of the next hour, or of more hours when there are none, and the
/// time up to which they go.
(List<Journey>, int) _after(Router router, int time) {
  var from = time;
  for (final hours in const [1, 2, 5]) {
    final found = router.search(first: from, last: from + hours * _hour);
    from += hours * _hour;
    if (found.isNotEmpty) return (found, from);
  }
  return (router.search(first: from, last: from + 16 * _hour), from);
}

/// The last trips that leave before [time] and arrive before [arrival].
List<Journey> _before(Router router, int time, int? arrival) => router.search(
  first: time - 24 * _hour,
  last: time,
  arrival: arrival,
  enough: 6,
);

DateTime _instant(int seconds) =>
    DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);

Itinerary _itinerary(Timetable table, PlanQuery query, Journey journey) {
  final legs = <Leg>[];
  final (start, end) = (journey.rides.first, journey.rides.last);
  var at = StopCall(
    name: 'START',
    position: query.from,
    tz: _call(table, start, start.board).tz,
  );
  var time = journey.start;
  void walkTo(StopCall place, int seconds) {
    if (seconds > 0) {
      legs.add(walkLeg(at, place, _instant(time), Duration(seconds: seconds)));
    }
    time += seconds;
  }

  for (final (i, ride) in journey.rides.indexed) {
    final leg = _ride(table, ride);
    final metres = metresBetween(at.position, leg.from.position);
    walkTo(leg.from, i == 0 ? journey.access : walkSeconds(metres));
    legs.add(leg);
    at = leg.to;
    time = ride.arrival;
  }
  walkTo(
    StopCall(
      name: 'END',
      position: query.to,
      tz: _call(table, end, end.leave).tz,
    ),
    journey.egress,
  );
  return Itinerary(
    start: _instant(journey.start),
    end: _instant(journey.end),
    transfers: journey.rides.length - 1,
    legs: legs,
  );
}

/// A walk in a straight line: there are no streets to follow offline.
Leg walkLeg(StopCall from, StopCall to, DateTime start, Duration duration) =>
    Leg(
      mode: 'WALK',
      from: from,
      to: to,
      start: start,
      end: start.add(duration),
      points: [from.position, to.position],
      distance: duration.inSeconds * 1.25,
    );

StopCall _call(Timetable table, Ride ride, int i) {
  final number = ride.pattern.stops[i];
  final stop = table.stops[number];
  return StopCall(
    name: stop.name,
    position: stop.position,
    tz: table.zoneAt(number),
    arrival: _instant(ride.day + ride.run.arrival(i)),
    departure: _instant(ride.day + ride.run.departure(i)),
    track: stop.platform.isEmpty ? null : stop.platform,
  );
}

Leg _ride(Timetable table, Ride ride) => Leg(
  mode: ride.pattern.line.vehicle.apiModes.last,
  from: _call(table, ride, ride.board),
  to: _call(table, ride, ride.leave),
  start: _instant(ride.departure),
  end: _instant(ride.arrival),
  points: table.path(ride.pattern, ride.board, ride.leave),
  line: ride.pattern.line,
  stops: [
    for (var i = ride.board + 1; i < ride.leave; i++) _call(table, ride, i),
  ],
);

/// What leaves from the stops called like [stop], close to it.
List<Departure> departuresOffline(
  Timetable table,
  StopCall stop,
  DateTime time,
) {
  final from = time.millisecondsSinceEpoch ~/ 1000;
  final today = table.dayOf(time);
  final found = <Departure>[];
  for (final MapEntry(key: id, value: metres)
      in table.stopsNear(stop.position, 500).entries) {
    if (metres > 30 && table.stops[id].name != stop.name) continue;
    for (final (p, i) in table.callsAt(id)) {
      final pattern = table.patterns[p];
      if (!pattern.canBoard(i)) continue;
      for (var day = today - 1; day <= today + 1; day++) {
        final known = table.knownDay(day);
        if (known == null) continue;
        final start = table.startOf(day, pattern.zone);
        for (final run in pattern.runs) {
          final leaves = start + run.departure(i);
          if (leaves < from || leaves > from + 12 * _hour) continue;
          if (!run.runsOn(known)) continue;
          found.add(
            Departure(
              line: pattern.line,
              time: _instant(leaves),
              scheduled: _instant(leaves),
              realTime: false,
              cancelled: false,
              tz: table.zoneAt(id),
              track: _call(table, Ride(pattern, run, start, i, i), i).track,
            ),
          );
        }
      }
    }
  }
  found.sort((a, b) => a.time.compareTo(b.time));
  return found.take(40).toList();
}

/// A walk all the way, as long as the straight line makes it.
Itinerary walkOffline(LatLng from, LatLng to, DateTime time) {
  final leg = walkLeg(
    StopCall(name: 'START', position: from),
    StopCall(name: 'END', position: to),
    time,
    Duration(seconds: walkSeconds(metresBetween(from, to))),
  );
  return Itinerary(start: time, end: leg.end, transfers: 0, legs: [leg]);
}
