import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/main.dart' as app;
import 'package:osm_transit_planner/ui/home_page.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeGeolocator extends GeolocatorPlatform {
  LocationPermission current = LocationPermission.denied;
  LocationPermission answer = LocationPermission.whileInUse;
  bool broken = false;

  @override
  Future<LocationPermission> checkPermission() async => current;

  @override
  Future<LocationPermission> requestPermission() async => answer;

  static Position at({double speed = 0}) => Position(
    latitude: 52,
    longitude: 21,
    timestamp: DateTime.utc(2026),
    accuracy: 12,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 90,
    headingAccuracy: 0,
    speed: speed,
    speedAccuracy: 0,
  );

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async => broken ? throw const LocationServiceDisabledException() : at();

  @override
  Stream<Position> getPositionStream({
    LocationSettings? locationSettings,
  }) async* {
    yield at();
    yield at(speed: 5);
    throw const LocationServiceDisabledException();
  }
}

class NoGeolocator extends GeolocatorPlatform {
  @override
  Future<LocationPermission> checkPermission() async =>
      throw const PermissionDefinitionsNotFoundException('none');
}

/// One folder for everything; the real plugin works on Android only.
class FakePaths extends PathProviderPlatform {
  new(this._path);

  final String _path;

  @override
  Future<String?> getTemporaryPath() async => _path;

  @override
  Future<String?> getApplicationCachePath() async => _path;

  @override
  Future<String?> getApplicationSupportPath() async => _path;

  @override
  Future<String?> getExternalStoragePath() async => _path;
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

  test('the position is followed until it fails; asking is optional', () async {
    final real = GeolocatorPlatform.instance;
    addTearDown(() => GeolocatorPlatform.instance = real);
    GeolocatorPlatform.instance = FakeGeolocator();
    expect(await trackDevice(ask: false).toList(), isEmpty);
    final fixes = await trackDevice(ask: true).toList();
    expect(fixes.map((f) => f.position), everyElement(const LatLng(52, 21)));
    expect(fixes.map((f) => f.accuracy), everyElement(12));
    // Standing, the direction means nothing.
    expect(fixes.map((f) => f.heading), [null, 90]);
    GeolocatorPlatform.instance = NoGeolocator();
    expect(await trackDevice(ask: true).toList(), isEmpty);
  });

  testWidgets('main starts the app', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // The map keeps downloaded tiles in the cache directory.
    final cache = Directory.systemTemp.createTempSync('osm_transit_test');
    addTearDown(() => cache.deleteSync(recursive: true));
    final real = PathProviderPlatform.instance;
    addTearDown(() => PathProviderPlatform.instance = real);
    PathProviderPlatform.instance = FakePaths(cache.path);
    await tester.runAsync(app.main);
    await tester.pump();
    expect(find.byType(HomePage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
