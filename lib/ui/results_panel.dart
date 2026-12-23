import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/calendar_tile.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/option_sheets.dart';

/// Travel mode tabs, the time and vehicle chips, and the trips found.
class ResultsPanel extends StatelessWidget {
  const new({required this.planner, this.controller, super.key});

  final Planner planner;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final transit = planner.mode == TravelMode.transit;
    return ListView(
      controller: controller,
      padding: EdgeInsets.only(
        bottom: 24 + MediaQuery.paddingOf(context).bottom,
      ),
      children: [
        if (controller != null) const SheetHandle(),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Text(
            s.mode(planner.mode),
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        _ModeTabs(planner),
        const Divider(height: 1),
        if (transit) ...[
          _Chips(planner),
          ..._transit(context, s),
        ] else
          _DirectCard(planner),
      ],
    );
  }

  List<Widget> _transit(BuildContext context, S s) {
    final options = planner.options;
    return [
      if (planner.offline && planner.canPage)
        ListTile(
          leading: const Icon(Icons.cloud_off),
          title: Text(siteApp ? s.siteTrips : s.offlineTrips),
          trailing: IconButton(
            tooltip: s.retry,
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(planner.search()),
          ),
        ),
      if (planner.canPage && !planner.loading)
        TextButton.icon(
          onPressed: () => unawaited(planner.loadEarlier()),
          icon: const Icon(Icons.expand_less),
          label: Text(s.earlier),
        ),
      for (final option in options) ...[
        _TripCard(planner: planner, option: option),
        const Divider(height: 1, indent: 20, endIndent: 20),
      ],
      if (planner.loading)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (planner.failed)
        _Message(
          icon: Icons.cloud_off,
          text: s.failed,
          action: TextButton(
            onPressed: () => unawaited(planner.search()),
            child: Text(s.retry),
          ),
        )
      else if (options.isEmpty)
        _Message(icon: Icons.search_off, text: s.noTrips)
      else
        TextButton.icon(
          onPressed: () => unawaited(planner.loadLater()),
          icon: const Icon(Icons.expand_more),
          label: Text(s.later),
        ),
    ];
  }
}

class SheetHandle extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      width: 40,
      height: 4,
      margin: const EdgeInsets.only(top: 10, bottom: 6),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.outlineVariant,
        borderRadius: BorderRadius.circular(2),
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const new({required this.icon, required this.text, this.action});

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

class _ModeTabs extends StatelessWidget {
  const new(this.planner);

  final Planner planner;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        // The page has no streets to drive or ride along.
        for (final mode
            in siteApp
                ? const [TravelMode.transit, TravelMode.walk]
                : TravelMode.values)
          Expanded(
            child: Semantics(
              label: s.mode(mode),
              selected: mode == planner.mode,
              button: true,
              child: InkWell(
                onTap: () => planner.setMode(mode),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        width: 3,
                        color: mode == planner.mode
                            ? colors.primary
                            : Colors.transparent,
                      ),
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        modeIcon(mode),
                        color: mode == planner.mode ? colors.primary : null,
                      ),
                      Text(
                        switch (planner.durationOf(mode)) {
                          null => '–',
                          final d => s.duration(d),
                        },
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// When to set off or to be there.
class _TimeChip extends StatelessWidget {
  const new(this.planner);

  final Planner planner;

  String _timeText(S s) {
    final time = planner.time;
    if (time == null) return s.departNow;
    final clock = s.clock(time, planner.startZone, now: planner.now());
    return '${planner.arriveBy ? s.arriveBy : s.departAt} $clock';
  }

  Future<void> _pickTime(BuildContext context) async {
    final zone = planner.startZone;
    final choice = await showModalBottomSheet<TimeChoice>(
      context: context,
      builder: (_) => TimeSheet(
        initial: TimeChoice(
          time: planner.time == null ? null : wallClock(planner.time!, zone),
          arriveBy: planner.arriveBy,
        ),
        now: wallClock(planner.now(), zone),
      ),
    );
    if (choice == null) return;
    await planner.setTime(
      choice.time == null ? null : instantOf(choice.time!, zone),
      arrive: choice.arriveBy,
    );
  }

  @override
  Widget build(BuildContext context) => ActionChip(
    avatar: const Icon(Icons.schedule),
    label: Text(_timeText(S.of(context))),
    onPressed: () => unawaited(_pickTime(context)),
  );
}

class _Chips extends StatelessWidget {
  const new(this.planner);

  final Planner planner;

  String _vehicleText(S s) {
    final on = planner.vehicles;
    if (on.length == Vehicle.values.length) return s.allVehicles;
    final first = s.vehicle(Vehicle.values.firstWhere(on.contains));
    return on.length == 1 ? first : '$first +${on.length - 1}';
  }

  Future<void> _pickVehicles(BuildContext context) async {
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
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 8,
        children: [
          IconButton(
            tooltip: s.refresh,
            icon: const Icon(Icons.refresh),
            onPressed: () => unawaited(planner.search()),
          ),
          _TimeChip(planner),
          ActionChip(
            avatar: Icon(
              planner.wheelchair ? Icons.accessible : Icons.directions_transit,
            ),
            label: Text(_vehicleText(s)),
            onPressed: () => unawaited(_pickVehicles(context)),
          ),
          PopupMenuButton<TripOrder>(
            tooltip: s.sortBy,
            initialValue: planner.order,
            onSelected: planner.setOrder,
            itemBuilder: (_) => [
              for (final order in TripOrder.values)
                PopupMenuItem(value: order, child: Text(s.order(order))),
            ],
            child: Chip(
              avatar: const Icon(Icons.sort),
              label: Text(s.order(planner.order)),
            ),
          ),
        ],
      ),
    );
  }
}

class _TripCard extends StatelessWidget {
  const new({required this.planner, required this.option});

  final Planner planner;
  final TripOption option;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final trip = option.best;
    final now = planner.now();
    final first = trip.rides.firstOrNull;
    final soft = Theme.of(context).colorScheme.onSurfaceVariant;
    final later = option.trips
        .skip(1)
        .take(3)
        .map((t) => s.clock(t.rides.first.start, t.rides.first.from.tz));
    return InkWell(
      onTap: () => planner.openDetails(option),
      child: Container(
        color: option.best.signature == planner.selected?.best.signature
            ? Theme.of(context).colorScheme.primary.withValues(alpha: 0.06)
            : null,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 6,
          children: [
            Text(
              s.duration(trip.duration),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(
              '${s.clock(trip.start, planner.startZone, now: now)} – '
              '${s.clock(trip.end, planner.endZone, now: now)}',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            LineChain(trip),
            if (first != null) ...[
              Text(
                s.departure(
                  s.clock(first.start, first.from.tz),
                  first.from.name,
                ),
                style: TextStyle(color: soft),
              ),
              StatusText.leg(
                trip.rides.firstWhere((l) => l.cancelled, orElse: () => first),
              ),
            ],
            if (later.isNotEmpty)
              Text(s.also(later.join(', ')), style: TextStyle(color: soft)),
          ],
        ),
      ),
    );
  }
}

class _DirectCard extends StatelessWidget {
  const new(this.planner);

  final Planner planner;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final trip = planner.directTrip;
    if (trip == null) {
      return _Message(icon: Icons.wrong_location, text: s.noRoute);
    }
    final meters = trip.legs.fold<double>(0, (m, l) => m + (l.distance ?? 0));
    final now = planner.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: _TimeChip(planner),
        ),
        ListTile(
          leading: Icon(modeIcon(planner.mode)),
          title: Text(s.duration(trip.duration)),
          subtitle: Text(
            '${s.clock(trip.start, planner.startZone, now: now)} – '
            '${s.clock(trip.end, planner.endZone, now: now)}'
            ' · ${s.distance(meters)}',
          ),
          onTap: () => planner.focusOn(trip.points),
        ),
        CalendarTile(planner: planner, trip: trip),
      ],
    );
  }
}
