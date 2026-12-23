import 'dart:typed_data';

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/bytes.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/trip.dart';

/// Puts the timetables of several files together. A bus that leaves its region
/// is in the files of both: its stops and runs are taken once.
class TimetableMerger {
  new(this._firstDay, this.dayCount);

  /// The first day to keep, counted from 1970, and how many.
  final int _firstDay;
  final int dayCount;

  final List<OfflineStop> stops = [];
  final List<Pattern> patterns = [];
  final Map<(int, int), List<LatLng>> shapes = {};

  /// The clocks used, by number, and that of each stop.
  final Map<String, int> zones = {};
  final List<int> zoneOf = [];

  final Map<(String, String, LatLng, bool), int> _numbers = {};

  /// Label, headsign and stops of the patterns of the files before.
  final Set<(String, String?, String)> _known = {};

  int _zone(String name) => zones.putIfAbsent(name, () => zones.length);

  int _stop(OfflineStop stop) => _numbers.putIfAbsent(
    (stop.name, stop.platform, stop.position, stop.stepFree),
    () {
      stops.add(stop);
      zoneOf.add(0);
      return stops.length - 1;
    },
  );

  /// The days a service runs, 7 to a byte, counted from the first one to keep.
  Uint8List _days(ByteReader data, int shift, int count) {
    final own = List.generate((count + 6) ~/ 7, (_) => data.number());
    if (shift == 0 && count == dayCount) return Uint8List.fromList(own);
    final days = Uint8List((dayCount + 6) ~/ 7);
    for (var day = 0; day < dayCount; day++) {
      final from = day + shift;
      days[day ~/ 7] |= (own[from ~/ 7] >> from % 7 & 1) << day % 7;
    }
    return days;
  }

  /// Adds the rest of a file that starts on [first] and has [count] days, by
  /// the clock of [zone].
  void add(ByteReader data, String zone, int first, int count) {
    final clock = _zone(zone);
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
    final numbers = data.list(() {
      final own = data.text();
      if (own.isNotEmpty) name = own;
      return _stop(
        OfflineStop(name, data.text(), position(), stepFree: !data.flag()),
      );
    });
    final profiles = data.list(() {
      final times = Int32List(data.number());
      for (var i = 1; i < times.length; i++) {
        times[i] = times[i - 1] + data.number();
      }
      return times;
    });
    final days = data.list(() => _days(data, _firstDay - first, count));
    final seen = <(String, String?, String)>{};
    for (var n = data.number(); n > 0; n--) {
      final pattern = _pattern(data, clock, lines, numbers, profiles, days);
      final Line(:label, :headsign) = pattern.line;
      final key = (label, headsign, pattern.stops.join(' '));
      seen.add(key);
      if (!_known.contains(key)) patterns.add(pattern);
    }
    _known.addAll(seen);
    for (var n = data.number(); n > 0; n--) {
      final hop = (numbers[data.number()], numbers[data.number()]);
      final from = stops[hop.$1].position;
      last = ((from.latitude * 1e5).round(), (from.longitude * 1e5).round());
      shapes[hop] = data.list(position);
    }
    final (names, own) = data.zones(zone, numbers.length);
    for (final (i, stop) in numbers.indexed) {
      zoneOf[stop] = _zone(names[own[i]]);
    }
  }

  Pattern _pattern(
    ByteReader data,
    int zone,
    List<Line> lines,
    List<int> numbers,
    List<Int32List> profiles,
    List<Uint8List> days,
  ) {
    final line = lines[data.number()];
    final headsign = data.text();
    var stop = 0;
    final along = data.list(() => numbers[stop += data.signed()]);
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
        return Run(start, times, days[service >> 1], wheelchair: service.isOdd);
      }),
      zone: zone,
    );
  }
}
