import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/main.dart' as app;
import 'package:osm_transit_planner/ui/home_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeGeolocator extends GeolocatorPlatform {
  LocationPermission current = LocationPermission.denied;
  LocationPermission answer = LocationPermission.whileInUse;
  bool broken = false;

  @override
  Future<LocationPermission> checkPermission() async => current;

  @override
  Future<LocationPermission> requestPermission() async => answer;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => broken
      ? throw const LocationServiceDisabledException()
      : Position(
          latitude: 52,
          longitude: 21,
          timestamp: DateTime.utc(2026),
          accuracy: 1,
          altitude: 0,
          altitudeAccuracy: 0,
          heading: 0,
          headingAccuracy: 0,
          speed: 0,
          speedAccuracy: 0,
        );
}

void main() {
  test('device position, refusal and failure', () async {
    final real = GeolocatorPlatform.instance;
    addTearDown(() => GeolocatorPlatform.instance = real);
    final fake = FakeGeolocator();
    GeolocatorPlatform.instance = fake;
    expect(await locateDevice(), const LatLng(52, 21));
    fake.answer = LocationPermission.deniedForever;
    expect(await locateDevice(), isNull);
    fake
      ..current = LocationPermission.always
      ..broken = true;
    expect(await locateDevice(), isNull);
  });

  testWidgets('main starts the app', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // The map keeps downloaded tiles in the cache directory.
    final cache = Directory.systemTemp.createTempSync('osm_transit_test');
    addTearDown(() => cache.deleteSync(recursive: true));
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => cache.path,
    );
    await tester.runAsync(app.main);
    await tester.pump();
    expect(find.byType(HomePage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
