import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';

/// Says which two times of the journey cannot both be kept, and moves the one
/// the user picks.
Future<void> askClash(
  BuildContext context,
  Planner planner,
  Clash clash,
) async {
  final s = S.of(context);
  final plan = planner.plan!;
  final (:first, :second, :latest, :earliest) = clash;

  // A flag is being there by a time, a clock is leaving at it.
  IconData sign(Target target) => target.arrive ? Icons.flag : Icons.schedule;

  String words(
    String Function(String place, String clock) text,
    Target target, [
    DateTime? time,
  ]) {
    final stage = plan.journey.stages[target.stage];
    final trip = plan.trips[target.stage];
    final (place, zone) = target.arrive
        ? (stage.to, stage.endZone(trip) ?? planner.endZone)
        : (stage.from, stage.startZone(trip) ?? planner.startZone);
    return text(
      place.name,
      s.clock(time ?? target.time, zone, now: planner.now()),
    );
  }

  final moved = await showDialog<Journey>(
    context: context,
    builder: (context) {
      Widget choice(String text, Target target, DateTime time) =>
          OutlinedButton.icon(
            icon: Icon(sign(target)),
            onPressed: () =>
                Navigator.of(context)
                    .pop(plan.journey.withTarget(target, time)),
            label: Text(text, textAlign: TextAlign.center),
          );
      return AlertDialog(
        icon: const Icon(Icons.warning_amber),
        title: Text(s.clash),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            for (final target in [first, second])
              Row(
                spacing: 8,
                children: [
                  Icon(sign(target)),
                  Expanded(child: Text(words(s.target, target))),
                ],
              ),
            const Divider(),
            if (latest != null)
              choice(words(s.noLater, first, latest), first, latest),
            choice(words(s.noEarlier, second, earliest), second, earliest),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.leaveClash),
            ),
          ],
        ),
      );
    },
  );
  if (moved != null) await planner.changeJourney(moved);
}

/// Opens [askClash] by itself, once for each two times that clash.
class ClashWatch extends StatefulWidget {
  const new({
    required this.planner,
    required this.isInView,
    required this.child,
    super.key,
  });

  final Planner planner;

  /// Whether the page with the trip is the one that is looked at.
  final bool Function() isInView;
  final Widget child;

  @override
  State<ClashWatch> createState() => _ClashWatchState();
}

class _ClashWatchState extends State<ClashWatch> {
  Clash? _told;

  @override
  void initState() {
    super.initState();
    widget.planner.addListener(_look);
  }

  @override
  void dispose() {
    widget.planner.removeListener(_look);
    super.dispose();
  }

  void _look() {
    final clash = widget.planner.plan?.clash;
    // Under another page it would come out of nowhere; the panel has it too.
    if (clash == null || clash == _told || !widget.isInView()) return;
    _told = clash;
    unawaited(askClash(context, widget.planner, clash));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Stays in the panel as long as two times clash; a tap offers what can change.
class ClashTile extends StatelessWidget {
  const new(this.planner, this.clash, {super.key});

  final Planner planner;
  final Clash clash;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final color = Theme.of(context).colorScheme.error;
    return ListTile(
      leading: Icon(Icons.warning_amber, color: color),
      title: Text(s.clash, style: TextStyle(color: color)),
      trailing: Icon(Icons.chevron_right, color: color),
      onTap: () => unawaited(askClash(context, planner, clash)),
    );
  }
}
