import 'dart:math';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
import 'package:osm_transit_planner/core/offline/timetable_merger.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';

class OfflineStop {
  const new(this.name, this.platform, this.position, {required this.stepFree});

  final String name;
  final String platform;
  final LatLng position;

  /// Off when the timetable says that a wheelchair cannot get here.
  final bool stepFree;
}

/// One run of a vehicle along a [Pattern].
class Run {
  const new(this.start, this.times, this.days, {required this.wheelchair});

  /// In seconds from the start of the service day.
  final int start;

  /// Arrival and departure at each stop, in seconds after [start].
  final Int32List times;

  /// The days it runs, 7 to a byte.
  final Uint8List days;
  final bool wheelchair;

  int arrival(int stop) => start + times[2 * stop];
  int departure(int stop) => start + times[2 * stop + 1];
  bool runsOn(int day) => days[day ~/ 7] >> day % 7 & 1 == 1;
}

/// The runs of a line with the same stops, ordered by their start.
class Pattern {
  new(this.line, this.stops, this._rules, this.runs, {required this.zone})
    : latest = List.generate(
        stops.length,
        (i) => runs.fold(0, (m, r) {
          final after = r.times[2 * i + 1];
          return after > m ? after : m;
        }),
        growable: false,
      );

  final Line line;
  final List<int> stops;

  /// The number of the clock its times are by.
  final int zone;
  final List<int> _rules;
  final List<Run> runs;

  /// The longest any run needs to each stop: how far back to look for one.
  final List<int> latest;

  bool canBoard(int i) =>
      i < stops.length - 1 && (_rules.isEmpty || _rules[i] & 1 == 0);
  bool canLeave(int i) => i > 0 && (_rules.isEmpty || _rules[i] & 2 == 0);
}

/// All timetables of the downloaded area.
class Timetable {
  new _({
    required this.zones,
    required this._zoneOf,
    required this.firstDay,
    required this.dayCount,
    required this.stops,
    required this.patterns,
    required this._shapes,
  });

  /// Reads [files] of `scripts/offline/build_timetable.py` as one timetable,
  /// for the days all of them know.
  factory parse(List<Uint8List> files) {
    final readers = files.map(ByteReader.new).toList();
    final heads = readers.map(_head).toList();
    final first = heads.map((h) => h.first).reduce(max);
    final end = heads.map((h) => h.first + h.count).reduce(min);
    final merger = TimetableMerger(first, max(0, end - first));
    for (final (i, data) in readers.indexed) {
      final (:zone, :first, :count) = heads[i];
      merger.add(data, zone, first, count);
    }
    return Timetable._(
      zones: merger.zones.keys.toList(),
      zoneOf: merger.zoneOf,
      firstDay: DateTime.utc(1970).add(Duration(days: first)),
      dayCount: merger.dayCount,
      stops: merger.stops,
      patterns: merger.patterns,
      shapes: merger.shapes,
    );
  }

  static ({String zone, int first, int count}) _head(ByteReader data) {
    if (data.text() != 'OTP' || data.number() != version) {
      throw const FormatException('not a timetable of this version');
    }
    return (zone: data.text(), first: data.number(), count: data.number());
  }

  /// Grows when the file format changes; older apps keep what they have.
  static const version = 1;

  /// The clocks used in the area; days are counted by the first one.
  final List<String> zones;
  final List<int> _zoneOf;

  /// The clock people use at [stop].
  String zoneAt(int stop) => zones[_zoneOf[stop]];

  /// The first service day, as a date in UTC.
  final DateTime firstDay;
  final int dayCount;

  /// Whether a day after the last known one runs like the latest known day of
  /// the same weekday. For the public page, whose files get old.
  bool repeats = false;

  /// The known day that tells what runs on [day]; null when there is none.
  int? knownDay(int day) {
    if (day >= 0 && day < dayCount) return day;
    if (!repeats || day < 0 || dayCount < 7) return null;
    return day - 7 * ((day - dayCount) ~/ 7 + 1);
  }

  final List<OfflineStop> stops;
  final List<Pattern> patterns;
  final Map<(int, int), List<LatLng>> _shapes;

  /// When service day number [day] starts by the clock number [zone], in
  /// seconds since 1970. Timetables count from 12 hours before noon, so that
  /// clock changes do not matter.
  int startOf(int day, int zone) {
    final noon = firstDay.add(Duration(days: day, hours: 12));
    return instantOf(noon, zones[zone]).millisecondsSinceEpoch ~/ 1000 -
        12 * 3600;
  }

  /// The number of the service day of [time].
  int dayOf(DateTime time) {
    final wall = wallClock(time, zones.first);
    return DateTime.utc(
      wall.year,
      wall.month,
      wall.day,
    ).difference(firstDay).inDays;
  }

  static (int, int) _cell(LatLng p) =>
      ((p.latitude * 100).floor(), (p.longitude * 60).floor());

  /// Stops by squares of about a kilometre.
  late final Map<(int, int), List<int>> _cells = () {
    final cells = <(int, int), List<int>>{};
    for (var i = 0; i < stops.length; i++) {
      (cells[_cell(stops[i].position)] ??= []).add(i);
    }
    return cells;
  }();

  /// The stops within [radius] metres of [place], with their distance.
  Map<int, double> stopsNear(LatLng place, double radius) {
    final (row, column) = _cell(place);
    final reach = (radius / 1000).ceil();
    return {
      for (var r = row - reach; r <= row + reach; r++)
        for (var c = column - reach; c <= column + reach; c++)
          for (final stop in _cells[(r, c)] ?? const <int>[])
            if (metresBetween(place, stops[stop].position) case final metres
                when metres <= radius)
              stop: metres,
    };
  }

  late final List<List<(int, int)>> _calls = () {
    final calls = List.generate(stops.length, (_) => <(int, int)>[]);
    for (var p = 0; p < patterns.length; p++) {
      final along = patterns[p].stops;
      for (var i = 0; i < along.length; i++) {
        calls[along[i]].add((p, i));
      }
    }
    return calls;
  }();

  /// Which patterns call at [stop], and as their how-manieth stop.
  List<(int, int)> callsAt(int stop) => _calls[stop];

  /// The way of [pattern] from its stop [i] to its stop [j].
  List<LatLng> path(Pattern pattern, int i, int j) => [
    for (var k = i; k < j; k++) ...[
      stops[pattern.stops[k]].position,
      ...?_shapes[(pattern.stops[k], pattern.stops[k + 1])],
    ],
    stops[pattern.stops[j]].position,
  ];
}

/// Good enough within a city, and much faster than on a round earth.
double metresBetween(LatLng a, LatLng b) {
  const degree = 111320;
  final north = (a.latitude - b.latitude) * degree;
  final east =
      (a.longitude - b.longitude) * degree * cos(a.latitude * pi / 180);
  return sqrt(north * north + east * east);
}
