import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/companies.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/trip_source.dart';

/// The state of the trip being planned.
class Planner extends ChangeNotifier {
  new({
    required this.api,
    required this.companies,
    required this.store,
    required this.saved,
    required this._locate,
    this.track,
    this.now = DateTime.now,
  });

  // Longer trips are not worth asking the free routing server for.
  static const _maxWalkKm = 40;
  static const _maxBikeKm = 150;
  static const _maxCarKm = 1500;

  final TripSource api;
  final Companies companies;
  final PlaceStore store;
  final SavedPlaces saved;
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

  /// The option drawn on the map, and whether its details are open.
  TripOption? selected;
  Itinerary? details;

  /// What the map should show; [focusRevision] grows when it should move.
  List<LatLng> focus = const [];
  int focusRevision = 0;

  List<Itinerary> _trips = [];
  String? _earlier;
  String? _later;
  int _search = 0;
  bool _disposed = false;

  bool get ready => from != null && to != null;
  bool get canPage => _trips.isNotEmpty;
  List<TripOption> get options => order.sort(TripOption.group(_trips));

  /// The clocks to show times by. Pins and saved places do not know theirs.
  String? get startZone => from?.tz ?? _trips.firstOrNull?.startZone ?? to?.tz;
  String? get endZone => to?.tz ?? _trips.firstOrNull?.endZone ?? from?.tz;

  /// The time shown on a mode's tab.
  Duration? durationOf(TravelMode m) => m == TravelMode.transit
      ? _trips
            .map((t) => t.duration)
            .fold(null, (best, d) => best == null || d < best ? d : best)
      : direct[m]?.duration;

  /// The trip to draw for the current tab.
  Itinerary? get shown =>
      mode == TravelMode.transit ? details ?? selected?.best : direct[mode];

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
    return _placesChanged();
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

  void closeDetails() {
    details = null;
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

  Future<LatLng?> locate() async =>
      (_tracking == null ? null : here?.position) ?? await _locate();

  /// The device position as a place, or null when it is not available.
  Future<Place?> myLocation(String name) async {
    final position = await locate();
    return position == null
        ? null
        : Place(name: name, position: position, kind: PlaceKind.myLocation);
  }

  Future<void> _placesChanged() {
    direct = {};
    final places = [?from, ?to].map((p) => p.position).toList();
    focus = places;
    focusRevision++;
    return search(withDirect: true);
  }

  /// Plans the trip again; with [withDirect] also by car, bike and on foot.
  Future<void> search({bool withDirect = false}) async {
    final id = ++_search;
    _trips = [];
    selected = null;
    details = null;
    failed = false;
    loading = ready;
    notifyListeners();
    if (!ready) return;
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

  Future<void> _loadDirect(int id) async {
    final km = distanceKm(from!.position, to!.position);
    final modes = [
      if (km <= _maxCarKm) TravelMode.car,
      if (km <= _maxWalkKm) TravelMode.walk,
      if (km <= _maxBikeKm) TravelMode.bike,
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
