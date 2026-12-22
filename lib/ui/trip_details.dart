import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/departure_board.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/results_panel.dart';

/// One trip step by step, from door to door.
class TripDetails extends StatelessWidget {
  const new({required this.planner, this.controller, super.key});

  final Planner planner;
  final ScrollController? controller;

  String _asText(S s, Itinerary trip) {
    final start = s.clock(trip.start, planner.from!.tz, now: planner.now());
    final end = s.clock(trip.end, planner.to!.tz, now: planner.now());
    String ride(Leg leg, Line line) {
      final on = '${s.clock(leg.start, leg.from.tz)} ${leg.from.name}';
      final off = '${s.clock(leg.end, leg.to.tz)} ${leg.to.name}';
      return '$on – ${s.vehicle(line.vehicle)} ${line.label} – $off';
    }

    return [
      '${planner.from!.name} → ${planner.to!.name}',
      '$start – $end (${s.duration(trip.duration)})',
      for (final leg in trip.rides) ride(leg, leg.line!),
    ].join('\n');
  }

  Future<void> _copy(BuildContext context, S s, Itinerary trip) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: _asText(s, trip)));
    messenger.showSnackBar(SnackBar(content: Text(s.copied)));
  }

  Future<void> _addToCalendar(BuildContext context, S s, Itinerary trip) async {
    final messenger = ScaffoldMessenger.of(context);
    final event = CalendarEvent.trip(s, trip, planner.from!, planner.to!);
    if (await event.add()) return;
    messenger.showSnackBar(SnackBar(content: Text(s.noCalendar)));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final trip = planner.details!;
    final others = planner.selected!.trips.where((t) => t != trip);
    return ListView(
      controller: controller,
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (controller != null) const SheetHandle(),
        Row(
          children: [
            IconButton(
              tooltip: s.back,
              icon: const Icon(Icons.arrow_back),
              onPressed: planner.closeDetails,
            ),
            Expanded(child: LineChain(trip)),
            IconButton(
              tooltip: s.copy,
              icon: const Icon(Icons.copy),
              onPressed: () => unawaited(_copy(context, s, trip)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
          child: Text(
            s.duration(trip.duration),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (others.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Wrap(
              spacing: 8,
              children: [
                for (final other in others)
                  ActionChip(
                    label: Text(s.clock(other.start, planner.from!.tz)),
                    onPressed: () =>
                        planner.openDetails(planner.selected!, other),
                  ),
              ],
            ),
          ),
        const Divider(),
        _EndRow(
          icon: Icons.trip_origin,
          name: planner.from!.name,
          clock: s.clock(trip.start, planner.from!.tz, now: planner.now()),
        ),
        for (final (i, leg) in trip.legs.indexed)
          if (leg.line == null)
            _StreetLeg(
              leg: leg,
              transfer: i > 0 && i < trip.legs.length - 1,
              onTap: () => planner.focusOn(leg.points),
            )
          else
            _Ride(
              key: ValueKey((leg.from.name, leg.start)),
              leg: leg,
              planner: planner,
            ),
        _EndRow(
          icon: Icons.place,
          name: planner.to!.name,
          clock: s.clock(trip.end, planner.to!.tz, now: planner.now()),
        ),
        const Divider(),
        ListTile(
          leading: const Icon(Icons.event),
          title: Text(s.addToCalendar),
          onTap: () => unawaited(_addToCalendar(context, s, trip)),
        ),
      ],
    );
  }
}

/// A row with something in the left rail, under or over the line drawn there.
class _RailRow extends StatelessWidget {
  const new({required this.rail, required this.child});

  final Widget rail;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 0, 20, 0),
    child: Row(
      children: [
        SizedBox(width: 48, child: Center(child: rail)),
        Expanded(child: child),
      ],
    ),
  );
}

class _EndRow extends StatelessWidget {
  const new({required this.icon, required this.name, required this.clock});

  final IconData icon;
  final String name;
  final String clock;

  @override
  Widget build(BuildContext context) => _RailRow(
    rail: Icon(icon),
    child: _NameAndClock(name: name, clock: clock),
  );
}

class _NameAndClock extends StatelessWidget {
  const new({required this.name, required this.clock});

  final String name;
  final String clock;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            name,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
        ),
        Text(clock, style: const TextStyle(fontWeight: FontWeight.w600)),
      ],
    ),
  );
}

class _StreetLeg extends StatelessWidget {
  const new({required this.leg, required this.transfer, required this.onTap});

  final Leg leg;
  final bool transfer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final distance = leg.distance;
    final way = [
      '${s.street(leg.mode)} ${s.duration(leg.duration)}',
      if (distance != null) '(${s.distance(distance)})',
    ].join(' ');
    return InkWell(
      onTap: onTap,
      child: _RailRow(
        rail: Icon(
          transfer ? Icons.transfer_within_a_station : streetIcon(leg.mode),
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(
            border: Border.symmetric(
              horizontal: BorderSide(color: Theme.of(context).dividerColor),
            ),
          ),
          child: Text(transfer ? '${s.transfer} · $way' : way),
        ),
      ),
    );
  }
}

class _Ride extends StatefulWidget {
  const new({required this.leg, required this.planner, super.key});

  final Leg leg;
  final Planner planner;

  @override
  State<_Ride> createState() => _RideState();
}

class _RideState extends State<_Ride> {
  bool _open = false;
  late final Future<List<Departure>> _next = _loadNext();

  Leg get _leg => widget.leg;
  Line get _line => _leg.line!;

  /// The next vehicles of the same line in the same direction.
  Future<List<Departure>> _loadNext() async {
    final stopId = _leg.from.stopId;
    if (stopId == null) return const [];
    try {
      final all = await widget.planner.api.departures(stopId, _leg.start);
      return all
          .where(
            (d) =>
                d.time.isAfter(_leg.start) &&
                d.line.routeId == _line.routeId &&
                d.line.headsign == _line.headsign &&
                !d.cancelled,
          )
          .take(3)
          .toList();
    } on ApiException {
      return const [];
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final color = lineColor(_line);
    final soft = Theme.of(context).colorScheme.onSurfaceVariant;
    return Stack(
      children: [
        Positioned(
          left: 24,
          top: 12,
          bottom: 12,
          width: 16,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(8),
            ),
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _RailRow(
              rail: CircleAvatar(
                radius: 15,
                backgroundColor: Colors.white,
                child: Icon(
                  vehicleIcon(_line.vehicle),
                  size: 20,
                  color: Colors.black87,
                ),
              ),
              child: InkWell(
                onTap: () => unawaited(
                  showDepartureBoard(context, widget.planner, _leg),
                ),
                child: _NameAndClock(
                  name: _leg.from.name,
                  clock: s.clock(_leg.start, _leg.from.tz),
                ),
              ),
            ),
            _RailRow(
              rail: const SizedBox(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      LineBadge(_line),
                      if (_line.headsign case final headsign?) Text(headsign),
                    ],
                  ),
                  if (_leg.from.track case final track?)
                    Text(s.platform(track)),
                  StatusText.leg(_leg),
                  if (_line.agency case final agency?)
                    Text(agency, style: TextStyle(color: soft)),
                  for (final alert in _leg.alerts)
                    Text('⚠ $alert', style: const TextStyle(color: lateColor)),
                  FutureBuilder(
                    future: _next,
                    builder: (context, snapshot) {
                      final next = snapshot.data ?? const [];
                      if (next.isEmpty) return const SizedBox();
                      final clocks = next.map((d) => s.clock(d.time, d.tz));
                      return Text(s.also(clocks.join(', ')));
                    },
                  ),
                  InkWell(
                    onTap: () => setState(() => _open = !_open),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        spacing: 8,
                        children: [
                          Icon(_open ? Icons.expand_less : Icons.expand_more),
                          Flexible(
                            child: Text(
                              '${s.stops(_leg.stops.length + 1)} '
                              '(${s.duration(_leg.duration)})',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (_open)
              for (final stop in _leg.stops)
                _RailRow(
                  rail: const CircleAvatar(
                    radius: 4,
                    backgroundColor: Colors.white,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(stop.name, style: TextStyle(color: soft)),
                        ),
                        if (stop.departure ?? stop.arrival case final time?)
                          Text(s.clock(time, stop.tz)),
                      ],
                    ),
                  ),
                ),
            _RailRow(
              rail: const CircleAvatar(
                radius: 6,
                backgroundColor: Colors.white,
              ),
              child: _NameAndClock(
                name: _leg.to.name,
                clock: s.clock(_leg.end, _leg.to.tz),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
