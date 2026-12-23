import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_map/flutter_map.dart' show FlutterMap;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart' show Icons;
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/map_style.dart';
import 'package:osm_transit_planner/ui/offline_map.dart';
import 'package:osm_transit_planner/ui/tile_client.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';

import 'fake.dart';
import 'offline_fake.dart';

const _network = MethodChannel('osm_transit_planner/network');
const _notices = MethodChannel('osm_transit_planner/downloads');

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  var metered = false;
  final notices = <String>[];
  final percents = <int>[];
  late Directory folder;
  late FakeServer server;
  late FakeRelease release;
  late Downloads downloads;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('offline_test');
    server = FakeServer();
    release = FakeRelease();
    downloads = Downloads(
      release.client,
      Directory('${folder.path}/files'),
      pause: Duration.zero,
    );
    metered = false;
    notices.clear();
    messenger
      ..setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (_) async => folder.path,
      )
      ..setMockMethodCallHandler(_network, (_) async => metered)
      ..setMockMethodCallHandler(_notices, (call) async {
        final about = call.arguments as Map?;
        notices.add('${about?['title']} ${about?['text']}');
        if (about != null) percents.add(about['percent'] as int);
        return null;
      });
  });
  tearDown(() {
    folder.deleteSync(recursive: true);
    messenger
      ..setMockMethodCallHandler(_network, null)
      ..setMockMethodCallHandler(_notices, null);
  });

  /// Lets files and the network of [downloads] do their work.
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 10));
    }
    expect(done(), isTrue);
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> openPage(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
    String button = 'Maps and timetables offline',
  }) async {
    final planner = await fakePlanner(server);
    await pumpApp(tester, planner, downloads: downloads, locale: locale);
    await tester.tap(find.byTooltip(button));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a region: download, stop, update, delete, try again', (
    tester,
  ) async {
    release.manifest = null;
    await openPage(tester);
    await settle(tester, () => downloads.failed);
    expect(find.textContaining('Could not download'), findsOneWidget);

    release
      ..publish('2026-12-22')
      ..hold = Completer();
    await tester.tap(find.text('Try again'));
    final get = find.byTooltip('Download: Warsaw and around');
    await settle(tester, () => get.evaluate().isNotEmpty);
    expect(find.text('Poland'), findsOneWidget);
    expect(find.text('3 MB'), findsOneWidget);
    await tester.tap(get);
    await settle(tester, () => find.text('0 MB of 3 MB').evaluate().isNotEmpty);
    await tester.tap(find.byTooltip('Cancel: Warsaw and around'));
    await tester.pump();
    expect(downloads.progress, isNull);
    release.hold!.complete();
    release.hold = null;
    await settle(tester, () => get.evaluate().isNotEmpty);

    await tester.tap(get);
    await settle(
      tester,
      () => downloads.progress == null && downloads.own.isNotEmpty,
    );
    expect(find.text('On this device: 3 MB'), findsOneWidget);
    final row = find.textContaining('3 MB · Timetables valid until');
    expect(row, findsOneWidget);
    expect(get, findsNothing);

    release.publish('2026-12-23');
    unawaited(downloads.check());
    final update = find.byTooltip('Update: Warsaw and around');
    await settle(tester, () => update.evaluate().isNotEmpty);
    expect(find.textContaining('update: 3 MB'), findsOneWidget);
    await tester.tap(find.text('Update all (3 MB)'));
    await settle(tester, () => downloads.outdated('warsaw').isEmpty);
    expect(update, findsNothing);

    await tester.tap(find.byTooltip('Delete: Warsaw and around'));
    await tester.pump();
    expect(get, findsOneWidget);
    expect(find.textContaining('On this device'), findsNothing);
  });

  testWidgets('a region without its map does not look finished', (
    tester,
  ) async {
    release.breakAfter = 1000;
    await openPage(tester);
    final get = find.byTooltip('Download: Warsaw and around');
    await settle(tester, () => get.evaluate().isNotEmpty);
    await tester.tap(get);
    await settle(tester, () => downloads.failed);
    expect(downloads.installed, contains('warsaw'));
    expect(find.byIcon(Icons.offline_pin), findsNothing);
    await tester.tap(find.byTooltip('Cancel: Warsaw and around'));
    await tester.pump();
    expect(get, findsOneWidget);
    expect(find.byTooltip('Delete: Warsaw and around'), findsOneWidget);
    expect(find.textContaining('1 MB of 3 MB · Timetables'), findsOneWidget);

    release
      ..gone = false
      ..breakAfter = null;
    await tester.tap(get);
    await settle(tester, () => downloads.queue.isEmpty);
    await tester.pump();
    expect(find.byIcon(Icons.offline_pin), findsOneWidget);
    expect(get, findsNothing);
  });

  testWidgets('the whole country, over mobile data only after a question', (
    tester,
  ) async {
    metered = true;
    release.hold = Completer();
    await openPage(tester);
    final whole = find.text('Download the whole country (7 MB)');
    await settle(tester, () => whole.evaluate().isNotEmpty);
    await tester.tap(whole);
    await tester.pumpAndSettle();
    expect(find.textContaining('7 MB of mobile data'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(downloads.queue, isEmpty);

    await tester.tap(whole);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download anyway'));
    await settle(tester, () => downloads.progress != null);
    expect(downloads.queue, ['mazowieckie', 'podlaskie']);
    expect(find.textContaining('Waiting · 2 MB'), findsOneWidget);
    expect(whole, findsNothing);
    await tester.tap(find.text('Cancel all'));
    await tester.pump();
    expect(downloads.queue, isEmpty);
    release.hold!.complete();
    release.hold = null;

    metered = false;
    await tester.tap(whole);
    await settle(
      tester,
      () => downloads.progress == null && downloads.own.length == 2,
    );
    // Mazovia has all of Warsaw.
    expect(find.text('Warsaw and around'), findsNothing);
    expect(find.textContaining('whole country'), findsNothing);
  });

  testWidgets('Android is told how far a download is', (tester) async {
    release.hold = Completer();
    await openPage(
      tester,
      locale: const Locale('pl'),
      button: 'Mapa i rozkłady offline',
    );
    final get = find.byTooltip('Pobierz: podlaskie');
    await settle(tester, () => get.evaluate().isNotEmpty);
    percents.clear();
    await tester.tap(get);
    await settle(tester, () => notices.isNotEmpty);
    release.hold!.complete();
    await settle(tester, () => downloads.progress == null);
    expect(notices.first, startsWith('Pobieranie: podlaskie 0 MB z '));
    expect(notices.last, 'null null');
    expect(notices.where((n) => n.startsWith('null')), hasLength(1));
    expect(percents, [...percents.toSet()]..sort());
    expect(percents.length, greaterThan(1));

    // Small new timetables come without a word.
    notices.clear();
    release.publish('2030-01-01');
    await tester.runAsync(downloads.refresh);
    expect(notices, isEmpty);
  });

  testWidgets('trips without a network say so', (tester) async {
    await tester.runAsync(() async {
      await downloads.get(['warsaw']);
    });
    server.broken.addAll({'plan', 'direct'});
    final planner = await fakePlanner(
      server,
      source: fakeFailover(server, downloads),
    );
    await pumpApp(tester, planner, size: desktop, downloads: downloads);
    unawaited(planner.setFrom(home));
    unawaited(planner.setTo(work));
    await settle(tester, () => planner.offline && !planner.loading);
    expect(find.textContaining('No connection'), findsOneWidget);
    server.broken.clear();
    await tester.tap(find.byTooltip('Try again'));
    await settle(tester, () => !planner.offline && !planner.loading);
    expect(find.textContaining('No connection'), findsNothing);
  });

  testWidgets('the downloaded map shows while tiles fail', (tester) async {
    final map = fakeMap(folder, empty: true).readAsBytesSync();
    release.publish('2026-12-22', map: map);
    await tester.runAsync(() => downloads.get(['warsaw', 'podlaskie']));
    var gone = true;
    final tiles = MockClient(
      (_) async =>
          gone ? throw http.ClientException('gone') : http.Response('', 404),
    );
    final planner = await fakePlanner(server);
    await pumpApp(tester, planner, downloads: downloads, tiles: tiles);
    final layer = find.byType(OfflineMapLayer);
    await settle(tester, () => layer.evaluate().isNotEmpty);
    // It draws on other isolates and complains when stopped halfway.
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    gone = false;
    await tester.drag(find.byType(FlutterMap), const Offset(0, 900));
    await settle(tester, () => !layer.evaluate().isNotEmpty);
  });

  test('the map widget gets the tiles of the file', () async {
    final tiles = PmTiles.open(fakeMap(folder));
    addTearDown(tiles.close);
    final provider = OfflineTiles([tiles, tiles]);
    expect((provider.minimumZoom, provider.maximumZoom), (0, 2));
    expect(provider.tileOffset, TileOffset.DEFAULT);
    expect(await provider.provide(TileIdentity(0, 0, 0)), 'world'.codeUnits);
    await expectLater(
      provider.provide(TileIdentity(2, 3, 3)),
      throwsA(isA<ProviderException>()),
    );
  });

  test('the style of the map is one the renderer reads', () {
    final theme = offlineTheme();
    expect(theme.tileSources, {mapSource});
    expect(theme.layers.length, greaterThan(20));
  });

  test('a whole country is told in gigabytes', () {
    expect(const S('en').size(999000001), '1000 MB');
    expect(const S('en').size(2140000000), '2.1 GB');
    expect(const S('pl').size(2140000000), '2,1 GB');
  });

  test('a tile no longer needed is not a lost network', () async {
    var error = http.ClientException('gone') as Exception;
    final client = TileClient(MockClient((_) async => throw error));
    final tile = Uri.parse('https://tile.test/1');
    await expectLater(client.get(tile), throwsException);
    expect(client.offline.value, isTrue);
    client.offline.value = false;
    error = http.RequestAbortedException(tile);
    await expectLater(client.get(tile), throwsException);
    expect(client.offline.value, isFalse);
  });
}
