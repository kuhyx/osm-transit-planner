import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

enum PlaceKind { address, stop, poi, myLocation, pin }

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
