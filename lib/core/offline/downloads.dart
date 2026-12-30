import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:osm_transit_planner/core/offline/region.dart';

export 'package:osm_transit_planner/core/offline/region.dart';

/// The files for use without the internet: gets them region by region from the
/// GitHub release filled by `scripts/offline/publish.py` and knows which are on
/// the device.
class Downloads extends ChangeNotifier {
  new(
    this._http,
    this._folder, {
    this.now = DateTime.now,
    this.pause = const Duration(seconds: 5),
  }) {
    final old = Directory('${_folder.parent.path}/$_before');
    if (!_list.existsSync() && old.existsSync()) old.renameSync(_folder.path);
    if (_list.existsSync()) {
      final json = jsonDecode(_list.readAsStringSync()) as Map<String, dynamic>;
      installed = _regions(json['regions'] as List<dynamic>);
      queue = (json['queue'] as List<dynamic>).cast();
    }
  }

  /// Names the format of the files: a new one gets a new release.
  static const release = 'offline-3';

  /// The files of the release before are still good.
  static const _before = 'offline-2';
  static const _address =
      'https://github.com/kuhyx/osm-transit-planner/releases/download';

  /// Lists the files. It is not in a release, where replacing it takes a minute
  /// without any.
  static const _manifest =
      'https://raw.githubusercontent.com/kuhyx/osm-transit-planner'
      '/$release-manifest/manifest.json.gz';
  static const _patience = Duration(seconds: 30);
  static const _fresh = Duration(days: 3);
  static const _step = 1000000;
  static const _half = '.part';
  static const _tries = 3;

  final http.Client _http;
  final Directory _folder;
  final DateTime Function() now;

  /// How long to wait before trying again, longer each time.
  final Duration pause;

  /// The countries and regions on the device, and those the release has; empty
  /// until known.
  Map<String, Region> installed = const {};
  Map<String, Region> offered = const {};

  /// The names of the continents by language, in the order to show them.
  Map<String, Map<String, String>> continents = const {};

  /// The regions to download, the first one now. Kept, so that it goes on
  /// after the app was closed.
  List<String> queue = const [];

  /// The bytes got so far and to get, 0 when not known yet; null when nothing
  /// is being downloaded.
  ({String region, int done, int all})? progress;
  bool failed = false;

  /// Why it [failed], and whether the device had no room.
  String cause = '';
  bool full = false;
  int _run = 0;

  /// All bytes ever got: tells whether a try came any further.
  int _got = 0;

  /// Somebody wants more while something else is being downloaded.
  bool _again = false;

  File get _list => _at('installed.json');
  File _at(String name) => File('${_folder.path}/$name');

  static Map<String, Region> _regions(List<dynamic> all) => {
    for (final json in all.cast<Map<String, dynamic>>())
      json['id'] as String: Region.fromJson(json),
  };

  /// The regions on the device, without their countries.
  Iterable<Region> get own => installed.values.where((r) => !r.shared);

  /// The files of [part] on the device, or only those for one of [places].
  List<File> files(OfflinePart part, [List<LatLng>? places]) => [
    for (final region in installed.values)
      if (region.parts[part] case final info?
          when places == null || places.any(region.reaches))
        _at(info.file),
  ];

  /// The parts of a region the release has newer than the device.
  Parts outdated(String id) => {
    for (final MapEntry(key: part, value: info)
        in (offered[id]?.parts ?? const {}).entries)
      if (installed[id]?.parts[part]?.date != info.date) part: info,
  };

  /// The regions that make up a country, without the smaller ones in them.
  Iterable<String> regionsOf(String country) => offered.values
      .where((r) => r.country == country && r.within == null)
      .map((r) => r.id);

  /// How much there is to download for regions, with what they share.
  int sizeToGet(Iterable<String> ids) => Region.sizeOf([
    for (final id in {for (final id in ids) ?offered[id]?.country, ...ids})
      ...outdated(id).values,
  ]);

  /// How much space a region takes, without what it shares.
  int sizeOf(String id) => Region.sizeOf(installed[id]?.parts.values ?? []);

  /// Asks what there is to download.
  Future<void> check() => _guarded(_ask);

  Future<void> _ask() async {
    final answer = await _http.get(Uri.parse(_manifest)).timeout(_patience);
    if (answer.statusCode != HttpStatus.ok) {
      throw http.ClientException('status ${answer.statusCode}');
    }
    final all = jsonDecode(utf8.decode(gzip.decode(answer.bodyBytes))) as Map;
    continents = {
      for (final json
          in (all['continents'] as List).cast<Map<String, dynamic>>())
        json['id'] as String: (json['name'] as Map<String, dynamic>).cast(),
    };
    offered = _regions([
      ...all['countries'] as List,
      ...all['regions'] as List,
    ]);
  }

  /// Gets newer timetables when those on the device get old, and addresses
  /// where there are none. The map is too big to come without being asked for.
  Future<void> refresh() async {
    bool old(Region region) => switch (region.parts[OfflinePart.timetable]) {
      null => false,
      final has => now().difference(has.date) >= _fresh,
    };
    bool bare(Region region) => !region.parts.containsKey(OfflinePart.places);
    final wanted = {
      for (final region in own)
        if (old(region) || bare(region))
          region.id: {
            OfflinePart.timetable,
            if (bare(region)) OfflinePart.places,
          },
    };
    if (wanted.isEmpty) return;
    await check();
    if (!failed && progress == null) {
      await _work((run) async {
        for (final MapEntry(key: id, value: parts) in wanted.entries) {
          if (run == _run) await _region(id, parts, run);
        }
      });
    }
    failed = false;
    if (_again) await resume();
  }

  /// Downloads regions after those already waiting.
  Future<void> get(Iterable<String> ids) {
    queue = [...queue, ...ids.where((id) => !queue.contains(id))];
    _save();
    notifyListeners();
    return resume();
  }

  /// The same when nobody looks, so nobody needs to hear when it fails. False
  /// when it did, or was stopped.
  Future<bool> getQuietly(Iterable<String> ids) async {
    // What it knows may be days old by now.
    await check();
    if (!failed) await get(ids);
    final done = !failed && !queue.any(ids.contains);
    failed = false;
    return done;
  }

  /// Goes on with the regions that are waiting. Tries again by itself: the
  /// phone may have slept or changed networks, or the release has new files.
  Future<void> resume() async {
    _again = progress != null;
    if (queue.isEmpty || _again) return;
    await _work((run) async {
      var tries = 0;
      while (run == _run && queue.isNotEmpty) {
        final id = queue.first;
        final before = _got;
        progress = (region: id, done: 0, all: 0);
        try {
          if (offered.isEmpty || tries > 0) await _ask();
          if (run == _run) await _region(id, OfflinePart.values, run);
          if (run == _run) _finish(id);
          tries = 0;
        } on Exception {
          if (run != _run) return;
          tries = _got > before ? 1 : tries + 1;
          if (tries == _tries) rethrow;
          await Future<void>.delayed(pause * tries);
        }
      }
    });
  }

  Future<void> _work(Future<void> Function(int run) steps) =>
      _guarded(() async {
        final run = ++_run;
        try {
          await steps(run);
        } finally {
          if (run == _run) progress = null;
        }
      });

  /// Gets what is new of [parts] for a region and its country.
  Future<void> _region(String id, Iterable<OfflinePart> parts, int run) async {
    final wanted = [
      for (final owner in [offered[offered[id]?.country], offered[id]].nonNulls)
        for (final MapEntry(key: part, value: info) in outdated(
          owner.id,
        ).entries)
          if (parts.contains(part)) (owner, part, info),
    ];
    progress = (
      region: id,
      done: 0,
      all: Region.sizeOf(wanted.map((w) => w.$3)),
    );
    _folder.createSync(recursive: true);
    for (final (owner, part, info) in wanted) {
      await _fetch(info, run);
      if (run != _run) return;
      installed = {
        ...installed,
        owner.id: owner.having({...?installed[owner.id]?.parts, part: info}),
      };
      _save();
      _tidy();
      notifyListeners();
    }
  }

  /// A region that is there replaces the smaller ones in it, once it has all of
  /// their parts.
  void _finish(String id) {
    queue = [...queue]..remove(id);
    final has = {...?installed[id]?.parts.keys};
    installed = {...installed}
      ..removeWhere((_, r) => r.within == id && has.containsAll(r.parts.keys));
    _save();
    _tidy();
    notifyListeners();
  }

  void _save() {
    _folder.createSync(recursive: true);
    final list = jsonEncode({
      'regions': [...installed.values],
      'queue': queue,
    });
    _at('installed.json.new')
      ..writeAsStringSync(list)
      ..renameSync(_list.path);
  }

  /// Deletes the files nobody needs any more. Half ones stay while the release
  /// has them: the next download goes on where they end.
  void _tidy() {
    Iterable<String> names(Map<String, Region> regions) =>
        regions.values.expand((r) => r.parts.values).map((info) => info.file);
    final wanted = {
      _list.path,
      for (final name in names(installed)) _at(name).path,
      for (final name in names(offered)) _at('$name$_half').path,
    };
    for (final file in _folder.listSync()) {
      final unsure = offered.isEmpty && file.path.endsWith(_half);
      if (!unsure && !wanted.contains(file.path)) file.deleteSync();
    }
  }

  /// Downloads next to the file in use, going on where it stopped last time.
  Future<void> _fetch(PartInfo info, int run) async {
    final half = _at('${info.file}$_half');
    final has = half.existsSync() ? half.lengthSync() : 0;
    if (has < info.size) {
      final request = http.Request(
        'GET',
        Uri.parse('$_address/${info.release}/${info.file}'),
      );
      if (has > 0) request.headers['Range'] = 'bytes=$has-';
      final answer = await _http.send(request).timeout(_patience);
      final goesOn = answer.statusCode == HttpStatus.partialContent;
      if (!goesOn && answer.statusCode != HttpStatus.ok) {
        throw http.ClientException('status ${answer.statusCode}');
      }
      if (goesOn) _advance(has, fresh: false);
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
      // What is thrown away was no step forward.
      _got -= half.lengthSync();
      half.deleteSync();
      throw http.ClientException('${info.file} has another size');
    }
    half.renameSync(_at(info.file).path);
  }

  void _advance(int bytes, {bool fresh = true}) {
    if (fresh) _got += bytes;
    final (:region, :done, :all) = progress!;
    progress = (region: region, done: done + bytes, all: all);
    if (done ~/ _step != (done + bytes) ~/ _step) notifyListeners();
  }

  /// Runs [work], telling before and after; [failed] when it cannot be done.
  Future<void> _guarded(Future<void> Function() work) async {
    failed = false;
    full = false;
    final running = work();
    notifyListeners();
    try {
      await running;
    } on FileSystemException catch (e) {
      failed = true;
      // ENOSPC.
      full = e.osError?.errorCode == 28;
      cause = e.osError?.message ?? e.message;
    } on http.ClientException catch (e) {
      failed = true;
      cause = e.message;
    } on Exception catch (e) {
      failed = true;
      cause = '$e';
    }
    notifyListeners();
  }

  /// Takes regions off the queue; what has come stays for the next time.
  void cancel(Iterable<String> ids) {
    ids.forEach(_stop);
    failed = false;
    _save();
    notifyListeners();
    unawaited(resume());
  }

  void _stop(String id) {
    queue = [...queue]..remove(id);
    if (progress?.region != id) return;
    _run++;
    progress = null;
  }

  /// Removes a region from the device, with its country after the last one.
  void delete(String id) {
    _stop(id);
    final left = {...installed}..remove(id);
    installed = {...left}
      ..removeWhere(
        (country, region) =>
            region.shared && !left.values.any((r) => r.country == country),
      );
    _save();
    _tidy();
    notifyListeners();
    unawaited(resume());
  }
}
