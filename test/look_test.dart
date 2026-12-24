import 'package:design_system/design_system.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/looks.dart';

import 'fake.dart';

void main() {
  testWidgets('the controls are the shared ones, dark and light', (
    tester,
  ) async {
    final planner = await planned(tester, FakeServer(), size: phone);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.theme!.colorScheme, buildLightTheme().colorScheme);
    expect(app.darkTheme!.colorScheme, buildDarkTheme().colorScheme);
    expect(find.byType(SegmentedButton<TravelMode>), findsOneWidget);
    expect(find.byType(AppCard), findsAtLeast(2));
    expect(find.byType(FloatingActionButton), findsOneWidget);
    expect(find.widgetWithText(AppPill, 'Scheduled'), findsWidgets);
    expect(planner.options, isNotEmpty);
    // The sheet is dragged by the scroll view around it: it never closes.
    tester.widget<BottomSheet>(find.byType(BottomSheet)).onClosing();
  });

  testWidgets('a delay is a pill of its tone', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildLightTheme(),
        home: const Column(
          children: [
            StatusText(
              realTime: true,
              cancelled: false,
              delay: Duration(minutes: 3),
            ),
          ],
        ),
      ),
    );
    expect(
      tester.widget<AppPill>(find.byType(AppPill)).tone,
      AppPillTone.danger,
    );
  });
}
