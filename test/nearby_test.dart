import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/place_type.dart';
import 'package:osm_transit_planner/core/reviews.dart';
import 'package:osm_transit_planner/core/transitous.dart';

import 'fake.dart';

/// A thing [north] degrees north of home.
Map<String, Object> thing(int id, double north, Map<String, String> tags) => {
  'type': 'node',
  'id': id,
  'lat': home.position.latitude + north,
  'lon': home.position.longitude,
  'tags': tags,
};

const shop = {
  'name': 'Żabka',
  'shop': 'convenience',
  'addr:street': 'Wolska',
  'addr:housenumber': '69',
  'addr:city': 'Warszawa',
  'opening_hours': 'Mo-Su 06:00-23:00',
  'contact:phone': '+48 22 123',
  'website': 'www.zabka.pl',
};

void main() {
  late FakeServer server;
  late NearbySearch search;
  setUp(() {
    server = FakeServer();
    search = NearbySearch(
      Nearby(server.client),
      Reviews(server.client),
      Transitous(server.client),
    );
  });

  Future<void> look(Wanted wanted) =>
      search.search(wanted, home.position, language: 'pl');
  const zabka = (type: null, text: 'zabka');
  const food = (type: PlaceType.restaurant, text: 'Restauracja');

  test('a name is found without its accents, the nearest first', () async {
    server.overpass = jsonEncode({
      'elements': [
        thing(1, 0.02, shop),
        thing(2, 0.01, shop),
        {
          'type': 'way',
          'id': 3,
          'center': {'lat': 52.2293, 'lon': 20.9518},
          'tags': {'brand': 'Żabka', 'shop': 'convenience'},
        },
      ],
    });
    await look(zabka);
    expect(search.found!.map((s) => s.id), ['way/3', 'node/2', 'node/1']);
    final spot = search.found![1];
    expect(spot.place.name, 'Żabka');
    expect(spot.place.area, 'Wolska 69, Warszawa');
    expect(spot.hours, 'Mo-Su 06:00-23:00');
    expect(spot.phone, '+48 22 123');
    expect('${spot.website}', 'https://www.zabka.pl');
    expect(spot.isOpen(DateTime(2026, 12, 23, 20)), true);
    expect(spot.isOpen(DateTime(2026, 12, 23, 23, 30)), false);
    final bare = search.found!.first;
    expect((bare.place.name, bare.website, bare.phone), ('Żabka', null, null));
    expect(bare.isOpen(DateTime(2026)), null);
    expect(server.asked, contains('[aàá'));
    expect(server.asked, contains('around:25000'));
  });

  test('a kind of place is asked for by its tag', () async {
    server.overpass = jsonEncode({
      'elements': [
        thing(1, 0.01, {'amenity': 'restaurant'}),
      ],
    });
    await look(food);
    expect(server.asked, contains(r'["amenity"~"^(restaurant)$"]'));
    expect(search.found!.single.place.name, 'Restauracja');
    expect(server.queries('geo'), hasLength(1));
    expect(search.reviews, isEmpty);
    expect(search.reviewsOf(search.found!.single), isEmpty);
    search.close();
    expect(search.wanted, null);
  });

  test('the other server helps out, also when one gives up', () async {
    server
      ..busy = 1
      ..overpass = jsonEncode({
        'elements': [thing(1, 0.01, shop)],
      });
    await look(zabka);
    expect(search.found, hasLength(1));
    expect(server.requests.map((r) => r.host).take(2), [
      'overpass-api.de',
      'z.overpass-api.de',
    ]);
    server.overpass = '{"elements":[],"remark":"runtime error: timed out"}';
    await look(food);
    expect((search.failed, search.found), (true, null));
  });

  test('without it a name is looked up as an address is', () async {
    server
      ..broken.add('interpreter')
      ..geocode = jsonEncode([
        for (final (name, lat) in [
          ('Żabka', 52.3),
          ('Żabka', 52.23),
          ('Żabka', 40.0),
          ('Stop', 52.23),
        ])
          {
            'type': 'PLACE',
            'name': name,
            'lat': lat,
            'lon': 20.95,
            'areas': [
              {'name': 'Gmina $lat', 'adminLevel': 7, 'default': true},
            ],
          },
      ]);
    await look(zabka);
    expect(search.found!.map((s) => s.place.position.latitude), [52.23, 52.3]);
    server.broken.add('geocode');
    await look(zabka);
    expect(search.failed, true);
    server.broken.clear();
    server.overpass = '{"elements":[]}';
    await search.retry();
    expect(search.failed, false);
    expect(search.found, isEmpty);
  });

  test('no network is a failure, not an error', () async {
    final offline = MockClient((_) => throw http.ClientException('no route'));
    final search = NearbySearch(
      Nearby(offline),
      Reviews(offline),
      Transitous(server.client),
    );
    await search.search(food, home.position, language: 'pl');
    expect((search.failed, search.found), (true, null));
    expect(search.cause, 'no route');
    expect(search.reviewsCause, isEmpty);
  });

  test('the answer to an old search is not shown', () async {
    final old = look(zabka);
    search.close();
    await old;
    expect(search.found, null);
  });

  test('Google shows the reviews of the place at that point', () {
    expect(
      '${googleReviews('Żabka', 'Wolska 69', const LatLng(52.2, 21))}',
      'https://www.google.com/maps/search/%C5%BBabka%20Wolska%2069/'
          '@52.20000,21.00000,18z',
    );
  });
}
