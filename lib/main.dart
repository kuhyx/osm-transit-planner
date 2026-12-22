import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:osm_transit_planner/core/companies.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/offline_source.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/ui/app.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The files on this device; browsers have no place for them.
Future<Downloads?> _openDownloads(http.Client client) async {
  if (kIsWeb) return null;
  final files = await getApplicationSupportDirectory();
  return Downloads(client, Directory('${files.path}/${Downloads.release}'));
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  loadZones();
  final client = http.Client();
  final online = Transitous(client, sendUserAgent: !kIsWeb);
  final downloads = await _openDownloads(client);
  final api = downloads == null
      ? online
      : FailoverSource(online, OfflineSource(downloads));
  final prefs = await SharedPreferences.getInstance();
  runApp(
    TransitApp(
      downloads: downloads,
      planner: Planner(
        api: api,
        companies: Companies(client, online, sendUserAgent: !kIsWeb),
        store: PlaceStore(prefs),
        saved: SavedPlaces(prefs),
        locate: locateDevice,
        track: trackDevice,
      ),
    ),
  );
  unawaited(downloads?.refresh());
}
