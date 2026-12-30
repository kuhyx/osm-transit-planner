import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/offline/download_notice.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/reviews.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/share.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/clash_dialog.dart';
import 'package:osm_transit_planner/ui/links.dart';
import 'package:osm_transit_planner/ui/map_view.dart';
import 'package:osm_transit_planner/ui/nearby_page.dart';
import 'package:osm_transit_planner/ui/nearby_panel.dart';
import 'package:osm_transit_planner/ui/offline_page.dart';
import 'package:osm_transit_planner/ui/plan_hint.dart';
import 'package:osm_transit_planner/ui/results_panel.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';
import 'package:osm_transit_planner/ui/saved_page.dart';
import 'package:osm_transit_planner/ui/search_card.dart';
import 'package:osm_transit_planner/ui/search_page.dart';
import 'package:osm_transit_planner/ui/sheet_over_map.dart';
import 'package:osm_transit_planner/ui/spot_sheet.dart';
import 'package:osm_transit_planner/ui/stages_panel.dart';
import 'package:osm_transit_planner/ui/trip_details.dart';

/// The map with the search card and the results: side by side on a wide
/// window, in a sheet over the map on a phone.
class HomePage extends StatefulWidget {
  const new({
    required this.planner,
    this.downloads,
    this.inbox,
    this.tileClient,
    this.site,
    super.key,
  });

  final Planner planner;
  final Downloads? downloads;
  final Inbox? inbox;
  final http.Client? tileClient;
  final SiteData? site;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  static const _wide = 840.0;
  static const _panelWidth = 420.0;

  final GlobalKey<State<StatefulWidget>> _mapKey = GlobalKey();
  final _sheet = PanelRoute();
  int _asked = 0;

  late final AppLifecycleListener _visibility;
  late final DownloadNotice _notice;

  Planner get _planner => widget.planner;

  @override
  void initState() {
    super.initState();
    _planner
      ..hereName = _hereName
      ..onNewWay = _tellNewWay
      ..startTracking(ask: true);
    if (widget.downloads case final downloads?) {
      _notice = DownloadNotice(downloads);
      downloads.addListener(_notify);
    }
    unawaited(_openInbox());
    _visibility = AppLifecycleListener(
      onHide: _planner.stopTracking,
      onShow: () {
        _planner.startTracking();
        unawaited(_openInbox());
      },
    );
  }

  /// Not under another page or a sheet, but for the one with the trips.
  bool _isInView() =>
      _sheet.isCurrent || (ModalRoute.isCurrentOf(context) ?? true);

  /// Null while out of view, so that no trip changes behind another page.
  String? _hereName() =>
      mounted && _isInView() ? S.of(context).myLocation : null;

  void _showPanel() => setState(() => _asked++);

  void _tellNewWay({DateTime? missed}) {
    final s = S.of(context);
    showToast(
      context,
      missed == null
          ? s.newWay
          : s.tooLateFor(s.clock(missed, _planner.endZone)),
    );
  }

  /// Picks up what the PC has left for the app since the last look.
  Future<void> _openInbox() async {
    unawaited(widget.inbox?.getOffline());
    final count = await widget.inbox?.take();
    if (count == null || !mounted) return;
    showToast(context, S.of(context).imported(count));
  }

  void _notify() => unawaited(_notice.update(S.of(context)));

  @override
  void dispose() {
    widget.downloads?.removeListener(_notify);
    _visibility.dispose();
    _planner.stopTracking();
    super.dispose();
  }

  Future<void> _pick({required bool start}) async {
    final s = S.of(context);
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) =>
            SearchPage(planner: _planner, title: start ? s.from : s.to),
      ),
    );
    if (place != null) await _use(place, start: start);
  }

  void _swap() {
    _showPanel();
    unawaited(_planner.swap());
  }

  Future<void> _use(Place place, {required bool start}) async {
    _showPanel();
    if (start) {
      await _planner.setFrom(place);
      return;
    }
    // Like any map app: without a start, the trip begins where you are.
    if (_planner.from == null) {
      final here = await _planner.myLocation(S.of(context).myLocation);
      if (here != null) _planner.from = here;
    }
    await _planner.setTo(place);
  }

  Future<void> _openSaved(SavedList list, SavedPlace place) async {
    final s = S.of(context);
    final name = place.name.isEmpty ? s.pin : place.name;
    // At once: the map shows where it really is while the sheet is open.
    var now = place;
    final settling = _planner.saved
        .settle(list, place, _planner.api, language: s.language)
        .then((settled) => now = settled);
    final action = await askAction(
      context,
      const [
        PlaceAction.from,
        PlaceAction.to,
        PlaceAction.reviews,
        PlaceAction.share,
        PlaceAction.move,
        PlaceAction.delete,
      ],
      about: ListTile(
        leading: SavedIcon(list),
        title: Text(name),
        subtitle: Text(
          [s.savedList(list), place.note].where((t) => t.isNotEmpty).join('\n'),
          maxLines: 8,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == PlaceAction.move) {
      await movePlace(context, _planner.saved, list, now);
      return;
    }
    if (action == PlaceAction.delete) {
      await deletePlace(context, _planner.saved, list, now);
      return;
    }
    final settled = await settling;
    if (!mounted) return;
    if (action == PlaceAction.reviews) {
      final id = settled.id;
      await openPage(
        context,
        // Without a name there is nothing to look for but the point.
        id == null && place.name.isNotEmpty
            ? googleReviews(name, '', settled.position)
            : mapsLink(settled.position, id: id),
      );
      return;
    }
    await (action == PlaceAction.share
        ? sharePlace(
            context,
            name,
            settled.position,
            id: settled.exact ? null : settled.id,
          )
        : _use(
            Place(name: name, position: settled.position),
            start: action == PlaceAction.from,
          ));
  }

  /// The start or the end of the trip was tapped on the map.
  Future<void> _openPin(Place place) async {
    final action = await askAction(context, [
      if (place.kind == PlaceKind.poi) PlaceAction.reviews,
      PlaceAction.share,
      if (place.kind != PlaceKind.myLocation) PlaceAction.save,
    ], about: AboutPlace(place));
    if (action == null || !mounted) return;
    await switch (action) {
      PlaceAction.save => savePlace(context, _planner.saved, place),
      PlaceAction.reviews => openPage(
        context,
        googleReviews(place.name, place.area, place.position),
      ),
      _ => sharePlace(context, place.name, place.position),
    };
  }

  Future<void> _findNearby() async {
    final wanted = await Navigator.of(context)
        .push<Wanted>(MaterialPageRoute(builder: (_) => const NearbyPage()));
    if (wanted == null || !mounted) return;
    final s = S.of(context);
    final nearby = _planner.nearby!..open(wanted);
    _showPanel();
    final here = await _planner.locate();
    // Closed or replaced by now.
    if (!mounted || nearby.wanted != wanted) return;
    if (here == null) {
      nearby.close();
      showError(context, s.noLocation);
      return;
    }
    await nearby.search(wanted, here, language: s.language);
  }

  Future<void> _openSpot(Spot spot) async {
    final place = spot.place;
    final action = await askSpot(context, _planner, spot);
    if (action == null || !mounted) return;
    switch (action) {
      case PlaceAction.save:
        await savePlace(context, _planner.saved, place);
      case PlaceAction.share:
        await sharePlace(context, place.name, place.position);
      case _:
        unawaited(_planner.store.addRecent(place));
        await _use(place, start: action == PlaceAction.from);
    }
  }

  Future<void> _showSaved() async {
    final trip = await Navigator.of(context).push<SavedTrip>(
      MaterialPageRoute(
        builder: (_) => SavedPage(saved: _planner.saved, trips: _planner.trips),
      ),
    );
    if (trip == null || !mounted) return;
    final opened = _planner.openTrip(trip);
    _showPanel();
    final journey = _planner.journey!;
    if (!trip.isLike(journey)) {
      final s = S.of(context);
      final (time, zone) = journey.times.first;
      showToast(context, s.tripMoved(s.day(wallClock(time, zone))));
    }
    await opened;
  }

  Future<void> _showOffline() => Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => OfflinePage(downloads: widget.downloads!),
    ),
  );

  /// Says what is at a point of the map: which house, for example.
  Future<void> _openPoint(LatLng position) async {
    final s = S.of(context);
    final looking = _planner.placeAt(
      position,
      language: s.language,
      pin: s.pin,
    );
    final action = await askAction(
      context,
      const [
        PlaceAction.from,
        PlaceAction.to,
        PlaceAction.share,
        PlaceAction.save,
      ],
      about: FutureBuilder(
        future: looking,
        builder: (_, found) => AboutPlace(found.data),
      ),
    );
    if (action == null) return;
    final place = await looking;
    if (!mounted) return;
    await switch (action) {
      PlaceAction.save => savePlace(context, _planner.saved, place),
      PlaceAction.share => sharePlace(context, place.name, position),
      _ => _use(place, start: action == PlaceAction.from),
    };
  }

  Future<void> _showMe() async {
    final s = S.of(context);
    final here = await _planner.myLocation(s.myLocation);
    if (here == null) {
      if (mounted) showError(context, s.noLocation);
    } else {
      _planner.follow(here.position);
    }
  }

  late final _changes = Listenable.merge([_planner, _planner.nearby]);

  bool get _isNearby => _planner.nearby?.wanted != null;
  bool get _hasPanel => _planner.ready || _isNearby;

  Widget _panel() => _isNearby
      ? NearbyPanel(planner: _planner, onSpot: _openSpot)
      : _planner.details != null
      ? TripDetails(planner: _planner)
      : _planner.journey != null
      ? StagesPanel(planner: _planner)
      : ResultsPanel(planner: _planner);

  /// The panel of a sheet, which no change of the page reaches by itself.
  Widget _panelInSheet(BuildContext context) => ListenableBuilder(
    listenable: _changes,
    builder: (_, _) =>
        _hasPanel ? _withBack(_panel()) : const SizedBox.expand(),
  );

  /// Back goes from one trip to the list of trips, and out of a search nearby.
  Widget _withBack(Widget child) => PopScope(
    canPop: _planner.details == null && !_isNearby,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      _isNearby ? _planner.nearby!.close() : _planner.closeDetails();
    },
    child: child,
  );

  @override
  Widget build(BuildContext context) => ClashWatch(
    planner: _planner,
    isInView: _isInView,
    child: ListenableBuilder(
      listenable: _changes,
      builder: (context, _) => _withBack(
        Scaffold(
          body: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= _wide;
              final bars = MediaQuery.paddingOf(context);
              Widget map(
                ValueListenable<double> covered,
                VoidCallback? openPanel,
              ) => MapView(
                key: _mapKey,
                planner: _planner,
                tileClient: widget.tileClient,
                padding: EdgeInsets.only(
                  top: bars.top + (wide ? 0 : 136),
                  bottom: bars.bottom,
                ),
                covered: covered,
                onPoint: _openPoint,
                onShowMe: _showMe,
                onPin: _openPin,
                onSaved: _openSaved,
                onShowSaved: _showSaved,
                onNearby: _findNearby,
                onSpot: _openSpot,
                downloads: widget.downloads,
                site: widget.site,
                onShowOffline: _showOffline,
                onOpenPanel: openPanel,
              );
              final card = SearchCard(
                planner: _planner,
                onPick: _pick,
                onSwap: _swap,
              );
              if (wide) {
                return Row(
                  children: [
                    SizedBox(
                      width: _panelWidth,
                      child: Column(
                        children: [
                          SafeArea(bottom: false, right: false, child: card),
                          Expanded(
                            child: _hasPanel ? _panel() : const PlanHint(),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: map(const AlwaysStoppedAnimation(0), null)),
                  ],
                );
              }
              return SheetOverMap(
                map: map,
                card: SafeArea(bottom: false, child: card),
                panel: _hasPanel ? _panelInSheet : null,
                asked: _asked,
                route: _sheet,
              );
            },
          ),
        ),
      ),
    ),
  );
}
