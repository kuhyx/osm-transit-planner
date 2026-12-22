import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:osm_transit_planner/core/companies.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/transitous.dart';

import 'fake.dart';

void main() {
  Future<List<Place>> search(http.Client client) =>
      Companies(client, Transitous(client)).search('ai clearing');

  FakeServer withOffice(String? street) => FakeServer()
    ..geocode = '[]'
    ..photon = fixture('photon.json')
    ..companies = {aiClearing: street};

  test('the office is found however the register writes it', () async {
    for (final street in [
      'UL. JÓZEFA PIUSA DZIEKOŃSKIEGO 1',
      'J.P. DZIEKOŃSKIEGO 1 LOK. 12',
      'DZIEKOŃSKIEGO 1/12',
    ]) {
      final found = await search(withOffice(street).client);
      expect(found.single.name, 'AI CLEARING sp. z o.o.', reason: street);
      expect(found.single.kind, PlaceKind.company);
      expect(found.single.area, startsWith('Józefa Piusa Dziekońskiego 1,'));
    }
  });

  test('no place rather than a wrong one', () async {
    for (final street in [null, 'DZIEKOŃSKIEGO', 'UL. DZIEKOŃSKIEGO 12']) {
      expect(await search(withOffice(street).client), isEmpty);
    }
  });

  test('closed and other companies are left out', () async {
    final server = withOffice('UL. DZIEKOŃSKIEGO 1')
      ..companies = {
        {...aiClearing, 'status': 'deregistered'}: 'UL. DZIEKOŃSKIEGO 1',
        {...aiClearing, 'name': 'AIR CLEANING'}: 'UL. DZIEKOŃSKIEGO 1',
      };
    expect(await search(server.client), isEmpty);
    expect(server.queries('mcp'), hasLength(1));
  });

  test('an office is looked up once', () async {
    final server = withOffice('UL. DZIEKOŃSKIEGO 1');
    final companies = Companies(server.client, Transitous(server.client));
    await companies.search('ai clearing');
    await companies.search('ai clearing');
    // Two searches and one profile.
    expect(server.queries('mcp'), hasLength(3));
    // In English `Warsaw` would not match the `WARSZAWA` of the register.
    expect(server.queries('geocode').single['language'], 'pl');
  });

  test('a failure costs nothing', () async {
    for (final answer in <Future<http.Response> Function()>[
      () async => http.Response('', 429),
      () async => http.Response('data: {"error":{}}', 200),
      () async => http.Response('data: {"resu', 200),
      () async => throw http.ClientException('offline'),
      () async => throw TimeoutException('slow'),
    ]) {
      expect(await search(MockClient((_) => answer())), isEmpty);
    }
  });
}
