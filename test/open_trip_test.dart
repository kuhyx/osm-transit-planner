import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/calendar.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/ui/results_panel.dart';
import 'package:osm_transit_planner/ui/search_page.dart';
import 'package:osm_transit_planner/ui/trip_details.dart';
import 'package:trip_map/trip_map.dart';

import 'fake.dart';

void main() {
  const channel = MethodChannel('osm_transit_planner/trip');
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  late FakeServer server;
  String? waiting;

  setUp(() {
    server = FakeServer();
    waiting = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'take');
      final text = waiting;
      waiting = null;
      return text;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  // What the calendar was given for [trip].
  TripRoute given(Itinerary trip, {Place from = home, Place to = work}) =>
      TripRoute.read(tripEvent(const S('en'), trip, from, to).trip)!;

  Future<Planner> searched() async {
    final planner = await fakePlanner(server);
    await planner.setFrom(home);
    await planner.setTo(work);
    return planner;
  }

  Future<void> open(Planner planner, TripRoute route) =>
      planner.openRoute(route, language: 'en', pin: 'Pin');

  group('an event holds the trip', () {
    test('by its lines, colours and times', () async {
      final trip = (await searched()).selected!.best;
      final route = given(trip);
      expect(route.mode, TripMode.transit);
      expect(route.start, trip.start);
      expect(route.end, trip.end);
      expect(route.from.name, home.name);
      expect(route.from.zone, home.tz);
      expect(route.to.position, work.position);
      expect(
        [for (final leg in route.legs) leg.label],
        [for (final leg in trip.legs) leg.line?.label ?? ''],
      );
      for (final (i, leg) in route.legs.indexed) {
        expect(leg.onFoot, trip.legs[i].mode == 'WALK');
        expect(leg.color == null, trip.legs[i].line == null);
        expect(leg.points, isNotEmpty);
      }
    });

    test('by car, by bike and on foot', () async {
      final planner = await searched();
      for (final (mode, expected) in const [
        (TravelMode.car, TripMode.car),
        (TravelMode.bike, TripMode.bike),
        (TravelMode.walk, TripMode.walk),
      ]) {
        expect(given(planner.direct[mode]!).mode, expected);
      }
    });

    test('from where the user was without calling it "My location"', () async {
      final here = Place(
        name: 'My location',
        position: home.position,
        kind: PlaceKind.myLocation,
      );
      final route = given((await searched()).selected!.best, from: here);
      expect(route.from.name, '');
      expect(route.from.position, home.position);
    });
  });

  group('a trip opens', () {
    test('with its lines at its time', () async {
      final trip = (await searched()).options.last.trips.last;
      final planner = await fakePlanner(server);
      await planner.setFrom(home);
      await planner.setTo(work);
      await planner.addStage(katowice);
      await open(planner, given(trip));
      expect(planner.journey, isNull);
      expect(planner.from!.name, home.name);
      expect(planner.to!.name, work.name);
      expect(planner.to!.tz, work.tz);
      expect(planner.mode, TravelMode.transit);
      expect(planner.time, trip.start);
      expect(planner.arriveBy, isFalse);
      expect(planner.details!.signature, trip.signature);
      expect(planner.details!.start, trip.start);
      expect(planner.selected!.trips, contains(planner.details));
    });

    test('a few minutes late as well, but not hours later', () async {
      final trip = (await searched()).selected!.best;
      final planner = await fakePlanner(server);
      final route = given(trip);
      await open(
        planner,
        route.startingAt(trip.start.subtract(const Duration(minutes: 4))),
      );
      expect(planner.details!.start, trip.start);
      await open(
        planner,
        route.startingAt(trip.start.subtract(const Duration(hours: 3))),
      );
      expect(planner.details, isNull);
      expect(planner.selected, isNotNull);
    });

    test('by car in the tab of cars', () async {
      final drive = (await searched()).direct[TravelMode.car]!;
      final planner = await fakePlanner(server);
      await open(planner, given(drive));
      expect(planner.mode, TravelMode.car);
      expect(planner.details, isNull);
      expect(planner.directTrip!.start, drive.start);
    });

    test('from an address in place of where the user was', () async {
      final trip = (await searched()).selected!.best;
      const here = Place(
        name: 'My location',
        position: LatLng(52.2292, 20.9518),
        kind: PlaceKind.myLocation,
      );
      final planner = await fakePlanner(server);
      await open(planner, given(trip, from: here));
      expect(planner.from!.name, isNot(anyOf('', 'My location', 'Pin')));
      expect(planner.from!.position, here.position);
      server.broken.add('reverse-geocode');
      await open(planner, given(trip, from: here));
      expect(planner.from!.name, 'Pin');
    });

    test('unless the user goes on with something else', () async {
      final trip = (await searched()).selected!.best;
      const here = Place(
        name: 'My location',
        position: LatLng(52.2292, 20.9518),
        kind: PlaceKind.myLocation,
      );
      final planner = await fakePlanner(server);
      for (final from in [here, home]) {
        final gate = server.gate = Completer();
        final opening = open(planner, given(trip, from: from));
        await pumpEventQueue();
        final other = planner.setTo(katowice);
        gate.complete();
        server.gate = null;
        await (opening, other).wait;
        expect(planner.to, katowice);
        expect(planner.details, isNull);
      }
    });
  });

  group('a trip farther ahead than the timetables', () {
    late Itinerary trip;
    late TripRoute later;
    late Planner planner;

    setUp(() async {
      trip = (await searched()).selected!.best;
      later = given(trip).startingAt(trip.start.add(const Duration(days: 14)));
      server
        ..requests.clear()
        ..timetablesEnd = trip.start.add(const Duration(days: 1));
      planner = await fakePlanner(
        server,
        now: () => trip.start.subtract(const Duration(days: 28)),
      );
    });

    test('opens on the last such weekday that has one', () async {
      await open(planner, later);
      expect(planner.details!.signature, trip.signature);
      expect(planner.time, trip.start.toLocal());
      expect(planner.tooFar, later.start);
      expect(server.plans, hasLength(2));

      await planner.setTime(
        trip.start.add(const Duration(minutes: 1)),
        arrive: false,
      );
      expect(planner.tooFar, isNull, reason: 'he chose that day himself');
    });

    testWidgets('says so', (tester) async {
      await pumpApp(tester, planner);
      await open(planner, later);
      await tester.pumpAndSettle();
      final said = find.text(
        'No timetable for Wed 6.01 yet. This is how it goes on Wed 23.12.',
      );
      expect(find.byType(TripDetails), findsOneWidget);
      expect(said, findsOneWidget);
      planner.closeDetails();
      await tester.pumpAndSettle();
      expect(find.byType(ResultsPanel), findsOneWidget);
      expect(said, findsOneWidget);
    });

    test('keeps its day when the other one has no trips either', () async {
      server.timetablesEnd = trip.start.subtract(const Duration(days: 1));
      await open(planner, later);
      expect(planner.options, isEmpty);
      expect(planner.time, later.start);
      expect(planner.tooFar, isNull);
      expect(server.plans, hasLength(2));
    });

    test('is not asked for twice when the day is near or the network is '
        'gone', () async {
      server.timetablesEnd = trip.start.subtract(const Duration(days: 1));
      await open(planner, given(trip));
      expect(server.plans, hasLength(1));
      server.broken.add('plan');
      await open(planner, later);
      expect(planner.failed, isTrue);
      expect(server.plans, hasLength(2));
    });
  });

  group('the calendar', () {
    late String link;
    setUp(() async {
      final trip = (await searched()).selected!.best;
      link = tripEvent(const S('en'), trip, home, work).trip;
    });

    // What Android does when the calendar opens [text] and the app is there.
    Future<void> arrive(WidgetTester tester, String text) async {
      waiting = text;
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(const MethodCall('arrived')),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    testWidgets('starts the app with a trip', (tester) async {
      waiting = link;
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      expect(find.byType(TripDetails), findsOneWidget);
      expect(planner.to!.name, work.name);
    });

    testWidgets('shows a trip in the open app, whatever is on screen', (
      tester,
    ) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      expect(planner.to, isNull);
      await tap(tester, find.text('Choose starting point'));
      expect(find.byType(SearchPage), findsOneWidget);
      await arrive(tester, link);
      expect(find.byType(SearchPage), findsNothing);
      expect(find.byType(TripDetails), findsOneWidget);
      // The way back is the list of trips at that time.
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(ResultsPanel), findsOneWidget);
    });

    testWidgets('is told when its link says nothing', (tester) async {
      final planner = await fakePlanner(server);
      await pumpApp(tester, planner);
      await arrive(tester, 'osmtransit://trip?from=here');
      expect(find.text('This link has no trip in it'), findsOneWidget);
      expect(planner.to, isNull);
    });
  });
}
