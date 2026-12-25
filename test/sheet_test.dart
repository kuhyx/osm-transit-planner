import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake.dart';

void main() {
  late FakeServer server;
  setUp(() => server = FakeServer());

  final sheet = find.descendant(
    of: find.byType(AppSheet),
    matching: find.byType(ListView),
  );
  final button = find.byTooltip('My location');
  final credits = find.ancestor(
    of: find.text('© OpenStreetMap'),
    matching: find.byType(AppCard),
  );

  /// How far the button and the credits are above the sheet, whose list starts
  /// below the handle.
  (double, double) gaps(WidgetTester tester) {
    final top = tester.getTopLeft(sheet).dy - AppButtonSize.touch;
    return (
      top - tester.getBottomRight(button).dy,
      top - tester.getBottomRight(credits).dy,
    );
  }

  Future<void> drag(WidgetTester tester, double dy) async {
    final top = tester.getTopLeft(sheet);
    await tester.timedDragFrom(
      Offset(phone.width / 2, top.dy - AppButtonSize.touch / 2),
      Offset(0, dy),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the buttons and credits of the map follow the sheet', (
    tester,
  ) async {
    await planned(tester, server, size: phone);
    final low = phone.height * (1 - AppSheet.least);
    expect(gaps(tester), (8, 8));
    await drag(tester, 300);
    expect(tester.getTopLeft(sheet).dy - AppButtonSize.touch, closeTo(low, 1));
    expect(gaps(tester).$1, closeTo(8, 0.01));
    expect(gaps(tester).$2, closeTo(8, 0.01));

    // Fully open, the sheet lies over them: above it is no room.
    final resting = phone.height / 2 - 8;
    await drag(tester, -700);
    expect(tester.getTopLeft(sheet).dy, lessThan(200));
    expect(tester.getBottomRight(button).dy, closeTo(resting, 0.01));
  });

  testWidgets('a trip is shown in the part of the map that is free', (
    tester,
  ) async {
    final planner = await planned(tester, server, size: phone);
    MapCamera camera() =>
        MapCamera.of(tester.element(find.byType(MarkerLayer).first));
    final half = camera().zoom;
    await drag(tester, 300);
    planner.focusOn([home.position, work.position]);
    await tester.pumpAndSettle();
    final end = camera().latLngToScreenOffset(work.position).dy;
    expect(end, greaterThan(phone.height / 2));
    expect(end, lessThan(phone.height * (1 - AppSheet.least)));
    expect(camera().zoom, greaterThanOrEqualTo(half));
  });

  testWidgets('a sheet that comes back is where its buttons are', (
    tester,
  ) async {
    final planner = await planned(tester, server, size: phone);
    await drag(tester, 300);
    await pumpApp(tester, planner, size: desktop);
    expect(find.byType(AppSheet), findsNothing);
    expect(tester.getBottomRight(button).dy, desktop.height - 8);
    await pumpApp(tester, planner);
    expect(gaps(tester), (8, 8));
    unawaited(planner.refresh());
    await tester.pumpAndSettle();
    expect(gaps(tester), (8, 8));
  });
}
