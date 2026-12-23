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

  /// A file of this name asks for the offline data of the regions named in it;
  /// when empty, of those on the device.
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

  /// Downloads the offline data if asked to, or goes on with what was
  /// interrupted, once that costs nothing.
  Future<void> getOffline() async {
    final wish = File('${_folder.path}/$offline');
    final wished = wish.existsSync();
    if (!wished && downloads.queue.isEmpty || await isMetered()) return;
    if (await downloads.getQuietly(wished ? _wanted(wish) : const []) &&
        wish.existsSync()) {
      wish.deleteSync();
    }
  }

  Iterable<String> _wanted(File wish) {
    final named = RegExp(r'\S+')
        .allMatches(wish.readAsStringSync())
        .map((match) => match[0]!)
        .toList();
    if (named.isNotEmpty) return named;
    final own = [for (final region in downloads.own) region.id];
    return own.isEmpty ? const [_home] : own;
  }

  static const _home = 'warsaw';
}
