/// A kind of place to look for, by its tag on OpenStreetMap.
enum PlaceType {
  restaurant('amenity', 'restaurant'),
  fastFood('amenity', 'fast_food'),
  cafe('amenity', 'cafe'),
  bar('amenity', 'bar|pub'),
  groceries('shop', 'supermarket|convenience'),
  bakery('shop', 'bakery'),
  pharmacy('amenity', 'pharmacy'),
  doctor('amenity', 'clinic|doctors|hospital'),
  atm('amenity', 'atm'),
  bank('amenity', 'bank'),
  parcelLocker('amenity', 'parcel_locker'),
  postOffice('amenity', 'post_office'),
  toilets('amenity', 'toilets'),
  fuel('amenity', 'fuel'),
  parking('amenity', 'parking'),
  hotel('tourism', 'hotel|hostel|guest_house'),
  sights('tourism', 'museum|attraction|gallery'),
  cinema('amenity', 'cinema|theatre'),
  mall('shop', 'mall'),
  gym('leisure', 'fitness_centre'),
  hairdresser('shop', 'hairdresser'),
  park('leisure', 'park');

  new(this.key, this.kinds);

  /// What [tags] say a thing is; null when it is none of these.
  static PlaceType? of(Map<String, String> tags) =>
      values.where((c) => c.kinds.split('|').contains(tags[c.key])).firstOrNull;

  final String key;

  /// One or more values of [key], with `|` between them.
  final String kinds;
}
