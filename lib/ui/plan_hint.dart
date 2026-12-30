import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/strings.dart';

/// Beside the map of a wide window, as long as no trip is asked for.
class PlanHint extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      spacing: 8,
      children: [const AppDemoView(AppDemo.pin), Text(S.of(context).hint)],
    ),
  );
}
