import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/looks.dart';
import 'package:osm_transit_planner/ui/panel_parts.dart';

/// Everything that leaves from the stop where [leg] starts.
Future<void> showDepartureBoard(
  BuildContext context,
  Planner planner,
  Leg leg,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => _Board(
      name: leg.from.name,
      departures: planner.api.departures(leg.from, leg.start),
    ),
  );
}

class _Board extends StatelessWidget {
  const new({required this.name, required this.departures});

  final String name;
  final Future<List<Departure>> departures;

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            ListTile(
              title: Text(name, style: Theme.of(context).textTheme.titleLarge),
              subtitle: Text(s.departures),
              trailing: IconButton(
                tooltip: s.close,
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.pop(context),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: FutureBuilder(
                future: departures,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    return PanelMessage(
                      icon: Icons.cloud_off,
                      text: '${s.failed}: ${snapshot.error}',
                    );
                  }
                  final rows = snapshot.data;
                  if (rows == null) {
                    return const Center(child: AppProgress());
                  }
                  if (rows.isEmpty) return Center(child: Text(s.noDepartures));
                  return ListView(
                    children: [
                      for (final row in rows)
                        ListTile(
                          leading: Icon(vehicleIcon(row.line.vehicle)),
                          title: Row(
                            spacing: 8,
                            children: [
                              LineBadge(row.line),
                              Expanded(child: Text(row.line.headsign ?? '')),
                            ],
                          ),
                          subtitle: StatusText.departure(row),
                          trailing: Text(
                            s.clock(row.time, row.tz),
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
