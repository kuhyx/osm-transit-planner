import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/strings.dart';

/// Download, update and delete regions for use without the internet.
class OfflinePage extends StatefulWidget {
  const new({required this.downloads, super.key});

  final Downloads downloads;

  @override
  State<OfflinePage> createState() => _OfflinePageState();
}

class _OfflinePageState extends State<OfflinePage> {
  Downloads get _downloads => widget.downloads;

  @override
  void initState() {
    super.initState();
    if (_downloads.progress != null) return;
    // Not at once: the map listens too, and may not change during a build.
    unawaited(Future.microtask(_downloads.check));
  }

  /// Asks first when it would come over mobile data.
  Future<void> _get(List<String> ids) async {
    if (await askMetered()) {
      if (!mounted) return;
      final s = S.of(context);
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(s.noWifi),
          content: Text(s.mobileData(_downloads.sizeToGet(ids))),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(s.downloadAnyway),
            ),
          ],
        ),
      );
      if (go != true) return;
    }
    await _downloads.get(ids);
  }

  Future<void> _retry() async {
    await _downloads.check();
    if (!_downloads.failed) await _downloads.resume();
  }

  Widget _button(String tooltip, IconData icon, VoidCallback onPressed) =>
      IconButton(tooltip: tooltip, icon: Icon(icon), onPressed: onPressed);

  Widget _row(S s, Region region) {
    final id = region.id;
    final name = region.nameIn(s.language);
    final has = _downloads.installed[id];
    final size = _downloads.sizeToGet([id]);
    final progress = switch (_downloads.progress) {
      final now? when now.region == id => now,
      _ => null,
    };
    final waits = _downloads.queue.contains(id);
    final until = has?.parts[OfflinePart.timetable]?.until;
    // The map comes last, so a stopped download can leave the rest.
    final whole = has != null && region.parts.keys.every(has.parts.containsKey);
    return ListTile(
      contentPadding: EdgeInsets.only(left: region.within == null ? 0 : 24),
      leading: Icon(whole ? Icons.offline_pin : Icons.map_outlined),
      title: Text(name),
      subtitle: progress != null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 4,
              children: [
                Text(s.progress(progress.done, progress.all)),
                LinearProgressIndicator(
                  value: progress.all == 0
                      ? null
                      : progress.done / progress.all,
                ),
              ],
            )
          : Text(
              [
                if (waits) s.waiting,
                if (has == null)
                  s.size(size)
                else if (whole)
                  s.size(_downloads.sizeOf(id))
                else
                  s.progress(
                    _downloads.sizeOf(id),
                    _downloads.sizeOf(id) + size,
                  ),
                if (whole && size > 0) s.update(size),
                if (until != null) s.validUntil(until),
              ].join(' · '),
            ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (waits)
            _button('${s.cancel}: $name', Icons.close, () {
              _downloads.cancel([id]);
            })
          else ...[
            if (size > 0)
              _button(
                '${whole ? s.updateOne : s.download}: $name',
                whole ? Icons.update : Icons.download,
                () => unawaited(_get([id])),
              ),
            if (has != null)
              _button('${s.delete}: $name', Icons.delete_outline, () {
                _downloads.delete(id);
              }),
          ],
        ],
      ),
    );
  }

  /// The regions of a country, each with the smaller ones in it. Those are
  /// hidden once the bigger one is there.
  List<Widget> _country(S s, Region country, Map<String, Region> all) {
    final regions = all.values.where((r) => r.country == country.id).toList();
    final missing = [
      for (final id in _downloads.regionsOf(country.id))
        if (!_downloads.installed.containsKey(id) &&
            !_downloads.queue.contains(id))
          id,
    ];
    return [
      Text(
        country.nameIn(s.language),
        style: Theme.of(context).textTheme.titleLarge,
      ),
      if (missing.isNotEmpty)
        FilledButton.icon(
          onPressed: () => unawaited(_get(missing)),
          icon: const Icon(Icons.download),
          label: Text(s.wholeCountry(_downloads.sizeToGet(missing))),
        ),
      for (final region in regions)
        if (!all.containsKey(region.within)) ...[
          _row(s, region),
          if (!_downloads.installed.containsKey(region.id) ||
              _downloads.queue.contains(region.id))
            for (final part in regions)
              if (part.within == region.id) _row(s, part),
        ],
    ];
  }

  List<Widget> _summary(S s) {
    final own = [for (final region in _downloads.own) region.id];
    final old = [
      for (final id in own)
        if (!_downloads.queue.contains(id) && _downloads.sizeToGet([id]) > 0)
          id,
    ];
    final all = _downloads.installed.values.expand((r) => r.parts.values);
    return [
      if (own.isNotEmpty) Text(s.onDevice(Region.sizeOf(all))),
      if (old.isNotEmpty)
        FilledButton.tonal(
          onPressed: () => unawaited(_get(old)),
          child: Text(s.updateAll(_downloads.sizeToGet(old))),
        ),
      if (_downloads.queue.isNotEmpty)
        TextButton(
          onPressed: () => _downloads.cancel(_downloads.queue),
          child: Text(s.cancelAll),
        ),
      if (_downloads.failed) ...[
        Text(s.downloadFailed),
        FilledButton.tonal(
          onPressed: () => unawaited(_retry()),
          child: Text(s.retry),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.offlineTitle)),
      body: ListenableBuilder(
        listenable: _downloads,
        builder: (context, _) {
          final all = {..._downloads.installed, ..._downloads.offered};
          return ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text(s.offlineAbout),
              const SizedBox(height: 16),
              ..._summary(s),
              const SizedBox(height: 16),
              for (final region in all.values)
                if (region.country == null) ..._country(s, region, all),
              const SizedBox(height: 24),
              Text(
                s.offlineSources,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          );
        },
      ),
    );
  }
}
