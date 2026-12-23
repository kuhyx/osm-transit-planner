import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/planner.dart';

import 'fake.dart';
import 'offline_fake.dart';

const _list =
    'Title,Note,URL,Tags,Comment\n'
    ',,,,\n'
    'Fort,,"https://www.google.com/maps/search/52.25,21.02",,\n'
    'Zoo,,"https://www.google.com/maps/search/52.26,21.03",,\n';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory folder;
  late Downloads downloads;
  late FakeRelease release;
  late Planner planner;
  var metered = false;

  Inbox inbox() => Inbox(
    folder,
    saved: planner.saved,
    downloads: downloads,
    isMetered: () async => metered,
  );

  File put(String name, [List<int> bytes = const []]) =>
      File('${folder.path}/$name')
        ..createSync(recursive: true)
        ..writeAsBytesSync(bytes);

  File putExport([String name = 'zapisane.zip']) => put(
    name,
    ZipEncoder().encode(
      Archive()
        ..add(ArchiveFile.bytes('Takeout/Saved/Trips.csv', utf8.encode(_list))),
    ),
  );

  setUp(() async {
    metered = false;
    root = Directory.systemTemp.createTempSync('inbox_test');
    folder = Directory('${root.path}/import');
    release = FakeRelease();
    downloads = Downloads(
      release.client,
      Directory('${root.path}/files'),
      pause: Duration.zero,
    );
    planner = await fakePlanner(FakeServer());
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('makes its folder, so that the PC can write there', () async {
    expect(await inbox().take(), isNull);
    expect(folder.existsSync(), isTrue);
  });

  test('an export is imported once and removed', () async {
    final file = putExport();
    final half = putExport('next.zip.part');
    final box = inbox();
    expect(await Future.wait([box.take(), box.take()]), [2, null]);
    expect(planner.saved.lists.single.name, 'Trips');
    expect(file.existsSync(), isFalse);
    expect(half.existsSync(), isTrue);
  });

  test('a folder that cannot be read does not stop the app', () async {
    File(folder.path).writeAsStringSync('not a folder');
    expect(await inbox().take(), isNull);
  });

  test('the offline data comes when asked for, not over mobile data', () async {
    final wish = put(Inbox.offline);
    metered = true;
    await inbox().getOffline();
    expect(downloads.installed, isEmpty);
    expect(wish.existsSync(), isTrue);

    metered = false;
    final box = inbox();
    await Future.wait([box.getOffline(), box.getOffline()]);
    expect(downloads.own.map((r) => r.id), ['warsaw']);
    expect(wish.existsSync(), isFalse);

    release.asked.clear();
    await box.getOffline();
    expect(release.asked, isEmpty);
  });

  test('regions can be named; no name: newer files of those there', () async {
    put(Inbox.offline, utf8.encode('podlaskie\nmazowieckie\n'));
    await inbox().getOffline();
    expect(downloads.own.map((r) => r.id), ['podlaskie', 'mazowieckie']);

    release.publish('2026-12-23');
    put(Inbox.offline);
    await inbox().getOffline();
    expect(downloads.installed, hasLength(3));
    for (final region in downloads.installed.values) {
      for (final info in region.parts.values) {
        expect(info.date, DateTime(2026, 12, 23));
      }
    }
  });

  test('what was waiting when the app was closed goes on', () async {
    release.gone = true;
    await downloads.get(['warsaw']);
    release.gone = false;
    metered = true;
    await inbox().getOffline();
    expect(downloads.queue, ['warsaw']);
    metered = false;
    await inbox().getOffline();
    expect(downloads.queue, isEmpty);
    expect(downloads.own.map((r) => r.id), ['warsaw']);
  });

  test('without the release the wish stays, and nobody hears of it', () async {
    final wish = put(Inbox.offline);
    release.manifest = null;
    await inbox().getOffline();
    expect(wish.existsSync(), isTrue);
    expect(downloads.failed, isFalse);
  });

  test('Android tells whether the network is metered', () async {
    const channel = MethodChannel('osm_transit_planner/network');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    bool? answer;
    messenger.setMockMethodCallHandler(channel, (_) async => answer);
    expect(await askMetered(), isTrue);
    answer = false;
    expect(await askMetered(), isFalse);
    messenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('the app looks at the start and when shown again', (
    tester,
  ) async {
    putExport();
    await pumpApp(tester, planner, inbox: inbox());
    expect(find.text('Places imported: 2'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Places imported: 2'), findsNothing);

    putExport();
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
    expect(find.text('Places imported: 2'), findsOneWidget);
  });
}
