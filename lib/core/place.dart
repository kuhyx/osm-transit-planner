import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

enum PlaceKind { address, stop, poi, myLocation, pin, company }

/// Somewhere a trip can start or end.
@immutable
class Place {
  const new({
    required this.name,
    required this.position,
    this.area = '',
    this.kind = PlaceKind.pin,
    this.tz,
  });

  /// Parses one match of the Transitous geocoder.
  factory fromGeocode(Map<String, dynamic> json) {
    final name = json['name'] as String;
    final areas = (json['areas'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    final town = areas
        .where((a) => a['default'] == true)
        .map((a) => a['name'] as String)
        .firstOrNull;
    final country = areas
        .where((a) => (a['adminLevel'] as num) == 2)
        .map((a) => a['name'] as String)
        .firstOrNull;
    return Place(
      name: name,
      position: LatLng(
        (json['lat'] as num).toDouble(),
        (json['lon'] as num).toDouble(),
      ),
      area: [?town, ?country].where((a) => a != name).toSet().join(', '),
      kind: switch (json['type']) {
        'ADDRESS' => PlaceKind.address,
        'STOP' => PlaceKind.stop,
        _ => PlaceKind.poi,
      },
      tz: json['tz'] as String?,
    );
  }

  /// Parses one match of Photon, a search service on the same OSM data.
  factory fromPhoton(Map<String, dynamic> json) {
    final p = json['properties'] as Map<String, dynamic>;
    final at =
        ((json['geometry'] as Map<String, dynamic>)['coordinates']
                as List<dynamic>)
            .cast<num>();
    final street = [?p['street'], ?p['housenumber']].join(' ');
    final name = p['name'] as String?;
    return Place(
      name: name ?? street,
      position: LatLng(at[1].toDouble(), at[0].toDouble()),
      area: [
        if (name != null) street,
        ?p['city'],
        ?p['country'],
      ].where((a) => a != '' && a != name).join(', '),
      kind: name == null ? PlaceKind.address : PlaceKind.poi,
    );
  }

  /// Parses what Nominatim has at a point, on the same OSM data: a house by its
  /// address, another thing by its name.
  factory fromNominatim(Map<String, dynamic> json) {
    final a = (json['address'] as Map<String, dynamic>).cast<String, String>();
    final town = a['city'] ?? a['town'] ?? a['village'] ?? a['hamlet'];
    final number = a['house_number'];
    // Small villages have house numbers but no streets.
    final street = a['road'] ?? a['square'] ?? (number == null ? null : town);
    final address = [?street, ?number].join(' ');
    final called = json['name'] as String? ?? '';
    final name = [
      called,
      address,
      (json['display_name'] as String).split(',').first,
    ].firstWhere((n) => n.isNotEmpty);
    return Place(
      name: name,
      position: LatLng(
        double.parse(json['lat'] as String),
        double.parse(json['lon'] as String),
      ),
      area: [
        address,
        ?town,
        ?a['country'],
      ].where((a) => a != '' && a != name).join(', '),
      kind: called.isEmpty ? PlaceKind.address : PlaceKind.poi,
    );
  }

  factory fromJson(Map<String, dynamic> json) => Place(
    name: json['name'] as String,
    position: LatLng(
      (json['lat'] as num).toDouble(),
      (json['lon'] as num).toDouble(),
    ),
    area: json['area'] as String,
    kind: PlaceKind.values.byName(json['kind'] as String),
    tz: json['tz'] as String?,
  );

  final String name;
  final LatLng position;
  final String area;
  final PlaceKind kind;

  /// IANA zone of the place; null means the zone of the device.
  final String? tz;

  bool matches(String text) => '$name $area'.hasWords(text);

  Map<String, dynamic> toJson() => {
    'name': name,
    'lat': position.latitude,
    'lon': position.longitude,
    'area': area,
    'kind': kind.name,
    'tz': tz,
  };

  @override
  bool operator ==(Object other) =>
      other is Place && other.name == name && other.position == position;

  @override
  int get hashCode => Object.hash(name, position);
}

/// The letters of all alphabets like ours, by what people type for them.
/// `scripts/offline/build_places.py` has the same.
const _accents = {
  'a': 'àáâãäåāăąǎǟǡǻȁȃȧḁạảấầẩẫậắằẳẵặ',
  'ae': 'æ',
  'b': 'ḃḅḇ',
  'c': 'çćĉċčḉ',
  'd': 'ðđďḋḍḏḑḓ',
  'e': 'èéêëēĕėęěȅȇȩḕḗḙḛḝẹẻẽếềểễệ',
  'f': 'ḟ',
  'g': 'ĝğġģǧǵḡ',
  'h': 'ħĥȟḣḥḧḩḫẖ',
  'i': 'ıìíîïĩīĭįǐȉȋḭḯỉị',
  'j': 'ĵǰ',
  'k': 'ķǩḱḳḵ',
  'l': 'łĺļľḷḹḻḽ',
  'm': 'ḿṁṃ',
  'n': 'ñńņňǹṅṇṉṋ',
  'o': 'øòóôõöōŏőơǒǫǭȍȏȫȭȯȱṍṏṑṓọỏốồổỗộớờởỡợ',
  'oe': 'œ',
  'p': 'ṕṗ',
  'r': 'ŕŗřȑȓṙṛṝṟ',
  's': 'śŝşšșṡṣṥṧṩ',
  'ss': 'ß',
  't': 'ŧţťțṫṭṯṱẗ',
  'th': 'þ',
  'u': 'ùúûüũūŭůűųưǔǖǘǚǜȕȗṳṵṷṹṻụủứừửữự',
  'v': 'ṽṿ',
  'w': 'ŵẁẃẅẇẉẘ',
  'x': 'ẋẍ',
  'y': 'ýÿŷȳẏẙỳỵỷỹ',
  'z': 'źżžẑẓẕ',
};
final Map<int, String> _folds = {
  for (final MapEntry(key: plain, value: accented) in _accents.entries)
    for (final letter in accented.codeUnits) letter: plain,
  // Accents that follow their letter.
  for (var accent = 0x300; accent < 0x370; accent++) accent: '',
};
final _gaps = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

extension WordMatch on String {
  /// Whether every word of [text] is in this one.
  bool hasWords(String text) => words.haveAll(text.words);

  /// Whether this ends like an address: "Szeroka 18A".
  bool get hasHouseNumber => switch (words) {
    [_, ..., final last] => last.startsWith(_digit),
    _ => false,
  };

  /// The words of this in lower case, without accents.
  List<String> get words {
    final plain = StringBuffer();
    for (final unit in toLowerCase().codeUnits) {
      final other = _folds[unit];
      other == null ? plain.writeCharCode(unit) : plain.write(other);
    }
    return plain.toString().split(_gaps).where((w) => w.isNotEmpty).toList();
  }

  /// A pattern for this, one of the [words], in large and small letters with
  /// any accents: for servers that know neither.
  String get anyAccents => split('').map((letter) {
    final all = '$letter${_accents[letter] ?? ''}';
    return '[$all${all.toUpperCase()}]';
  }).join();
}

extension WordsMatch on List<String> {
  /// Whether all words of [asked] are here. The last one may still be half
  /// typed, unless it is a number: house 11 is not 117.
  bool haveAll(List<String> asked) {
    for (var i = 0; i < asked.length; i++) {
      final word = asked[i];
      if (contains(word)) continue;
      final typing = i == asked.length - 1 && !word.startsWith(_digit);
      if (!typing || !any((own) => own.startsWith(word))) return false;
    }
    return true;
  }
}

final _digit = RegExp(r'\d');
