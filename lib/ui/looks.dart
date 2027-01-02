import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place_type.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';

const hereColor = Color(0xff1a73e8);
const lateColor = Color(0xffc5221f);
const walkColor = Color(0xff1967d2);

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

IconData placeTypeIcon(PlaceType? type) => switch (type) {
  PlaceType.restaurant => Icons.restaurant,
  PlaceType.fastFood => Icons.fastfood,
  PlaceType.cafe => Icons.local_cafe,
  PlaceType.bar => Icons.local_bar,
  PlaceType.groceries => Icons.local_grocery_store,
  PlaceType.bakery => Icons.bakery_dining,
  PlaceType.pharmacy => Icons.local_pharmacy,
  PlaceType.doctor => Icons.local_hospital,
  PlaceType.atm => Icons.local_atm,
  PlaceType.bank => Icons.account_balance,
  PlaceType.parcelLocker => Icons.inventory_2,
  PlaceType.postOffice => Icons.local_post_office,
  PlaceType.toilets => Icons.wc,
  PlaceType.fuel => Icons.local_gas_station,
  PlaceType.parking => Icons.local_parking,
  PlaceType.hotel => Icons.hotel,
  PlaceType.sights => Icons.museum,
  PlaceType.cinema => Icons.theaters,
  PlaceType.mall => Icons.local_mall,
  PlaceType.gym => Icons.fitness_center,
  PlaceType.hairdresser => Icons.content_cut,
  PlaceType.park => Icons.park,
  null => Icons.place,
};

IconData streetIcon(String apiMode) =>
    modeIcon(TravelMode.values.firstWhere((m) => m.apiMode == apiMode));

Color lineColor(Line line) => Color(line.paint);

Color legColor(Leg leg) => switch (leg.line) {
  null => walkColor,
  final line => lineColor(line),
};

/// Line number on its colour, as on the vehicle.
class LineBadge extends StatelessWidget {
  const new(this.line, {super.key});

  final Line line;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 200),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        AppDot(color: lineColor(line)),
        Flexible(child: Text(line.label)),
      ],
    ),
  );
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
    final (text, tone) = cancelled
        ? (s.cancelled, AppTone.danger)
        : !realTime
        ? (s.scheduled, AppTone.neutral)
        : minutes == 0
        ? (s.onTime, AppTone.success)
        : (s.delay(minutes), minutes > 0 ? AppTone.danger : AppTone.success);
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        AppDot(tone: tone),
        Flexible(child: Text(text)),
      ],
    );
  }
}
