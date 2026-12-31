import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/looks.dart';

/// [time] is on the wall clock of the start; null means now.
class TimeChoice {
  const new({this.time, this.arriveBy = false});

  final DateTime? time;
  final bool arriveBy;
}

/// What a time stands for; [free] is none at all.
enum TimeKind { free, depart, arrive }

class TimeSheet extends StatefulWidget {
  const new({
    required this.initial,
    required this.now,
    this.kinds = TimeKind.values,
    this.free,
    this.likely,
    super.key,
  });

  final TimeChoice initial;
  final DateTime now;

  /// Where to start from when there is no time yet, if not from [now].
  final DateTime? likely;

  /// What can be chosen: [TimeKind.free] and one or two others.
  final List<TimeKind> kinds;

  /// What no time means, if not to leave now.
  final String? free;

  @override
  State<TimeSheet> createState() => _TimeSheetState();
}

class _TimeSheetState extends State<TimeSheet> {
  late TimeKind _kind = widget.initial.time == null
      ? TimeKind.free
      : widget.initial.arriveBy
      ? TimeKind.arrive
      : TimeKind.depart;
  late DateTime _time = widget.initial.time ?? widget.likely ?? widget.now;

  void _set(DateTime day, TimeOfDay clock) => setState(() {
    _time = DateTime(day.year, day.month, day.day, clock.hour, clock.minute);
    if (_kind == TimeKind.free) _kind = widget.kinds[1];
  });

  Future<void> _pickDate() async {
    final day = await showDatePicker(
      context: context,
      initialDate: _time,
      firstDate: widget.now.subtract(const Duration(days: 7)),
      lastDate: widget.now.add(const Duration(days: 365)),
    );
    if (day != null) _set(day, TimeOfDay.fromDateTime(_time));
  }

  Future<void> _pickClock() async {
    final clock = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_time),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (clock != null) _set(_time, clock);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    String two(int n) => n.toString().padLeft(2, '0');
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            SegmentedButton<TimeKind>(
              showSelectedIcon: false,
              segments: [
                for (final kind in widget.kinds)
                  ButtonSegment(
                    value: kind,
                    label: Text(switch (kind) {
                      TimeKind.free => widget.free ?? s.departNow,
                      TimeKind.depart => s.departAt,
                      TimeKind.arrive => s.arriveBy,
                    }),
                  ),
              ],
              selected: {_kind},
              onSelectionChanged: (v) => setState(() => _kind = v.single),
            ),
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_pickDate()),
                    icon: const Icon(Icons.calendar_today),
                    label: Text(s.day(_time)),
                  ),
                ),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(_pickClock()),
                    icon: const Icon(Icons.schedule),
                    label: Text('${two(_time.hour)}:${two(_time.minute)}'),
                  ),
                ),
              ],
            ),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                TimeChoice(
                  time: _kind == TimeKind.free ? null : _time,
                  arriveBy: _kind == TimeKind.arrive,
                ),
              ),
              child: Text(s.done),
            ),
          ],
        ),
      ),
    );
  }
}

class VehicleChoice {
  const new({required this.vehicles, required this.wheelchair});

  final Set<Vehicle> vehicles;
  final bool wheelchair;
}

class VehicleSheet extends StatefulWidget {
  const new({required this.initial, super.key});

  final VehicleChoice initial;

  @override
  State<VehicleSheet> createState() => _VehicleSheetState();
}

class _VehicleSheetState extends State<VehicleSheet> {
  late final Set<Vehicle> _on = {...widget.initial.vehicles};
  late bool _wheelchair = widget.initial.wheelchair;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Text(s.vehicles, style: Theme.of(context).textTheme.titleMedium),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final v in Vehicle.values)
                  FilterChip(
                    avatar: Icon(vehicleIcon(v)),
                    label: Text(s.vehicle(v)),
                    selected: _on.contains(v),
                    onSelected: (on) =>
                        setState(() => on ? _on.add(v) : _on.remove(v)),
                  ),
              ],
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(s.wheelchair),
              value: _wheelchair,
              onChanged: (v) => setState(() => _wheelchair = v!),
            ),
            FilledButton(
              // A trip needs something to ride.
              onPressed: _on.isEmpty
                  ? null
                  : () => Navigator.pop(
                      context,
                      VehicleChoice(vehicles: _on, wheelchair: _wheelchair),
                    ),
              child: Text(s.done),
            ),
          ],
        ),
      ),
    );
  }
}
