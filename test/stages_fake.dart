import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart';

const pub = Place(
  name: 'Szramka',
  position: LatLng(52.21, 21),
  tz: 'Europe/Warsaw',
);

/// Shows a few stages with all that belongs to them.
const tall = Size(1280, 1400);

/// On foot from home to work, then by car to the pub.
Future<Planner> staged(
  WidgetTester tester,
  FakeServer server, {
  Locale locale = const Locale('en'),
}) async {
  final planner = await planned(tester, server, size: tall, locale: locale);
  planner.setMode(TravelMode.walk);
  await planner.addStage(pub);
  await planner.changeJourney(planner.journey!.withMode(1, TravelMode.car));
  await tester.pumpAndSettle();
  return planner;
}
