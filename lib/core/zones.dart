import 'package:timezone/data/latest_all.dart' as data;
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

/// The same instant without a zone of the time zone package, which takes UTC
/// for the zone of the device.
DateTime _plain(DateTime time) =>
    DateTime.fromMicrosecondsSinceEpoch(time.microsecondsSinceEpoch);

/// [time] on the wall clock of [zone], or of the device when it is unknown.
DateTime wallClock(DateTime time, String? zone) {
  final location = _zone(zone);
  return location == null ? _plain(time) : tz.TZDateTime.from(time, location);
}

/// The instant at which the wall clock of [zone] shows the fields of [wall].
DateTime instantOf(DateTime wall, String? zone) {
  final location = _zone(zone);
  final (y, m, d) = (wall.year, wall.month, wall.day);
  return location == null
      ? DateTime(y, m, d, wall.hour, wall.minute)
      : _plain(tz.TZDateTime(location, y, m, d, wall.hour, wall.minute));
}

/// The same clock time in [zone], [days] later.
DateTime addDays(DateTime time, int days, String? zone) {
  final wall = wallClock(time, zone);
  final day = DateTime.utc(wall.year, wall.month, wall.day + days);
  return instantOf(
    day.add(Duration(hours: wall.hour, minutes: wall.minute)),
    zone,
  );
}
