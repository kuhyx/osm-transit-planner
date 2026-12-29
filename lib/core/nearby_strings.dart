part of 'strings.dart';

/// The texts about places nearby and their reviews.
extension NearbyStrings on S {
  String get nearby => _t('Search nearby', 'Szukaj w pobliżu');
  String get nearbyHint =>
      _t('Żabka, restaurant, ATM…', 'Żabka, restauracja, bankomat…');
  String nearbyText(String text) =>
      _t('Search nearby: $text', 'Szukaj w pobliżu: $text');
  String get nothingNearby =>
      _t('Nothing found within 25 km', 'Brak wyników w promieniu 25 km');
  String get openNow => _t('Open', 'Otwarte');
  String get closedNow => _t('Closed', 'Zamknięte');
  String get noPhoneApp => _t(
    'No app on this device can make calls',
    'Żadna aplikacja na tym urządzeniu nie może dzwonić',
  );

  String get reviews => _t('Reviews', 'Opinie');
  String get noReviews =>
      _t('No open reviews yet', 'Nie ma jeszcze otwartych opinii');
  String get reviewsFailed =>
      _t('Could not load the reviews', 'Nie udało się pobrać opinii');
  String get googleReviews =>
      _t('Reviews on Google Maps', 'Opinie w Mapach Google');
  String get reviewSource => _t(
    'Open reviews: Mangrove, CC BY 4.0',
    'Otwarte opinie: Mangrove, CC BY 4.0',
  );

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
    '24/7' => _t('Open 24 hours', 'Całą dobę'),
    'PH' => _t('Holidays', 'Święta'),
    'off' || 'closed' => _t('closed', 'zamknięte'),
    final day => weekday(
      DateTime(2024, 1, 1 + 'MoTuWeThFrSaSu'.indexOf(day) ~/ 2),
    ),
  };

  String placeType(PlaceType type) {
    final (en, pl) = _typeNames(type);
    return _t(en, pl).split('|').first;
  }

  /// All that a kind of place is called, in both languages.
  List<String> placeTypeNames(PlaceType type) {
    final (en, pl) = _typeNames(type);
    return [...en.split('|'), ...pl.split('|')];
  }

  /// The kind of place that [text] is a name of; null for anything else.
  PlaceType? placeTypeOf(String text) {
    final typed = text.words.join(' ');
    return PlaceType.values
        .where((t) => placeTypeNames(t).any((n) => n.words.join(' ') == typed))
        .firstOrNull;
  }

  static (String, String) _typeNames(PlaceType type) => switch (type) {
    PlaceType.restaurant => (
      'Restaurant|restaurants|food|dinner|lunch',
      'Restauracja|restauracje|jedzenie|obiad',
    ),
    PlaceType.fastFood => (
      'Fast food|takeaway|kebab|burger',
      'Fast food|bar szybkiej obsługi|na wynos',
    ),
    PlaceType.cafe => (
      'Café|cafes|coffee|coffee shop',
      'Kawiarnia|kawiarnie|kawa',
    ),
    PlaceType.bar => ('Bar|bars|pub|pubs|beer', 'Bar|bary|puby|piwo'),
    PlaceType.groceries => (
      'Groceries|grocery|supermarket|supermarkets|convenience store|shop',
      'Sklep spożywczy|spożywczy|sklep|sklepy|supermarkety',
    ),
    PlaceType.bakery => ('Bakery|bakeries|bread', 'Piekarnia|piekarnie|chleb'),
    PlaceType.pharmacy => ('Pharmacy|pharmacies|chemist', 'Apteka|apteki|leki'),
    PlaceType.doctor => (
      'Doctor|doctors|clinic|hospital|hospitals',
      'Lekarz|lekarze|przychodnia|szpital|szpitale',
    ),
    PlaceType.atm => ('ATM|ATMs|cash|cash machine', 'Bankomat|bankomaty'),
    PlaceType.bank => ('Bank|banks', 'Bank|banki'),
    PlaceType.parcelLocker => (
      'Parcel locker|parcel lockers|parcel',
      'Paczkomat|paczkomaty|automat paczkowy|paczka',
    ),
    PlaceType.postOffice => ('Post office|post', 'Poczta|poczty'),
    PlaceType.toilets => ('Toilet|toilets|WC|restroom', 'Toaleta|toalety'),
    PlaceType.fuel => (
      'Petrol station|gas station|fuel|petrol',
      'Stacja paliw|stacja benzynowa|benzyna|paliwo',
    ),
    PlaceType.parking => ('Parking|car park', 'Parking|parkingi'),
    PlaceType.hotel => ('Hotel|hotels|hostel', 'Hotel|hotele|nocleg|noclegi'),
    PlaceType.sights => (
      'Sights|attractions|museum|museums|gallery',
      'Atrakcje|muzeum|muzea|galeria sztuki|zabytki',
    ),
    PlaceType.cinema => (
      'Cinema & theatre|cinema|movies|theatre|theater',
      'Kino i teatr|kino|kina|teatr|teatry',
    ),
    PlaceType.mall => (
      'Shopping centre|mall|malls|shopping mall',
      'Centrum handlowe|galeria handlowa|galeria',
    ),
    PlaceType.gym => ('Gym|gyms|fitness', 'Siłownia|siłownie|klub fitness'),
    PlaceType.hairdresser => (
      'Hairdresser|hairdressers|barber|haircut',
      'Fryzjer|fryzjerzy',
    ),
    PlaceType.park => ('Park|parks', 'Park|parki'),
  };
}
