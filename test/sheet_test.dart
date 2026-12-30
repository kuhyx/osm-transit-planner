import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import 'fake.dart';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  final sheet = find.byType(BottomSheet);
  final button = find.byTooltip('Location');
  final trips = find.byTooltip('Trips');
  final credits = find.ancestor(
    of: find.text('© OpenStreetMap'),
    matching: find.byType(AppCard),
  );

  /// Closes the sheet with a tap on the map above it.
  Future<void> close(WidgetTester tester) async {
    await tester.tapAt(const Offset(200, 250));
    await tester.pumpAndSettle();
    expect(sheet, findsNothing);
  }

  testWidgets('the trips come in a sheet, and a button brings it back', (
    tester,
  ) async {
    await planned(tester, server, size: phone);
    final top = tester.getTopLeft(sheet).dy;
    expect(top, closeTo(phone.height * 7 / 16, 1));
    expect(tester.getBottomRight(button).dy, closeTo(top - 8, 1));
    expect(tester.getBottomRight(credits).dy, closeTo(top - 8, 1));
    expect(trips, findsNothing);

    await close(tester);
    expect(tester.getBottomRight(credits).dy, phone.height - 8);
    await tap(tester, trips);
    expect(sheet, findsOneWidget);
    expect(trips, findsNothing);
  });

  testWidgets('another trip opens the sheet by itself', (tester) async {
    await planned(tester, server, size: phone);
    await close(tester);
    await tap(tester, find.byTooltip('Swap'));
    expect(sheet, findsOneWidget);
  });

  testWidgets('a trip is shown in the part of the map that is free', (
    tester,
  ) async {
    final planner = await planned(tester, server, size: phone);
    MapCamera camera() =>
        MapCamera.of(tester.element(find.byType(MarkerLayer).first));
    double end() => camera().latLngToScreenOffset(work.position).dy;
    planner.focusOn([home.position, work.position]);
    await tester.pumpAndSettle();
    final zoom = camera().zoom;
    expect(end(), lessThan(tester.getTopLeft(sheet).dy));
    await close(tester);
    planner.focusOn([home.position, work.position]);
    await tester.pumpAndSettle();
    expect(camera().zoom, greaterThanOrEqualTo(zoom));
  });

  testWidgets('a wide window needs no sheet, a narrow one gets it back', (
    tester,
  ) async {
    final planner = await planned(tester, server, size: phone);
    await pumpApp(tester, planner, size: desktop);
    expect(sheet, findsNothing);
    expect(tester.getBottomRight(button).dy, desktop.height - 8);
    await pumpApp(tester, planner);
    expect(sheet, findsOneWidget);
    unawaited(planner.refresh());
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
  });

  testWidgets('the sheet goes from under a dialog, which stays', (
    tester,
  ) async {
    final planner = await planned(tester, server, size: phone);
    final dialog = find.byType(AlertDialog);
    unawaited(
      showDialog<void>(
        context: tester.element(sheet),
        builder: (_) => const AlertDialog(),
      ),
    );
    await tester.pumpAndSettle();
    expect(dialog, findsOneWidget);
    await pumpApp(tester, planner, size: desktop);
    expect(sheet, findsNothing);
    expect(dialog, findsOneWidget);
  });

  testWidgets('the page counts as in view under its own sheet', (tester) async {
    final planner = await planned(
      tester,
      server,
      size: phone,
      here: const LatLng(52.2292, 20.9518),
    );
    expect(planner.hereName!(), 'Location');
    await close(tester);
    expect(planner.hereName!(), 'Location');
  });
}
