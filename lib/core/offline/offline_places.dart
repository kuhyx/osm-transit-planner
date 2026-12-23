import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
import 'package:osm_transit_planner/core/offline/lines.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/place.dart';

/// An answer, and how good it is: the lower the rank and the closer, the
/// better.
typedef Found = ({int rank, double metres, Place place});

/// Where the house numbers of some streets are in the file and on the map.
typedef _Block = ({int start, int size, LatLng low, LatLng high});

/// The addresses and named places of one downloaded region, written by
/// `scripts/offline/build_places.py`.
///
/// Every entry is a street or, after those, a named place. Their names are all
/// read at once; house numbers only for the streets asked for.
class OfflinePlaces {
  factory open(ReadPart read, {required Unpack unpack}) {
    final start = read(0, _start);
    final data = ByteReader(start);
    if (start.length < _start ||
        data.text() != 'OTL' ||
        data.number() != version) {
      throw const FormatException('not places of this version');
    }
    final size = ByteData.sublistView(start).getUint32(5, Endian.little);
    return OfflinePlaces._(
      ByteReader(Uint8List.fromList(unpack(read(_start, size)))),
      (block) => ByteReader(
        Uint8List.fromList(
          unpack(read(_start + size + block.start, block.size)),
        ),
      ),
    );
  }

  new _(ByteReader head, this._houses)
    : _first = head.text(),
      _cities = Lines(head.text()),
      _cityWords = Lines(head.text()),
      _names = Lines(head.text()),
      _words = Lines(head.text()),
      _streetCount = head.number() {
    final count = _names.length;
    _links = Int32List(count);
    _kinds = Uint8List(count);
    _lats = Int32List(count);
    _lons = Int32List(count);
    var (lat, lon) = (0, 0);
    for (var i = 0; i < count; i++) {
      if (i >= _streetCount) _kinds[i] = head.number();
      _links[i] = head.number();
      _lats[i] = lat += head.signed();
      _lons[i] = lon += head.signed();
    }
    var start = 0;
    _blocks = head.list(() {
      final size = head.number();
      final (south, west) = (head.signed(), head.signed());
      final (north, east) = (south + head.signed(), west + head.signed());
      final block = (
        start: start,
        size: size,
        low: LatLng(south / _grid, west / _grid),
        high: LatLng(north / _grid, east / _grid),
      );
      start += size;
      return block;
    });
    _zones = head.zones(_first, count);
  }

  static const version = 2;
  static const _start = 9;
  static const _grid = 1e5;

  /// How many streets share a block.
  static const _shared = 64;
  static const _most = 30;

  /// So many streets are looked through for a house number, the closest first.
  static const _mostStreets = 300;

  /// Entries of the same name closer than this are one, like the two sides of
  /// a street, which have a stop each.
  static const _same = 2000;

  final String _first;
  final Lines _cities;
  final Lines _cityWords;
  final Lines _names;
  final Lines _words;
  final int _streetCount;

  /// The city of a street; the street of a place, counted from 1.
  late final Int32List _links;
  late final Uint8List _kinds;
  late final Int32List _lats;
  late final Int32List _lons;
  late final List<_Block> _blocks;
  late final (List<String>, Uint8List) _zones;
  final ByteReader Function(_Block block) _houses;
  final Map<int, List<List<(String, LatLng)>>> _read = {};

  String _zone(int entry) => _zones.$1[_zones.$2[entry]];
  LatLng _at(int entry) => LatLng(_lats[entry] / _grid, _lons[entry] / _grid);

  /// The house numbers of each street of a block.
  List<List<(String, LatLng)>> _block(int number) => _read[number] ??= () {
    final data = _houses(_blocks[number]);
    var street = number * _shared;
    final end = street + _shared;
    return [
      for (; street < end && street < _streetCount; street++)
        () {
          var last = (_lats[street], _lons[street]);
          return data.list(
            () => (data.text(), data.position(last, (at) => last = at)),
          );
        }(),
    ];
  }();

  Place _house(int street, (String, LatLng) house) => Place(
    name: '${_names[street]} ${house.$1}',
    area: _cities[_links[street]],
    position: house.$2,
    kind: PlaceKind.address,
    tz: _zone(street),
  );

  Place _place(int entry) {
    final link = _links[entry];
    final street = entry < _streetCount;
    return Place(
      name: _names[entry],
      area: street
          ? _cities[link]
          : link == 0
          ? ''
          : [
              _names[link - 1],
              _cities[_links[link - 1]],
            ].where((a) => a.isNotEmpty).join(', '),
      position: _at(entry),
      kind: street
          ? PlaceKind.address
          : _kinds[entry] == 0
          ? PlaceKind.stop
          : PlaceKind.poi,
      tz: _zone(entry),
    );
  }

  /// Places called [text]: those called exactly so first, then the closest.
  List<Found> search(String text, {LatLng? near}) {
    final asked = text.words;
    if (asked.isEmpty) return const [];
    final numbers = asked.where((w) => w.startsWith(RegExp(r'\d'))).toSet();
    final names = asked.where((w) => !numbers.contains(w)).toList();
    final found = <(int, double, int)>[];
    double metres(LatLng at) => near == null ? 0 : metresBetween(near, at);

    /// Whether an entry is called like all that is asked, and nothing else.
    final whole = asked.join(' ').length;
    int rank(int entry) {
      if (_words.lengthOf(entry) < whole) return 1;
      for (final name in _words[entry].split('/')) {
        if (name.length != whole) continue;
        final own = name.split(' ');
        if (own.length == asked.length && asked.every(own.contains)) return 0;
      }
      return 1;
    }

    // The last word may still be half typed, unless it is a number.
    final ours = [
      for (final name in names) _Word(this, name, typing: name == names.last),
    ];
    final digits = [for (final n in numbers) _Word(this, n, typing: false)];
    final streets = <(double, int, String)>[];
    for (var s = 0; s < _streetCount; s++) {
      if (!ours.every((w) => w.inStreet(s))) continue;
      // A few streets have a number for a name: 11 Listopada.
      final house = digits.where((n) => !n.inName(s)).firstOrNull;
      if (house == null) {
        found.add((rank(s), metres(_at(s)), s));
      } else {
        streets.add((metres(_at(s)), s, house.text));
      }
    }

    final houses = <Place>[];
    var exact = 0;
    streets.sort((a, b) => a.$1.compareTo(b.$1));
    for (final (_, street, number) in streets.take(_mostStreets)) {
      if (exact >= _most) break;
      for (final house in _block(street ~/ _shared)[street % _shared]) {
        // "10/16" is also number 10, though not the first one to think of.
        final own = house.$1.words;
        final same = own.join() == number;
        if (!same && !own.contains(number)) continue;
        if (same) exact++;
        found.add((same ? 0 : 1, metres(house.$2), -1 - houses.length));
        houses.add(_house(street, house));
      }
    }

    final all = [
      if (names.isEmpty || asked.last != names.last) ...[
        for (final name in names) _Word(this, name, typing: false),
      ] else
        ...ours,
      ...digits,
    ];
    for (var entry = _streetCount; entry < _names.length; entry++) {
      final street = _links[entry] - 1;
      if (all.every((w) => w.inName(entry))) {
        found.add((rank(entry), metres(_at(entry)), entry));
      } else if (street >= 0 &&
          all.every((w) => w.inName(entry) || w.inStreet(street))) {
        found.add((2, metres(_at(entry)), entry));
      }
    }
    found.sort((a, b) => _order((a.$1, a.$2), (b.$1, b.$2)));
    return _distinct([
      for (final (rank, metres, id) in found)
        (
          rank: rank,
          metres: metres,
          place: () => id < 0 ? houses[-1 - id] : _place(id),
        ),
    ]);
  }

  static int _order((int, double) a, (int, double) b) {
    final rank = a.$1.compareTo(b.$1);
    return rank != 0 ? rank : a.$2.compareTo(b.$2);
  }

  static List<Found> _distinct(
    Iterable<({int rank, double metres, Place Function() place})> sorted,
  ) {
    final kept = <Found>[];
    for (final one in sorted) {
      final place = one.place();
      final known = kept.any(
        (k) =>
            k.place.name == place.name &&
            k.place.area == place.area &&
            metresBetween(k.place.position, place.position) < _same,
      );
      if (known) continue;
      kept.add((rank: one.rank, metres: one.metres, place: place));
      if (kept.length == _most) break;
    }
    return kept;
  }

  /// The best of what several regions found.
  static List<Place> best(Iterable<List<Found>> regions) {
    final all = regions.expand((found) => found).toList()
      ..sort((a, b) => _order((a.rank, a.metres), (b.rank, b.metres)));
    return [
      for (final one in _distinct([
        for (final f in all)
          (rank: f.rank, metres: f.metres, place: () => f.place),
      ]))
        one.place,
    ];
  }

  /// The address at [position], if there is one within 100 metres.
  Found? reverse(LatLng position) {
    const near = 0.002;
    Found? best;
    for (var b = 0; b < _blocks.length; b++) {
      final (:low, :high, start: _, size: _) = _blocks[b];
      if (position.latitude < low.latitude - near ||
          position.latitude > high.latitude + near ||
          position.longitude < low.longitude - near ||
          position.longitude > high.longitude + near) {
        continue;
      }
      for (final (i, houses) in _block(b).indexed) {
        for (final house in houses) {
          final metres = metresBetween(position, house.$2);
          if (metres >= (best?.metres ?? 100)) continue;
          final place = _house(b * _shared + i, house);
          best = (rank: 0, metres: metres, place: place);
        }
      }
    }
    return best;
  }
}

/// Where a word of the question is in the names of a region.
class _Word {
  new(this._places, this.text, {required bool typing})
    : _own = _places._words.having(text, typing: typing),
      _cities = _places._cityWords.having(text, typing: typing);

  final OfflinePlaces _places;
  final String text;
  final Uint8List _own;
  final Uint8List _cities;

  bool inName(int entry) => _own[entry] == 1;
  bool inStreet(int street) =>
      inName(street) || _cities[_places._links[street]] == 1;
}
