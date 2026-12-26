import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

/// Two times in a row that cannot both be kept. The first can be at the
/// `latest` for the second to stay, if that is not over yet; the second can be
/// at the `earliest` for the first to stay.
typedef Clash = ({
  Target first,
  Target second,
  DateTime? latest,
  DateTime earliest,
});

/// When each stage of a [Journey] happens.
@immutable
class JourneyPlan {
  const new(
    this.journey,
    this.trips, {
    this.missing = const {},
    this.offline = false,
    this.clash,
  });

  final Journey journey;

  /// One for each stage; null for the [missing] ones and those that hang on
  /// them.
  final List<Itinerary?> trips;

  /// The stages that have no way to go.
  final Set<int> missing;

  /// Some of it comes from downloaded timetables.
  final bool offline;

  /// The first two times that cannot both be kept.
  final Clash? clash;

  /// How long after its time to arrive stage [i] ends.
  Duration late(int i) => _over(trips[i]?.end, journey.stages[i].arrive);

  /// How long after its time to leave the stage before [i] lets go.
  Duration heldUp(int i) => i == 0
      ? Duration.zero
      : _over(
          trips[i - 1]?.end.add(journey.stages[i - 1].stay),
          journey.stages[i].leave,
        );

  static Duration _over(DateTime? time, DateTime? limit) =>
      time == null || limit == null || time.isBefore(limit)
      ? Duration.zero
      : time.difference(limit);

  /// All stages as one trip, to draw it; null if none has a way.
  Itinerary? get whole {
    final all = trips.nonNulls.toList();
    if (all.isEmpty) return null;
    return Itinerary(
      start: all.first.start,
      end: all.last.end,
      transfers: all.fold(0, (sum, t) => sum + t.transfers),
      legs: [for (final trip in all) ...trip.legs],
    );
  }
}

/// Finds the trips of a [Journey].
class JourneyPlanner {
  new(this._api);

  final TripSource _api;

  /// Streets take as long at any time, so each way is asked for once.
  final _streets = <(LatLng, LatLng, TravelMode), Itinerary?>{};

  void forget() => _streets.clear();

  Future<JourneyPlan> plan(
    Journey journey, {
    required DateTime now,
    required Set<Vehicle> vehicles,
    required bool wheelchair,
  }) => _Planning(
    journey,
    now: now,
    vehicles: vehicles,
    wheelchair: wheelchair,
    api: _api,
    streets: _streets,
  ).plan();
}

class _Planning {
  new(
    this.journey, {
    required this.now,
    required this.vehicles,
    required this.wheelchair,
    required this.api,
    required this.streets,
  });

  final Journey journey;
  final DateTime now;
  final Set<Vehicle> vehicles;
  final bool wheelchair;
  final TripSource api;
  final Map<(LatLng, LatLng, TravelMode), Itinerary?> streets;
  bool _offline = false;
  final _missing = <int>{};

  /// The stages that must end before their own time to arrive.
  final _hurried = <int>{};
  final _asked = <(Stage, DateTime, bool), PlanPage>{};

  List<Stage> get _stages => journey.stages;

  /// The stages that wait for nothing: those with a time to leave, and what
  /// follows them until there is a time to arrive.
  Set<int> _atOnce() {
    final found = <int>{};
    for (final (i, stage) in _stages.indexed) {
      final goesOn =
          found.contains(i - 1) &&
          _stages[i - 1].arrive == null &&
          stage.arrive == null;
      if (stage.leave != null || goesOn) found.add(i);
    }
    return found;
  }

  /// First from the last stage back, how late each can be; then from the first
  /// on, when each is.
  Future<JourneyPlan> plan() async {
    final (latest, waiting) = await _backward();
    final trips = <Itinerary?>[];
    DateTime? ready = _stages.first.leave ?? now;
    for (final (i, stage) in _stages.indexed) {
      if (i > 0) ready = _pick(ready, stage.leave, later: true);
      final trip = waiting.contains(i)
          ? null
          : await _forward(i, latest[i], ready);
      trips.add(trip);
      ready = trip?.end.add(stage.stay);
    }
    final clash = await _clash(JourneyPlan(journey, trips));
    return JourneyPlan(
      journey,
      trips,
      missing: _missing,
      offline: _offline,
      clash: clash,
    );
  }

  /// The first two times in a row that cannot both be kept. Looks closer only
  /// where [plan] had to give way, as that may ask for more timetables.
  Future<Clash?> _clash(JourneyPlan plan) async {
    final targets = journey.targets.toList();
    for (var n = 1; n < targets.length; n++) {
      final (first, second) = (targets[n - 1], targets[n]);
      final hurried = first.arrive && _hurried.contains(first.stage);
      final late = second.arrive
          ? plan.late(second.stage)
          : plan.heldUp(second.stage);
      if (!hurried && late == Duration.zero) continue;
      final earliest = await _earliest(first, second);
      if (earliest == null || !earliest.isAfter(second.time)) continue;
      final latest = await _latest(first, second);
      // Nothing but now holds up the way to the first time.
      final end = plan.trips[first.stage]?.end;
      final tooSoon =
          latest == null ||
          latest.isBefore(now) ||
          (n == 1 && first.arrive && end != null && end.isAfter(latest));
      return (
        first: first,
        second: second,
        latest: tooSoon ? null : _minute(latest),
        earliest: _minute(earliest, up: true),
      );
    }
    return null;
  }

  /// The stages between two times.
  static (int, int) _between(Target first, Target second) => (
    first.stage + (first.arrive ? 1 : 0),
    second.stage + (second.arrive ? 1 : 0),
  );

  /// When [second] can be at the earliest if [first] is kept; null if there is
  /// no way.
  Future<DateTime?> _earliest(Target first, Target second) async {
    final (begin, end) = _between(first, second);
    var time = first.arrive
        ? first.time.add(_stages[first.stage].stay)
        : first.time;
    for (var i = begin; i < end; i++) {
      final trip = await _after(_stages[i], time);
      if (trip == null) return null;
      time = i == second.stage ? trip.end : trip.end.add(_stages[i].stay);
    }
    return time;
  }

  /// When [first] can be at the latest if [second] is kept; null if there is
  /// no way.
  Future<DateTime?> _latest(Target first, Target second) async {
    final (begin, end) = _between(first, second);
    var time = second.time;
    for (var i = end - 1; i >= begin; i--) {
      if (i != second.stage) time = time.subtract(_stages[i].stay);
      final trip = await _before(_stages[i], time);
      if (trip == null) return null;
      time = trip.start;
    }
    return first.arrive ? time.subtract(_stages[first.stage].stay) : time;
  }

  /// The full minute before [time], or the one after it if [up].
  static DateTime _minute(DateTime time, {bool up = false}) {
    const minute = Duration.microsecondsPerMinute;
    final over = time.microsecondsSinceEpoch % minute;
    if (over == 0) return time;
    return time.add(Duration(microseconds: up ? minute - over : -over));
  }

  /// The [latest] trip of stage [i] if there is time to catch it, or else the
  /// first one once [ready].
  Future<Itinerary?> _forward(int i, Itinerary? latest, DateTime? ready) async {
    if (ready == null) return latest;
    if (latest != null && !latest.start.isBefore(ready)) return latest;
    final trip = await _after(_stages[i], ready);
    if (trip == null) _missing.add(i);
    return trip;
  }

  /// The latest trip of each stage that lets the ones after it be in time, and
  /// the stages that cannot know theirs, as one after them has no way.
  Future<(Map<int, Itinerary>, Set<int>)> _backward() async {
    final latest = <int, Itinerary>{};
    final waiting = <int>{};
    final atOnce = _atOnce();
    for (var i = _stages.length - 1; i >= 0; i--) {
      final stage = _stages[i];
      final next = i + 1 < _stages.length ? _stages[i + 1] : null;
      final gone = (next?.leave ?? latest[i + 1]?.start)?.subtract(stage.stay);
      if (gone != null && (stage.arrive?.isAfter(gone) ?? false)) {
        _hurried.add(i);
      }
      if (atOnce.contains(i)) continue;
      final due = _pick(stage.arrive, gone, later: false);
      if (due == null) {
        if (waiting.contains(i + 1)) waiting.add(i);
        continue;
      }
      // Too late already: as soon as it can be.
      if (due.isBefore(now)) continue;
      final trip = await _before(stage, due);
      if (trip == null) {
        _missing.add(i);
        waiting.add(i);
      } else {
        latest[i] = trip;
      }
    }
    return (latest, waiting);
  }

  /// The [later] or the earlier one of two times that may be missing.
  static DateTime? _pick(DateTime? a, DateTime? b, {required bool later}) =>
      a == null || b == null ? a ?? b : (a.isAfter(b) == later ? a : b);

  /// The trip that gets there first, setting off at [time] or later.
  Future<Itinerary?> _after(Stage stage, DateTime time) async {
    if (stage.mode != TravelMode.transit) {
      return (await _street(stage))?.startingAt(time);
    }
    Itinerary? best;
    for (final trip in await _rides(stage, time, arriveBy: false)) {
      if (trip.start.isBefore(time)) continue;
      if (best == null || trip.end.isBefore(best.end)) best = trip;
    }
    return best;
  }

  /// The trip that sets off last and is there at [time] or earlier.
  Future<Itinerary?> _before(Stage stage, DateTime time) async {
    if (stage.mode != TravelMode.transit) {
      final trip = await _street(stage);
      return trip?.startingAt(time.subtract(trip.duration));
    }
    Itinerary? best;
    for (final trip in await _rides(stage, time, arriveBy: true)) {
      if (trip.end.isAfter(time)) continue;
      if (best == null || trip.start.isAfter(best.start)) best = trip;
    }
    return best;
  }

  Future<Iterable<Itinerary>> _rides(
    Stage stage,
    DateTime time, {
    required bool arriveBy,
  }) async {
    final page = _asked[(stage, time, arriveBy)] ??= await api.plan(
      PlanQuery(
        from: stage.from.position,
        to: stage.to.position,
        time: time,
        arriveBy: arriveBy,
        vehicles: vehicles,
        wheelchair: wheelchair,
      ),
    );
    _offline |= page.offline;
    return page.trips.where((trip) => !trip.legs.any((leg) => leg.cancelled));
  }

  Future<Itinerary?> _street(Stage stage) async {
    final (from, to) = (stage.from.position, stage.to.position);
    if (distanceKm(from, to) > stage.mode.maxKm) return null;
    final key = (from, to, stage.mode);
    if (!streets.containsKey(key)) {
      streets[key] = (await api.direct(from, to, [
        stage.mode,
      ], now))[stage.mode];
    }
    return streets[key];
  }
}
