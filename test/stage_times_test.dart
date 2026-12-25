import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/option_sheets.dart';

import 'fake.dart';
import 'stages_fake.dart';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  Finder chip(String text) => find.widgetWithText(ActionChip, text);
  Finder kind(String text) => find.descendant(
    of: find.byType(SegmentedButton<TimeKind>),
    matching: find.text(text),
  );

  testWidgets('each stage has its own times to leave and arrive', (
    tester,
  ) async {
    final planner = await staged(tester, server);
    expect(find.textContaining('20:25 – 22:3'), findsOneWidget);
    expect(find.textContaining('9.2 km'), findsOneWidget);
    expect(chip('Depart at…'), findsNWidgets(2));
    expect(chip('Arrive by…'), findsNWidgets(2));
    List<(DateTime?, DateTime?)> times() => [
      for (final stage in planner.journey!.stages) (stage.leave, stage.arrive),
    ];
    Future<void> pick(Finder from, String to) async {
      await tester.ensureVisible(from);
      await tester.pumpAndSettle();
      await tap(tester, from);
      await tap(tester, kind(to));
      await tap(tester, find.text('Done'));
    }

    // The sheet starts at the time planned so far, to the minute.
    DateTime minute(DateTime time) =>
        DateTime(time.year, time.month, time.day, time.hour, time.minute);
    final [walk, car] = [
      for (final trip in planner.plan!.trips) minute(trip!.end.toLocal()),
    ];
    await pick(chip('Arrive by…').last, 'Arrive by');
    expect(times(), [(null, null), (null, car)]);
    await pick(chip('Arrive by…'), 'Arrive by');
    expect(times(), [(null, walk), (null, car)]);
    await pick(chip('Depart at…').first, 'Depart at');
    expect(times(), [(fixedNow.toLocal(), walk), (null, car)]);
    expect(chip('Depart at 20:25'), findsOneWidget);
    expect(find.textContaining('Too little time'), findsNothing);

    await pick(chip('Depart at 20:25'), 'Any time');
    expect(times(), [(null, walk), (null, car)]);
    String two(int n) => '$n'.padLeft(2, '0');
    await pick(
      chip('Arrive by ${two(walk.hour)}:${two(walk.minute)}'),
      'Any time',
    );
    expect(times(), [(null, null), (null, car)]);

    final asked = planner.journey;
    for (final text in ['Depart at', 'Arrive by']) {
      await tap(tester, chip('$text…').first);
      expect(kind(text), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(SegmentedButton<TimeKind>),
          matching: find.byType(Text),
        ),
        findsNWidgets(2),
      );
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
    }
    expect(planner.journey, same(asked));
  });

  testWidgets('a stage that cannot be in time says so', (tester) async {
    final planner = await staged(tester, server);
    await planner.changeJourney(
      planner.journey!
          .withTimes(0, arrive: fixedNow)
          .withTimes(1, leave: fixedNow),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Too little time: you arrive 2 h'), findsOne);
    expect(find.textContaining('Too little time: you leave 2 h'), findsOne);
  });

  testWidgets('both ends of a stage are on the same clock', (tester) async {
    final planner = await planned(tester, server, size: tall);
    planner.setMode(TravelMode.walk);
    await planner.setFrom(Place(name: 'A', position: home.position));
    await planner.setTo(Place(name: 'B', position: work.position));
    await planner.addStage(pub);
    await tester.pumpAndSettle();
    // Only the last place knows its time zone; the time is picked on its clock.
    expect(planner.journey!.stages.first.endZone(null), isNull);
    await tap(tester, chip('Arrive by…').last);
    await tap(tester, kind('Arrive by'));
    await tap(tester, find.text('Done'));
    final span = RegExp(r'^(\d+):(\d+) – (\d+):(\d+) · (\d+) h (\d+) min');
    final spans = [
      for (final text in tester.widgetList<Text>(find.textContaining(span)))
        [
          for (final n in span.firstMatch(text.data!)!.groups([
            1,
            2,
            3,
            4,
            5,
            6,
          ]))
            int.parse(n!),
        ],
    ];
    expect(spans, isNotEmpty);
    for (final [h, m, endH, endM, hours, minutes] in spans) {
      final long = (endH - h) * 60 + endM - m;
      expect(long, closeTo(hours * 60 + minutes, 1));
    }
  });

  testWidgets('time left before a stage is shown', (tester) async {
    final planner = await staged(tester, server);
    await planner.changeJourney(
      planner.journey!
          .withStay(0, const Duration(minutes: 90))
          .withTimes(0, leave: fixedNow)
          .withTimes(1, arrive: fixedNow.add(const Duration(hours: 5))),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stay: 1 h 30 min'), findsOneWidget);
    expect(find.textContaining('Spare time: 1 h 1'), findsOneWidget);
    expect(find.textContaining(' · 5 h'), findsOneWidget);
  });
}
