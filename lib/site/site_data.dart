import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
import 'package:osm_transit_planner/core/offline/offline_places.dart';
import 'package:osm_transit_planner/core/offline/offline_trips.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:osm_transit_planner/core/zones.dart';

/// Whether this is the build for the public web page: bundled Warsaw data, no
/// requests to other hosts.
const siteApp = bool.fromEnvironment('SITE_APP');

/// The west, south, east and north ends of the bundled map; the same box as in
/// `scripts/site_data.py`.
const ({double east, double north, double south, double west}) siteBox = (
  west: 20.85,
  south: 52.13,
  east: 21.15,
  north: 52.33,
);

bool inSiteBox(LatLng p) =>
    p.latitude >= siteBox.south &&
    p.latitude <= siteBox.north &&
    p.longitude >= siteBox.west &&
    p.longitude <= siteBox.east;

/// Gets a file of the page's `data` folder.
typedef Fetch = Future<Uint8List> Function(String file);

Uint8List gunzip(List<int> bytes) =>
    Uint8List.fromList(const GZipDecoder().decodeBytes(bytes));

/// Answers from the files that come with the page, read once when first
/// needed.
class SiteData implements TripSource {
  new(this._fetch);

  final Fetch _fetch;

  /// The map; null until it has arrived.
  final ValueNotifier<PmTiles?> map = ValueNotifier(null);

  /// The day the timetables were taken from their publishers.
  final ValueNotifier<DateTime?> date = ValueNotifier(null);

  Future<Timetable>? _timetable;
  Future<OfflinePlaces>? _places;

  /// Fetches the date and the map. A failure leaves the plain background; the
  /// next visit tries again.
  Future<void> start() async {
    try {
      final manifest = jsonDecode(
        utf8.decode(await _fetch('manifest.json')),
      ) as Map<String, dynamic>;
      final timetable = manifest['timetable'] as Map<String, dynamic>;
      date.value = DateTime.parse(timetable['date'] as String);
      map.value = PmTiles.bytes(await _fetch('map.pmtiles'), gunzip: gunzip);
    } on Exception catch (e) {
      debugPrint('site data: $e');
    }
  }

  Future<T> _load<T>(
    List<String> files,
    T Function(List<Uint8List> files) parse,
  ) async {
    try {
      final all = await Future.wait(files.map(_fetch));
      loadZones();
      return parse(all);
    } on Exception catch (e) {
      throw ApiException('$e');
    }
  }

  /// The city and the trains. A failed load is forgotten, so that the next
  /// question tries again.
  Future<Timetable> _table() => _timetable ??=
      _load(
        const ['timetable.bin.gz', 'trains.bin.gz'],
        (all) => Timetable.parse([
          for (final file in all) Uint8List.fromList(gunzip(file)),
        ])..repeats = true,
      ).onError<ApiException>((e, _) {
        _timetable = null;
        throw e;
      });

  Future<OfflinePlaces> _index() => _places ??=
      _load(
        const ['warsaw.places'],
        (all) => OfflinePlaces.open(partsOf(all.single), unpack: gunzip),
      ).onError<ApiException>((e, _) {
        _places = null;
        throw e;
      });

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) async =>
      planOffline(await _table(), query, cursor: cursor);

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
  }) async => OfflinePlaces.best([(await _index()).search(text, near: near)]);

  @override
  Future<Place?> reverse(LatLng position, {required String language}) async =>
      OfflinePlaces.best([
        [?(await _index()).reverse(position)],
      ]).firstOrNull;

  @override
  Future<List<Departure>> departures(StopCall stop, DateTime time) async =>
      departuresOffline(await _table(), stop, time);
}
