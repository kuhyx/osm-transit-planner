/// The common part of OpenStreetMap's `opening_hours`: `24/7`, and rules like
/// `Mo-Fr 08:00-20:00; Sa 09:00-14:00; Su off`.
class OpeningHours {
  new _(this._days);

  /// Null for anything that goes beyond that: better no answer than a wrong
  /// one.
  static OpeningHours? tryParse(String text) {
    final days = List.filled(7, const <(int, int)>[]);
    for (final rule in text.split(';').map((r) => r.trim())) {
      if (rule.isEmpty) continue;
      if (rule == '24/7') {
        days.fillRange(0, 7, const [(0, _day)]);
        continue;
      }
      final parts = _rule.firstMatch(rule);
      if (parts == null) return null;
      final on = _daysOf(parts.group(1));
      final hours = _hoursOf(parts.group(2)!);
      for (final day in on) {
        days[day] = hours;
      }
    }
    return OpeningHours._(days);
  }

  static const int _day = 24 * 60;
  static const _names = ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'];
  static const _name = '(?:Mo|Tu|We|Th|Fr|Sa|Su|PH)';
  static const _span = r'\d{1,2}:\d\d\s*-\s*\d{1,2}:\d\d';
  static final _rule = RegExp(
    '^(?:($_name(?:\\s*[-,]\\s*$_name)*)\\s+)?'
    '($_span(?:\\s*,\\s*$_span)*|off|closed)\$',
  );

  /// Minutes of each day, from Monday on, that places are open; an end after
  /// midnight is more than [_day].
  final List<List<(int, int)>> _days;

  /// All days without [text]. Holidays (`PH`) are not known here.
  static Set<int> _daysOf(String? text) => {
    if (text == null)
      for (var day = 0; day < 7; day++) day
    else
      for (final part in text.replaceAll(' ', '').split(','))
        if (part.split('-').map(_names.indexOf).toList()
            case [final first, ...] && final ends when !ends.contains(-1))
          for (var i = 0; i <= (ends.last - first) % 7; i++) (first + i) % 7,
  };

  static List<(int, int)> _hoursOf(String text) => [
    if (text.contains(':'))
      for (final span in text.split(','))
        if (span.split('-').map(_minutes).toList() case [final from, final to])
          (from, to > from ? to : to + _day),
  ];

  static int _minutes(String clock) {
    final [hours, minutes] = clock.trim().split(':').map(int.parse).toList();
    return hours * 60 + minutes;
  }

  /// Whether it is open at [wall], the clock time at the place.
  bool isOpen(DateTime wall) {
    final now = wall.hour * 60 + wall.minute;
    final today = wall.weekday - 1;
    bool within(int day, int minute) =>
        _days[day].any((h) => h.$1 <= minute && minute < h.$2);
    return within(today, now) || within((today + 6) % 7, now + _day);
  }
}
