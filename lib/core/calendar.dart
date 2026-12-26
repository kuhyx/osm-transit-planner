import 'package:calendar_handoff/calendar_handoff.dart';
import 'package:flutter/foundation.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/share.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:trip_map/trip_map.dart';

/// Whether kuhy's calendar app can be on this device: it is the only calendar
/// that trips go to, so elsewhere there is no button for it.
bool get hasCalendar =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// [trip] as a calendar entry. A trip by car, bike or on foot is called by its
/// [mode], if given.
CalendarEvent tripEvent(
  S s,
  Itinerary trip,
  Place from,
  Place to, {
  TravelMode mode = TravelMode.transit,
}) {
  final last = trip.legs.length - 1;
  String step(int i, Leg leg) {
    final line = leg.line;
    if (line == null) {
      return [
        if (i > 0 && i < last) '${s.transfer}:',
        s.street(leg.mode),
        s.duration(leg.duration),
        if (leg.distance case final distance?) '(${s.distance(distance)})',
      ].join(' ');
    }
    return s.ride(
      line: '${s.vehicle(line.vehicle)} ${line.label}',
      headsign: line.headsign,
      from: leg.from.name,
      leaves: s.clock(leg.start, leg.from.tz),
      to: leg.to.name,
      arrives: s.clock(leg.end, leg.to.tz),
      details:
          '${s.duration(leg.duration)}, '
          '${s.stops(leg.stops.length + 1)}',
    );
  }

  return CalendarEvent(
    title: mode == TravelMode.transit
        ? s.tripTo(to.name)
        : s.stageTo(mode, to.name),
    start: trip.start,
    end: trip.end,
    location:
        trip.rides.firstOrNull?.from.name ??
        // "My location" says nothing later; a link is a map in the calendar.
        (from.kind == PlaceKind.myLocation
            ? '${mapsLink(from.position)}'
            : from.name),
    description: [
      for (final (i, leg) in trip.legs.indexed) step(i, leg),
      s.arrival(to.name, s.clock(trip.end, to.tz ?? trip.endZone)),
    ].join('\n\n'),
    trip: '${_route(trip, from, to).link}',
  );
}

/// [trip] as other apps keep it, to show it on a map and to open it here again.
TripRoute _route(Itinerary trip, Place from, Place to) {
  TripEnd end(Place place, String? zone) => TripEnd(
    position: place.position,
    // Later on "my location" is somewhere else.
    name: place.kind == PlaceKind.myLocation ? '' : place.name,
    zone: place.tz ?? zone,
  );
  final street = trip.legs.firstWhere(
    (leg) => leg.mode != TravelMode.walk.apiMode,
    orElse: () => trip.legs.first,
  );
  return TripRoute(
    from: end(from, trip.startZone),
    to: end(to, trip.endZone),
    mode: trip.rides.isNotEmpty
        ? TripMode.transit
        : TripMode.values.byName(
            TravelMode.values.firstWhere((m) => m.apiMode == street.mode).name,
          ),
    start: trip.start,
    end: trip.end,
    legs: [
      for (final leg in trip.legs)
        TripLeg(
          points: leg.points,
          color: leg.line?.paint,
          label: leg.line?.label ?? '',
          onFoot: leg.mode == TravelMode.walk.apiMode,
        ),
    ],
  );
}
