import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/offline_places.dart';
import 'package:osm_transit_planner/core/offline/offline_source.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';

import 'fake.dart';

/// The made-up city of `scripts/offline/make_fixtures.py`, the trains of its
/// country, and the places of the city and of another region.
final cityFile = File('test/fixtures/offline/warsaw.bin.gz');
final trainsFile = File('test/fixtures/offline/poland.bin.gz');
final borderFile = File('test/fixtures/offline/portugal.bin.gz');
final abroadPlacesFile = File('test/fixtures/offline/abroad.places');
final placesFile = File('test/fixtures/offline/warsaw.places');
final farPlacesFile = File('test/fixtures/offline/podlaskie.places');

Timetable fakeTimetable([List<File>? files]) {
  loadZones();
  return Timetable.parse([
    for (final file in files ?? [cityFile, trainsFile])
      Uint8List.fromList(gzip.decode(file.readAsBytesSync())),
  ]);
}

OfflinePlaces fakePlaces([File? file]) => OfflinePlaces.open(
  partsOf((file ?? placesFile).readAsBytesSync()),
  unpack: gzip.decode,
);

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

/// The GitHub release with the files for offline use: Warsaw is in Mazovia, and
/// all regions share the trains.
class FakeRelease {
  new() {
    publish('2026-12-22');
  }

  static const Map<String, Object> _poland = {
    'id': 'poland',
    'name': {'pl': 'Polska', 'en': 'Poland'},
    'box': [14, 49, 24.2, 54.9],
    'continent': 'europe',
  };
  static const List<Map<String, Object>> _regions = [
    {
      'id': 'mazowieckie',
      'name': {'pl': 'mazowieckie', 'en': 'Mazovia'},
      'country': 'poland',
      'box': [19.2, 51, 23.2, 53.5],
    },
    {
      'id': 'podlaskie',
      'name': {'pl': 'podlaskie'},
      'country': 'poland',
      'box': [21.6, 52.3, 24, 54.4],
    },
    {
      'id': 'warsaw',
      'name': {'pl': 'Warszawa i okolice', 'en': 'Warsaw and around'},
      'country': 'poland',
      'within': 'mazowieckie',
      'box': [20.7, 52, 21.4, 52.45],
    },
    {
      'id': 'japan',
      'name': {'pl': 'Japonia', 'en': 'Japan'},
      'box': [122, 20, 154, 46],
      'continent': 'asia',
      'single': true,
    },
  ];

  static Uint8List _map(int size) =>
      Uint8List.fromList(List.generate(size, (i) => i % 251));
  static final Map<String, Map<OfflinePart, Uint8List>> _parts = {
    'poland': {OfflinePart.timetable: trainsFile.readAsBytesSync()},
    'mazowieckie': {
      OfflinePart.timetable: cityFile.readAsBytesSync(),
      OfflinePart.places: placesFile.readAsBytesSync(),
      OfflinePart.map: _map(4500000),
    },
    'japan': {OfflinePart.places: abroadPlacesFile.readAsBytesSync()},
    'podlaskie': {
      OfflinePart.places: farPlacesFile.readAsBytesSync(),
      OfflinePart.map: _map(1500000),
    },
    'warsaw': {
      OfflinePart.timetable: cityFile.readAsBytesSync(),
      OfflinePart.places: placesFile.readAsBytesSync(),
      OfflinePart.map: _map(2500000),
    },
  };

  /// Null while the server has a problem.
  Map<String, Object>? manifest;
  final Map<String, Uint8List> files = {};

  /// Replaces all files by those of another day.
  void publish(String date, {Uint8List? map}) {
    files.clear();
    Map<String, Object> about(Map<String, Object> region) => {
      ...region,
      'parts': {
        for (final MapEntry(key: part, :value) in _parts[region['id']]!.entries)
          part.name: () {
            final file = name('${region['id']}', part, date);
            final bytes = part == OfflinePart.map ? map ?? value : value;
            files[file] = bytes;
            return {
              'file': file,
              'release': 'offline-3-europe-${part.name}',
              'size': bytes.length,
              'date': date,
              if (part == OfflinePart.timetable) 'until': '2026-12-28',
            };
          }(),
      },
    };
    manifest = {
      'continents': [
        {
          'id': 'europe',
          'name': {'pl': 'Europa', 'en': 'Europe'},
        },
        {
          'id': 'asia',
          'name': {'pl': 'Azja', 'en': 'Asia'},
        },
      ],
      'countries': [about(_poland)],
      'regions': _regions.map(about).toList(),
    };
  }

  static String name(
    String region,
    OfflinePart part, [
    String date = '2026-12-22',
  ]) => '$region-${part.name}-$date';

  /// What was asked for: names of files and Range headers.
  final asked = <String>[];
  final ranges = <String?>[];

  /// No network at all.
  bool gone = false;

  /// The network goes away after so many bytes of a file, for good or only
  /// until the next request.
  int? breakAfter;
  bool comesBack = false;

  /// Holds back the files until completed.
  Completer<void>? hold;

  late final client = MockClient.streaming((request, _) async {
    if (gone) throw http.ClientException('gone');
    final name = request.url.pathSegments.last;
    asked.add(name);
    if (name == 'manifest.json.gz') {
      return http.StreamedResponse(
        Stream.value(gzip.encode(utf8.encode(jsonEncode(manifest)))),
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
      _stream(all.sublist(from)),
      range == null ? 200 : 206,
    );
  });

  Stream<List<int>> _stream(Uint8List bytes) async* {
    final end = breakAfter ?? bytes.length;
    for (var at = 0; at < bytes.length; at += 700000) {
      if (at >= end) break;
      yield bytes.sublist(at, min(at + 700000, min(end, bytes.length)));
    }
    if (end >= bytes.length) return;
    gone = !comesBack;
    throw http.ClientException('gone');
  }
}

/// Answers from the files of [downloads] when [server] is out of reach.
FailoverSource fakeFailover(FakeServer server, Downloads downloads) =>
    FailoverSource(
      Transitous(server.client),
      OfflineSource(downloads),
      patience: const Duration(milliseconds: 200),
    );
