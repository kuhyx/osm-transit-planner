import 'dart:io';
import 'dart:typed_data';

import 'package:osm_transit_planner/core/offline/bytes.dart';

/// A run of tiles, or with no `run` another directory.
typedef _Entry = ({int id, int offset, int length, int run});

/// Reads map tiles from one file in the PMTiles format, version 3.
/// https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md
class PmTiles {
  new _(this._bytes, this.close, this._gunzip, ByteData header)
    : _leaves = _long(header, 40),
      _tiles = _long(header, 56),
      _root = (_long(header, 8), _long(header, 16)),
      _packed = header.getUint8(97) == _gzip,
      _tilesPacked = header.getUint8(98) == _gzip,
      minZoom = header.getUint8(100),
      maxZoom = header.getUint8(101);

  factory open(File file) {
    final access = file.openSync();
    Uint8List read(int offset, int length) {
      access.setPositionSync(offset);
      return access.readSync(length);
    }

    try {
      return PmTiles._checked(read, access.closeSync, gzip.decode);
    } on FormatException {
      access.closeSync();
      rethrow;
    }
  }

  /// A map held in memory: browsers have no files. [gunzip] unpacks a part.
  factory bytes(
    Uint8List data, {
    required List<int> Function(List<int> packed) gunzip,
  }) => PmTiles._checked(
    (offset, length) => Uint8List.sublistView(
      data,
      offset,
      offset + length > data.length ? data.length : offset + length,
    ),
    () {},
    gunzip,
  );

  factory _checked(
    Uint8List Function(int offset, int length) read,
    void Function() close,
    List<int> Function(List<int> packed) gunzip,
  ) {
    final header = read(0, _headerSize);
    if (header.length < _headerSize ||
        String.fromCharCodes(header, 0, 7) != 'PMTiles' ||
        header[7] != 3) {
      throw const FormatException('not a PMTiles file');
    }
    return PmTiles._(read, close, gunzip, ByteData.sublistView(header));
  }

  static const _headerSize = 127;
  static const _gzip = 2;

  /// A 64-bit number in two halves: compiled to JavaScript there is no
  /// `getUint64`.
  static int _long(ByteData data, int at) =>
      data.getUint32(at, Endian.little) +
      data.getUint32(at + 4, Endian.little) * 0x100000000;

  final Uint8List Function(int offset, int length) _bytes;
  final List<int> Function(List<int> packed) _gunzip;
  final void Function() close;
  final int _leaves;
  final int _tiles;
  final (int, int) _root;
  final bool _packed;
  final bool _tilesPacked;
  final int minZoom;
  final int maxZoom;
  final Map<int, List<_Entry>> _directories = {};

  Uint8List _read(int offset, int length, {required bool packed}) {
    final bytes = _bytes(offset, length);
    return packed ? Uint8List.fromList(_gunzip(bytes)) : bytes;
  }

  List<_Entry> _directory(
    int offset,
    int length,
  ) => _directories[offset] ??= () {
    final data = ByteReader(_read(offset, length, packed: _packed));
    final count = data.number();
    List<int> numbers() => List.generate(count, (_) => data.number());
    final (steps, runs) = (numbers(), numbers());
    final (lengths, offsets) = (numbers(), numbers());
    final entries = <_Entry>[];
    for (var i = 0; i < count; i++) {
      final last = entries.lastOrNull;
      entries.add((
        id: (last?.id ?? 0) + steps[i],
        // Zero: right after the one before.
        offset: offsets[i] == 0 ? last!.offset + last.length : offsets[i] - 1,
        length: lengths[i],
        run: runs[i],
      ));
    }
    return entries;
  }();

  /// The tile, or null when the map does not reach there.
  Uint8List? tile(int zoom, int x, int y) {
    final id = tileId(zoom, x, y);
    var (offset, length) = _root;
    while (true) {
      final entry = _directory(
        offset,
        length,
      ).where((e) => e.id <= id).lastOrNull;
      if (entry == null) return null;
      if (entry.run > 0) {
        return id < entry.id + entry.run
            ? _read(_tiles + entry.offset, entry.length, packed: _tilesPacked)
            : null;
      }
      (offset, length) = (_leaves + entry.offset, entry.length);
    }
  }

  /// Tiles are numbered zoom by zoom, along a Hilbert curve.
  static int tileId(int zoom, int column, int row) {
    var id = ((1 << (2 * zoom)) - 1) ~/ 3;
    var (x, y) = (column, row);
    for (var size = (1 << zoom) >> 1; size > 0; size >>= 1) {
      final right = x & size > 0 ? 1 : 0;
      final low = y & size > 0 ? 1 : 0;
      id += size * size * ((3 * right) ^ low);
      if (low == 0) {
        if (right == 1) (x, y) = (size - 1 - x, size - 1 - y);
        (x, y) = (y, x);
      }
    }
    return id;
  }
}
