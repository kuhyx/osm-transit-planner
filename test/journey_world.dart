import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

import 'fake.dart' show home, work;

final DateTime noon = DateTime.utc(2026, 12, 23, 12);
DateTime at(int minutes) => noon.add(Duration(minutes: minutes));

/// Every street way takes [street]; a tram leaves at each time of [trams] and
/// rides for 20 minutes.
class JourneyWorld extends Fake implements TripSource {
  Duration street = const Duration(minutes: 15);
  List<int> trams = [for (var m = -120; m < 240; m += 10) m];
  int cancelled = 1 << 40;
  final asked = <String>[];

  Itinerary _trip(
    String mode,
    LatLng from,
    LatLng to,
    DateTime leave,
    Duration d,
  ) {
    final start = StopCall(name: 'A', position: from);
    final end = StopCall(name: 'B', position: to);
    return Itinerary(
      start: leave,
      end: leave.add(d),
      transfers: mode == 'TRAM' ? 1 : 0,
      legs: [
        Leg(
          mode: mode,
          from: start,
          to: end,
          start: leave,
          end: leave.add(d),
          points: [from, to],
          cancelled: leave == at(cancelled),
          line: mode == 'TRAM'
              ? const Line(vehicle: Vehicle.tram, label: '1')
              : null,
        ),
      ],
    );
  }

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) async {
    asked.add('tram');
    const ride = Duration(minutes: 20);
    return PlanPage(
      offline: true,
      trips: [
        for (final m in trams)
          if (query.arriveBy
              ? !at(m).add(ride).isAfter(query.time)
              // Servers also send what has just left.
              : at(m + 10).isAfter(query.time))
            _trip('TRAM', query.from, query.to, at(m), ride),
      ],
    );
  }

  @override
  Future<Map<TravelMode, Itinerary>> direct(
    LatLng from,
    LatLng to,
    Iterable<TravelMode> modes,
    DateTime time,
  ) async {
    asked.add(modes.single.name);
    return {
      if (modes.single != TravelMode.bike)
        modes.single: _trip(modes.single.apiMode, from, to, time, street),
    };
  }
}

const pub = Place(name: 'Szramka', position: LatLng(52.21, 21));

Stage stage(Place from, Place to, TravelMode mode, [int stay = 0]) => Stage(
  from: from,
  to: to,
  mode: mode,
  stay: Duration(minutes: stay),
);

final walkThenCar = Journey([
  stage(home, pub, TravelMode.walk),
  stage(pub, work, TravelMode.car),
]);

Future<JourneyPlan> planned(JourneyPlanner planner, Journey journey) => planner
    .plan(journey, now: noon, vehicles: {...Vehicle.values}, wheelchair: false);

/// The minutes after noon at which each stage starts and ends.
List<(int, int)?> minutes(JourneyPlan p) => [
  for (final t in p.trips)
    if (t == null)
      null
    else
      (t.start.difference(noon).inMinutes, t.end.difference(noon).inMinutes),
];

/// The minutes by which each stage arrives and leaves too late.
List<(int, int)> lateness(JourneyPlan p) => [
  for (final i in Iterable<int>.generate(p.trips.length))
    (p.late(i).inMinutes, p.heldUp(i).inMinutes),
];

/// Leaves [leave] and gets to the end by [arrive].
Journey timed({int? leave, int? arrive}) => walkThenCar
    .withTimes(0, leave: leave == null ? null : at(leave))
    .withTimes(1, arrive: arrive == null ? null : at(arrive));
