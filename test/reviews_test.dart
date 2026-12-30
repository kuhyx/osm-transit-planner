import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/reviews.dart';

const _low = LatLng(52.1, 20.9);
const _high = LatLng(52.3, 21.1);

Map<String, Object?> _review({
  String sub = 'geo:52.2187698,21.0179844?q=El%20Cafetero&u=30',
  int? rating = 80,
  int iat = 1793702895,
  Map<String, Object?>? about = const {'osm_id': 'node/9955517335/3'},
  bool placed = true,
}) => {
  'payload': {
    'iat': iat,
    'sub': sub,
    'rating': ?rating,
    'opinion': 'Dobra kawa',
    'metadata': ?about,
  },
  if (placed)
    'geo': {
      'coordinates': {'lat': 52.2187698, 'lon': 21.0179844},
    },
};

Future<List<Review>?> _read(List<Object> reviews, {int status = 200}) =>
    Reviews(
      MockClient(
        (_) async => http.Response.bytes(
          utf8.encode(jsonEncode({'reviews': reviews})),
          status,
        ),
      ),
    ).between(_low, _high);

void main() {
  test('a review has stars, a text and the place it is about', () async {
    final review = (await _read([_review()]))!.single;
    expect(review.rating, 4);
    expect(review.text, 'Dobra kawa');
    expect(review.placeName, 'El Cafetero');
    expect(review.osmId, 'node/9955517335');
    expect(review.author, '');
  });

  test('the newest is first', () async {
    final found = await _read([_review(iat: 1), _review(iat: 2)]);
    expect(found!.map((r) => r.written.millisecondsSinceEpoch), [2000, 1000]);
  });

  test('summaries by programs and changes to reviews are left out', () async {
    expect(
      await _read([
        _review(about: {'is_generated': true}),
        _review(sub: 'urn:maresi:abc', placed: false),
        _review(rating: null),
      ]),
      isEmpty,
    );
  });

  test('no answer is not the same as no reviews', () async {
    expect(await _read([], status: 500), isNull);
    final broken = Reviews(MockClient((_) => throw http.ClientException('x')));
    expect(await broken.between(_low, _high), isNull);
    expect(broken.cause, 'x');
  });

  test('why the reviews could not be read is kept', () async {
    Future<String> cause(Future<http.Response> Function() answer) async {
      final reviews = Reviews(MockClient((_) => answer()));
      expect(await reviews.between(_low, _high), isNull);
      return reviews.cause;
    }

    expect(await cause(() async => http.Response('', 503)), 'HTTP 503');
    expect(await cause(() => throw TimeoutException('slow')), 'timeout');
    expect(
      await cause(() async => http.Response('{', 200)),
      contains('Format'),
    );
  });

  test('a review belongs to its place by number, or name and spot', () async {
    const at = LatLng(52.2187, 21.018);
    const cafe = Place(name: 'El Cafetero', position: at);
    final known = (await _read([_review()]))!.single;
    final unknown = (await _read([_review(about: null)]))!.single;
    expect(
      known.isOf(
        const Place(name: 'New name', position: at),
        'node/9955517335',
      ),
      isTrue,
    );
    expect(unknown.isOf(cafe, 'node/1'), isTrue);
    expect(
      unknown.isOf(const Place(name: 'Żabka', position: at), 'node/1'),
      isFalse,
    );
    expect(
      unknown.isOf(const Place(name: 'El Cafetero', position: _low), 'node/1'),
      isFalse,
    );
  });
}
