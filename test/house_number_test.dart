import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';

import 'fake.dart';
import 'takeout_files.dart';

/// A saved place that is a house: Google knows well where it is.
void main() {
  late FakeServer server;
  late Planner planner;

  // As exported from Google Maps, and as the geocoders answer.
  const name = 'Jana Nowaka-Jeziorańskiego 15';
  const link =
      '$mapsUrl/place/x/data=!4m2!3m1!1s0x471ecd850a7a14dd:0xd3e2eb193c01d068';
  const real = LatLng(52.2305033, 21.1000064);
  // Where the app once had it: at number 11.
  const wrong = '!8m2!3d52.2304!4d21.1020';

  String photon(Map<String, LatLng> houses) => jsonEncode({
    'features': [
      for (final MapEntry(key: number, value: at) in houses.entries)
        {
          'properties': {
            'street': 'Jana Nowaka-Jeziorańskiego',
            'housenumber': number,
            'city': 'Warszawa',
          },
          'geometry': {
            'coordinates': [at.longitude, at.latitude],
          },
        },
    ],
  });

  SavedPlace place() => planner.saved.lists.single.places.single;

  Future<SavedPlace> settle() => planner.saved.settle(
    planner.saved.lists.single,
    place(),
    planner.api,
    language: 'pl',
  );

  Future<void> import([String at = '']) =>
      planner.saved.import('a.csv', textBytes('T,U\n$name,$link$at'));

  setUp(() async {
    server = FakeServer()..geocode = '[]';
    planner = await fakePlanner(server);
  });

  test('a house moves only within its building', () async {
    await import();
    final google = place().position;
    expect(distanceKm(google, real), lessThan(0.02));

    server.photon = photon({'15': const LatLng(52.2304, 21.1020)});
    expect((await settle()).position, google);
    expect(place().exact, isFalse);

    server.photon = photon({'11': google, '15': real});
    expect((await settle()).position, real);
    expect(place().exact, isTrue);
  });

  test('a house at a wrong place is put right by a new export', () async {
    await import(wrong);
    expect(distanceKm(place().position, real), greaterThan(0.1));
    await import();
    expect(distanceKm(place().position, real), lessThan(0.02));

    // A right one stays as exact as it was.
    server.photon = photon({'15': real});
    await settle();
    await import();
    expect(place().position, real);
  });

  testWidgets('a house at a wrong place is put right by a tap on it', (
    tester,
  ) async {
    await import(wrong);
    server.photon = photon({'15': real});
    await pumpApp(tester, planner);
    final list = planner.saved.lists.single;
    tester.widget<SavedLayer>(find.byType(SavedLayer)).onTap(list, place());
    await tester.pumpAndSettle();
    expect(place().position, real);

    // Deleting it finds it at its new place.
    await tap(tester, find.text('Delete from this list'));
    expect(planner.saved.lists.single.places, isEmpty);
  });
}
