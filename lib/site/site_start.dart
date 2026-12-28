import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:osm_transit_planner/core/companies.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/ui/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The company register is another host, which the page may not ask.
class NoCompanies extends Companies {
  new(http.Client client) : super(client, Transitous(client));

  @override
  Future<List<Place>> search(String text) async => const [];
}

/// The page's own files, next to it.
Fetch fetchFrom(http.Client client, Uri base) => (file) async {
  final answer = await client.get(base.resolve('data/$file'));
  if (answer.statusCode != 200) {
    throw http.ClientException('$file: ${answer.statusCode}');
  }
  return answer.bodyBytes;
};

/// The app of the public page. It asks for the position only on the button, and
/// ignores one that is off the map.
Future<TransitApp> siteTransitApp(http.Client client, Uri base) async {
  final data = SiteData(fetchFrom(client, base));
  final prefs = await SharedPreferences.getInstance();
  unawaited(data.start());
  return TransitApp(
    site: data,
    planner: Planner(
      api: data,
      companies: NoCompanies(client),
      store: PlaceStore(prefs),
      saved: SavedPlaces(prefs),
      trips: SavedTrips(prefs),
      locate: () async {
        final here = await locateDevice();
        return here != null && inSiteBox(here) ? here : null;
      },
      track: ({required ask}) =>
          trackDevice(ask: false).where((fix) => inSiteBox(fix.position)),
      compass: compassDevice,
    ),
  );
}

Future<void> runSite(http.Client client) async =>
    runApp(await siteTransitApp(client, Uri.base));
