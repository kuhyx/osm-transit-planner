import 'package:flutter_test/flutter_test.dart';
import 'package:osm_transit_planner/core/opening_hours.dart';

/// 2026-12-28 is a Monday.
bool? _open(String text, int day, int hour, [int minute = 0]) =>
    OpeningHours.tryParse(text)
        ?.isOpen(DateTime(2026, 12, 27 + day, hour, minute));

void main() {
  test('always', () => expect(_open('24/7', 7, 3), isTrue));

  test('days and hours; a later rule replaces an earlier one', () {
    const shop = 'Mo-Sa 06:00-23:00; We off; Su,PH 10:00-20:00';
    expect(_open(shop, 1, 5, 59), isFalse);
    expect(_open(shop, 1, 6), isTrue);
    expect(_open(shop, 1, 23), isFalse);
    expect(_open(shop, 3, 12), isFalse);
    expect(_open(shop, 7, 9), isFalse);
    expect(_open(shop, 7, 19), isTrue);
  });

  test('every day, with a break', () {
    expect(_open('08:00-12:00, 13:00-17:00', 2, 12, 30), isFalse);
    expect(_open('08:00-12:00, 13:00-17:00', 2, 13, 30), isTrue);
  });

  test('past midnight, also from Sunday to Monday', () {
    expect(_open('Fr-Su 18:00-02:00;', 6, 1), isTrue);
    expect(_open('Fr-Su 18:00-02:00', 1, 1), isTrue);
    expect(_open('Fr-Su 18:00-02:00', 5, 1), isFalse);
    expect(_open('Mo-Su 12:00-24:00', 1, 23, 59), isTrue);
  });

  test('days over the end of the week', () {
    expect(_open('Sa-Mo 10:00-12:00', 1, 11), isTrue);
    expect(_open('Sa-Mo 10:00-12:00', 2, 11), isFalse);
  });

  test('no answer to what it cannot read', () {
    for (final odd in ['sunrise-sunset', 'Apr-Oct 10:00-18:00', '18:00+']) {
      expect(_open(odd, 1, 12), isNull, reason: odd);
    }
  });
}
