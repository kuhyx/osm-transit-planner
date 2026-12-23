import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/offline_trips.dart';
import 'package:osm_transit_planner/core/offline/router.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

import 'fake.dart';
import 'offline_fake.dart';

/// The earliest arrival for who leaves at [from], found in another way than
/// the router does: by going through all hops in the order they depart.
int? earliest(Timetable table, int from, {int within = 6 * 3600}) {
  final ready = <int, int>{};
  void reach(int stop, int time) =>
      ready[stop] = min(ready[stop] ?? time, time);
  table.stopsNear(home.position, 1000).forEach((stop, metres) {
    reach(stop, from + walkSeconds(metres));
  });
  final egress = table.stopsNear(work.position, 1000);
  final hops = [
    for (final p in table.patterns)
      for (final run in p.runs)
        for (var day = 0; day < table.dayCount; day++)
          if (run.runsOn(day))
            for (var i = 0; i < p.stops.length - 1; i++)
              (Ride(p, run, table.startOf(day, p.zone), i, i + 1), (run, day)),
  ].where((h) => h.$1.departure >= from && h.$1.departure < from + within);
  final aboard = <(Run, int)>{};
  int? best;
  for (final (hop, trip) in hops.toList()..sort(_byDeparture)) {
    final Ride(:pattern, :board, :leave, :departure, :arrival) = hop;
    final waits = (ready[pattern.stops[board]] ?? departure + 1) <= departure;
    if (waits && pattern.canBoard(board)) aboard.add(trip);
    if (!aboard.contains(trip) || !pattern.canLeave(leave)) continue;
    final stop = pattern.stops[leave];
    if (egress[stop] case final metres?) {
      final end = arrival + walkSeconds(metres);
      best = min(best ?? end, end);
    }
    table.stopsNear(table.stops[stop].position, 600).forEach((to, metres) {
      reach(to, arrival + walkSeconds(metres) + 60);
    });
  }
  return best;
}

int _byDeparture((Ride, Object) a, (Ride, Object) b) {
  final order = a.$1.departure.compareTo(b.$1.departure);
  return order != 0 ? order : a.$1.arrival.compareTo(b.$1.arrival);
}

void main() {
  late Timetable table;
  setUpAll(() => table = fakeTimetable());

  List<String> plan(PlanQuery query, {String? cursor}) =>
      planOffline(table, query, cursor: cursor).trips.map(brief).toList();

  test('stops, lines and days come out of the file as they went in', () {
    expect(table.dayCount, 7);
    expect(table.firstDay, DateTime.utc(2026, 12, 22));
    expect(table.stops, hasLength(13));
    final rondo = table.stops.firstWhere((s) => s.name == 'Rondo');
    expect(rondo.platform, '01');
    expect(rondo.stepFree, isFalse);
    expect(rondo.position, const LatLng(52.21, 21.01));
    final lines = {for (final p in table.patterns) p.line.label: p.line};
    expect(lines.keys, {'1', '2', '3', 'N1', 'M1', 'IC 131 Batory', 'R7'});
    expect(lines['1']!.color, 0xffd61e1e);
    expect(lines['1']!.agency, 'ZTM Warszawa');
    expect(lines['2']!.color, isNull);
    expect(lines['IC 131 Batory']!.headsign, 'Białystok');
    expect(lines['IC 131 Batory']!.vehicle, Vehicle.train);
  });

  test('files of another kind or version are refused', () {
    for (final bytes in [
      [3, ...'OTL'.codeUnits, 1],
      [3, ...'OTP'.codeUnits, 99],
    ]) {
      expect(
        () => Timetable.parse([Uint8List.fromList(bytes)]),
        throwsFormatException,
      );
    }
  });

  test('a bus in the files of two regions is there once', () {
    final both = fakeTimetable([cityFile, trainsFile, cityFile]);
    expect(both.stops, hasLength(table.stops.length));
    expect(both.patterns, hasLength(table.patterns.length));
    expect(
      planOffline(both, query(at(23, 12))).trips.map(brief),
      plan(query(at(23, 12))),
    );
  });

  test('files that start on other days are joined for the days of all', () {
    final trains = fakeTimetable([trainsFile]);
    expect(trains.firstDay, DateTime.utc(2026, 12, 20));
    final city = fakeTimetable([cityFile]);
    for (final files in [
      [cityFile, trainsFile],
      [trainsFile, cityFile],
    ]) {
      final joined = fakeTimetable(files);
      expect(joined.firstDay, DateTime.utc(2026, 12, 22));
      expect(joined.dayCount, city.dayCount);
      Iterable<String> runs(Timetable table, String label, int from) => [
        for (final p in table.patterns)
          if (p.line.label == label)
            for (final run in p.runs)
              [
                for (var day = from; day < from + city.dayCount; day++)
                  run.runsOn(day),
              ].join(),
      ];
      expect(runs(joined, '3', 0), runs(city, '3', 0));
      expect(runs(joined, 'R7', 0), runs(trains, 'R7', 2));
    }
  });

  test('trips of the next hour, the last first', () {
    final page = planOffline(table, query(at(23, 11, 25)));
    expect(page.offline, isTrue);
    expect(page.trips.map(brief), [
      '12:00 1 Centrum>2 12:41',
      '11:45 1 Centrum>2 12:15',
      '11:30 1 Centrum>2 12:01',
    ]);
  });

  test('the legs join up from door to door', () {
    final trip = planOffline(table, query(at(23, 12))).trips.last;
    expect(trip.transfers, 1);
    expect(trip.legs.map((l) => l.mode == 'WALK'), [
      true,
      false,
      true,
      false,
      true,
    ]);
    expect(trip.legs.first.from.position, home.position);
    expect(trip.legs.last.to.position, work.position);
    for (var i = 1; i < trip.legs.length; i++) {
      final (a, b) = (trip.legs[i - 1], trip.legs[i]);
      expect(a.to.position, b.from.position);
      expect(a.end.isAfter(b.start), isFalse);
    }
    expect(trip.start, trip.legs.first.start);
    expect(trip.end, trip.legs.last.end);
    final bus = trip.legs[3];
    expect(bus.from.track, '02');
    expect(bus.from.tz, 'Europe/Warsaw');
    expect(bus.stops.map((s) => s.name), ['Rondo']);
    // The streets it follows, without the point that is on a straight line.
    expect(bus.points, const [
      LatLng(52.2203, 20.9905),
      LatLng(52.2200, 21.0005),
      LatLng(52.2199, 21.0105),
      LatLng(52.2120, 21.0130),
      LatLng(52.1890, 21.0355),
    ]);
  });

  test('what arrives in time, and pages before and after it', () {
    final late = query(at(24, 13), arriveBy: true);
    final page = planOffline(table, late);
    expect(page.trips.map(brief).take(3), [
      '12:00 3 12:40',
      '11:45 1 Centrum>2 12:15',
      '11:30 1 Centrum>2 12:01',
    ]);
    expect(page.trips, hasLength(6));
    expect(plan(late, cursor: page.later).last, '12:30 1 Centrum>2 13:01');
    final before = planOffline(table, late, cursor: page.earlier);
    expect(before.trips.first.start.isBefore(page.trips.last.start), isTrue);
    expect(before.trips.first.end.isBefore(page.trips.last.end), isTrue);
  });

  test('pages before and after a departure', () {
    final noon = query(at(23, 12));
    final page = planOffline(table, noon);
    expect(plan(noon, cursor: page.earlier).first, '12:00 1 Centrum>2 12:41');
    final next = planOffline(table, noon, cursor: page.later);
    expect(brief(next.trips.last), '13:30 1 Centrum>2 14:01');
    // Going back from there comes to the first page again.
    expect(plan(noon, cursor: next.earlier).first, page.trips.map(brief).first);
  });

  test('after midnight it is still the day before', () {
    expect(plan(query(at(24, 0, 5))), ['00:30 N1 01:00']);
    // The night bus belongs to the last day of the timetable.
    expect(plan(query(at(28, 23, 30))), ['00:30 N1 01:00']);
    // Nothing for hours: looks on until morning.
    expect(plan(query(at(23, 1))).last, '05:00 1 Centrum>2 05:41');
  });

  test('no trips there, or none on that day', () {
    final far = planOffline(
      table,
      query(at(23, 12), from: const LatLng(50, 20)),
    );
    expect(far.trips, isEmpty);
    expect(far.earlier, isNull);
    for (final day in [21, 29]) {
      expect(
        () => planOffline(table, query(at(day, 12))),
        throwsA(isA<ApiException>()),
      );
    }
  });

  test('only the vehicles asked for, only on the days they run', () {
    const bus = {Vehicle.bus};
    expect(plan(query(at(24, 11, 30), vehicles: bus)), ['12:00 3 12:40']);
    expect(plan(query(at(23, 11, 30), vehicles: bus)), ['00:30 N1 01:00']);
  });

  test('with a wheelchair, every other tram', () {
    expect(plan(query(at(23, 11, 25), wheelchair: true)), [
      '12:00 1 Centrum>2 12:41',
      '11:30 1 Centrum>2 12:01',
    ]);
    // The stop near by has steps.
    const rondo = LatLng(52.2099, 21.0099);
    final to = planOffline(
      table,
      query(at(23, 12), to: rondo, wheelchair: true),
    );
    expect(
      to.trips.expand((t) => t.legs).map((l) => '${l.to.name} ${l.to.track}'),
      isNot(contains('Rondo 01')),
    );
  });

  test('a train and its platform', () {
    final trips = planOffline(
      table,
      query(
        at(24, 11),
        from: const LatLng(52.2205, 20.985),
        to: const LatLng(52.252, 21.055),
      ),
    ).trips;
    expect(trips.map(brief), ['11:30 IC 131 Batory 11:40']);
    expect(trips.single.legs[1].from.track, 'III/5');
  });

  test('from the middle of nowhere to the closest stops', () {
    final trips = plan(query(at(23, 12), from: const LatLng(52.2500, 20.9400)));
    expect(trips, isNotEmpty);
  });

  test('nothing arrives earlier than the trips found', () {
    for (final day in [22, 24, 28]) {
      for (var minute = 0; minute < 24 * 60; minute += 7) {
        final from = at(day, 0, minute).millisecondsSinceEpoch ~/ 1000;
        final ends = Router(
          table,
          home.position,
          work.position,
        ).search(first: from, last: from + 6 * 3600).map((j) => j.end);
        expect(
          ends.isEmpty ? null : ends.reduce(min),
          earliest(table, from),
          reason: '$day December, minute $minute',
        );
      }
    }
  });

  group('departures', () {
    const centrum = StopCall(name: 'Centrum', position: LatLng(52.22, 20.99));

    List<String> board(StopCall stop, DateTime time) =>
        departuresOffline(table, stop, time).map((d) {
          final clock = d.time.toIso8601String().substring(11, 16);
          return '$clock ${d.line.label} ${d.track}';
        }).toList();

    test('all platforms of the stop, in order', () {
      expect(board(centrum, at(23, 12)).take(5), [
        '11:00 M1 01',
        '11:05 2 02',
        '11:07 2 02',
        '11:10 1 01',
        '11:10 M1 01',
      ]);
      expect(board(centrum, at(23, 12)), hasLength(40));
    });

    test('the night bus of the day before; none after the timetable', () {
      const wolska = StopCall(
        name: 'Wolska',
        position: LatLng(52.2292, 20.953),
      );
      expect(board(wolska, at(29, 0, 10)), ['23:30 N1 01']);
      expect(board(wolska, at(31, 12)), isEmpty);
    });
  });

  test('a walk is a straight line', () {
    final trip = walkOffline(home.position, work.position, fixedNow);
    expect(trip.legs.single.points, [home.position, work.position]);
    expect(trip.duration.inMinutes, inInclusiveRange(110, 130));
  });

  test('over a border the clocks change, the trips fit', () {
    for (final files in [
      [borderFile],
      [cityFile, borderFile],
    ]) {
      final border = fakeTimetable(files);
      final trip = planOffline(
        border,
        query(
          DateTime.utc(2026, 12, 23, 7, 45),
          from: const LatLng(41.1488, -8.5855),
          to: const LatLng(42.2340, -8.7120),
        ),
      ).trips.single;
      expect(trip.start, DateTime.utc(2026, 12, 23, 8));
      expect(trip.end, DateTime.utc(2026, 12, 23, 11));
      expect(trip.legs.first.from.tz, 'Europe/Lisbon');
      expect(trip.legs.last.to.tz, 'Europe/Madrid');
    }
  });
}
