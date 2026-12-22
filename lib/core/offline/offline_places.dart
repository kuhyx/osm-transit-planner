import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/place.dart';

class _Street {
  const new(this.name, this.city, this.numbers, this.positions);

  final String name;
  final String city;
  final List<String> numbers;
  final List<LatLng> positions;

  String get area => city.isEmpty ? name : '$name, $city';

  Place place(int i) => Place(
    name: '$name ${numbers[i]}',
    area: city,
    position: positions[i],
    kind: PlaceKind.address,
    tz: _zone,
  );
}

const _zone = 'Europe/Warsaw';

/// The addresses and named places of the downloaded area.
class OfflinePlaces {
  new _(this._streets, this._named);

  factory parse(Uint8List bytes) {
    final data = ByteReader(bytes);
    if (data.text() != 'OTL' || data.number() != version) {
      throw const FormatException('not places of this version');
    }
    var last = (0, 0);
    LatLng position() => data.position(last, (at) => last = at);
    final cities = data.list(data.text);
    final streets = data.list(() {
      final name = data.text();
      final city = cities[data.number()];
      final positions = <LatLng>[];
      final numbers = data.list(() {
        final number = data.text();
        positions.add(position());
        return number;
      });
      return _Street(name, city, numbers, positions);
    });
    final named = data.list(() {
      final name = data.text();
      final kind = _kinds[data.number()];
      final street = data.number();
      return Place(
        name: name,
        kind: kind,
        area: street == 0 ? '' : streets[street - 1].area,
        position: position(),
        tz: _zone,
      );
    });
    return OfflinePlaces._(streets, named);
  }

  static const version = 1;
  static const List<PlaceKind> _kinds = [
    PlaceKind.stop,
    PlaceKind.poi,
    PlaceKind.poi,
  ];
  static const _most = 30;

  final List<_Street> _streets;
  final List<Place> _named;

  /// Places called [text]: those called exactly so first, then the closest.
  List<Place> search(String text, {LatLng? near}) {
    final asked = text.words;
    if (asked.isEmpty) return const [];
    final numbers = asked.where((w) => w.startsWith(RegExp(r'\d'))).toSet();
    final names = asked.where((w) => !numbers.contains(w)).toList();
    final found = <(int, double, Place)>[];
    void add(Place place, int rank) => found.add((
      rank,
      near == null ? 0 : metresBetween(near, place.position),
      place,
    ));

    for (final street in _streets) {
      final own = street.name.words;
      // A few streets have a number for a name: 11 Listopada.
      final whole = '${street.name} ${street.city}'.words;
      final number = numbers.where((n) => !own.contains(n)).firstOrNull;
      if (!whole.haveAll([...names, ...numbers.where(own.contains)])) continue;
      if (number == null) {
        final middle = street.positions[street.positions.length ~/ 2];
        final place = Place(
          name: street.name,
          area: street.city,
          position: middle,
          kind: PlaceKind.address,
          tz: _zone,
        );
        add(place, _same(own, asked) ? 0 : 1);
        continue;
      }
      for (var i = 0; i < street.numbers.length; i++) {
        // "10/16" is also number 10, though not the first one to think of.
        final own = street.numbers[i].words;
        if (own.join() == number) {
          add(street.place(i), 0);
        } else if (own.contains(number)) {
          add(street.place(i), 1);
        }
      }
    }
    for (final place in _named) {
      final own = place.name.words;
      if (own.haveAll(asked)) {
        add(place, _same(own, asked) ? 0 : 1);
      } else if ([...own, ...place.area.words].haveAll(asked)) {
        add(place, 2);
      }
    }
    found.sort((a, b) {
      final rank = a.$1.compareTo(b.$1);
      return rank != 0 ? rank : a.$2.compareTo(b.$2);
    });
    // The two sides of a street have a stop each, called the same.
    final seen = <(String, String)>{};
    return found
        .map((f) => f.$3)
        .where((p) => seen.add((p.name, p.area)))
        .take(_most)
        .toList();
  }

  static bool _same(List<String> a, List<String> b) =>
      a.length == b.length && b.every(a.contains);

  /// The address at [position], if there is one within 100 metres.
  Place? reverse(LatLng position) {
    Place? best;
    var least = 100.0;
    for (final street in _streets) {
      for (var i = 0; i < street.positions.length; i++) {
        final metres = metresBetween(position, street.positions[i]);
        if (metres >= least) continue;
        (best, least) = (street.place(i), metres);
      }
    }
    return best;
  }
}
