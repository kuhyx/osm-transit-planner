import 'dart:async';

import 'package:calendar_handoff/calendar_handoff.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/calendar_fix.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/trip_details.dart';

import 'fake.dart';

void main() {
  late FakeServer server;

  setUp(() => server = FakeServer());

  group('position', () {
    LatLngBounds shown(WidgetTester tester) =>
        MapCamera.of(tester.element(find.byType(TileLayer))).visibleBounds;

    testWidgets('the map opens where you are and the dot follows', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final fixes = StreamController<Fix>();
      final planner = await fakePlanner(
        server,
        track: ({required ask}) => fixes.stream,
      );
      await pumpApp(tester, planner);
      expect(find.byType(CircleLayer), findsNothing);

      fixes.add(Fix(katowice.position, accuracy: 30));
      await tester.pumpAndSettle();
      expect(shown(tester).contains(katowice.position), isTrue);
      expect(find.byType(CircleLayer), findsOneWidget);
      expect(await planner.locate(), katowice.position);

      await tester.drag(find.byType(FlutterMap), const Offset(0, 200));
      fixes.add(Fix(home.position, heading: 90));
      await tester.pumpAndSettle();
      expect(
        shown(tester).contains(home.position),
        isFalse,
        reason: 'the map is left alone',
      );
      expect(await planner.locate(), home.position);
      await tap(tester, find.byTooltip('Location'));
      expect(shown(tester).contains(home.position), isTrue);
      expect(
        tester.getSemantics(find.byType(FloatingActionButton)),
        isSemantics(tooltip: 'Location', isButton: true),
      );
      handle.dispose();
    });

    testWidgets('a planned trip stays on screen', (tester) async {
      final fixes = StreamController<Fix>();
      final planner = await fakePlanner(
        server,
        track: ({required ask}) => fixes.stream,
      );
      await pumpApp(tester, planner);
      await planner.setTo(home);
      await tester.pumpAndSettle();
      fixes.add(Fix(katowice.position));
      await tester.pumpAndSettle();
      expect(planner.focus, [home.position]);
    });

    testWidgets('nothing is followed while hidden; asks only once', (
      tester,
    ) async {
      final asked = <bool>[];
      var stopped = 0;
      final planner = await fakePlanner(
        server,
        track: ({required ask}) {
          asked.add(ask);
          return StreamController<Fix>(onCancel: () => stopped++).stream;
        },
      );
      await pumpApp(tester, planner);
      [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ].forEach(tester.binding.handleAppLifecycleStateChanged);
      expect(asked, [true, false]);
      expect(stopped, 1);
      await tester.pumpWidget(const SizedBox());
      expect(stopped, 2);
    });

    testWidgets('location switched on later is followed after a tap', (
      tester,
    ) async {
      var on = false;
      final planner = await fakePlanner(
        server,
        here: home.position,
        track: ({required ask}) =>
            on ? Stream.value(Fix(home.position)) : const Stream.empty(),
      );
      await pumpApp(tester, planner);
      expect(planner.here, isNull);
      on = true;
      await tap(tester, find.byTooltip('Location'));
      await tester.pumpAndSettle();
      expect(planner.here?.position, home.position);
    });
  });

  group('calendar', () {
    Future<void> add(WidgetTester tester, {required Locale locale}) async {
      final planner = await planned(tester, server, locale: locale);
      planner.openDetails(planner.selected!);
      await tester.pumpAndSettle();
      final button = find.byIcon(Icons.event);
      await tester.scrollUntilVisible(
        button,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tap(tester, button);
    }

    testWidgets('Android opens the calendar with the trip filled in', (
      tester,
    ) async {
      Map<String, dynamic>? sent;
      bool? opened = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        calendarHandoffChannel,
        (call) async {
          sent = handed(call).single;
          return opened;
        },
      );
      // No app store: nothing to offer beside the toast.
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        calendarFixChannel,
        (call) async => null,
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          calendarFixChannel,
          null,
        ),
      );
      await add(tester, locale: const Locale('pl'));
      expect(sent!['title'], '→ Idzikowskiego 4');
      expect(sent!['start'], isA<int>());
      expect(sent!['end']! as int, greaterThan(sent!['start']! as int));
      final text = sent!['description']! as String;
      expect(text, contains('20:39 Kino Femina 05'));
      expect(text, contains('→ Wojnicka'));
      expect(text, contains('Pieszo'));
      expect(text, matches(RegExp(r'⚑ \d\d:\d\d Idzikowskiego 4')));
      expect(find.byType(SnackBar), findsNothing);

      opened = null;
      await tap(tester, find.byIcon(Icons.event));
      expect(find.text('Kalendarz ✗'), findsOneWidget);
      // Without the store nothing can be done about it here.
      expect(find.byType(SnackBarAction), findsNothing);
    });

    for (final (fix, button) in [
      ('install', 'Install'),
      ('update', 'Update'),
    ]) {
      testWidgets('a calendar to $fix has a button for it', (tester) async {
        final asked = <String>[];
        tester.binding.defaultBinaryMessenger
          ..setMockMethodCallHandler(
            calendarHandoffChannel,
            (call) async => false,
          )
          ..setMockMethodCallHandler(calendarFixChannel, (call) async {
            asked.add(call.method);
            return call.method == 'fix' ? fix : null;
          });
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            calendarFixChannel,
            null,
          ),
        );
        await add(tester, locale: const Locale('en'));
        await tap(tester, find.text(button));
        expect(asked, ['fix', 'store']);
      });
    }

    testWidgets('a walk is planned to start or to end at a time', (
      tester,
    ) async {
      Map<String, dynamic>? sent;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        calendarHandoffChannel,
        (call) async {
          sent = handed(call).single;
          return true;
        },
      );
      final planner = await planned(tester, server);
      planner.setMode(TravelMode.walk);
      await tester.pumpAndSettle();
      final walk = planner.direct[TravelMode.walk]!.duration;
      Future<void> expectEvent(DateTime start) async {
        const s = S('en');
        final zone = planner.from!.tz;
        final end = start.add(walk);
        expect(
          find.textContaining(
            '${s.clock(start, zone, now: fixedNow)} – '
            '${s.clock(end, zone, now: fixedNow)}',
          ),
          findsOneWidget,
        );
        await tap(tester, find.text('Calendar'));
        expect(sent!['start'], start.millisecondsSinceEpoch);
        expect(sent!['end'], end.millisecondsSinceEpoch);
      }

      await expectEvent(fixedNow);
      expect(sent!['title'], '→ Idzikowskiego 4');
      expect(sent!['description'], startsWith('Walk '));

      await tap(tester, find.text('Now'));
      await tap(tester, find.text('Arrive'));
      await tap(tester, find.text('Done'));
      expect(find.textContaining(RegExp(r'Arrive \d')), findsOneWidget);
      await expectEvent(planner.time!.subtract(walk));

      await planner.setTime(
        fixedNow.add(const Duration(days: 1)),
        arrive: false,
      );
      await tester.pumpAndSettle();
      await expectEvent(fixedNow.add(const Duration(days: 1)));
    });

    testWidgets('elsewhere there is no button for it', (tester) async {
      // kuhy, 2026-12-26: "ALL my existing AND future apps should use MY own
      // calendar app", which is on Android; so no page of Google Calendar.
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      final planner = await planned(tester, server);
      planner.openDetails(planner.selected!);
      await tester.pumpAndSettle();
      expect(find.byType(TripDetails), findsOneWidget);
      expect(find.byIcon(Icons.event, skipOffstage: false), findsNothing);
      debugDefaultTargetPlatformOverride = null;
    });
  });
}
