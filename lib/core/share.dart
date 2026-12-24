import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

const _channel = MethodChannel('osm_transit_planner/share');

/// A link to a place that Google Maps opens, as does any browser. With the
/// number Google gives the place (`SavedPlace.id`) it shows the page of that
/// place, however rough the [position]; else a pin.
Uri mapsLink(LatLng position, {String? id}) =>
    Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': [
        position.latitude,
        position.longitude,
      ].map((n) => n.toStringAsFixed(6)).join(','),
      if (id != null) 'query_place_id': _googleId(id),
    });

/// Google's public id of a place: a protocol buffer with the map cell of the
/// place, which may be left at zero, and its number.
String _googleId(String id) {
  final hex = id.padLeft(16, '0');
  return base64Url
      .encode([
        ...[0x0a, 0x12, 0x09],
        ...List.filled(8, 0),
        0x11,
        // Byte by byte: browsers cannot hold a 64 bit number.
        for (var i = 14; i >= 0; i -= 2)
          int.parse(hex.substring(i, i + 2), radix: 16),
      ])
      .replaceAll('=', '');
}

/// Lets the user send [text] with an app of the phone. Elsewhere it goes to
/// the clipboard; true then.
Future<bool> shareText(String text, {required String title}) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    await _channel.invokeMethod<void>('send', {'title': title, 'text': text});
    return false;
  }
  await Clipboard.setData(ClipboardData(text: text));
  return true;
}
