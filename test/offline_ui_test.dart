import 'dart:async';
import 'dart:io';

import 'package:design_system/design_system.dart' show AppPill;
import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' show FlutterMap;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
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
    String button = 'Offline',
  }) async {
    final planner = await fakePlanner(server);
    await pumpApp(tester, planner, downloads: downloads, locale: locale);
    await tester.tap(find.byTooltip(button));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  /// Opens what a row holds, by its title.
  Future<void> open(WidgetTester tester, List<String> titles) async {
    for (final title in titles) {
      final row = find.widgetWithText(ListTile, title);
      await settle(tester, () => row.evaluate().isNotEmpty);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pump();
    }
  }

  Future<void> showTab(WidgetTester tester, String name) async {
    await tester.tap(find.widgetWithText(Tab, name));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  testWidgets('a region: download, stop, update, delete, try again', (
    tester,
  ) async {
    release.manifest = null;
    await openPage(tester);
    await settle(tester, () => downloads.failed);
    expect(find.textContaining('Failed: '), findsOneWidget);
    // What the download holds, and that it is used by itself.
    for (final word in ['Automatic', 'Map', 'Addresses', 'Timetables']) {
      expect(find.text(word), findsOneWidget, reason: word);
    }

    release
      ..publish('2026-12-22')
      ..hold = Completer();
    await tester.tap(find.text('Retry'));
    await settle(tester, () => find.text('Europe').evaluate().isNotEmpty);
    expect(find.text('Poland'), findsNothing);
    await showTab(tester, 'Chosen (0)');
    expect(find.text('Empty'), findsOneWidget);
    await showTab(tester, 'Countries');
    await open(tester, ['Europe']);
    expect(find.text('Regions: 3'), findsOneWidget);
    await open(tester, ['Poland']);
    final get = find.byTooltip('Download: Warsaw and around');
    expect(find.text('3 MB'), findsOneWidget);
    await tester.tap(get);
    await settle(tester, () => find.text('0 MB / 3 MB').evaluate().isNotEmpty);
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
    await showTab(tester, 'Chosen (1)');
    expect(find.text('Used: 3 MB'), findsOneWidget);
    expect(find.textContaining('Timetables '), findsOneWidget);
    expect(find.widgetWithIcon(AppPill, Icons.check), findsNWidgets(3));
    final row = find.textContaining('Poland · 3 MB · \uFFFC');
    expect(row, findsOneWidget);
    expect(get, findsNothing);

    release.publish('2026-12-23');
    unawaited(downloads.check());
    final update = find.byTooltip('Update: Warsaw and around');
    await settle(tester, () => update.evaluate().isNotEmpty);
    expect(find.textContaining('\uFFFC3 MB'), findsOneWidget);
    await tester.tap(find.text('Update (3 MB)'));
    await settle(tester, () => downloads.outdated('warsaw').isEmpty);
    expect(update, findsNothing);

    await tester.tap(find.byTooltip('Delete: Warsaw and around'));
    await tester.pump();
    expect(find.textContaining('On this device'), findsNothing);
    await showTab(tester, 'Countries');
    expect(get, findsOneWidget);
  });

  testWidgets('a region without its map does not look finished', (
    tester,
  ) async {
    release.breakAfter = 1000;
    await openPage(tester);
    await open(tester, ['Europe', 'Poland']);
    final get = find.byTooltip('Download: Warsaw and around');
    await tester.tap(get);
    await settle(tester, () => downloads.failed);
    expect(downloads.installed, contains('warsaw'));
    expect(find.byIcon(Icons.offline_pin), findsNothing);
    await tester.tap(find.byTooltip('Cancel: Warsaw and around'));
    await tester.pump();
    expect(get, findsOneWidget);
    expect(find.byTooltip('Delete: Warsaw and around'), findsOneWidget);
    expect(find.textContaining('1 MB / 3 MB · '), findsOneWidget);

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
    final whole = find.text('All (7 MB)');
    await open(tester, ['Europe', 'Poland']);
    await tester.tap(whole);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('7 MB'),
      ),
      findsOneWidget,
    );
    await expectWcagAaa(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(downloads.queue, isEmpty);

    await tester.tap(whole);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download'));
    await settle(tester, () => downloads.progress != null);
    expect(downloads.queue, ['mazowieckie', 'podlaskie']);
    await expectWcagAaa(tester);
    expect(find.textContaining('Waiting · 2 MB'), findsOneWidget);
    expect(whole, findsNothing);
    await showTab(tester, 'Chosen (2)');
    await tester.tap(find.text('Cancel'));
    await tester.pump();
    expect(downloads.queue, isEmpty);
    await showTab(tester, 'Countries');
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

  testWidgets('countries are found by name, with their regions', (
    tester,
  ) async {
    await openPage(tester);
    await open(tester, ['Asia']);
    expect(find.byTooltip('Download: Japan'), findsOneWidget);

    Future<List<String>> found(String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      return [
        for (final id in ['Japan', 'Mazovia', 'podlaskie', 'Warsaw and around'])
          if (find.byTooltip('Download: $id').evaluate().isNotEmpty) id,
      ];
    }

    expect(await found('polska'), [
      'Mazovia',
      'podlaskie',
      'Warsaw and around',
    ]);
    expect(find.textContaining('Poland · '), findsNWidgets(3));
    expect(await found('Warszaw'), ['Warsaw and around']);
    expect(await found('jap'), ['Japan']);
    // A slip of the finger still finds it, and no search is ever empty.
    expect(await found('jpaan'), ['Japan']);
    expect(await found('mazovai'), ['Mazovia']);
    await found('xqzw');
    expect(find.byTooltip(RegExp('^Download: ')), findsWidgets);
    // An empty field shows the continents again, as they were.
    expect(await found(' '), ['Japan']);
    await open(tester, ['Asia']);
    expect(await found(''), isEmpty);
  });

  testWidgets('Android is told how far a download is', (tester) async {
    release.hold = Completer();
    await openPage(tester, locale: const Locale('pl'));
    final get = find.byTooltip('Pobierz: podlaskie');
    await open(tester, ['Europa', 'Polska']);
    percents.clear();
    await tester.tap(get);
    await settle(tester, () => notices.isNotEmpty);
    release.hold!.complete();
    await settle(tester, () => downloads.progress == null);
    expect(notices.first, startsWith('Pobieranie: podlaskie 0 MB / '));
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
    expect(find.text('Offline'), findsOneWidget);
    server.broken.clear();
    await tester.tap(find.byTooltip('Retry'));
    await settle(tester, () => !planner.offline && !planner.loading);
    expect(find.text('Offline'), findsNothing);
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
