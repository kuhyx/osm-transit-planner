import 'dart:convert';
import 'dart:typed_data';

/// What the files of a Takeout export are made of.
const mapsUrl = 'https://www.google.com/maps';
const palaceLink = '$mapsUrl/place/x/data=!4m2!3m1!1s0x471ecc8c92692e49:0x1';

Uint8List textBytes(String text) => utf8.encode(text);

String geoJson(List<Map<String, Object?>> features) => jsonEncode({
  'type': 'FeatureCollection',
  'features': [
    for (final f in features)
      {
        'geometry': {'coordinates': f.remove('at')},
        'properties': f,
      },
  ],
});
