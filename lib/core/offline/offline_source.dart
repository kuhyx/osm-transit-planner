import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/offline_places.dart';
import 'package:osm_transit_planner/core/offline/offline_trips.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:osm_transit_planner/core/zones.dart';

/// Answers from the downloaded files. Each answer reads them anew on a
/// background isolate: that takes a moment, and holds no memory in between.
class OfflineSource implements TripSource {
  new(this._downloads);

  final Downloads _downloads;

  /// The downloaded files; null while there is none.
  File? timetable() => _downloads.file(OfflinePart.timetable);
  File? places() => _downloads.file(OfflinePart.places);

  static Uint8List _unpacked(String path) =>
      Uint8List.fromList(gzip.decode(File(path).readAsBytesSync()));

  static Future<T> _ask<T>(File? file, T Function(Uint8List bytes) answer) {
    if (file == null) throw const ApiException('not downloaded');
    final path = file.path;
    return compute((_) {
      loadZones();
      return answer(_unpacked(path));
    }, null);
  }

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) => _ask(
    timetable(),
    (bytes) => planOffline(Timetable.parse(bytes), query, cursor: cursor),
  );

  /// Only on foot: there are no streets to drive along.
  @override
  Future<Map<TravelMode, Itinerary>> direct(
    LatLng from,
    LatLng to,
    Iterable<TravelMode> modes,
    DateTime time,
  ) async => {
    if (modes.contains(TravelMode.walk))
      TravelMode.walk: walkOffline(from, to, time),
  };

  @override
  Future<List<Place>> search(
    String text, {
    required String language,
    LatLng? near,
  }) => _ask(
    places(),
    (bytes) => OfflinePlaces.parse(bytes).search(text, near: near),
  );

  @override
  Future<Place?> reverse(LatLng position, {required String language}) =>
      _ask(places(), (bytes) => OfflinePlaces.parse(bytes).reverse(position));

  @override
  Future<List<Departure>> departures(StopCall stop, DateTime time) => _ask(
    timetable(),
    (bytes) => departuresOffline(Timetable.parse(bytes), stop, time),
  );
}

/// Asks [online]; when that fails or takes long, [offline].
class FailoverSource implements TripSource {
  new(this.online, this.offline, {this.patience = const Duration(seconds: 12)});

  final TripSource online;
  final OfflineSource offline;

  /// How long to wait for the network when there is another answer.
  final Duration patience;

  Future<T> _either<T>(
    File? Function() file,
    Future<T> Function(TripSource source) ask,
  ) async {
    if (file() == null) return await ask(online);
    try {
      return await ask(
        online,
      ).timeout(patience, onTimeout: () => throw const ApiException('timeout'));
    } on ApiException {
      try {
        return await ask(offline);
      } on ApiException {
        // Offline has no answer either: the network's reason says more.
      }
      rethrow;
    }
  }

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) =>
      cursor != null && cursor.startsWith(offlineCursor)
      ? offline.plan(query, cursor: cursor)
      : _either(
          cursor == null ? offline.timetable : () => null,
          (source) => source.plan(query, cursor: cursor),
        );

  @override
  Future<Map<TravelMode, Itinerary>> direct(
    LatLng from,
    LatLng to,
    Iterable<TravelMode> modes,
    DateTime time,
  ) => _either(
    offline.timetable,
    (source) => source.direct(from, to, modes, time),
  );

  @override
  Future<List<Place>> search(
    String text, {
    required String language,
    LatLng? near,
  }) => _either(
    offline.places,
    (source) => source.search(text, language: language, near: near),
  );

  @override
  Future<Place?> reverse(LatLng position, {required String language}) =>
      _either(
        offline.places,
        (source) => source.reverse(position, language: language),
      );

  @override
  Future<List<Departure>> departures(StopCall stop, DateTime time) =>
      _either(offline.timetable, (source) => source.departures(stop, time));
}
