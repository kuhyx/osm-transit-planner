import 'dart:async';

import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/ui/saved_page.dart';
import 'package:osm_transit_planner/ui/stages_panel.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake.dart';
import 'stages_fake.dart';

/// What the app would load at its next start.
Future<SavedTrips> _reloaded() async =>
    SavedTrips(await SharedPreferences.getInstance());

/// Clock time in Warsaw in December, which is an hour ahead of UTC.
DateTime _at(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 1, minute).toLocal();

Journey _journey({DateTime? leave, DateTime? arrive}) => Journey([
  Stage(
    from: home,
    to: work,
    mode: TravelMode.walk,
    stay: const Duration(minutes: 30),
    leave: leave,
  ),
  Stage(from: work, to: pub, mode: TravelMode.car, arrive: arrive),
]);

Finder _chip(String text) => find.widgetWithText(ActionChip, text);

void main() {
  late FakeServer server;
  setUpAll(loadZones);
  setUp(() => server = FakeServer());

  group('a trip whose times are over', () {
    // It is Wednesday the 23rd, 20:25.
    test('is for the first day that has all of them ahead', () {
      final moved = _journey(
        leave: _at(21, 20),
        arrive: _at(21, 21),
      ).upcoming(fixedNow);
      // At 21:00 today it could still be reached, but not left for at 20:00.
      expect(moved.stages.first.leave, _at(24, 20));
      expect(moved.stages.last.arrive, _at(24, 21));
      expect(moved.stages.first.stay.inMinutes, 30);
    });

    test('stays as it is while one is ahead, or without any', () {
      for (final journey in [
        _journey(leave: _at(23, 20), arrive: _at(23, 21)),
        _journey(),
      ]) {
        expect(journey.upcoming(fixedNow), same(journey));
      }
    });

    test('keeps the clock time when the clocks change', () {
      final summer = DateTime.utc(2026, 10, 24, 10).toLocal();
      expect(
        _journey(arrive: summer).upcoming(DateTime.utc(2026, 10, 25)).times,
        [(DateTime.utc(2026, 10, 25, 11).toLocal(), 'Europe/Warsaw')],
      );
    });
  });

  test('trips are kept, replaced, removed and brought back', () async {
    final trips = (await fakePlanner(server)).trips;
    expect(trips.all, isEmpty);
    final timed = _journey(leave: _at(24, 12), arrive: _at(24, 13, 45));
    final first = await trips.put(timed);
    final second = await trips.put(_journey());
    expect([for (final t in trips.all) t.id], [second, first]);

    final loaded = (await _reloaded()).find(first)!;
    expect(loaded.isLike(timed), isTrue);
    expect(loaded.isLike(_journey()), isFalse);
    expect(loaded.journey.times, timed.times);
    expect(loaded.journey.stages.first.stay.inMinutes, 30);
    expect(loaded.journey.stages.last.mode, TravelMode.car);
    expect(loaded.journey.stages.last.to, pub);

    expect(await trips.put(_journey(), id: first), first);
    expect([for (final t in trips.all) t.id], [second, first]);
    expect(trips.find(first)!.journey.times, isEmpty);

    final before = trips.all;
    await trips.remove(before.first);
    expect((await _reloaded()).all.single.id, first);
    await trips.restore(before);
    expect((await _reloaded()).all, hasLength(2));
    expect(trips.find(null), isNull);
  });

  testWidgets('a trip is saved, changed and let go of', (tester) async {
    final planner = await staged(tester, server);
    await tap(tester, _chip('Save'));
    expect(find.widgetWithText(SnackBar, 'Saved'), findsOneWidget);
    expect(planner.trips.all, hasLength(1));

    await planner.changeJourney(planner.journey!.withMode(1, TravelMode.bike));
    await tester.pumpAndSettle();
    await tap(tester, _chip('Update'));
    expect(_chip('Saved'), findsOneWidget);
    TravelMode mode() => planner.trips.all.single.journey.stages.last.mode;
    expect(mode(), TravelMode.bike);
    await tap(tester, find.text('Undo'));
    expect(mode(), TravelMode.car);
    await tap(tester, _chip('Update'));

    await tap(tester, _chip('Saved'));
    expect(find.text('Deleted: Wolska 117 → Szramka'), findsOneWidget);
    expect((await _reloaded()).all, isEmpty);
    expect(_chip('Save'), findsOneWidget);
    await tap(tester, find.text('Undo'));
    expect(_chip('Saved'), findsOneWidget);

    // The way back is another trip.
    await planner.swap();
    await tester.pumpAndSettle();
    await tap(tester, _chip('Save'));
    expect(planner.trips.all, hasLength(2));
  });

  testWidgets('a saved trip is opened, or deleted, from the list', (
    tester,
  ) async {
    final planner = await fakePlanner(server);
    await planner.trips.put(_journey());
    await planner.trips.put(_journey(arrive: _at(21, 13, 45)));
    await pumpApp(tester, planner);

    await tap(tester, find.byTooltip('Saved'));
    expect(find.text('Trips'), findsOneWidget);
    expect(find.text('Wolska 117 → Szramka'), findsNWidgets(2));
    expect(find.text('via Idzikowskiego 4'), findsOneWidget);
    await expectWcagAaa(tester);
    await tap(tester, find.text('Mon 21.12 · via Idzikowskiego 4'));
    expect(find.byType(SavedPage), findsNothing);
    expect(find.byType(StagesPanel), findsOneWidget);
    expect(find.text('Moved: Thu 24.12').hitTestable(), findsOneWidget);
    expect(planner.journey!.stages.last.arrive, _at(24, 13, 45));
    expect(planner.plan!.missing, isEmpty);
    expect((planner.from, planner.to), (home, pub));
    // The list still has the old day.
    expect(_chip('Update'), findsOneWidget);

    await closeSheet(tester);
    await tap(tester, find.byTooltip('Saved'));
    await tap(tester, find.text('via Idzikowskiego 4'));
    expect(planner.journey!.times, isEmpty);
    expect(_chip('Saved'), findsOneWidget);

    await closeSheet(tester);
    await tap(tester, find.byTooltip('Saved'));
    await tap(tester, find.byTooltip('Delete').last);
    expect(planner.trips.all, hasLength(1));
    await tap(tester, find.text('Undo'));
    expect(planner.trips.all, hasLength(2));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('Trips'));
    expect(_chip('Saved'), findsOneWidget);
  });

  group('where the device is', () {
    Future<Planner> fromHere(WidgetTester tester) async {
      final planner = await planned(
        tester,
        server,
        size: tall,
        here: katowice.position,
      );
      await planner.setFrom((await planner.myLocation('Location'))!);
      await planner.addStage(pub);
      await tester.pumpAndSettle();
      return planner;
    }

    testWidgets('is saved as its address', (tester) async {
      final planner = await fromHere(tester);
      await tap(tester, _chip('Save'));
      final saved = planner.trips.all.single.journey.stages.first.from;
      expect(saved.name, isNot('Location'));
      expect(saved.kind, PlaceKind.pin);
      expect(saved.position, katowice.position);
      expect(planner.from!.name, saved.name);
      expect(server.queries('reverse-geocode'), hasLength(1));
    });

    testWidgets('is a pin when nobody knows the address', (tester) async {
      server.broken.add('reverse-geocode');
      final planner = await fromHere(tester);
      await tap(tester, _chip('Save'));
      expect(planner.trips.all.single.journey.stages.first.from.name, 'Pin');
    });

    testWidgets('is asked for once, however often one taps', (tester) async {
      final planner = await fromHere(tester);
      final gate = server.gate = Completer();
      await tester.tap(_chip('Save'));
      await tester.tap(_chip('Save'));
      gate.complete();
      await tester.pumpAndSettle();
      expect(planner.trips.all, hasLength(1));
      expect(server.queries('reverse-geocode'), hasLength(1));
    });

    testWidgets('does not matter once the stages are gone', (tester) async {
      final planner = await fromHere(tester);
      final gate = server.gate = Completer();
      await tester.tap(_chip('Save'));
      unawaited(planner.changeJourney(planner.journey!.remove(1)));
      gate.complete();
      await tester.pumpAndSettle();
      expect(planner.journey, isNull);
      expect(planner.trips.all, isEmpty);
    });
  });

  testWidgets('says it in Polish', (tester) async {
    final planner = await staged(tester, server, locale: const Locale('pl'));
    await tap(tester, _chip('Zapisz'));
    await planner.trips.put(_journey(arrive: _at(25, 17)));
    await tap(tester, find.byTooltip('Zapisane'));
    expect(find.text('Podróże'), findsOneWidget);
    expect(find.text('Miejsca'), findsOneWidget);
    expect(find.text('pt. 25.12 · przez: Idzikowskiego 4'), findsOneWidget);
  });
}
