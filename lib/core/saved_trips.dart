import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A trip in stages, kept for later.
@immutable
class SavedTrip {
  const new({required this.id, required this.journey});

  factory fromJson(Map<String, dynamic> json) => SavedTrip(
    id: json['id'] as int,
    journey: Journey([
      for (final stage in json['stages'] as List<dynamic>)
        Stage.fromJson(stage as Map<String, dynamic>),
    ]),
  );

  final int id;
  final Journey journey;

  Map<String, dynamic> toJson() => {'id': id, 'stages': journey.stages};

  /// Whether [other] is this trip, with nothing changed.
  bool isLike(Journey other) =>
      jsonEncode(journey.stages) == jsonEncode(other.stages);
}

/// The trips the user keeps, the newest first, on the device only.
class SavedTrips extends ChangeNotifier {
  new(this._prefs)
    : _trips = [
        for (final json
            in jsonDecode(_prefs.getString(_key) ?? '[]') as List<dynamic>)
          SavedTrip.fromJson(json as Map<String, dynamic>),
      ];

  static const _key = 'trips';

  final SharedPreferences _prefs;
  List<SavedTrip> _trips;

  List<SavedTrip> get all => _trips;

  SavedTrip? find(int? id) => _trips.where((t) => t.id == id).firstOrNull;

  /// Keeps [journey] in place of trip [id], or as a new one. Returns its id.
  Future<int> put(Journey journey, {int? id}) async {
    final known = find(id) != null;
    final trip = SavedTrip(
      id: known ? id! : _trips.fold(0, (m, t) => t.id > m ? t.id : m) + 1,
      journey: journey,
    );
    await restore([
      if (!known) trip,
      for (final t in _trips)
        if (t.id == trip.id) trip else t,
    ]);
    return trip.id;
  }

  Future<void> remove(SavedTrip trip) =>
      restore([..._trips.where((t) => t.id != trip.id)]);

  /// Undoes changes: [trips] is what there was before them.
  Future<void> restore(List<SavedTrip> trips) async {
    _trips = trips;
    notifyListeners();
    await _prefs.setString(_key, jsonEncode(trips));
  }
}
