import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart';

void main() {
  late FakeServer server;
  late Planner planner;

  setUp(() async {
    server = FakeServer();
    planner = await fakePlanner(server, here: const LatLng(1, 2));
  });

  Future<void> plan() async {
    await planner.setFrom(home);
    await planner.setTo(work);
  }

  test('nothing is asked until both ends are known', () async {
    await planner.setFrom(home);
    expect(server.requests, isEmpty);
    expect(planner.loading, isFalse);
    expect(planner.canPage, isFalse);
    expect(planner.durationOf(TravelMode.transit), isNull);
    planner.setOrder(TripOrder.fastest);
    expect(planner.shown, isNull);
  });

  test('both ends give transit trips and times for the other modes', () async {
    await plan();
    expect(planner.options, hasLength(5));
    expect(planner.selected!.best, planner.options.first.best);
    expect(planner.durationOf(TravelMode.transit), const Duration(minutes: 43));
    expect(planner.durationOf(TravelMode.car)!.inMinutes, 12);
    expect(planner.focus, planner.selected!.best.points);
  });

  test('swap plans the way back', () async {
    await plan();
    await planner.swap();
    expect(planner.from, work);
    expect(planner.to, home);
    expect(server.plans.last['fromPlace'], '52.1893,21.036');
  });

  test('places without a time zone have that of the trip', () async {
    const pin = Place(name: 'Pin', position: LatLng(52.2292, 20.9518));
    await planner.setFrom(pin);
    expect(planner.startZone, isNull);
    await planner.setTo(work);
    expect(planner.startZone, work.tz);
    server.transit = fixture('plan_warsaw.json')
        .replaceAll('Europe/Warsaw', 'Europe/Athens');
    await planner.setTo(pin);
    expect(planner.startZone, 'Europe/Athens');
    expect(planner.endZone, 'Europe/Athens');
    await planner.setFrom(work);
    expect(planner.startZone, work.tz);
  });

  test('time and filters are sent; the street modes are kept', () async {
    await plan();
    final directBefore = server.queries('plan').length - server.plans.length;
    await planner.setTime(fixedNow, arrive: true);
    await planner.setFilters({Vehicle.train}, accessible: true);
    expect(server.plans.last['arriveBy'], 'true');
    expect(server.plans.last['transitModes'], contains('SUBURBAN'));
    expect(server.queries('plan').length - server.plans.length, directBefore);
    await planner.setTime(null, arrive: true);
    expect(planner.arriveBy, isFalse);
  });

  test('order, mode, choice and details decide what the map shows', () async {
    await plan();
    planner.setOrder(TripOrder.fastest);
    expect(planner.selected!.best.duration, const Duration(minutes: 43));
    final second = planner.options[1];
    planner.select(second);
    expect(planner.shown, second.best);
    planner.openDetails(planner.options.first);
    expect(planner.shown, planner.options.first.best);
    planner.closeDetails();
    expect(planner.details, isNull);
    planner.setMode(TravelMode.bike);
    expect(planner.shown, planner.direct[TravelMode.bike]);
  });

  test('street mode follows its new route when a place changes', () async {
    planner.setMode(TravelMode.walk);
    await plan();
    expect(planner.focus, planner.direct[TravelMode.walk]!.points);
  });

  test('far trips skip walking, cycling, and in the end driving', () async {
    await planner.setFrom(home);
    await planner.setTo(katowice);
    expect(server.queries('plan').last['directModes'], 'CAR');
    final before = server.requests.length;
    await planner.setTo(
      const Place(name: 'Lisbon', position: LatLng(38.7, -9.1)),
    );
    expect(server.requests.length, before + 1);
  });

  test('earlier and later add to the list and move their cursor', () async {
    await plan();
    server.transit = fixture('plan_katowice.json');
    final cursors = fixtureMap('plan_warsaw.json');
    await planner.loadEarlier();
    expect(server.plans.last['pageCursor'], cursors['previousPageCursor']);
    await planner.loadLater();
    expect(server.plans.last['pageCursor'], cursors['nextPageCursor']);
    // Both pages held the same two trips; they are listed once.
    expect(planner.options, hasLength(7));

    server.broken.add('plan');
    await planner.loadLater();
    expect(planner.failed, isTrue);
    expect(planner.options, hasLength(7));
  });

  test('no paging without a cursor', () async {
    server.transit = '{"itineraries":[]}';
    await plan();
    final before = server.requests.length;
    await planner.loadLater();
    expect(server.requests.length, before);
  });

  test('failure and recovery', () async {
    server.broken.addAll(['plan', 'direct']);
    await plan();
    expect(planner.failed, isTrue);
    expect(planner.direct, isEmpty);
    server.broken.clear();
    await planner.search();
    expect(planner.failed, isFalse);
    expect(planner.options, isNotEmpty);
    expect(planner.direct, isNotEmpty);
  });

  for (final broken in [false, true]) {
    test('late answers to an old question are dropped ($broken)', () async {
      await plan();
      if (broken) server.broken.addAll(['plan', 'direct']);
      final gate = server.gate = Completer<void>();
      final old = planner.search(withDirect: true);
      server.gate = null;
      server.broken.clear();
      server.transit = fixture('plan_katowice.json');
      await planner.search();
      gate.complete();
      await old;
      expect(planner.options, hasLength(2));
      expect(planner.failed, isFalse);

      if (broken) server.broken.add('plan');
      final pageGate = server.gate = Completer<void>();
      final page = planner.loadLater();
      planner.dispose();
      pageGate.complete();
      await page;
      expect(planner.options, hasLength(2));
    });
  }

  test('my location', () async {
    final here = await planner.myLocation('Me');
    expect(here!.kind, PlaceKind.myLocation);
    expect(here.position, const LatLng(1, 2));
    final lost = await fakePlanner(server);
    expect(await lost.myLocation('Me'), isNull);
  });
}
