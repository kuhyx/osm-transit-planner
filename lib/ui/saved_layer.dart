import 'dart:ui' as ui;

import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/saved_places.dart';

(IconData, Color) _look(SavedStyle style) => switch (style) {
  SavedStyle.favourites => (Icons.favorite, const Color(0xfff5487f)),
  SavedStyle.wantToGo => (Icons.flag, const Color(0xff188038)),
  SavedStyle.starred => (Icons.star, const Color(0xfffbbc04)),
  SavedStyle.labelled => (Icons.label, const Color(0xff4285f4)),
  SavedStyle.other => (Icons.bookmark, const Color(0xff12a4af)),
};

/// The round marker of a list, as Google Maps draws it.
class SavedIcon extends StatelessWidget {
  const new(this.list, {super.key});

  static const size = 34.0;

  final SavedList list;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = _look(list.style);
    final emoji = list.icon;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: emoji == null ? color : Colors.white,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
        boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
      ),
      child: emoji == null
          ? Icon(icon, size: 19, color: Colors.white)
          : Text(emoji, style: const TextStyle(fontSize: 17, height: 1.1)),
    );
  }
}

/// The saved places on the map. Where they would cover each other, all but one
/// shrink to a dot.
class SavedLayer extends StatefulWidget {
  const new({required this.saved, required this.onTap, super.key});

  final SavedPlaces saved;
  final void Function(SavedList list, SavedPlace place) onTap;

  @override
  State<SavedLayer> createState() => _SavedLayerState();
}

class _SavedLayerState extends State<SavedLayer> {
  static const _dotSize = 12.0;

  /// Wider than the dot, to be hit with a finger.
  static const _dotReach = 24.0;

  List<Marker> _markers = const [];
  List<SavedList>? _lists;
  double? _zoom;

  /// Laid out for the whole map at each half zoom level, so that nothing
  /// changes while the map is dragged.
  void _layOut(MapCamera camera) {
    final zoom = (camera.zoom * 2).floorToDouble() / 2;
    final lists = widget.saved.lists;
    if (zoom == _zoom && identical(lists, _lists)) return;
    _zoom = zoom;
    _lists = lists;
    final taken = <(int, int), List<ui.Offset>>{};
    // A place nearby has to be in the same or a neighbouring square.
    bool claim(ui.Offset at) {
      final x = at.dx ~/ SavedIcon.size;
      final y = at.dy ~/ SavedIcon.size;
      for (var i = x - 1; i <= x + 1; i++) {
        for (var j = y - 1; j <= y + 1; j++) {
          final near = taken[(i, j)] ?? const [];
          if (near.any((o) => (o - at).distance < SavedIcon.size)) return false;
        }
      }
      taken.putIfAbsent((x, y), () => []).add(at);
      return true;
    }

    final dots = <Marker>[];
    final icons = <Marker>[];
    for (final list in lists.where((l) => !l.hidden)) {
      for (final place in list.places) {
        final big = claim(camera.projectAtZoom(place.position, zoom));
        final side = big ? SavedIcon.size : _dotReach;
        (big ? icons : dots).add(
          Marker(
            point: place.position,
            width: side,
            height: side,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => widget.onTap(list, place),
              child: Semantics(
                label: place.name,
                child: big ? SavedIcon(list) : Center(child: _dot(list)),
              ),
            ),
          ),
        );
      }
    }
    _markers = [...dots, ...icons];
  }

  static Widget _dot(SavedList list) => Container(
    width: _dotSize,
    height: _dotSize,
    decoration: BoxDecoration(
      color: list.icon == null ? _look(list.style).$2 : const Color(0xff80868b),
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 1.5),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.saved,
    builder: (context, _) {
      _layOut(MapCamera.of(context));
      return MarkerLayer(markers: _markers);
    },
  );
}
