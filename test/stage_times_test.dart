import 'package:design_system/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/clash_bar.dart';
import 'package:osm_transit_planner/ui/clash_dialog.dart';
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
    expect(chip('Depart…'), findsNWidgets(2));
    expect(chip('Arrive…'), findsNWidgets(2));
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
    await pick(chip('Arrive…').last, 'Arrive');
    expect(times(), [(null, null), (null, car)]);
    await pick(chip('Arrive…'), 'Arrive');
    expect(times(), [(null, walk), (null, car)]);
    await pick(chip('Depart…').first, 'Depart');
    expect(times(), [(fixedNow.toLocal(), walk), (null, car)]);
    expect(chip('Depart 20:25'), findsOneWidget);
    expect(find.textContaining(RegExp('Late: |Delayed: ')), findsNothing);

    await pick(chip('Depart 20:25'), 'Anytime');
    expect(times(), [(null, walk), (null, car)]);
    String two(int n) => '$n'.padLeft(2, '0');
    await pick(chip('Arrive ${two(walk.hour)}:${two(walk.minute)}'), 'Anytime');
    expect(times(), [(null, null), (null, car)]);

    final asked = planner.journey;
    for (final text in ['Depart', 'Arrive']) {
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
    expect(find.textContaining('Late: 2 h'), findsOne);
    expect(find.textContaining('Delayed: 2 h'), findsOne);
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
    await tap(tester, chip('Arrive…').last);
    await tap(tester, kind('Arrive'));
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
    expect(find.text('1 h 30 min'), findsOneWidget);
    expect(find.textContaining('Spare: 1 h 1'), findsOneWidget);
    expect(find.textContaining(' · 5 h'), findsOneWidget);
  });

  group('two times that clash', () {
    /// At work by 14:00, but 75 minutes by car away by [minutes] past noon.
    Future<Planner> clashing(
      WidgetTester tester, {
      int minutes = 300,
      Locale locale = const Locale('en'),
    }) async {
      final planner = await staged(tester, server, locale: locale);
      await planner.changeJourney(
        planner.journey!
            .withTimes(0, arrive: fixedNow.add(Duration(minutes: minutes + 5)))
            .withTimes(1, arrive: fixedNow.add(Duration(minutes: minutes))),
      );
      await tester.pumpAndSettle();
      return planner;
    }

    testWidgets('are told at once, and the first can move', (tester) async {
      final planner = await clashing(tester);
      final clash = planner.plan!.clash!;
      expect(find.byType(AlertDialog), findsOneWidget);
      await expectWcagAaa(tester);
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Clash'),
        ),
        findsOneWidget,
      );
      // Why: 17 minutes too late, drawn under the two times.
      expect(find.byType(ClashBar), findsNWidgets(2));
      await tester.tap(find.byKey(const Key('noLater')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(planner.journey!.stages.first.arrive, clash.latest);
      expect(planner.journey!.stages.last.arrive, clash.second.time);
      expect(find.byType(ClashTile), findsNothing);
    });

    testWidgets('are solved when the second moves', (tester) async {
      final planner = await clashing(tester);
      final clash = planner.plan!.clash!;
      await tester.tap(find.byKey(const Key('noEarlier')));
      await tester.pumpAndSettle();
      expect(planner.journey!.stages.first.arrive, clash.first.time);
      expect(planner.journey!.stages.last.arrive, clash.earliest);
      expect(planner.plan!.clash, isNull);
    });

    testWidgets('can be left, and the panel still says so', (tester) async {
      final planner = await clashing(tester);
      final before = planner.journey;
      await tester.tap(find.text('Keep'));
      await tester.pumpAndSettle();
      expect(planner.journey, before);
      await planner.refresh();
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      await tester.tap(find.byType(ClashTile));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
    });

    testWidgets('offer no time that is over', (tester) async {
      await clashing(tester, minutes: 1, locale: const Locale('pl'));
      expect(find.byKey(const Key('noLater')), findsNothing);
      expect(find.byKey(const Key('noEarlier')), findsOneWidget);
    });

    testWidgets('may be times to leave', (tester) async {
      final planner = await staged(tester, server);
      await planner.changeJourney(
        planner.journey!
            .withTimes(0, leave: fixedNow.add(const Duration(hours: 5)))
            .withTimes(
              1,
              leave: fixedNow.add(const Duration(hours: 5, minutes: 1)),
            ),
      );
      await tester.pumpAndSettle();
      // Both are times to leave, marked by a clock.
      expect(
        find.descendant(
          of: find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithIcon(Row, Icons.schedule),
          ),
          matching: find.textContaining(' · '),
        ),
        findsNWidgets(2),
      );
      for (final key in ['noLater', 'noEarlier']) {
        expect(
          find.descendant(
            of: find.byKey(Key(key)),
            matching: find.byIcon(Icons.schedule),
          ),
          findsOneWidget,
        );
      }
    });
  });

  testWidgets('a bar of the clash is drawn anew when its stretch changes', (
    tester,
  ) async {
    Future<void> show(double to) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ClashBar(
            from: 0.2,
            to: to,
            length: '12 min',
            icon: Icons.schedule,
            color: Colors.red,
          ),
        ),
      ),
    );
    final bar = find.descendant(
      of: find.byType(ClashBar),
      matching: find.byType(CustomPaint),
    );
    CustomPainter painter() => tester.widget<CustomPaint>(bar.first).painter!;

    await show(0.5);
    final first = painter();
    await show(0.5);
    expect(painter().shouldRepaint(first), isFalse);
    await show(0.8);
    expect(painter().shouldRepaint(first), isTrue);
  });
}
