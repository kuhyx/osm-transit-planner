import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/share.dart';

import 'fake.dart';

const _link = 'https://maps.google.com/?q=';
const _sydney = '&cid=10281119596374313554';

void main() {
  late Planner planner;
  late List<Map<Object?, Object?>> sent;

  setUp(() async {
    planner = await fakePlanner(FakeServer());
    sent = [];
  });

  Future<void> start(WidgetTester tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('osm_transit_planner/share'),
      (call) async {
        sent.add(call.arguments as Map<Object?, Object?>);
        return null;
      },
    );
    await pumpApp(tester, planner);
  }

  group('link', () {
    test('a pin for Google Maps', () {
      expect(
        '${mapsLink(const LatLng(52.2297, -0.0000001))}',
        '${_link}52.22970,-0.00000',
      );
    });

    // Google's own example of a place is ChIJN1t_tDeuEmsRUsoyG83frY4: the
    // second half of that id is this number. It opens "Google Sydney".
    test('the page of a place that Google knows', () {
      const at = LatLng(-33.866489, 151.195868);
      expect(
        '${mapsLink(at, id: '8eaddfcd1b32ca52')}',
        '$_link-33.86649,151.19587$_sydney',
      );
    });
  });

  testWidgets('a saved place', (tester) async {
    await planner.saved.addPlace(
      SavedList(name: 'Czarek', emoji: '🦬', places: const []),
      const SavedPlace(
        name: 'Zachodnia 47',
        note: 'secret',
        position: LatLng(52.23, 21.01),
        exact: false,
        id: '8eaddfcd1b32ca52',
      ),
    );
    await planner.saved.addPlace(
      SavedList(name: 'Kino', emoji: '🎬', places: const []),
      // Its position is right, so the short link does.
      const SavedPlace(name: '', position: LatLng(52.23, 20.96), id: '1'),
    );
    await start(tester);
    await tap(tester, find.text('🦬'));
    await tap(tester, find.text('Share'));
    expect(sent.single, {
      'title': 'Zachodnia 47',
      'text': 'Zachodnia 47\n${_link}52.23000,21.01000$_sydney',
    });
    expect(find.byType(SnackBar), findsNothing);

    await tap(tester, find.text('🎬'));
    await tap(tester, find.text('Share'));
    expect(sent.last['text'], 'Pin\n${_link}52.23000,20.96000');
  });

  testWidgets('a held point', (tester) async {
    await start(tester);
    await tester.longPressAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Share'));
    expect(sent.single['title'], 'Wolska 117');
    expect(sent.single['text'], startsWith('Wolska 117\n${_link}52.'));
    expect(planner.from, isNull);
  });

  testWidgets('the pins of a trip', (tester) async {
    await start(tester);
    await planner.setFrom(
      Place(
        name: 'Location',
        position: home.position,
        kind: PlaceKind.myLocation,
      ),
    );
    await planner.setTo(
      const Place(name: 'Kino', area: 'Praga', position: LatLng(52.24, 21.03)),
    );
    await tester.pumpAndSettle();
    await closeSheet(tester);
    final map = find.byType(FlutterMap);
    Finder pin(IconData icon) =>
        find.descendant(of: map, matching: find.byIcon(icon));

    await tap(tester, pin(Icons.place));
    expect(find.text('Praga'), findsOneWidget);
    await tester.tapAt(const Offset(200, 5));
    await tester.pumpAndSettle();
    expect(sent, isEmpty);

    await tap(tester, pin(Icons.place));
    await tap(tester, find.text('Share'));
    expect(sent.single['text'], 'Kino\n${_link}52.24000,21.03000');

    await tap(tester, pin(Icons.place));
    await tap(tester, find.text('Save'));
    expect(find.text('Save: Kino'), findsOneWidget);
    await tester.tapAt(const Offset(200, 5));
    await tester.pumpAndSettle();

    await tap(tester, pin(Icons.trip_origin));
    expect(find.text('Save'), findsNothing, reason: 'you will not stay there');
    await tap(tester, find.text('Share'));
    expect(sent.last['title'], 'Location');
  });

  testWidgets('without a share sheet the link is copied', (tester) async {
    await start(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await tester.longPressAt(tester.getCenter(find.byType(FlutterMap)));
    await tester.pumpAndSettle();
    await tap(tester, find.text('Share'));
    expect(copied, startsWith('Wolska 117\n$_link'));
    expect(find.text('Copied'), findsOneWidget);
    expect(sent, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
