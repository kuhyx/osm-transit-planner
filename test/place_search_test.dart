import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/transitous.dart';

import 'fake.dart';

void main() {
  test('search shows each place once', () async {
    final server = FakeServer();
    final matches = jsonDecode(server.geocode) as List;
    server.geocode = jsonEncode([...matches, ...matches]);
    final found = await Transitous(server.client)
        .search('dworzec', language: 'pl', near: home.position);
    expect(found, hasLength(matches.length));
    expect(server.queries('geocode').single['place'], '52.2292,20.9518');
  });

  test(
    'an address Transitous misses comes from Photon, nearest first',
    () async {
      final server = FakeServer()
        ..geocode = jsonEncode([
          for (final (name, town, lat, lon) in [
            ('Lecha Ordona 2', 'Józefów', 52.1316098, 21.208685),
            ('Reduty Ordona 2', 'Szczecin', 53.43, 14.55),
          ])
            {
              'type': 'ADDRESS',
              'name': name,
              'lat': lat,
              'lon': lon,
              'areas': [
                {'name': town, 'adminLevel': 8, 'default': true},
              ],
            },
        ])
        ..photon = fixture('photon.json');
      final api = Transitous(server.client);
      final found = await api.search(
        'ordona 2',
        language: 'pl',
        near: home.position,
      );
      expect(found.first.name, 'Juliana Konstantego Ordona 2');
      expect(found.first.area, 'Warszawa, Polska');
      expect(found.first.kind, PlaceKind.address);
      expect(found[1].name, 'Lecha Ordona 2');
      expect(found.where((p) => p.name == 'Lecha Ordona 2'), hasLength(1));
      final gym = found.singleWhere((p) => p.name == 'Just Gym');
      expect(gym.area, 'Józefa Piusa Dziekońskiego 1, Warszawa, Polska');
      expect(gym.kind, PlaceKind.poi);
      expect(server.queries('api').single, {
        'q': 'ordona 2',
        'limit': '10',
        'lang': 'default',
        'lat': '52.2292',
        'lon': '20.9518',
      });

      // Without a position the order is the servers' own.
      final anywhere = await api.search('ordona 2', language: 'en');
      expect(anywhere.first.name, 'Lecha Ordona 2');
      expect(server.queries('api').last['lang'], 'en');

      // Photon is an extra: its failure costs nothing.
      server.broken.add('api');
      expect(await api.search('ordona 2', language: 'pl'), hasLength(2));
    },
  );

  test('Photon is not asked when Transitous has the name', () async {
    final server = FakeServer();
    await Transitous(server.client).search('dworzec', language: 'pl');
    expect(server.queries('api'), isEmpty);
  });

  test('matching a text', () {
    const place = Place(
      name: 'Złote Tarasy',
      area: 'Warszawa, Polska',
      position: LatLng(52, 21),
    );
    expect(place.matches('zlote TAR'), isTrue);
    expect(place.matches('Złote Tarasy, Warszawa'), isTrue);
    expect(place.matches('zlo tarasy'), isFalse);
    expect(home.matches('wolska 11'), isFalse);
    expect(home.matches('wolska 117'), isTrue);
    const kochi = Place(
      name: 'Kochi Air Cargo Clearing House',
      position: LatLng(9, 76),
    );
    expect(kochi.matches('AI Clearing'), isFalse);
  });
}
