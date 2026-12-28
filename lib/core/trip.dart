import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';

/// Vehicle families the user can switch on and off, with the API modes each
/// one covers.
enum Vehicle {
  train([
    'HIGHSPEED_RAIL',
    'LONG_DISTANCE',
    'NIGHT_RAIL',
    'REGIONAL_FAST_RAIL',
    'REGIONAL_RAIL',
    'SUBURBAN',
    'RAIL',
  ]),
  subway(['SUBWAY']),
  tram(['TRAM', 'FUNICULAR', 'AERIAL_LIFT']),
  bus(['BUS']),
  coach(['COACH']),
  ferry(['FERRY']),
  plane(['AIRPLANE']);

  new(this.apiModes);

  final List<String> apiModes;

  /// Unknown modes (the API adds some now and then) are shown as a bus.
  static Vehicle of(String apiMode) =>
      values.firstWhere((v) => v.apiModes.contains(apiMode), orElse: () => bus);
}

/// The colour of lines that have none of their own.
int vehicleColor(Vehicle v) => switch (v) {
  Vehicle.train => 0xff1a4f9c,
  Vehicle.subway => 0xff0b57d0,
  Vehicle.tram => 0xff8b0000,
  Vehicle.bus => 0xff7b1fa2,
  Vehicle.coach => 0xff2e7d32,
  Vehicle.ferry => 0xff00838f,
  Vehicle.plane => 0xff455a64,
};

/// How to get around: the tabs over the results.
enum TravelMode {
  car('CAR', maxKm: 1500),
  transit('TRANSIT', maxKm: double.infinity),
  walk('WALK', maxKm: 40),
  bike('BIKE', maxKm: 150);

  new(this.apiMode, {required this.maxKm});

  final String apiMode;

  /// Longer trips are not worth asking the free routing server for.
  final double maxKm;
}

DateTime? _time(Object? value) =>
    value == null ? null : DateTime.parse(value as String).toUtc();

List<Map<String, dynamic>> _maps(Object? value) =>
    (value as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();

String? _text(Object? value) {
  final text = (value as String?)?.trim() ?? '';
  return text.isEmpty ? null : text;
}

int? _color(Object? value) {
  final rgb = int.tryParse(_text(value) ?? '', radix: 16);
  return rgb == null ? null : 0xff000000 | rgb;
}

/// One call of a vehicle at a stop, or an end of a walk.
class StopCall {
  const new({
    required this.name,
    required this.position,
    this.stopId,
    this.tz,
    this.arrival,
    this.departure,
    this.track,
    this.cancelled = false,
  });

  factory fromJson(Map<String, dynamic> json) => StopCall(
    name: json['name'] as String,
    position: LatLng(
      (json['lat'] as num).toDouble(),
      (json['lon'] as num).toDouble(),
    ),
    stopId: _text(json['stopId']),
    tz: _text(json['tz']),
    arrival: _time(json['arrival']),
    departure: _time(json['departure']),
    track: _text(json['track']) ?? _text(json['scheduledTrack']),
    cancelled: json['cancelled'] == true,
  );

  final String name;
  final LatLng position;
  final String? stopId;
  final String? tz;
  final DateTime? arrival;
  final DateTime? departure;
  final String? track;
  final bool cancelled;
}

/// Line name, colours and direction, shared by legs and departure boards.
class Line {
  const new({
    required this.vehicle,
    required this.label,
    this.routeId,
    this.headsign,
    this.color,
    this.textColor,
    this.agency,
  });

  factory fromJson(Map<String, dynamic> json) => Line(
    vehicle: Vehicle.of(json['mode'] as String),
    label:
        _text(json['displayName']) ??
        _text(json['routeShortName']) ??
        _text(json['routeLongName']) ??
        '?',
    routeId: _text(json['routeId']),
    headsign: _text(json['headsign']),
    color: _color(json['routeColor']),
    textColor: _color(json['routeTextColor']),
    agency: _text(json['agencyName']),
  );

  final Vehicle vehicle;
  final String label;
  final String? routeId;
  final String? headsign;
  final int? color;
  final int? textColor;
  final String? agency;

  /// The colour to draw it with.
  int get paint => color ?? vehicleColor(vehicle);
}

/// One ride, or one stretch on foot, by bike or by car.
class Leg {
  const new({
    required this.mode,
    required this.from,
    required this.to,
    required this.start,
    required this.end,
    required this.points,
    this.line,
    this.scheduledStart,
    this.realTime = false,
    this.cancelled = false,
    this.distance,
    this.stops = const [],
    this.alerts = const [],
  });

  factory fromJson(Map<String, dynamic> json) {
    final mode = json['mode'] as String;
    final geometry = json['legGeometry'] as Map<String, dynamic>;
    final from = StopCall.fromJson(json['from'] as Map<String, dynamic>);
    final to = StopCall.fromJson(json['to'] as Map<String, dynamic>);
    final points = decodePolyline(
      geometry['points'] as String,
      precision: (geometry['precision'] as num).toInt(),
    );
    return Leg(
      mode: mode,
      from: from,
      to: to,
      start: _time(json['startTime'])!,
      end: _time(json['endTime'])!,
      points: points.isEmpty ? [from.position, to.position] : points,
      line: _streetModes.contains(mode) ? null : Line.fromJson(json),
      scheduledStart: _time(json['scheduledStartTime']),
      realTime: json['realTime'] == true,
      cancelled: json['cancelled'] == true,
      distance: (json['distance'] as num?)?.toDouble(),
      stops: _maps(json['intermediateStops']).map(StopCall.fromJson).toList(),
      alerts: _maps(json['alerts'])
          .map((a) => _text(a['headerText']))
          .nonNulls
          .toSet()
          .toList(),
    );
  }

  static const _streetModes = {'WALK', 'BIKE', 'CAR'};

  final String mode;
  final StopCall from;
  final StopCall to;
  final DateTime start;
  final DateTime end;
  final List<LatLng> points;

  /// Null when no vehicle is ridden.
  final Line? line;
  final DateTime? scheduledStart;
  final bool realTime;
  final bool cancelled;
  final double? distance;
  final List<StopCall> stops;
  final List<String> alerts;

  Duration get duration => end.difference(start);
}

class Itinerary {
  const new({
    required this.start,
    required this.end,
    required this.transfers,
    required this.legs,
  });

  factory fromJson(Map<String, dynamic> json) => Itinerary(
    start: _time(json['startTime'])!,
    end: _time(json['endTime'])!,
    transfers: (json['transfers'] as num).toInt(),
    legs: _maps(json['legs']).map(Leg.fromJson).toList(),
  );

  final DateTime start;
  final DateTime end;
  final int transfers;
  final List<Leg> legs;

  Duration get duration => end.difference(start);

  /// The time zones of its ends, when known.
  String? get startZone => legs.firstOrNull?.from.tz;
  String? get endZone => legs.lastOrNull?.to.tz;

  Iterable<Leg> get rides => legs.where((l) => l.line != null);

  List<String> get lines => [for (final leg in rides) leg.line!.label];

  Duration get walking => legs
      .where((l) => l.mode == 'WALK')
      .fold(Duration.zero, (sum, l) => sum + l.duration);

  List<LatLng> get points => [for (final leg in legs) ...leg.points];

  /// The same way, set off at [time]. For streets only: lines have timetables.
  Itinerary startingAt(DateTime time) {
    final by = time.difference(start);
    return Itinerary(
      start: time,
      end: end.add(by),
      transfers: transfers,
      legs: [
        for (final leg in legs)
          Leg(
            mode: leg.mode,
            from: leg.from,
            to: leg.to,
            start: leg.start.add(by),
            end: leg.end.add(by),
            points: leg.points,
            distance: leg.distance,
          ),
      ],
    );
  }

  /// Same lines from the same stops, whatever the time.
  String get signature =>
      rides.map((l) => '${l.line!.label}@${l.from.name}').join('>');
}

/// One result card: a way to go, and the later departures of the same way.
class TripOption {
  const new(this.trips);

  final List<Itinerary> trips;

  Itinerary get best => trips.first;

  static List<TripOption> group(Iterable<Itinerary> itineraries) {
    final sorted = itineraries.toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    final groups = <String, Map<DateTime, Itinerary>>{};
    for (final trip in sorted) {
      groups
          .putIfAbsent(trip.signature, () => {})
          .putIfAbsent(trip.start, () => trip);
    }
    return [for (final g in groups.values) TripOption(g.values.toList())];
  }

  /// The trip among [options] by [lines] that leaves closest to [time], or null
  /// when none leaves around it: vehicles are late, but not by a quarter.
  static (TripOption, Itinerary)? find(
    List<TripOption> options, {
    required List<String> lines,
    required DateTime time,
  }) {
    Duration off((TripOption, Itinerary) found) =>
        found.$2.start.difference(time).abs();
    final found = [
      for (final option in options)
        if (listEquals(option.best.lines, lines))
          for (final trip in option.trips) (option, trip),
    ]..sort((a, b) => off(a).compareTo(off(b)));
    return found.where((f) => off(f) < const Duration(minutes: 15)).firstOrNull;
  }
}

/// One row of a stop's departure board.
class Departure {
  const new({
    required this.line,
    required this.time,
    required this.scheduled,
    required this.realTime,
    required this.cancelled,
    this.tz,
    this.track,
  });

  /// Null for a row without a departure time (the vehicle ends there).
  static Departure? fromJson(Map<String, dynamic> json) {
    final call = StopCall.fromJson(json['place'] as Map<String, dynamic>);
    final time = call.departure;
    if (time == null) return null;
    final place = json['place'] as Map<String, dynamic>;
    return Departure(
      line: Line.fromJson(json),
      time: time,
      scheduled: _time(place['scheduledDeparture']) ?? time,
      realTime: json['realTime'] == true,
      cancelled: json['cancelled'] == true || call.cancelled,
      tz: call.tz,
      track: call.track,
    );
  }

  final Line line;
  final DateTime time;
  final DateTime scheduled;
  final bool realTime;
  final bool cancelled;
  final String? tz;
  final String? track;
}

class PlanPage {
  const new({
    required this.trips,
    this.earlier,
    this.later,
    this.offline = false,
  });

  factory fromJson(Map<String, dynamic> json) => PlanPage(
    trips: _maps(json['itineraries']).map(Itinerary.fromJson).toList(),
    earlier: _text(json['previousPageCursor']),
    later: _text(json['nextPageCursor']),
  );

  final List<Itinerary> trips;
  final String? earlier;
  final String? later;

  /// Made from downloaded timetables: planned times and estimated walks.
  final bool offline;
}

/// How the result cards are ordered.
enum TripOrder {
  departure,
  fastest,
  arrival,
  transfers,
  walking;

  List<TripOption> sort(List<TripOption> options) {
    int compare(Itinerary a, Itinerary b) => switch (this) {
      departure => 0,
      fastest => a.duration.compareTo(b.duration),
      arrival => a.end.compareTo(b.end),
      transfers => a.transfers.compareTo(b.transfers),
      walking => a.walking.compareTo(b.walking),
    };
    return options.toList()..sort((a, b) {
      final order = compare(a.best, b.best);
      return order != 0 ? order : a.best.start.compareTo(b.best.start);
    });
  }
}
