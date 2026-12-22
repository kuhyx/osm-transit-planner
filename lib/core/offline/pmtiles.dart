import 'dart:io';
import 'dart:typed_data';

import 'package:osm_transit_planner/core/offline/bytes.dart';

/// A run of tiles, or with no `run` another directory.
typedef _Entry = ({int id, int offset, int length, int run});

/// Reads map tiles from one file in the PMTiles format, version 3.
/// https://github.com/protomaps/PMTiles/blob/main/spec/v3/spec.md
class PmTiles {
  new _(this._file, ByteData header)
    : _leaves = header.getUint64(40, Endian.little),
      _tiles = header.getUint64(56, Endian.little),
      _root = (
        header.getUint64(8, Endian.little),
        header.getUint64(16, Endian.little),
      ),
      _packed = header.getUint8(97) == _gzip,
      _tilesPacked = header.getUint8(98) == _gzip,
      minZoom = header.getUint8(100),
      maxZoom = header.getUint8(101);

  factory open(File file) {
    final access = file.openSync();
    final header = access.readSync(_headerSize);
    if (header.length < _headerSize ||
        String.fromCharCodes(header, 0, 7) != 'PMTiles' ||
        header[7] != 3) {
      access.closeSync();
      throw const FormatException('not a PMTiles file');
    }
    return PmTiles._(access, ByteData.sublistView(header));
  }

  static const _headerSize = 127;
  static const _gzip = 2;

  final RandomAccessFile _file;
  final int _leaves;
  final int _tiles;
  final (int, int) _root;
  final bool _packed;
  final bool _tilesPacked;
  final int minZoom;
  final int maxZoom;
  final Map<int, List<_Entry>> _directories = {};

  Uint8List _read(int offset, int length, {required bool packed}) {
    _file.setPositionSync(offset);
    final bytes = _file.readSync(length);
    return packed ? Uint8List.fromList(gzip.decode(bytes)) : bytes;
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

  void close() => _file.closeSync();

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
