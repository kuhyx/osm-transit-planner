import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// What can be used without the internet, the smallest first.
enum OfflinePart { timetable, places, map }

class PartInfo {
  const new({
    required this.file,
    required this.size,
    required this.date,
    this.until,
  });

  factory fromJson(Map<String, dynamic> json) => PartInfo(
    file: json['file'] as String,
    size: json['size'] as int,
    date: DateTime.parse(json['date'] as String),
    until: switch (json['until']) {
      final String day => DateTime.parse(day),
      _ => null,
    },
  );

  final String file;
  final int size;
  final DateTime date;

  /// The last day a timetable knows.
  final DateTime? until;

  Map<String, Object> toJson() => {
    'file': file,
    'size': size,
    'date': date.toIso8601String(),
    'until': ?until?.toIso8601String(),
  };
}

typedef Parts = Map<OfflinePart, PartInfo>;

/// The files for use without the internet: gets them from the GitHub release
/// filled by `scripts/offline/publish.py` and knows which are on the device.
class Downloads extends ChangeNotifier {
  new(this._http, this._folder, {this.now = DateTime.now}) {
    final list = _list;
    if (list.existsSync()) installed = _parts(list.readAsStringSync());
  }

  /// Names the format of the files: a new one gets a new release.
  static const release = 'offline-1';
  static const _address =
      'https://github.com/kuhyx/osm-transit-planner/releases/download/$release';
  static const _patience = Duration(seconds: 30);
  static const _fresh = Duration(days: 3);
  static const _step = 1000000;

  final http.Client _http;
  final Directory _folder;
  final DateTime Function() now;

  /// What is on the device, and what the release has; empty until known.
  Parts installed = const {};
  Parts offered = const {};

  /// The bytes got so far and to get; null when nothing is being downloaded.
  ({int done, int all})? progress;
  bool failed = false;
  int _run = 0;

  File get _list => File('${_folder.path}/installed.json');

  static Parts _parts(String json) {
    final all = jsonDecode(json) as Map<String, dynamic>;
    return {
      for (final part in OfflinePart.values)
        if (all[part.name] case final Map<String, dynamic> info)
          part: PartInfo.fromJson(info),
    };
  }

  static int sizeOf(Iterable<PartInfo> parts) =>
      parts.fold(0, (sum, part) => sum + part.size);

  /// Null while it is not downloaded.
  File? file(OfflinePart part) => switch (installed[part]) {
    null => null,
    final info => _at(info.file),
  };

  File _at(String name) => File('${_folder.path}/$name');

  /// The parts the release has newer than the device.
  Parts get outdated => {
    for (final MapEntry(key: part, value: info) in offered.entries)
      if (installed[part]?.date != info.date) part: info,
  };

  /// Asks what there is to download.
  Future<void> check() => _guarded(() async {
    final answer = await _http
        .get(Uri.parse('$_address/manifest.json'))
        .timeout(_patience);
    if (answer.statusCode != HttpStatus.ok) {
      throw http.ClientException('status ${answer.statusCode}');
    }
    offered = _parts(answer.body);
  });

  /// Gets newer timetables when those on the device get old. The map is too
  /// big to be downloaded without being asked.
  Future<void> refresh() async {
    final has = installed[OfflinePart.timetable];
    if (has == null || now().difference(has.date) < _fresh) return;
    await _quietly({OfflinePart.timetable});
  }

  /// Gets everything the release has. False when that went wrong or another
  /// download is running; true also when the user stopped it.
  Future<bool> getAll() => _quietly(OfflinePart.values);

  /// Nobody waits for this download, so nobody needs to hear when it fails.
  Future<bool> _quietly(Iterable<OfflinePart> parts) async {
    await check();
    if (progress != null) return false;
    if (!failed) await download(parts);
    final done = !failed;
    failed = false;
    return done;
  }

  /// Gets what is [outdated] of [parts].
  Future<void> download([Iterable<OfflinePart> parts = OfflinePart.values]) =>
      _guarded(() async {
        final run = ++_run;
        final wanted = {...outdated}..removeWhere((p, _) => !parts.contains(p));
        if (wanted.isEmpty) return;
        _folder.createSync(recursive: true);
        progress = (done: 0, all: sizeOf(wanted.values));
        try {
          for (final MapEntry(key: part, value: info) in wanted.entries) {
            await _fetch(info, run);
            if (run != _run) return;
            installed = {...installed, part: info};
            _list.writeAsStringSync(
              jsonEncode(installed.map((p, i) => MapEntry(p.name, i.toJson()))),
            );
            notifyListeners();
          }
        } finally {
          if (run == _run) progress = null;
        }
      });

  /// Downloads next to the file in use, going on where it stopped last time.
  Future<void> _fetch(PartInfo info, int run) async {
    final half = _at('${info.file}.${info.date.millisecondsSinceEpoch}.part');
    final has = half.existsSync() ? half.lengthSync() : 0;
    if (has < info.size) {
      final request = http.Request('GET', Uri.parse('$_address/${info.file}'));
      if (has > 0) request.headers['Range'] = 'bytes=$has-';
      final answer = await _http.send(request).timeout(_patience);
      final goesOn = answer.statusCode == HttpStatus.partialContent;
      if (!goesOn && answer.statusCode != HttpStatus.ok) {
        throw http.ClientException('status ${answer.statusCode}');
      }
      if (goesOn) _advance(has);
      final sink = half.openWrite(
        mode: goesOn ? FileMode.append : FileMode.write,
      );
      try {
        await sink.addStream(
          answer.stream.timeout(_patience).takeWhile((_) => run == _run).map((
            bytes,
          ) {
            _advance(bytes.length);
            return bytes;
          }),
        );
      } finally {
        await sink.close();
      }
      if (run != _run) return;
    }
    if (half.lengthSync() != info.size) {
      half.deleteSync();
      throw http.ClientException('${info.file} has another size');
    }
    half.renameSync(_at(info.file).path);
  }

  void _advance(int bytes) {
    final (:done, :all) = progress!;
    progress = (done: done + bytes, all: all);
    if (done ~/ _step != (done + bytes) ~/ _step) notifyListeners();
  }

  /// Runs [work], telling before and after; [failed] when it cannot be done.
  Future<void> _guarded(Future<void> Function() work) async {
    failed = false;
    final running = work();
    notifyListeners();
    try {
      await running;
    } on Exception {
      failed = true;
    }
    notifyListeners();
  }

  /// Stops the download; what has come stays for the next time.
  void cancel() {
    _run++;
    progress = null;
    notifyListeners();
  }

  /// Removes all files from the device.
  void delete() {
    cancel();
    installed = const {};
    if (_folder.existsSync()) _folder.deleteSync(recursive: true);
    notifyListeners();
  }
}
