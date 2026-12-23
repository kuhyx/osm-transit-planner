import 'dart:math';

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/timetable.dart';
import 'package:osm_transit_planner/core/trip.dart';

/// How long to walk [metres] of straight line: streets are 1.3 times longer,
/// and people walk 1.25 m/s.
int walkSeconds(double metres) => (metres * 1.3 / 1.25).round();

/// From one stop of a run to a later one. Times are seconds since 1970.
class Ride {
  const new(this.pattern, this.run, this.day, this.board, this.leave);

  final Pattern pattern;
  final Run run;

  /// When the service day of the run starts.
  final int day;
  final int board;
  final int leave;

  int get departure => day + run.departure(board);
  int get arrival => day + run.arrival(leave);
}

class Journey {
  const new(this.rides, {required this.access, required this.egress});

  final List<Ride> rides;

  /// Seconds on foot to the first stop and from the last one.
  final int access;
  final int egress;

  int get start => rides.first.departure - access;
  int get end => rides.last.arrival + egress;
}

/// Being at [stop] at [time], with the way there.
class _At {
  const new(this.time, this.stop, [this.before, this.ride]);

  final int time;
  final int stop;
  final _At? before;
  final Ride? ride;
}

/// Finds the trips worth taking between two points: none of them leaves
/// earlier, arrives later and has more changes than another.
///
/// This is range RAPTOR: every round adds one ride, and the search runs from
/// the last departure back to the first, so that what a later departure
/// reaches as early need not be looked at again.
class Router {
  new(
    this.table,
    this.from,
    this.to, {
    this.vehicles = const {...Vehicle.values},
    this.wheelchair = false,
  });

  static const _rides = 6;
  static const _changeSeconds = 60;
  static const _changeMetres = 600.0;
  static const int _never = 0x3fffffff;

  final Timetable table;
  final LatLng from;
  final LatLng to;
  final Set<Vehicle> vehicles;
  final bool wheelchair;

  late final Map<int, int> _access = _walks(from);
  late final Map<int, int> _egress = _walks(to);
  final Map<int, Map<int, int>> _changes = {};

  /// The search counts seconds from here. Android keeps numbers over 30 bits,
  /// like seconds since 1970, as objects: that made it 10 times slower.
  int _zero = 0;

  /// The days to look at and when they start, by each clock of the table.
  List<List<(int, int)>> _days = const [];
  List<List<_At?>> _ready = const [];
  List<List<int>> _arrived = const [];
  List<int> _goal = const [];

  /// Seconds on foot to the stops around [place].
  Map<int, int> _walks(LatLng place) {
    var near = table.stopsNear(place, 1000);
    if (near.isEmpty) {
      near =
          (table.stopsNear(place, 5000).entries.toList()
                ..sort((a, b) => a.value.compareTo(b.value)))
              .take(10)
              .fold({}, (all, e) => all..[e.key] = e.value);
    }
    return near.map((stop, metres) => MapEntry(stop, walkSeconds(metres)));
  }

  Map<int, int> _changesFrom(int stop) => _changes[stop] ??= table
      .stopsNear(table.stops[stop].position, _changeMetres)
      .map((to, metres) => MapEntry(to, walkSeconds(metres) + _changeSeconds));

  bool _usable(int stop) => !wheelchair || table.stops[stop].stepFree;

  /// The trips that leave between [first] and [last] and arrive no later than
  /// [arrival], from the last one back until there are [enough].
  List<Journey> search({
    required int first,
    required int last,
    int? arrival,
    int enough = _never,
  }) {
    int day(int time) => table.dayOf(
      DateTime.fromMillisecondsSinceEpoch(time * 1000, isUtc: true),
    );
    _zero = first;
    final limit = arrival == null ? _never : arrival - first;
    _days = [
      for (var zone = 0; zone < table.zones.length; zone++)
        [
          for (var d = max(0, day(first) - 1); d <= day(last) + 1; d++)
            if (table.knownDay(d) != null) (d, table.startOf(d, zone) - first),
        ],
    ];
    final count = table.stops.length;
    _ready = List.generate(_rides, (_) => List.filled(count, null));
    _arrived = List.generate(_rides, (_) => List.filled(count, _never));
    _goal = List.filled(_rides, min(_never, limit + 1));
    final found = <Journey>[];
    for (var t = last - first; t >= 0 && found.length < enough; t -= 60) {
      var marked = <int>{};
      for (final MapEntry(key: stop, value: walk) in _access.entries) {
        _wait(0, _At(t + walk, stop), marked);
      }
      for (var round = 0; round < _rides && marked.isNotEmpty; round++) {
        final landed = <int, _At>{};
        for (final MapEntry(key: pattern, value: stop) in _boardable(
          marked,
        ).entries) {
          _scan(table.patterns[pattern], stop, round, landed);
        }
        _At? best;
        marked = {};
        for (final at in landed.values) {
          final walk = _egress[at.stop];
          if (walk != null && at.time + walk < _goal[round]) {
            best = at;
            _goal.fillRange(round, _rides, at.time + walk);
          }
          if (round + 1 == _rides) continue;
          for (final MapEntry(key: stop, value: walk) in _changesFrom(
            at.stop,
          ).entries) {
            _wait(round + 1, _At(at.time + walk, stop, at), marked);
          }
        }
        if (best == null) continue;
        final journey = _journey(best, limit);
        // It waits long on the way: a later search finds it from there.
        if (journey.start <= last) found.add(journey);
      }
    }
    return found;
  }

  /// Keeps [at] when it is the earliest at its stop with so few rides.
  void _wait(int round, _At at, Set<int> marked) {
    if (at.time >= _goal[round]) return;
    if (at.time >= (_ready[round][at.stop]?.time ?? _never)) return;
    for (var r = round; r < _rides; r++) {
      if (at.time < (_ready[r][at.stop]?.time ?? _never)) {
        _ready[r][at.stop] = at;
      }
    }
    marked.add(at.stop);
  }

  /// The patterns to look at, with the first stop to board each.
  Map<int, int> _boardable(Set<int> stops) {
    final result = <int, int>{};
    for (final stop in stops) {
      if (!_usable(stop)) continue;
      for (final (pattern, i) in table.callsAt(stop)) {
        if (i >= (result[pattern] ?? _never)) continue;
        final p = table.patterns[pattern];
        if (p.canBoard(i) && vehicles.contains(p.line.vehicle)) {
          result[pattern] = i;
        }
      }
    }
    return result;
  }

  void _scan(Pattern pattern, int from, int round, Map<int, _At> landed) {
    _At? before;
    Ride? on;
    for (var i = from; i < pattern.stops.length; i++) {
      final stop = pattern.stops[i];
      if (!_usable(stop)) continue;
      if (on != null && pattern.canLeave(i)) {
        final ride = Ride(pattern, on.run, on.day, on.board, i);
        final time = ride.arrival;
        if (time < _arrived[round][stop] && time < _goal[round]) {
          for (var r = round; r < _rides; r++) {
            _arrived[r][stop] = min(_arrived[r][stop], time);
          }
          landed[stop] = _At(time, stop, before, ride);
        }
      }
      final ready = _ready[round][stop];
      if (ready == null || !pattern.canBoard(i)) continue;
      final now = on == null ? _never : on.day + on.run.departure(i);
      if (now <= ready.time) continue;
      final next = _next(pattern, i, ready.time, now);
      if (next != null) (on, before) = (next, ready);
    }
  }

  /// The first run to leave stop [i] at [time] or later, if before [limit].
  Ride? _next(Pattern pattern, int i, int time, int limit) {
    final runs = pattern.runs;
    Ride? best;
    var before = limit;
    for (final (day, start) in _days[pattern.zone]) {
      var low = 0;
      var high = runs.length;
      while (low < high) {
        final middle = (low + high) >> 1;
        if (start + runs[middle].start + pattern.latest[i] < time) {
          low = middle + 1;
        } else {
          high = middle;
        }
      }
      for (; low < runs.length && start + runs[low].start < before; low++) {
        final run = runs[low];
        final departure = start + run.departure(i);
        if (departure < time || departure >= before) continue;
        if (!_runs(run, day)) continue;
        best = Ride(pattern, run, start, i, i);
        before = departure;
      }
    }
    return best;
  }

  /// The trip that ends with [last]. Several places to change between the same
  /// two runs are as good for the search; people want the shortest walk.
  Journey _journey(_At last, int limit) {
    final rides = <Ride>[];
    for (_At? at = last; at != null; at = at.before) {
      if (at.ride case final ride?) rides.insert(0, ride);
    }
    for (var i = rides.length - 2; i >= 0; i--) {
      final (a, b) = (rides[i], rides[i + 1]);
      final change = _changesFrom(a.pattern.stops[a.leave]);
      final walk = change[b.pattern.stops[b.board]]!;
      rides[i] = _latest(a, b.departure - walk);
    }
    for (var i = 1; i < rides.length; i++) {
      final (off, on) = _bestChange(rides[i - 1], rides[i]);
      final (a, b) = (rides[i - 1], rides[i]);
      rides[i - 1] = Ride(a.pattern, a.run, a.day, a.board, off);
      rides[i] = Ride(b.pattern, b.run, b.day, on, b.leave);
    }

    final a = rides.first;
    var (board, access, best) = (a.board, 0, -_never);
    for (var i = 0; i < a.leave; i++) {
      final walk = _access[a.pattern.stops[i]];
      if (walk == null || !a.pattern.canBoard(i)) continue;
      if (!_usable(a.pattern.stops[i])) continue;
      final departure = a.day + a.run.departure(i);
      if (departure - walk < 0 || departure - 2 * walk <= best) continue;
      (board, access, best) = (i, walk, departure - 2 * walk);
    }
    rides.first = Ride(a.pattern, a.run, a.day, board, a.leave);

    final z = rides.last;
    var (leave, egress, least) = (z.leave, 0, _never);
    for (var i = z.board + 1; i < z.pattern.stops.length; i++) {
      final walk = _egress[z.pattern.stops[i]];
      if (walk == null || !z.pattern.canLeave(i)) continue;
      if (!_usable(z.pattern.stops[i])) continue;
      final time = z.day + z.run.arrival(i);
      if (time + walk > limit || time + 2 * walk >= least) continue;
      (leave, egress, least) = (i, walk, time + 2 * walk);
    }
    rides.last = Ride(z.pattern, z.run, z.day, z.board, leave);
    return Journey(
      [
        for (final r in rides)
          Ride(r.pattern, r.run, _zero + r.day, r.board, r.leave),
      ],
      access: access,
      egress: egress,
    );
  }

  /// The last run like [ride] that arrives by [limit], to wait less.
  Ride _latest(Ride ride, int limit) {
    var best = ride;
    for (final (day, start) in _days[ride.pattern.zone]) {
      for (final run in ride.pattern.runs) {
        final later = Ride(ride.pattern, run, start, ride.board, ride.leave);
        final better = later.departure > best.departure;
        if (better && later.arrival <= limit && _runs(run, day)) best = later;
      }
    }
    return best;
  }

  bool _runs(Run run, int day) =>
      run.runsOn(table.knownDay(day)!) && (!wheelchair || run.wheelchair);

  /// Where to leave [a] and board [b] to walk the least.
  (int, int) _bestChange(Ride a, Ride b) {
    var best = (a.leave, b.board);
    var least = _never;
    for (var i = a.board + 1; i < a.pattern.stops.length; i++) {
      final walks = _changesFrom(a.pattern.stops[i]);
      if (!a.pattern.canLeave(i) || !_usable(a.pattern.stops[i])) continue;
      final time = a.day + a.run.arrival(i);
      for (var j = 0; j < b.leave; j++) {
        final walk = walks[b.pattern.stops[j]];
        if (walk == null || walk >= least || !b.pattern.canBoard(j)) continue;
        if (!_usable(b.pattern.stops[j])) continue;
        if (time + walk > b.day + b.run.departure(j)) continue;
        (best, least) = ((i, j), walk);
      }
    }
    return best;
  }
}
