import 'package:flutter/services.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/strings.dart';

const _service = MethodChannel('osm_transit_planner/downloads');

/// Shows a download as a notification (`DownloadService.kt`). Android then lets
/// it go on while another app or none is on the screen.
class DownloadNotice {
  new(this._downloads);

  final Downloads _downloads;
  (String, int)? _shown;

  Future<void> update(S s) async {
    final progress = _downloads.progress;
    // New timetables that come by themselves are small, and nobody asked.
    if (progress == null || _downloads.queue.isEmpty) {
      if (_shown == null) return;
      _shown = null;
      await _service.invokeMethod<void>('hide');
      return;
    }
    final (:region, :done, :all) = progress;
    final now = (region, all == 0 ? 0 : done * 100 ~/ all);
    if (now == _shown) return;
    _shown = now;
    final name = _downloads.offered[region]?.nameIn(s.language) ?? '';
    await _service.invokeMethod<void>('show', {
      'title': s.downloading(name),
      'text': s.progress(done, all),
      'percent': now.$2,
    });
  }
}
