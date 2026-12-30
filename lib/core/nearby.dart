import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/opening_hours.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_type.dart';
import 'package:osm_transit_planner/core/reviews.dart';
import 'package:osm_transit_planner/core/transitous.dart';

/// What to look for: a kind of place, which `text` is the name of, or else
/// whatever is called `text`.
typedef Wanted = ({PlaceType? type, String text});

/// A place with what OpenStreetMap says about it.
@immutable
class Spot {
  const new(this.place, {this.id = '', this.tags = const {}});

  /// Parses one thing of Overpass; [unnamed] is for one without a name.
  factory fromOverpass(Map<String, dynamic> json, {required String unnamed}) {
    final tags = (json['tags'] as Map<String, dynamic>).cast<String, String>();
    // Ways and relations have their middle.
    final at = json['center'] as Map<String, dynamic>? ?? json;
    final street = [
      ?tags['addr:street'] ?? tags['addr:place'],
      ?tags['addr:housenumber'],
    ].join(' ');
    return Spot(
      Place(
        name: tags['name'] ?? tags['brand'] ?? tags['operator'] ?? unnamed,
        position: LatLng(
          (at['lat'] as num).toDouble(),
          (at['lon'] as num).toDouble(),
        ),
        area: [
          street,
          ?tags['addr:city'],
        ].where((a) => a.isNotEmpty).join(', '),
        kind: PlaceKind.poi,
      ),
      id: '${json['type']}/${json['id']}',
      tags: tags,
    );
  }

  final Place place;

  /// `node/123`; empty when it is not known.
  final String id;
  final Map<String, String> tags;

  PlaceType? get type => PlaceType.of(tags);
  String? get hours => tags['opening_hours'];
  String? get phone => tags['phone'] ?? tags['contact:phone'];

  /// Many leave out the `https://`.
  Uri? get website {
    final text = tags['website'] ?? tags['contact:website'];
    if (text == null) return null;
    return Uri.tryParse(text.contains('://') ? text : 'https://$text');
  }

  /// Whether it is open at [wall], the clock time there; null when that is not
  /// known.
  bool? isOpen(DateTime wall) =>
      OpeningHours.tryParse(hours ?? '-')?.isOpen(wall);
}

/// Finds places around a point through Overpass, which reads OpenStreetMap. It
/// needs no key; fair use is up to 10 000 questions a day, so ask only when the
/// user does, not at each letter.
class Nearby {
  new(this._http, {this.sendUserAgent = true});

  static const _timeout = Duration(seconds: 12);
  static const _hosts = ['overpass-api.de', 'z.overpass-api.de'];
  static const _names =
      'name|brand|operator|alt_name|short_name|name:pl|name:en|cuisine';
  static const _kinds =
      'amenity|shop|leisure|tourism|office|healthcare|craft|historic|railway';

  /// Looks this many metres around, and further while there are few places.
  static const _reach = [1000, 5000, 25000];
  static const _few = 10;
  static const _most = 50;

  final http.Client _http;

  /// Off in browsers, which identify the app by `Referer`.
  final bool sendUserAgent;

  /// The places next to [center], the nearest first.
  Future<List<Spot>> find(Wanted wanted, LatLng center) async {
    final question = _question(wanted, center);
    final json = await _ask(
      _hosts.first,
      question,
    ).onError<ApiException>((_, _) => _ask(_hosts.last, question));
    final found = [
      for (final thing in json.cast<Map<String, dynamic>>())
        Spot.fromOverpass(thing, unnamed: wanted.text),
    ];
    return nearest(found, center).take(_most).toList();
  }

  static List<Spot> nearest(List<Spot> spots, LatLng center) {
    double away(Spot spot) => distanceKm(center, spot.place.position);
    return spots..sort((a, b) => away(a).compareTo(away(b)));
  }

  static String _question(Wanted wanted, LatLng center) {
    final filter = switch (wanted.type) {
      final type? =>
        '["${type.key}"~"^(${type.kinds})\$"]'
            r'["access"!~"^(private|no)$"]',
      null => [
        // Only where a word starts: Jarząbka is no Żabka.
        for (final word in wanted.text.words)
          '[~"^($_names)\$"~"(^|[^[:alnum:]])${word.anyAccents}"]',
        '[~"^($_kinds)\$"~"."]',
      ].join(),
    };
    String within(int metres) =>
        'nwr(around:$metres,${center.latitude},${center.longitude})$filter'
        '->.a;';
    return [
      '[out:json][timeout:10];',
      within(_reach.first),
      for (final metres in _reach.skip(1))
        'if(a.count(nwr)<$_few){${within(metres)}}',
      '.a out center tags;',
    ].join();
  }

  Future<List<dynamic>> _ask(String host, String question) async {
    try {
      final response = await _http
          .post(
            Uri.https(host, '/api/interpreter'),
            headers: {if (sendUserAgent) 'User-Agent': appUserAgent},
            body: {'data': question},
          )
          .timeout(_timeout);
      if (response.statusCode != 200) {
        throw ApiException('HTTP ${response.statusCode}');
      }
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      // It gave up halfway, which is no error to it.
      if (json['remark'] case final String remark) throw ApiException(remark);
      return json['elements'] as List<dynamic>;
    } on http.ClientException catch (e) {
      throw ApiException(e.message);
    } on TimeoutException {
      throw const ApiException('timeout');
    }
  }
}

/// The search for places nearby that is open, and what it found.
class NearbySearch extends ChangeNotifier {
  new(this._nearby, this._reviews, this._api);

  /// Without Overpass a name may also be found further away.
  static const _farKm = 50;

  /// How many of the places the map shows at first, the nearest.
  static const _shown = 10;

  final Nearby _nearby;
  final Reviews _reviews;
  final TripSource _api;

  /// Is told the points to show, once there are any.
  void Function(List<LatLng> points)? onFound;

  /// Null while there is no search.
  Wanted? wanted;
  LatLng? center;

  /// Null while it looks, and after it [failed].
  List<Spot>? found;
  bool failed = false;

  /// Why it [failed].
  String cause = '';

  /// About all of the places [found]; null while they are read, and when that
  /// failed ([reviewsFailed]).
  List<Review>? reviews;
  bool reviewsFailed = false;

  /// Why the [reviews] could not be read.
  String get reviewsCause => _reviews.cause;

  String _language = 'en';
  int _searches = 0;

  List<Review>? reviewsOf(Spot spot) =>
      reviews?.where((r) => r.isOf(spot.place, spot.id)).toList();

  /// Says that it looks for [what], while the device finds out where it is.
  void open(Wanted what) {
    _clear();
    wanted = what;
    notifyListeners();
  }

  Future<void> search(
    Wanted what,
    LatLng around, {
    required String language,
  }) async {
    open(what);
    final id = _searches;
    center = around;
    _language = language;
    List<Spot>? spots;
    try {
      spots = await _find(what, around);
    } on ApiException catch (e) {
      spots = null;
      // A later search may have started meanwhile.
      if (id == _searches) cause = e.message;
    }
    if (id != _searches) return;
    found = spots;
    failed = spots == null;
    notifyListeners();
    if (spots == null || spots.isEmpty) return;
    onFound?.call([
      for (final spot in spots.take(_shown)) spot.place.position,
      around,
    ]);
    final written = await _read(spots);
    if (id != _searches) return;
    reviews = written;
    reviewsFailed = written == null;
    notifyListeners();
  }

  Future<void> retry() => search(wanted!, center!, language: _language);

  void close() {
    if (wanted == null) return;
    _clear();
    notifyListeners();
  }

  void _clear() {
    _searches++;
    wanted = null;
    found = null;
    failed = false;
    reviews = null;
    reviewsFailed = false;
  }

  Future<List<Spot>> _find(Wanted what, LatLng around) async {
    try {
      return await _nearby.find(what, around);
    } on ApiException {
      if (what.type != null) rethrow;
      // This also knows the downloaded places.
      final places = await _api.search(
        what.text,
        language: _language,
        near: around,
      );
      return Nearby.nearest([
        for (final place in places)
          if (place.matches(what.text) &&
              distanceKm(around, place.position) < _farKm)
            Spot(place),
      ], around);
    }
  }

  Future<List<Review>?> _read(List<Spot> spots) {
    const margin = 0.002;
    final lats = spots.map((s) => s.place.position.latitude);
    final lons = spots.map((s) => s.place.position.longitude);
    return _reviews.between(
      LatLng(lats.reduce(math.min) - margin, lons.reduce(math.min) - margin),
      LatLng(lats.reduce(math.max) + margin, lons.reduce(math.max) + margin),
    );
  }
}
