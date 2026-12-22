import 'dart:math';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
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
  new(this.line, this.stops, this._rules, this.runs)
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
    required this.zone,
    required this.firstDay,
    required this.dayCount,
    required this.stops,
    required this.patterns,
    required this._shapes,
  });

  factory parse(Uint8List bytes) {
    final data = ByteReader(bytes);
    if (data.text() != 'OTP' || data.number() != version) {
      throw const FormatException('not a timetable of this version');
    }
    final zone = data.text();
    final firstDay = DateTime.utc(1970).add(Duration(days: data.number()));
    final dayCount = data.number();
    final agencies = data.list(data.text);
    final lines = data.list(() {
      final agency = agencies[data.number()];
      final vehicle = Vehicle.values[data.number()];
      final label = data.text();
      int? color() => switch (data.number()) {
        0 => null,
        final c => 0xff000000 | c - 1,
      };
      return Line(
        vehicle: vehicle,
        label: label,
        color: color(),
        textColor: color(),
        agency: agency,
      );
    });
    var last = (0, 0);
    LatLng position() => data.position(last, (at) => last = at);
    var name = '';
    final stops = data.list(() {
      final own = data.text();
      if (own.isNotEmpty) name = own;
      return OfflineStop(name, data.text(), position(), stepFree: !data.flag());
    });
    final profiles = data.list(() {
      final times = Int32List(data.number());
      for (var i = 1; i < times.length; i++) {
        times[i] = times[i - 1] + data.number();
      }
      return times;
    });
    final days = data.list(
      () => Uint8List.fromList(
        List.generate((dayCount + 6) ~/ 7, (_) => data.number()),
      ),
    );
    final patterns = data.list(() {
      final line = lines[data.number()];
      final headsign = data.text();
      var stop = 0;
      final along = data.list(() => stop += data.signed());
      final rules = data.flag()
          ? List.generate(along.length, (_) => data.number(), growable: false)
          : const <int>[];
      var start = 0;
      return Pattern(
        Line(
          vehicle: line.vehicle,
          label: line.label,
          headsign: headsign.isEmpty ? null : headsign,
          color: line.color,
          textColor: line.textColor,
          agency: line.agency,
        ),
        along,
        rules,
        data.list(() {
          start += data.number();
          final times = profiles[data.number()];
          final service = data.number();
          return Run(
            start,
            times,
            days[service >> 1],
            wheelchair: service.isOdd,
          );
        }),
      );
    });
    final shapes = <(int, int), List<LatLng>>{};
    for (var n = data.number(); n > 0; n--) {
      final hop = (data.number(), data.number());
      final from = stops[hop.$1].position;
      last = ((from.latitude * 1e5).round(), (from.longitude * 1e5).round());
      shapes[hop] = data.list(position);
    }
    return Timetable._(
      zone: zone,
      firstDay: firstDay,
      dayCount: dayCount,
      stops: stops,
      patterns: patterns,
      shapes: shapes,
    );
  }

  /// Grows when the file format changes; older apps keep what they have.
  static const version = 1;

  final String zone;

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

  /// When service day number [day] starts, in seconds since 1970. Timetables
  /// count from 12 hours before noon, so that clock changes do not matter.
  int startOf(int day) {
    final noon = firstDay.add(Duration(days: day, hours: 12));
    return instantOf(noon, zone).millisecondsSinceEpoch ~/ 1000 - 12 * 3600;
  }

  /// The number of the service day of [time].
  int dayOf(DateTime time) {
    final wall = wallClock(time, zone);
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
