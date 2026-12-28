import 'dart:async';
import 'dart:math' as math;

import 'package:design_system/design_system.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/ui/here_marker.dart';
import 'package:osm_transit_planner/ui/looks.dart';

import 'fake.dart';

/// Where you are and the way the phone points, as it changes.
void main() {
  late FakeServer server;
  late StreamController<Fix> fixes;
  late StreamController<double> compass;
  late Planner planner;

  setUp(() async {
    server = FakeServer();
    fixes = StreamController();
    compass = StreamController();
    planner = await fakePlanner(
      server,
      track: ({required ask}) => fixes.stream,
      compass: () => compass.stream,
    );
  });

  MapCamera camera(WidgetTester tester) =>
      MapCamera.of(tester.element(find.byType(TileLayer)));

  Future<void> moveTo(WidgetTester tester, Fix fix) async {
    fixes.add(fix);
    await tester.pumpAndSettle();
  }

  /// Where the beam ends, seen from the dot.
  Offset beam(WidgetTester tester) {
    final dot = find.byWidgetPredicate(
      (w) => w is AppPin && w.color == hereColor,
    );
    final box = tester.renderObject<RenderBox>(find.byType(HereBeam));
    return box.localToGlobal(box.size.topCenter(Offset.zero)) -
        tester.getCenter(dot);
  }

  testWidgets('the beam turns with the phone, also while it stands', (
    tester,
  ) async {
    await pumpApp(tester, planner);
    expect(compass.hasListener, isFalse, reason: 'nowhere to draw it');
    await moveTo(tester, Fix(home.position));
    expect(find.byType(HereMarker), findsOneWidget);
    expect(find.byType(HereBeam), findsNothing);

    var rebuilt = 0;
    planner.addListener(() => rebuilt++);
    compass.add(90);
    await tester.pumpAndSettle();
    final east = beam(tester);
    expect(east.dx, greaterThan(AppPin.size));
    expect(east.dy, closeTo(0, 0.01));

    compass.add(180);
    await tester.pumpAndSettle();
    expect(beam(tester).dy, greaterThan(AppPin.size));

    // It trembles; less than a degree is not worth a new picture.
    for (final (degrees, shown) in [
      (180.6, 180.0),
      (181.2, 181.2),
      (359.8, 359.8),
      (0.3, 359.8),
      (0.9, 0.9),
    ]) {
      compass.add(degrees);
      await tester.pump();
      expect(planner.pointing.value, shown);
    }
    expect(rebuilt, 0, reason: 'only the beam is turned');
    final paint = tester.widget<CustomPaint>(
      find.descendant(
        of: find.byType(HereBeam),
        matching: find.byType(CustomPaint),
      ),
    );
    expect(paint.painter!.shouldRepaint(paint.painter!), isFalse);
  });

  testWidgets('without a compass the beam shows the way you move', (
    tester,
  ) async {
    await pumpApp(tester, planner);
    await moveTo(tester, Fix(home.position, heading: 270));
    expect(beam(tester).dx, lessThan(-AppPin.size));
    expect(beam(tester).direction.abs(), closeTo(math.pi, 0.01));
    // The compass knows better.
    compass.add(0);
    await tester.pumpAndSettle();
    expect(beam(tester).dy, lessThan(-AppPin.size));
  });

  testWidgets('the compass rests while the app is hidden', (tester) async {
    await pumpApp(tester, planner);
    await moveTo(tester, Fix(home.position));
    expect(compass.hasListener, isTrue);
    planner.stopTracking();
    expect(compass.hasListener, isFalse);
  });

  testWidgets('the map goes with you until it is dragged', (tester) async {
    LatLng north(double degrees) =>
        LatLng(home.position.latitude + degrees, home.position.longitude);
    double off(LatLng at) =>
        const Distance().distance(camera(tester).center, at);

    await pumpApp(tester, planner);
    await moveTo(tester, Fix(home.position));
    expect(off(home.position), lessThan(300));
    await moveTo(tester, Fix(north(0.1)));
    expect(off(north(0.1)), lessThan(300));

    // A look around ends it.
    await tester.drag(find.byType(FlutterMap), const Offset(0, 300));
    await tester.pumpAndSettle();
    final left = camera(tester).center;
    await moveTo(tester, Fix(north(0.2)));
    expect(camera(tester).center, left);

    // The button goes back, as close as the map was.
    await tap(tester, find.byTooltip('My location'));
    expect(off(north(0.2)), lessThan(300));
    expect(camera(tester).zoom, 16);
    await moveTo(tester, Fix(north(0.3)));
    expect(off(north(0.3)), lessThan(300));

    // A trip to look at ends it too.
    await planner.setTo(work);
    await tester.pumpAndSettle();
    final trip = camera(tester).center;
    await moveTo(tester, Fix(north(0.4)));
    expect(camera(tester).center, trip);
  });
}
