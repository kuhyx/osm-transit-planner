import 'dart:io';

import 'package:flutter/services.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/saved_places.dart';

const _network = MethodChannel('osm_transit_planner/network');

/// Whether the connection costs money; yes when Android does not know.
Future<bool> askMetered() async =>
    await _network.invokeMethod<bool>('isMetered') ?? true;

/// A folder of the app where the PC leaves what the app should pick up by
/// itself (`adb push`): exports of Google Maps, as `*.zip`, and [offline].
class Inbox {
  const new(
    this._folder, {
    required this.saved,
    required this.downloads,
    this.isMetered = askMetered,
  });

  /// An empty file of this name asks for the offline data.
  static const offline = 'offline';

  final Directory _folder;
  final SavedPlaces saved;
  final Downloads downloads;
  final Future<bool> Function() isMetered;

  /// Imports the exports and removes them. Returns the number of places, or
  /// null when there was no export.
  Future<int?> take() async {
    final exports = <Uint8List>[];
    try {
      // Without a pause, so that a second call finds nothing.
      _folder.createSync(recursive: true);
      for (final file in _folder.listSync().whereType<File>()) {
        if (!file.path.endsWith('.zip')) continue;
        final bytes = file.readAsBytesSync();
        file.deleteSync();
        exports.add(bytes);
      }
    } on FileSystemException {
      // What could be read is still worth importing.
    }
    if (exports.isEmpty) return null;
    var count = 0;
    for (final bytes in exports) {
      count += await saved.import('export.zip', bytes);
    }
    return count;
  }

  /// Downloads the offline data if asked to, once that costs nothing.
  Future<void> getOffline() async {
    final wish = File('${_folder.path}/$offline');
    if (!wish.existsSync() || await isMetered()) return;
    if (await downloads.getAll() && wish.existsSync()) wish.deleteSync();
  }
}
