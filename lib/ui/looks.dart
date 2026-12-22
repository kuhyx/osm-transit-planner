import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';

const onTimeColor = Color(0xff188038);
const hereColor = Color(0xff1a73e8);
const lateColor = Color(0xffc5221f);
const walkColor = Color(0xff4285f4);

IconData vehicleIcon(Vehicle v) => switch (v) {
  Vehicle.train => Icons.train,
  Vehicle.subway => Icons.subway,
  Vehicle.tram => Icons.tram,
  Vehicle.bus => Icons.directions_bus,
  Vehicle.coach => Icons.airport_shuttle,
  Vehicle.ferry => Icons.directions_boat,
  Vehicle.plane => Icons.flight,
};

IconData modeIcon(TravelMode m) => switch (m) {
  TravelMode.car => Icons.directions_car,
  TravelMode.transit => Icons.directions_transit,
  TravelMode.walk => Icons.directions_walk,
  TravelMode.bike => Icons.directions_bike,
};

IconData streetIcon(String apiMode) =>
    modeIcon(TravelMode.values.firstWhere((m) => m.apiMode == apiMode));

Color lineColor(Line line) => Color(line.color ?? vehicleColor(line.vehicle));

int vehicleColor(Vehicle v) => switch (v) {
  Vehicle.train => 0xff1a4f9c,
  Vehicle.subway => 0xff0b57d0,
  Vehicle.tram => 0xff8b0000,
  Vehicle.bus => 0xff7b1fa2,
  Vehicle.coach => 0xff2e7d32,
  Vehicle.ferry => 0xff00838f,
  Vehicle.plane => 0xff455a64,
};

Color legColor(Leg leg) => switch (leg.line) {
  null => walkColor,
  final line => lineColor(line),
};

/// Line number on its colour, as on the vehicle.
class LineBadge extends StatelessWidget {
  const new(this.line, {super.key});

  final Line line;

  @override
  Widget build(BuildContext context) {
    final background = lineColor(line);
    // Feeds sometimes give an unreadable text colour, so it is not trusted.
    final dark =
        ThemeData.estimateBrightnessForColor(background) == Brightness.dark;
    return Container(
      constraints: const BoxConstraints(maxWidth: 200),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        line.label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: dark ? Colors.white : Colors.black,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

/// The vehicles of a trip in order: `tram 10 > tram 19 > walk 8`.
class LineChain extends StatelessWidget {
  const new(this.trip, {super.key});

  static const _shortWalk = Duration(minutes: 5);

  final Itinerary trip;

  @override
  Widget build(BuildContext context) {
    final legs = trip.legs
        .where((l) => l.line != null || l.duration >= _shortWalk)
        .toList();
    return Wrap(
      spacing: 4,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final (i, leg) in legs.indexed)
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 4,
            children: [
              if (i > 0) const Icon(Icons.chevron_right, size: 18),
              if (leg.line case final line?) ...[
                Icon(vehicleIcon(line.vehicle), size: 22),
                LineBadge(line),
              ] else ...[
                Icon(streetIcon(leg.mode), size: 22),
                Text('${leg.duration.inMinutes}'),
              ],
            ],
          ),
      ],
    );
  }
}

/// Whether a vehicle is on time, late, cancelled, or only known by timetable.
class StatusText extends StatelessWidget {
  const new({
    required this.realTime,
    required this.cancelled,
    required this.delay,
    super.key,
  });

  new leg(Leg leg, {super.key})
    : realTime = leg.realTime,
      cancelled = leg.cancelled || leg.from.cancelled || leg.to.cancelled,
      delay = leg.start.difference(leg.scheduledStart ?? leg.start);

  new departure(Departure d, {super.key})
    : realTime = d.realTime,
      cancelled = d.cancelled,
      delay = d.time.difference(d.scheduled);

  final bool realTime;
  final bool cancelled;
  final Duration delay;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final minutes = delay.inMinutes;
    final (text, color) = cancelled
        ? (s.cancelled, lateColor)
        : !realTime
        ? (s.scheduled, Theme.of(context).colorScheme.onSurfaceVariant)
        : minutes == 0
        ? (s.onTime, onTimeColor)
        : (s.delay(minutes), minutes > 0 ? lateColor : onTimeColor);
    return Text(
      text,
      style: TextStyle(color: color, fontWeight: FontWeight.w500),
    );
  }
}
