import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/ui/map_style.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as renderer;

/// Gives the map widget the tiles of the downloaded files.
class OfflineTiles extends VectorTileProvider {
  new(this._maps);

  final List<PmTiles> _maps;

  @override
  Future<Uint8List> provide(TileIdentity tile) async =>
      _maps.map((m) => m.tile(tile.z, tile.x, tile.y)).nonNulls.firstOrNull ??
      (throw ProviderException(
        message: 'not on the downloaded map',
        retryable: Retryable.none,
        statusCode: 404,
      ));

  @override
  int get maximumZoom => _maps.map((m) => m.maxZoom).reduce(max);

  @override
  int get minimumZoom => _maps.map((m) => m.minZoom).reduce(min);

  @override
  TileOffset get tileOffset => TileOffset.DEFAULT;
}

/// The downloaded map, drawn on the device.
class OfflineMapLayer extends StatefulWidget {
  const new({required this.files, super.key}) : tiles = null;

  /// A map that is in memory already, and stays open.
  const new held({required PmTiles this.tiles, super.key}) : files = const [];

  final List<File> files;
  final PmTiles? tiles;

  @override
  State<OfflineMapLayer> createState() => _OfflineMapLayerState();
}

class _OfflineMapLayerState extends State<OfflineMapLayer> {
  late final List<PmTiles> _opened = widget.files.map(PmTiles.open).toList();
  late final TileProviders _providers = TileProviders({
    mapSource: OfflineTiles([?widget.tiles, ..._opened]),
  });
  static final renderer.Theme _theme = offlineTheme();

  @override
  void dispose() {
    for (final map in _opened) {
      map.close();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VectorTileLayer(
    tileProviders: _providers,
    theme: _theme,
    // The file is on the device already; do not store its tiles again.
    fileCacheMaximumSizeInBytes: 0,
    fileCacheTtl: Duration.zero,
  );
}
