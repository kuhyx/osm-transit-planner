import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/companies.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/reviews.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:osm_transit_planner/ui/app.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// A recorded answer. Trips too big for one file sit in a folder of its name.
String fixture(String name) {
  final text = File('test/fixtures/$name').readAsStringSync();
  final folder = Directory('test/fixtures/${name.split('.').first}');
  if (!folder.existsSync()) return text;
  final parts = folder.listSync().map((f) => f.path).toList()..sort();
  final trips = parts.map((path) => File(path).readAsStringSync()).join(',');
  return text.replaceFirst('"itineraries":[]', '"itineraries":[$trips]');
}

Map<String, dynamic> fixtureMap(String name) =>
    jsonDecode(fixture(name)) as Map<String, dynamic>;

const home = Place(
  name: 'Wolska 117',
  area: 'Warszawa, Polska',
  position: LatLng(52.2292, 20.9518),
  kind: PlaceKind.address,
  tz: 'Europe/Warsaw',
);
const work = Place(
  name: 'Idzikowskiego 4',
  position: LatLng(52.1893, 21.036),
  tz: 'Europe/Warsaw',
);
const katowice = Place(
  name: 'Katowice',
  position: LatLng(50.2587, 19.017),
  tz: 'Europe/Warsaw',
);

const aiClearing = {
  'id': '0000873089',
  'name': 'AI CLEARING SPÓŁKA Z OGRANICZONĄ ODPOWIEDZIALNOŚCIĄ',
  'city': 'WARSZAWA',
  'status': 'active',
};

/// Plays the Transitous server from recorded answers.
class FakeServer {
  final requests = <Uri>[];
  String transit = fixture('plan_warsaw.json');

  /// When the timetables end: later there are no trips.
  DateTime? timetablesEnd;

  String _transitAt(String time) =>
      timetablesEnd?.isBefore(DateTime.parse(time)) ?? false
      ? '{"itineraries":[]}'
      : transit;
  String direct = fixture('direct_warsaw.json');
  String geocode = fixture('geocode.json');
  String reverse = fixture('reverse.json');

  /// What Nominatim says to be at a point: nothing, so Transitous is asked.
  String nominatim = '{"error":"Unable to geocode"}';
  String photon = '{"features":[]}';

  /// What Overpass finds nearby, and what it was asked last.
  String overpass = '{"elements":[]}';
  String asked = '';

  /// How many of the next questions Overpass is too busy for.
  int busy = 0;
  String mangrove = '{"reviews":[]}';
  Completer<void>? reviewsGate;
  String stopTimes = fixture('stoptimes.json');

  /// Companies in the register, each with the street of its office.
  Map<Map<String, String>, String?> companies = {};

  String _register(String body) {
    final params =
        (jsonDecode(body) as Map<String, dynamic>)['params']
            as Map<String, dynamic>;
    final id = (params['arguments'] as Map<String, dynamic>)['id'];
    final content = id == null
        ? {'items': companies.keys.toList()}
        : {
            'profile': {
              'address': {
                'street': companies.entries
                    .singleWhere((c) => c.key['id'] == id)
                    .value,
                'city': 'WARSZAWA',
              },
            },
          };
    return 'event: message\ndata: ${jsonEncode({
      'result': {'structuredContent': content},
    })}\n\n';
  }

  /// Paths (or `direct`) that answer with an error.
  final broken = <String>{};

  /// Holds back answers until completed.
  Completer<void>? gate;
  Completer<void>? registerGate;
  Map<String, String> lastHeaders = {};

  late final client = MockClient((request) async {
    requests.add(request.url);
    lastHeaders = request.headers;
    final path = request.url.pathSegments.last;
    final isDirect = request.url.queryParameters.containsKey('directModes');
    final broke = broken.contains(isDirect ? 'direct' : path);
    await gate?.future;
    if (path == 'mcp') await registerGate?.future;
    if (path == 'geo') await reviewsGate?.future;
    if (path == 'interpreter') {
      asked = request.bodyFields['data']!;
      if (busy-- > 0) return http.Response('busy', 504);
    }
    if (broke) return http.Response('{"error":"x"}', 500);
    return http.Response.bytes(
      utf8.encode(switch (path) {
        'plan' =>
          isDirect ? direct : _transitAt(request.url.queryParameters['time']!),
        'geocode' => geocode,
        'reverse-geocode' => reverse,
        'reverse' => nominatim,
        'api' => photon,
        'interpreter' => overpass,
        'geo' => mangrove,
        'mcp' => _register(request.body),
        _ => stopTimes,
      }),
      200,
    );
  });

  Iterable<Map<String, String>> queries(String path) => requests
      .where((r) => r.pathSegments.last == path)
      .map((r) => r.queryParameters);

  /// Queries for public transport trips only.
  List<Map<String, String>> get plans =>
      queries('plan').where((q) => !q.containsKey('directModes')).toList();
}

final fixedNow = DateTime.utc(2026, 12, 23, 19, 25);

Future<Planner> fakePlanner(
  FakeServer server, {
  LatLng? here,
  Tracker? track,
  Compass? compass,
  Map<String, Object> saved = const {},
  TripSource? source,
  DateTime Function()? now,
}) async {
  loadZones();
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final api = Transitous(server.client);
  return Planner(
    api: source ?? api,
    companies: Companies(server.client, api),
    store: PlaceStore(prefs),
    saved: SavedPlaces(prefs),
    trips: SavedTrips(prefs),
    locate: () async => here,
    track: track,
    compass: compass,
    nearby: NearbySearch(
      Nearby(server.client),
      Reviews(server.client),
      source ?? api,
    ),
    now: now ?? () => fixedNow,
  );
}

/// What the app would load at its next start.
Future<SavedPlaces> fakeSaved() async =>
    SavedPlaces(await SharedPreferences.getInstance());

const phone = Size(420, 900);
const desktop = Size(1280, 800);

Future<void> pumpApp(
  WidgetTester tester,
  Planner planner, {
  Size size = phone,
  Locale locale = const Locale('en'),
  Downloads? downloads,
  Inbox? inbox,
  http.Client? tiles,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  tester.platformDispatcher.localesTestValue = [locale];
  // The hint's drawing loops for ever, so nothing would ever settle.
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
  await tester.pumpWidget(
    TransitApp(
      planner: planner,
      downloads: downloads,
      inbox: inbox,
      tileClient: tiles ?? MockClient((_) async => http.Response('', 404)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

/// Closes the sheet over the map of a phone, to reach what lies behind it.
Future<void> closeSheet(WidgetTester tester) async {
  Navigator.of(tester.element(find.byType(BottomSheet))).pop();
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField), text);
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

/// The app with a trip from home to work already planned.
Future<Planner> planned(
  WidgetTester tester,
  FakeServer server, {
  Size size = desktop,
  Locale locale = const Locale('en'),
  LatLng? here,
}) async {
  final planner = await fakePlanner(server, here: here);
  await pumpApp(tester, planner, size: size, locale: locale);
  unawaited(planner.setFrom(home));
  unawaited(planner.setTo(work));
  await tester.pumpAndSettle();
  return planner;
}

class FakeLauncher extends UrlLauncherPlatform {
  final opened = <String>[];

  /// Like Android when every browser is missing or hidden.
  bool noBrowser = false;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    if (noBrowser) throw PlatformException(code: 'ACTIVITY_NOT_FOUND');
    opened.add(url);
    return true;
  }
}

/// The events that the calendar app was given in [call].
List<Map<String, dynamic>> handed(MethodCall call) {
  expect(call.method, 'add');
  final events = (call.arguments as Map<Object?, Object?>)['events']! as String;
  return (jsonDecode(events) as List<dynamic>).cast();
}
