import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:osm_transit_planner/core/zones.dart';

/// One part of a journey, travelled in one way.
@immutable
class Stage {
  const new({
    required this.from,
    required this.to,
    required this.mode,
    this.stay = Duration.zero,
    this.leave,
    this.arrive,
  });

  factory fromJson(Map<String, dynamic> json) {
    DateTime? time(String key) => switch (json[key]) {
      final String text => DateTime.parse(text).toLocal(),
      _ => null,
    };
    return Stage(
      from: Place.fromJson(json['from'] as Map<String, dynamic>),
      to: Place.fromJson(json['to'] as Map<String, dynamic>),
      mode: TravelMode.values.byName(json['mode'] as String),
      stay: Duration(minutes: json['stay'] as int),
      leave: time('leave'),
      arrive: time('arrive'),
    );
  }

  final Place from;
  final Place to;
  final TravelMode mode;

  /// How long to stay at [to] before the next stage, at least.
  final Duration stay;

  /// When to leave [from], at the earliest. Null leaves it to the other times
  /// of the journey.
  final DateTime? leave;

  /// When to be at [to], at the latest.
  final DateTime? arrive;

  /// The clocks to show the times of its [trip] by.
  String? startZone(Itinerary? trip) => from.tz ?? trip?.startZone ?? to.tz;
  String? endZone(Itinerary? trip) => to.tz ?? trip?.endZone ?? from.tz;

  Stage copyWith({Place? from, Place? to, TravelMode? mode, Duration? stay}) =>
      Stage(
        from: from ?? this.from,
        to: to ?? this.to,
        mode: mode ?? this.mode,
        stay: stay ?? this.stay,
        leave: leave,
        arrive: arrive,
      );

  Map<String, dynamic> toJson() => {
    'from': from.toJson(),
    'to': to.toJson(),
    'mode': mode.name,
    'stay': stay.inMinutes,
    'leave': leave?.toUtc().toIso8601String(),
    'arrive': arrive?.toUtc().toIso8601String(),
  };

  /// The same with these times only.
  Stage withTimes({DateTime? leave, DateTime? arrive}) => Stage(
    from: from,
    to: to,
    mode: mode,
    stay: stay,
    leave: leave,
    arrive: arrive,
  );
}

/// Stages one after the other: each starts where the last one ended.
@immutable
class Journey {
  const new(this.stages);

  final List<Stage> stages;

  /// The times that are set, each with the zone to show it in.
  Iterable<(DateTime, String?)> get times sync* {
    for (final stage in stages) {
      if (stage.leave case final time?) yield (time, stage.startZone(null));
      if (stage.arrive case final time?) yield (time, stage.endZone(null));
    }
  }

  /// This journey, or once all its [times] are over the same one on the first
  /// day that has them ahead of [now].
  Journey upcoming(DateTime now) {
    if (times.isEmpty || times.any((t) => !t.$1.isBefore(now))) return this;
    var days = 1;
    while (_later(days).times.any((t) => t.$1.isBefore(now))) {
      days++;
    }
    return _later(days);
  }

  Journey _later(int days) => Journey([
    for (final s in stages)
      s.withTimes(
        leave: s.leave == null
            ? null
            : addDays(s.leave!, days, s.startZone(null)),
        arrive: s.arrive == null
            ? null
            : addDays(s.arrive!, days, s.endZone(null)),
      ),
  ]);

  Journey _change(int i, Stage stage) =>
      Journey([...stages.take(i), stage, ...stages.skip(i + 1)]);

  /// Goes on to [place] in the way of the last stage.
  Journey add(Place place) => Journey([
    ...stages,
    Stage(from: stages.last.to, to: place, mode: stages.last.mode),
  ]);

  /// Stage [i] goes by way of [place].
  Journey split(int i, Place place) {
    final stage = stages[i];
    return Journey([
      ...stages.take(i),
      Stage(from: stage.from, to: place, mode: stage.mode, leave: stage.leave),
      stage.copyWith(from: place).withTimes(arrive: stage.arrive),
      ...stages.skip(i + 1),
    ]);
  }

  /// Without stage [i]; the one after it starts where [i] did, unless [i] was
  /// the first. A time at an end of the journey moves to its new end, if that
  /// has none.
  Journey remove(int i) {
    final gone = stages[i];
    final rest = Journey([...stages.take(i), ...stages.skip(i + 1)]);
    if (i == stages.length - 1) {
      final last = rest.stages.last;
      return rest.withTimes(
        i - 1,
        leave: last.leave,
        arrive: last.arrive ?? gone.arrive,
      );
    }
    final next = stages[i + 1];
    if (i == 0) {
      return rest.withTimes(
        0,
        leave: next.leave ?? gone.leave,
        arrive: next.arrive,
      );
    }
    return rest._change(
      i,
      next
          .copyWith(from: gone.from)
          .withTimes(leave: gone.leave, arrive: next.arrive),
    );
  }

  Journey withMode(int i, TravelMode mode) =>
      _change(i, stages[i].copyWith(mode: mode));

  Journey withStay(int i, Duration stay) =>
      _change(i, stages[i].copyWith(stay: stay));

  /// Stage [i] has these times only.
  Journey withTimes(int i, {DateTime? leave, DateTime? arrive}) =>
      _change(i, stages[i].withTimes(leave: leave, arrive: arrive));

  /// With [change] made to all its places.
  Journey withPlaces(Place Function(Place place) change) => Journey([
    for (final s in stages) s.copyWith(from: change(s.from), to: change(s.to)),
  ]);

  Journey withEnds(Place from, Place to) {
    final last = stages.length - 1;
    final start = _change(0, stages.first.copyWith(from: from));
    return start._change(last, start.stages[last].copyWith(to: to));
  }

  /// The way back, with the same stays at the same places. Only the times at
  /// its two ends still make sense.
  Journey get reversed => Journey([
    for (var i = stages.length - 1; i >= 0; i--)
      Stage(
        from: stages[i].to,
        to: stages[i].from,
        mode: stages[i].mode,
        stay: i == 0 ? Duration.zero : stages[i - 1].stay,
        leave: i == stages.length - 1 ? stages.first.leave : null,
        arrive: i == 0 ? stages.last.arrive : null,
      ),
  ]);
}

/// When each stage of a [Journey] happens.
@immutable
class JourneyPlan {
  const new(
    this.journey,
    this.trips, {
    this.missing = const {},
    this.offline = false,
  });

  final Journey journey;

  /// One for each stage; null for the [missing] ones and those that hang on
  /// them.
  final List<Itinerary?> trips;

  /// The stages that have no way to go.
  final Set<int> missing;

  /// Some of it comes from downloaded timetables.
  final bool offline;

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
    return JourneyPlan(journey, trips, missing: _missing, offline: _offline);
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
      if (atOnce.contains(i)) continue;
      final stage = _stages[i];
      final next = i + 1 < _stages.length ? _stages[i + 1] : null;
      final gone = (next?.leave ?? latest[i + 1]?.start)?.subtract(stage.stay);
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
    final page = await api.plan(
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
