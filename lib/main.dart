import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:osm_transit_planner/core/companies.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/offline_source.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/reviews.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/site/site_data.dart';
import 'package:osm_transit_planner/site/site_start.dart';
import 'package:osm_transit_planner/ui/app.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The files on this device; browsers have no place for them.
Future<Downloads?> _openDownloads(http.Client client) async {
  if (kIsWeb) return null;
  final files = await getApplicationSupportDirectory();
  return Downloads(client, Directory('${files.path}/${Downloads.release}'));
}

/// The folder the PC can write to; null where there is none.
Future<Inbox?> _openInbox(SavedPlaces saved, Downloads? downloads) async {
  if (downloads == null) return null;
  // Android/data/<package>/files. phone-slot: not-shared-storage
  final folder = await getExternalStorageDirectory();
  return Inbox(
    Directory('${folder!.path}/import'),
    saved: saved,
    downloads: downloads,
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  loadZones();
  // The public page has its own start; being const, the choice drops the other.
  await (siteApp ? runSite : _runFull)(http.Client());
}

Future<void> _runFull(http.Client client) async {
  final online = Transitous(client, sendUserAgent: !kIsWeb);
  final downloads = await _openDownloads(client);
  final api = downloads == null
      ? online
      : FailoverSource(online, OfflineSource(downloads));
  final prefs = await SharedPreferences.getInstance();
  final saved = SavedPlaces(prefs);
  final inbox = await _openInbox(saved, downloads);
  runApp(
    TransitApp(
      downloads: downloads,
      inbox: inbox,
      planner: Planner(
        api: api,
        companies: Companies(client, online, sendUserAgent: !kIsWeb),
        store: PlaceStore(prefs),
        saved: saved,
        trips: SavedTrips(prefs),
        locate: locateDevice,
        track: trackDevice,
        compass: compassDevice,
        nearby: NearbySearch(
          Nearby(client, sendUserAgent: !kIsWeb),
          Reviews(client, sendUserAgent: !kIsWeb),
          api,
        ),
      ),
    ),
  );
  unawaited(downloads?.refresh());
}
