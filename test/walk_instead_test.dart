import 'package:flutter_test/flutter_test.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart' show FakeServer, fakePlanner;
import 'town.dart';

/// To a place nearby the timetables have no ride, as one is there on foot
/// sooner.
void main() {
  late Town town;
  late Planner planner;
  final near = place('Near', at(400, 400));
  final far = place('Far', at(9400, 400));

  setUp(() async {
    town = Town()..lines = [];
    planner = await fakePlanner(FakeServer(), source: town);
    await planner.setFrom(place('Home', at(0)));
  });

  test('without rides it is a walk', () async {
    await planner.setTo(near);
    expect(planner.mode, TravelMode.walk);
    expect(planner.focus, planner.direct[TravelMode.walk]!.points);

    // That was not his choice: farther away it is a ride again.
    town.lines = [
      ['1'],
    ];
    await planner.setTo(far);
    expect(planner.mode, TravelMode.transit);
  });

  test('a mode that was chosen stays', () async {
    await planner.setTo(near);
    planner.setMode(TravelMode.walk);
    await planner.setTo(far);
    expect(planner.mode, TravelMode.walk);

    planner.setMode(TravelMode.transit);
    await planner.refresh();
    expect(planner.mode, TravelMode.transit, reason: 'he looks for rides');
  });

  test('nobody walks for hours, or because of a bad network', () async {
    town.onFoot = const Duration(minutes: 61);
    await planner.setTo(far);
    expect(planner.mode, TravelMode.transit);

    town
      ..onFoot = const Duration(minutes: 10)
      ..noTimetable = true;
    await planner.setTo(near);
    expect(planner.mode, TravelMode.transit);
    expect(planner.failed, isTrue);
  });

  test('the next stage is a walk then', () async {
    await planner.setTo(near);
    await planner.addStage(far);
    expect(planner.journey!.stages.first.mode, TravelMode.walk);
    planner.closeDetails();
    await planner.changeJourney(planner.journey!.remove(1));
    expect(planner.journey, isNull);
  });
}
