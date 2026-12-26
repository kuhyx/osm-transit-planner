import 'package:flutter/foundation.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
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

/// A time that is set: to leave the start of a stage, or to be at its end.
typedef Target = ({int stage, bool arrive, DateTime time});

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

  /// The times that are set, from the first on.
  Iterable<Target> get targets sync* {
    for (final (i, stage) in stages.indexed) {
      if (stage.leave case final time?) {
        yield (stage: i, arrive: false, time: time);
      }
      if (stage.arrive case final time?) {
        yield (stage: i, arrive: true, time: time);
      }
    }
  }

  /// With [time] in place of that of [target].
  Journey withTarget(Target target, DateTime? time) {
    final (:stage, :arrive, time: _) = target;
    return withTimes(
      stage,
      leave: arrive ? stages[stage].leave : time,
      arrive: arrive ? time : stages[stage].arrive,
    );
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
