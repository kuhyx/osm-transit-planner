import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/ui/app.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  loadZones();
  runApp(
    TransitApp(
      planner: Planner(
        api: Transitous(http.Client(), sendUserAgent: !kIsWeb),
        store: PlaceStore(await SharedPreferences.getInstance()),
        locate: locateDevice,
      ),
    ),
  );
}
