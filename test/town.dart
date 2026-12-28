import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

/// In Warsaw, [east] and [north] metres from a corner.
LatLng at(double east, [double north = 0]) =>
    LatLng(52.23 + north / 111195, 21 + east / 68104);

const _tram = Line(vehicle: Vehicle.tram, label: '');

Leg walk(List<LatLng> points, DateTime start, DateTime end, [Line? line]) =>
    Leg(
      mode: line == null ? 'WALK' : 'TRAM',
      from: StopCall(name: 'A', position: points.first),
      to: StopCall(name: 'B', position: points.last),
      start: start,
      end: end,
      points: points,
      line: line,
    );

/// Streets go east first and then north, and take [onFoot]. All trams go
/// from (1000, 0) to (9000, 0) and stop every 500 metres.
class Town extends Fake implements TripSource {
  /// The lines of each trip on offer; the first one leaves in five minutes,
  /// each other one five minutes later.
  List<List<String>> lines = [
    ['1'],
  ];
  Duration onFoot = const Duration(minutes: 10);
  bool broken = false;

  /// Only the streets are known.
  bool noTimetable = false;
  final asked = <PlanQuery>[];
  final streets = <(LatLng, LatLng)>[];

  static List<LatLng> way(LatLng from, LatLng to) => [
    from,
    LatLng(from.latitude, to.longitude),
    to,
  ];

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) async {
    asked.add(query);
    if (broken || noTimetable) throw const ApiException('broken');
    DateTime t(int minutes) => query.time.add(
      Duration(minutes: query.arriveBy ? minutes - 60 : minutes),
    );
    return PlanPage(
      earlier: 'e',
      later: 'l',
      trips: [
        for (final (i, lines) in lines.indexed)
          Itinerary(
            start: t(5 + 5 * i),
            end: t(60),
            transfers: 0,
            legs: [
              walk(way(query.from, at(1000)), t(5 + 5 * i), t(20)),
              for (final label in lines)
                walk(
                  [for (var x = 1000.0; x <= 9000; x += 500) at(x)],
                  t(20),
                  t(50),
                  Line(vehicle: _tram.vehicle, label: label),
                ),
              walk(way(at(9000), query.to), t(50), t(60)),
            ],
          ),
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
    streets.add((from, to));
    if (broken) throw const ApiException('broken');
    final end = time.add(onFoot);
    return {
      for (final mode in modes)
        mode: Itinerary(
          start: time,
          end: end,
          transfers: 0,
          legs: [walk(way(from, to), time, end)],
        ),
    };
  }
}

Place place(String name, LatLng at, [PlaceKind kind = PlaceKind.address]) =>
    Place(name: name, position: at, kind: kind);
