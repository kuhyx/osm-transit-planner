import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The map of a phone, which knows how much of it the sheet covers. A sheet
/// that comes back, as after turning the phone, starts anew, and so does this.
class SheetOverMap extends StatefulWidget {
  const new({
    required this.map,
    required this.card,
    required this.panel,
    super.key,
  });

  final Widget Function(ValueListenable<double> covered) map;
  final Widget card;

  /// What is in the sheet; null while there is none.
  final Widget Function(ScrollController controller)? panel;

  @override
  State<SheetOverMap> createState() => _SheetOverMapState();
}

class _SheetOverMapState extends State<SheetOverMap> {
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
