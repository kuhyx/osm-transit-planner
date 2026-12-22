import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';

/// Sent with every request: Transitous and OSM both ask apps to say who they
/// are and how to reach the author.
const appUserAgent = 'osm-transit-planner/0.1.0 (+https://github.com/kuhyx)';

class ApiException implements Exception {
  const new(this.message);

  final String message;

  @override
  String toString() => message;
}

class PlanQuery {
  const new({
    required this.from,
    required this.to,
    required this.time,
    this.arriveBy = false,
    this.vehicles = const {...Vehicle.values},
    this.wheelchair = false,
  });

  final LatLng from;
  final LatLng to;
  final DateTime time;
  final bool arriveBy;
  final Set<Vehicle> vehicles;
  final bool wheelchair;
}

/// Client of the Transitous API (MOTIS): timetables, live times, geocoding and
/// street routing, all built on OSM and open timetable data.
class Transitous {
  new(this._http, {this.sendUserAgent = true});

  static const _timeout = Duration(seconds: 40);
  static const _photonTimeout = Duration(seconds: 5);
  static const _samePlaceKm = 0.1;

  final http.Client _http;

  /// Off in browsers, which identify the app by `Referer`.
  final bool sendUserAgent;

  Future<PlanPage> plan(PlanQuery query, {String? cursor}) async {
    final all = query.vehicles.length == Vehicle.values.length;
    final json = await _get('v5/plan', {
      'fromPlace': _coordinates(query.from),
      'toPlace': _coordinates(query.to),
      'time': _instant(query.time),
      'arriveBy': '${query.arriveBy}',
      'numItineraries': '6',
      if (!all)
        'transitModes': query.vehicles.expand((v) => v.apiModes).join(','),
      if (query.wheelchair) 'pedestrianProfile': 'WHEELCHAIR',
      'pageCursor': ?cursor,
    });
    return PlanPage.fromJson(json! as Map<String, dynamic>);
  }

  /// Door-to-door trips without public transport, for the [modes] asked for.
  Future<Map<TravelMode, Itinerary>> direct(
    LatLng from,
    LatLng to,
    Iterable<TravelMode> modes,
    DateTime time,
  ) async {
    final json = await _get('v5/plan', {
      'fromPlace': _coordinates(from),
      'toPlace': _coordinates(to),
      'time': _instant(time),
      'transitModes': '',
      'directModes': modes.map((m) => m.apiMode).join(','),
      'maxDirectTime': '86400',
    });
    final trips = ((json! as Map<String, dynamic>)['direct'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(Itinerary.fromJson);
    return {
      for (final mode in modes)
        for (final trip in trips)
          if (trip.legs.any((l) => l.mode == mode.apiMode) &&
              trip.legs.every((l) => {mode.apiMode, 'WALK'}.contains(l.mode)))
            mode: trip,
    };
  }

  /// Places called [text], those [near] first where names are alike.
  Future<List<Place>> search(
    String text, {
    required String language,
    LatLng? near,
  }) async {
    final json = await _get('v1/geocode', {
      'text': text,
      'language': language,
      // Weak enough to still find a city far away by its name.
      if (near != null) ...{'place': _coordinates(near), 'placeBias': '5'},
    });
    // Large stations come back once per platform; one row each is enough.
    final seen = <String>{};
    final found = [
      for (final match in json! as List<dynamic>)
        if (Place.fromGeocode(match as Map<String, dynamic>) case final place
            when seen.add('${place.name}|${place.area}|${place.kind}'))
          place,
    ];
    final hasNumber = text.contains(RegExp(r'\d'));
    if (hasNumber || !found.any((p) => p.matches(text))) {
      for (final place in await _photon(text, language, near)) {
        final known = found.any(
          (p) =>
              p.name == place.name &&
              distanceKm(p.position, place.position) < _samePlaceKm,
        );
        if (!known) found.add(place);
      }
    }
    final exact = found.where((p) => p.matches(text)).toList();
    final addresses = [
      if (hasNumber) ...exact.where((p) => p.kind == PlaceKind.address),
    ];
    if (near != null) {
      addresses.sort(
        (a, b) => distanceKm(
          near,
          a.position,
        ).compareTo(distanceKm(near, b.position)),
      );
    }
    return {...addresses, ...exact, ...found}.toList();
  }

  /// Knows addresses Transitous misses. Only an extra, so it never fails.
  Future<List<Place>> _photon(
    String text,
    String language,
    LatLng? near,
  ) async {
    try {
      final json = await _fetch(
        Uri.https('photon.komoot.io', '/api', {
          'q': text,
          'limit': '10',
          // It has no Polish; the default is each place's local name.
          'lang': language == 'pl' ? 'default' : language,
          if (near != null) ...{
            'lat': '${near.latitude}',
            'lon': '${near.longitude}',
          },
        }),
        _photonTimeout,
      );
      return ((json! as Map<String, dynamic>)['features'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(Place.fromPhoton)
          .where((p) => p.name.isNotEmpty)
          .toList();
    } on ApiException {
      return const [];
    }
  }

  Future<Place?> reverse(LatLng position, {required String language}) async {
    final json = await _get('v1/reverse-geocode', {
      'place': _coordinates(position),
      'language': language,
    });
    final matches = (json! as List<dynamic>).cast<Map<String, dynamic>>();
    return matches.isEmpty ? null : Place.fromGeocode(matches.first);
  }

  Future<List<Departure>> departures(
    String stopId,
    DateTime time, {
    int count = 40,
  }) async {
    final json = await _get('v5/stoptimes', {
      'stopId': stopId,
      'time': _instant(time),
      'n': '$count',
    });
    return ((json! as Map<String, dynamic>)['stopTimes'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .map(Departure.fromJson)
        .nonNulls
        .toList();
  }

  /// Whole seconds: the server reads microseconds (Android has them, browsers
  /// do not) as some other day, without an error.
  static String _instant(DateTime time) =>
      '${time.toUtc().toIso8601String().split('.').first}Z';

  static String _coordinates(LatLng p) => '${p.latitude},${p.longitude}';

  Future<Object?> _get(String path, Map<String, String> query) =>
      _fetch(Uri.https('api.transitous.org', '/api/$path', query), _timeout);

  Future<Object?> _fetch(Uri uri, Duration timeout) async {
    try {
      final response = await _http
          .get(uri, headers: {if (sendUserAgent) 'User-Agent': appUserAgent})
          .timeout(timeout);
      if (response.statusCode != 200) {
        throw ApiException('HTTP ${response.statusCode}');
      }
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on http.ClientException catch (e) {
      throw ApiException(e.message);
    } on TimeoutException {
      throw const ApiException('timeout');
    }
  }
}
