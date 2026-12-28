import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/search_page.dart';

import 'fake.dart' show FakeServer, fakePlanner, fixedNow, pumpApp, tap;
import 'town.dart';

/// What is seen of it when the trip changes as the user walks.
void main() {
  late StreamController<Fix> fixes;
  late Planner planner;
  final shop = place('Shop', at(400, 400));

  setUp(() async {
    fixes = StreamController();
    planner =
        await fakePlanner(
            FakeServer(),
            source: Town(),
            track: ({required ask}) => fixes.stream,
          )
          ..from = place('My location', at(0), PlaceKind.myLocation)
          ..mode = TravelMode.walk;
  });

  Future<void> be(WidgetTester tester, LatLng position) async {
    fixes.add(Fix(position, accuracy: 5));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump();
  }

  /// The timers end with the page.
  Future<void> close(WidgetTester tester) =>
      tester.pumpWidget(const SizedBox());

  testWidgets('it says that there is a new route', (tester) async {
    await planner.setTo(shop);
    await pumpApp(tester, planner);
    await be(tester, at(200));
    const news = 'New route from where you are';
    expect(find.text(news), findsNothing);

    // Not while he chooses another place to go to.
    await tap(tester, find.text('Shop').first);
    expect(find.byType(SearchPage), findsOneWidget);
    await be(tester, at(200, 100));
    expect(planner.from!.position, at(0));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await be(tester, at(200, 100));
    expect(find.text(news), findsOneWidget);
    expect(planner.from!.position, at(200, 100));
    await close(tester);
  });

  testWidgets('it says that he will be late', (tester) async {
    await planner.setTo(shop);
    // The walk takes ten minutes.
    await planner.setTime(
      fixedNow.add(const Duration(minutes: 9)),
      arrive: true,
    );
    await pumpApp(tester, planner, locale: const Locale('pl'));
    await be(tester, at(200));
    await be(tester, at(200, 100));
    expect(
      find.text(
        'Nowa trasa z miejsca, gdzie jesteś, za późno, by dotrzeć do 20:34',
      ),
      findsOneWidget,
    );
    await close(tester);
  });
}
