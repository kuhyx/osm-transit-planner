import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
import 'package:osm_transit_planner/core/offline/offline_places.dart';
import 'package:osm_transit_planner/core/place.dart';

import 'fake.dart';
import 'offline_fake.dart';

void main() {
  final places = fakePlaces();

  List<Place> find(String text, {LatLng? near}) =>
      OfflinePlaces.best([places.search(text, near: near)]);
  List<String> search(String text, {LatLng? near}) => [
    for (final p in find(text, near: near)) '${p.name} | ${p.area}',
  ];

  test('another file is refused', () {
    for (final bytes in [
      [3, ...'OTL'.codeUnits, 1, 0, 0, 0, 0],
      [3, ...'OTP'.codeUnits, OfflinePlaces.version, 0, 0, 0, 0],
      [3, ...'OTL'.codeUnits],
    ]) {
      expect(
        () => OfflinePlaces.open(
          partsOf(Uint8List.fromList(bytes)),
          unpack: gzip.decode,
        ),
        throwsFormatException,
      );
    }
  });

  test('addresses, with the city their neighbours name', () {
    final found = find('wolska 117').single;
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
    expect(find('centrum').single.kind, PlaceKind.stop);
    expect(find('kino muranow').single.kind, PlaceKind.poi);
    expect(search('bar warszawa'), ['Bar Wolska | Wolska, Warszawa']);
    expect(search('nowhere'), isEmpty);
    expect(search(' '), isEmpty);
  });

  test('of those alike, the closest first', () {
    const wola = LatLng(52.235, 20.96);
    expect(search('wol', near: wola).first, 'Wola | ');
    expect(search('wol', near: home.position).first, contains('Wolska'));
  });

  test('several regions answer as one', () {
    final far = fakePlaces(farPlacesFile);
    List<String> ask(String text, {LatLng? near}) => [
      for (final place in OfflinePlaces.best([
        for (final region in [far, places, places])
          region.search(text, near: near),
      ]))
        place.name,
    ];
    expect(ask('bialystok'), ['Białystok']);
    // The best comes first, not the first region; and each only once.
    expect(ask('wolska'), ['Wolska', 'Bar Wolska']);
    expect(ask('wol', near: home.position), hasLength(search('wol').length));
    expect(far.reverse(const LatLng(53.13, 23.13)), isNull);
  });

  test('the address at a point', () {
    expect(places.reverse(home.position)?.place.name, 'Wolska 117');
    expect(
      places.reverse(const LatLng(52.1896, 21.0368))?.place.name,
      contains('10'),
    );
    expect(places.reverse(const LatLng(52.3, 21.2)), isNull);
  });

  test('names in other alphabets and languages, each with its clock', () {
    final abroad = fakePlaces(abroadPlacesFile);
    List<String> ask(String text) => [
      for (final p in OfflinePlaces.best([abroad.search(text)]))
        '${p.name} | ${p.area} | ${p.tz}',
    ];
    const vienna = 'Wien | Große Straße, Wien | Europe/Vienna';
    expect(ask('vienna'), contains(vienna));
    expect(ask('wieden'), contains(vienna));
    expect(ask('grosse strasse 3'), ['Große Straße 3 | Wien | Europe/Vienna']);
    expect(ask('khreshchatyk 22 kyiv').single, contains('Europe/Kyiv'));
    expect(ask('tokyo').single, startsWith('Tōkyō-eki (東京駅) |'));
    expect(ask('神社').single, endsWith('Asia/Tokyo'));
  });
}
