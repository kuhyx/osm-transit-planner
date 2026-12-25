import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/share.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:url_launcher/url_launcher.dart';

/// A trip as a calendar entry.
@immutable
class CalendarEvent {
  const new({
    required this.title,
    required this.start,
    required this.end,
    required this.location,
    required this.description,
  });

  /// A trip by car, bike or on foot is called by its [mode], if given.
  factory trip(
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
    );
  }

  static const _channel = MethodChannel('osm_transit_planner/calendar');

  final String title;
  final DateTime start;
  final DateTime end;
  final String location;
  final String description;

  /// Opens the calendar app with this entry filled in, ready to be saved.
  /// Browsers get the same form of Google Calendar. False if nothing opened.
  Future<bool> add() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return await _channel.invokeMethod<bool>('add', _values) ?? false;
    }
    return await launchUrl(
      Uri.https('calendar.google.com', '/calendar/render', {
        'action': 'TEMPLATE',
        'text': title,
        'dates': '${_basic(start)}/${_basic(end)}',
        'location': location,
        'details': description,
      }),
    );
  }

  /// Hands all [events] to kuhy's calendar app, the only one that takes several
  /// at once. Android only; false if the app is missing or too old.
  static Future<bool> addAll(List<CalendarEvent> events) async =>
      await _channel.invokeMethod<bool>(
        'addAll',
        jsonEncode([for (final event in events) event._values]),
      ) ??
      false;

  Map<String, Object> get _values => {
    'title': title,
    'start': start.millisecondsSinceEpoch,
    'end': end.millisecondsSinceEpoch,
    'location': location,
    'description': description,
  };

  static String _basic(DateTime time) =>
      '${time.toUtc().toIso8601String().split('.').first}Z'.replaceAll(
        RegExp('[-:]'),
        '',
      );
}
