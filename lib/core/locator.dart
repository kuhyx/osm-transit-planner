import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

typedef Locator = Future<LatLng?> Function();

/// The device position, or null when it is switched off, refused or not found
/// in time.
Future<LatLng?> locateDevice() async {
  final geolocator = GeolocatorPlatform.instance;
  try {
    var permission = await geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return null;
    }
    final p = await geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        timeLimit: Duration(seconds: 15),
      ),
    );
    return LatLng(p.latitude, p.longitude);
  } on Exception {
    return null;
  }
}
