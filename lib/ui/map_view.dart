import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/here_marker.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/map_buttons.dart';
import 'package:osm_transit_planner/ui/map_credits.dart';
import 'package:osm_transit_planner/ui/nearby_panel.dart';
import 'package:osm_transit_planner/ui/offline_map.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';
import 'package:osm_transit_planner/ui/site_map.dart';
import 'package:osm_transit_planner/ui/tile_client.dart';

/// OSM map with the chosen trip in its line colours and the others in grey.
class MapView extends StatefulWidget {
  const new({
    required this.planner,
    required this.padding,
    required this.covered,
    required this.onPoint,
    required this.onShowMe,
    required this.onPin,
    required this.onSaved,
    required this.onShowSaved,
    required this.onNearby,
    required this.onSpot,
    this.downloads,
    this.onShowOffline,
    this.onOpenPanel,
    this.tileClient,
    this.site,
    super.key,
  });

  final Planner planner;

  /// Null where nothing can be downloaded: in a browser.
  final Downloads? downloads;

  /// The part of the map hidden behind the search card and the system bars.
  final EdgeInsets padding;

  /// The share of its height that the sheet hides.
  final ValueListenable<double> covered;

  /// A point of the map was tapped or held.
  final Future<void> Function(LatLng position) onPoint;
  final VoidCallback onShowMe;

  /// The start or the end of the trip was tapped.
  final void Function(Place place) onPin;
  final void Function(SavedList list, SavedPlace place) onSaved;
  final VoidCallback onShowSaved;

  /// Looks for places nearby.
  final VoidCallback onNearby;

  /// A place found nearby was tapped.
  final void Function(Spot spot) onSpot;
  final VoidCallback? onShowOffline;

  /// Brings back the sheet with the trips; null while there is none to open.
  final VoidCallback? onOpenPanel;
  final http.Client? tileClient;

  /// Its map replaces the one from the network.
  final SiteData? site;

  @override
  State<MapView> createState() => _MapViewState();
}

class _MapViewState extends State<MapView> {
  static const _warsaw = LatLng(52.2297, 21.0117);
  static const _maxZoom = 16.0;
  static const _maxGrey = 3;

  final _controller = MapController();
  late final _client = TileClient(
    widget.tileClient ?? RetryClient(http.Client()),
  );
  final _reload = StreamController<void>.broadcast();
  late final _tiles = NetworkTileProvider(
    headers: kIsWeb ? null : {'User-Agent': appUserAgent},
    httpClient: _client,
    silenceExceptions: true,
    cachingProvider: widget.tileClient == null
        ? null
        : const DisabledMapCachingProvider(),
  );

  /// Whole zoom steps, where only those show each tile as sharp as it is.
  late final bool _steps = widget.site != null && slowFrames;
  double _wheel = 0;
  int _shownRevision = 0;
  LatLng? _shownHere;

  Planner get _planner => widget.planner;

  /// What is hidden at the bottom of the map, which is [height] high.
  double _hidden(double height) =>
      math.max(widget.padding.bottom, widget.covered.value * height);

  @override
  void initState() {
    super.initState();
    _client.offline.addListener(() {
      // Back online: ask again for the tiles that failed.
      if (!_client.offline.value) _reload.add(null);
    });
  }

  @override
  void didUpdateWidget(MapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final here = _planner.here?.position;
    final asked = _shownRevision != _planner.focusRevision;
    final gone = _planner.following && _shownHere != here;
    _shownRevision = _planner.focusRevision;
    _shownHere = here;
    final points = asked ? _planner.focus : [if (gone) ?here];
    if (points.isEmpty) return;
    // After this frame, so the map already has its new size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final zoom = _controller.camera.zoom;
      _controller.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding:
              widget.padding.copyWith(bottom: _hidden(context.size!.height)) +
              const EdgeInsets.all(48),
          forceIntegerZoomLevel: _steps,
          // Going along leaves the zoom alone; the button never zooms out.
          maxZoom: !asked
              ? zoom
              : _planner.following
              ? math.max(_maxZoom, zoom)
              : _maxZoom,
        ),
      );
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    unawaited(_reload.close());
    _client.close();
    super.dispose();
  }

  /// The wheel zooms as fast as the map's own, in whole steps.
  void _onWheel(PointerSignalEvent event) {
    if (!_steps || event is! PointerScrollEvent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      _wheel -= event.scrollDelta.dy / 180;
      final step = _wheel.round();
      if (step == 0) return;
      _wheel = 0;
      final camera = _controller.camera;
      final zoom = camera.clampZoom(camera.zoom.roundToDouble() + step);
      _controller.move(
        camera.focusedZoomCenter(event.localPosition, zoom),
        zoom,
      );
    });
  }

  /// The downloaded map, below the tiles that did come from the network.
  Widget _offlineMap(Downloads downloads) => ListenableBuilder(
    listenable: Listenable.merge([_client.offline, downloads]),
    builder: (context, _) {
      final files = downloads.files(OfflinePart.map);
      return files.isEmpty || !_client.offline.value
          ? const SizedBox.shrink()
          : OfflineMapLayer(
              // New files have to be opened anew.
              key: ValueKey(files.map((f) => f.path).join()),
              files: files,
            );
    },
  );

  /// The map that comes with the page.
  Widget _siteMap(SiteData site) => ValueListenableBuilder(
    valueListenable: site.map,
    builder: (context, tiles, _) => tiles == null
        ? const Center(child: AppProgress())
        : SiteMapLayer(tiles: tiles),
  );

  Marker _timeLabel(TripOption option, {required bool selected}) {
    final points = option.best.points;
    return Marker(
      point: points[points.length ~/ 2],
      width: 128,
      height: 48,
      child: Center(
        child: ChoiceChip(
          showCheckmark: false,
          selected: selected,
          onSelected: (_) => _planner.select(option),
          label: Text(S.of(context).duration(option.best.duration)),
        ),
      ),
    );
  }

  Marker _hereMarker(Fix here) => Marker(
    point: here.position,
    width: HereMarker.size,
    height: HereMarker.size,
    child: HereMarker(pointing: _planner.pointing, heading: here.heading),
  );

  Marker _pin(Place place, Icon icon, {Alignment? alignment}) => Marker(
    point: place.position,
    width: 44,
    height: 44,
    alignment: alignment,
    child: AppTap(
      onTap: () => widget.onPin(place),
      label: place.name,
      child: icon,
    ),
  );

  Marker _dot(LatLng point) => Marker(
    point: point,
    width: AppSpacing.sm,
    height: AppSpacing.sm,
    // White on the line, which already has the colour of the vehicle.
    child: const AppDot(color: Colors.white),
  );

  @override
  Widget build(BuildContext context) {
    final here = _planner.here;
    final trip = _planner.shown;
    final chosen = _planner.selected;
    final nearby = _planner.nearby;
    final overview =
        _planner.mode == TravelMode.transit &&
        _planner.details == null &&
        nearby?.wanted == null;
    final others = !overview
        ? const <TripOption>[]
        : _planner.options
              .where((o) => o.best.signature != chosen?.best.signature)
              .take(_maxGrey)
              .toList();
    return Stack(
      children: [
        // Enter does what a tap in the middle does: a key for every tap.
        CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.enter): () =>
                unawaited(widget.onPoint(_controller.camera.center)),
          },
          child: Semantics(
            label: S.of(context).map,
            child: Listener(
              onPointerSignal: _onWheel,
              child: FlutterMap(
                mapController: _controller,
                options: MapOptions(
                  initialCenter: _warsaw,
                  initialZoom: 12,
                  maxZoom: 19,
                  minZoom: widget.site == null ? null : 11,
                  cameraConstraint: widget.site == null
                      ? const CameraConstraint.unconstrained()
                      : CameraConstraint.containCenter(
                          bounds: LatLngBounds(
                            LatLng(siteBox.south, siteBox.west),
                            LatLng(siteBox.north, siteBox.east),
                          ),
                        ),
                  onMapEvent: (event) {
                    if (event.source == MapEventSource.dragStart) {
                      _planner.stopFollowing();
                    }
                  },
                  onTap: (_, point) => unawaited(widget.onPoint(point)),
                  onLongPress: (_, point) => unawaited(widget.onPoint(point)),
                  onSecondaryTap: (_, point) =>
                      unawaited(widget.onPoint(point)),
                  interactionOptions: InteractionOptions(
                    flags:
                        InteractiveFlag.all &
                        ~InteractiveFlag.rotate &
                        (_steps ? ~InteractiveFlag.scrollWheelZoom : -1),
                  ),
                ),
                children: [
                  if (widget.downloads case final downloads?)
                    _offlineMap(downloads),
                  if (widget.site case final site?)
                    _siteMap(site)
                  else
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      tileProvider: _tiles,
                      reset: _reload.stream,
                    ),
                  PolylineLayer(
                    polylines: [
                      for (final option in others)
                        Polyline(
                          points: option.best.points,
                          strokeWidth: 5,
                          color: const Color(0xff9aa0a6),
                        ),
                      for (final leg in trip?.legs ?? const <Leg>[])
                        Polyline(
                          points: leg.points,
                          strokeWidth: leg.line == null ? 5 : 7,
                          color: legColor(leg),
                          pattern: leg.mode == 'WALK'
                              ? const StrokePattern.dotted()
                              : const StrokePattern.solid(),
                          borderStrokeWidth: 1,
                          borderColor: Colors.white,
                        ),
                    ],
                  ),
                  SavedLayer(saved: _planner.saved, onTap: widget.onSaved),
                  if (here != null)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: here.position,
                          radius: here.accuracy,
                          useRadiusInMeter: true,
                          color: hereColor.withValues(alpha: 0.15),
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: [
                      for (final leg in trip?.rides ?? const <Leg>[])
                        for (final stop in [leg.from, ...leg.stops, leg.to])
                          _dot(stop.position),
                      if (_planner.from case final from?)
                        _pin(
                          from,
                          const Icon(Icons.trip_origin, color: walkColor),
                        ),
                      for (final stop in _planner.stops)
                        _pin(stop, const Icon(Icons.adjust, color: walkColor)),
                      if (_planner.to case final to?)
                        _pin(
                          to,
                          const Icon(Icons.place, color: lateColor, size: 40),
                          alignment: Alignment.topCenter,
                        ),
                      for (final option in others)
                        _timeLabel(option, selected: false),
                      if (overview && chosen != null)
                        _timeLabel(chosen, selected: true),
                      if (here != null) _hereMarker(here),
                    ],
                  ),
                  if (nearby?.found case final spots?)
                    SpotLayer(spots: spots, onTap: widget.onSpot),
                ],
              ),
            ),
          ),
        ),
        AboveSheet(
          covered: widget.covered,
          hidden: _hidden,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(child: MapCredits(widget.site)),
              MapButtons(
                onShowMe: widget.onShowMe,
                onShowSaved: widget.onShowSaved,
                onShowOffline: widget.downloads == null
                    ? null
                    : widget.onShowOffline,
                onNearby: nearby == null ? null : widget.onNearby,
                onOpenPanel: widget.onOpenPanel,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
