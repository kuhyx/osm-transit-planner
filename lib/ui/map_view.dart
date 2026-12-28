import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:http/retry.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/links.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/offline_map.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';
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
    this.downloads,
    this.onShowOffline,
    this.tileClient,
    this.site,
    super.key,
  });

  final Planner planner;

  /// Null where nothing can be downloaded: in a browser.
  final Downloads? downloads;

  /// The part of the map hidden behind the search card and the system bars.
  final EdgeInsets padding;

  /// The share of its height that the sheet hides, which changes as it is
  /// dragged.
  final ValueListenable<double> covered;

  /// A point of the map was tapped or held.
  final Future<void> Function(LatLng position) onPoint;
  final VoidCallback onShowMe;

  /// The start or the end of the trip was tapped.
  final void Function(Place place) onPin;
  final void Function(SavedList list, SavedPlace place) onSaved;
  final VoidCallback onShowSaved;
  final VoidCallback? onShowOffline;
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
  int _shownRevision = 0;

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
    if (_shownRevision == _planner.focusRevision) return;
    _shownRevision = _planner.focusRevision;
    final points = _planner.focus;
    if (points.isEmpty) return;
    // After this frame, so the map already has its new size.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _controller.fitCamera(
        CameraFit.coordinates(
          coordinates: points,
          padding:
              widget.padding.copyWith(bottom: _hidden(context.size!.height)) +
              const EdgeInsets.all(48),
          maxZoom: _maxZoom,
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
        ? const Center(child: CircularProgressIndicator())
        : OfflineMapLayer.held(tiles: tiles),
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
    // Room for the arrow outside the dot, which hides what is under it.
    width: AppPin.size + 40,
    height: AppPin.size + 40,
    child: IgnorePointer(
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (here.heading case final heading?)
            Transform.rotate(
              angle: heading * math.pi / 180,
              child: const Align(
                alignment: Alignment.topCenter,
                child: Icon(Icons.arrow_drop_up, size: 36, color: hereColor),
              ),
            ),
          const _HereDot(),
        ],
      ),
    ),
  );

  Marker _pin(Place place, Icon icon, {Alignment? alignment}) => Marker(
    point: place.position,
    width: 40,
    height: 40,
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
    final overview =
        _planner.mode == TravelMode.transit && _planner.details == null;
    final others = !overview
        ? const <TripOption>[]
        : _planner.options
              .where((o) => o.best.signature != chosen?.best.signature)
              .take(_maxGrey)
              .toList();
    return Stack(
      children: [
        FlutterMap(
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
            onTap: (_, point) => unawaited(widget.onPoint(point)),
            onLongPress: (_, point) => unawaited(widget.onPoint(point)),
            onSecondaryTap: (_, point) => unawaited(widget.onPoint(point)),
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            if (widget.downloads case final downloads?) _offlineMap(downloads),
            if (widget.site case final site?)
              _siteMap(site)
            else
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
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
                  _pin(from, const Icon(Icons.trip_origin, color: walkColor)),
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
          ],
        ),
        _AboveSheet(
          covered: widget.covered,
          hidden: _hidden,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(child: _Credits(widget.site)),
              Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  if (widget.downloads != null)
                    IconButton(
                      style: AppButton.filled(AppButtonTone.onImage),
                      tooltip: S.of(context).offlineTitle,
                      onPressed: widget.onShowOffline,
                      icon: const Icon(Icons.download_for_offline_outlined),
                    ),
                  IconButton(
                    style: AppButton.filled(AppButtonTone.onImage),
                    tooltip: S.of(context).saved,
                    onPressed: widget.onShowSaved,
                    icon: const Icon(Icons.bookmark_outline),
                  ),
                  FloatingActionButton(
                    heroTag: null,
                    tooltip: S.of(context).myLocation,
                    onPressed: widget.onShowMe,
                    child: const Icon(Icons.my_location),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Keeps [child] right above what is [hidden] at the bottom of the map.
class _AboveSheet extends StatelessWidget {
  const new({required this.covered, required this.hidden, required this.child});

  final ValueListenable<double> covered;
  final double Function(double height) hidden;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ValueListenableBuilder(
      valueListenable: covered,
      builder: (context, _, child) => Padding(
        padding: EdgeInsets.fromLTRB(4, 0, 8, hidden(box.maxHeight) + 8),
        child: Align(alignment: Alignment.bottomCenter, child: child),
      ),
      child: child,
    ),
  );
}

/// The blue dot every map app uses for "you are here".
class _HereDot extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) => Semantics(
    label: S.of(context).myLocation,
    child: const AppPin(color: hereColor, child: SizedBox.shrink()),
  );
}

/// The credits OSM and Transitous require to be visible.
class _Credits extends StatelessWidget {
  const new(this.site);

  final SiteData? site;

  Widget _link(BuildContext context, String text, String url) => AppTap(
    onTap: () => unawaited(openPage(context, Uri.parse(url))),
    child: Text(text, style: Theme.of(context).textTheme.labelSmall),
  );

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    child: Wrap(
      spacing: 8,
      children: [
        _link(
          context,
          '© OpenStreetMap',
          'https://www.openstreetmap.org/copyright',
        ),
        if (site case final site?)
          ValueListenableBuilder(
            valueListenable: site.date,
            builder: (context, date, _) => _link(
              context,
              S.of(context).siteSources(date),
              'https://mkuran.pl/gtfs/',
            ),
          )
        else
          _link(
            context,
            '${S.of(context).timetables}: Transitous',
            'https://transitous.org/sources/',
          ),
      ],
    ),
  );
}
