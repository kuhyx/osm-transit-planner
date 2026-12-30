import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/transitous.dart';

/// What somebody wrote about a place.
@immutable
class Review {
  const new({
    required this.placeName,
    required this.position,
    required this.rating,
    required this.written,
    this.osmId,
    this.author = '',
    this.text = '',
  });

  /// Null for what is no review of a place by a person: changes to another
  /// review, and summaries that a program wrote.
  static Review? tryParse(Map<String, dynamic> json) {
    final payload = json['payload'] as Map<String, dynamic>;
    final about = payload['metadata'] as Map<String, dynamic>? ?? const {};
    final rating = payload['rating'] as num?;
    final geo = json['geo'] as Map<String, dynamic>?;
    if (rating == null || geo == null || about['is_generated'] == true) {
      return null;
    }
    final at = geo['coordinates'] as Map<String, dynamic>;
    final subject = Uri.parse(payload['sub'] as String);
    return Review(
      placeName: subject.queryParameters['q'] ?? '',
      position: LatLng(
        (at['lat'] as num).toDouble(),
        (at['lon'] as num).toDouble(),
      ),
      // Of 100; people know five stars.
      rating: rating / 20,
      written: DateTime.fromMillisecondsSinceEpoch(
        (payload['iat'] as num).toInt() * 1000,
        isUtc: true,
      ),
      // `node/123/7`: the last number is the version.
      osmId: (about['osm_id'] as String?)?.split('/').take(2).join('/'),
      author: about['nickname'] as String? ?? '',
      text: payload['opinion'] as String? ?? '',
    );
  }

  static const _sameKm = 0.1;

  final String placeName;
  final LatLng position;

  /// One to five stars, or none at all.
  final double rating;
  final DateTime written;

  /// `node/123`; null when the writer's app did not tell.
  final String? osmId;
  final String author;
  final String text;

  /// Whether this is about [place], which is [id] on OpenStreetMap.
  bool isOf(Place place, String id) =>
      osmId == id ||
      (placeName.isNotEmpty &&
          place.name.hasWords(placeName) &&
          distanceKm(position, place.position) < _sameKm);
}

/// The page of Google Maps with its reviews of the place [name] at [position].
/// They may be shown nowhere but there.
Uri googleReviews(String name, String address, LatLng position) {
  final [lat, lon] = [
    position.latitude,
    position.longitude,
  ].map((n) => n.toStringAsFixed(5)).toList();
  final what = Uri.encodeComponent('$name $address'.trim());
  return Uri.parse('https://www.google.com/maps/search/$what/@$lat,$lon,18z');
}

/// Reads the reviews of Mangrove, a free and open collection (CC BY 4.0). It
/// needs no key, but knows few places.
class Reviews {
  new(this._http, {this.sendUserAgent = true});

  static const _timeout = Duration(seconds: 10);

  final http.Client _http;

  /// Off in browsers, which identify the app by `Referer`.
  final bool sendUserAgent;

  /// Why [between] last could not read.
  String cause = '';

  /// The reviews of places between the corners [low] and [high], the newest
  /// first. Null when they could not be read, which is not the same as none.
  Future<List<Review>?> between(LatLng low, LatLng high) async {
    try {
      final response = await _http
          .get(
            Uri.https('api.mangrove.reviews', '/geo', {
              'xmin': '${low.longitude}',
              'ymin': '${low.latitude}',
              'xmax': '${high.longitude}',
              'ymax': '${high.latitude}',
            }),
            headers: {if (sendUserAgent) 'User-Agent': appUserAgent},
          )
          .timeout(_timeout);
      if (response.statusCode != 200) {
        cause = 'HTTP ${response.statusCode}';
        return null;
      }
      final json =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
      return (json['reviews'] as List<dynamic>)
          .cast<Map<String, dynamic>>()
          .map(Review.tryParse)
          .nonNulls
          .toList()
        ..sort((a, b) => b.written.compareTo(a.written));
    } on TimeoutException {
      cause = 'timeout';
      return null;
    } on http.ClientException catch (e) {
      cause = e.message;
      return null;
    } on Exception catch (e) {
      cause = '$e';
      return null;
    }
  }
}
