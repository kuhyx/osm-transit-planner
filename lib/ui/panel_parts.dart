import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/option_sheets.dart';
import 'package:osm_transit_planner/ui/search_page.dart';

/// The page has no streets to drive or ride along.
List<TravelMode> get travelModes =>
    siteApp ? const [TravelMode.transit, TravelMode.walk] : TravelMode.values;

/// Asks for a time, shown on the clocks of [zone]. Without one so far it starts
/// from [likely], or else from [now].
Future<TimeChoice?> askTime(
  BuildContext context, {
  required TimeChoice initial,
  required DateTime now,
  required String? zone,
  List<TimeKind> kinds = TimeKind.values,
  String? free,
  DateTime? likely,
}) async {
  final time = initial.time;
  final choice = await showModalBottomSheet<TimeChoice>(
    context: context,
    builder: (_) => TimeSheet(
      initial: TimeChoice(
        time: time == null ? null : wallClock(time, zone),
        arriveBy: initial.arriveBy,
      ),
      now: wallClock(now, zone),
      kinds: kinds,
      free: free,
      likely: likely == null ? null : wallClock(likely, zone),
    ),
  );
  if (choice == null) return null;
  final chosen = choice.time;
  return TimeChoice(
    time: chosen == null ? null : instantOf(chosen, zone),
    arriveBy: choice.arriveBy,
  );
}

/// Finds a place to go through or on to.
Future<Place?> askPlace(BuildContext context, Planner planner, String title) =>
    Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) => SearchPage(planner: planner, title: title),
      ),
    );

/// Goes on from the end of the trip to one more place.
class AddStageButton extends StatelessWidget {
  const new(this.planner, {super.key});

  final Planner planner;

  Future<void> _add(BuildContext context) async {
    final place = await askPlace(context, planner, S.of(context).nextStop);
    if (place != null) await planner.addStage(place);
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => unawaited(_add(context)),
    icon: const Icon(Icons.add),
    label: Text(S.of(context).addStage),
  );
}

/// What to ride, and whether a wheelchair has to fit.
class VehicleChip extends StatelessWidget {
  const new(this.planner, {super.key});

  final Planner planner;

  String _text(S s) {
    final on = planner.vehicles;
    if (on.length == Vehicle.values.length) return s.allVehicles;
    final first = s.vehicle(Vehicle.values.firstWhere(on.contains));
    return on.length == 1 ? first : '$first +${on.length - 1}';
  }

  Future<void> _pick(BuildContext context) async {
    final choice = await showModalBottomSheet<VehicleChoice>(
      context: context,
      isScrollControlled: true,
      builder: (_) => VehicleSheet(
        initial: VehicleChoice(
          vehicles: planner.vehicles,
          wheelchair: planner.wheelchair,
        ),
      ),
    );
    if (choice == null) return;
    await planner.setFilters(choice.vehicles, accessible: choice.wheelchair);
  }

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: Icon(
      planner.wheelchair ? Icons.accessible : Icons.directions_transit,
    ),
    label: Text(_text(S.of(context))),
    onPressed: () => unawaited(_pick(context)),
  );
}

/// The trips come from downloaded timetables.
class OfflineBanner extends StatelessWidget {
  const new(this.planner, {super.key});

  final Planner planner;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(siteApp ? Icons.schedule : Icons.cloud_off),
        title: Text(siteApp ? s.siteTrips : s.offlineTrips),
        trailing: AppTip(
          word: s.retry,
          demo: AppDemo.sync,
          child: IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(planner.search()),
          ),
        ),
      ),
    );
  }
}

/// The trips are those of a sooner week, if they are.
class StandInBanner extends StatelessWidget {
  const new(this.planner, {super.key});

  final Planner planner;

  @override
  Widget build(BuildContext context) {
    final asked = planner.tooFar;
    if (asked == null) return const SizedBox.shrink();
    final s = S.of(context);
    String day(DateTime time) => s.day(wallClock(time, planner.startZone));
    return AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: const Icon(Icons.event_repeat),
        title: Text(s.noTimetableYet(day(asked), day(planner.time!))),
      ),
    );
  }
}

/// Nothing to show, and why.
class PanelMessage extends StatelessWidget {
  const new({required this.icon, required this.text, this.action, super.key});

  /// The trip could not be asked for.
  new failed(S s, Planner planner, {super.key})
    : icon = Icons.cloud_off,
      text = '${s.failed}: ${planner.cause}',
      action = TextButton(
        onPressed: () => unawaited(planner.search()),
        child: Text(s.retry),
      );

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      spacing: 12,
      children: [
        Icon(icon, size: 40),
        Text(text, textAlign: TextAlign.center),
        ?action,
      ],
    ),
  );
}

/// Where and when the first ride leaves: an icon instead of "departs from".
class BoardingLine extends StatelessWidget {
  const new(this.text, {required this.color, super.key});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 4,
    children: [
      Icon(Icons.departure_board, size: 16, color: color),
      Flexible(
        child: Text(text, style: TextStyle(color: color)),
      ),
    ],
  );
}
