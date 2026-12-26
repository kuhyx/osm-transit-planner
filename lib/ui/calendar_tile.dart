import 'dart:async';

import 'package:calendar_handoff/calendar_handoff.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';

/// Opens the calendar with [events] filled in, or says that there is none.
Future<void> openCalendar(
  BuildContext context,
  List<CalendarEvent> events,
) async {
  if (await addToCalendar(events) || !context.mounted) return;
  showError(context, S.of(context).noCalendar);
}

/// Puts [trip] into the calendar.
class CalendarTile extends StatelessWidget {
  const new({required this.planner, required this.trip, super.key});

  final Planner planner;
  final Itinerary trip;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return ListTile(
      leading: const Icon(Icons.event),
      title: Text(s.addToCalendar),
      onTap: () => unawaited(
        openCalendar(context, [
          tripEvent(s, trip, planner.start!, planner.end!),
        ]),
      ),
    );
  }
}
