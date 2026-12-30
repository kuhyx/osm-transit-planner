part of 'strings.dart';

/// The texts about places nearby and their reviews.
extension NearbyStrings on S {
  String get nearby => _t('Nearby', 'Okolica');
  String get nearbyHint => _t('Nearby', 'Okolica');
  String get nothingNearby => _t('Nothing: 25 km', 'Brak: 25 km');
  String get openNow => _t('Open', 'Otwarte');
  String get closedNow => _t('Closed', 'Zamknięte');
  String get noPhoneApp => _t('Phone ✗', 'Telefon ✗');

  String get reviews => _t('Reviews', 'Opinie');
  String get noReviews => _t('Nothing', 'Brak');
  String get reviewsFailed => _t('Failed', 'Błąd');
  String get googleReviews => _t('Google', 'Google');
  String get reviewSource => _t('Mangrove · CC BY 4.0', 'Mangrove · CC BY 4.0');

  /// `4.5`, of five stars.
  String stars(double rating) {
    final text = rating.toStringAsFixed(1);
    return _t(text, text.replaceFirst('.', ','));
  }

  String date(DateTime day) => '${day.day}.${S._two(day.month)}.${day.year}';

  /// OpenStreetMap's [hours] as people read them, a line for each rule.
  String hours(String hours) => hours
      .split(';')
      .map((rule) => rule.trim().replaceAllMapped(_codes, _decode))
      .where((rule) => rule.isNotEmpty)
      .join('\n');

  static final _codes = RegExp(
    r'\b(Mo|Tu|We|Th|Fr|Sa|Su|PH|off|closed)\b|24/7',
  );

  String _decode(Match code) => switch (code[0]!) {
    '24/7' => _t('24 h', '24 h'),
    'PH' => _t('Holidays', 'Święta'),
    'off' || 'closed' => _t('closed', 'zamknięte'),
    final day => weekday(
      DateTime(2024, 1, 1 + 'MoTuWeThFrSaSu'.indexOf(day) ~/ 2),
    ),
  };

  String placeType(PlaceType type) {
    final (en, pl) = _typeName(type);
    return _t(en, pl);
  }

  /// All that a kind of place is called, in both languages.
  List<String> placeTypeNames(PlaceType type) {
    final (en, pl) = _typeName(type);
    final (moreEn, morePl) = synonymsOf(type);
    return [en, ...moreEn, pl, ...morePl];
  }

  /// The kind of place that [text] is a name of; null for anything else.
  PlaceType? placeTypeOf(String text) {
    final typed = text.words.join(' ');
    return PlaceType.values
        .where((t) => placeTypeNames(t).any((n) => n.words.join(' ') == typed))
        .firstOrNull;
  }

  static (String, String) _typeName(PlaceType type) => switch (type) {
    PlaceType.restaurant => ('Restaurant', 'Restauracja'),
    PlaceType.fastFood => ('Takeaway', 'Fastfood'),
    PlaceType.cafe => ('Café', 'Kawiarnia'),
    PlaceType.bar => ('Bar', 'Bar'),
    PlaceType.groceries => ('Groceries', 'Sklep'),
    PlaceType.bakery => ('Bakery', 'Piekarnia'),
    PlaceType.pharmacy => ('Pharmacy', 'Apteka'),
    PlaceType.doctor => ('Doctor', 'Lekarz'),
    PlaceType.atm => ('ATM', 'Bankomat'),
    PlaceType.bank => ('Bank', 'Bank'),
    PlaceType.parcelLocker => ('Locker', 'Paczkomat'),
    PlaceType.postOffice => ('Post', 'Poczta'),
    PlaceType.toilets => ('Toilet', 'Toaleta'),
    PlaceType.fuel => ('Petrol', 'Paliwo'),
    PlaceType.parking => ('Parking', 'Parking'),
    PlaceType.hotel => ('Hotel', 'Hotel'),
    PlaceType.sights => ('Sights', 'Atrakcje'),
    PlaceType.cinema => ('Cinema', 'Kino'),
    PlaceType.mall => ('Mall', 'Galeria'),
    PlaceType.gym => ('Gym', 'Siłownia'),
    PlaceType.hairdresser => ('Hairdresser', 'Fryzjer'),
    PlaceType.park => ('Park', 'Park'),
  };
}
