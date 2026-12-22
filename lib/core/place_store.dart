import 'dart:convert';

import 'package:osm_transit_planner/core/place.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Favourite { home, work }

/// Home, work and recent searches, kept on the device only.
class PlaceStore {
  new(this._prefs);

  static const _recentKey = 'recent';
  static const _maxRecent = 8;

  final SharedPreferences _prefs;

  Place? favourite(Favourite which) => switch (_prefs.getString(which.name)) {
    null => null,
    final json => Place.fromJson(jsonDecode(json) as Map<String, dynamic>),
  };

  Future<void> setFavourite(Favourite which, Place place) =>
      _prefs.setString(which.name, jsonEncode(place.toJson()));

  List<Place> get recent => [
    for (final json in _prefs.getStringList(_recentKey) ?? const <String>[])
      Place.fromJson(jsonDecode(json) as Map<String, dynamic>),
  ];

  Future<void> addRecent(Place place) => _prefs.setStringList(_recentKey, [
    for (final p in {place, ...recent}.take(_maxRecent)) jsonEncode(p.toJson()),
  ]);
}
