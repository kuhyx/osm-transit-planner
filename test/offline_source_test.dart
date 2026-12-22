import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/offline/offline_source.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/core/trip.dart';

import 'fake.dart';
import 'offline_fake.dart';

const _all = {
  'plan',
  'direct',
  'geocode',
  'api',
  'reverse-geocode',
  'stoptimes',
};

void main() {
  late Directory folder;
  late FakeServer server;
  late FakeRelease release;
  late Downloads downloads;
  late FailoverSource source;
  setUp(() {
    folder = Directory.systemTemp.createTempSync('offline_test');
    server = FakeServer();
    release = FakeRelease();
    downloads = Downloads(release.client, folder);
    source = fakeFailover(server, downloads);
  });
  tearDown(() => folder.deleteSync(recursive: true));

  Future<void> download() async {
    await downloads.check();
    await downloads.download([OfflinePart.timetable, OfflinePart.places]);
  }

  final noon = query(at(23, 12));

  test('the network answers as long as it can', () async {
    await download();
    expect((await source.plan(noon)).offline, isFalse);
    expect(await source.search('wolska', language: 'pl'), isNotEmpty);
    expect(server.requests, isNotEmpty);
  });

  test('without a network the files answer everything', () async {
    await download();
    server.broken.addAll(_all);
    final page = await source.plan(noon);
    expect(page.offline, isTrue);
    expect(brief(page.trips.last), '12:30 1 Centrum>2 13:01');

    final asked = server.requests.length;
    final next = await source.plan(noon, cursor: page.later);
    expect(next.offline, isTrue);
    expect(server.requests, hasLength(asked));

    final found = await source.search('wolska 117', language: 'pl');
    expect(found.single.name, 'Wolska 117');
    final here = await source.reverse(home.position, language: 'pl');
    expect(here?.name, 'Wolska 117');
    final stop = page.trips.last.legs[1].from;
    final board = await source.departures(stop, at(23, 12));
    expect(board.first.line.label, '1');

    final walk = await source.direct(
      home.position,
      work.position,
      TravelMode.values,
      at(23, 12),
    );
    expect(walk.keys, [TravelMode.walk]);
    final car = await source.direct(home.position, work.position, [
      TravelMode.car,
    ], at(23, 12));
    expect(car, isEmpty);
  });

  test('a slow network is not waited for', () async {
    await download();
    server.gate = Completer();
    expect((await source.plan(noon)).offline, isTrue);
    server.gate!.complete();
  });

  test('the next page of the network is its own', () async {
    await download();
    server.broken.addAll(_all);
    await expectLater(
      source.plan(noon, cursor: 'theirs'),
      throwsA(isA<ApiException>()),
    );
  });

  test('without files, or with none for the day: the network error', () async {
    server.broken.addAll(_all);
    final failure = throwsA(
      isA<ApiException>().having((e) => '$e', 'text', contains('500')),
    );
    await expectLater(source.plan(noon), failure);
    expect(() => source.offline.plan(noon), throwsA(isA<ApiException>()));
    await download();
    await expectLater(source.plan(query(at(31, 12))), failure);
  });
}
