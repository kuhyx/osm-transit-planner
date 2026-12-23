import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';

/// Puts [trip] into the calendar.
class CalendarTile extends StatelessWidget {
  const new({required this.planner, required this.trip, super.key});

  final Planner planner;
  final Itinerary trip;

  Future<void> _add(BuildContext context, S s) async {
    final messenger = ScaffoldMessenger.of(context);
    final event = CalendarEvent.trip(s, trip, planner.from!, planner.to!);
    if (await event.add()) return;
    messenger.showSnackBar(SnackBar(content: Text(s.noCalendar)));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ListTile(
      leading: const Icon(Icons.event),
      title: Text(s.addToCalendar),
      onTap: () => unawaited(_add(context, s)),
    );
  }
}
