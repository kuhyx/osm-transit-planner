import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/saved_places.dart';

/// Reads the places saved in Google Maps from a Google Takeout export: the
/// whole ZIP, or its CSV and JSON files.
///
/// Every list is a CSV file named after it, with only a link per place. Starred
/// and labelled places (home, work) are GeoJSON. File and column names are in
/// the language of the account, so the content decides what is what.
///
/// Google leaves out the emoji of the lists. A file `emoji.json` added to the
/// ZIP can give them: `{"Kebab": "🌯"}`.
///
/// Many links have only a rough position or none. [known] gives those of the
/// places met before, by the id of [placeId].
List<SavedList> readTakeout(
  String fileName,
  Uint8List bytes, {
  Map<String, LatLng> known = const {},
}) {
  final name = fileName.split('/').last;
  final dot = name.lastIndexOf('.');
  final base = dot < 0 ? name : name.substring(0, dot);
  final list = switch (name
      .substring(dot < 0 ? name.length : dot)
      .toLowerCase()) {
    '.zip' => null,
    '.csv' => _csvList(base, utf8.decode(bytes, allowMalformed: true), known),
    '.json' => _jsonList(utf8.decode(bytes, allowMalformed: true), known),
    _ => null,
  };
  if (list != null) return [if (list.places.isNotEmpty) list];
  if (!name.toLowerCase().endsWith('.zip')) return const [];
  final files = ZipDecoder().decodeBytes(bytes).where((f) => f.isFile);
  final emoji = {
    for (final file in files)
      if (file.name.split('/').last == 'emoji.json')
        ..._map(jsonDecode(utf8.decode(file.content))),
  };
  return [
    for (final file in files)
      // An archive in the archive would not be from Google.
      if (!file.name.toLowerCase().endsWith('.zip'))
        for (final list in readTakeout(file.name, file.content, known: known))
          list.copyWith(emoji: emoji[list.name] as String?),
  ];
}

SavedList _csvList(String name, String text, Map<String, LatLng> known) {
  final places = <SavedPlace>[];
  for (final row in _rows(text)) {
    final link = row.indexWhere((cell) => cell.startsWith('http'));
    if (link < 0) continue;
    final title = link == 0 ? '' : row.first;
    final name = title.isEmpty ? _linkName(row[link]) : title;
    final position = _position(name, row[link], known);
    if (position == null) continue;
    final (at, exact) = position;
    places.add(
      SavedPlace(
        name: name,
        note: [
          for (final (i, cell) in row.indexed)
            if (i > 0 && i != link && cell.isNotEmpty) cell,
        ].join('\n'),
        position: at,
        exact: exact,
        id: placeId(row[link]),
      ),
    );
  }
  return SavedList(name: name, places: places);
}

/// The cells of a CSV text; quoted ones may hold commas and line breaks.
Iterable<List<String>> _rows(String text) sync* {
  var row = <String>[];
  final cell = RegExp(r'(?:"((?:[^"]|"")*)"|([^,\r\n]*))(,|\r?\n|\r|$)');
  var at = 0;
  while (at < text.length) {
    // Always matches: a stray quote counts as a part of its cell.
    final match = cell.matchAsPrefix(text, at)!;
    row.add((match[1]?.replaceAll('""', '"') ?? match[2]!).trim());
    at = match.end;
    if (match[3] == ',') continue;
    yield row;
    row = [];
  }
  if (row.isNotEmpty) yield row;
}

SavedList? _jsonList(String text, Map<String, LatLng> known) {
  final Object? json;
  try {
    json = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (json is! Map<String, dynamic>) return null;
  final features = json['features'];
  if (features is! List<dynamic>) return null;
  final places = <SavedPlace>[];
  var starred = false;
  for (final feature in features.whereType<Map<String, dynamic>>()) {
    final about = _map(feature['properties']);
    // Reviews come in the same format.
    if (about.keys.any((k) => k.contains('review') || k.contains('rating'))) {
      continue;
    }
    final link = about['google_maps_url'] ?? about['Google Maps URL'];
    starred |= link != null;
    final location = _map(about['location'] ?? about['Location']);
    final ends = _map(feature['geometry'])['coordinates'];
    final at = switch (ends) {
      [final num lon, final num lat] when lon != 0 || lat != 0 => LatLng(
        lat.toDouble(),
        lon.toDouble(),
      ),
      _ => null,
    };
    final address = location['address'] ?? location['Address'];
    final name =
        about['name'] ??
        about['Title'] ??
        location['name'] ??
        location['Business Name'] ??
        address ??
        '';
    final fromLink = link is String ? _position('$name', link, known) : null;
    final position = at ?? fromLink?.$1;
    if (position == null) continue;
    places.add(
      SavedPlace(
        name: '$name',
        note: [
          about['address'] ?? address,
          about['Comment'],
        ].nonNulls.where((n) => n != name).join('\n'),
        position: position,
        exact: at != null || fromLink!.$2,
        id: link is String ? placeId(link) : null,
      ),
    );
  }
  return SavedList(
    name: '',
    places: places,
    style: starred ? SavedStyle.starred : SavedStyle.labelled,
  );
}

Map<String, dynamic> _map(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

/// The position behind a link and whether it is exact: its own, or else the one
/// already [known], unless Google has the house [name] elsewhere.
(LatLng, bool)? _position(String name, String link, Map<String, LatLng> known) {
  final own = linkPosition(link);
  if (own != null && own.$2) return own;
  final before = known[placeId(link)];
  if (before == null) return own;
  final wrong =
      own != null &&
      name.hasHouseNumber &&
      distanceKm(own.$1, before) > SavedPlaces.maxHouseErrorKm;
  return wrong ? own : (before, true);
}

/// The number Google gives the place in a link, in hexadecimal.
String? placeId(String link) =>
    RegExp('0x[0-9a-f]+(?::|%3[Aa])0x([0-9a-f]+)').firstMatch(link)?[1];

/// The position in a Google Maps link and whether it is exact, or null.
(LatLng, bool)? linkPosition(String link) {
  final uri = Uri.tryParse(link);
  if (uri == null || !uri.host.contains('google.')) return null;
  // Only the marks: a damaged letter must not lose the whole file.
  final text = link
      .replaceAll('+', ' ')
      .replaceAllMapped(
        RegExp('%([2-7][0-9a-fA-F])'),
        (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
      );
  const number = r'(-?\d{1,3}\.\d+)';
  for (final pattern in [
    '!3d$number!4d$number',
    '(?:/search/|[?&](?:q|query|ll|destination)=)$number, *$number',
    '/@$number,$number',
  ]) {
    final match = RegExp(pattern).firstMatch(text);
    if (match == null) continue;
    final lat = double.parse(match[1]!);
    final lon = double.parse(match[2]!);
    if (lat.abs() <= 90 && lon.abs() <= 180) return (LatLng(lat, lon), true);
  }
  final cell = RegExp('0x([0-9a-f]{12,16}):0x').firstMatch(text)?[1];
  return cell == null ? null : (cellCentre(cell), false);
}

String _linkName(String link) {
  final parts = Uri.parse(link).pathSegments;
  final i = parts.indexOf('place') + 1;
  return i == 0 || i >= parts.length ? '' : parts[i].replaceAll('+', ' ');
}

/// The centre of an S2 cell (s2geometry.io) from its id in hexadecimal. A
/// Google place id starts with the cell the place is in.
LatLng cellCentre(String hex) {
  // Read as text: browsers cannot hold a 64 bit number.
  final bits = hex
      .padLeft(16, '0')
      .split('')
      .map((d) => int.parse(d, radix: 16).toRadixString(2).padLeft(4, '0'))
      .join();
  const cells = [
    [0, 1, 3, 2],
    [0, 2, 3, 1],
    [3, 2, 0, 1],
    [3, 1, 0, 2],
  ];
  const turns = [1, 0, 0, 3];
  final face = int.parse(bits.substring(0, 3), radix: 2);
  var turn = face & 1;
  var i = 0.0;
  var j = 0.0;
  var size = 1.0;
  for (var k = 3; k < 63; k += 2) {
    final step = int.parse(bits.substring(k, k + 2), radix: 2);
    final cell = cells[turn][step];
    size /= 2;
    i += (cell >> 1) * size;
    j += (cell & 1) * size;
    turn ^= turns[step];
  }
  double flat(double s) =>
      s >= 0.5 ? (4 * s * s - 1) / 3 : (1 - 4 * (1 - s) * (1 - s)) / 3;
  final u = flat(i);
  final v = flat(j);
  final (x, y, z) = switch (face) {
    0 => (1.0, u, v),
    1 => (-u, 1.0, v),
    2 => (-u, -v, 1.0),
    3 => (-1.0, -v, -u),
    4 => (v, -1.0, -u),
    _ => (v, u, -1.0),
  };
  const degrees = 180 / math.pi;
  return LatLng(
    math.atan2(z, math.sqrt(x * x + y * y)) * degrees,
    math.atan2(y, x) * degrees,
  );
}
