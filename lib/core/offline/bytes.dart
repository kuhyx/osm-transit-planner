import 'dart:convert';
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

/// Reads a part of a file: less than asked for where it ends.
typedef ReadPart = Uint8List Function(int offset, int length);

typedef Unpack = List<int> Function(List<int> packed);

/// The parts of a file held in memory: browsers have no files.
ReadPart partsOf(Uint8List data) =>
    (offset, length) => Uint8List.sublistView(
      data,
      offset,
      offset + length > data.length ? data.length : offset + length,
    );

/// Reads the compact files written by `scripts/offline/packing.py`.
class ByteReader {
  new(this._data);

  static const _grid = 1e5;

  final Uint8List _data;
  int _at = 0;

  bool get atEnd => _at >= _data.length;

  int number() {
    var value = 0;
    var shift = 0;
    while (true) {
      final byte = _data[_at++];
      value |= (byte & 0x7f) << shift;
      if (byte < 0x80) return value;
      shift += 7;
    }
  }

  int signed() {
    final value = number();
    return value.isOdd ? -(value + 1) ~/ 2 : value ~/ 2;
  }

  bool flag() => number() != 0;

  String text() {
    final length = number();
    final start = _at;
    return utf8.decode(Uint8List.sublistView(_data, start, _at += length));
  }

  List<T> list<T>(T Function() read) =>
      List.generate(number(), (_) => read(), growable: false);

  /// The clocks used in a file, the most common first, and the number of the
  /// one of each of its [count] entries. Old files end before that: they only
  /// have the clock [first].
  (List<String>, Uint8List) zones(String first, int count) {
    final numbers = Uint8List(count);
    if (atEnd) return ([first], numbers);
    final names = list(text);
    if (names.length > 1) {
      for (var i = 0; i < count; i++) {
        numbers[i] = number();
      }
    }
    return (names, numbers);
  }

  /// A position, stored as the way there from the one before.
  LatLng position((int, int) last, void Function((int, int)) keep) {
    final at = (last.$1 + signed(), last.$2 + signed());
    keep(at);
    return LatLng(at.$1 / _grid, at.$2 / _grid);
  }
}
