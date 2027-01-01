import 'dart:convert';
import 'dart:io';

import 'package:design_system/testing.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/site/site_start.dart';
import 'package:osm_transit_planner/ui/home_page.dart';
import 'package:osm_transit_planner/ui/site_map.dart';
import 'package:platform_location/platform_location.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fake.dart';
import '../offline_fake.dart';
import '../platform_test.dart' show FakeLocation;

/// The page's `data` folder, made from the fixtures.
class FakeData {
  new(Directory folder) {
    files = {
      'manifest.json': utf8.encode('{"timetable":{"date":"2026-12-22"}}'),
      'map.pmtiles': fakeMap(folder, empty: true).readAsBytesSync(),
      'timetable.bin.gz': cityFile.readAsBytesSync(),
      'trains.bin.gz': trainsFile.readAsBytesSync(),
      'warsaw.places': placesFile.readAsBytesSync(),
    };
  }

  late final Map<String, Uint8List> files;
  final asked = <String>[];

  Future<Uint8List> fetch(String file) async {
    asked.add(file);
    final bytes = files[file];
    if (bytes == null) throw http.ClientException('$file: 404');
    return bytes;
  }

  late final client = MockClient((request) async {
    final file = files[request.url.pathSegments.last];
    return file == null
        ? http.Response('', 404)
        : http.Response.bytes(file, 200);
  });
}

void main() {
  late Directory folder;
  late FakeData data;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('site_test');
    data = FakeData(folder);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  test('only places on the bundled map count', () {
    expect(inSiteBox(const LatLng(52.23, 21.01)), isTrue);
    for (final off in const [
      LatLng(52, 21),
      LatLng(52.4, 21),
      LatLng(52.2, 20.8),
      LatLng(52.2, 21.2),
    ]) {
      expect(inSiteBox(off), isFalse);
    }
  });

  test('a map held in memory reads like the file', () {
    final bytes = fakeMap(folder).readAsBytesSync();
    final map = PmTiles.bytes(bytes, gunzip: gunzip);
    expect(String.fromCharCodes(map.tile(0, 0, 0)!), 'world');
    map.close();
    expect(
      () => PmTiles.bytes(Uint8List(20), gunzip: gunzip),
      throwsFormatException,
    );
  });

  test('date and map arrive; a missing file leaves neither', () async {
    final site = SiteData(data.fetch);
    await site.start();
    expect(site.date.value, DateTime(2026, 12, 22));
    expect(site.map.value, isNotNull);

    data.files.remove('manifest.json');
    final bare = SiteData(data.fetch);
    await bare.start();
    expect(bare.map.value, isNull);
  });

  test('a failed load is tried again', () async {
    final site = SiteData(data.fetch);
    final kept = Map.of(data.files);
    data.files.clear();
    await expectLater(
      site.search('a', language: 'en'),
      throwsA(isA<ApiException>()),
    );
    await expectLater(
      site.plan(query(at(23, 12))),
      throwsA(isA<ApiException>()),
    );
    data.files.addAll(kept);
    expect((await site.plan(query(at(23, 12)))).trips, isNotEmpty);
    expect(await site.search(home.name, language: 'en'), isNotEmpty);
    expect(await site.reverse(home.position, language: 'en'), isNotNull);
    expect(data.asked.where((f) => f == 'timetable.bin.gz'), hasLength(2));
  });

  test('walking is the only direct way', () async {
    final site = SiteData(data.fetch);
    final ways = await site.direct(
      home.position,
      work.position,
      TravelMode.values,
      at(23, 12),
    );
    expect(ways.keys, [TravelMode.walk]);
    expect(
      await site.direct(home.position, work.position, const [], at(23, 12)),
      isEmpty,
    );
  });

  test('later days repeat the same weekday', () async {
    final table = fakeTimetable();
    final count = table.dayCount;
    expect(table.knownDay(count), isNull);
    table.repeats = true;
    expect(table.knownDay(-1), isNull);
    expect(table.knownDay(0), 0);
    for (final day in [count, count + 3, count + 700]) {
      final known = table.knownDay(day)!;
      expect(known, inInclusiveRange(count - 7, count - 1));
      expect((day - known) % 7, 0);
    }

    final site = SiteData(data.fetch);
    final later = at(23, 12).add(Duration(days: count * 3 ~/ 7 * 7 + 7));
    final page = await site.plan(query(later));
    expect(page.trips, isNotEmpty);
    final leg = page.trips.first.legs.firstWhere((l) => l.line != null);
    expect(await site.departures(leg.from, later), isNotEmpty);
  });

  test('the files are next to the page', () async {
    final fetch = fetchFrom(data.client, Uri.parse('https://x.test/apps/o/'));
    expect(await fetch('manifest.json'), data.files['manifest.json']);
    await expectLater(fetch('nothing'), throwsA(isA<http.ClientException>()));
  });

  test('the credits name the publishers and the date', () {
    expect(const S('en').siteSources(null), isNotEmpty);
    expect(
      const S('en').siteSources(DateTime(2026, 12, 22)),
      contains('22.12'),
    );
    for (final language in ['en', 'pl']) {
      expect(S(language).siteTrips, isNotEmpty);
    }
  });

  testWidgets('the page draws its own map and asks no tile server', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(420, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => folder.path,
        );
    final app = (await tester.runAsync(
      () => siteTransitApp(data.client, Uri.parse('https://x.test/apps/o/')),
    ))!;
    final planner = app.planner;
    expect(await planner.companies.search('bank'), isEmpty);
    await tester.pumpWidget(app);
    for (var i = 0; i < 100 && app.site!.map.value == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SiteMapLayer), findsOneWidget);
    await expectWcagAaa(tester);
    expect(find.textContaining('mkuran'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the wheel zooms in whole steps where frames are slow', (
    tester,
  ) async {
    slowFrames = true;
    addTearDown(() => slowFrames = false);
    SharedPreferences.setMockInitialValues({});
    final app = (await tester.runAsync(
      () => siteTransitApp(data.client, Uri.parse('https://x.test/apps/o/')),
    ))!;
    await tester.pumpWidget(app);
    await tester.pump(const Duration(seconds: 1));
    double zoom() =>
        MapCamera.of(tester.element(find.byType(MarkerLayer).first)).zoom;
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.byType(FlutterMap)));
    Future<void> wheel(double down) async {
      await tester.sendEventToBinding(mouse.scroll(Offset(0, down)));
      await tester.pump();
    }

    expect(zoom(), 12);
    await wheel(-60);
    expect(zoom(), 12);
    await wheel(-60);
    expect(zoom(), 13);
    await wheel(-120);
    expect(zoom(), 14);
    await wheel(1200);
    expect(zoom(), 11);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('a position off the map is ignored', (tester) async {
    final real = PlatformLocation.instance;
    addTearDown(() => PlatformLocation.instance = real);
    PlatformLocation.instance = FakeLocation()
      ..current = LocationPermissionState.granted;
    SharedPreferences.setMockInitialValues({});
    await tester.runAsync(() async {
      final app = await siteTransitApp(
        data.client,
        Uri.parse('https://x.test/apps/o/'),
      );
      expect(await app.planner.locate(), isNull);
      expect(await app.planner.track!(ask: true).toList(), isEmpty);
    });
  });

  testWidgets('the page starts its own app', (tester) async {
    SharedPreferences.setMockInitialValues({});
    // runApp draws a frame at the last frame's time. In a one-bundle run that
    // is another test's clock, which can be ahead of this one.
    tester.binding.resetEpoch();
    await runSite(data.client);
    await tester.pump();
    expect(find.byType(HomePage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  });
}
