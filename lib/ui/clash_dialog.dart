import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/journey.dart';
import 'package:osm_transit_planner/core/journey_plan.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/clash_bar.dart';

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

  (String, String?) where(Target target) {
    final stage = plan.journey.stages[target.stage];
    final trip = plan.trips[target.stage];
    return target.arrive
        ? (stage.to.name, stage.endZone(trip) ?? planner.endZone)
        : (stage.from.name, stage.startZone(trip) ?? planner.startZone);
  }

  String clock(Target target, DateTime time) =>
      s.clock(time, where(target).$2, now: planner.now());

  // The line of time under the two: what there is to do takes it from the
  // first time to [earliest], and by then the second is over.
  final start = first.time.isBefore(second.time) ? first.time : second.time;
  final all = earliest.difference(start).inSeconds;
  double at(DateTime time) => time.difference(start).inSeconds / all;

  final moved = await showDialog<Journey>(
    context: context,
    builder: (context) {
      final colors = Theme.of(context).colorScheme;
      // The place, its time as set, and the time it would get.
      Widget choice(Key key, Target target, DateTime time) =>
          OutlinedButton.icon(
            key: key,
            icon: Icon(sign(target)),
            onPressed: () =>
                Navigator.of(context)
                    .pop(plan.journey.withTarget(target, time)),
            label: Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(where(target).$1),
                Text(
                  clock(target, target.time),
                  style: const TextStyle(
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
                const Icon(Icons.arrow_forward, size: 16),
                Text(
                  clock(target, time),
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ],
            ),
          );
      Widget set(Target target) => Row(
        spacing: 8,
        children: [
          Icon(sign(target)),
          Expanded(
            child: Text(s.target(where(target).$1, clock(target, target.time))),
          ),
        ],
      );
      return AlertDialog(
        icon: const Icon(Icons.warning_amber),
        title: Text(s.clash),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            set(first),
            ClashBar(
              from: at(first.time),
              to: 1,
              length: s.duration(earliest.difference(first.time)),
              icon: Icons.directions,
              color: colors.primary,
            ),
            set(second),
            ClashBar(
              from: at(second.time),
              to: 1,
              length: '+${s.duration(earliest.difference(second.time))}',
              icon: Icons.warning_amber,
              color: colors.error,
            ),
            const Divider(),
            if (latest != null) choice(const Key('noLater'), first, latest),
            choice(const Key('noEarlier'), second, earliest),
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
