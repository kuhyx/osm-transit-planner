import 'dart:async';

import 'package:flutter/foundation.dart';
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
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';
import 'package:trip_map/trip_map.dart';

/// The state of the trip being planned.
class Planner extends ChangeNotifier {
  new({
    required this.api,
    required this.companies,
    required this.store,
    required this.saved,
    required this.trips,
    required this._locate,
    this.track,
    this.now = DateTime.now,
  });

  final TripSource api;
  final Companies companies;
  final PlaceStore store;
  final SavedPlaces saved;
  final SavedTrips trips;
  final Locator _locate;

  /// Follows the device while the app is on screen.
  final Tracker? track;
  final DateTime Function() now;

  /// Where the device is now; null until known.
  Fix? here;
  StreamSubscription<Fix>? _tracking;

  Place? from;
  Place? to;

  /// Null means now.
  DateTime? time;
  bool arriveBy = false;
  Set<Vehicle> vehicles = {...Vehicle.values};
  bool wheelchair = false;
  TripOrder order = TripOrder.departure;
  TravelMode mode = TravelMode.transit;

  bool loading = false;
  bool failed = false;

  /// The trips come from downloaded timetables.
  bool offline = false;
  Map<TravelMode, Itinerary> direct = {};

  /// The stages of a trip that goes on in several ways, with their own times;
  /// null for a trip from [from] to [to] in one go.
  Journey? journey;
  JourneyPlan? plan;

  /// The id of the saved trip that [journey] was or became.
  int? _savedTrip;
  Future<void>? _saving;
  late final _journeys = JourneyPlanner(api);

  /// The option drawn on the map, and whether its details are open.
  TripOption? selected;
  Itinerary? details;

  /// The stage of the [journey] that [details] belong to.
  Stage? openStage;

  /// What the map should show; [focusRevision] grows when it should move.
  List<LatLng> focus = const [];
  int focusRevision = 0;

  List<Itinerary> _trips = [];
  String? _earlier;
  String? _later;
  int _search = 0;
  bool _disposed = false;

  bool get ready => from != null && to != null;

  /// The places between the stages.
  List<Place> get stops => [
    for (final stage in journey?.stages.skip(1) ?? const <Stage>[]) stage.from,
  ];
  bool get canPage => _trips.isNotEmpty;
  List<TripOption> get options => order.sort(TripOption.group(_trips));

  /// The ends of the trip that is shown: of all of it, or of the stage open.
  Place? get start => openStage?.from ?? from;
  Place? get end => openStage?.to ?? to;

  /// The clocks to show times by. Pins and saved places do not know theirs.
  String? get startZone => start?.tz ?? _known?.startZone ?? end?.tz;
  String? get endZone => end?.tz ?? _known?.endZone ?? start?.tz;
  Itinerary? get _known => details ?? plan?.whole ?? _trips.firstOrNull;

  /// The time shown on a mode's tab.
  Duration? durationOf(TravelMode m) => m == TravelMode.transit
      ? _trips
            .map((t) => t.duration)
            .fold(null, (best, d) => best == null || d < best ? d : best)
      : direct[m]?.duration;

  /// The trip to draw: that of the journey, or else of the current tab.
  Itinerary? get shown => journey != null
      ? details ?? plan?.whole
      : mode == TravelMode.transit
      ? details ?? selected?.best
      : direct[mode];

  /// The way by car, bike or on foot for the current tab, at the time chosen.
  Itinerary? get directTrip {
    final trip = direct[mode];
    if (trip == null) return null;
    final at = time ?? now();
    return trip.startingAt(arriveBy ? at.subtract(trip.duration) : at);
  }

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
    _savedTrip = null;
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
      _savedTrip = null;
      mode = only.mode;
      time = only.arrive ?? only.leave;
      arriveBy = only.arrive != null;
    }
    return moved ? _placesChanged() : search();
  }

  /// The saved trip that is open, perhaps with changes.
  SavedTrip? get savedTrip => trips.find(_savedTrip);

  /// Opens [trip], on another day if it is over.
  Future<void> openTrip(SavedTrip trip) {
    journey = null;
    _savedTrip = trip.id;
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
    final asked = ++_search;
    final (start, end) = await (place(route.from), place(route.to)).wait;
    if (_stale(asked)) return;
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
    final id = _search;
    await searched;
    if (_stale(id) || mode != TravelMode.transit) return;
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
    _savedTrip = await trips.put(settled, id: _savedTrip);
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
    focus = points;
    focusRevision++;
    notifyListeners();
  }

  /// Starts following the device. The first position is where the map opens,
  /// unless there is a trip to look at.
  void startTracking({bool ask = false}) {
    unawaited(_tracking?.cancel());
    _tracking = track?.call(ask: ask).listen((fix) {
      final first = here == null;
      here = fix;
      if (first && from == null && to == null) {
        focusOn([fix.position]);
      } else {
        notifyListeners();
      }
    });
  }

  void stopTracking() {
    unawaited(_tracking?.cancel());
    _tracking = null;
  }

  Future<LatLng?> locate() async {
    if (_tracking != null && here != null) return here!.position;
    final found = await _locate();
    // Location was off when the tracking started, which ended it.
    if (found != null && _tracking != null) startTracking();
    return found;
  }

  /// The device position as a place, or null when it is not available.
  Future<Place?> myLocation(String name) async {
    final position = await locate();
    return position == null
        ? null
        : Place(name: name, position: position, kind: PlaceKind.myLocation);
  }

  Future<void> _placesChanged() {
    direct = {};
    if (journey != null) journey = journey!.withEnds(from!, to!);
    focus = [
      ?from?.position,
      for (final stop in stops) stop.position,
      ?to?.position,
    ];
    focusRevision++;
    return search(withDirect: true);
  }

  /// Asks for everything anew, also for what was known.
  Future<void> refresh() {
    _journeys.forget();
    return search();
  }

  /// Plans the trip again; with [withDirect] also by car, bike and on foot.
  Future<void> search({bool withDirect = false}) async {
    final id = ++_search;
    _trips = [];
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

  PlanQuery get _query => PlanQuery(
    from: from!.position,
    to: to!.position,
    time: time ?? now(),
    arriveBy: arriveBy,
    vehicles: vehicles,
    wheelchair: wheelchair,
  );

  bool _stale(int id) => _disposed || id != _search;

  Future<void> _loadTransit(int id) async {
    try {
      final page = await api.plan(_query);
      if (_stale(id)) return;
      _trips = page.trips;
      offline = page.offline;
      _earlier = page.earlier;
      _later = page.later;
      selected = options.firstOrNull;
      if (mode == TravelMode.transit) _focusOnShown();
    } on ApiException {
      if (_stale(id)) return;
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
      if (_stale(id)) return;
      plan = found;
      offline = found.offline;
      _focusOnShown();
    } on ApiException {
      if (_stale(id)) return;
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
      if (_stale(id)) return;
      direct = found;
      if (mode != TravelMode.transit) _focusOnShown();
      notifyListeners();
    } on ApiException {
      // The tabs stay without a time; the transit result matters more.
    }
  }

  Future<void> loadEarlier() => _loadPage(_earlier, earlier: true);

  Future<void> loadLater() => _loadPage(_later, earlier: false);

  Future<void> _loadPage(String? cursor, {required bool earlier}) async {
    if (cursor == null || loading) return;
    final id = _search;
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final page = await api.plan(_query, cursor: cursor);
      if (_stale(id)) return;
      _trips = [..._trips, ...page.trips];
      if (earlier) {
        _earlier = page.earlier;
      } else {
        _later = page.later;
      }
    } on ApiException {
      if (_stale(id)) return;
      failed = true;
    }
    loading = false;
    notifyListeners();
  }

  void _focusOnShown() {
    final trip = shown;
    if (trip == null) return;
    focus = trip.points;
    focusRevision++;
  }

  @override
  void dispose() {
    _disposed = true;
    stopTracking();
    super.dispose();
  }
}
