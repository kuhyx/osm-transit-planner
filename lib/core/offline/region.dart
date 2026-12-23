import 'package:latlong2/latlong.dart';

/// What can be used without the internet, the smallest first.
enum OfflinePart { timetable, places, map }

class PartInfo {
  const new({
    required this.file,
    required this.size,
    required this.date,
    this.release = '',
    this.until,
  });

  factory fromJson(Map<String, dynamic> json) => PartInfo(
    file: json['file'] as String,
    size: json['size'] as int,
    date: DateTime.parse(json['date'] as String),
    release: json['release'] as String? ?? '',
    until: switch (json['until']) {
      final String day => DateTime.parse(day),
      _ => null,
    },
  );

  final String file;
  final int size;
  final DateTime date;

  /// Where on GitHub it is. Not known of files from before there were several.
  final String release;

  /// The last day a timetable knows.
  final DateTime? until;

  Map<String, Object> toJson() => {
    'file': file,
    'size': size,
    'date': date.toIso8601String(),
    'release': release,
    'until': ?until?.toIso8601String(),
  };
}

typedef Parts = Map<OfflinePart, PartInfo>;

/// What there is to download for a part of the world: a region, or a country
/// with what its regions share.
class Region {
  const new({
    required this.id,
    required this.names,
    required this.box,
    required this.parts,
    this.country,
    this.within,
    this.continent,
    this.single = false,
  });

  factory fromJson(Map<String, dynamic> json) => Region(
    id: json['id'] as String,
    names: (json['name'] as Map<String, dynamic>).cast(),
    box: (json['box'] as List<dynamic>).cast<num>(),
    country: json['country'] as String?,
    within: json['within'] as String?,
    continent: json['continent'] as String?,
    single: json['single'] as bool? ?? false,
    parts: partsOf(json['parts'] as Map<String, dynamic>),
  );

  final String id;

  /// By language.
  final Map<String, String> names;

  String nameIn(String language) => names[language] ?? names.values.first;

  /// West, south, east, north.
  final List<num> box;
  final Parts parts;

  /// The country it is in; null for a country.
  final String? country;

  /// The continent of a country.
  final String? continent;

  /// A country that is one region.
  final bool single;

  /// A country with only what its regions share.
  bool get shared => country == null && !single;

  /// The bigger region that has all of this one.
  final String? within;

  static Parts partsOf(Map<String, dynamic> json) => {
    for (final part in OfflinePart.values)
      if (json[part.name] case final Map<String, dynamic> info)
        part: PartInfo.fromJson(info),
  };

  static int sizeOf(Iterable<PartInfo> parts) =>
      parts.fold(0, (sum, part) => sum + part.size);

  Region having(Parts parts) => Region(
    id: id,
    names: names,
    box: box,
    parts: parts,
    country: country,
    within: within,
    continent: continent,
    single: single,
  );

  /// Whether [at] is in the region or a few kilometres from it.
  bool reaches(LatLng at) =>
      at.longitude > box[0] - _margin &&
      at.latitude > box[1] - _margin &&
      at.longitude < box[2] + _margin &&
      at.latitude < box[3] + _margin;

  static const _margin = 0.05;

  Map<String, Object> toJson() => {
    'id': id,
    'name': names,
    'box': box,
    'country': ?country,
    'within': ?within,
    'continent': ?continent,
    if (single) 'single': single,
    'parts': {
      for (final MapEntry(key: part, value: info) in parts.entries)
        part.name: info.toJson(),
    },
  };
}
