import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/calendar_tile.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/option_sheets.dart';
import 'package:osm_transit_planner/ui/panel_parts.dart';

/// The stages of a trip that goes on in several ways, and when each happens.
class StagesPanel extends StatelessWidget {
  const new({required this.planner, this.controller, super.key});

  final Planner planner;
  final ScrollController? controller;

  Future<void> _addAll(BuildContext context, S s) async {
    final events = [
      for (final (i, stage) in planner.journey!.stages.indexed)
        _event(s, stage, planner.plan!.trips[i]!),
    ];
    if (await CalendarEvent.addAll(events) || !context.mounted) return;
    showError(context, s.noCalendarForAll);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final stages = planner.journey!.stages;
    final plan = planner.plan;
    final whole = plan?.missing == null ? plan?.whole : null;
    final late = plan?.late ?? Duration.zero;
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
                  s.stages,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              AddStageButton(planner),
            ],
          ),
        ),
        _Chips(planner),
        // Always there, so that nothing jumps when it starts or ends.
        SizedBox(
          height: 4,
          child: planner.loading ? const LinearProgressIndicator() : null,
        ),
        if (planner.failed) PanelMessage.failed(s, planner),
        if (plan?.offline ?? false) OfflineBanner(planner),
        if (late > Duration.zero)
          AppBanner(
            s.tooLate(late),
            tone: AppPillTone.danger,
            icon: Icons.running_with_errors,
          ),
        for (final i in Iterable<int>.generate(stages.length)) ...[
          if (i > 0) _Stay(planner, i - 1),
          _StageCard(planner, i),
        ],
        if (whole != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text(
              _span(s, planner, whole),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
        if (whole != null &&
            !kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: FilledButton.icon(
              onPressed: () => unawaited(_addAll(context, s)),
              icon: const Icon(Icons.event),
              label: Text(s.addAllToCalendar),
            ),
          ),
      ],
    );
  }
}

CalendarEvent _event(S s, Stage stage, Itinerary trip) =>
    CalendarEvent.trip(s, trip, stage.from, stage.to, mode: stage.mode);

/// `12:00 – 12:35 · 35 min`
String _span(S s, Planner planner, Itinerary trip, [Stage? stage]) {
  final now = planner.now();
  final (from, to) = stage == null
      ? (planner.startZone, planner.endZone)
      : (stage.startZone(trip), stage.endZone(trip));
  return '${s.clock(trip.start, from, now: now)} – '
      '${s.clock(trip.end, to, now: now)} · ${s.duration(trip.duration)}';
}

/// A button that opens a menu of [items].
class _Menu extends StatelessWidget {
  const new({required this.items, required this.button});

  final List<MenuItemButton> items;
  final Widget Function(VoidCallback toggle) button;

  @override
  Widget build(BuildContext context) => MenuAnchor(
    menuChildren: items,
    builder: (_, menu, _) =>
        button(() => menu.isOpen ? menu.close() : menu.open()),
  );
}

Widget? _tick({required bool chosen}) =>
    chosen ? const Icon(Icons.check) : null;

class _Chips extends StatelessWidget {
  const new(this.planner);

  final Planner planner;

  Journey get _journey => planner.journey!;

  String _start(S s) => switch (_journey.leave) {
    final time? =>
      '${s.departAt} ${s.clock(time, planner.startZone, now: planner.now())}',
    _ => _journey.arrive == null ? s.departNow : s.departLatest,
  };

  String _end(S s) => switch (_journey.arrive) {
    final time? =>
      '${s.arriveBy} ${s.clock(time, planner.endZone, now: planner.now())}',
    _ => s.arriveAnyTime,
  };

  Future<void> _pickStart(BuildContext context, S s) async {
    final arrive = _journey.arrive;
    final choice = await askTime(
      context,
      initial: TimeChoice(time: _journey.leave),
      now: planner.now(),
      zone: planner.startZone,
      kinds: const [TimeKind.free, TimeKind.depart],
      free: arrive == null ? s.departNow : s.departLatest,
    );
    if (choice == null) return;
    await planner.changeJourney(
      _journey.withTimes(leave: choice.time, arrive: arrive),
    );
  }

  Future<void> _pickEnd(BuildContext context, S s) async {
    final choice = await askTime(
      context,
      initial: TimeChoice(time: _journey.arrive, arriveBy: true),
      now: planner.now(),
      zone: planner.endZone,
      kinds: const [TimeKind.free, TimeKind.arrive],
      free: s.arriveAnyTime,
    );
    if (choice == null) return;
    await planner.changeJourney(
      _journey.withTimes(leave: _journey.leave, arrive: choice.time),
    );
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
            onPressed: () => unawaited(planner.refresh()),
          ),
          ActionChip(
            avatar: const Icon(Icons.schedule),
            label: Text(_start(s)),
            onPressed: () => unawaited(_pickStart(context, s)),
          ),
          ActionChip(
            avatar: const Icon(Icons.flag),
            label: Text(_end(s)),
            onPressed: () => unawaited(_pickEnd(context, s)),
          ),
          if (_journey.stages.any((s) => s.mode == TravelMode.transit))
            VehicleChip(planner),
        ],
      ),
    );
  }
}

class _StageCard extends StatelessWidget {
  const new(this.planner, this.index);

  final Planner planner;
  final int index;

  Journey get _journey => planner.journey!;
  Stage get _stage => _journey.stages[index];
  bool get _transit => _stage.mode == TravelMode.transit;

  Future<void> _split(BuildContext context, S s) async {
    final place = await askPlace(context, planner, s.stopOnTheWay);
    if (place == null) return;
    await planner.changeJourney(_journey.split(index, place));
  }

  void _change(Journey journey) => unawaited(planner.changeJourney(journey));

  String _times(S s, Itinerary trip) => [
    _span(s, planner, trip, _stage),
    if (!_transit)
      s.distance(trip.legs.fold(0, (sum, leg) => sum + (leg.distance ?? 0))),
  ].join(' · ');

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final scheme = Theme.of(context).colorScheme;
    final trip = planner.plan?.trips[index];
    final ride = trip?.rides.firstOrNull;
    return AppCard(
      onTap: trip == null
          ? null
          : _transit
          ? () => planner.openStageDetails(_stage, trip)
          : () => planner.focusOn(trip.points),
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      padding: const EdgeInsets.fromLTRB(16, 4, 4, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              _Menu(
                items: [
                  for (final mode in travelModes)
                    MenuItemButton(
                      leadingIcon: Icon(modeIcon(mode)),
                      trailingIcon: _tick(chosen: mode == _stage.mode),
                      onPressed: () => _change(_journey.withMode(index, mode)),
                      child: Text(s.mode(mode)),
                    ),
                ],
                button: (toggle) => ActionChip(
                  avatar: Icon(modeIcon(_stage.mode)),
                  label: Text(s.mode(_stage.mode)),
                  onPressed: toggle,
                ),
              ),
              const Spacer(),
              if (trip != null)
                IconButton(
                  tooltip: s.addToCalendar,
                  icon: const Icon(Icons.event),
                  onPressed: () => unawaited(
                    addToCalendar(context, _event(s, _stage, trip)),
                  ),
                ),
              _Menu(
                items: [
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.add_location_alt),
                    onPressed: () => unawaited(_split(context, s)),
                    child: Text(s.stopOnTheWay),
                  ),
                  MenuItemButton(
                    leadingIcon: const Icon(Icons.delete),
                    onPressed: () => _change(_journey.remove(index)),
                    child: Text(s.removeStage),
                  ),
                ],
                button: (toggle) => IconButton(
                  tooltip: s.more,
                  icon: const Icon(Icons.more_vert),
                  onPressed: toggle,
                ),
              ),
            ],
          ),
          Text(
            '${_stage.from.name} → ${_stage.to.name}',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (trip != null) Text(_times(s, trip)),
          if (trip != null && ride != null) ...[
            LineChain(trip),
            Text(
              s.departure(s.clock(ride.start, ride.from.tz), ride.from.name),
              style: TextStyle(color: scheme.onSurfaceVariant),
            ),
            StatusText.leg(ride),
          ],
          if (planner.plan?.missing == index)
            Text(
              _transit ? s.noTrips : s.noRoute,
              style: TextStyle(color: scheme.error),
            ),
        ],
      ),
    );
  }
}

/// How long to stay between stage [index] and the next one.
class _Stay extends StatelessWidget {
  const new(this.planner, this.index);

  static const _choices = [
    0,
    5,
    10,
    15,
    20,
    30,
    45,
    60,
    90,
    120,
    180,
    240,
    480,
  ];

  final Planner planner;
  final int index;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final journey = planner.journey!;
    final stay = journey.stages[index].stay;
    final trips = planner.plan?.trips;
    final (before, after) = (trips?[index], trips?[index + 1]);
    final spare = before == null || after == null
        ? Duration.zero
        : after.start.difference(before.end) - stay;
    String text(Duration d) => d == Duration.zero ? s.noStay : s.stay(d);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        spacing: 8,
        children: [
          _Menu(
            items: [
              for (final d in _choices.map((m) => Duration(minutes: m)))
                MenuItemButton(
                  trailingIcon: _tick(chosen: d == stay),
                  onPressed: () => unawaited(
                    planner.changeJourney(journey.withStay(index, d)),
                  ),
                  child: Text(text(d)),
                ),
            ],
            button: (toggle) => TextButton.icon(
              onPressed: toggle,
              icon: const Icon(Icons.hourglass_empty),
              label: Text(text(stay)),
            ),
          ),
          if (spare.inMinutes > 0)
            Expanded(
              child: Text(
                s.spare(spare),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
