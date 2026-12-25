import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/option_sheets.dart';
import 'package:osm_transit_planner/ui/results_panel.dart';
import 'package:osm_transit_planner/ui/stages_panel.dart';
import 'package:osm_transit_planner/ui/trip_details.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake.dart';

const _pub = Place(
  name: 'Szramka',
  position: LatLng(52.21, 21),
  tz: 'Europe/Warsaw',
);

/// Answers as downloaded timetables do.
class _Offline extends Transitous {
  new(super._http);

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) async {
    final page = await super.plan(query, cursor: cursor);
    return PlanPage(trips: page.trips, offline: true);
  }
}

const _addAll = 'Add all stages to calendar';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  /// On foot from home to work, then by car to the pub.
  Future<Planner> staged(
    WidgetTester tester, {
    Locale locale = const Locale('en'),
  }) async {
    final planner = await planned(tester, server, locale: locale);
    planner.setMode(TravelMode.walk);
    await planner.addStage(_pub);
    await planner.changeJourney(planner.journey!.withMode(1, TravelMode.car));
    await tester.pumpAndSettle();
    return planner;
  }

  testWidgets('a stage is added, changed and removed', (tester) async {
    final planner = await staged(tester);
    expect(find.byType(StagesPanel), findsOneWidget);
    expect(find.text('Wolska 117 → Idzikowskiego 4'), findsOneWidget);
    expect(find.text('Idzikowskiego 4 → Szramka'), findsOneWidget);
    expect(planner.stops, [work]);
    expect(find.byIcon(Icons.adjust), findsOneWidget);

    await tap(tester, find.widgetWithText(ActionChip, 'Car'));
    await tap(tester, find.widgetWithText(MenuItemButton, 'Bike'));
    expect(planner.journey!.stages.last.mode, TravelMode.bike);

    await tap(tester, find.text('No stay'));
    await tap(tester, find.widgetWithText(MenuItemButton, 'Stay: 30 min'));
    expect(planner.journey!.stages.first.stay.inMinutes, 30);

    await tap(tester, find.byTooltip('More').first);
    await tap(tester, find.text('Remove stage'));
    expect(planner.journey, isNull);
    expect((planner.from, planner.to), (work, _pub));
    expect(planner.mode, TravelMode.bike);
    expect(find.byType(ResultsPanel), findsOneWidget);
  });

  testWidgets('a ride opens with the ends of its stage', (tester) async {
    final planner = await staged(tester);
    await planner.changeJourney(
      planner.journey!.withMode(0, TravelMode.transit),
    );
    await tester.pumpAndSettle();
    expect(find.text('All vehicles'), findsOneWidget);
    await tap(tester, find.text('Wolska 117 → Idzikowskiego 4'));
    expect(find.byType(TripDetails), findsOneWidget);
    expect((planner.start, planner.end), (home, work));
    await tap(tester, find.byTooltip('Back'));
    expect(find.byType(StagesPanel), findsOneWidget);
    expect(planner.end, _pub);
  });

  testWidgets('all stages go to the calendar as separate events', (
    tester,
  ) async {
    bool? opened = true;
    final sent = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('osm_transit_planner/calendar'),
      (call) async {
        sent.add(call);
        return opened;
      },
    );
    await staged(tester, locale: const Locale('pl'));
    // Below the edge of the screen: it moves up only when drawn again.
    Future<void> addAll() async {
      final button = find.text('Dodaj wszystkie etapy do kalendarza');
      await tester.ensureVisible(button);
      await tester.pumpAndSettle();
      await tap(tester, button);
    }

    await addAll();
    expect(sent.single.method, 'addAll');
    final events = (jsonDecode(sent.single.arguments as String) as List)
        .cast<Map<String, dynamic>>();
    expect(events.map((e) => e['title']), [
      'Pieszo do: Idzikowskiego 4',
      'Samochód do: Szramka',
    ]);
    expect(events[1]['start'], events[0]['end']);

    await tap(tester, find.byTooltip('Dodaj do kalendarza').last);
    expect(sent.last.method, 'add');
    opened = null;
    await addAll();
    expect(find.textContaining('Zaktualizuj'), findsOneWidget);
  });

  testWidgets('one more place turns a trip into stages', (tester) async {
    final planner = await planned(tester, server);
    final at = fixedNow.add(const Duration(minutes: 5));
    await planner.setTime(at, arrive: false);
    await tester.pumpAndSettle();
    await tap(tester, find.text('Add stage'));
    expect(find.text('Where next?'), findsOneWidget);
    await type(tester, 'dworzec');
    await tap(tester, find.text('Dworzec Centralny'));
    expect(find.byType(StagesPanel), findsOneWidget);
    expect(planner.journey!.leave, at);
    expect(planner.journey!.stages.map((s) => s.mode), [
      TravelMode.transit,
      TravelMode.transit,
    ]);
    // The recorded trips all leave before the first stage ends.
    expect(find.textContaining('No connections'), findsOneWidget);
    expect(find.text(_addAll), findsNothing);
    expect(find.byTooltip('Add to calendar'), findsOneWidget);

    await tap(tester, find.text('Add stage'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(planner.journey!.stages, hasLength(2));
  });

  testWidgets('a stage goes by way of one more place', (tester) async {
    final planner = await staged(tester);
    await tap(tester, find.byTooltip('More').last);
    await tap(tester, find.text('Stop on the way'));
    await type(tester, 'dworzec');
    await tap(tester, find.text('Dworzec Centralny'));
    expect(find.text('Idzikowskiego 4 → Dworzec Centralny'), findsOneWidget);
    expect(find.text('Dworzec Centralny → Szramka'), findsOneWidget);
    expect(planner.stops, hasLength(2));
    expect(find.byIcon(Icons.adjust), findsNWidgets(2));

    await tap(tester, find.byTooltip('More').first);
    await tap(tester, find.text('Stop on the way'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(planner.stops, hasLength(2));
  });

  testWidgets('the last stage left keeps the time to arrive', (tester) async {
    final planner = await staged(tester);
    final at = fixedNow.add(const Duration(days: 1));
    await planner.changeJourney(planner.journey!.withTimes(arrive: at));
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('More').last);
    await tap(tester, find.text('Remove stage'));
    expect((planner.journey, planner.time), (null, at));
    expect(planner.arriveBy, isTrue);
    expect((planner.from, planner.to), (home, work));

    await planner.addStage(_pub);
    expect(planner.journey!.arrive, at);
    expect(planner.journey!.leave, isNull);
  });

  testWidgets('the start and the arrival have a time each', (tester) async {
    final planner = await staged(tester);
    expect(find.textContaining('20:25 – 22:3'), findsOneWidget);
    expect(find.textContaining('9.2 km'), findsOneWidget);
    Finder chip(String text) => find.widgetWithText(ActionChip, text);
    Finder kind(String text) => find.descendant(
      of: find.byType(SegmentedButton<TimeKind>),
      matching: find.text(text),
    );
    Future<void> pick(String from, String to) async {
      await tap(tester, chip(from));
      await tap(tester, kind(to));
      await tap(tester, find.text('Done'));
    }

    await pick('Arrive at any time', 'Arrive by');
    expect(planner.journey!.arrive!.toUtc(), fixedNow);
    expect(chip('Arrive by 20:25'), findsOneWidget);
    expect(chip('Leave as late as possible'), findsOneWidget);
    expect(find.textContaining('Too little time: you arrive 2 h'), findsOne);

    await pick('Leave as late as possible', 'Depart at');
    expect(planner.journey!.leave!.toUtc(), fixedNow);
    await pick('Depart at 20:25', 'Leave as late as possible');
    expect(planner.journey!.leave, isNull);
    await pick('Arrive by 20:25', 'Arrive at any time');
    expect(planner.journey!.arrive, isNull);
    expect(find.textContaining('Too little time'), findsNothing);

    final asked = planner.journey;
    for (final text in ['Leave now', 'Arrive at any time']) {
      await tap(tester, chip(text));
      expect(kind('Leave now'), text == 'Leave now' ? findsOne : findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
    expect(planner.journey, same(asked));
  });

  testWidgets('time left before a stage is shown', (tester) async {
    final planner = await staged(tester);
    await planner.changeJourney(
      planner.journey!
          .withStay(0, const Duration(minutes: 90))
          .withTimes(
            leave: fixedNow,
            arrive: fixedNow.add(const Duration(hours: 5)),
          ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stay: 1 h 30 min'), findsOneWidget);
    expect(find.textContaining('Spare time: 1 h 1'), findsOneWidget);
    expect(find.textContaining(' · 5 h'), findsOneWidget);
  });

  testWidgets('a stage without a way says so', (tester) async {
    await staged(tester);
    server.direct = '{"direct":[],"itineraries":[]}';
    await tap(tester, find.byTooltip('Refresh'));
    expect(find.text('No route found'), findsOneWidget);
    expect(find.byTooltip('Add to calendar'), findsNothing);
    expect(find.text(_addAll), findsNothing);
  });

  testWidgets('refreshing asks anew; an error can be tried again', (
    tester,
  ) async {
    final planner = await staged(tester);
    final before = server.requests.length;
    await planner.search();
    expect(server.requests, hasLength(before));

    server.broken.add('direct');
    await tap(tester, find.byTooltip('Refresh'));
    expect(server.requests, hasLength(before + 1));
    expect(find.textContaining('Could not load'), findsOneWidget);

    server
      ..broken.clear()
      ..gate = Completer();
    await tester.tap(find.text('Try again'));
    await tester.pump();
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    server.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.text(_addAll), findsOneWidget);
  });

  testWidgets('says when a stage comes from downloaded timetables', (
    tester,
  ) async {
    final planner = await fakePlanner(server, source: _Offline(server.client));
    await pumpApp(tester, planner, size: desktop);
    unawaited(planner.setFrom(home));
    unawaited(planner.setTo(work));
    await tester.pumpAndSettle();
    await planner.addStage(_pub);
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection:'), findsOneWidget);
    await planner.changeJourney(
      planner.journey!.withMode(0, TravelMode.car).withMode(1, TravelMode.walk),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No connection:'), findsNothing);
    expect(find.text('All vehicles'), findsNothing);
  });

  testWidgets('a way by street is shown on the map', (tester) async {
    final planner = await staged(tester);
    final moves = planner.focusRevision;
    await tap(tester, find.text('Idzikowskiego 4 → Szramka'));
    expect(planner.focusRevision, moves + 1);
    expect(planner.focus, planner.plan!.trips[1]!.points);
    expect(find.byType(StagesPanel), findsOneWidget);
  });

  testWidgets('the ends change and swap, the stages stay', (tester) async {
    final planner = await staged(tester);
    await tap(tester, find.byTooltip('Swap start and end'));
    expect(find.text('Szramka → Idzikowskiego 4'), findsOneWidget);
    expect(find.text('Idzikowskiego 4 → Wolska 117'), findsOneWidget);
    expect(planner.journey!.stages.first.mode, TravelMode.car);
    await planner.setFrom(katowice);
    await planner.setTo(_pub);
    await tester.pumpAndSettle();
    expect(find.text('Katowice → Idzikowskiego 4'), findsOneWidget);
    expect(find.text('Idzikowskiego 4 → Szramka'), findsOneWidget);
  });

  testWidgets('elsewhere than on Android stages are added one by one', (
    tester,
  ) async {
    final real = UrlLauncherPlatform.instance;
    addTearDown(() => UrlLauncherPlatform.instance = real);
    final launcher = FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await staged(tester);
    expect(find.text(_addAll), findsNothing);
    await tap(tester, find.byTooltip('Add to calendar').last);
    debugDefaultTargetPlatformOverride = null;
    final uri = Uri.parse(launcher.opened.single);
    expect(uri.queryParameters['text'], 'Car to Szramka');
  });
}
