import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';

/// Where the trip starts and ends.
class SearchCard extends StatelessWidget {
  const new({
    required this.planner,
    required this.onPick,
    required this.onSwap,
    super.key,
  });

  final Planner planner;
  final Future<void> Function({required bool start}) onPick;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AppCard(
      margin: const EdgeInsets.all(12),
      padding: EdgeInsets.zero,
      child: Row(
        children: [
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _PlaceRow(
                  icon: const Icon(Icons.trip_origin),
                  place: planner.from,
                  empty: s.from,
                  saved: planner.saved,
                  onTap: () => unawaited(onPick(start: true)),
                ),
                const Divider(height: 1, indent: 56),
                _PlaceRow(
                  icon: Icon(
                    Icons.place_outlined,
                    color: context.statusColors.danger,
                  ),
                  place: planner.to,
                  empty: s.to,
                  saved: planner.saved,
                  onTap: () => unawaited(onPick(start: false)),
                ),
              ],
            ),
          ),
          AppTip(
            word: s.swap,
            demo: AppDemo.drag,
            child: IconButton(
              icon: const Icon(Icons.swap_vert),
              onPressed: onSwap,
            ),
          ),
        ],
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.place,
    required this.empty,
    required this.saved,
    required this.onTap,
  });

  final Widget icon;
  final Place? place;
  final String empty;
  final SavedPlaces saved;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    leading: icon,
    title: Text(
      place?.name ?? empty,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: place == null
          ? TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)
          : null,
    ),
    trailing: switch (place) {
      final place? when place.kind != PlaceKind.myLocation => SaveButton(
        saved: saved,
        place: place,
      ),
      _ => null,
    },
  );
}
