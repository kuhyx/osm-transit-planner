import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/offline_places.dart';
import 'package:osm_transit_planner/core/offline/offline_source.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';

import 'fake.dart';

/// The made-up city of `scripts/offline/make_fixtures.py`.
final timetableFile = File('test/fixtures/offline/timetable.bin.gz');
final placesFile = File('test/fixtures/offline/places.bin.gz');

Timetable fakeTimetable() {
  loadZones();
  return Timetable.parse(_unpacked(timetableFile));
}

OfflinePlaces fakePlaces() => OfflinePlaces.parse(_unpacked(placesFile));

Uint8List _unpacked(File file) =>
    Uint8List.fromList(gzip.decode(file.readAsBytesSync()));

/// A time of day in Warsaw in December 2026.
DateTime at(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 1, minute);

PlanQuery query(
  DateTime time, {
  LatLng? from,
  LatLng? to,
  bool arriveBy = false,
  bool wheelchair = false,
  Set<Vehicle> vehicles = const {...Vehicle.values},
}) => PlanQuery(
  from: from ?? home.position,
  to: to ?? work.position,
  time: time,
  arriveBy: arriveBy,
  wheelchair: wheelchair,
  vehicles: vehicles,
);

/// "12:00 1 Centrum>2 12:21": departure, lines with the changes, arrival.
String brief(Itinerary trip) {
  String clock(DateTime time) =>
      time.add(const Duration(hours: 1)).toIso8601String().substring(11, 16);
  final rides = trip.legs.where((l) => l.line != null).toList();
  final lines = [
    rides.first.line!.label,
    for (final ride in rides.skip(1)) '${ride.from.name}>${ride.line!.label}',
  ].join(' ');
  return '${clock(rides.first.start)} $lines ${clock(rides.last.end)}';
}

List<int> _varint(int value) {
  if (value < 0x80) return [value];
  return [value & 0x7f | 0x80, ..._varint(value >> 7)];
}

/// A PMTiles file of zooms 0 to 2 from tile [first] on. Its tiles are
/// words, or [empty] ones, which a map can draw.
File fakeMap(
  Directory folder, {
  bool packed = true,
  bool empty = false,
  int first = 0,
}) {
  List<int> pack(List<int> bytes) => packed ? gzip.encode(bytes) : bytes;
  final tiles = BytesBuilder();
  (int, int) tile(String text) {
    final (at, bytes) = (tiles.length, pack(empty ? const [] : text.codeUnits));
    tiles.add(bytes);
    return (at, bytes.length);
  }

  /// Entries are (id, run, (offset, length)).
  List<int> directory(List<(int, int, (int, int))> entries) {
    final [steps, runs, lengths, offsets] = List.generate(4, (_) => <int>[]);
    var (id, end) = (0, 0);
    for (final (tile, run, (at, length)) in entries) {
      steps.addAll(_varint(tile - id));
      runs.addAll(_varint(run));
      lengths.addAll(_varint(length));
      // Zero: right after the one before.
      offsets.addAll(_varint(at == end && end > 0 ? 0 : at + 1));
      (id, end) = (tile, at + length);
    }
    final count = _varint(entries.length);
    return pack([...count, ...steps, ...runs, ...lengths, ...offsets]);
  }

  final leaf = directory([(5, 1, tile('land')), (6, 1, tile('hill'))]);
  final root = directory([
    if (first == 0) (0, 1, tile('world')),
    (1, 4, tile('sea')),
    (5, 0, (0, leaf.length)),
  ]);
  final header = ByteData(127)
    ..setUint64(8, 127, Endian.little)
    ..setUint64(16, root.length, Endian.little)
    ..setUint64(40, 127 + root.length, Endian.little)
    ..setUint64(56, 127 + root.length + leaf.length, Endian.little)
    ..setUint8(7, 3)
    ..setUint8(97, packed ? 2 : 1)
    ..setUint8(98, packed ? 2 : 1)
    ..setUint8(101, 2);
  'PMTiles'.codeUnits.asMap().forEach(header.setUint8);
  return File('${folder.path}/map.pmtiles')..writeAsBytesSync([
    ...header.buffer.asUint8List(),
    ...root,
    ...leaf,
    ...tiles.takeBytes(),
  ]);
}

/// The GitHub release with the files for offline use.
class FakeRelease {
  static const _mapSize = 2500000;

  static Map<String, Object> about(String date) => {
    'timetable': {
      'file': 'timetable.bin.gz',
      'size': timetableFile.lengthSync(),
      'date': date,
      'until': '2026-12-28',
    },
    'places': {
      'file': 'places.bin.gz',
      'size': placesFile.lengthSync(),
      'date': date,
    },
    'map': {'file': 'map.bin', 'size': _mapSize, 'date': date},
  };

  Map<String, Object>? manifest = about('2026-12-22');
  final Map<String, Uint8List> files = {
    'timetable.bin.gz': timetableFile.readAsBytesSync(),
    'places.bin.gz': placesFile.readAsBytesSync(),
    'map.bin': Uint8List.fromList(List.generate(_mapSize, (i) => i % 251)),
  };

  /// What was asked for: names of files and Range headers.
  final asked = <String>[];
  final ranges = <String?>[];

  /// The network goes away after so many bytes.
  int? breakAfter;

  /// Holds back the files until completed.
  Completer<void>? hold;

  late final client = MockClient.streaming((request, _) async {
    final name = request.url.pathSegments.last;
    asked.add(name);
    if (name == 'manifest.json') {
      return http.StreamedResponse(
        Stream.value(utf8.encode(jsonEncode(manifest))),
        manifest == null ? 503 : 200,
      );
    }
    await hold?.future;
    final range = request.headers['Range'];
    ranges.add(range);
    final all = files[name];
    if (all == null) return http.StreamedResponse(const Stream.empty(), 404);
    final from = range == null
        ? 0
        : int.parse(range.substring('bytes='.length, range.length - 1));
    return http.StreamedResponse(
      _parts(all.sublist(from)),
      range == null ? 200 : 206,
    );
  });

  Stream<List<int>> _parts(Uint8List bytes) async* {
    if (breakAfter case final size?) {
      yield bytes.sublist(0, size);
      throw http.ClientException('gone');
    }
    for (var at = 0; at < bytes.length; at += 700000) {
      yield bytes.sublist(at, (at + 700000).clamp(0, bytes.length));
    }
  }
}

/// Answers from the files of [downloads] when [server] is out of reach.
FailoverSource fakeFailover(FakeServer server, Downloads downloads) =>
    FailoverSource(
      Transitous(server.client),
      OfflineSource(downloads),
      patience: const Duration(milliseconds: 200),
    );
