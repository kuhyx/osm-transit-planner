import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/ui/nearby_page.dart';

import 'fake.dart';

void main() {
  testWidgets('a pushed page has its own way back and no bar', (tester) async {
    final planner = await fakePlanner(FakeServer());
    await pumpApp(tester, planner, size: desktop);
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .push<void>(MaterialPageRoute(builder: (_) => const NearbyPage()))
        .ignore();
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    await tap(tester, find.byType(BackButton));
    expect(find.byType(NearbyPage), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
