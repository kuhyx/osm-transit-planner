import 'package:calendar_handoff/calendar_handoff.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart' show home, katowice, work;
import 'journey_world.dart';

void main() {
  group('the plan', () {
    late JourneyWorld world;
    late JourneyPlanner planner;
    setUp(() => planner = JourneyPlanner(world = JourneyWorld()));

    Future<JourneyPlan> plan(Journey journey) => planned(planner, journey);

    test('starts now, one stage after the other', () async {
      final p = await plan(walkThenCar.withStay(0, const Duration(minutes: 5)));
      expect(minutes(p), [(0, 15), (20, 35)]);
      expect(lateness(p), [(0, 0), (0, 0)]);
      expect(p.whole!.start, at(0));
      expect(p.whole!.end, at(35));
      expect(p.whole!.legs, hasLength(2));
      expect(p.offline, isFalse);
    });

    test('starts at the time chosen', () async {
      expect(minutes(await plan(timed(leave: 60))), [(60, 75), (75, 90)]);
    });

    test('asks for each street way once', () async {
      await plan(walkThenCar);
      await plan(timed(leave: 60));
      expect(world.asked, ['walk', 'car']);
      planner.forget();
      await plan(walkThenCar);
      expect(world.asked, hasLength(4));
    });

    test('ends at the time chosen and starts as late as possible', () async {
      final p = await plan(
        timed(arrive: 60).withStay(0, const Duration(minutes: 10)),
      );
      expect(minutes(p), [(20, 35), (45, 60)]);
      expect(lateness(p), [(0, 0), (0, 0)]);
    });

    test('says how late it is when there is too little time', () async {
      final p = await plan(timed(arrive: 20));
      expect(minutes(p), [(0, 15), (15, 30)]);
      expect(lateness(p), [(0, 0), (10, 0)]);
      expect(lateness(await plan(timed(arrive: -9))), [(0, 0), (39, 0)]);
    });

    test('with both times the wait is before the last stage', () async {
      final both = await plan(timed(leave: 30, arrive: 90));
      expect(minutes(both), [(30, 45), (75, 90)]);
      final tight = await plan(timed(leave: 30, arrive: 50));
      expect(minutes(tight), [(30, 45), (45, 60)]);
      expect(lateness(tight), [(0, 0), (10, 0)]);
    });

    test('each stage gets there by its own time', () async {
      // The cinema by 13:45, another one by 17:00.
      final films = walkThenCar
          .add(pub)
          .withTimes(1, arrive: at(105))
          .withTimes(2, arrive: at(300));
      expect(minutes(await plan(films)), [(75, 90), (90, 105), (285, 300)]);
      expect(minutes(await plan(films.withTimes(0, arrive: at(50)))), [
        (35, 50),
        (90, 105),
        (285, 300),
      ]);
      // Without a time of its own a stage follows the one before.
      expect(minutes(await plan(films.withTimes(2))), [
        (75, 90),
        (90, 105),
        (105, 120),
      ]);
      // One too early for the stage before it does not make the others late.
      final p = await plan(films.withTimes(0, arrive: at(10)));
      expect(minutes(p), [(0, 15), (90, 105), (285, 300)]);
      expect(lateness(p), [(5, 0), (0, 0), (0, 0)]);
    });

    test('each stage leaves at its own time', () async {
      final three = walkThenCar.add(pub);
      final later = three.withTimes(1, leave: at(60));
      // There just in time to go on, and then on without a wait.
      expect(minutes(await plan(later)), [(45, 60), (60, 75), (75, 90)]);
      expect(
        minutes(await plan(later.withStay(0, const Duration(minutes: 20)))),
        [(25, 40), (60, 75), (75, 90)],
      );
      expect(minutes(await plan(later.withTimes(0, leave: at(10)))), [
        (10, 25),
        (60, 75),
        (75, 90),
      ]);
      expect(minutes(await plan(later.withTimes(2, arrive: at(200)))), [
        (45, 60),
        (60, 75),
        (185, 200),
      ]);
      // There is no wait after a time to leave until one to arrive.
      expect(
        minutes(
          await plan(
            three
                .add(home)
                .withTimes(0, leave: at(10))
                .withTimes(3, arrive: at(200)),
          ),
        ),
        [(10, 25), (25, 40), (40, 55), (185, 200)],
      );
      final held = await plan(three.withTimes(1, leave: at(5)));
      expect(minutes(held), [(0, 15), (15, 30), (30, 45)]);
      expect(lateness(held), [(0, 0), (0, 10), (0, 0)]);
    });

    test('catches a vehicle after a stage and before another', () async {
      final ride = Journey([
        stage(home, pub, TravelMode.walk),
        stage(pub, work, TravelMode.transit),
        stage(work, home, TravelMode.walk),
      ]);
      final forward = await plan(ride);
      expect(minutes(forward), [(0, 15), (20, 40), (40, 55)]);
      expect(forward.offline, isTrue);
      expect(forward.whole!.transfers, 1);
      expect(minutes(await plan(ride.withTimes(2, arrive: at(99)))), [
        (45, 60),
        (60, 80),
        (84, 99),
      ]);
      // Waiting for the tram is not being late.
      final waits = await plan(ride.withTimes(1, leave: at(35)));
      expect(minutes(waits), [(20, 35), (40, 60), (60, 75)]);
      expect(lateness(waits), [(0, 0), (0, 0), (0, 0)]);
      world.cancelled = 20;
      expect(minutes(await plan(ride))[1], (30, 50));
    });

    test('rides at the end leave so as to be there in time', () async {
      final ride = timed(leave: 0, arrive: 99).withMode(1, TravelMode.transit);
      expect(minutes(await plan(ride)), [(0, 15), (70, 90)]);
    });

    test('an event from where the user is tells the position', () async {
      final trip = (await plan(walkThenCar)).trips.first!;
      CalendarEvent from(Place place) =>
          tripEvent(const S('en'), trip, place, pub, mode: TravelMode.walk);
      expect(from(home).location, home.name);
      const here = Place(
        name: 'My location',
        position: LatLng(52.2297, 21.0122),
        kind: PlaceKind.myLocation,
      );
      expect(
        from(here).location,
        'https://maps.google.com/?q=52.22970,21.01220',
      );
    });

    test('stops where there is no way', () async {
      final noBike = walkThenCar.add(katowice).withMode(1, TravelMode.bike);
      final forward = await plan(noBike);
      expect(minutes(forward), [(0, 15), null, null]);
      expect(forward.missing, {1});
      final timed = noBike.withTimes(2, arrive: at(99));
      final backward = await plan(timed);
      expect(minutes(backward), [null, null, (84, 99)]);
      expect(backward.missing, {1});
      expect(backward.late(2), Duration.zero);
      // Stages with a time of their own do not hang on it.
      final around = await plan(
        noBike
            .withTimes(0, arrive: at(30))
            .withTimes(1, arrive: at(60))
            .withTimes(2, leave: at(80)),
      );
      expect(minutes(around), [(15, 30), null, (80, 95)]);
      expect(around.missing, {1});
      expect(
        (around.heldUp(1), around.heldUp(2)),
        (Duration.zero, Duration.zero),
      );
      world.trams = [];
      final noTram = await plan(walkThenCar.withMode(1, TravelMode.transit));
      expect(noTram.missing, {1});
      final last = await plan(
        walkThenCar
            .withMode(1, TravelMode.bike)
            .withTimes(0, leave: at(0))
            .withTimes(1, arrive: at(99)),
      );
      expect(minutes(last), [(0, 15), null]);
      expect(last.missing, {1});
    });

    test('does not ask for a walk across the country', () async {
      final p = await plan(
        walkThenCar.withEnds(home, katowice).withMode(1, TravelMode.walk),
      );
      expect(p.missing, {1});
      expect(world.asked, ['walk']);
      expect(
        (await plan(walkThenCar.withMode(0, TravelMode.bike))).whole,
        isNull,
      );
    });
  });
}
