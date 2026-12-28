import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:platform_location/platform_location.dart';

typedef Locator = Future<LatLng?> Function();
typedef Tracker = Stream<Fix> Function({required bool ask});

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

/// The device position as it changes. Ends quietly when it is not available;
/// with [ask] the user may be asked to allow it.
Stream<Fix> trackDevice({required bool ask}) async* {
  try {
    if (!await _allowed(ask: ask)) return;
    yield* PlatformLocation.instance
        .fixes()
        .map(Fix.of)
        .distinct((a, b) => const Distance()(a.position, b.position) < _step)
        .handleError((_) {}, test: (e) => e is Exception);
  } on Exception {
    return;
  }
}
