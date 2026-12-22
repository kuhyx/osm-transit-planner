import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';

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
    setUp(() {
      release = FakeRelease();
      files = Directory('${folder.path}/files');
    });
    Downloads open({DateTime Function()? now}) =>
        Downloads(release.client, files, now: now ?? () => at(23, 12));

    test('gets all parts and still has them at the next start', () async {
      final downloads = open();
      expect(downloads.installed, isEmpty);
      expect(downloads.file(OfflinePart.map), isNull);
      await downloads.check();
      expect(downloads.outdated.keys, OfflinePart.values);
      final seen = <double>[];
      downloads.addListener(() {
        if (downloads.progress case (:final done, :final all)) {
          seen.add(done / all);
        }
      });
      await downloads.download();
      expect(seen.first, 0);
      expect(seen.last, greaterThan(seen.first));
      expect(downloads.progress, isNull);
      expect(downloads.failed, isFalse);
      expect(downloads.outdated, isEmpty);

      final next = open();
      expect(next.installed.keys, OfflinePart.values);
      expect(
        next.installed[OfflinePart.timetable]!.until,
        DateTime(2026, 12, 28),
      );
      expect(next.installed[OfflinePart.map]!.until, isNull);
      expect(
        next.file(OfflinePart.map)!.readAsBytesSync(),
        release.files['map.bin'],
      );
      next.delete();
      expect(files.existsSync(), isFalse);
      expect(next.installed, isEmpty);
      next.delete();
    });

    test('goes on where it stopped', () async {
      release.breakAfter = 1000;
      final downloads = open();
      await downloads.check();
      await downloads.download([OfflinePart.map]);
      expect(downloads.failed, isTrue);
      expect(downloads.installed, isEmpty);
      release.breakAfter = null;
      await downloads.download([OfflinePart.map]);
      expect(release.ranges.last, 'bytes=1000-');
      expect(downloads.failed, isFalse);
      expect(
        downloads.file(OfflinePart.map)!.readAsBytesSync(),
        release.files['map.bin'],
      );
    });

    test('a stopped download leaves nothing half done', () async {
      final downloads = open();
      await downloads.check();
      final running = downloads.download([OfflinePart.map]);
      downloads.addListener(() {
        if ((downloads.progress?.done ?? 0) > 0) downloads.cancel();
      });
      await running;
      expect(downloads.progress, isNull);
      expect(downloads.installed, isEmpty);
      expect(downloads.failed, isFalse);
    });

    test('errors of the server, and files of another size', () async {
      final downloads = open();
      release.manifest = null;
      await downloads.check();
      expect(downloads.failed, isTrue);
      release.manifest = FakeRelease.about('2026-12-22');
      await downloads.check();
      expect(downloads.failed, isFalse);
      final map = release.files.remove('map.bin')!;
      await downloads.download([OfflinePart.map]);
      expect(downloads.failed, isTrue);
      release.files['map.bin'] = Uint8List(5);
      await downloads.download([OfflinePart.map]);
      expect(downloads.failed, isTrue);
      release.files['map.bin'] = map;
      await downloads.download([OfflinePart.map]);
      expect(downloads.failed, isFalse);
    });

    test('old timetables are replaced by themselves, the map is not', () async {
      var now = at(23, 12);
      final downloads = open(now: () => now);
      await downloads.refresh();
      expect(release.asked, isEmpty);
      await downloads.check();
      await downloads.download();
      release
        ..asked.clear()
        ..manifest = FakeRelease.about('2026-12-26');
      await downloads.refresh();
      expect(release.asked, isEmpty);
      now = at(27, 12);
      await downloads.refresh();
      expect(release.asked, ['manifest.json', 'timetable.bin.gz']);
      expect(downloads.outdated.keys, [OfflinePart.places, OfflinePart.map]);
      now = at(31, 12);
      await Future.wait([downloads.download(), downloads.refresh()]);
      expect(downloads.outdated, isEmpty);
      release.manifest = null;
      await downloads.refresh();
      expect(downloads.failed, isFalse);
    });
  });
}
