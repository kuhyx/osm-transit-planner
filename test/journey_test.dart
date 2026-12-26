import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart' show home, katowice, work;

final DateTime _noon = DateTime.utc(2026, 12, 23, 12);
DateTime _at(int minutes) => _noon.add(Duration(minutes: minutes));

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

    test('times stay with the place they are about', () {
      final timed = walkThenCar
          .withTimes(0, leave: _at(1), arrive: _at(2))
          .withTimes(1, leave: _at(3), arrive: _at(4));
      List<(int?, int?)> times(Journey j) => [
        for (final s in j.stages)
          (
            s.leave?.difference(_noon).inMinutes,
            s.arrive?.difference(_noon).inMinutes,
          ),
      ];
      expect(times(timed), [(1, 2), (3, 4)]);
      expect(times(timed.withMode(0, TravelMode.bike)), times(timed));
      expect(times(timed.withEnds(katowice, home)), times(timed));
      expect(times(timed.add(katowice)), [(1, 2), (3, 4), (null, null)]);
      expect(times(timed.split(0, katowice)), [(1, null), (null, 2), (3, 4)]);
      expect(times(timed.reversed), [(1, null), (null, 4)]);
      expect(times(timed.withTimes(0)), [(null, null), (3, 4)]);
      expect(times(timed.add(katowice).remove(1)), [(1, 2), (3, null)]);
    });

    test('a time at an end of the journey moves to its new end', () {
      final ends = walkThenCar
          .withTimes(0, leave: _at(1))
          .withTimes(1, arrive: _at(4));
      expect(ends.remove(0).stages.single.leave, _at(1));
      expect(ends.remove(1).stages.single.arrive, _at(4));
      final own = ends
          .withTimes(0, leave: _at(1), arrive: _at(2))
          .withTimes(1, leave: _at(3), arrive: _at(4));
      expect(own.remove(0).stages.single.leave, _at(3));
      expect(own.remove(1).stages.single.arrive, _at(2));
    });
  });
}
