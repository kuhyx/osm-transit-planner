import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place.dart';

/// Where the device is and the way it points, as that changes.
mixin Tracking on ChangeNotifier {
  Locator get locator;

  /// Follows the device while the app is on screen.
  Tracker? get track;
  Compass? get compass;

  /// Where the device is now; null until known.
  Fix? here;

  /// The way it points, in degrees clockwise from north; null until known. It
  /// changes many times a second, so it has listeners of its own.
  final pointing = ValueNotifier<double?>(null);

  /// The map goes along with the device.
  bool following = false;

  StreamSubscription<Fix>? _tracking;
  StreamSubscription<double>? _turning;

  /// The device is at [fix] now, which may be the [first] position known.
  void moved(Fix fix, {required bool first});

  /// Starts following the device; with [ask] the user may be asked to allow it.
  void startTracking({bool ask = false}) {
    unawaited(_tracking?.cancel());
    _tracking = track?.call(ask: ask).listen((fix) {
      final first = here == null;
      here = fix;
      // Not before: only at a known position is it true north.
      _turning ??= compass?.call().listen(_turned);
      moved(fix, first: first);
    });
  }

  /// Less than a degree is a hand that trembles.
  void _turned(double degrees) {
    final old = pointing.value;
    final turn = old == null
        ? 180.0
        : ((degrees - old + 540) % 360 - 180).abs();
    if (turn >= 1) pointing.value = degrees;
  }

  void stopTracking() {
    unawaited(_tracking?.cancel());
    unawaited(_turning?.cancel());
    _tracking = null;
    _turning = null;
  }

  Future<LatLng?> locate() async {
    if (_tracking != null && here != null) return here!.position;
    final found = await locator();
    // Location was off when the tracking started, which ended it.
    if (found != null && _tracking != null) startTracking();
    return found;
  }

  /// The device position as a place, or null when it is not available.
  Future<Place?> myLocation(String name) async {
    final position = await locate();
    return position == null
        ? null
        : Place(name: name, position: position, kind: PlaceKind.myLocation);
  }

  @override
  void dispose() {
    stopTracking();
    pointing.dispose();
    super.dispose();
  }
}
