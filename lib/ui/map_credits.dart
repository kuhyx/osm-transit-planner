import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/links.dart';

/// The credits OSM and Transitous require to be visible.
class MapCredits extends StatelessWidget {
  const new(this.site, {super.key});

  final SiteData? site;

  Widget _link(BuildContext context, String text, String url) => AppTap(
    onTap: () => unawaited(openPage(context, Uri.parse(url))),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      child: Align(
        widthFactor: 1,
        heightFactor: 1,
        child: Text(text, style: Theme.of(context).textTheme.labelSmall),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => AppCard(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    child: Wrap(
      spacing: 8,
      children: [
        _link(
          context,
          '© OpenStreetMap',
          'https://www.openstreetmap.org/copyright',
        ),
        if (site case final site?)
          ValueListenableBuilder(
            valueListenable: site.date,
            builder: (context, date, _) => _link(
              context,
              S.of(context).siteSources(date),
              'https://mkuran.pl/gtfs/',
            ),
          )
        else
          _link(
            context,
            '${S.of(context).timetables}: Transitous',
            'https://transitous.org/sources/',
          ),
      ],
    ),
  );
}
