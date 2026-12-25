import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

/// One part of a journey, travelled in one way.
@immutable
class Stage {
  const new({
    required this.from,
    required this.to,
    required this.mode,
    this.stay = Duration.zero,
  });

  final Place from;
  final Place to;
  final TravelMode mode;

  /// How long to stay at [to] before the next stage, at least.
  final Duration stay;

  /// The clocks to show the times of its [trip] by.
  String? startZone(Itinerary? trip) => from.tz ?? trip?.startZone ?? to.tz;
  String? endZone(Itinerary? trip) => to.tz ?? trip?.endZone ?? from.tz;

  Stage copyWith({Place? from, Place? to, TravelMode? mode, Duration? stay}) =>
      Stage(
        from: from ?? this.from,
        to: to ?? this.to,
        mode: mode ?? this.mode,
        stay: stay ?? this.stay,
      );
}

/// Stages one after the other: each starts where the last one ended.
@immutable
class Journey {
  const new(this.stages, {this.leave, this.arrive});

  final List<Stage> stages;

  /// When to set off. Null means as late as [arrive] allows, or now without it.
  final DateTime? leave;

  /// When to be at the end of the last stage, at the latest.
  final DateTime? arrive;

  Journey _with(List<Stage> stages) =>
      Journey(stages, leave: leave, arrive: arrive);

  Journey _change(int i, Stage stage) =>
      _with([...stages.take(i), stage, ...stages.skip(i + 1)]);

  /// Goes on to [place] in the way of the last stage.
  Journey add(Place place) => _with([
    ...stages,
    Stage(from: stages.last.to, to: place, mode: stages.last.mode),
  ]);

  /// Stage [i] goes by way of [place].
  Journey split(int i, Place place) => _with([
    ...stages.take(i),
    stages[i].copyWith(to: place, stay: Duration.zero),
    stages[i].copyWith(from: place),
    ...stages.skip(i + 1),
  ]);

  /// Without stage [i]; the one after it starts where [i] did, unless [i] was
  /// the first.
  Journey remove(int i) => _with([
    ...stages.take(i),
    for (final next in stages.skip(i + 1).take(1))
      if (i == 0) next else next.copyWith(from: stages[i].from),
    ...stages.skip(i + 2),
  ]);

  Journey withMode(int i, TravelMode mode) =>
      _change(i, stages[i].copyWith(mode: mode));

  Journey withStay(int i, Duration stay) =>
      _change(i, stages[i].copyWith(stay: stay));

  Journey withEnds(Place from, Place to) {
    final last = stages.length - 1;
    final start = _change(0, stages.first.copyWith(from: from));
    return start._change(last, start.stages[last].copyWith(to: to));
  }

  Journey withTimes({DateTime? leave, DateTime? arrive}) =>
      Journey(stages, leave: leave, arrive: arrive);

  /// The way back, with the same stays at the same places.
  Journey get reversed => _with([
    for (var i = stages.length - 1; i >= 0; i--)
      Stage(
        from: stages[i].to,
        to: stages[i].from,
        mode: stages[i].mode,
        stay: i == 0 ? Duration.zero : stages[i - 1].stay,
      ),
  ]);
}

/// When each stage of a [Journey] happens.
@immutable
class JourneyPlan {
  const new(
    this.trips, {
    this.missing,
    this.late = Duration.zero,
    this.offline = false,
  });

  /// One for each stage; null for the [missing] one and those that hang on it.
  final List<Itinerary?> trips;

  /// The stage that has no way to go.
  final int? missing;

  /// How long after the wanted time the journey ends.
  final Duration late;

  /// Some of it comes from downloaded timetables.
  final bool offline;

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

  List<Stage> get _stages => journey.stages;

  Future<JourneyPlan> plan() async {
    final arrive = journey.arrive;
    return (journey.leave == null && arrive != null
            ? await _backward(arrive)
            : null) ??
        await _forward(journey.leave ?? now);
  }

  /// Each stage as early as the one before it allows.
  Future<JourneyPlan> _forward(DateTime start) async {
    final trips = <Itinerary?>[];
    var ready = start;
    for (final (i, stage) in _stages.indexed) {
      final trip =
          (i == _stages.length - 1 ? await _justInTime(stage, ready) : null) ??
          await _after(stage, ready);
      if (trip == null) return _stopped(i, trips);
      trips.add(trip);
      ready = trip.end.add(stage.stay);
    }
    final late = trips.last!.end.difference(journey.arrive ?? trips.last!.end);
    return JourneyPlan(
      trips,
      late: late.isNegative ? Duration.zero : late,
      offline: _offline,
    );
  }

  /// With both times set, the last stage ends when it should.
  Future<Itinerary?> _justInTime(Stage stage, DateTime ready) async {
    final arrive = journey.arrive;
    if (journey.leave == null || arrive == null) return null;
    final trip = await _before(stage, arrive);
    return trip == null || trip.start.isBefore(ready) ? null : trip;
  }

  /// Each stage as late as the one after it allows; null if that would have to
  /// start in the past.
  Future<JourneyPlan?> _backward(DateTime arrive) async {
    final trips = <Itinerary?>[];
    var due = arrive;
    for (var i = _stages.length - 1; i >= 0; i--) {
      if (i < _stages.length - 1) due = due.subtract(_stages[i].stay);
      if (due.isBefore(now)) return null;
      final trip = await _before(_stages[i], due);
      if (trip == null) {
        return JourneyPlan(
          [...List.filled(i + 1, null), ...trips],
          missing: i,
          offline: _offline,
        );
      }
      trips.insert(0, trip);
      due = trip.start;
    }
    return due.isBefore(now) ? null : JourneyPlan(trips, offline: _offline);
  }

  JourneyPlan _stopped(int i, List<Itinerary?> trips) => JourneyPlan(
    [...trips, ...List.filled(_stages.length - i, null)],
    missing: i,
    offline: _offline,
  );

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
