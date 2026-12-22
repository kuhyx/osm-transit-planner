import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/ui/map_style.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as renderer;

/// Gives the map widget the tiles of the downloaded file.
class OfflineTiles extends VectorTileProvider {
  new(this._tiles);

  final PmTiles _tiles;

  @override
  Future<Uint8List> provide(TileIdentity tile) async =>
      _tiles.tile(tile.z, tile.x, tile.y) ??
      (throw ProviderException(
        message: 'not on the downloaded map',
        retryable: Retryable.none,
        statusCode: 404,
      ));

  @override
  int get maximumZoom => _tiles.maxZoom;

  @override
  int get minimumZoom => _tiles.minZoom;

  @override
  TileOffset get tileOffset => TileOffset.DEFAULT;
}

/// The downloaded map, drawn on the device.
class OfflineMapLayer extends StatefulWidget {
  const new({required File this.file, super.key}) : tiles = null;

  /// A map that is in memory already, and stays open.
  const new held({required PmTiles this.tiles, super.key}) : file = null;

  final File? file;
  final PmTiles? tiles;

  @override
  State<OfflineMapLayer> createState() => _OfflineMapLayerState();
}

class _OfflineMapLayerState extends State<OfflineMapLayer> {
  late final PmTiles _tiles = widget.tiles ?? PmTiles.open(widget.file!);
  late final TileProviders _providers = TileProviders({
    mapSource: OfflineTiles(_tiles),
  });
  static final renderer.Theme _theme = offlineTheme();

  @override
  void dispose() {
    if (widget.tiles == null) _tiles.close();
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
