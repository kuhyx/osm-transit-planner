import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/takeout.dart';

import 'takeout_files.dart';

void main() {
  test('positions in links', () {
    const at = LatLng(52.25, 21.02);
    for (final link in [
      '$mapsUrl/search/52.25,21.02',
      '$mapsUrl/search/52.25,+21.02',
      '$mapsUrl?q=52.25%2C21.02',
      '$mapsUrl/@52.25,21.02,17z',
      '$mapsUrl/place/A/@1.0,2.0,3z/data=!3d52.25!4d21.02',
    ]) {
      expect(linkPosition(link), (at, true), reason: link);
    }
    for (final link in [
      '$mapsUrl/search/152.25,21.02',
      '$mapsUrl/place/x/data=!1s0x0:0x1',
      'https://example.com/52.25,21.02',
      'http://[',
    ]) {
      expect(linkPosition(link), isNull, reason: link);
    }
    final (palace, exact) = linkPosition(palaceLink)!;
    expect(distanceKm(palace, const LatLng(52.2318, 21.006)), lessThan(0.1));
    expect(exact, isFalse);
  });

  test('place ids all over the world', () {
    // One S2 cell on each face of the cube, from s2geometry.
    for (final (id, lat, lon) in [
      ('1000000000000000', 0.0, 0.0),
      ('3000000000000000', 0.0, 90.0),
      ('5000000000000000', 90.0, null),
      ('7000000000000000', 0.0, 180.0),
      ('9000000000000000', 0.0, -90.0),
      ('b000000000000000', -90.0, null),
    ]) {
      final at = cellCentre(id);
      expect(at.latitude, closeTo(lat, 0.01), reason: id);
      if (lon != null) {
        expect(at.longitude.abs(), closeTo(lon.abs(), 0.01), reason: id);
      }
    }
    final liberty = cellCentre('89c25090129c363d');
    expect(distanceKm(liberty, const LatLng(40.6892, -74.0445)), lessThan(1));
  });

  test('a list keeps names and notes', () {
    final list = readTakeout(
      'Takeout/Zapisane/🐝 Miód.csv',
      textBytes('''
Tytuł,Notatka,URL,Tagi,Komentarz
"Pasieka ""U Jana"", Wola","good
honey",$palaceLink,,open late
,,$mapsUrl/place/Pod+Lipą/data=!1s0x471ecc8c92692e49:0x1,,
No link,,,,
Shop,,https://example.com,,
$palaceLink
a"b,,$palaceLink'''),
    ).single;
    expect(list.name, '🐝 Miód');
    expect(list.icon, '🐝');
    expect(list.places.map((p) => p.name), [
      'Pasieka "U Jana", Wola',
      'Pod Lipą',
      'x',
      'a"b',
    ]);
    expect(list.places.first.note, 'good\nhoney\nopen late');
  });

  test('known lists have their own look', () {
    expect(SavedStyle.of('Ulubione'), SavedStyle.favourites);
    expect(SavedStyle.of('Want to go'), SavedStyle.wantToGo);
    expect(SavedStyle.of('Kebab'), SavedStyle.other);
    expect(SavedList(name: 'Kebab', places: const []).icon, isNull);
  });

  test('other files are ignored', () {
    final reviews = geoJson([
      {
        'at': [1, 2],
        'google_maps_url': palaceLink,
        'five_star_rating_published': 5,
      },
    ]);
    for (final (name, text) in [
      ('Reviews.json', reviews),
      ('a.json', '{'),
      ('a.json', '[]'),
      ('a.json', '{}'),
      ('videos.csv', 'Title,URL\na,https://youtu.be/x'),
      ('photo.jpg', ''),
      ('README', ''),
    ]) {
      expect(readTakeout(name, textBytes(text)), isEmpty, reason: name);
    }
  });
}
