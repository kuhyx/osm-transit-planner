import 'package:timezone/data/latest_10y.dart' as data;
import 'package:timezone/timezone.dart' as tz;

/// Loads the time zone table; safe to call more than once.
void loadZones() => data.initializeTimeZones();

tz.Location? _zone(String? name) {
  if (name == null) return null;
  try {
    return tz.getLocation(name);
  } on tz.LocationNotFoundException {
    return null;
  }
}

/// [time] on the wall clock of [zone], or of the device when it is unknown.
DateTime wallClock(DateTime time, String? zone) {
  final location = _zone(zone);
  return location == null ? time.toLocal() : tz.TZDateTime.from(time, location);
}

/// The instant at which the wall clock of [zone] shows the fields of [wall].
DateTime instantOf(DateTime wall, String? zone) {
  final location = _zone(zone);
  return location == null
      ? DateTime(wall.year, wall.month, wall.day, wall.hour, wall.minute)
      : tz.TZDateTime(
          location,
          wall.year,
          wall.month,
          wall.day,
          wall.hour,
          wall.minute,
        );
}
