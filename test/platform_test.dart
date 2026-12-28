import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/main.dart' as app;
import 'package:osm_transit_planner/ui/home_page.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:platform_location/platform_location.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeLocation extends PlatformLocation {
  LocationPermissionState current = LocationPermissionState.denied;
  LocationPermissionState answer = LocationPermissionState.granted;
  bool broken = false;

  static final _off = PlatformException(code: 'provider_disabled');

  @override
  Future<bool> isLocationEnabled() async => !broken;

  @override
  Future<LocationPermissionState> checkPermission() async => current;

  @override
  Future<LocationPermissionState> requestPermission({
    bool precise = true,
  }) async => answer;

  static LocationFix at({
    double latitude = 52,
    double? speed,
    double accuracy = 12,
  }) => LocationFix(
    time: DateTime.utc(2026),
    latitude: latitude,
    longitude: 21,
    accuracy: accuracy,
    speed: speed,
    heading: 90,
  );

  @override
  Future<LocationFix> currentLocation() async => broken ? throw _off : at();

  @override
  Stream<LocationFix> fixes({
    Duration interval = const Duration(seconds: 2),
  }) async* {
    // As often as the device can.
    expect(interval, Duration.zero);
    yield at();
    // One metre on: standing still, a position wanders.
    yield at(latitude: 52.00001);
    yield at(latitude: 52.0001, speed: 0.5);
    yield at(latitude: 52.0002, speed: 5);
    // Walking, every step counts, and so does the stop after it.
    yield at(latitude: 52.00021, speed: 1.4);
    yield at(latitude: 52.00022);
    yield at(latitude: 52.00021);
    // The same place, known better.
    yield at(latitude: 52.0002, accuracy: 5);
    throw _off;
  }

  @override
  Stream<double> compass() async* {
    yield 90;
    throw _off;
  }
}

class NoLocation extends FakeLocation {
  @override
  Future<LocationPermissionState> checkPermission() async =>
      throw MissingPluginException();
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
    final real = PlatformLocation.instance;
    addTearDown(() => PlatformLocation.instance = real);
    final fake = FakeLocation();
    PlatformLocation.instance = fake;
    expect(await locateDevice(), const LatLng(52, 21));
    fake.answer = LocationPermissionState.deniedForever;
    expect(await locateDevice(), isNull);
    fake
      ..current = LocationPermissionState.granted
      ..broken = true;
    expect(await locateDevice(), isNull);
  });

  test('the position is followed until it fails; asking is optional', () async {
    final real = PlatformLocation.instance;
    addTearDown(() => PlatformLocation.instance = real);
    PlatformLocation.instance = FakeLocation();
    expect(await trackDevice(ask: false).toList(), isEmpty);
    final fixes = await trackDevice(ask: true).toList();
    expect(fixes.map((f) => f.position.latitude), [
      52,
      52.0001,
      52.0002,
      52.00021,
      52.00022,
      52.0002,
    ]);
    expect(fixes.map((f) => f.accuracy), [12, 12, 12, 12, 12, 5]);
    // Standing, the direction means nothing.
    expect(fixes.map((f) => f.heading), [null, null, 90, 90, null, null]);
    PlatformLocation.instance = NoLocation();
    expect(await trackDevice(ask: true).toList(), isEmpty);
  });

  test('the compass is read until it fails', () async {
    final real = PlatformLocation.instance;
    addTearDown(() => PlatformLocation.instance = real);
    PlatformLocation.instance = FakeLocation();
    expect(await compassDevice().toList(), [90]);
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
