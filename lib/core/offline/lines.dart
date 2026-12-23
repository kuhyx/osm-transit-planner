import 'dart:typed_data';

/// Many short texts kept as one, a line each: searching them all at once is
/// much faster than one by one.
class Lines {
  new(this._text) {
    final starts = [0];
    for (var i = 0; i < _text.length; i++) {
      if (_text.codeUnitAt(i) == _newline) starts.add(i + 1);
    }
    _starts = Int32List.fromList([...starts, _text.length + 1]);
  }

  static const _newline = 0x0a;
  static const _space = 0x20;

  /// Between the names of one entry: "wien/vienna/wieden".
  static const _or = 0x2f;

  final String _text;
  late final Int32List _starts;

  int get length => _starts.length - 1;
  int lengthOf(int line) => _starts[line + 1] - _starts[line] - 1;
  String operator [](int line) =>
      _text.substring(_starts[line], _starts[line + 1] - 1);

  bool _gap(int at) {
    if (at < 0 || at == _text.length) return true;
    final unit = _text.codeUnitAt(at);
    return unit <= _space || unit == _or;
  }

  /// 1 for each line that has [word], or one that starts with it when its end
  /// is still to be typed; else 0.
  Uint8List having(String word, {required bool typing}) {
    final flags = Uint8List(length);
    var line = 0;
    for (
      var at = _text.indexOf(word);
      at >= 0;
      at = _text.indexOf(word, at + 1)
    ) {
      if (!_gap(at - 1) || !typing && !_gap(at + word.length)) continue;
      while (_starts[line + 1] <= at) {
        line++;
      }
      flags[line] = 1;
    }
    return flags;
  }
}
