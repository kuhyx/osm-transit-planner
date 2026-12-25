import 'dart:async';

import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/ui/map_view.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake.dart';

void main() {
  late FakeServer server;

  setUp(() => server = FakeServer());

  group('search', () {
    testWidgets('typing finds places; the start defaults to where you are', (
      tester,
    ) async {
      final planner = await fakePlanner(server, here: home.position);
      await pumpApp(tester, planner);
      await tap(tester, find.text('Where to?'));
      await type(tester, 'dworzec');
      await tap(tester, find.text('Dworzec Centralny'));
      expect(planner.to!.name, 'Dworzec Centralny');
      expect(planner.from!.name, 'My location');
      expect(planner.options, isNotEmpty);

      await tap(tester, find.byTooltip('Swap start and end'));
      expect(planner.from!.name, 'Dworzec Centralny');

      // The place is offered again, and leaving changes nothing.
      await tap(tester, find.text('My location').first);
      expect(find.byIcon(Icons.history), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(planner.from!.name, 'Dworzec Centralny');
    });

    testWidgets('errors, no matches, clearing, outdated answers', (
      tester,
    ) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      await tap(tester, find.text('Choose starting point'));
      server.broken.add('geocode');
      await type(tester, 'x');
      expect(find.textContaining('Could not load'), findsOneWidget);
      server.broken.clear();
      server.geocode = '[]';
      await tap(tester, find.text('Try again'));
      expect(find.text('Nothing found'), findsOneWidget);
      await type(tester, '');
      expect(find.text('My location'), findsOneWidget);

      server.gate = Completer<void>();
      await tester.enterText(find.byType(TextField), 'old');
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byType(TextField), '');
      server.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Nothing found'), findsNothing);
    });

    testWidgets('nothing on the map: the closest place used before shows', (
      tester,
    ) async {
      final planner = await fakePlanner(server, here: home.position);
      await pumpApp(tester, planner);
      await tap(tester, find.text('Where to?'));
      await type(tester, 'dworzec');
      await tap(tester, find.text('Dworzec Centralny'));

      server.geocode = '[]';
      await tap(tester, find.text('My location').first);
      await type(tester, 'dwozrex');
      expect(find.text('Nothing found'), findsNothing);
      expect(find.textContaining('No exact match'), findsOneWidget);
      await tap(tester, find.text('Dworzec Centralny').last);
      expect(planner.from!.name, 'Dworzec Centralny');
    });

    testWidgets('a company missing from the map is found at its office', (
      tester,
    ) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      await tap(tester, find.text('Where to?'));
      await type(tester, 'AI Clearing');
      expect(find.textContaining('No exact match'), findsOneWidget);
      expect(find.text('Dworzec Centralny'), findsOneWidget);

      server
        ..companies = {aiClearing: 'UL. JÓZEFA PIUSA DZIEKOŃSKIEGO 1'}
        ..photon = fixture('photon.json')
        ..registerGate = Completer<void>();
      await tester.enterText(find.byType(TextField), 'ai clearing');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      server.registerGate!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('No exact match'), findsNothing);
      expect(
        find.text(
          'Registered office: Józefa Piusa Dziekońskiego 1, Warszawa, Polska',
        ),
        findsOneWidget,
      );
      await tap(tester, find.text('AI CLEARING sp. z o.o.'));
      expect(planner.to!.position.latitude, closeTo(52.19, 0.05));
    });

    testWidgets('companies are not asked for what the map has nearby', (
      tester,
    ) async {
      final planner = await fakePlanner(server, here: home.position);
      await pumpApp(tester, planner);
      await tap(tester, find.text('Where to?'));
      await type(tester, 'dworzec');
      expect(server.queries('mcp'), isEmpty);
      final far = await fakePlanner(server, here: const LatLng(10, 10));
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester, far);
      await tap(tester, find.text('Where to?'));
      await type(tester, 'dworzec');
      expect(server.queries('mcp'), hasLength(1));
      // Leaving mid-search is fine.
      server.gate = Completer<void>();
      await tester.enterText(find.byType(TextField), 'other');
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox());
      server.gate!.complete();
      await tester.pumpAndSettle();
    });

    testWidgets('looks near you, else near home, else near the last place', (
      tester,
    ) async {
      Future<String?> placeAsked(Planner planner) async {
        await pumpApp(tester, planner);
        await tap(tester, find.text('Where to?'));
        await type(tester, 'dworzec');
        await tester.pumpWidget(const SizedBox());
        return server.queries('geocode').last['place'];
      }

      final lost = await fakePlanner(server);
      expect(await placeAsked(lost), isNull);
      await lost.store.addRecent(katowice);
      expect(await placeAsked(lost), '50.2587,19.017');
      await lost.store.setFavourite(Favourite.home, home);
      expect(await placeAsked(lost), '52.2292,20.9518');
      final here = await fakePlanner(server, here: work.position);
      expect(await placeAsked(here), '52.1893,21.036');
    });

    testWidgets('searches again once the position arrives', (tester) async {
      final position = Completer<LatLng?>();
      final known = await fakePlanner(server);
      final planner = Planner(
        api: known.api,
        companies: known.companies,
        store: known.store,
        saved: known.saved,
        trips: known.trips,
        locate: () => position.future,
      );
      await pumpApp(tester, planner);
      await tap(tester, find.text('Where to?'));
      await type(tester, 'dworzec');
      expect(server.queries('geocode').single, isNot(contains('place')));
      position.complete(home.position);
      await tester.pumpAndSettle();
      expect(server.queries('geocode').last['place'], '52.2292,20.9518');
      expect(find.text('Dworzec Centralny'), findsOneWidget);
    });

    testWidgets('home is set once, used, and changed', (tester) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      await tap(tester, find.text('Choose starting point'));
      // Backing out of the choice leaves it unset.
      await tap(tester, find.text('Work'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(planner.store.favourite(Favourite.work), isNull);

      await tap(tester, find.text('Home'));
      server.geocode = fixture('reverse.json');
      await type(tester, 'wolska');
      await tap(tester, find.text('Wolska 117'));
      expect(planner.store.favourite(Favourite.home)!.name, 'Wolska 117');
      await tap(tester, find.byTooltip('Change'));
      server.geocode = fixture('geocode.json');
      await type(tester, 'dworzec');
      await tap(tester, find.text('Dworzec Centralny'));
      await tap(tester, find.text('Home'));
      expect(planner.from!.name, 'Home');
      expect(planner.from!.area, 'Dworzec Centralny');
    });

    testWidgets('my location, found and not found', (tester) async {
      final lost = await fakePlanner(server);
      await pumpApp(tester, lost);
      await tap(tester, find.text('Choose starting point'));
      await tap(tester, find.text('My location'));
      expect(find.textContaining('not available'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());

      final planner = await fakePlanner(server, here: home.position);
      await pumpApp(tester, planner);
      await tap(tester, find.text('Choose starting point'));
      await tap(tester, find.text('My location'));
      expect(planner.from!.position, home.position);
      expect(planner.store.recent, isEmpty);
    });
  });

  group('map', () {
    testWidgets('holding a point offers directions', (tester) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      final middle = tester.getCenter(find.byType(FlutterMap));
      await tester.longPressAt(middle);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Directions from here'));
      expect(planner.from!.name, 'Wolska 117');

      server.broken.add('reverse-geocode');
      await tester.tapAt(middle, buttons: 2);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Directions to here'));
      expect(planner.to!.name, 'Point on the map');

      final asked = server.requests.length;
      await tester.longPressAt(const Offset(200, 250));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      expect(server.requests.length, asked);
    });

    testWidgets('the app may close while the address is looked up', (
      tester,
    ) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      server.gate = Completer<void>();
      await tester.longPressAt(tester.getCenter(find.byType(FlutterMap)));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Directions from here'));
      await tester.pumpWidget(const SizedBox());
      server.gate!.complete();
      await tester.pumpAndSettle();
      expect(planner.from, isNull);
    });

    testWidgets('system bars cover no controls', (tester) async {
      addTearDown(tester.view.reset);
      tester.view
        ..padding = const FakeViewPadding(top: 50, bottom: 100)
        ..viewPadding = const FakeViewPadding(top: 50, bottom: 100);
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      final edge = phone.height - 100;
      final button = find.byIcon(Icons.my_location);
      expect(tester.getBottomRight(button).dy, lessThan(edge));
      expect(
        tester.getBottomRight(find.text('© OpenStreetMap')).dy,
        lessThan(edge),
      );
      await pumpApp(tester, planner, size: desktop);
      expect(
        tester.getTopLeft(find.byIcon(Icons.trip_origin)).dy,
        greaterThan(50),
      );
      expect(tester.getBottomRight(button).dy, lessThan(desktop.height - 100));
    });

    testWidgets('a grey route is chosen by its time', (tester) async {
      final planner = await planned(tester, server);
      final first = planner.selected;
      final other = planner.options[1];
      final label = find.descendant(
        of: find.byType(MapView),
        matching: find.byWidgetPredicate(
          (w) => w is ChoiceChip && !w.selected,
        ),
      );
      await tester.tap(label.last, warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(planner.selected!.best.signature, isNot(first!.best.signature));
      expect(other, isNotNull);
    });

    testWidgets('credits open their pages', (tester) async {
      final real = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = real);
      final launcher = FakeLauncher();
      UrlLauncherPlatform.instance = launcher;
      await pumpApp(tester, await fakePlanner(server));
      await tap(tester, find.text('© OpenStreetMap'));
      await tap(tester, find.text('Timetable sources: Transitous'));
      expect(launcher.opened, [
        'https://www.openstreetmap.org/copyright',
        'https://transitous.org/sources/',
      ]);
    });

    testWidgets('the location button moves the map or explains', (
      tester,
    ) async {
      await pumpApp(tester, await fakePlanner(server));
      await tap(tester, find.byTooltip('My location'));
      expect(find.textContaining('not available'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      final planner = await fakePlanner(server, here: katowice.position);
      await pumpApp(tester, planner);
      await tap(tester, find.byTooltip('My location'));
      expect(planner.focus, [katowice.position]);
    });
  });
}
