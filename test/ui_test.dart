import 'dart:async';
import 'dart:convert';

import 'package:design_system/design_system.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/map_view.dart';
import 'package:osm_transit_planner/ui/results_panel.dart';
import 'package:osm_transit_planner/ui/trip_details.dart';

import 'fake.dart';

void main() {
  late FakeServer server;

  setUp(() => server = FakeServer());

  group('results', () {
    testWidgets('phone, Polish: cards read like the screenshots', (
      tester,
    ) async {
      final planner = await planned(
        tester,
        server,
        size: phone,
        locale: const Locale('pl'),
      );
      expect(find.text('Transport publiczny'), findsOneWidget);
      expect(find.text('20:26 – 21:14'), findsOneWidget);
      expect(find.text('Odjazd: 20:28 z: Elekcyjna 03'), findsOneWidget);
      expect(find.text('Według rozkładu'), findsWidgets);
      expect(find.byType(AppSheet), findsOneWidget);
      planner.openDetails(planner.options.first);
      await tester.pumpAndSettle();
      expect(find.byType(AppSheet), findsOneWidget);
    });

    testWidgets('wide: hint first, then the panel beside the map', (
      tester,
    ) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner, size: desktop);
      expect(find.textContaining('Search for a destination'), findsOneWidget);
      unawaited(planner.setFrom(home));
      unawaited(planner.setTo(work));
      await tester.pumpAndSettle();
      expect(find.byType(ResultsPanel), findsOneWidget);
      expect(tester.getTopLeft(find.byType(MapView)).dx, 420);
    });

    testWidgets('tabs switch to the street modes', (tester) async {
      final planner = await planned(tester, server);
      await tap(tester, find.byIcon(Icons.directions_car).first);
      expect(planner.mode, TravelMode.car);
      expect(find.textContaining(' km'), findsOneWidget);
      final revision = planner.focusRevision;
      await tap(tester, find.textContaining(' km'));
      expect(planner.focusRevision, revision + 1);
      planner
        ..direct = {}
        ..setMode(TravelMode.walk);
      await tester.pumpAndSettle();
      expect(find.text('No route found'), findsOneWidget);
    });

    testWidgets('error, retry, empty, refresh', (tester) async {
      server.broken.addAll(['plan', 'direct']);
      await planned(tester, server);
      expect(find.textContaining('Could not load'), findsOneWidget);
      server.broken.clear();
      server.transit = '{"itineraries":[]}';
      await tap(tester, find.text('Try again'));
      expect(find.textContaining('No connections'), findsOneWidget);
      server.transit = fixture('plan_katowice.json');
      await tap(tester, find.byTooltip('Refresh'));
      expect(find.text('FlixBus N1316'), findsWidgets);
    });

    testWidgets('progress, later trips of the same way, more pages', (
      tester,
    ) async {
      final planner = await planned(tester, server);
      // The same trips again, 20 minutes later.
      final page = fixtureMap('plan_warsaw.json');
      final later = jsonEncode(page)
          .replaceAllMapped(RegExp(r'T19:(\d\d):00Z|T20:([0-3]\d):00Z'), (m) {
            final minutes = m[1] == null
                ? 60 + int.parse(m[2]!)
                : int.parse(m[1]!);
            final t = DateTime.utc(2026, 1, 1, 19, minutes + 20);
            return 'T${t.toIso8601String().substring(11, 19)}Z';
          });
      server
        ..transit = later
        ..gate = Completer<void>();
      await tester.scrollUntilVisible(
        find.text('Later'),
        200,
        scrollable: find
            .descendant(
              of: find.byType(ResultsPanel),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.tap(find.text('Later'));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      server.gate!.complete();
      await tester.pumpAndSettle();
      expect(planner.options.first.trips, hasLength(2));
      await tester.drag(find.byType(ResultsPanel), const Offset(0, 3000));
      await tester.pumpAndSettle();
      expect(find.text('Also at 20:48'), findsOneWidget);
      await tap(tester, find.text('Earlier'));
      expect(server.plans.last['pageCursor'], isNotEmpty);

      // The later run can be opened from the details.
      await tap(tester, find.text('Departs 20:28 from Elekcyjna 03'));
      await tap(tester, find.widgetWithText(ActionChip, '20:46'));
      expect(planner.details, planner.options.first.trips.last);
    });

    testWidgets('time chip', (tester) async {
      final planner = await planned(tester, server);
      await tap(tester, find.text('Leave now'));
      await tap(tester, find.byIcon(Icons.calendar_today));
      await tap(tester, find.text('24'));
      await tap(tester, find.text('OK'));
      expect(find.text('Thu 24.12'), findsOneWidget);
      await tap(tester, find.text('20:25'));
      await tap(tester, find.text('OK'));
      await tap(tester, find.text('Done'));
      expect(planner.time!.toUtc(), DateTime.utc(2026, 12, 24, 19, 25));
      expect(find.text('Depart at 20:25 (Thu)'), findsOneWidget);

      await tap(tester, find.text('Depart at 20:25 (Thu)'));
      await tap(tester, find.text('Arrive by'));
      await tap(tester, find.text('Done'));
      expect(server.plans.last['arriveBy'], 'true');

      await tap(tester, find.text('Arrive by 20:25 (Thu)'));
      await tap(tester, find.text('Leave now'));
      await tap(tester, find.text('Done'));
      expect(planner.time, isNull);

      final asked = server.requests.length;
      await tap(tester, find.text('Leave now'));
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(server.requests.length, asked);
    });

    testWidgets('vehicle chip', (tester) async {
      final planner = await planned(tester, server);
      await tap(tester, find.text('All vehicles'));
      for (final name in ['Train', 'Bus', 'Coach', 'Ferry', 'Plane']) {
        await tap(tester, find.widgetWithText(FilterChip, name));
      }
      await tap(tester, find.text('Wheelchair accessible'));
      await tap(tester, find.text('Done'));
      expect(planner.vehicles, {Vehicle.subway, Vehicle.tram});
      expect(planner.wheelchair, isTrue);

      await tap(tester, find.text('Subway +1'));
      await tap(tester, find.widgetWithText(FilterChip, 'Tram'));
      await tap(tester, find.widgetWithText(FilterChip, 'Subway'));
      final done = find.widgetWithText(FilledButton, 'Done');
      expect(tester.widget<FilledButton>(done).onPressed, isNull);
      await tap(tester, find.widgetWithText(FilterChip, 'Bus'));
      await tap(tester, done);
      expect(planner.vehicles, {Vehicle.bus});

      final asked = server.requests.length;
      await tap(tester, find.widgetWithText(ActionChip, 'Bus'));
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(server.requests.length, asked);
    });

    testWidgets('order chip', (tester) async {
      final planner = await planned(tester, server);
      await tap(tester, find.text('Departure time'));
      await tap(tester, find.text('Shortest trip'));
      expect(planner.order, TripOrder.fastest);
    });
  });

  group('details', () {
    testWidgets('steps, stops, next departures, copy, back', (tester) async {
      final planner = await planned(tester, server);
      // One more tram 13 the same way.
      final board = fixtureMap('stoptimes.json');
      final rows = board['stopTimes'] as List;
      server.stopTimes = jsonEncode(board)
          .replaceFirst('"headsign":"Rogalińska"', '"headsign":"Wojnicka"');
      expect(rows, isNotEmpty);
      await tap(tester, find.text('Departs 20:28 from Elekcyjna 03'));
      expect(find.byType(TripDetails), findsOneWidget);
      expect(find.text('Wolska 117'), findsNWidgets(2));
      expect(find.text('Wojnicka'), findsOneWidget);
      expect(find.text('Also at 20:34'), findsOneWidget);
      expect(find.textContaining('Transfer · Walk'), findsOneWidget);

      expect(find.text('PKP Wola (Wolska) 03'), findsNothing);
      await tap(tester, find.byIcon(Icons.expand_more).first);
      expect(find.text('PKP Wola (Wolska) 03'), findsOneWidget);
      await tap(tester, find.byIcon(Icons.expand_less));

      final revision = planner.focusRevision;
      await tap(tester, find.textContaining('Transfer · Walk'));
      expect(planner.focusRevision, revision + 1);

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
      await tester.drag(find.byType(TripDetails), const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Copy trip'));
      expect(copied, startsWith('Wolska 117 → Idzikowskiego 4\n20:26 – 21:14'));
      expect(
        copied,
        contains('20:28 Elekcyjna 03 – Tram 13 – 20:39 Kino Femina 05'),
      );

      await tap(tester, find.byTooltip('Back'));
      expect(find.byType(ResultsPanel), findsOneWidget);
      planner.openDetails(planner.options.first);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(planner.details, isNull);
    });

    testWidgets('platform and alerts; no board is no problem', (tester) async {
      server.broken.add('stoptimes');
      final page = fixtureMap('plan_katowice.json');
      final legs = ((page['itineraries'] as List).first as Map)['legs'] as List;
      (legs[1] as Map)['alerts'] = [
        {'headerText': 'Track works'},
      ];
      ((legs[3] as Map)['from'] as Map).remove('stopId');
      server.transit = jsonEncode(page);
      final planner = await planned(tester, server);
      planner.openDetails(planner.options.first);
      await tester.pumpAndSettle();
      expect(find.text('Platform 3 t. 4'), findsOneWidget);
      expect(find.text('⚠ Track works'), findsOneWidget);
      expect(find.textContaining('Also at'), findsNothing);
      await tap(tester, find.text('Warszawa Centralna'));
      expect(find.textContaining('Could not load'), findsOneWidget);
      await tap(tester, find.byTooltip('Close'));
      await tap(tester, find.text('Krakow, MDA Bus Station'));
      expect(find.textContaining('Could not load'), findsOneWidget);
    });

    testWidgets('departure board', (tester) async {
      final planner = await planned(tester, server);
      planner.openDetails(planner.options.first);
      await tester.pumpAndSettle();
      server.gate = Completer<void>();
      await tester.tap(find.text('Elekcyjna 03'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      server.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Metro Młociny'), findsWidgets);
      await tap(tester, find.byTooltip('Close'));
      server.stopTimes = '{"stopTimes":[]}';
      await tap(tester, find.text('Elekcyjna 03'));
      expect(find.text('No departures'), findsOneWidget);
    });
  });

  testWidgets('status: on time, late, early, cancelled', (tester) async {
    Widget status(int minutes, {bool cancelled = false}) => StatusText(
      realTime: true,
      cancelled: cancelled,
      delay: Duration(minutes: minutes),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Column(
          children: [
            status(0),
            status(4),
            status(-2),
            status(0, cancelled: true),
          ],
        ),
      ),
    );
    for (final text in ['On time', '4 min late', '2 min early', 'Cancelled']) {
      expect(find.text(text), findsOneWidget);
    }
  });

  testWidgets('every vehicle has its own icon and colour', (tester) async {
    expect(Vehicle.values.map(vehicleIcon).toSet(), hasLength(7));
    expect(Vehicle.values.map(vehicleColor).toSet(), hasLength(7));
    await tester.pumpWidget(
      const MaterialApp(
        home: LineBadge(Line(vehicle: Vehicle.ferry, label: 'F1')),
      ),
    );
    expect(find.text('F1'), findsOneWidget);
  });
}
