import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';

class ApiException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => message;
}

class PlanQuery {
  const new({
    required this.from,
    required this.to,
    required this.time,
    this.arriveBy = false,
    this.vehicles = const {...Vehicle.values},
    this.wheelchair = false,
  });

  final LatLng from;
  final LatLng to;
  final DateTime time;
  final bool arriveBy;
  final Set<Vehicle> vehicles;
  final bool wheelchair;
}

/// Where trips, places and departures come from. Everything throws an
/// [ApiException] when there is no answer.
abstract interface class TripSource {
  Future<PlanPage> plan(PlanQuery query, {String? cursor});

  /// Door-to-door trips without public transport, for the [modes] asked for.
  Future<Map<TravelMode, Itinerary>> direct(
    LatLng from,
    LatLng to,
    Iterable<TravelMode> modes,
    DateTime time,
  );

  /// Places called [text], those [near] first where names are alike.
  Future<List<Place>> search(
    String text, {
    required String language,
    LatLng? near,
  });

  Future<Place?> reverse(LatLng position, {required String language});

  /// What leaves from [stop] at [time] or later.
  Future<List<Departure>> departures(StopCall stop, DateTime time);
}
