import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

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
      expect(find.byIcon(Icons.arrow_drop_up), findsNothing);
      expect(await planner.locate(), katowice.position);
      final moves = planner.focusRevision;

      fixes.add(Fix(home.position, heading: 90));
      await tester.pumpAndSettle();
      expect(planner.focusRevision, moves, reason: 'the map is left alone');
      expect(await planner.locate(), home.position);
      await tap(tester, find.byTooltip('My location'));
      expect(shown(tester).contains(home.position), isTrue);
      expect(find.bySemanticsLabel('My location'), findsWidgets);
      expect(find.byIcon(Icons.arrow_drop_up), findsOneWidget);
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
      const channel = MethodChannel('osm_transit_planner/calendar');
      Map<Object?, Object?>? sent;
      bool? opened = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        sent = call.arguments as Map<Object?, Object?>;
        return opened;
      });
      await add(tester, locale: const Locale('pl'));
      expect(sent!['title'], 'Podróż do: Idzikowskiego 4');
      expect(sent!['start'], isA<int>());
      expect(sent!['end']! as int, greaterThan(sent!['start']! as int));
      final text = sent!['description']! as String;
      expect(text, contains('Wysiądź na przystanku:'));
      expect(text, contains('w kierunku:'));
      expect(text, contains('Pieszo'));
      expect(text, contains('Przyjazd: Idzikowskiego 4 o '));
      expect(find.byType(SnackBar), findsNothing);

      opened = null;
      await tap(tester, find.byIcon(Icons.event));
      expect(find.textContaining('Nie znaleziono'), findsOneWidget);
    });

    testWidgets('a walk is planned to start or to end at a time', (
      tester,
    ) async {
      const channel = MethodChannel('osm_transit_planner/calendar');
      Map<Object?, Object?>? sent;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        sent = call.arguments as Map<Object?, Object?>;
        return true;
      });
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
        await tap(tester, find.text('Add to calendar'));
        expect(sent!['start'], start.millisecondsSinceEpoch);
        expect(sent!['end'], end.millisecondsSinceEpoch);
      }

      await expectEvent(fixedNow);
      expect(sent!['title'], 'Trip to Idzikowskiego 4');
      expect(sent!['description'], startsWith('Walk '));

      await tap(tester, find.text('Leave now'));
      await tap(tester, find.text('Arrive by'));
      await tap(tester, find.text('Done'));
      expect(find.textContaining('Arrive by '), findsOneWidget);
      await expectEvent(planner.time!.subtract(walk));

      await planner.setTime(
        fixedNow.add(const Duration(days: 1)),
        arrive: false,
      );
      await tester.pumpAndSettle();
      await expectEvent(fixedNow.add(const Duration(days: 1)));
    });

    testWidgets('elsewhere it is the Google Calendar page', (tester) async {
      final real = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = real);
      final launcher = FakeLauncher();
      UrlLauncherPlatform.instance = launcher;
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      await add(tester, locale: const Locale('en'));
      debugDefaultTargetPlatformOverride = null;
      final uri = Uri.parse(launcher.opened.single);
      expect(uri.host, 'calendar.google.com');
      expect(uri.queryParameters['text'], 'Trip to Idzikowskiego 4');
      expect(
        uri.queryParameters['dates'],
        matches(RegExp(r'^\d{8}T\d{6}Z/\d{8}T\d{6}Z$')),
      );
      expect(uri.queryParameters['details'], contains('Get off at'));
    });
  });
}
