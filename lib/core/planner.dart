import 'dart:async';

import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/companies.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/tracking.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:osm_transit_planner/core/trip_state.dart';
import 'package:trip_map/trip_map.dart';

/// Plans the trip as the user changes it.
class Planner extends TripState with Tracking {
  new({
    required this.api,
    required this.companies,
    required this.store,
    required this.saved,
    required this.trips,
    required Locator locate,
    this.track,
    this.compass,
    this.now = DateTime.now,
  }) : locator = locate;

  final TripSource api;
  final Companies companies;
  final PlaceStore store;
  final SavedPlaces saved;
  final SavedTrips trips;
  @override
  final Locator locator;
  @override
  final Tracker? track;
  @override
  final Compass? compass;
  @override
  final DateTime Function() now;

  Future<void>? _saving;
  late final _journeys = JourneyPlanner(api);

  /// What the map should show; [focusRevision] grows when it should move.
  List<LatLng> focus = const [];
  int focusRevision = 0;

  Future<void> setFrom(Place place) {
    from = place;
    return _placesChanged();
  }

  Future<void> setTo(Place place) {
    to = place;
    return _placesChanged();
  }

  Future<void> swap() {
    final start = from;
    from = to;
    to = start;
    journey = journey?.reversed;
    // The way back is another trip.
    savedId = null;
    return _placesChanged();
  }

  /// Goes on from the end of the trip to [place].
  Future<void> addStage(Place place) {
    final soFar =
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
    return changeJourney(soFar.add(place));
  }

  /// Plans [next] instead. One stage is a plain trip again.
  Future<void> changeJourney(Journey next) {
    final moved = next.stages.length != journey?.stages.length;
    from = next.stages.first.from;
    to = next.stages.last.to;
    journey = next;
    if (next.stages.length == 1) {
      final only = next.stages.single;
      journey = null;
      savedId = null;
      mode = only.mode;
      time = only.arrive ?? only.leave;
      arriveBy = only.arrive != null;
    }
    return moved ? _placesChanged() : search();
  }

  /// The saved trip that is open, perhaps with changes.
  SavedTrip? get savedTrip => trips.find(savedId);

  /// Opens [trip], on another day if it is over.
  Future<void> openTrip(SavedTrip trip) {
    journey = null;
    savedId = trip.id;
    return changeJourney(trip.journey.upcoming(now()));
  }

  /// Plans the trip of [route], which another app kept, and opens it if it goes
  /// at that time.
  Future<void> openRoute(
    TripRoute route, {
    required String language,
    required String pin,
  }) async {
    Future<Place> place(TripEnd end) async => end.name.isEmpty
        ? await placeAt(end.position, language: language, pin: pin)
        : Place(name: end.name, position: end.position, tz: end.zone);
    final asked = ++searches;
    final (start, end) = await (place(route.from), place(route.to)).wait;
    if (stale(asked)) return;
    journey = null;
    final searched = changeJourney(
      Journey([
        Stage(
          from: start,
          to: end,
          mode: TravelMode.values.byName(route.mode.name),
          leave: route.start,
        ),
      ]),
    );
    final id = searches;
    await searched;
    if (stale(id) || mode != TravelMode.transit) return;
    final found = TripOption.find(
      options,
      lines: [
        for (final leg in route.legs)
          if (!leg.onFoot) leg.label,
      ],
      time: route.start,
    );
    if (found case (final option, final trip)) openDetails(option, trip);
  }

  /// Keeps the [journey] in place of the [savedTrip], if it is one. Where the
  /// device is becomes an address, or [pin]: next time it is somewhere else.
  Future<void> saveTrip({required String language, required String pin}) =>
      _saving ??= _saveTrip(language, pin).whenComplete(() => _saving = null);

  Future<void> _saveTrip(String language, String pin) async {
    final places = <Place, Place>{};
    for (final stage in journey!.stages) {
      for (final place in [stage.from, stage.to]) {
        if (place.kind == PlaceKind.myLocation) {
          places[place] ??= await placeAt(
            place.position,
            language: language,
            pin: pin,
          );
        }
      }
    }
    final settled = journey?.withPlaces((place) => places[place] ?? place);
    if (settled == null) return;
    journey = settled;
    from = settled.stages.first.from;
    to = settled.stages.last.to;
    savedId = await trips.put(settled, id: savedId);
    notifyListeners();
  }

  /// What is at [position]; named [pin] when that is not known.
  Future<Place> placeAt(
    LatLng position, {
    required String language,
    required String pin,
  }) async {
    Place? near;
    try {
      near = await api.reverse(position, language: language);
    } on ApiException {
      near = null;
    }
    return Place(
      name: near?.name ?? pin,
      area: near?.area ?? '',
      position: position,
      tz: near?.tz,
    );
  }

  Future<void> setTime(DateTime? value, {required bool arrive}) {
    time = value;
    arriveBy = arrive && value != null;
    return search();
  }

  Future<void> setFilters(
    Set<Vehicle> newVehicles, {
    required bool accessible,
  }) {
    vehicles = newVehicles;
    wheelchair = accessible;
    return search();
  }

  void setOrder(TripOrder value) {
    order = value;
    selected = options.firstOrNull;
    _focusOnShown();
    notifyListeners();
  }

  void setMode(TravelMode value) {
    mode = value;
    details = null;
    _focusOnShown();
    notifyListeners();
  }

  void select(TripOption option) {
    selected = option;
    _focusOnShown();
    notifyListeners();
  }

  void openDetails(TripOption option, [Itinerary? trip]) {
    selected = option;
    details = trip ?? option.best;
    _focusOnShown();
    notifyListeners();
  }

  /// Opens the details of [trip], which is how [stage] goes.
  void openStageDetails(Stage stage, Itinerary trip) {
    openStage = stage;
    openDetails(TripOption([trip]));
  }

  void closeDetails() {
    details = null;
    openStage = null;
    if (journey != null) selected = null;
    _focusOnShown();
    notifyListeners();
  }

  void focusOn(List<LatLng> points) {
    _show(points);
    notifyListeners();
  }

  void _show(List<LatLng> points) {
    focus = points;
    focusRevision++;
    following = false;
  }

  /// The first position is where the map opens, unless there is a trip to look
  /// at.
  @override
  void moved(Fix fix, {required bool first}) {
    if (first && from == null && to == null) {
      follow(fix.position);
    } else {
      notifyListeners();
    }
  }

  /// Shows [position], where the device is, and goes along with it.
  void follow(LatLng position) {
    focusOn([position]);
    following = true;
  }

  /// The map was moved by hand.
  void stopFollowing() => following = false;

  Future<void> _placesChanged() {
    direct = {};
    if (journey != null) journey = journey!.withEnds(from!, to!);
    _show([
      ?from?.position,
      for (final stop in stops) stop.position,
      ?to?.position,
    ]);
    return search(withDirect: true);
  }

  /// Asks for everything anew, also for what was known.
  Future<void> refresh() {
    _journeys.forget();
    return search();
  }

  /// Plans the trip again; with [withDirect] also by car, bike and on foot.
  Future<void> search({bool withDirect = false}) async {
    final id = ++searches;
    found = [];
    selected = null;
    details = null;
    openStage = null;
    plan = null;
    failed = false;
    loading = ready;
    notifyListeners();
    if (!ready) return;
    if (journey case final journey?) return await _loadJourney(id, journey);
    await Future.wait([
      _loadTransit(id),
      if (withDirect || direct.isEmpty) _loadDirect(id),
    ]);
  }

  PlanQuery get _query =>
      query(from!.position, to!.position, time, arriveBy: arriveBy);

  Future<void> _loadTransit(int id) async {
    try {
      final page = await api.plan(_query);
      if (stale(id)) return;
      take(page);
      selected = options.firstOrNull;
      if (mode == TravelMode.transit) _focusOnShown();
    } on ApiException {
      if (stale(id)) return;
      failed = true;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _loadJourney(int id, Journey journey) async {
    try {
      final found = await _journeys.plan(
        journey,
        now: now(),
        vehicles: vehicles,
        wheelchair: wheelchair,
      );
      if (stale(id)) return;
      plan = found;
      offline = found.offline;
      _focusOnShown();
    } on ApiException {
      if (stale(id)) return;
      failed = true;
    }
    loading = false;
    notifyListeners();
  }

  Future<void> _loadDirect(int id) async {
    final km = distanceKm(from!.position, to!.position);
    final modes = [
      for (final mode in const [
        TravelMode.car,
        TravelMode.walk,
        TravelMode.bike,
      ])
        if (km <= mode.maxKm) mode,
    ];
    if (modes.isEmpty) return;
    try {
      final found = await api.direct(
        from!.position,
        to!.position,
        modes,
        time ?? now(),
      );
      if (stale(id)) return;
      direct = found;
      if (mode != TravelMode.transit) _focusOnShown();
      notifyListeners();
    } on ApiException {
      // The tabs stay without a time; the transit result matters more.
    }
  }

  Future<void> loadEarlier() => _loadPage(earlierPage, earlier: true);

  Future<void> loadLater() => _loadPage(laterPage, earlier: false);

  Future<void> _loadPage(String? cursor, {required bool earlier}) async {
    if (cursor == null || loading) return;
    final id = searches;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final page = await api.plan(_query, cursor: cursor);
      if (stale(id)) return;
      found = [...found, ...page.trips];
      if (earlier) {
        earlierPage = page.earlier;
      } else {
        laterPage = page.later;
      }
    } on ApiException {
      if (stale(id)) return;
      failed = true;
    }
    loading = false;
    notifyListeners();
  }

  void _focusOnShown() {
    final trip = shown;
    if (trip != null) _show(trip.points);
  }
}
