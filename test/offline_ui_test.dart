import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' show FlutterMap;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/ui/map_style.dart';
import 'package:osm_transit_planner/ui/offline_map.dart';
import 'package:osm_transit_planner/ui/tile_client.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';

import 'fake.dart';
import 'offline_fake.dart';

void main() {
  late Directory folder;
  late FakeServer server;
  late FakeRelease release;
  late Downloads downloads;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('offline_test');
    server = FakeServer();
    release = FakeRelease();
    downloads = Downloads(release.client, Directory('${folder.path}/files'));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => folder.path,
        );
  });
  tearDown(() => folder.deleteSync(recursive: true));

  /// Lets files and the network of [downloads] do their work.
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(done(), isTrue);
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('download, stop, delete, try again', (tester) async {
    final planner = await fakePlanner(server);
    await pumpApp(tester, planner, downloads: downloads);
    release.manifest = null;
    await tester.tap(find.byTooltip('Maps and timetables offline'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await settle(tester, () => downloads.failed);
    expect(find.textContaining('Could not load'), findsOneWidget);

    release
      ..manifest = FakeRelease.about('2026-12-22')
      ..hold = Completer();
    await tester.tap(find.text('Try again'));
    await settle(tester, () => downloads.progress != null);
    expect(find.text('0 MB of 3 MB'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    release.hold!.complete();
    await settle(
      tester,
      () => find.text('Download (3 MB)').evaluate().isNotEmpty,
    );

    await tester.tap(find.text('Download (3 MB)'));
    await settle(tester, () => downloads.installed.length == 3);
    expect(find.text('On this device: 3 MB'), findsOneWidget);
    expect(find.textContaining('valid until'), findsOneWidget);
    expect(find.textContaining('Download ('), findsNothing);

    release.manifest = FakeRelease.about('2026-12-23');
    unawaited(downloads.check());
    final update = find.text('Update (3 MB)');
    await settle(tester, () => update.evaluate().isNotEmpty);

    await tester.tap(find.byTooltip('Delete'));
    await tester.pump();
    expect(find.text('Download (3 MB)'), findsOneWidget);
  });

  testWidgets('trips without a network say so', (tester) async {
    await tester.runAsync(() async {
      await downloads.check();
      await downloads.download([OfflinePart.timetable, OfflinePart.places]);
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
    release
      ..files['map.bin'] = map
      ..manifest = {
        'map': {'file': 'map.bin', 'size': map.length, 'date': '2026-12-22'},
      };
    await tester.runAsync(() async {
      await downloads.check();
      await downloads.download();
    });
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
    final provider = OfflineTiles(tiles);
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
