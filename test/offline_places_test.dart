import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/offline_places.dart';
import 'package:osm_transit_planner/core/place.dart';

import 'fake.dart';
import 'offline_fake.dart';

void main() {
  final places = fakePlaces();

  List<String> search(String text, {LatLng? near}) => [
    for (final p in places.search(text, near: near)) '${p.name} | ${p.area}',
  ];

  test('another file is refused', () {
    expect(
      () => OfflinePlaces.parse(Uint8List.fromList([3, ...'OTP'.codeUnits, 1])),
      throwsFormatException,
    );
  });

  test('addresses, with the city their neighbours name', () {
    final found = places.search('wolska 117').single;
    expect(found.name, home.name);
    expect(found.position, home.position);
    expect(found.kind, PlaceKind.address);
    expect(found.tz, 'Europe/Warsaw');
    expect(search('Wolska 121'), ['Wolska 121 | Warszawa']);
    expect(search('idzikowskiego 10'), [
      'Idzikowskiego 10 | Warszawa',
      'Idzikowskiego 10/16 | Warszawa',
    ]);
    expect(search('warszawa idzikowskiego 99'), isEmpty);
    // A village without streets.
    expect(search('reguly 3'), ['Reguły 3 | ']);
  });

  test('streets, also those with a number for a name', () {
    expect(search('wolska'), [
      'Wolska | Warszawa',
      'Bar Wolska | Wolska, Warszawa',
    ]);
    expect(search('11 listopada').first, '11 Listopada | Warszawa');
    expect(search('11 listopada 5'), ['11 Listopada 5 | Warszawa']);
  });

  test('named places, each once', () {
    expect(places.search('centrum').single.kind, PlaceKind.stop);
    expect(places.search('kino muranow').single.kind, PlaceKind.poi);
    expect(search('bar warszawa'), ['Bar Wolska | Wolska, Warszawa']);
    expect(search('nowhere'), isEmpty);
    expect(search(' '), isEmpty);
  });

  test('of those alike, the closest first', () {
    const wola = LatLng(52.235, 20.96);
    expect(search('wol', near: wola).first, 'Wola | ');
    expect(search('wol', near: home.position).first, contains('Wolska'));
  });

  test('the address at a point', () {
    expect(places.reverse(home.position)?.name, 'Wolska 117');
    expect(
      places.reverse(const LatLng(52.1896, 21.0368))?.name,
      contains('10'),
    );
    expect(places.reverse(const LatLng(52.3, 21.2)), isNull);
  });
}
