import 'dart:async';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:design_system/testing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake.dart';

Map<String, Object> _thing(int id, double north, Map<String, String> tags) => {
  'type': 'node',
  'id': id,
  'lat': home.position.latitude + north,
  'lon': home.position.longitude,
  'tags': tags,
};

Map<String, Object> _review(int rating, String text, String author) => {
  'payload': {
    'iat': 1766491200,
    'sub': 'geo:52.2302,20.9518?q=Bistro&u=30',
    'rating': rating,
    'opinion': text,
    'metadata': {'nickname': author, 'osm_id': 'node/1/7'},
  },
  'geo': {
    'coordinates': {'lat': 52.2302, 'lon': 20.9518},
  },
};

void main() {
  late FakeServer server;
  late FakeLauncher launcher;

  setUp(() {
    launcher = FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    server = FakeServer()
      ..overpass = jsonEncode({
        'elements': [
          _thing(2, 0.02, {
            'name': 'Zamknięte',
            'amenity': 'restaurant',
            'opening_hours': 'Mo-Su off',
          }),
          _thing(1, 0.001, {
            'name': 'Bistro',
            'amenity': 'restaurant',
            'addr:street': 'Wolska',
            'addr:housenumber': '115',
            'opening_hours': '24/7',
            'phone': '+48 22 123; +48 22 456',
            'website': 'bistro.pl/menu',
          }),
        ],
      })
      ..mangrove = jsonEncode({
        'reviews': [_review(100, 'Pyszne', 'Ala'), _review(60, '', '')],
      });
  });

  /// The app after a search for [text] nearby.
  Future<Planner> searched(
    WidgetTester tester, {
    String text = 'restaurant',
    LatLng? here = const LatLng(52.2292, 20.9518),
    Size size = phone,
  }) async {
    final planner = await fakePlanner(server, here: here);
    await pumpApp(tester, planner, size: size);
    await tap(tester, find.byTooltip('Nearby'));
    await tester.enterText(find.byType(TextField), text);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    return planner;
  }

  testWidgets('a kind of place: the nearest first, with what is known', (
    tester,
  ) async {
    final planner = await searched(tester);
    expect(server.asked, contains('"^(restaurant)'));
    expect(planner.focus, hasLength(3));
    final first = tester.getTopLeft(find.text('Bistro')).dy;
    expect(first, lessThan(tester.getTopLeft(find.text('Zamknięte')).dy));
    expect(find.textContaining('110 m'), findsOneWidget);
    expect(find.text('Open'), findsOneWidget);
    expect(find.text('Closed'), findsOneWidget);
    expect(find.text('4.0 (2)'), findsOneWidget);

    await tap(tester, find.byTooltip('Close'));
    expect(find.text('Bistro'), findsNothing);
  });

  testWidgets('a place shows its reviews, and Google those it has', (
    tester,
  ) async {
    await searched(tester);
    await tap(tester, find.text('Bistro'));
    await expectWcagAaa(tester);
    expect(find.text('24 h'), findsOneWidget);
    expect(find.text('Pyszne'), findsOneWidget);
    expect(find.textContaining('Ala'), findsOneWidget);
    await tap(tester, find.text('+48 22 123'));
    await tap(tester, find.text('bistro.pl'));
    await tap(tester, find.text('Google'));
    await tap(tester, find.textContaining('Mangrove'));
    expect(launcher.opened, [
      'tel:+4822123',
      'https://bistro.pl/menu',
      startsWith('https://www.google.com/maps/search/Bistro%20Wolska%20115/@'),
      'https://mangrove.reviews',
    ]);
    launcher.noBrowser = true;
    await tap(tester, find.text('+48 22 123'));
    expect(find.text('Phone ✗'), findsWidgets);
  });

  testWidgets('the way to a place found nearby', (tester) async {
    final planner = await searched(tester);
    await tap(tester, find.text('Bistro'));
    await tap(
      tester,
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Destination'),
      ),
    );
    expect(planner.to!.name, 'Bistro');
    expect(planner.from!.name, 'Location');
    expect(planner.nearby!.wanted, null);
    expect(planner.store.recent.first.name, 'Bistro');
    // The end of the trip has reviews too.
    await closeSheet(tester);
    await tap(tester, find.bySemanticsLabel('Bistro').first);
    await tap(tester, find.text('Reviews'));
    expect(launcher.opened.single, contains('/search/Bistro'));
  });

  testWidgets('a pin on the map opens the place, to save or share it', (
    tester,
  ) async {
    final shared = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('osm_transit_planner/share'),
      (call) async => shared.add(call.arguments),
    );
    await searched(tester, size: desktop);
    await tap(tester, find.bySemanticsLabel('Bistro').last);
    await tap(tester, find.text('Share'));
    expect(shared, hasLength(1));
    await tap(tester, find.bySemanticsLabel('Bistro').last);
    await tap(tester, find.text('Save'));
    expect(find.text('Save: Bistro'), findsOneWidget);
  });

  testWidgets('a name, a button for a kind, and the way back', (tester) async {
    final planner = await searched(tester, text: 'zabka');
    expect(planner.nearby!.wanted, (type: null, text: 'zabka'));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(planner.nearby!.wanted, null);
    await tap(tester, find.byTooltip('Nearby'));
    expect(find.byType(ActionChip), findsNWidgets(22));
    await tester.enterText(find.byType(TextField), 'aptkea');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'aptkea'), findsOneWidget);
    await tap(tester, find.widgetWithText(ActionChip, 'Pharmacy'));
    expect(planner.nearby!.wanted!.text, 'Pharmacy');
    await closeSheet(tester);
    await tap(tester, find.byTooltip('Nearby'));
    await tester.enterText(find.byType(TextField), 'lidl');
    await tester.pumpAndSettle();
    // A thing of no kind the app knows.
    server.overpass = jsonEncode({
      'elements': [
        _thing(3, 0.01, {'name': 'Lidl', 'shop': 'toys'}),
      ],
    });
    await tap(tester, find.widgetWithText(ListTile, 'lidl'));
    expect(planner.nearby!.wanted!.text, 'lidl');
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Lidl'),
        matching: find.byIcon(Icons.place),
      ),
      findsOneWidget,
    );
    // Nothing but signs is no search.
    await closeSheet(tester);
    await tap(tester, find.byTooltip('Nearby'));
    await tester.enterText(find.byType(TextField), '?!');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.byType(ActionChip), findsWidgets);
  });

  testWidgets('says when there is no answer, no place and no position', (
    tester,
  ) async {
    server.broken.add('interpreter');
    await searched(tester);
    expect(find.textContaining('Failed: '), findsOneWidget);
    server.broken.clear();
    server.overpass = '{"elements":[]}';
    await tap(tester, find.text('Retry'));
    expect(find.textContaining('25 km'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    final lost = await searched(tester, here: null);
    expect(find.text('GPS ✗'), findsOneWidget);
    expect(lost.nearby!.wanted, null);
  });

  testWidgets('reviews may be slow, missing or none', (tester) async {
    server.broken.add('geo');
    await searched(tester);
    await tap(tester, find.text('Bistro'));
    expect(find.textContaining('Failed: '), findsOneWidget);
    server.broken.clear();
    server.mangrove = '{"reviews":[]}';
    await tester.pumpWidget(const SizedBox());
    await searched(tester);
    await tap(tester, find.text('Zamknięte'));
    expect(find.text('Nothing'), findsOneWidget);
    server.reviewsGate = Completer<void>();
    await tester.pumpWidget(const SizedBox());
    await searched(tester);
    await tester.tap(find.text('Zamknięte'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    server.reviewsGate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('shows that it is still looking', (tester) async {
    final planner = await fakePlanner(server, here: home.position);
    await pumpApp(tester, planner);
    server.gate = Completer<void>();
    await tap(tester, find.byTooltip('Nearby'));
    await tester.tap(find.widgetWithText(ActionChip, 'Pharmacy'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(AppProgress), findsOneWidget);
    server.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AppProgress), findsNothing);
    expect(find.text('Bistro'), findsOneWidget);
  });

  testWidgets('Google has the reviews of saved places too', (tester) async {
    final planner = await fakePlanner(server);
    for (final (emoji, place) in const [
      (
        '🦬',
        SavedPlace(name: 'Kino', position: LatLng(52.23, 21.01), id: 'ff'),
      ),
      ('🎬', SavedPlace(name: 'Bistro', position: LatLng(52.23, 20.96))),
      ('🐝', SavedPlace(name: '', position: LatLng(52.21, 20.98))),
    ]) {
      await planner.saved.addPlace(
        SavedList(name: emoji, emoji: emoji, places: const []),
        place,
      );
    }
    await pumpApp(tester, planner);
    for (final emoji in ['🦬', '🎬', '🐝']) {
      await tap(tester, find.text(emoji));
      await tap(tester, find.text('Reviews'));
    }
    expect(launcher.opened, [
      // The number of the place opens its own page.
      'https://maps.google.com/?q=52.23000,21.01000&cid=255',
      'https://www.google.com/maps/search/Bistro/@52.23000,20.96000,18z',
      // Without a name there is only the point to show.
      'https://maps.google.com/?q=52.21000,20.98000',
    ]);
  });

  test('hours and kinds of places in both languages', () {
    const pl = S('pl');
    expect(
      pl.hours('Mo-Fr 08:00-20:00; Su,PH off;'),
      'pon.-pt. 08:00-20:00\nniedz.,Święta zamknięte',
    );
    expect(pl.placeTypeOf('Zabytki')?.name, 'sights');
    expect(pl.placeTypeOf('zabka'), null);
    expect(pl.stars(4.25), '4,3');
  });
}
