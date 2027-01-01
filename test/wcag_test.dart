import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart';
import 'stages_fake.dart';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  for (final size in [phone, desktop]) {
    final name = size == phone ? 'phone' : 'wide';

    testWidgets('$name: start, search, no match, error', (tester) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner, size: size);
      await expectWcagAaa(tester);
      await tap(tester, find.text('Destination').first);
      await expectWcagAaa(tester);
      await type(tester, 'wolska');
      await expectWcagAaa(tester);
      server.geocode = '[]';
      await type(tester, 'qqqq');
      await expectWcagAaa(tester);
      server.broken.add('geocode');
      await type(tester, 'zzzz');
      await expectWcagAaa(tester);
    });

    testWidgets('$name: results, sheets, pickers, details', (tester) async {
      final planner = await planned(tester, server, size: size);
      await expectWcagAaa(tester);
      for (final icon in [Icons.schedule, Icons.directions_transit]) {
        await tap(tester, find.widgetWithIcon(ActionChip, icon));
        expect(find.byType(BottomSheet), findsWidgets);
        await expectWcagAaa(tester);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tap(tester, find.widgetWithIcon(ActionChip, Icons.schedule));
      for (final icon in [Icons.calendar_today, Icons.schedule]) {
        await tap(tester, find.widgetWithIcon(OutlinedButton, icon));
        expect(find.text('OK'), findsOneWidget);
        await expectWcagAaa(tester);
        await tap(tester, find.text('OK'));
      }
      await tap(tester, find.text('Done'));
      planner.openDetails(planner.options.first);
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });

    testWidgets('$name: no trips, failed', (tester) async {
      server.broken.addAll(['plan', 'direct']);
      await planned(tester, server, size: size);
      await expectWcagAaa(tester);
      server.broken.clear();
      server.transit = '{"itineraries":[]}';
      await tap(tester, find.text('Retry'));
      await expectWcagAaa(tester);
    });

    testWidgets('$name: saved places, empty and full', (tester) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner, size: size);
      await tap(tester, find.byTooltip('Saved'));
      await expectWcagAaa(tester);
      final list = SavedList(name: 'Kebab', emoji: '🥙', places: const []);
      await planner.saved.addPlace(
        list,
        const SavedPlace(name: 'Efes', position: LatLng(52.23, 21)),
      );
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });

    testWidgets('$name: nearby', (tester) async {
      final planner = await fakePlanner(
        server,
        here: const LatLng(52.2292, 20.9518),
      );
      await pumpApp(tester, planner, size: size);
      await tap(tester, find.byTooltip('Nearby'));
      await expectWcagAaa(tester);
      await tester.enterText(find.byType(TextField), 'restaurant');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await expectWcagAaa(tester);
    });
  }

  testWidgets('stages and saving them', (tester) async {
    final planner = await staged(tester, server);
    await expectWcagAaa(tester);
    planner.setMode(TravelMode.walk);
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
  });
}
