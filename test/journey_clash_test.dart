import 'package:flutter_test/flutter_test.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'journey_world.dart';

void main() {
  group('two times that cannot both be kept', () {
    late JourneyWorld world;
    late JourneyPlanner planner;
    setUp(() => planner = JourneyPlanner(world = JourneyWorld()));

    Future<JourneyPlan> plan(Journey journey) => planned(planner, journey);

    /// The minutes after noon of the times that clash, the latest that the
    /// first may be and the earliest that the second can be.
    (int, int, int?, int)? clash(JourneyPlan p) => switch (p.clash) {
      null => null,
      final c => (
        c.first.time.difference(noon).inMinutes,
        c.second.time.difference(noon).inMinutes,
        c.latest?.difference(noon).inMinutes,
        c.earliest.difference(noon).inMinutes,
      ),
    };
    final arrivals = walkThenCar
        .withTimes(0, arrive: at(80))
        .withTimes(1, arrive: at(75));

    test('are found whatever they are about', () async {
      // The way by car takes 15 minutes, so does the one on foot.
      expect(clash(await plan(arrivals)), (80, 75, 60, 95));
      expect(clash(await plan(timed(leave: 30, arrive: 50))), (30, 50, 20, 60));
      final arriveThenLeave = walkThenCar
          .withTimes(0, arrive: at(80))
          .withTimes(1, leave: at(70));
      expect(clash(await plan(arriveThenLeave)), (80, 70, 70, 80));
      final leaveTwice = walkThenCar
          .withTimes(0, leave: at(60))
          .withTimes(1, leave: at(70));
      expect(clash(await plan(leaveTwice)), (60, 70, 55, 75));
      final oneStage = walkThenCar.withTimes(0, leave: at(60), arrive: at(70));
      expect(clash(await plan(oneStage)), (60, 70, 55, 75));
    });

    test('count the stay between them', () async {
      const stay = Duration(minutes: 10);
      expect(clash(await plan(arrivals.withStay(0, stay))), (80, 75, 50, 105));
      final leaveTwice = walkThenCar
          .withStay(0, stay)
          .withTimes(0, leave: at(60))
          .withTimes(1, leave: at(80));
      expect(clash(await plan(leaveTwice)), (60, 80, 55, 85));
    });

    test('are gone once one of them moves as far as it says', () async {
      final c = (await plan(arrivals)).clash!;
      final sooner = await plan(arrivals.withTarget(c.first, c.latest));
      expect(sooner.clash, isNull);
      expect(minutes(sooner), [(45, 60), (60, 75)]);
      final later = await plan(arrivals.withTarget(c.second, c.earliest));
      expect(later.clash, isNull);
      expect(minutes(later), [(65, 80), (80, 95)]);
      expect((await plan(arrivals.withTarget(c.first, null))).clash, isNull);
    });

    test('move by full minutes, also when they are times to leave', () async {
      world.street = const Duration(minutes: 14, seconds: 40);
      final leaveTwice = walkThenCar
          .withTimes(0, leave: at(60))
          .withTimes(1, leave: at(70));
      final p = await plan(leaveTwice);
      expect(clash(p), (60, 70, 55, 75));
      final c = p.clash!;
      for (final better in [
        leaveTwice.withTarget(c.first, c.latest),
        leaveTwice.withTarget(c.second, c.earliest),
      ]) {
        expect((await plan(better)).clash, isNull);
      }
    });

    test('cannot be solved by going sooner than now', () async {
      final soon = arrivals.withTimes(1, arrive: at(20));
      expect(clash(await plan(soon)), (80, 20, null, 95));
      final over = arrivals.withTimes(1, arrive: at(10));
      expect(clash(await plan(over)), (80, 10, null, 95));
    });

    test('are only those that hinder each other', () async {
      expect((await plan(timed(leave: 30, arrive: 60))).clash, isNull);
      // It is late because of now, not because of the other time.
      final late = walkThenCar
          .withTimes(0, arrive: at(5))
          .withTimes(1, arrive: at(25));
      expect(lateness(await plan(late)), [(10, 0), (5, 0)]);
      expect((await plan(late)).clash, isNull);
    });

    test('are found with rides between them', () async {
      final ride = arrivals.withMode(1, TravelMode.transit);
      final p = await plan(ride);
      final c = p.clash!;
      expect(c.latest!.isBefore(c.first.time), isTrue);
      expect(c.earliest.isAfter(c.second.time), isTrue);
      final moved = await plan(ride.withTarget(c.second, c.earliest));
      expect(moved.clash, isNull);
    });
  });
}
