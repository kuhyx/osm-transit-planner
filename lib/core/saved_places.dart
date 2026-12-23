import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/takeout.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's lists of places from Google Maps, kept on the device only.
class SavedPlaces extends ChangeNotifier {
  new(this._prefs)
    : _lists = [
        for (final json
            in jsonDecode(_prefs.getString(_key) ?? '[]') as List<dynamic>)
          SavedList.fromJson(json as Map<String, dynamic>),
      ];

  static const _key = 'saved';

  /// How far off an inexact position can be.
  static const _maxErrorKm = 3;

  static const Map<String, Favourite> _homeAndWork = {
    'home': Favourite.home,
    'dom': Favourite.home,
    'work': Favourite.work,
    'praca': Favourite.work,
  };

  final SharedPreferences _prefs;
  List<SavedList> _lists;

  List<SavedList> get lists => _lists;

  /// Adds the lists of a Takeout file, replacing those imported before.
  /// Returns the number of places in it; 0 when there is nothing to import.
  Future<int> import(String fileName, Uint8List bytes) async {
    final List<SavedList> found;
    try {
      found = readTakeout(
        fileName,
        bytes,
        known: {
          for (final list in _lists)
            for (final place in list.places)
              if (place.exact) ?place.id: place.position,
        },
      );
    } on Exception {
      // Not a ZIP file, or a damaged one.
      return 0;
    }
    if (found.isEmpty) return 0;
    final merged = _lists.toList();
    for (final list in found) {
      final i = merged.indexWhere(list.isSame);
      if (list.style == SavedStyle.labelled) {
        await _adoptHome(list.places, i < 0 ? const [] : merged[i].places);
      }
      if (i < 0) {
        merged.add(list);
      } else {
        merged[i] = merged[i].copyWith(
          places: list.places,
          emoji: merged[i].emoji ?? list.emoji,
        );
      }
    }
    await _save(merged);
    return found.fold<int>(0, (sum, l) => sum + l.places.length);
  }

  /// Home and work of Google Maps, unless the user has set them here: those
  /// adopted from the labels [before] this import follow Google.
  Future<void> _adoptHome(
    List<SavedPlace> places,
    List<SavedPlace> before,
  ) async {
    final store = PlaceStore(_prefs);
    final adopted = {
      for (final p in before) (_homeAndWork[p.name.toLowerCase()], p.position),
    };
    for (final place in places) {
      final which = _homeAndWork[place.name.toLowerCase()];
      if (which == null) continue;
      final now = store.favourite(which);
      if (now != null && !adopted.contains((which, now.position))) continue;
      await store.setFavourite(
        which,
        Place(
          name: place.note.isEmpty ? place.name : place.note,
          position: place.position,
          kind: PlaceKind.address,
        ),
      );
    }
  }

  Future<void> change(SavedList list, {String? emoji, bool? hidden}) =>
      _replace(list, list.copyWith(emoji: emoji, hidden: hidden));

  Future<void> remove(SavedList list) =>
      _save([..._lists.where((l) => !l.isSame(list))]);

  /// Moves [place] to where OpenStreetMap has it, when its position is only
  /// roughly known. A name found twice around there (a chain of shops) says
  /// nothing.
  Future<SavedPlace> settle(
    SavedList list,
    SavedPlace place,
    TripSource api, {
    required String language,
  }) async {
    if (place.exact || place.name.isEmpty) return place;
    final List<Place> found;
    try {
      found = await api.search(
        place.name,
        language: language,
        near: place.position,
      );
    } on ApiException {
      return place;
    }
    final matches = found.where(
      (p) =>
          p.name.hasWords(place.name) &&
          place.name.hasWords(p.name) &&
          distanceKm(p.position, place.position) < _maxErrorKm,
    );
    if (matches.length != 1) return place;
    final settled = place.movedTo(matches.single.position);
    await _replace(
      list,
      list.copyWith(
        places: [...list.places.map((p) => p == place ? settled : p)],
      ),
    );
    return settled;
  }

  Future<void> _replace(SavedList old, SavedList list) =>
      _save([..._lists.map((l) => l.isSame(old) ? list : l)]);

  Future<void> _save(List<SavedList> lists) async {
    _lists = lists;
    notifyListeners();
    await _prefs.setString(_key, jsonEncode(lists));
  }
}
