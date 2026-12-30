import 'dart:async';

import 'package:calendar_handoff/calendar_handoff.dart';
import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/calendar_tile.dart';
import 'package:osm_transit_planner/ui/clash_dialog.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/option_sheets.dart';
import 'package:osm_transit_planner/ui/panel_parts.dart';
import 'package:osm_transit_planner/ui/save_trip.dart';

/// The stages of a trip that goes on in several ways, and when each happens.
class StagesPanel extends StatelessWidget {
  const new({required this.planner, this.controller, super.key});

  final Planner planner;
  final ScrollController? controller;

  Future<void> _addAll(BuildContext context, S s) async {
    await openCalendar(context, [
      for (final (i, stage) in planner.journey!.stages.indexed)
        _event(s, stage, planner.plan!.trips[i]!),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final stages = planner.journey!.stages;
    final plan = planner.plan;
    final whole = plan != null && plan.missing.isEmpty ? plan.whole : null;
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
                // On one line, however narrow the phone is.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    s.stages,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
              ),
              AddStageButton(planner),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
          child: Row(
            spacing: 8,
            children: [
              AppTip(
                word: s.refresh,
                demo: AppDemo.sync,
                child: IconButton(
                  icon: const Icon(Icons.refresh),
                  onPressed: () => unawaited(planner.refresh()),
                ),
              ),
              SaveTripChip(planner),
              if (stages.any((stage) => stage.mode == TravelMode.transit))
                VehicleChip(planner),
            ],
          ),
        ),
        // Always there, so that nothing jumps when it starts or ends.
        SizedBox(
          height: 4,
          child: planner.loading ? const LinearProgressIndicator() : null,
        ),
        if (planner.failed) PanelMessage.failed(s, planner),
        if (plan?.offline ?? false) OfflineBanner(planner),
        if (plan?.clash case final clash?) ClashTile(planner, clash),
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
        if (whole != null && hasCalendar)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: FilledButton.icon(
              onPressed: () => unawaited(_addAll(context, s)),
              icon: const Icon(Icons.event),
              label: Text('${s.addAllToCalendar} (${stages.length})'),
            ),
          ),
      ],
    );
  }
}

CalendarEvent _event(S s, Stage stage, Itinerary trip) =>
    tripEvent(s, trip, stage.from, stage.to, mode: stage.mode);

/// `12:00 – 12:35 · 35 min`
String _span(S s, Planner planner, Itinerary trip, [Stage? stage]) {
  final now = planner.now();
  final from = stage?.startZone(trip) ?? planner.startZone;
  final to = stage?.endZone(trip) ?? planner.endZone;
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

/// When to leave the start of stage [index] and when to be at its end.
class _Times extends StatelessWidget {
  const new(this.planner, this.index);

  final Planner planner;
  final int index;

  Journey get _journey => planner.journey!;
  Stage get _stage => _journey.stages[index];
  Itinerary? get _trip => planner.plan?.trips[index];

  String? get _startZone => _stage.startZone(_trip) ?? planner.startZone;
  String? get _endZone => _stage.endZone(_trip) ?? planner.endZone;

  Future<void> _pickLeave(BuildContext context, S s) async {
    final choice = await askTime(
      context,
      initial: TimeChoice(time: _stage.leave),
      now: planner.now(),
      zone: _startZone,
      kinds: const [TimeKind.free, TimeKind.depart],
      free: s.anyTime,
      likely: _trip?.start,
    );
    if (choice == null) return;
    await planner.changeJourney(
      _journey.withTimes(index, leave: choice.time, arrive: _stage.arrive),
    );
  }

  Future<void> _pickArrive(BuildContext context, S s) async {
    final choice = await askTime(
      context,
      initial: TimeChoice(time: _stage.arrive, arriveBy: true),
      now: planner.now(),
      zone: _endZone,
      kinds: const [TimeKind.free, TimeKind.arrive],
      free: s.anyTime,
      likely: _trip?.end,
    );
    if (choice == null) return;
    await planner.changeJourney(
      _journey.withTimes(index, leave: _stage.leave, arrive: choice.time),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    String text(String label, DateTime? time, String? zone) => time == null
        ? '$label…'
        : '$label ${s.clock(time, zone, now: planner.now())}';
    return Wrap(
      spacing: 8,
      children: [
        ActionChip(
          avatar: const Icon(Icons.schedule),
          label: Text(text(s.departAt, _stage.leave, _startZone)),
          onPressed: () => unawaited(_pickLeave(context, s)),
        ),
        ActionChip(
          avatar: const Icon(Icons.flag),
          label: Text(text(s.arriveBy, _stage.arrive, _endZone)),
          onPressed: () => unawaited(_pickArrive(context, s)),
        ),
      ],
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
    final plan = planner.plan;
    final trip = plan?.trips[index];
    final ride = trip?.rides.firstOrNull;
    final heldUp = plan?.heldUp(index) ?? Duration.zero;
    final late = plan?.late(index) ?? Duration.zero;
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
              if (trip != null && hasCalendar)
                AppTip(
                  word: s.addToCalendar,
                  demo: AppDemo.add,
                  child: IconButton(
                    icon: const Icon(Icons.event),
                    onPressed: () => unawaited(
                      openCalendar(context, [_event(s, _stage, trip)]),
                    ),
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
                button: (toggle) => AppTip(
                  word: s.more,
                  demo: AppDemo.open,
                  child: IconButton(
                    icon: const Icon(Icons.more_vert),
                    onPressed: toggle,
                  ),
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
            BoardingLine(
              s.departure(s.clock(ride.start, ride.from.tz), ride.from.name),
              color: scheme.onSurfaceVariant,
            ),
            StatusText.leg(ride),
          ],
          for (final problem in [
            if (heldUp.inMinutes > 0) s.heldUp(heldUp),
            if (late.inMinutes > 0) s.tooLate(late),
            if (plan?.missing.contains(index) ?? false)
              if (_transit) s.noTrips else s.noRoute,
          ])
            Row(
              spacing: 6,
              children: [
                Icon(Icons.warning_amber, size: 18, color: scheme.error),
                Expanded(
                  child: Text(problem, style: TextStyle(color: scheme.error)),
                ),
              ],
            ),
          _Times(planner, index),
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
