import 'package:design_system/design_system.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/handed_trip.dart';
import 'package:osm_transit_planner/ui/home_page.dart';

class TransitApp extends StatelessWidget {
  const new({
    required this.planner,
    this.downloads,
    this.inbox,
    this.tileClient,
    this.site,
    super.key,
  });

  final Planner planner;

  /// Null where nothing can be downloaded: in a browser.
  final Downloads? downloads;
  final Inbox? inbox;

  /// Replaces the network for map tiles (used by tests).
  final http.Client? tileClient;

  /// The bundled data of the public page; null in the app.
  final SiteData? site;

  @override
  Widget build(BuildContext context) => MaterialApp(
    builder: ClearFocus.builder,
    title: 'OSM Transit',
    debugShowCheckedModeBanner: false,
    theme: buildLightTheme(),
    darkTheme: buildDarkTheme(),
    supportedLocales: S.locales,
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: HandedTrip(
      planner: planner,
      child: HomePage(
        planner: planner,
        downloads: downloads,
        inbox: inbox,
        tileClient: tileClient,
        site: site,
      ),
    ),
  );
}
