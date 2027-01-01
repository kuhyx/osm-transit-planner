import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/pmtiles.dart';
import 'package:osm_transit_planner/ui/site_map.dart';

/// Water in the top left quarter of each tile. The file ends at zoom 14.
class _Lake implements PmTiles {
  final asked = <(int, int, int)>[];

  @override
  int get maxZoom => 14;

  @override
  Uint8List? tile(int zoom, int x, int y) {
    asked.add((zoom, x, y));
    if (x == 0) return null;
    int zigzag(int n) => n < 0 ? -2 * n - 1 : 2 * n;
    List<int> varint(int n) =>
        n < 128 ? [n] : [n & 127 | 128, ...varint(n >> 7)];
    List<int> part(int field, List<int> bytes) => [
      field << 3 | 2,
      ...varint(bytes.length),
      ...bytes,
    ];
    final shape = [
      for (final n in [
        9, 0, 0, // to the corner
        26, zigzag(2048), 0, 0, zigzag(2048), zigzag(-2048), 0, //
        15, // closed
      ])
        ...varint(n),
    ];
    return Uint8List.fromList(
      part(3, [
        ...part(1, 'water'.codeUnits),
        ...part(2, [3 << 3, 3, ...part(4, shape)]),
        5 << 3, ...varint(4096), //
        15 << 3, 2, //
      ]),
    );
  }

  @override
  dynamic noSuchMethod(Invocation _) => null;
}

class _Sea extends _Lake {
  @override
  Uint8List? tile(int zoom, int x, int y) => super.tile(zoom, 0, y);
}

void main() {
  const land = 0xfff2efe9;
  const water = 0xffaad3df;

  Future<int> pixel(ui.Image image, int x, int y) async {
    final bytes = (await image.toByteData())!;
    final rgba = bytes.getUint32((y * image.width + x) * 4);
    return rgba >> 8 | (rgba & 0xff) << 24;
  }

  test('a tile has the pixels of the screen', () async {
    final painter = TilePainter(_Lake());
    for (final (ratio, side) in [(1.0, 256), (1.5, 384)]) {
      final image = (await painter.paint(
        const TileCoordinates(3, 5, 14),
        ratio,
        gone: () => false,
      ))!;
      expect((image.width, image.height), (side, side));
      expect(await pixel(image, side ~/ 4, side ~/ 4), water);
      expect(await pixel(image, side * 3 ~/ 4, side ~/ 4), land);
    }
  });

  test('past the end of the file it is a part of a tile', () async {
    final map = _Lake();
    final painter = TilePainter(map);
    // The left half of the tile (3, 5), a quarter wide and high each.
    for (final (x, y, color) in [
      (12, 20, water),
      (13, 21, water),
      (14, 21, land),
      (13, 22, land),
    ]) {
      final image = (await painter.paint(
        TileCoordinates(x, y, 16),
        1,
        gone: () => false,
      ))!;
      expect(await pixel(image, 128, 128), color, reason: '$x $y');
    }
    expect(map.asked, [(14, 3, 5)], reason: 'read once');
    for (var x = 1; x < 40; x++) {
      await painter.paint(TileCoordinates(x, 9, 14), 1, gone: () => false);
    }
    await painter.paint(
      const TileCoordinates(12, 20, 16),
      1,
      gone: () => false,
    );
    expect(map.asked.where((tile) => tile == (14, 3, 5)), hasLength(2));
  });

  test('a hole in the map, or a tile that is gone, stops no other', () async {
    final painter = TilePainter(_Lake());
    const hole = TileCoordinates(0, 5, 14);
    const tile = TileCoordinates(3, 5, 14);
    final all = [
      painter.paint(hole, 1, gone: () => false),
      painter.paint(tile, 1, gone: () => true),
    ];
    final last = painter.paint(tile, 1, gone: () => false);
    expect(await Future.wait(all), [null, null]);
    expect((await last)!.width, 256);
  });

  test('where frames are slow, tiles come in four at a time', () async {
    addTearDown(() => slowFrames = false);
    for (final (slow, groups) in [
      (false, [1, 2, 3, 4, 5, 6]),
      (true, [4, 4, 4, 4, 6, 6]),
    ]) {
      slowFrames = slow;
      final map = _Lake();
      final painter = TilePainter(map);
      final painted = <int>[];
      await Future.wait([
        for (var x = 1; x <= 6; x++)
          painter
              .paint(TileCoordinates(x, 5, 14), 1, gone: () => false)
              .then((_) => painted.add(map.asked.length)),
      ]);
      expect(painted, groups);
    }
  });

  testWidgets('a tile with nothing on it is not drawn', (tester) async {
    final map = _Sea();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FlutterMap(
          options: const MapOptions(
            initialCenter: LatLng(52.23, 21.01),
            initialZoom: 12,
          ),
          children: [SiteMapLayer(tiles: map)],
        ),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(map.asked.length, greaterThan(4));
    expect(find.byType(RawImage), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the tiles lie on the map', (tester) async {
    tester.view
      ..physicalSize = const Size(600, 400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    addTearDown(() => slowFrames = false);
    for (final slow in [false, true]) {
      slowFrames = slow;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: FlutterMap(
            options: const MapOptions(
              initialCenter: LatLng(52.23, 21.01),
              initialZoom: 12,
            ),
            children: [SiteMapLayer(tiles: _Lake())],
          ),
        ),
      );
      Iterable<RawImage> drawn() => tester
          .widgetList<RawImage>(find.byType(RawImage))
          .where((tile) => tile.image != null);
      for (var i = 0; i < 100 && drawn().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump(const Duration(milliseconds: 1));
      }
      expect(drawn().first.image!.width, 512);
      expect(
        drawn().first.filterQuality,
        slow ? FilterQuality.none : FilterQuality.medium,
      );
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('where frames are slow, an old tile is resized once', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(600, 400)
      ..devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    slowFrames = true;
    addTearDown(() => slowFrames = false);
    final controller = MapController();
    addTearDown(controller.dispose);
    const warsaw = LatLng(52.23, 21.01);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: FlutterMap(
          mapController: controller,
          options: const MapOptions(initialCenter: warsaw, initialZoom: 12),
          children: [SiteMapLayer(tiles: _Lake())],
        ),
      ),
    );
    List<ui.Image> drawn() => [
      for (final tile in tester.widgetList<RawImage>(find.byType(RawImage)))
        ?tile.image,
    ];
    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 1));
      }
    }

    await settle();
    expect(drawn().map((image) => image.width).toSet(), {512});

    for (final (zoom, side) in [(13.0, 1024), (12.0, 512), (11.0, 256)]) {
      controller.move(warsaw, zoom);
      await tester.pump();
      final before = drawn().where((image) => image.width == side).toList();
      expect(before, isNotEmpty);
      controller.move(const LatLng(52.2301, 21.01), zoom);
      await tester.pump();
      expect(drawn().any((image) => identical(image, before.first)), isTrue);
      await settle();
      expect(drawn().map((image) => image.width).toSet(), {512});
    }

    // Back past its own zoom before the new tiles are there: made again. In a
    // place not seen yet, where no tile is there at once.
    const krakow = LatLng(50.06, 19.94);
    controller.move(krakow, 11);
    await tester.pump();
    await settle();
    controller.move(krakow, 12);
    await tester.pump();
    expect(drawn().where((image) => image.width == 1024), isNotEmpty);
    controller.move(krakow, 10);
    await tester.pump();
    await tester.pump();
    expect(drawn().where((image) => image.width == 1024), isEmpty);
    expect(drawn().where((image) => image.width == 256), isNotEmpty);
    controller.move(warsaw, 11);
    await tester.pump();
    await settle();

    // Two in each frame, so that no frame takes long.
    controller.move(warsaw, 10);
    final made = <int>[];
    for (var frame = 0; frame < 4; frame++) {
      await tester.pump();
      made.add(drawn().where((image) => image.width == 256).length);
    }
    expect(made.first, 2);
    expect(made.last, greaterThan(2));
    for (var frame = 1; frame < 4; frame++) {
      expect(made[frame] - made[frame - 1], lessThanOrEqualTo(2));
    }
    await settle();
    controller.move(warsaw, 12);
    await tester.pump();
    await settle();

    // Too far away to be of use: the new tiles come soon.
    controller.move(warsaw, 14);
    await tester.pump();
    expect(drawn().where((image) => image.width != 512), isEmpty);
    await settle();
    await tester.pumpWidget(const SizedBox());
  });
}
