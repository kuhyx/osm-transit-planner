import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart' show FakeServer, fakePlanner, fixedNow;
import 'town.dart';

final Place here = place('My location', at(0), PlaceKind.myLocation);
final Place shop = place('Shop', at(400, 400));
final Place goal = place('Goal', at(9400, 400));

/// A trip that goes on from where the user is once he leaves its way.
void main() {
  late Town town;
  late StreamController<Fix> fixes;
  late Planner planner;
  late DateTime now;
  late List<DateTime?> told;
  String? name;

  setUp(() async {
    town = Town();
    fixes = StreamController();
    now = fixedNow;
    told = [];
    name = 'My location';
    planner =
        await fakePlanner(
            FakeServer(),
            source: town,
            track: ({required ask}) => fixes.stream,
            now: () => now,
          )
          ..hereName = (() => name)
          ..onNewWay = (({missed}) => told.add(missed));
  });

  void on(String name, Future<void> Function(WidgetTester) body) =>
      testWidgets(name, (tester) async {
        // Here, for its timers to run by the clock of the test.
        planner.startTracking();
        await body(tester);
        planner.stopTracking();
      });

  /// He is at [position] for so long that it is no mistake.
  Future<void> be(
    WidgetTester tester,
    LatLng position, {
    double accuracy = 5,
  }) async {
    fixes.add(Fix(position, accuracy: accuracy));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
  }

  /// The server may be asked again.
  Future<void> rest(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 30));

  Future<void> plan(Place from, Place to, [TravelMode? mode]) async {
    planner.from = from;
    await planner.setTo(to);
    planner.setMode(mode ?? TravelMode.transit);
  }

  Future<void> stages(List<Stage> stages) =>
      planner.changeJourney(Journey(stages));

  Stage stage(Place from, Place to, [TravelMode mode = TravelMode.walk]) =>
      Stage(from: from, to: to, mode: mode);

  on('a walk changes as he walks', (tester) async {
    await plan(here, shop, TravelMode.walk);
    await be(tester, at(200));
    expect(planner.from, here);
    final revision = planner.focusRevision;

    await be(tester, at(200, 100));
    expect(planner.from!.position, at(200, 100));
    expect(planner.from!.kind, PlaceKind.myLocation);
    expect(planner.to, shop);
    expect(planner.shown!.points.first, at(200, 100));
    expect((planner.loading, planner.time), (false, null));
    expect(planner.focusRevision, revision, reason: 'the map stays');
    expect(told, [null]);

    // And again, further on.
    await rest(tester);
    await be(tester, at(300, 200));
    expect(planner.from!.position, at(300, 200));
    expect(told, hasLength(2));
  });

  on('there he is free to go', (tester) async {
    await plan(here, shop, TravelMode.walk);
    await be(tester, at(390, 380));
    await be(tester, at(700, 700));
    expect(told, isEmpty);
    // Until he wants to go somewhere else.
    await plan(here, goal, TravelMode.walk);
    expect(planner.from!.position, at(700, 700));
    await be(tester, at(700, 600));
    expect(told, hasLength(1));
  });

  on('rides are looked for anew, and the one chosen is kept', (tester) async {
    town
      ..onFoot = const Duration(hours: 2)
      ..lines = [
        ['7'],
        ['1', '2'],
      ];
    await plan(here, goal);
    final option = planner.options.last;
    expect(option.best.lines, ['1', '2']);
    await be(tester, at(500));
    expect(told, isEmpty);
    town.lines = [
      ['7'],
      ['2'],
    ];
    planner.select(option);
    await be(tester, at(500, -900));
    expect(planner.selected!.best.lines, ['2']);
    expect(planner.details, isNull);
    expect(planner.direct[TravelMode.walk]!.points.first, at(500, -900));

    await rest(tester);
    town.lines = [
      ['8'],
    ];
    planner.openDetails(planner.selected!);
    await be(tester, at(500, 900));
    expect(planner.details!.lines, ['8']);
    expect(planner.details!.points.first, at(500, 900));
    expect((planner.earlierPage, planner.laterPage), ('e', 'l'));
  });

  on('he walks if that is as fast as any ride', (tester) async {
    await plan(here, goal);
    planner.openDetails(planner.options.first);
    town.onFoot = const Duration(minutes: 61);
    await be(tester, at(500, -900));
    expect(planner.mode, TravelMode.transit);
    expect(planner.details, isNotNull);

    await rest(tester);
    town.onFoot = const Duration(minutes: 60);
    await be(tester, at(500, 900));
    expect((planner.mode, planner.details), (TravelMode.walk, null));
    expect(planner.shown!.points.first, at(500, 900));
    expect(told, hasLength(2));
  });

  on('without rides he walks, if it is not too far', (tester) async {
    await plan(here, goal);
    final due = now.add(const Duration(minutes: 58));
    await planner.setTime(due, arrive: true);
    now = now.add(const Duration(minutes: 4));
    town
      ..lines = []
      ..onFoot = const Duration(minutes: 61);
    await be(tester, at(500, -900));
    expect(planner.mode, TravelMode.transit);
    expect(told, isEmpty);

    town.onFoot = const Duration(minutes: 50);
    await rest(tester);
    await tester.pump(const Duration(seconds: 3));
    expect((planner.mode, planner.time), (TravelMode.walk, due));
    expect(told, [null]);
  });

  on('so in a stage', (tester) async {
    await stages([stage(here, goal, TravelMode.transit), stage(goal, shop)]);
    town
      ..lines = []
      ..onFoot = const Duration(minutes: 61);
    await be(tester, at(500, -900));
    expect(told, isEmpty);
    town.onFoot = const Duration(minutes: 50);
    await rest(tester);
    await be(tester, at(500, -950));
    expect(planner.journey!.stages.map((s) => s.mode), [
      TravelMode.walk,
      TravelMode.walk,
    ]);
    expect(told, [null]);
  });

  on('without an answer the old way stays, and he is not told', (tester) async {
    await plan(here, shop, TravelMode.walk);
    town.broken = true;
    await be(tester, at(200, 100));
    expect(town.streets, hasLength(2));
    expect((planner.from, planner.failed), (here, false));
    // No new position is needed for the next try.
    town.broken = false;
    await rest(tester);
    await tester.pump(const Duration(seconds: 3));
    expect(planner.from!.position, at(200, 100));
    expect(told, hasLength(1));

    town.lines = [];
    await plan(here, goal);
    await rest(tester);
    await be(tester, at(700, 1000));
    expect(told, hasLength(1), reason: 'no way was known, none is left');
  });

  on('nothing changes behind another page, or behind his back', (tester) async {
    await plan(here, shop, TravelMode.walk);
    name = null;
    await be(tester, at(200, 100));
    name = 'My location';
    await be(tester, at(200, 100), accuracy: 300);
    expect(town.streets, hasLength(1));
    planner.stopTracking();
    await tester.pump(const Duration(minutes: 1));
    expect(town.streets, hasLength(1));
  });

  on('a trip from elsewhere counts once he is on it', (tester) async {
    await plan(place('Home', at(0)), shop, TravelMode.walk);
    await be(tester, at(5000));
    await be(tester, at(390, 390));
    await be(tester, at(5000));
    expect(told, isEmpty, reason: 'he was at its end, but not on it');
    await be(tester, at(100));
    await be(tester, at(100, 100));
    expect(planner.from!.position, at(100, 100));
  });

  on('before its time he may be anywhere', (tester) async {
    await plan(here, shop, TravelMode.walk);
    await planner.setTime(now.add(const Duration(minutes: 20)), arrive: false);
    await be(tester, at(0, -300));
    expect(told, isEmpty);
    now = now.add(const Duration(minutes: 21));
    await be(tester, at(0, -301));
    expect(told, [null]);
    expect(planner.time, isNull, reason: 'he goes now');
  });

  on('he is still in time as long as that is possible', (tester) async {
    await plan(here, shop, TravelMode.walk);
    final due = now.add(const Duration(minutes: 11));
    await planner.setTime(due, arrive: true);
    now = now.add(const Duration(minutes: 1));
    await be(tester, at(200, 100));
    expect((planner.time, planner.arriveBy), (due, true));
    expect(told, [null]);

    now = now.add(const Duration(minutes: 1));
    await rest(tester);
    await be(tester, at(300, 200));
    expect((planner.time, planner.arriveBy), (null, false));
    expect(told, [null, due]);
  });

  on('so with rides, of which those gone are not offered', (tester) async {
    town.onFoot = const Duration(hours: 2);
    await plan(here, goal);
    final due = now.add(const Duration(minutes: 58));
    await planner.setTime(due, arrive: true);
    now = now.add(const Duration(minutes: 4));
    await be(tester, at(500, -900));
    expect(town.asked.map((q) => q.arriveBy), [false, true, true, false]);
    expect(planner.time, isNull);
    expect(told, [due]);
    expect(planner.selected!.best.start.isAfter(now), isTrue);
  });

  on('stages behind him are gone, the others stay', (tester) async {
    await stages([
      stage(here, shop),
      stage(shop, goal, TravelMode.transit),
      stage(goal, shop),
    ]);
    await be(tester, at(200, 100));
    expect(planner.journey!.stages, hasLength(3));
    expect(planner.from!.position, at(200, 100));
    expect(planner.plan!.trips.first!.points.first, at(200, 100));

    // The second stage begins in its time.
    await be(tester, at(400, 390));
    await rest(tester);
    await be(tester, at(400, 1900));
    expect(told, hasLength(1));
    now = now.add(const Duration(minutes: 30));
    final last = planner.journey!.stages.last;
    planner.openStageDetails(last, planner.plan!.trips.last!);
    await be(tester, at(400, 1901));
    expect(told, hasLength(2));
    expect([for (final s in planner.journey!.stages) s.to], [goal, shop]);
    expect(planner.openStage, last);
    expect(planner.details, planner.plan!.trips.last);

    // With only one left it is a plain trip.
    now = now.add(const Duration(minutes: 70));
    planner.openStageDetails(
      planner.journey!.stages.first,
      planner.plan!.trips.first!,
    );
    await be(tester, at(9400, 390));
    await rest(tester);
    await be(tester, at(9000, 900));
    expect((planner.journey, planner.mode), (null, TravelMode.walk));
    expect((planner.details, planner.openStage), (null, null));
    expect(planner.from!.position, at(9000, 900));
    expect(planner.to, shop);
  });

  on('stages stay as they are without an answer', (tester) async {
    await stages([stage(here, shop), stage(shop, goal)]);
    final journey = planner.journey;
    town.broken = true;
    await be(tester, at(200, 100));
    expect((planner.journey, planner.failed), (journey, false));
  });

  on('"My location" is where he is when he asks again', (tester) async {
    await stages([stage(here, shop), stage(shop, goal)]);
    planner.hereName = () => null;
    await be(tester, at(0, 40));
    await planner.refresh();
    expect(planner.from, here, reason: 'he is still there');
    await be(tester, at(0, 90));
    await planner.refresh();
    expect(planner.from!.position, at(0, 90));
    expect(planner.journey!.stages.first.from, planner.from);
    // In the second stage the start of the first one is history.
    await be(tester, at(400, 400));
    await planner.refresh();
    expect(planner.from!.position, at(0, 90));
  });
}
