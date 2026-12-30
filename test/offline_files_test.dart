import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';

import 'fake.dart';
import 'offline_fake.dart';

void main() {
  late Directory folder;
  setUp(() => folder = Directory.systemTemp.createTempSync('offline_test'));
  tearDown(() => folder.deleteSync(recursive: true));

  group('PMTiles', () {
    test('tiles are numbered as the specification says', () {
      expect(PmTiles.tileId(0, 0, 0), 0);
      expect(
        [
          (0, 0),
          (0, 1),
          (1, 1),
          (1, 0),
        ].map((t) => PmTiles.tileId(1, t.$1, t.$2)),
        [1, 2, 3, 4],
      );
      expect(PmTiles.tileId(2, 0, 0), 5);
      expect(PmTiles.tileId(12, 3423, 1763), 19078479);
    });

    test('tiles of the first directory and of one below', () {
      for (final packed in [true, false]) {
        final map = PmTiles.open(fakeMap(folder, packed: packed));
        expect((map.minZoom, map.maxZoom), (0, 2));
        expect(map.tile(0, 0, 0), 'world'.codeUnits);
        // One entry stands for the four tiles of zoom 1.
        expect(map.tile(1, 0, 0), 'sea'.codeUnits);
        expect(map.tile(1, 1, 0), 'sea'.codeUnits);
        expect(map.tile(2, 0, 0), 'land'.codeUnits);
        expect(map.tile(2, 1, 0), 'hill'.codeUnits);
        expect(map.tile(2, 3, 3), isNull);
        map.close();
      }
    });

    test('a map without the first tiles, and what is not a map', () {
      final map = PmTiles.open(fakeMap(folder, first: 1));
      expect(map.tile(0, 0, 0), isNull);
      map.close();
      final file = File('${folder.path}/x');
      for (final bytes in ['short'.codeUnits, List.filled(200, 0)]) {
        file.writeAsBytesSync(bytes);
        expect(() => PmTiles.open(file), throwsFormatException);
      }
    });
  });

  group('downloads', () {
    late FakeRelease release;
    late Directory files;
    late DateTime now;
    setUp(() {
      release = FakeRelease();
      files = Directory('${folder.path}/${Downloads.release}');
      now = at(23, 12);
    });
    Downloads open({Duration pause = Duration.zero}) =>
        Downloads(release.client, files, now: () => now, pause: pause);
    List<int> bytes(File file) => file.readAsBytesSync();
    String name(String region, OfflinePart part, [String? date]) =>
        FakeRelease.name(region, part, date ?? '2026-12-22');
    Set<String> onDisk() => {
      for (final file in files.listSync()) file.uri.pathSegments.last,
    };

    test('gets a region with what its country shares, and keeps it', () async {
      final downloads = open();
      expect(downloads.installed, isEmpty);
      expect(downloads.files(OfflinePart.map), isEmpty);
      await downloads.check();
      expect(downloads.offered.keys, [
        'poland',
        'mazowieckie',
        'podlaskie',
        'warsaw',
        'japan',
      ]);
      expect(downloads.continents.keys, ['europe', 'asia']);
      expect(downloads.regionsOf('poland'), ['mazowieckie', 'podlaskie']);
      expect(downloads.outdated('warsaw').keys, OfflinePart.values);
      final both = downloads.sizeToGet(['warsaw', 'podlaskie']);
      expect(
        both,
        downloads.sizeToGet(['warsaw']) +
            downloads.sizeToGet(['podlaskie']) -
            trainsFile.lengthSync(),
      );
      final seen = <double>[];
      downloads.addListener(() {
        if (downloads.progress case (region: 'warsaw', :final done, :final all)
            when all > 0) {
          seen.add(done / all);
        }
      });
      await downloads.get(['warsaw']);
      expect(seen.first, 0);
      expect(seen.last, greaterThan(seen.first));
      expect(seen.last, lessThanOrEqualTo(1));
      expect(downloads.progress, isNull);
      expect(downloads.failed, isFalse);
      expect(downloads.queue, isEmpty);
      expect(downloads.sizeToGet(['warsaw']), 0);
      expect(downloads.outdated('poland'), isEmpty);

      final next = open();
      expect(next.installed.keys, ['poland', 'warsaw']);
      expect(next.own.single.nameIn('en'), 'Warsaw and around');
      expect(next.own.single.within, 'mazowieckie');
      final parts = next.installed['warsaw']!.parts;
      expect(parts[OfflinePart.timetable]!.until, DateTime(2026, 12, 28));
      expect(parts[OfflinePart.map]!.until, isNull);
      expect(next.sizeOf('warsaw'), Region.sizeOf(parts.values));
      expect(next.sizeOf('podlaskie'), 0);
      expect(
        bytes(next.files(OfflinePart.map).single),
        release.files[name('warsaw', OfflinePart.map)],
      );
    });

    test('only the timetables near a trip are read', () async {
      final downloads = open();
      await downloads.get(['warsaw', 'podlaskie']);
      List<String> near(LatLng at) => [
        for (final file in downloads.files(OfflinePart.map, [at]))
          file.uri.pathSegments.last,
      ];
      expect(near(home.position), [name('warsaw', OfflinePart.map)]);
      expect(near(const LatLng(53.13, 23.13)), [
        name('podlaskie', OfflinePart.map),
      ]);
      // Just over the border, where the last bus may still stop.
      expect(near(const LatLng(52.27, 23)), [
        name('podlaskie', OfflinePart.map),
      ]);
      expect(near(const LatLng(50, 20)), isEmpty);
      expect(downloads.files(OfflinePart.timetable), hasLength(2));
    });

    test('a bigger region replaces the smaller one in it', () async {
      final downloads = open();
      await downloads.get(['warsaw', 'mazowieckie']);
      expect(downloads.installed.keys, ['poland', 'mazowieckie']);
      expect(onDisk(), {
        'installed.json',
        name('poland', OfflinePart.timetable),
        for (final part in OfflinePart.values) name('mazowieckie', part),
      });
    });

    test('deleting: the shared trains go with the last region', () async {
      final downloads = open();
      await downloads.get(['warsaw', 'podlaskie']);
      downloads.delete('warsaw');
      expect(downloads.installed.keys, ['poland', 'podlaskie']);
      downloads.delete('podlaskie');
      expect(downloads.installed, isEmpty);
      expect(onDisk(), {'installed.json'});
      expect(open().installed, isEmpty);
    });

    test('goes on where it stopped, also after a new start', () async {
      release.breakAfter = 1000;
      await open().get(['warsaw', 'podlaskie']);
      final downloads = open();
      expect(downloads.queue, ['warsaw', 'podlaskie']);
      // What is small has come before.
      expect(downloads.installed['warsaw']!.parts.keys, [
        OfflinePart.timetable,
        OfflinePart.places,
      ]);
      release
        ..gone = false
        ..breakAfter = null;
      await downloads.resume();
      expect(release.ranges, contains('bytes=1000-'));
      expect(downloads.failed, isFalse);
      expect(downloads.own.map((r) => r.id), ['warsaw', 'podlaskie']);
      expect(
        bytes(downloads.files(OfflinePart.map).first),
        release.files[name('warsaw', OfflinePart.map)],
      );
    });

    test('short breaks of the network go unnoticed', () async {
      release
        ..breakAfter = 600000
        ..comesBack = true;
      final downloads = open();
      await downloads.get(['warsaw']);
      expect(downloads.failed, isFalse);
      expect(release.ranges.nonNulls, [
        for (var at = 600000; at < 2500000; at += 600000) 'bytes=$at-',
      ]);
      expect(
        bytes(downloads.files(OfflinePart.map).single),
        release.files[name('warsaw', OfflinePart.map)],
      );
    });

    test('a release made meanwhile is asked for its new files', () async {
      release.hold = Completer();
      final downloads = open();
      final running = downloads.get(['warsaw']);
      await pumpEventQueue();
      release
        ..publish('2026-12-23')
        ..hold!.complete();
      await running;
      expect(downloads.failed, isFalse);
      expect(onDisk(), {
        'installed.json',
        name('poland', OfflinePart.timetable, '2026-12-23'),
        for (final part in OfflinePart.values)
          name('warsaw', part, '2026-12-23'),
      });
    });

    test('cancelling one goes on with the next', () async {
      final downloads = open();
      var cancelled = false;
      downloads.addListener(() {
        if (!cancelled && (downloads.progress?.done ?? 0) > 1000000) {
          cancelled = true;
          downloads.cancel(['warsaw']);
        }
      });
      await downloads.get(['warsaw', 'podlaskie']);
      while (downloads.progress != null) {
        await pumpEventQueue();
      }
      expect(cancelled, isTrue);
      expect(downloads.failed, isFalse);
      expect(downloads.queue, isEmpty);
      expect(
        downloads.installed['warsaw']!.parts.keys,
        isNot(contains(OfflinePart.map)),
      );
      expect(downloads.installed['podlaskie']!.parts, hasLength(2));
      // What has come is not asked for again.
      release.ranges.clear();
      await downloads.get(['warsaw']);
      expect(release.ranges.single, startsWith('bytes='));
      expect(
        bytes(downloads.files(OfflinePart.map).first),
        release.files[name('warsaw', OfflinePart.map)],
      );
    });

    test('cancelling all while the network is gone is no failure', () async {
      release.breakAfter = 1000;
      final downloads = open(pause: const Duration(milliseconds: 20));
      final running = downloads.get(['warsaw', 'podlaskie']);
      while (!release.gone) {
        await pumpEventQueue();
      }
      downloads.cancel(downloads.queue);
      await running;
      expect(downloads.failed, isFalse);
      expect(downloads.progress, isNull);
      expect(downloads.queue, isEmpty);

      // The same once it has given up.
      await downloads.get(['warsaw']);
      expect(downloads.failed, isTrue);
      downloads.cancel(['warsaw']);
      expect(downloads.failed, isFalse);
    });

    test('errors of the server, and files of another size', () async {
      final downloads = open();
      release.manifest = null;
      await downloads.check();
      expect(downloads.failed, isTrue);
      release.publish('2026-12-22');
      await downloads.check();
      expect(downloads.failed, isFalse);
      final file = name('warsaw', OfflinePart.map);
      final map = release.files.remove(file)!;
      expect(await downloads.getQuietly(['warsaw']), isFalse);
      release.files[file] = Uint8List(5);
      await downloads.resume();
      expect(downloads.failed, isTrue);
      expect(onDisk(), isNot(contains('$file.part')));
      release.files[file] = map;
      expect(await downloads.getQuietly(['warsaw']), isTrue);
      expect(downloads.failed, isFalse);
    });

    test('why a download failed is kept', () async {
      Exception thrown = const FileSystemException(
        'write failed',
        '/x',
        OSError('No space left on device', 28),
      );
      final downloads = Downloads(
        MockClient((_) async => throw thrown),
        files,
        now: () => now,
      );
      await downloads.check();
      expect(downloads.full, isTrue);
      expect(downloads.cause, 'No space left on device');
      thrown = const FileSystemException('write failed');
      await downloads.check();
      expect(downloads.full, isFalse);
      expect(downloads.cause, 'write failed');
      thrown = http.ClientException('gone');
      await downloads.check();
      expect(downloads.cause, 'gone');
      thrown = const FormatException('bad list');
      await downloads.check();
      expect(downloads.cause, contains('bad list'));
      expect(downloads.failed, isTrue);
    });

    test('old timetables are replaced by themselves, the map is not', () async {
      final downloads = open();
      await downloads.refresh();
      expect(release.asked, isEmpty);
      await downloads.get(['warsaw']);
      release
        ..asked.clear()
        ..publish('2026-12-26');
      await downloads.refresh();
      expect(release.asked, isEmpty);
      now = at(27, 12);
      await downloads.refresh();
      expect(release.asked, [
        'manifest.json.gz',
        name('poland', OfflinePart.timetable, '2026-12-26'),
        name('warsaw', OfflinePart.timetable, '2026-12-26'),
      ]);
      expect(downloads.outdated('warsaw').keys, [
        OfflinePart.places,
        OfflinePart.map,
      ]);
      now = at(31, 12);
      await Future.wait([
        downloads.refresh(),
        downloads.get(['podlaskie']),
      ]);
      expect(downloads.installed.keys, contains('podlaskie'));
      expect(downloads.queue, isEmpty);
      release.manifest = null;
      await downloads.refresh();
      expect(downloads.failed, isFalse);
    });

    test('a region asked for during a refresh comes after it', () async {
      final downloads = open();
      await downloads.get(['warsaw']);
      release
        ..publish('2026-12-29')
        ..hold = Completer();
      now = at(29, 12);
      final running = downloads.refresh();
      await pumpEventQueue();
      expect(downloads.progress?.region, 'warsaw');
      await downloads.get(['podlaskie']);
      expect(downloads.queue, ['podlaskie']);
      release.hold!.complete();
      await running;
      expect(downloads.queue, isEmpty);
      expect(downloads.installed.keys, contains('podlaskie'));
    });

    test('the files of the release before are taken over', () async {
      await open().get(['warsaw']);
      files.renameSync('${folder.path}/offline-2');
      final downloads = open();
      expect(downloads.own.single.id, 'warsaw');
      expect(files.existsSync(), isTrue);
      expect(
        bytes(downloads.files(OfflinePart.map).single),
        release.files[name('warsaw', OfflinePart.map)],
      );
    });

    test('its list did not say where a file came from', () {
      const day = '2026-12-20T03:00:00.000';
      final part = PartInfo.fromJson(const {
        'file': 'x',
        'size': 3,
        'date': day,
      });
      expect(part.release, isEmpty);
    });

    test('a country that is one region', () async {
      final downloads = open();
      await downloads.get(['japan', 'podlaskie']);
      expect(downloads.own.map((r) => r.id), ['japan', 'podlaskie']);
      downloads.delete('podlaskie');
      final next = open();
      expect(next.installed.keys, ['japan']);
      expect(next.own.single.continent, 'asia');
      next.delete('japan');
      expect(next.installed, isEmpty);
    });
  });
}
