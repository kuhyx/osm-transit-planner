import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/offline/download_notice.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/clash_dialog.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/map_view.dart';
import 'package:osm_transit_planner/ui/offline_page.dart';
import 'package:osm_transit_planner/ui/results_panel.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';
import 'package:osm_transit_planner/ui/saved_page.dart';
import 'package:osm_transit_planner/ui/search_page.dart';
import 'package:osm_transit_planner/ui/stages_panel.dart';
import 'package:osm_transit_planner/ui/trip_details.dart';

/// The map with the search card and the results: side by side on a wide
/// window, stacked with a draggable sheet on a phone.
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

  /// Null under another page or a sheet, so that no trip changes behind it.
  String? _hereName() => mounted && (ModalRoute.isCurrentOf(context) ?? true)
      ? S.of(context).myLocation
      : null;

  void _tellNewWay({DateTime? missed}) {
    final s = S.of(context);
    showToast(
      context,
      [
        s.newWay,
        if (missed != null) s.tooLateFor(s.clock(missed, _planner.endZone)),
      ].join(', '),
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

  Future<void> _use(Place place, {required bool start}) async {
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
      PlaceAction.share,
      if (place.kind != PlaceKind.myLocation) PlaceAction.save,
    ], about: AboutPlace(place));
    if (action == null || !mounted) return;
    await (action == PlaceAction.save
        ? savePlace(context, _planner.saved, place)
        : sharePlace(context, place.name, place.position));
  }

  Future<void> _showSaved() async {
    final trip = await Navigator.of(context).push<SavedTrip>(
      MaterialPageRoute(
        builder: (_) => SavedPage(saved: _planner.saved, trips: _planner.trips),
      ),
    );
    if (trip == null || !mounted) return;
    final opened = _planner.openTrip(trip);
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

  Widget _panel(ScrollController? controller) => _planner.details != null
      ? TripDetails(planner: _planner, controller: controller)
      : _planner.journey != null
      ? StagesPanel(planner: _planner, controller: controller)
      : ResultsPanel(planner: _planner, controller: controller);

  @override
  Widget build(BuildContext context) => ClashWatch(
    planner: _planner,
    child: ListenableBuilder(
      listenable: _planner,
      builder: (context, _) => PopScope(
        canPop: _planner.details == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _planner.closeDetails();
        },
        child: Scaffold(
          body: LayoutBuilder(
            builder: (context, box) {
              final wide = box.maxWidth >= _wide;
              final bars = MediaQuery.paddingOf(context);
              Widget map(ValueListenable<double> covered) => MapView(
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
                downloads: widget.downloads,
                site: widget.site,
                onShowOffline: _showOffline,
              );
              final card = _SearchCard(planner: _planner, onPick: _pick);
              if (wide) {
                return Row(
                  children: [
                    SizedBox(
                      width: _panelWidth,
                      child: Column(
                        children: [
                          SafeArea(bottom: false, right: false, child: card),
                          Expanded(
                            child: _planner.ready
                                ? _panel(null)
                                : const _Hint(),
                          ),
                        ],
                      ),
                    ),
                    Expanded(child: map(const AlwaysStoppedAnimation(0))),
                  ],
                );
              }
              return _SheetOverMap(
                map: map,
                card: SafeArea(bottom: false, child: card),
                panel: _planner.ready ? _panel : null,
              );
            },
          ),
        ),
      ),
    ),
  );
}

/// The map of a phone, which knows how much of it the sheet covers. A sheet
/// that comes back, as after turning the phone, starts anew, and so does this.
class _SheetOverMap extends StatefulWidget {
  const new({required this.map, required this.card, required this.panel});

  final Widget Function(ValueListenable<double> covered) map;
  final Widget card;

  /// What is in the sheet; null while there is none.
  final Widget Function(ScrollController controller)? panel;

  @override
  State<_SheetOverMap> createState() => _SheetOverMapState();
}

class _SheetOverMapState extends State<_SheetOverMap> {
  /// The share of the page that [AppSheet] covers at rest.
  static const _rest = 0.5;

  final _covered = ValueNotifier<double>(_rest);
  static const _nothing = AlwaysStoppedAnimation<double>(0);

  @override
  void dispose() {
    _covered.dispose();
    super.dispose();
  }

  /// Above [_rest] the sheet slides over the buttons: they have no room there.
  bool _moved(DraggableScrollableNotification sheet) {
    _covered.value = math.min(sheet.extent, _rest);
    return false;
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.map(widget.panel == null ? _nothing : _covered),
      widget.card,
      if (widget.panel case final panel?)
        NotificationListener<DraggableScrollableNotification>(
          onNotification: _moved,
          child: AppSheet(builder: (_, controller) => panel(controller)),
        ),
    ],
  );
}

class _Hint extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Text(S.of(context).hint),
  );
}

class _SearchCard extends StatelessWidget {
  const new({required this.planner, required this.onPick});

  final Planner planner;
  final Future<void> Function({required bool start}) onPick;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AppCard(
      margin: const EdgeInsets.all(12),
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlaceRow(
                  icon: const Icon(Icons.trip_origin),
                  place: planner.from,
                  empty: s.from,
                  saved: planner.saved,
                  onTap: () => unawaited(onPick(start: true)),
                ),
                const Divider(height: 1, indent: 56),
                _PlaceRow(
                  icon: const Icon(Icons.place_outlined, color: lateColor),
                  place: planner.to,
                  empty: s.to,
                  saved: planner.saved,
                  onTap: () => unawaited(onPick(start: false)),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: s.swap,
            icon: const Icon(Icons.swap_vert),
            onPressed: () => unawaited(planner.swap()),
          ),
        ],
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.place,
    required this.empty,
    required this.saved,
    required this.onTap,
  });

  final Widget icon;
  final Place? place;
  final String empty;
  final SavedPlaces saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    leading: icon,
    title: Text(
      place?.name ?? empty,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: place == null
          ? TextStyle(color: Theme.of(context).hintColor)
          : null,
    ),
    trailing: switch (place) {
      final place? when place.kind != PlaceKind.myLocation => SaveButton(
        saved: saved,
        place: place,
      ),
      _ => null,
    },
  );
}
