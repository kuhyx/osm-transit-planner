import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Gets map tiles and notices when that does not work.
class TileClient extends http.BaseClient {
  new(this._inner);

  static const _patience = Duration(seconds: 10);

  final http.Client _inner;

  /// Whether the last request got no answer.
  final ValueNotifier<bool> offline = ValueNotifier(false);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    try {
      final answer = await _inner.send(request).timeout(_patience);
      offline.value = false;
      return answer;
    } on http.RequestAbortedException {
      rethrow; // The map has moved on and does not need the tile.
    } on Exception {
      offline.value = true;
      rethrow;
    }
  }

  @override
  void close() {
    _inner.close();
    super.close();
  }
}
