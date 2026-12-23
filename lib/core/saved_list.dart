import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:latlong2/latlong.dart';

/// How a list looks until the user picks an emoji for it.
enum SavedStyle {
  favourites([
    'favorites',
    'favourites',
    'favorite places',
    'favourite places',
    'ulubione',
    'ulubione miejsca',
  ]),
  wantToGo(['want to go', 'do odwiedzenia', 'chcę odwiedzić']),
  starred(['starred places', 'oznaczone gwiazdką', 'miejsca z gwiazdką']),
  labelled(['labeled places', 'labelled places', 'miejsca z etykietami']),
  other([]);

  new(this.names);

  /// What Google calls the list.
  final List<String> names;

  static SavedStyle of(String name) => values.firstWhere(
    (s) => s.names.contains(name.toLowerCase()),
    orElse: () => other,
  );
}

@immutable
class SavedPlace {
  const new({
    required this.name,
    required this.position,
    this.note = '',
    this.exact = true,
    this.id,
  });

  factory fromJson(Map<String, dynamic> json) => SavedPlace(
    name: json['name'] as String,
    note: json['note'] as String,
    position: LatLng(
      (json['lat'] as num).toDouble(),
      (json['lon'] as num).toDouble(),
    ),
    exact: json['exact'] as bool,
    id: json['id'] as String?,
  );

  final String name;
  final String note;
  final LatLng position;

  /// Off when the position is only known from a Google place id: right for a
  /// shop, but up to a few km off for something large.
  final bool exact;

  /// What Google calls the place, to know it again in a new export.
  final String? id;

  SavedPlace movedTo(LatLng position) =>
      SavedPlace(name: name, note: note, position: position, id: id);

  Map<String, dynamic> toJson() => {
    'name': name,
    'note': note,
    'lat': position.latitude,
    'lon': position.longitude,
    'exact': exact,
    'id': id,
  };
}

/// A list of places, as in Google Maps.
@immutable
class SavedList {
  new({
    required this.name,
    required this.places,
    SavedStyle? style,
    this.emoji,
    this.hidden = false,
  }) : style = style ?? SavedStyle.of(name);

  factory fromJson(Map<String, dynamic> json) => SavedList(
    name: json['name'] as String,
    style: SavedStyle.values.byName(json['style'] as String),
    emoji: json['emoji'] as String?,
    hidden: json['hidden'] as bool,
    places: [
      for (final place in json['places'] as List<dynamic>)
        SavedPlace.fromJson(place as Map<String, dynamic>),
    ],
  );

  /// Empty for starred and labelled places, which have no name of their own.
  final String name;
  final SavedStyle style;

  /// Picked by the user, or imported.
  final String? emoji;
  final bool hidden;
  final List<SavedPlace> places;

  /// The emoji on the map; null for the icon of the [style].
  String? get icon {
    if (emoji != null || name.isEmpty) return emoji;
    final first = name.characters.first;
    final code = first.runes.first;
    return _symbols.any((r) => code >= r.$1 && code <= r.$2) ? first : null;
  }

  /// Where Unicode keeps emoji.
  static const _symbols = [
    (0x2300, 0x27bf),
    (0x2b00, 0x2bff),
    (0x1f000, 0x1faff),
  ];

  bool isSame(SavedList other) => name == other.name && style == other.style;

  SavedList copyWith({List<SavedPlace>? places, String? emoji, bool? hidden}) =>
      SavedList(
        name: name,
        style: style,
        places: places ?? this.places,
        emoji: emoji ?? this.emoji,
        hidden: hidden ?? this.hidden,
      );

  Map<String, dynamic> toJson() => {
    'name': name,
    'style': style.name,
    'emoji': emoji,
    'hidden': hidden,
    'places': places,
  };
}
