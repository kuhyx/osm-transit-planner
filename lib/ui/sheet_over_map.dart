import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// The route of the sheet that [SheetOverMap] shows. That sheet belongs to the
/// home page: with nothing above it, the page still counts as the one in view.
class PanelRoute {
  ModalRoute<Object?>? _route;

  bool get isCurrent => _route?.isCurrent ?? false;
}

/// The map of a phone, and the panel in a normal sheet over it. The sheet opens
/// by itself for a new trip; once closed, a button of the map opens it again.
class SheetOverMap extends StatefulWidget {
  const new({
    required this.map,
    required this.card,
    required this.panel,
    required this.asked,
    required this.route,
    super.key,
  });

  /// The map, which knows what share of it the sheet covers, and what opens the
  /// sheet: null while it is open or empty.
  final Widget Function(ValueListenable<double> covered, VoidCallback? open)
  map;
  final Widget card;

  /// What is in the sheet, which keeps itself up to date; null while there is
  /// nothing to show.
  final WidgetBuilder? panel;

  /// Grows with each trip or place asked for: the sheet then opens.
  final int asked;
  final PanelRoute route;

  @override
  State<SheetOverMap> createState() => _SheetOverMapState();
}

class _SheetOverMapState extends State<SheetOverMap> {
  /// The share of the page that a normal sheet covers.
  static const double _share = 9 / 16;

  final _covered = ValueNotifier<double>(0);
  bool _isOpen = false;

  @override
  void initState() {
    super.initState();
    if (widget.panel != null) _open();
  }

  @override
  void didUpdateWidget(SheetOverMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.panel == null) {
      _close();
    } else if (oldWidget.panel == null || oldWidget.asked != widget.asked) {
      _open();
    }
  }

  @override
  void dispose() {
    _close();
    _covered.dispose();
    super.dispose();
  }

  void _open() {
    if (_isOpen) return;
    _isOpen = true;
    _covered.value = _share;
    // Nothing can be pushed while the page is being built.
    WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(_show()));
  }

  Future<void> _show() async {
    if (!mounted) return;
    if (widget.panel case final panel?) {
      await showModalBottomSheet<void>(
        context: context,
        builder: (context) {
          widget.route._route = ModalRoute.of(context);
          // Its own page, so that a message is seen above the sheet.
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: panel(context),
          );
        },
      );
    }
    if (!mounted) return;
    _covered.value = 0;
    setState(() => _isOpen = false);
  }

  /// Takes the sheet away, wherever it lies.
  void _close() {
    final route = widget.route._route;
    widget.route._route = null;
    if (route == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!route.isActive) return;
      route.isCurrent
          ? route.navigator!.pop()
          : route.navigator!.removeRoute(route);
    });
  }

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      widget.map(
        _covered,
        _isOpen || widget.panel == null ? null : () => setState(_open),
      ),
      widget.card,
    ],
  );
}
