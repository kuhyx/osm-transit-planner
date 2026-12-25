import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

import 'fake.dart' show home, katowice, work;

final DateTime _noon = DateTime.utc(2026, 12, 23, 12);
DateTime _at(int minutes) => _noon.add(Duration(minutes: minutes));

/// Every street way takes [street]; a tram leaves at each time of [trams] and
/// rides for 20 minutes.
class _World extends Fake implements TripSource {
  Duration street = const Duration(minutes: 15);
  List<int> trams = [for (var m = -120; m < 240; m += 10) m];
  int cancelled = 1 << 40;
  final asked = <String>[];

  Itinerary _trip(
    String mode,
    LatLng from,
    LatLng to,
    DateTime at,
    Duration d,
  ) {
    final start = StopCall(name: 'A', position: from);
    final end = StopCall(name: 'B', position: to);
    return Itinerary(
      start: at,
      end: at.add(d),
      transfers: mode == 'TRAM' ? 1 : 0,
      legs: [
        Leg(
          mode: mode,
          from: start,
          to: end,
          start: at,
          end: at.add(d),
          points: [from, to],
          cancelled: at == _at(cancelled),
          line: mode == 'TRAM'
              ? const Line(vehicle: Vehicle.tram, label: '1')
              : null,
        ),
      ],
    );
  }

  @override
  Future<PlanPage> plan(PlanQuery query, {String? cursor}) async {
    asked.add('tram');
    const ride = Duration(minutes: 20);
    return PlanPage(
      offline: true,
      trips: [
        for (final m in trams)
          if (query.arriveBy
              ? !_at(m).add(ride).isAfter(query.time)
              // Servers also send what has just left.
              : _at(m + 10).isAfter(query.time))
            _trip('TRAM', query.from, query.to, _at(m), ride),
      ],
    );
  }

  @override
  Future<Map<TravelMode, Itinerary>> direct(
    LatLng from,
    LatLng to,
    Iterable<TravelMode> modes,
    DateTime time,
  ) async {
    asked.add(modes.single.name);
    return {
      if (modes.single != TravelMode.bike)
        modes.single: _trip(modes.single.apiMode, from, to, time, street),
    };
  }
}

void main() {
  const pub = Place(name: 'Szramka', position: LatLng(52.21, 21));

  Stage stage(Place from, Place to, TravelMode mode, [int stay = 0]) => Stage(
    from: from,
    to: to,
    mode: mode,
    stay: Duration(minutes: stay),
  );

  /// `Wolska 117 WALK> Szramka CAR> Idzikowskiego 4`
  String way(Journey j) => [
    j.stages.first.from.name,
    for (final s in j.stages) '${s.mode.name}> ${s.to.name}',
  ].join(' ');

  final walkThenCar = Journey([
    stage(home, pub, TravelMode.walk),
    stage(pub, work, TravelMode.car),
  ]);

  group('the stages', () {
    test('are added, split and removed', () {
      final one = Journey([stage(home, pub, TravelMode.walk)]);
      expect(
        way(one.add(work)),
        'Wolska 117 walk> Szramka walk> Idzikowskiego 4',
      );
      expect(
        way(walkThenCar.split(1, katowice)),
        'Wolska 117 walk> Szramka car> Katowice car> Idzikowskiego 4',
      );
      final three = walkThenCar.add(katowice);
      expect(
        way(three.remove(0)),
        'Szramka car> Idzikowskiego 4 car> Katowice',
      );
      expect(way(three.remove(1)), 'Wolska 117 walk> Szramka car> Katowice');
      expect(way(three.remove(2)), way(walkThenCar));
    });

    test('splitting keeps the stay at the end of the stage', () {
      final split = walkThenCar
          .withStay(0, const Duration(minutes: 30))
          .split(0, katowice);
      expect(split.stages.map((s) => s.stay.inMinutes), [0, 30, 0]);
    });

    test('change their mode, ends and direction', () {
      final stays = walkThenCar
          .add(katowice)
          .withStay(0, const Duration(minutes: 30))
          .withMode(2, TravelMode.transit);
      expect(
        way(stays.reversed),
        'Katowice transit> Idzikowskiego 4 car> Szramka walk> Wolska 117',
      );
      expect(stays.reversed.stages.map((s) => s.stay.inMinutes), [0, 30, 0]);
      expect(
        way(walkThenCar.withEnds(katowice, home)),
        'Katowice walk> Szramka car> Wolska 117',
      );
    });

    test('times survive a change of the stages', () {
      final timed = walkThenCar.withTimes(leave: _at(1), arrive: _at(2));
      for (final j in [
        timed.add(katowice),
        timed.split(0, katowice),
        timed.remove(0),
        timed.reversed,
        timed.withMode(0, TravelMode.bike),
      ]) {
        expect((j.leave, j.arrive), (_at(1), _at(2)));
      }
      expect(timed.withTimes().leave, isNull);
    });
  });

  group('the plan', () {
    late _World world;
    late JourneyPlanner planner;
    setUp(() => planner = JourneyPlanner(world = _World()));

    Future<JourneyPlan> plan(Journey journey) => planner.plan(
      journey,
      now: _noon,
      vehicles: {...Vehicle.values},
      wheelchair: false,
    );

    /// The minutes after noon at which each stage starts and ends.
    List<(int, int)?> minutes(JourneyPlan p) => [
      for (final t in p.trips)
        if (t == null)
          null
        else
          (
            t.start.difference(_noon).inMinutes,
            t.end.difference(_noon).inMinutes,
          ),
    ];

    test('starts now, one stage after the other', () async {
      final p = await plan(walkThenCar.withStay(0, const Duration(minutes: 5)));
      expect(minutes(p), [(0, 15), (20, 35)]);
      expect(p.late, Duration.zero);
      expect(p.whole!.start, _at(0));
      expect(p.whole!.end, _at(35));
      expect(p.whole!.legs, hasLength(2));
      expect(p.offline, isFalse);
    });

    test('starts at the time chosen', () async {
      final p = await plan(walkThenCar.withTimes(leave: _at(60)));
      expect(minutes(p), [(60, 75), (75, 90)]);
    });

    test('asks for each street way once', () async {
      await plan(walkThenCar);
      await plan(walkThenCar.withTimes(leave: _at(60)));
      expect(world.asked, ['walk', 'car']);
      planner.forget();
      await plan(walkThenCar);
      expect(world.asked, hasLength(4));
    });

    test('ends at the time chosen and starts as late as possible', () async {
      final p = await plan(
        walkThenCar
            .withStay(0, const Duration(minutes: 10))
            .withTimes(arrive: _at(60)),
      );
      expect(minutes(p), [(20, 35), (45, 60)]);
      expect(p.late, Duration.zero);
    });

    test('says how late it is when there is too little time', () async {
      final p = await plan(walkThenCar.withTimes(arrive: _at(20)));
      expect(minutes(p), [(0, 15), (15, 30)]);
      expect(p.late, const Duration(minutes: 10));
      expect(
        (await plan(walkThenCar.withTimes(arrive: _at(-9)))).late.inMinutes,
        39,
      );
    });

    test('with both times the wait is before the last stage', () async {
      final both = walkThenCar.withTimes(leave: _at(30), arrive: _at(90));
      expect(minutes(await plan(both)), [(30, 45), (75, 90)]);
      final tight = await plan(both.withTimes(leave: _at(30), arrive: _at(50)));
      expect(minutes(tight), [(30, 45), (45, 60)]);
      expect(tight.late, const Duration(minutes: 10));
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
      expect(minutes(await plan(ride.withTimes(arrive: _at(99)))), [
        (45, 60),
        (60, 80),
        (84, 99),
      ]);
      world.cancelled = 20;
      expect(minutes(await plan(ride))[1], (30, 50));
    });

    test('rides at the end leave so as to be there in time', () async {
      final ride = Journey(
        [
          stage(home, pub, TravelMode.walk),
          stage(pub, work, TravelMode.transit),
        ],
        leave: _at(0),
        arrive: _at(99),
      );
      expect(minutes(await plan(ride)), [(0, 15), (70, 90)]);
    });

    test('an event from where the user is tells the position', () async {
      final trip = (await plan(walkThenCar)).trips.first!;
      CalendarEvent from(Place place) => CalendarEvent.trip(
        const S('en'),
        trip,
        place,
        pub,
        mode: TravelMode.walk,
      );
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
      expect(forward.missing, 1);
      final backward = await plan(noBike.withTimes(arrive: _at(99)));
      expect(minutes(backward), [null, null, (84, 99)]);
      expect(backward.missing, 1);
      world.trams = [];
      final noTram = await plan(walkThenCar.withMode(1, TravelMode.transit));
      expect(noTram.missing, 1);
      final last = await plan(
        walkThenCar
            .withMode(1, TravelMode.bike)
            .withTimes(leave: _at(0), arrive: _at(99)),
      );
      expect(last.missing, 1);
    });

    test('does not ask for a walk across the country', () async {
      final p = await plan(
        walkThenCar.withEnds(home, katowice).withMode(1, TravelMode.walk),
      );
      expect(p.missing, 1);
      expect(world.asked, ['walk']);
      expect(
        (await plan(walkThenCar.withMode(0, TravelMode.bike))).whole,
        isNull,
      );
    });
  });
}
