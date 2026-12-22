import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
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

  Future<List<Place>> search(
    String text, {
    required String language,
    LatLng? near,
  }) async {
    final json = await _get('v1/geocode', {
      'text': text,
      'language': language,
      if (near != null) ...{'place': _coordinates(near), 'placeBias': '2'},
    });
    // Large stations come back once per platform; one row each is enough.
    final seen = <String>{};
    return [
      for (final match in json! as List<dynamic>)
        if (Place.fromGeocode(match as Map<String, dynamic>) case final place
            when seen.add('${place.name}|${place.area}|${place.kind}'))
          place,
    ];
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

  Future<Object?> _get(String path, Map<String, String> query) async {
    final uri = Uri.https('api.transitous.org', '/api/$path', query);
    try {
      final response = await _http
          .get(uri, headers: {if (sendUserAgent) 'User-Agent': appUserAgent})
          .timeout(_timeout);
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
