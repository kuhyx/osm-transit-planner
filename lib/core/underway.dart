import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/follower.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/tracking.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:osm_transit_planner/core/trip_state.dart';
import 'package:osm_transit_planner/core/way.dart';

/// Puts a new trip in place; gives the time to arrive that it cannot keep.
typedef _Put = DateTime? Function();

Future<T?> _quiet<T>(Future<T> answer) async {
  try {
    return await answer;
  } on ApiException {
    return null;
  }
}

/// Goes along with the user on his trip: when he leaves the way, a new one is
/// found from where he is. Instead of a ride that may be a walk.
mixin Underway on TripState, Tracking {
  JourneyPlanner get journeys;

  /// What to call the place where he is; null while he looks at something else
  /// than the trip, which then stays as it is.
  ValueGetter<String?>? hereName;

  /// A new way has replaced the old one; `missed` is when he wanted to arrive,
  /// if it is too late for that now.
  void Function({DateTime? missed})? onNewWay;

  late final _follower = Follower(isOff: _isOff, replan: _replan);

  /// So many metres from a place is there.
  static const _close = 50;

  /// A longer walk is not what he wants instead of a ride.
  static const _farthest = Duration(hours: 1);

  /// He has been on the way: a trip that starts elsewhere may be for later, or
  /// for somebody else.
  bool _joined = false;

  /// The ends of the stages behind him.
  final _reached = <LatLng>[];

  /// The trip is another one now.
  void forgetProgress() {
    _joined = false;
    _reached.clear();
  }

  /// How many stages are behind him. Those ahead can be changed meanwhile.
  int get _done {
    final stages = whole.stages;
    var i = 0;
    while (i < stages.length &&
        i < _reached.length &&
        stages[i].to.position == _reached[i]) {
      i++;
    }
    return i;
  }

  /// The trips that may be on in stage [i]: any on offer until one is opened.
  List<Itinerary> _trips(int i) => journey != null
      ? [?plan?.trips[i]]
      : mode == TravelMode.transit && details == null
      ? found
      : [?shown];

  /// Before its time he may be anywhere.
  bool _begun(int i) {
    if (i == 0 && whole.times.isEmpty) return true;
    final trip = journey != null
        ? plan?.trips[i]
        : mode == TravelMode.transit
        ? shown
        : directTrip;
    return trip != null && !now().isBefore(trip.start);
  }

  /// The stage he is on; null when none is, as before the trip or after it.
  int? get _stage {
    if (loading || !ready) return null;
    final i = _done;
    return i < whole.stages.length && _trips(i).isNotEmpty && _begun(i)
        ? i
        : null;
  }

  bool _left(int i, Fix fix) {
    final stage = whole.stages[i];
    return Way(
      _trips(i),
      from: stage.from.position,
      to: stage.to.position,
    ).isLeftBy(fix);
  }

  bool _isOff() {
    final i = _stage;
    return i != null &&
        (_joined || from!.kind == PlaceKind.myLocation) &&
        hereName?.call() != null &&
        _left(i, here!);
  }

  /// To be called with each new position.
  void followWay(Fix fix) {
    final i = _stage;
    if (i != null && !fix.vague) {
      final end = whole.stages[i].to.position;
      if (const Distance()(fix.position, end) > _close) {
        _joined = _joined || !_left(i, fix);
      } else if (_joined || from!.kind == PlaceKind.myLocation) {
        _reached
          ..length = i
          ..add(end);
      }
    }
    _follower.check();
  }

  @override
  void stopTracking() {
    _follower.stop();
    super.stopTracking();
  }

  /// "My location" is where he is when he asks for a trip, not where he was
  /// when he chose it.
  void startHere() {
    final (start, now) = (from, here?.position);
    if (start?.kind != PlaceKind.myLocation || now == null) return;
    if (journey != null && _done > 0) return;
    if (const Distance()(start!.position, now) <= _close) return;
    from = Place(name: start.name, position: now, kind: start.kind);
    journey = journey?.withEnds(from!, to!);
    direct = {};
  }

  Future<void> _replan() async {
    final search = searches;
    final done = _done;
    final [first, ...rest] = whole.stages.sublist(done);
    final next = first
        .copyWith(
          from: Place(
            name: hereName!()!,
            position: here!.position,
            kind: PlaceKind.myLocation,
          ),
        )
        .withTimes(arrive: first.arrive);
    final put = await (rest.isEmpty
        ? _inOneGo(next, done)
        : _inStages(Journey([next, ...rest]), done));
    if (put == null || stale(search) || hereName?.call() == null) return;
    // What else is on its way belongs to the old trip.
    searches++;
    loading = false;
    failed = false;
    savedId = null;
    from = next.from;
    final missed = put();
    _reached.clear();
    notifyListeners();
    onNewWay?.call(missed: missed);
  }

  /// Which of the stages ahead is open; negative if none is.
  int _open(int done) =>
      openStage == null ? -1 : whole.stages.indexOf(openStage!) - done;

  Future<_Put?> _inStages(Journey next, int done) async {
    final plan = await _quiet(
      journeys.plan(
        next,
        now: now(),
        vehicles: vehicles,
        wheelchair: wheelchair,
      ),
    );
    if (plan == null) return null;
    final (first, way) = (next.stages.first, plan.trips.first);
    if (way == null) {
      return first.mode == TravelMode.transit
          ? await _inStages(
              Journey([
                first.copyWith(mode: TravelMode.walk),
                ...next.stages.skip(1),
              ]),
              done,
            )
          : null;
    }
    // He had a ride for it.
    final stage = whole.stages[done];
    if (first.mode != stage.mode && way.duration > _farthest) return null;
    return () {
      final open = _open(done);
      details = open < 0 ? null : plan.trips[open];
      openStage = details == null ? null : next.stages[open];
      selected = details == null ? null : TripOption([details!]);
      journey = next;
      this.plan = plan;
      offline = plan.offline;
      return null;
    };
  }

  Future<_Put?> _inOneGo(Stage next, int done) async {
    final (start, goal) = (next.from.position, next.to.position);
    final transit = next.mode == TravelMode.transit;

    /// Those that have not left yet.
    Future<PlanPage?> rides(DateTime? due) async {
      final page = await _quiet(
        api.plan(query(start, goal, due, arriveBy: due != null)),
      );
      if (page == null) return null;
      return PlanPage(
        trips: [
          for (final trip in page.trips)
            if (!trip.start.isBefore(now())) trip,
        ],
        earlier: page.earlier,
        later: page.later,
        offline: page.offline,
      );
    }

    var due = next.arrive?.isAfter(now()) ?? false ? next.arrive : null;
    var (page, ways) = await (
      rides(due),
      _quiet(streets(start, goal, now())),
    ).wait;
    DateTime end(Itinerary way) => now().add(way.duration);

    /// The way without a ride: also when he is there on foot as soon as with
    /// any. Close to the goal the timetables have none for that reason.
    Itinerary? street() {
      if (!transit) return ways?[next.mode];
      final walk = ways?[TravelMode.walk];
      return walk != null &&
              walk.duration <= _farthest &&
              (page?.trips.every((t) => !t.end.isBefore(end(walk))) ?? false)
          ? walk
          : null;
    }

    bool rideless() => page?.trips.isEmpty ?? true;
    var way = street();
    if (due != null && (way == null ? rideless() : end(way).isAfter(due))) {
      // Too late for that: as soon as he can be there.
      due = null;
      page = await rides(null);
      way = street();
    }
    if (way == null && (!transit || rideless())) return null;
    return () {
      final open = details != null && (journey == null || _open(done) >= 0);
      final lines = (details ?? selected?.best)?.lines ?? const [];
      journey = null;
      plan = null;
      openStage = null;
      mode = transit && way != null ? TravelMode.walk : next.mode;
      time = due;
      arriveBy = due != null;
      direct = ways ?? const {};
      failed = page == null;
      take(page ?? const PlanPage(trips: []));
      selected = _goingOn(lines);
      details = open && mode == TravelMode.transit ? selected?.best : null;
      return due == null ? next.arrive : null;
    };
  }

  /// The option that rides what was left of [lines], or else the first one.
  TripOption? _goingOn(List<String> lines) {
    final options = this.options;
    for (var i = 0; i < lines.length; i++) {
      final rest = lines.sublist(i);
      for (final option in options) {
        if (listEquals(option.best.lines, rest)) return option;
      }
    }
    return options.firstOrNull;
  }
}
