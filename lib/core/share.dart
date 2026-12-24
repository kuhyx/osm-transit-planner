import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart';

const _channel = MethodChannel('osm_transit_planner/share');

/// A short link to a place that Google Maps opens, as does any browser: a pin
/// at the [position], to the metre. With the number Google gives the place
/// (`SavedPlace.id`) it is longer and shows the page of that place, however
/// rough the [position].
///
/// kuhy's calendar app shows such a link as a map, with a circle for a pin when
/// there is a `cid`: keep `readPlace` there in step.
Uri mapsLink(LatLng position, {String? id}) {
  final at = [
    position.latitude,
    position.longitude,
  ].map((n) => n.toStringAsFixed(5)).join(',');
  // Browsers cannot hold a 64 bit number in an int.
  final place = id == null ? '' : '&cid=${BigInt.parse(id, radix: 16)}';
  return Uri.parse('https://maps.google.com/?q=$at$place');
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
