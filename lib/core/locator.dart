import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

typedef Locator = Future<LatLng?> Function();
typedef Tracker = Stream<Fix> Function({required bool ask});

/// Where the device is, how sure that is, and which way it moves.
@immutable
class Fix {
  const new(this.position, {this.accuracy = 0, this.heading});

  factory of(Position p) => Fix(
    LatLng(p.latitude, p.longitude),
    accuracy: p.accuracy,
    heading: p.speed >= _moving && p.heading >= 0 ? p.heading : null,
  );

  /// Below this many m/s the direction is noise.
  static const _moving = 1.0;

  final LatLng position;

  /// Radius in metres.
  final double accuracy;

  /// Degrees clockwise from north; null while standing.
  final double? heading;
}

Future<bool> _allowed({required bool ask}) async {
  final geolocator = GeolocatorPlatform.instance;
  var permission = await geolocator.checkPermission();
  if (ask && permission == LocationPermission.denied) {
    permission = await geolocator.requestPermission();
  }
  return permission == LocationPermission.whileInUse ||
      permission == LocationPermission.always;
}

/// The device position, or null when it is switched off, refused or not found
/// in time.
Future<LatLng?> locateDevice() async {
  try {
    if (!await _allowed(ask: true)) return null;
    final p = await GeolocatorPlatform.instance.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 15),
      ),
    );
    return LatLng(p.latitude, p.longitude);
  } on Exception {
    return null;
  }
}

/// The device position as it changes. Ends quietly when it is not available;
/// with [ask] the user may be asked to allow it.
Stream<Fix> trackDevice({required bool ask}) async* {
  try {
    if (!await _allowed(ask: ask)) return;
    yield* GeolocatorPlatform.instance
        .getPositionStream(
          locationSettings: const LocationSettings(distanceFilter: 3),
        )
        .map(Fix.of)
        .handleError((_) {}, test: (e) => e is Exception);
  } on Exception {
    return;
  }
}
