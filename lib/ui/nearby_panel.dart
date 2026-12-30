import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/panel_parts.dart';

/// The places found nearby, the nearest first.
class NearbyPanel extends StatelessWidget {
  const new({
    required this.planner,
    required this.onSpot,
    this.controller,
    super.key,
  });

  final Planner planner;
  final void Function(Spot spot) onSpot;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final nearby = planner.nearby!;
    final found = nearby.found;
    return ListView(
      controller: controller,
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  nearby.wanted!.text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: s.close,
                icon: const Icon(Icons.close),
                onPressed: nearby.close,
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        if (nearby.failed)
          PanelMessage(
            icon: Icons.cloud_off,
            text: '${s.failed}: ${nearby.cause}',
            action: TextButton(
              onPressed: () => unawaited(nearby.retry()),
              child: Text(s.retry),
            ),
          )
        else if (found == null)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (found.isEmpty)
          PanelMessage(icon: Icons.search_off, text: s.nothingNearby)
        else
          for (final spot in found)
            ListTile(
              leading: AppPin(child: Icon(placeTypeIcon(spot.type))),
              title: Text(spot.place.name),
              subtitle: SpotFacts(planner: planner, spot: spot),
              onTap: () => onSpot(spot),
            ),
      ],
    );
  }
}

/// How far a place is and where, whether it is open, and its stars.
class SpotFacts extends StatelessWidget {
  const new({required this.planner, required this.spot, super.key});

  final Planner planner;
  final Spot spot;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final nearby = planner.nearby!;
    final open = spot.isOpen(wallClock(planner.now(), null));
    final reviews = nearby.reviewsOf(spot) ?? const [];
    final stars = reviews.fold<double>(0, (sum, r) => sum + r.rating);
    final away = s.distance(
      1000 * distanceKm(nearby.center!, spot.place.position),
    );
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text([away, spot.place.area].where((t) => t.isNotEmpty).join(' · ')),
        if (open != null)
          AppPill(
            open ? s.openNow : s.closedNow,
            tone: open ? AppPillTone.success : AppPillTone.danger,
          ),
        if (reviews.isNotEmpty)
          AppPill(
            '${s.stars(stars / reviews.length)} (${reviews.length})',
            icon: Icons.star,
          ),
      ],
    );
  }
}

/// The places found nearby on the map.
class SpotLayer extends StatelessWidget {
  const new({required this.spots, required this.onTap, super.key});

  final List<Spot> spots;
  final void Function(Spot spot) onTap;

  @override
  Widget build(BuildContext context) => MarkerLayer(
    markers: [
      // The nearest is drawn last, above the others.
      for (final spot in spots.reversed)
        Marker(
          point: spot.place.position,
          width: 40,
          height: 40,
          child: AppTap(
            onTap: () => onTap(spot),
            label: spot.place.name,
            child: Center(
              child: AppPin(
                color: lateColor,
                child: Icon(placeTypeIcon(spot.type)),
              ),
            ),
          ),
        ),
    ],
  );
}
