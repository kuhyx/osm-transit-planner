import 'package:flutter/services.dart';

/// The way to the Android side. For tests, which answer in its place.
const calendarFixChannel = OptionalMethodChannel(
  'osm_transit_planner/calendar',
);

/// What kuhy's calendar app needs, when it did not take the events.
enum CalendarFix { install, update }

/// What his app store can do about that; null without the store, as then
/// nothing can be done from here.
Future<CalendarFix?> calendarFix() async => CalendarFix.values
    .asNameMap()[await calendarFixChannel.invokeMethod<String>('fix')];

/// Opens the app store, where the calendar is installed and updated.
Future<void> openAppStore() => calendarFixChannel.invokeMethod<void>('store');
