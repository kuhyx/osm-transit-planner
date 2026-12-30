import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/ui/map_style.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' hide TileLayer;

/// Whether each frame is drawn on the CPU: in LibreWolf, which blocks WebGL.
/// 120 tiles that are not exactly as big as their pixels took 2 to 4 s there.
bool slowFrames = drawSmoothly();

/// The map that comes with the page. Each tile is drawn once, at the real
/// pixels of the screen.
///
/// Not the VectorTileLayer of the downloaded map: that one draws each tile
/// twice as big, and keeps it as a PNG that LibreWolf fills with noise.
class SiteMapLayer extends StatefulWidget {
  const new({required this.tiles, super.key});

  final PmTiles tiles;

  @override
  State<SiteMapLayer> createState() => _SiteMapLayerState();
}

class _SiteMapLayerState extends State<SiteMapLayer> {
  late final _painter = TilePainter(widget.tiles);

  @override
  Widget build(BuildContext context) => TileLayer(
    tileProvider: _SiteTiles(_painter, MediaQuery.devicePixelRatioOf(context)),
    // A tile that fades in is drawn again and again, see-through.
    tileDisplay: const TileDisplay.instantaneous(),
    tileBuilder: (context, tile, image) => switch (image.imageInfo?.image) {
      // Nothing there. 100 see-through tiles cost 0.4 s per frame on the CPU.
      null || ui.Image(width: 1) => const SizedBox(),
      final picture when slowFrames && _levels(context, image) != 0 =>
        _levels(context, image).abs() == 1 && _inSight(context, image)
            ? _Resized(picture, _levels(context, image))
            : const SizedBox(),
      final picture => RawImage(
        image: picture,
        fit: BoxFit.fill,
        filterQuality: slowFrames ? FilterQuality.none : FilterQuality.medium,
      ),
    },
  );
}

/// How many zoom levels the map is past the one that [tile] is for.
int _levels(BuildContext context, TileImage tile) =>
    MapCamera.of(context).zoom.round() - tile.coordinates.z;

bool _inSight(BuildContext context, TileImage tile) {
  final camera = MapCamera.of(context);
  final side = 256 * camera.getZoomScale(camera.zoom, tile.coordinates.z * 1.0);
  final corner = Offset(tile.coordinates.x * side, tile.coordinates.y * side);
  return camera.pixelBounds.overlaps(corner & Size.square(side));
}

/// A tile of the zoom before, until the new ones are there. It is made as big
/// as it shows once: on the CPU, to stretch them all took 0.2 s per frame.
/// Each frame makes only two of them, so the page never stands still.
class _Resized extends StatefulWidget {
  const new(this.picture, this.levels);

  final ui.Image picture;
  final int levels;

  @override
  State<_Resized> createState() => _ResizedState();
}

class _ResizedState extends State<_Resized> {
  static const _perFrame = 2;
  static int _made = 0;

  ui.Image? _copy;

  @override
  void initState() {
    super.initState();
    _ask();
  }

  void _ask() {
    if (!mounted || _copy != null) return;
    final frames = WidgetsBinding.instance;
    if (_made == _perFrame) {
      frames.addPostFrameCallback((_) => _ask());
      return;
    }
    if (_made++ == 0) frames.addPostFrameCallback((_) => _made = 0);
    setState(() => _copy = _resize());
  }

  ui.Image _resize() {
    final from = widget.picture.width;
    final to = (from * math.pow(2, widget.levels)).round();
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawImageRect(
      widget.picture,
      Offset.zero & Size.square(from.toDouble()),
      Offset.zero & Size.square(to.toDouble()),
      Paint()
        ..blendMode = BlendMode.src
        ..isAntiAlias = false,
    );
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(to, to);
    } finally {
      picture.dispose();
    }
  }

  @override
  void didUpdateWidget(_Resized old) {
    super.didUpdateWidget(old);
    if (old.picture == widget.picture && old.levels == widget.levels) return;
    _copy?.dispose();
    _copy = null;
    _ask();
  }

  @override
  void dispose() {
    _copy?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawImage(
    image: _copy,
    fit: BoxFit.fill,
    filterQuality: FilterQuality.none,
  );
}

/// Draws the tiles of [_map], one after the other.
class TilePainter {
  new(this._map);

  static const _side = 256.0;
  static const _kept = 32;

  final PmTiles _map;
  static final Theme _theme = offlineTheme();
  static final _factory = TileFactory(_theme, const Logger.noop());
  static final _sorter = TilesetPreprocessor(_theme, initializeGeometry: true);

  /// What was read last, by the zoom it is for and its place in the file.
  final _read = <(int, int, int), Tileset>{};
  Future<void> _last = Future.value();
  final _busy = Stopwatch()..start();
  var _group = Completer<void>();
  int _waiting = 0;
  int _ready = 0;

  /// Null where the map has nothing, or when [gone] says that nobody waits.
  Future<ui.Image?> paint(
    TileCoordinates tile,
    double ratio, {
    required bool Function() gone,
  }) async {
    final before = _last;
    final painted = Completer<void>();
    _last = painted.future;
    _waiting++;
    try {
      await before;
      if (gone()) return null;
      // In between, the page answers to the mouse.
      await Future<void>.delayed(Duration.zero);
      return await _paint(tile, ratio, gone);
    } finally {
      painted.complete();
      await _together();
    }
  }

  /// Each tile that comes in draws the whole page again: 0.2 s on the CPU. So
  /// there, four of them come in at once.
  Future<void> _together() {
    final group = _group;
    _waiting--;
    if (++_ready == (slowFrames ? 4 : 1) || _waiting == 0) {
      _ready = 0;
      _group = Completer();
      group.complete();
    }
    return group.future;
  }

  /// The page answers to the mouse between the steps of a tile too: on the
  /// CPU, all of them in one go took 0.1 s.
  Future<void> _rest() async {
    if (_busy.elapsedMilliseconds < 8) return;
    await Future<void>.delayed(Duration.zero);
    _busy.reset();
  }

  Future<ui.Image?> _paint(
    TileCoordinates tile,
    double ratio,
    bool Function() gone,
  ) async {
    _busy.reset();
    // Past the last zoom of the file, a tile is a part of a bigger one.
    final up = math.max(0, tile.z - _map.maxZoom);
    final parts = 1 << up;
    final tileset = await _tileset(tile.z, up, tile.x, tile.y);
    if (tileset == null) return null;
    await _rest();
    if (gone()) return null;
    final corner = Offset(
      (tile.x % parts).toDouble(),
      (tile.y % parts).toDouble(),
    );
    final pixels = (_side * ratio).round();
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(pixels / _side)
      ..clipRect(Offset.zero & const Size.square(_side))
      ..translate(-corner.dx * _side, -corner.dy * _side)
      ..scale(parts.toDouble());
    Renderer(theme: _theme).render(
      canvas,
      TileSource(tileset: tileset),
      clip: corner * (_side / parts) & Size.square(_side / parts),
      zoomScaleFactor: parts.toDouble(),
      zoom: tile.z.toDouble(),
      rotation: 0,
    );
    final picture = recorder.endRecording();
    try {
      await _rest();
      return await picture.toImage(pixels, pixels);
    } finally {
      picture.dispose();
    }
  }

  Future<Tileset?> _tileset(int zoom, int up, int x, int y) async {
    final key = (zoom, x >> up, y >> up);
    // Taken out and put back: the oldest one is the first.
    var tileset = _read.remove(key);
    if (tileset == null) {
      final bytes = _map.tile(zoom - up, x >> up, y >> up);
      if (bytes == null) return null;
      final read = VectorTileReader().read(bytes);
      await _rest();
      final tile = _factory.create(read);
      await _rest();
      tileset = _sorter.preprocess(
        Tileset({mapSource: tile}),
        zoom: zoom.toDouble(),
      );
    }
    if (_read.length == _kept) _read.remove(_read.keys.first);
    return _read[key] = tileset;
  }
}

class _SiteTiles extends TileProvider {
  new(this._painter, this._ratio);

  final TilePainter _painter;
  final double _ratio;

  @override
  bool get supportsCancelLoading => true;

  @override
  ImageProvider getImageWithCancelLoadingSupport(
    TileCoordinates coordinates,
    TileLayer options,
    Future<void> cancelLoading,
  ) => _SiteTile(_painter, coordinates, _ratio, cancelLoading);
}

@immutable
class _SiteTile extends ImageProvider<_SiteTile> {
  const new(this._painter, this._tile, this._ratio, this._cancelled);

  final TilePainter _painter;
  final TileCoordinates _tile;
  final double _ratio;
  final Future<void> _cancelled;

  @override
  Future<_SiteTile> obtainKey(ImageConfiguration _) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_SiteTile key, ImageDecoderCallback _) {
    var gone = false;
    unawaited(_cancelled.then((_) => gone = true));
    Future<ImageInfo> load() async {
      final image = await _painter.paint(_tile, _ratio, gone: () => gone);
      // Drawn after all when it comes back into sight.
      if (gone) PaintingBinding.instance.imageCache.evict(key);
      return ImageInfo(image: image ?? _nothing(), scale: _ratio);
    }

    return OneFrameImageStreamCompleter(load());
  }

  static ui.Image _nothing() {
    final recorder = ui.PictureRecorder();
    Canvas(recorder);
    return recorder.endRecording().toImageSync(1, 1);
  }

  @override
  bool operator ==(Object other) =>
      other is _SiteTile &&
      other._painter == _painter &&
      other._tile == _tile &&
      other._ratio == _ratio;

  @override
  int get hashCode => Object.hash(_painter, _tile, _ratio);
}
