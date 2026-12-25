import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' show TZDateTime, getLocation;

import 'fake.dart';

Itinerary trip({
  int start = 0,
  int minutes = 10,
  int transfers = 0,
  int walk = 0,
  String label = '1',
}) {
  final from = DateTime.utc(2026).add(Duration(minutes: start));
  const stop = StopCall(name: 'A', position: LatLng(1, 1));
  Leg leg(String mode, int length, Line? line) => Leg(
    mode: mode,
    from: stop,
    to: stop,
    start: from,
    end: from.add(Duration(minutes: length)),
    points: const [],
    line: line,
  );
  return Itinerary(
    start: from,
    end: from.add(Duration(minutes: minutes)),
    transfers: transfers,
    legs: [
      leg('WALK', walk, null),
      leg('BUS', 1, Line(vehicle: Vehicle.bus, label: label)),
    ],
  );
}

StopCall _stop(String? id) =>
    StopCall(name: '', position: home.position, stopId: id);

void main() {
  setUpAll(loadZones);

  test('polyline: the reference example, positive and negative', () {
    final points = decodePolyline('_p~iF~ps|U_ulLnnqC_mqNvxq`@', precision: 5);
    expect(points, const [
      LatLng(38.5, -120.2),
      LatLng(40.7, -120.95),
      LatLng(43.252, -126.453),
    ]);
    expect(decodePolyline(''), isEmpty);
  });

  group('trip parsing', () {
    test('Warsaw: tram, change, tram', () {
      final page = PlanPage.fromJson(fixtureMap('plan_warsaw.json'));
      expect(page.trips, hasLength(5));
      expect(page.earlier, isNotEmpty);
      expect(page.later, isNotEmpty);
      final first = page.trips.first;
      expect(first.rides.map((l) => l.line!.label), ['13', '19']);
      expect(first.duration, const Duration(minutes: 48));
      final tram = first.rides.first;
      expect(tram.line!.vehicle, Vehicle.tram);
      expect(tram.line!.color, 0xffbe0d05);
      expect(tram.from.name, 'Elekcyjna 03');
      expect(tram.from.tz, 'Europe/Warsaw');
      expect(tram.stops.first.name, 'PKP Wola (Wolska) 03');
      // The drawn line really joins the two stops.
      expect(distanceKm(tram.points.first, tram.from.position), lessThan(.1));
      expect(distanceKm(tram.points.last, tram.to.position), lessThan(.1));
      expect(first.points.length, greaterThan(tram.points.length));
    });

    test('Katowice: train with platform, then coach', () {
      final page = PlanPage.fromJson(fixtureMap('plan_katowice.json'));
      final rides = page.trips.first.rides.toList();
      expect(rides.map((l) => l.line!.vehicle), [Vehicle.train, Vehicle.coach]);
      expect(rides.first.from.track, '3 t. 4');
    });

    test('thin data still gives a usable leg', () {
      final leg = Leg.fromJson({
        'mode': 'HOVERCRAFT',
        'from': {'name': 'A', 'lat': 1, 'lon': 2},
        'to': {'name': 'B', 'lat': 3, 'lon': 4},
        'startTime': '2026-01-01T10:00:00Z',
        'endTime': '2026-01-01T10:05:00Z',
        'legGeometry': {'points': '', 'precision': 6},
        'alerts': [
          {'headerText': 'Strike'},
          {'headerText': 'Strike'},
          {'headerText': ' '},
        ],
      });
      expect(leg.line!.vehicle, Vehicle.bus);
      expect(leg.line!.label, '?');
      expect(leg.line!.color, isNull);
      expect(leg.points, const [LatLng(1, 2), LatLng(3, 4)]);
      expect(leg.alerts, ['Strike']);
    });
  });

  test('departures ending at the stop are left out', () {
    final row =
        (fixtureMap('stoptimes.json')['stopTimes'] as List).first
            as Map<String, dynamic>;
    final departure = Departure.fromJson(row)!;
    expect(departure.line.label, '13');
    expect(departure.time, departure.scheduled);
    (row['place'] as Map<String, dynamic>)
      ..remove('scheduledDeparture')
      ..['cancelled'] = true;
    expect(Departure.fromJson(row)!.scheduled, departure.time);
    expect(Departure.fromJson(row)!.cancelled, isTrue);
    (row['place'] as Map<String, dynamic>).remove('departure');
    expect(Departure.fromJson(row), isNull);
  });

  group('options', () {
    test('the same lines at other times become one card', () {
      final options = TripOption.group([
        trip(start: 20),
        trip(),
        trip(start: 5, label: '2'),
        trip(start: 20),
      ]);
      expect(options, hasLength(2));
      expect(options.first.trips, hasLength(2));
      expect(options.first.best.start, DateTime.utc(2026));
    });

    test('every order', () {
      final options = TripOption.group([
        trip(label: 'slow', minutes: 90, transfers: 1, walk: 5),
        trip(label: 'direct', start: 10, minutes: 70, walk: 20),
        trip(label: 'quick', start: 40, minutes: 45, transfers: 2, walk: 6),
      ]);
      String first(TripOrder o) =>
          o.sort(options).first.best.rides.first.line!.label;
      expect(first(TripOrder.departure), 'slow');
      expect(first(TripOrder.fastest), 'quick');
      expect(first(TripOrder.arrival), 'direct');
      expect(first(TripOrder.transfers), 'direct');
      expect(first(TripOrder.walking), 'slow');
    });
  });

  group('places', () {
    test('kinds and area', () {
      final found = (jsonDecode(fixture('geocode.json')) as List)
          .cast<Map<String, dynamic>>()
          .map(Place.fromGeocode)
          .toList();
      expect(found.first.name, 'Dworzec Centralny');
      expect(found.first.kind, PlaceKind.poi);
      expect(found.first.area, 'Warszawa, Polska');
      expect(found[1].kind, PlaceKind.stop);
      final reverse = Place.fromGeocode(
        (jsonDecode(fixture('reverse.json')) as List).first
            as Map<String, dynamic>,
      );
      expect(reverse.kind, PlaceKind.address);
      expect(
        Place.fromGeocode(const {
          'type': 'PLACE',
          'name': 'X',
          'lat': 1,
          'lon': 2,
        }).area,
        '',
      );
    });

    test('store keeps favourites and distinct recents, newest first', () async {
      SharedPreferences.setMockInitialValues({});
      final store = PlaceStore(await SharedPreferences.getInstance());
      expect(store.favourite(Favourite.home), isNull);
      expect(store.recent, isEmpty);
      await store.setFavourite(Favourite.home, home);
      expect(store.favourite(Favourite.home), home);
      expect(store.favourite(Favourite.home)!.tz, 'Europe/Warsaw');
      expect(store.favourite(Favourite.work), isNull);
      for (final p in [home, work, home]) {
        await store.addRecent(p);
      }
      expect(store.recent, [home, work]);
      for (var i = 0; i < 12; i++) {
        await store.addRecent(Place(name: '$i', position: const LatLng(0, 0)));
      }
      expect(store.recent, hasLength(8));
      expect(store.recent.first.name, '11');
    });
  });

  group('Transitous', () {
    test('sends the filters and says who it is', () async {
      final server = FakeServer();
      await Transitous(server.client).plan(
        PlanQuery(
          from: home.position,
          to: work.position,
          time: fixedNow,
          arriveBy: true,
          vehicles: {Vehicle.tram, Vehicle.subway},
          wheelchair: true,
        ),
        cursor: 'LATER|1',
      );
      final query = server.plans.single;
      expect(query['fromPlace'], '52.2292,20.9518');
      expect(query['time'], '2026-12-23T19:25:00Z');
      expect(query['arriveBy'], 'true');
      expect(query['transitModes'], 'TRAM,FUNICULAR,AERIAL_LIFT,SUBWAY');
      expect(query['pedestrianProfile'], 'WHEELCHAIR');
      expect(query['pageCursor'], 'LATER|1');
      expect(server.lastHeaders['User-Agent'], appUserAgent);
    });

    test('a browser keeps its own user agent; defaults stay out', () async {
      final server = FakeServer();
      await Transitous(
        server.client,
        sendUserAgent: false,
      ).plan(PlanQuery(from: home.position, to: work.position, time: fixedNow));
      expect(server.lastHeaders, isNot(contains('User-Agent')));
      expect(server.plans.single, isNot(contains('transitModes')));
      expect(server.plans.single, isNot(contains('pedestrianProfile')));
    });

    test('direct trips by mode', () async {
      final direct = await Transitous(FakeServer().client).direct(
        home.position,
        work.position,
        [TravelMode.car, TravelMode.walk, TravelMode.bike],
        fixedNow,
      );
      expect(direct[TravelMode.car]!.duration.inMinutes, 12);
      expect(direct[TravelMode.walk]!.duration.inMinutes, 126);
      expect(direct[TravelMode.bike]!.duration.inMinutes, 38);
    });

    test('reverse with and without a match', () async {
      final server = FakeServer();
      final api = Transitous(server.client);
      final found = await api.reverse(home.position, language: 'pl');
      expect(found!.name, 'Wolska 117');
      server.reverse = '[]';
      expect(await api.reverse(home.position, language: 'pl'), isNull);
    });

    test('every failure is an ApiException', () async {
      Future<void> check(MockClient client, String message) => expectLater(
        Transitous(client).departures(_stop('x'), fixedNow),
        throwsA(
          isA<ApiException>().having((e) => '$e', 'text', contains(message)),
        ),
      );
      await check(MockClient((_) async => http.Response('', 503)), 'HTTP 503');
      await check(
        MockClient((_) async => throw http.ClientException('offline')),
        'offline',
      );
      await check(
        MockClient((_) async => throw TimeoutException('slow')),
        'timeout',
      );
    });
  });

  group('time zones', () {
    test('wall clock there and back', () {
      final utc = DateTime.utc(2026, 7, 1, 10);
      expect(wallClock(utc, 'Europe/Warsaw').hour, 12);
      expect(instantOf(DateTime(2026, 7, 1, 12), 'Europe/Warsaw').toUtc(), utc);
      expect(wallClock(utc, 'Not/AZone'), utc.toLocal());
      expect(instantOf(DateTime(2026, 7, 1, 12), null).hour, 12);
    });

    test('a time that was picked shows on the clock of the device too', () {
      final picked = instantOf(DateTime(2026, 12, 26, 13, 45), 'Europe/Warsaw');
      final same = DateTime.utc(2026, 12, 26, 12, 45);
      // One of the time zone package takes UTC for the zone of the device.
      expect(picked, isNot(isA<TZDateTime>()));
      expect(wallClock(picked, null), same.toLocal());
      expect(
        wallClock(TZDateTime.from(same, getLocation('Asia/Tokyo')), null).hour,
        same.toLocal().hour,
      );
    });
  });

  group('texts', () {
    const en = S('en');
    const pl = S('pl');

    test('durations', () {
      String d(int minutes) => en.duration(Duration(minutes: minutes));
      expect(d(50), '50 min');
      expect(d(120), '2 h');
      expect(d(226), '3 h 46 min');
      expect(d(24 * 60), '1 d');
      expect(d(27 * 60), '1 d 3 h');
    });

    test('distances', () {
      expect(en.distance(183), '180 m');
      expect(en.distance(1240), '1.2 km');
      expect(pl.distance(1240), '1,2 km');
      expect(en.distance(297400), '297 km');
    });

    test('Polish and English plurals', () {
      expect([1, 2].map(en.stops), ['1 stop', '2 stops']);
      expect([1, 2, 5, 12, 22, 112].map(pl.stops), [
        '1 przystanek',
        '2 przystanki',
        '5 przystanków',
        '12 przystanków',
        '22 przystanki',
        '112 przystanków',
      ]);
    });

    test('another day gets its weekday', () {
      String clock(DateTime t) => pl.clock(t, 'Europe/Warsaw', now: fixedNow);
      expect(clock(DateTime.utc(2026, 12, 23, 22, 5)), '23:05');
      expect(clock(DateTime.utc(2026, 12, 23, 23, 35)), '00:35 (czw.)');
    });

    test('nothing is missing in either language', () {
      for (final s in [en, pl]) {
        final all = [
          s.noTrips, s.noRoute, s.arriveBy, s.departAt, s.cancelled, //
          s.delay(3), s.delay(-3), s.platform('3'),
          ...Favourite.values.map(s.favourite),
          ...TravelMode.values.map(s.mode),
          ...Vehicle.values.map(s.vehicle),
          ...TripOrder.values.map(s.order),
        ];
        expect(all, everyElement(isNotEmpty));
        expect(all.toSet(), hasLength(all.length));
      }
      expect(en.delay(3), '3 min late');
      expect(en.delay(-3), '3 min early');
    });
  });

  test('times are sent without fractions, which the server misreads', () async {
    final server = FakeServer();
    final api = Transitous(server.client);
    final time = DateTime.utc(2026, 12, 22, 19, 48, 35, 123, 456);
    await api.plan(
      PlanQuery(from: home.position, to: work.position, time: time),
    );
    await api.direct(home.position, work.position, [TravelMode.walk], time);
    await api.departures(_stop('stop'), time);
    expect(server.requests.map((r) => r.queryParameters['time']).toSet(), {
      '2026-12-22T19:48:35Z',
    });
  });
}
