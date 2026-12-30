import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

/// What is asked for, and the trips found for it.
abstract class TripState extends ChangeNotifier {
  TripSource get api;
  DateTime Function() get now;

  Place? from;
  Place? to;

  /// Null means now.
  DateTime? time;
  bool arriveBy = false;
  Set<Vehicle> vehicles = {...Vehicle.values};
  bool wheelchair = false;
  TripOrder order = TripOrder.departure;
  TravelMode mode = TravelMode.transit;

  /// The [mode] is a walk only as there was no better ride: the next trip looks
  /// for rides again.
  bool walkInstead = false;

  bool loading = false;
  bool failed = false;

  /// Why it [failed].
  String cause = '';

  /// The trips come from downloaded timetables.
  bool offline = false;
  Map<TravelMode, Itinerary> direct = {};

  /// The stages of a trip that goes on in several ways, with their own times;
  /// null for a trip from [from] to [to] in one go.
  Journey? journey;
  JourneyPlan? plan;

  /// The [journey], of which a trip in one go is a single stage.
  Journey get whole =>
      journey ??
      Journey([
        Stage(
          from: from!,
          to: to!,
          mode: mode,
          leave: arriveBy ? null : time,
          arrive: arriveBy ? time : null,
        ),
      ]);

  /// The id of the saved trip that [journey] was or became.
  int? savedId;

  /// The option drawn on the map, and whether its details are open.
  TripOption? selected;
  Itinerary? details;

  /// The stage of the [journey] that [details] belong to.
  Stage? openStage;

  /// All rides found, and where to look for more.
  List<Itinerary> found = [];
  String? earlierPage;
  String? laterPage;

  /// Counts the searches: the answer to an old one is [stale].
  int searches = 0;
  bool _disposed = false;

  bool stale(int search) => _disposed || search != searches;

  bool get ready => from != null && to != null;

  /// The places between the stages.
  List<Place> get stops => [
    for (final stage in journey?.stages.skip(1) ?? const <Stage>[]) stage.from,
  ];
  bool get canPage => found.isNotEmpty;
  List<TripOption> get options => order.sort(TripOption.group(found));

  /// The ends of the trip that is shown: of all of it, or of the stage open.
  Place? get start => openStage?.from ?? from;
  Place? get end => openStage?.to ?? to;

  /// The clocks to show times by. Pins and saved places do not know theirs.
  String? get startZone => start?.tz ?? _known?.startZone ?? end?.tz;
  String? get endZone => end?.tz ?? _known?.endZone ?? start?.tz;
  Itinerary? get _known => details ?? plan?.whole ?? found.firstOrNull;

  /// The time shown on a mode's tab.
  Duration? durationOf(TravelMode m) => m == TravelMode.transit
      ? found
            .map((t) => t.duration)
            .fold(null, (best, d) => best == null || d < best ? d : best)
      : direct[m]?.duration;

  /// The trip to draw: that of the journey, or else of the current tab.
  Itinerary? get shown => journey != null
      ? details ?? plan?.whole
      : mode == TravelMode.transit
      ? details ?? selected?.best
      : direct[mode];

  /// A longer walk is not what one wants instead of a ride.
  static const _farthest = Duration(hours: 1);

  /// The way on foot out of [ways], if it can stand in for a ride.
  Itinerary? shortWalk(Map<TravelMode, Itinerary>? ways) {
    final walk = ways?[TravelMode.walk];
    return walk != null && isShort(walk) ? walk : null;
  }

  bool isShort(Itinerary walk) => walk.duration <= _farthest;

  /// The way by car, bike or on foot for the current tab, at the time chosen.
  Itinerary? get directTrip {
    final trip = direct[mode];
    if (trip == null) return null;
    final at = time ?? now();
    return trip.startingAt(arriveBy ? at.subtract(trip.duration) : at);
  }

  /// The question for rides from [from] to [to], for [time] or else now.
  PlanQuery query(
    LatLng from,
    LatLng to,
    DateTime? time, {
    required bool arriveBy,
  }) => PlanQuery(
    from: from,
    to: to,
    time: time ?? now(),
    arriveBy: arriveBy,
    vehicles: vehicles,
    wheelchair: wheelchair,
  );

  /// The ways by car, by bike and on foot, unless they are too long.
  Future<Map<TravelMode, Itinerary>> streets(
    LatLng from,
    LatLng to,
    DateTime time,
  ) async {
    final km = distanceKm(from, to);
    final modes = [
      for (final mode in const [
        TravelMode.car,
        TravelMode.walk,
        TravelMode.bike,
      ])
        if (km <= mode.maxKm) mode,
    ];
    return modes.isEmpty ? const {} : await api.direct(from, to, modes, time);
  }

  void take(PlanPage page) {
    found = page.trips;
    offline = page.offline;
    earlierPage = page.earlier;
    laterPage = page.later;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
