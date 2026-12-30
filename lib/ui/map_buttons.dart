import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/strings.dart';

/// The round buttons at the edge of the map; one without an action is left out.
class MapButtons extends StatelessWidget {
  const new({
    required this.onShowMe,
    required this.onShowSaved,
    this.onShowOffline,
    this.onNearby,
    this.onOpenPanel,
    super.key,
  });

  final VoidCallback onShowMe;
  final VoidCallback onShowSaved;
  final VoidCallback? onShowOffline;
  final VoidCallback? onNearby;

  /// Brings back the sheet with the trips.
  final VoidCallback? onOpenPanel;

  Widget _button(
    String word,
    AppDemo demo,
    IconData icon,
    VoidCallback onPressed,
  ) => AppTip(
    word: word,
    demo: demo,
    child: IconButton(
      style: AppButton.filled(AppButtonTone.onImage),
      onPressed: onPressed,
      icon: Icon(icon),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        if (onShowOffline case final show?)
          _button(
            s.offlineTitle,
            AppDemo.download,
            Icons.download_for_offline_outlined,
            show,
          ),
        _button(s.saved, AppDemo.open, Icons.bookmark_outline, onShowSaved),
        if (onNearby case final find?)
          _button(s.nearby, AppDemo.search, Icons.search, find),
        AppTip(
          word: s.myLocation,
          demo: AppDemo.pin,
          child: FloatingActionButton(
            heroTag: null,
            onPressed: onShowMe,
            child: const Icon(Icons.my_location),
          ),
        ),
        if (onOpenPanel case final open?)
          AppTip(
            word: s.trips,
            demo: AppDemo.open,
            child: IconButton.filled(
              onPressed: open,
              icon: const Icon(Icons.format_list_bulleted),
            ),
          ),
      ],
    );
  }
}

/// Keeps [child] right above what is [hidden] at the bottom of the map.
class AboveSheet extends StatelessWidget {
  const new({
    required this.covered,
    required this.hidden,
    required this.child,
    super.key,
  });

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
