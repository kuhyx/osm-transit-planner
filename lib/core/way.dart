import 'dart:math' as math;

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/trip.dart';

/// Where someone can be who keeps to one of several trips.
class Way {
  new(Iterable<Itinerary> trips, {required LatLng from, required LatLng to}) {
    for (final trip in trips.where((t) => t.legs.isNotEmpty)) {
      final points = trip.points;
      _add([from, points.first], _guess);
      for (final leg in trip.legs) {
        _add(
          leg.points,
          leg.line != null
              ? _ride
              : leg.points.length > 2
              ? _street
              : _guess,
        );
      }
      _add([points.last, to], _guess);
    }
  }

  /// How far from a segment one can be, in metres, and how much farther for
  /// each metre of it: streets are drawn as they go, ...
  static const _street = (30.0, 0.0);

  /// ... many lines from stop to stop, ...
  static const _ride = (300.0, 0.25);

  /// ... and a straight line is no way at all, just its two ends.
  static const _guess = (30.0, 0.5);

  final _segments = <(LatLng, LatLng, (double, double))>[];

  void _add(List<LatLng> points, (double, double) room) {
    for (var i = 1; i < points.length; i++) {
      _segments.add((points[i - 1], points[i], room));
    }
  }

  /// Whether the user at [fix] is on none of the trips for sure.
  bool isLeftBy(Fix fix) =>
      _segments.isNotEmpty &&
      !fix.vague &&
      _segments.every((s) => _beyond(fix.position, s) > fix.accuracy);

  /// How many metres [p] is too far from a segment. Flat, as only what is near
  /// has to be right.
  static double _beyond(LatLng p, (LatLng, LatLng, (double, double)) segment) {
    final (start, end, (room, more)) = segment;
    const degree = 111195.0;
    final shrink = math.cos(p.latitudeInRad);
    (double, double) metres(LatLng q) => (
      ((q.longitude - p.longitude + 540) % 360 - 180) * degree * shrink,
      (q.latitude - p.latitude) * degree,
    );
    final (ax, ay) = metres(start);
    final (bx, by) = metres(end);
    final (dx, dy) = (bx - ax, by - ay);
    final squared = dx * dx + dy * dy;
    final along = squared == 0
        ? 0.0
        : (-(ax * dx + ay * dy) / squared).clamp(0.0, 1.0);
    final (x, y) = (ax + along * dx, ay + along * dy);
    return math.sqrt(x * x + y * y) - room - more * math.sqrt(squared);
  }
}
