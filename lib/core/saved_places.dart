import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/takeout.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's lists of places, from Google Maps or made here, kept on the
/// device only.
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

  /// How far off that of a house can be.
  static const maxHouseErrorKm = 0.1;

  static const Map<String, Favourite> _homeAndWork = {
    'home': Favourite.home,
    'dom': Favourite.home,
    'work': Favourite.work,
    'praca': Favourite.work,
  };

  final SharedPreferences _prefs;
  List<SavedList> _lists;

  List<SavedList> get lists => _lists;

  /// Adds the lists of a Takeout file, replacing those imported before. What
  /// the user has put in them here stays.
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
        final now = merged[i];
        merged[i] = now
            .copyWith(places: list.places, emoji: now.emoji ?? list.emoji)
            .adding(now.places.where((p) => p.own));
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
      _save(_changed(list, (l) => l.copyWith(emoji: emoji, hidden: hidden)));

  Future<void> remove(SavedList list) =>
      _save([..._lists.where((l) => !l.isSame(list))]);

  /// Undoes changes: [lists] is what there was before them.
  Future<void> restore(List<SavedList> lists) => _save(lists);

  bool has(SavedPlace place) => _lists.any((l) => l.has(place));

  /// Puts [place] in [list], which may be a new one.
  Future<void> addPlace(SavedList list, SavedPlace place) =>
      _save(_adding(_lists, list, place));

  Future<void> removePlace(SavedList list, SavedPlace place) =>
      _save(_changed(list, (l) => l.without(place)));

  Future<void> movePlace(
    SavedPlace place, {
    required SavedList from,
    required SavedList to,
  }) => _save(_adding(_changed(from, (l) => l.without(place)), to, place));

  /// Moves [place] to where OpenStreetMap has it, when its position is only
  /// roughly known. A name found twice around there (a chain of shops) says
  /// nothing.
  ///
  /// Google knows a house well, so another position than that is not believed.
  /// Older versions did, and kept what they got as exact: for a house from
  /// Google that is looked up again.
  Future<SavedPlace> settle(
    SavedList list,
    SavedPlace place,
    TripSource api, {
    required String language,
  }) async {
    final house = place.id != null && place.name.hasHouseNumber;
    if ((place.exact && !house) || place.name.isEmpty) return place;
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
    final Place match;
    final houses = matches.where((p) => p.kind == PlaceKind.address);
    if (house && houses.isNotEmpty) {
      double off(Place p) => distanceKm(p.position, place.position);
      match = houses.reduce((a, b) => off(b) < off(a) ? b : a);
      if (place.exact == off(match) < maxHouseErrorKm) return place;
    } else {
      if (place.exact || matches.length != 1) return place;
      match = matches.single;
    }
    final settled = place.movedTo(match.position);
    await _save(
      _changed(
        list,
        (l) => l.copyWith(
          places: [...l.places.map((p) => p.isSame(place) ? settled : p)],
        ),
      ),
    );
    return settled;
  }

  /// The lists with [change] made to [list] as it is now, which may be newer
  /// than the caller's.
  List<SavedList> _changed(
    SavedList list,
    SavedList Function(SavedList now) change,
  ) => [..._lists.map((l) => l.isSame(list) ? change(l) : l)];

  static List<SavedList> _adding(
    List<SavedList> lists,
    SavedList list,
    SavedPlace place,
  ) => [
    for (final l in lists.any(list.isSame) ? lists : [...lists, list])
      if (l.isSame(list)) l.adding([place.asOwn]) else l,
  ];

  Future<void> _save(List<SavedList> lists) async {
    _lists = lists;
    notifyListeners();
    await _prefs.setString(_key, jsonEncode(lists));
  }
}
