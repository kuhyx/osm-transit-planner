import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/locator.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/way.dart';

import 'town.dart';

Itinerary trip(List<List<LatLng>> walks, {Line? line}) {
  final now = DateTime.utc(2026, 12, 23);
  return Itinerary(
    start: now,
    end: now,
    transfers: 0,
    legs: [for (final points in walks) walk(points, now, now, line)],
  );
}

const bus = Line(vehicle: Vehicle.bus, label: '1');

void main() {
  bool left(Way way, LatLng at, {double accuracy = 5}) =>
      way.isLeftBy(Fix(at, accuracy: accuracy));

  group('a street', () {
    // 400 m east, then 400 m north.
    final way = Way(
      [
        trip([
          [at(0), at(400), at(400, 400)],
        ]),
      ],
      from: at(0),
      to: at(400, 400),
    );

    test('is as wide as a street', () {
      expect(left(way, at(200)), isFalse);
      expect(left(way, at(200, 30)), isFalse);
      expect(left(way, at(200, 40)), isTrue);
      expect(left(way, at(430, 200)), isFalse);
      expect(left(way, at(500, 200)), isTrue);
    });

    test('ends at its ends', () {
      expect(left(way, at(-30)), isFalse);
      expect(left(way, at(-40)), isTrue);
    });

    test('is not left as long as that is not sure', () {
      expect(left(way, at(200, 60)), isTrue);
      expect(left(way, at(200, 60), accuracy: 40), isFalse);
      expect(left(way, at(200, 5000), accuracy: 101), isFalse);
    });
  });

  test('a line may stray from its stops, and more the farther they are', () {
    final way = Way(
      [
        trip([
          [at(0), at(8000), at(8400)],
        ], line: bus),
      ],
      from: at(0),
      to: at(8400),
    );
    expect(left(way, at(8750)), isFalse);
    expect(left(way, at(4000, 2200)), isFalse);
    expect(left(way, at(4000, 2400)), isTrue);
  });

  test('a walk that is a straight line is a guess', () {
    final way = Way(
      [
        trip([
          [at(0), at(1000)],
        ]),
      ],
      from: at(0),
      to: at(1000),
    );
    expect(left(way, at(500, 500)), isFalse);
    expect(left(way, at(500, 550)), isTrue);
  });

  test('so is the way to the first street and from the last one', () {
    final way = Way(
      [
        trip([
          [at(200), at(400), at(600)],
        ]),
      ],
      from: at(0),
      to: at(600, 200),
    );
    expect(left(way, at(100, 120)), isFalse);
    expect(left(way, at(100, 150)), isTrue);
    expect(left(way, at(700, 100)), isFalse);
    expect(left(way, at(400, 50)), isTrue);
  });

  test('any of several ways will do', () {
    final way = Way(
      [
        trip([
          [at(0), at(200), at(400)],
        ]),
        trip([
          [at(0), at(0, 400), at(400, 400), at(400)],
        ]),
      ],
      from: at(0),
      to: at(400),
    );
    expect(left(way, at(300)), isFalse);
    expect(left(way, at(0, 150)), isFalse);
    expect(left(way, at(200, 200)), isTrue);
  });

  test('no way at all cannot be left', () {
    final now = DateTime.utc(2026);
    final empty = Itinerary(start: now, end: now, transfers: 0, legs: const []);
    expect(left(Way([empty], from: at(0), to: at(400)), at(900)), isFalse);
    expect(left(Way(const [], from: at(0), to: at(400)), at(900)), isFalse);
  });

  test('ways across the date line are not around the world', () {
    LatLng fiji(double lon) => LatLng(-17, lon);
    final way = Way(
      [
        trip([
          [fiji(179.999), fiji(-179.999), fiji(-179.99)],
        ]),
      ],
      from: fiji(179.999),
      to: fiji(-179.99),
    );
    expect(left(way, fiji(-179.9995)), isFalse);
    expect(left(way, fiji(179.99)), isTrue);
  });
}
