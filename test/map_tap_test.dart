import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/transitous.dart';

import 'fake.dart';

/// Which house is this? A tap on the map says it.
void main() {
  late FakeServer server;
  setUp(() => server = FakeServer()..nominatim = fixture('nominatim.json'));

  const number15 = 'Jana Nowaka-Jeziorańskiego 15';

  group('what is at a point', () {
    Future<Place?> at() =>
        Transitous(server.client).reverse(home.position, language: 'pl');

    test('is the house itself, not the address points around it', () async {
      final house = (await at())!;
      expect(house.name, number15);
      expect(house.area, 'Warszawa, Polska');
      expect(house.kind, PlaceKind.address);
      expect(server.queries('reverse').single, {
        'format': 'jsonv2',
        'zoom': '18',
        'lat': '52.2292',
        'lon': '20.9518',
        'accept-language': 'pl',
      });
      expect(server.lastHeaders['User-Agent'], appUserAgent);
      expect(server.queries('reverse-geocode'), isEmpty);
    });

    test('has a name, an address or at least a town', () async {
      Future<(String, String)> found(
        String name,
        Map<String, String> address,
      ) async {
        server.nominatim = jsonEncode({
          'lat': '52.2',
          'lon': '21.0',
          'name': name,
          'display_name': 'Pole, Polska',
          'address': address,
        });
        final place = (await at())!;
        return (place.name, place.area);
      }

      expect(
        await found('Arkadia', {
          'road': 'Aleja Jana Pawła II',
          'house_number': '82',
          'city': 'Warszawa',
          'country': 'Polska',
        }),
        ('Arkadia', 'Aleja Jana Pawła II 82, Warszawa, Polska'),
      );
      expect(await found('', {'square': 'Plac Defilad', 'house_number': '1'}), (
        'Plac Defilad 1',
        '',
      ));
      expect(await found('Rolna', {'road': 'Rolna', 'town': 'Piaseczno'}), (
        'Rolna',
        'Piaseczno',
      ));
      expect(await found('', {'house_number': '7', 'village': 'Zalesie'}), (
        'Zalesie 7',
        'Zalesie',
      ));
      expect(await found('', {'country': 'Polska'}), ('Pole', 'Polska'));
    });

    test('comes from Transitous when Nominatim has no answer', () async {
      server.broken.add('reverse');
      expect((await at())!.name, 'Wolska 117');
    });
  });

  testWidgets('Enter on the map does what a tap in its middle does', (
    tester,
  ) async {
    final planner = await fakePlanner(server);
    await pumpApp(tester, planner);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text(number15), findsOneWidget);
  });

  testWidgets('a tap on a house shows its address', (tester) async {
    final planner = await fakePlanner(server);
    await pumpApp(tester, planner);
    server.gate = Completer<void>();
    await tester.tapAt(tester.getCenter(find.byType(FlutterMap)));
    // A second tap would zoom in.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Destination'),
      ),
      findsOneWidget,
    );
    expect(find.text(number15), findsNothing);
    server.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(number15), findsOneWidget);
    expect(find.text('Warszawa, Polska'), findsOneWidget);

    await tap(
      tester,
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Destination'),
      ),
    );
    expect(planner.to!.name, number15);
    // The address was asked for once.
    expect(server.queries('reverse'), hasLength(1));

    // A tap on the pin is about the pin.
    await tap(tester, find.byIcon(Icons.place));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('Share'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Destination'),
      ),
      findsNothing,
    );
    expect(server.queries('reverse'), hasLength(1));
  });
}
