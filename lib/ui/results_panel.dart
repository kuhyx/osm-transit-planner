import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/calendar_tile.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/option_sheets.dart';
import 'package:osm_transit_planner/ui/panel_parts.dart';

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
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  s.mode(planner.mode),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              AddStageButton(planner),
            ],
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
      if (planner.offline && planner.canPage) OfflineBanner(planner),
      if (planner.canPage) StandInBanner(planner),
      if (planner.canPage && !planner.loading)
        TextButton.icon(
          onPressed: () => unawaited(planner.loadEarlier()),
          icon: const Icon(Icons.expand_less),
          label: Text(s.earlier),
        ),
      for (final option in options) _TripCard(planner: planner, option: option),
      if (planner.loading)
        const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        )
      else if (planner.failed)
        PanelMessage.failed(s, planner)
      else if (options.isEmpty)
        PanelMessage(icon: Icons.search_off, text: s.noTrips)
      else
        TextButton.icon(
          onPressed: () => unawaited(planner.loadLater()),
          icon: const Icon(Icons.expand_more),
          label: Text(s.later),
        ),
    ];
  }
}

class _ModeTabs extends StatelessWidget {
  const new(this.planner);

  final Planner planner;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: SegmentedButton<TravelMode>(
        expandedInsets: EdgeInsets.zero,
        showSelectedIcon: false,
        selected: {planner.mode},
        onSelectionChanged: (modes) => planner.setMode(modes.single),
        segments: [
          for (final mode in travelModes)
            ButtonSegment(
              value: mode,
              label: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(modeIcon(mode), semanticLabel: s.mode(mode)),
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
        ],
      ),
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
    final choice = await askTime(
      context,
      initial: TimeChoice(time: planner.time, arriveBy: planner.arriveBy),
      now: planner.now(),
      zone: planner.startZone,
    );
    if (choice == null) return;
    await planner.setTime(choice.time, arrive: choice.arriveBy);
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

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        spacing: 8,
        children: [
          AppTip(
            word: s.refresh,
            demo: AppDemo.sync,
            child: IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => unawaited(planner.search()),
            ),
          ),
          _TimeChip(planner),
          VehicleChip(planner),
          MenuAnchor(
            menuChildren: [
              for (final order in TripOrder.values)
                MenuItemButton(
                  trailingIcon: order == planner.order
                      ? const Icon(Icons.check)
                      : null,
                  onPressed: () => planner.setOrder(order),
                  child: Text(s.order(order)),
                ),
            ],
            builder: (_, menu, _) => ActionChip(
              tooltip: s.sortBy,
              avatar: const Icon(Icons.sort),
              label: Text(s.order(planner.order)),
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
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
    return AppCard(
      onTap: () => planner.openDetails(option),
      selected: option.best.signature == planner.selected?.best.signature,
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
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
            BoardingLine(
              s.departure(s.clock(first.start, first.from.tz), first.from.name),
              color: soft,
            ),
            StatusText.leg(
              trip.rides.firstWhere((l) => l.cancelled, orElse: () => first),
            ),
          ],
          if (later.isNotEmpty)
            Text(s.also(later.join(', ')), style: TextStyle(color: soft)),
        ],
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
      return PanelMessage(icon: Icons.wrong_location, text: s.noRoute);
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
        if (hasCalendar) CalendarTile(planner: planner, trip: trip),
      ],
    );
  }
}
