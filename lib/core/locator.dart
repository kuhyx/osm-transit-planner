import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:platform_location/platform_location.dart';

typedef Locator = Future<LatLng?> Function();
typedef Tracker = Stream<Fix> Function({required bool ask});

/// The way the device points, in degrees clockwise from north.
typedef Compass = Stream<double> Function();

/// Where the device is, how sure that is, and which way it moves.
@immutable
class Fix {
  const new(this.position, {this.accuracy = 0, this.heading});

  factory of(LocationFix p) => Fix(
    LatLng(p.latitude, p.longitude),
    accuracy: p.accuracy,
    heading: (p.speed ?? 0) >= _moving ? p.heading : null,
  );

  /// Below this many m/s the direction is noise.
  static const _moving = 1.0;

  final LatLng position;

  /// Radius in metres.
  final double accuracy;

  /// Does not say which street it is.
  bool get vague => accuracy > 100;

  /// Degrees clockwise from north; null while standing.
  final double? heading;
}

Future<bool> _allowed({required bool ask}) async {
  final location = PlatformLocation.instance;
  var permission = await location.checkPermission();
  if (ask && permission == LocationPermissionState.denied) {
    permission = await location.requestPermission();
  }
  return permission == LocationPermissionState.granted;
}

/// The device position, or null when it is switched off, refused or not found
/// in time.
Future<LatLng?> locateDevice() async {
  try {
    if (!await _allowed(ask: true)) return null;
    final p = await PlatformLocation.instance.currentLocation().timeout(
      const Duration(seconds: 15),
    );
    return LatLng(p.latitude, p.longitude);
  } on Exception {
    return null;
  }
}

/// Less than this many metres is a position that wanders, not a move.
const _step = 3;

/// Standing still and known no better.
bool _same(Fix a, Fix b) =>
    a.heading == null &&
    b.heading == null &&
    b.accuracy >= a.accuracy &&
    const Distance()(a.position, b.position) < _step;

/// The device position as it changes, as often as it can tell. Ends quietly
/// when it is not available; with [ask] the user may be asked to allow it.
Stream<Fix> trackDevice({required bool ask}) async* {
  try {
    if (!await _allowed(ask: ask)) return;
    yield* PlatformLocation.instance
        .fixes(interval: Duration.zero)
        .map(Fix.of)
        .distinct(_same)
        .handleError((_) {}, test: (e) => e is Exception);
  } on Exception {
    return;
  }
}

/// The way the device points, also while it stands. Ends quietly without a
/// compass.
Stream<double> compassDevice() {
  final compass = PlatformLocation.instance.compass();
  return compass.handleError((_) {}, test: (e) => e is Exception);
}
