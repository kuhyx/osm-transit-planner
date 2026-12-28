import 'dart:async';

import 'package:flutter/foundation.dart';

/// Has a new way found once it is sure that the user left the old one.
class Follower {
  new({required this.isOff, required this.replan});

  final ValueGetter<bool> isOff;
  final AsyncCallback replan;

  /// Positions jump: one that is off for so long is no mistake.
  static const _sure = Duration(seconds: 3);

  /// Between two questions, as the timetables are a free service.
  static const _rest = Duration(seconds: 30);

  Timer? _timer;

  /// Waits for an answer, or rests after one.
  bool _busy = false;
  int _run = 0;

  /// To be called when the position has changed.
  void check() {
    if (_busy) return;
    if (isOff()) {
      _timer ??= Timer(_sure, _go);
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  Future<void> _go() async {
    _timer = null;
    if (!isOff()) return;
    _busy = true;
    final run = _run;
    await replan();
    if (run != _run) return;
    _timer = Timer(_rest, () {
      _timer = null;
      _busy = false;
      check();
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _busy = false;
    _run++;
  }
}
