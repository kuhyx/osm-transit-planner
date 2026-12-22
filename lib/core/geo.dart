import 'package:latlong2/latlong.dart';

/// Decodes a Google-style encoded polyline with [precision] decimal places.
List<LatLng> decodePolyline(String encoded, {int precision = 6}) {
  var factor = 1.0;
  for (var i = 0; i < precision; i++) {
    factor *= 10;
  }
  final points = <LatLng>[];
  var index = 0;
  var lat = 0;
  var lon = 0;

  int next() {
    var shift = 0;
    var result = 0;
    int byte;
    do {
      byte = encoded.codeUnitAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    // Not `~`: compiled to JavaScript that would give an unsigned number.
    return result.isOdd ? -(result >> 1) - 1 : result >> 1;
  }

  while (index < encoded.length) {
    lat += next();
    lon += next();
    points.add(LatLng(lat / factor, lon / factor));
  }
  return points;
}

double distanceKm(LatLng a, LatLng b) =>
    const Distance().as(LengthUnit.Meter, a, b) / 1000;
