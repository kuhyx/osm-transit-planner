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

  /// The downloaded timetables: all, or those for trips between [places].
  List<File> timetables([List<LatLng>? places]) =>
      _downloads.files(OfflinePart.timetable, places);
  List<File> places([List<LatLng>? at]) =>
      _downloads.files(OfflinePart.places, at);

  static Uint8List _unpacked(String path) =>
      Uint8List.fromList(gzip.decode(File(path).readAsBytesSync()));

  static Future<T> _table<T>(
    List<File> files,
    T Function(Timetable table) answer,
  ) {
    if (files.isEmpty) throw const ApiException('not downloaded');
    final paths = [for (final file in files) file.path];
    return compute((_) {
      loadZones();
      return answer(Timetable.parse(paths.map(_unpacked).toList()));
    }, null);
  }

  /// Asks every file on an isolate of its own.
  static Future<List<T>> _index<T>(
    List<File> files,
    T Function(OfflinePlaces places) answer,
  ) => Future.wait([
    for (final file in files)
      if (file.path case final path)
        compute((_) {
          final access = File(path).openSync();
          try {
            return answer(
              OfflinePlaces.open((offset, length) {
                access.setPositionSync(offset);
                return access.readSync(length);
              }, unpack: gzip.decode),
            );
          } finally {
            access.closeSync();
          }
        }, null),
  ]);

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) => _table(
    timetables([query.from, query.to]),
    (table) => planOffline(table, query, cursor: cursor),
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
  }) async => OfflinePlaces.best(
    await _index(places(), (index) => index.search(text, near: near)),
  );

  @override
  Future<Place?> reverse(LatLng position, {required String language}) async =>
      OfflinePlaces.best([
        for (final found in await _index(
          places([position]),
          (index) => index.reverse(position),
        ))
          [?found],
      ]).firstOrNull;

  @override
  Future<List<Departure>> departures(StopCall stop, DateTime time) => _table(
    timetables([stop.position]),
    (table) => departuresOffline(table, stop, time),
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
    List<File> Function() files,
    Future<T> Function(TripSource source) ask,
  ) async {
    if (files().isEmpty) return await ask(online);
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
          cursor == null ? offline.timetables : () => const [],
          (source) => source.plan(query, cursor: cursor),
        );

  @override
  Future<Map<TravelMode, Itinerary>> direct(
    LatLng from,
    LatLng to,
    Iterable<TravelMode> modes,
    DateTime time,
  ) => _either(
    offline.timetables,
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
      _either(offline.timetables, (source) => source.departures(stop, time));
}
