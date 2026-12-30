import 'package:osm_transit_planner/core/place_type.dart';

/// The other names of [type]: the English ones, then the Polish ones.
(List<String>, List<String>) synonymsOf(PlaceType type) {
  final (en, pl) = _synonyms[type]!;
  return (en.split('|'), pl.split('|'));
}

/// What else each kind of place is called (English, Polish), `|` between the
/// names. Only typed text is matched against these: no screen shows them.
const Map<PlaceType, (String, String)> _synonyms = {
  PlaceType.restaurant: (
    'restaurants|food|dinner|lunch',
    'restauracje|jedzenie|obiad',
  ),
  PlaceType.fastFood: (
    'fast food|kebab|burger',
    'fast food|bar szybkiej obsługi|na wynos',
  ),
  PlaceType.cafe: ('cafes|coffee|coffee shop', 'kawiarnie|kawa'),
  PlaceType.bar: ('bars|pub|pubs|beer', 'bary|puby|piwo'),
  PlaceType.groceries: (
    'grocery|supermarket|supermarkets|convenience store|shop',
    'sklep spożywczy|spożywczy|sklepy|supermarkety',
  ),
  PlaceType.bakery: ('bakeries|bread', 'piekarnie|chleb'),
  PlaceType.pharmacy: ('pharmacies|chemist', 'apteki|leki'),
  PlaceType.doctor: (
    'doctors|clinic|hospital|hospitals',
    'lekarze|przychodnia|szpital|szpitale',
  ),
  PlaceType.atm: ('ATMs|cash|cash machine', 'bankomaty'),
  PlaceType.bank: ('banks', 'banki'),
  PlaceType.parcelLocker: (
    'parcel locker|parcel lockers|parcel',
    'paczkomaty|automat paczkowy|paczka',
  ),
  PlaceType.postOffice: ('post office', 'poczty'),
  PlaceType.toilets: ('toilets|WC|restroom', 'toalety'),
  PlaceType.fuel: (
    'petrol station|gas station|fuel',
    'stacja paliw|stacja benzynowa|benzyna',
  ),
  PlaceType.parking: ('car park', 'parkingi'),
  PlaceType.hotel: ('hotels|hostel', 'hotele|nocleg|noclegi'),
  PlaceType.sights: (
    'attractions|museum|museums|gallery',
    'muzeum|muzea|galeria sztuki|zabytki',
  ),
  PlaceType.cinema: (
    'cinema & theatre|movies|theatre|theater',
    'kino i teatr|kina|teatr|teatry',
  ),
  PlaceType.mall: (
    'shopping centre|malls|shopping mall',
    'centrum handlowe|galeria handlowa',
  ),
  PlaceType.gym: ('gyms|fitness', 'siłownie|klub fitness'),
  PlaceType.hairdresser: ('hairdressers|barber|haircut', 'fryzjerzy'),
  PlaceType.park: ('parks', 'parki'),
};
