import 'dart:async';
import 'dart:convert';

import 'package:design_system/testing.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';

import 'fake.dart';
import 'takeout_files.dart';

/// `list: place, place` for each list the app would load at its next start.
Future<List<String>> _stored() async => [
  for (final list in (await fakeSaved()).lists)
    '${list.name}: ${list.places.map((p) => p.name).join(', ')}',
];

SavedPlace _place(String name, double lon) =>
    SavedPlace(name: name, position: LatLng(52.23, lon));

void main() {
  late FakeServer server;
  late Planner planner;

  setUp(() async {
    server = FakeServer();
    planner = await fakePlanner(server);
  });

  /// Two lists, whose markers show 🥙 and 🎬.
  Future<void> fill() async {
    final saved = planner.saved;
    final kebab = SavedList(name: 'Kebab', emoji: '🥙', places: const []);
    await saved.addPlace(kebab, _place('Efes', 21));
    await saved.addPlace(kebab, _place('Amrit', 21.04));
    await saved.addPlace(
      SavedList(name: 'Kino', emoji: '🎬', places: const []),
      _place('Muranów', 20.96),
    );
  }

  testWidgets('nothing on the map: the closest saved place shows', (
    tester,
  ) async {
    await fill();
    server.geocode = '[]';
    await pumpApp(tester, planner);
    await tap(tester, find.text('Destination'));
    await type(tester, 'murnaow');
    expect(find.text('Nothing'), findsNothing);
    expect(find.text('Efes'), findsNothing);
    await tap(tester, find.widgetWithText(ListTile, 'Muranów'));
    expect(planner.to!.name, 'Muranów');
  });

  testWidgets('a held point goes to a new list with its own emoji', (
    tester,
  ) async {
    await pumpApp(tester, planner);
    final middle = tester.getCenter(find.byType(FlutterMap));
    await tester.longPressAt(middle);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Save'));
    await expectWcagAaa(tester);
    expect(find.text('Save: Wolska 117'), findsOneWidget);

    // Backing out of the new list leads back to the choice.
    await tap(tester, find.text('List'));
    await expectWcagAaa(tester);
    final create = find.widgetWithText(FilledButton, 'Create');
    expect(tester.widget<FilledButton>(create).enabled, isFalse);
    await tap(tester, find.text('Cancel'));
    expect(planner.saved.lists, isEmpty);

    await tap(tester, find.text('List'));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), ' Kebab ');
    await tap(tester, find.text('Emoji'));
    await tap(tester, find.byTooltip('Food'));
    await expectWcagAaa(tester);
    await tester.scrollUntilVisible(
      find.text('🥙'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tap(tester, find.text('🥙'));
    expect(find.widgetWithText(OutlinedButton, '🥙'), findsOneWidget);
    await tap(tester, create);
    expect(find.text('Saved: Kebab'), findsOneWidget);
    expect(find.text('🥙'), findsOneWidget);
    expect(await _stored(), ['Kebab: Wolska 117']);
    final list = (await fakeSaved()).lists.single;
    expect(list.icon, '🥙');
    expect(list.places.single.note, 'Warszawa, Polska');

    await tap(tester, find.text('Undo'));
    expect(await _stored(), isEmpty);

    // Without an emoji it gets the usual icon.
    await tester.longPressAt(middle);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Save'));
    await tap(tester, find.text('List'));
    await tester.enterText(find.widgetWithText(TextField, 'Name'), 'Lunch');
    await tester.pump();
    await tap(tester, create);
    expect(planner.saved.lists.single.icon, isNull);

    // Leaving the choice saves nothing.
    await tester.longPressAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Save'));
    await tester.tapAt(const Offset(200, 5));
    await tester.pumpAndSettle();
    expect(await _stored(), ['Lunch: Wolska 117']);
  });

  testWidgets('a search result is saved to a list, and taken off it', (
    tester,
  ) async {
    await fill();
    await pumpApp(tester, planner);
    await tap(tester, find.text('Destination'));
    await type(tester, 'dworzec');
    final result = find.ancestor(
      of: find.text('Dworzec Centralny'),
      matching: find.byType(ListTile),
    );
    Finder inResult(Finder what) =>
        find.descendant(of: result.last, matching: what);
    expect(inResult(find.byIcon(Icons.bookmark)), findsNothing);
    await tap(tester, inResult(find.byTooltip('Save')));

    // Many lists: typing part of a name finds one.
    final findList = find.widgetWithText(TextField, 'Search');
    await tester.enterText(findList, 'kebba');
    await tester.pumpAndSettle();
    expect(find.text('Kebab'), findsOneWidget);
    await tester.enterText(findList, 'ki');
    await tester.pumpAndSettle();
    expect(find.text('Kebab'), findsNothing);
    await tap(tester, find.text('Kino'));
    expect(await _stored(), [
      'Kebab: Efes, Amrit',
      'Kino: Muranów, Dworzec Centralny',
    ]);
    expect(inResult(find.byIcon(Icons.bookmark)), findsOneWidget);

    await tap(tester, inResult(find.byTooltip('Save')));
    expect(find.byIcon(Icons.check), findsOneWidget);
    await tap(tester, find.widgetWithText(ListTile, 'Kino').last);
    expect(find.text('Deleted: Dworzec Centralny'), findsOneWidget);
    expect(await _stored(), ['Kebab: Efes, Amrit', 'Kino: Muranów']);
  });

  testWidgets('the ends of a trip can be saved, except where you are', (
    tester,
  ) async {
    await fill();
    await pumpApp(tester, planner);
    expect(find.byTooltip('Save'), findsNothing);
    await planner.setFrom(
      Place(
        name: 'Location',
        position: home.position,
        kind: PlaceKind.myLocation,
      ),
    );
    await planner.setTo(work);
    await tester.pumpAndSettle();
    await closeSheet(tester);
    await tap(tester, find.byTooltip('Save'));
    await tap(tester, find.text('Kebab'));
    expect((await _stored()).first, 'Kebab: Efes, Amrit, Idzikowskiego 4');
    expect(find.byIcon(Icons.bookmark), findsOneWidget);
  });

  testWidgets('a saved place moves to another list or is deleted', (
    tester,
  ) async {
    await fill();
    await pumpApp(tester, planner);
    await tap(tester, find.text('🎬'));
    await expectWcagAaa(tester);
    await tap(tester, find.text('Move'));
    expect(find.text('Kino'), findsNothing, reason: 'it is there already');
    await tester.tapAt(const Offset(200, 5));
    await tester.pumpAndSettle();
    expect(find.text('🎬'), findsOneWidget);

    await tap(tester, find.text('🎬'));
    await tap(tester, find.text('Move'));
    await tap(tester, find.text('Kebab'));
    expect(find.text('Saved: Kebab'), findsOneWidget);
    expect(await _stored(), ['Kebab: Efes, Amrit, Muranów', 'Kino: ']);
    await tap(tester, find.text('Undo'));
    expect(await _stored(), ['Kebab: Efes, Amrit', 'Kino: Muranów']);

    await tap(tester, find.text('🎬'));
    await tap(tester, find.text('Delete'));
    expect(find.text('Deleted: Muranów'), findsOneWidget);
    expect(find.text('🎬'), findsNothing);
    expect(await _stored(), ['Kebab: Efes, Amrit', 'Kino: ']);
    await tap(tester, find.text('Undo'));
    expect(await _stored(), ['Kebab: Efes, Amrit', 'Kino: Muranów']);
  });

  testWidgets('a deleted list can be brought back', (tester) async {
    await fill();
    await pumpApp(tester, planner);
    await tap(tester, find.byTooltip('Saved'));
    await tap(tester, find.byTooltip('Delete').first);
    expect(await _stored(), ['Kino: Muranów']);
    await tap(tester, find.text('Undo'));
    expect(await _stored(), ['Kebab: Efes, Amrit', 'Kino: Muranów']);
  });

  test('a place is in a list once', () async {
    await fill();
    final list = planner.saved.lists.first;
    await planner.saved.addPlace(list, _place('Efes', 21));
    expect((await _stored()).first, 'Kebab: Efes, Amrit');
  });

  test('a new export keeps what was saved here', () async {
    Future<void> import() => planner.saved.import(
      'Kebab.csv',
      textBytes('T,U\nBerlin,"$mapsUrl/search/52.2,21.05"'),
    );
    await import();
    await fill();
    await import();
    expect((await _stored()).first, 'Kebab: Berlin, Efes, Amrit');

    // Also what was moved to a list from another one.
    final saved = planner.saved;
    await saved.import(
      'Kino.csv',
      textBytes('T,U\nLuna,"$mapsUrl/search/52.21,21.01"'),
    );
    final kino = saved.lists.last;
    await saved.movePlace(kino.places.first, from: kino, to: saved.lists.first);
    await import();
    expect(await _stored(), [
      'Kebab: Berlin, Efes, Amrit, Luna',
      'Kino: Muranów',
    ]);
  });

  test('saving while a position is looked up keeps both', () async {
    server
      ..geocode = '[]'
      ..photon = jsonEncode({
        'features': [
          {
            'properties': {'name': 'Pałac'},
            'geometry': {
              'coordinates': [21.02, 52.23],
            },
          },
        ],
      });
    final saved = planner.saved;
    await saved.import('a.csv', textBytes('T,U\nPałac,$palaceLink'));
    final list = saved.lists.single;
    server.gate = Completer<void>();
    final settling = saved.settle(
      list,
      list.places.single,
      planner.api,
      language: 'pl',
    );
    await saved.addPlace(list, _place('Efes', 21));
    server.gate!.complete();
    expect((await settling).position, const LatLng(52.23, 21.02));
    expect(await _stored(), ['a: Pałac, Efes']);
    expect(saved.lists.single.places.first.exact, isTrue);
  });
}
