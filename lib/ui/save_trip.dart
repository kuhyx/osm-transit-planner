import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';

/// Lets go of a saved trip and offers to undo it: nothing else has a copy.
Future<void> _delete(BuildContext context, SavedTrips trips, SavedTrip trip) {
  final before = trips.all;
  offerUndo(
    context,
    S.of(context).deleted(_name(trip)),
    () => trips.restore(before),
  );
  return trips.remove(trip);
}

String _name(SavedTrip trip) {
  final stages = trip.journey.stages;
  return '${stages.first.from.name} → ${stages.last.to.name}';
}

/// Saves the open trip in stages, or its changes, or lets go of it.
class SaveTripChip extends StatelessWidget {
  const new(this.planner, {super.key});

  final Planner planner;

  Future<void> _save(BuildContext context, S s) async {
    final trips = planner.trips;
    final before = trips.all;
    final changed = planner.savedTrip != null;
    await planner.saveTrip(language: s.language, pin: s.pin);
    if (!context.mounted) return;
    if (changed) {
      offerUndo(context, s.changesSaved, () => trips.restore(before));
    } else {
      showToast(context, s.tripSaved);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: planner.trips,
    builder: (context, _) {
      final s = S.of(context);
      final trip = planner.savedTrip;
      final kept = trip != null && trip.isLike(planner.journey!);
      return ActionChip(
        avatar: Icon(
          kept
              ? Icons.bookmark
              : trip == null
              ? Icons.bookmark_add_outlined
              : Icons.save_outlined,
        ),
        label: Text(
          kept
              ? s.kept
              : trip == null
              ? s.saveTrip
              : s.saveChanges,
        ),
        onPressed: () => unawaited(
          kept ? _delete(context, planner.trips, trip) : _save(context, s),
        ),
      );
    },
  );
}

/// A saved trip in a list. A tap closes the page with it.
class SavedTripTile extends StatelessWidget {
  const new(this.trips, this.trip, {super.key});

  final SavedTrips trips;
  final SavedTrip trip;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final journey = trip.journey;
    final first = journey.times.firstOrNull;
    return ListTile(
      leading: const SizedBox.square(dimension: 48, child: Icon(Icons.route)),
      title: Text(_name(trip)),
      subtitle: Text(
        [
          if (first case (final time, final zone)) s.day(wallClock(time, zone)),
          s.via([for (final stage in journey.stages.skip(1)) stage.from.name]),
        ].join(' · '),
      ),
      trailing: IconButton(
        tooltip: s.delete,
        icon: const Icon(Icons.delete_outline),
        onPressed: () => unawaited(_delete(context, trips, trip)),
      ),
      onTap: () => Navigator.pop(context, trip),
    );
  }
}
