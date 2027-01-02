import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:fuzzy_search/fuzzy_search.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/inbox.dart';
import 'package:osm_transit_planner/core/offline/downloads.dart';
import 'package:osm_transit_planner/core/place.dart';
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

  /// The continents and countries whose insides show.
  final _open = <String>{};
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (_downloads.progress != null) return;
    // Not at once: the map listens too, and may not change during a build.
    unawaited(Future.microtask(_downloads.check));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Asks first when it would come over mobile data.
  Future<void> _get(List<String> ids) async {
    if (await askMetered()) {
      if (!mounted) return;
      final s = S.of(context);
      final go = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.wifi_off),
          title: Text(s.noWifi),
          content: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: 8,
            children: [
              const Icon(Icons.signal_cellular_alt),
              Flexible(child: Text(s.mobileData(_downloads.sizeToGet(ids)))),
            ],
          ),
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

  Widget _row(S s, Region region, {double indent = 0, String? country}) {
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
      contentPadding: EdgeInsets.only(left: indent),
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
          : Text.rich(
              TextSpan(
                children: _facts([
                  if (country != null) (null, country),
                  if (waits) (Icons.hourglass_empty, s.waiting),
                  if (has == null)
                    (null, s.size(size))
                  else if (whole)
                    (null, s.size(_downloads.sizeOf(id)))
                  else
                    (
                      null,
                      s.progress(
                        _downloads.sizeOf(id),
                        _downloads.sizeOf(id) + size,
                      ),
                    ),
                  if (whole && size > 0) (Icons.update, s.size(size)),
                  if (until != null) (Icons.event, s.day(until)),
                ]),
              ),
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

  /// A row that opens and closes what is under it.
  Widget _folder(String id, String name, String? about, {double indent = 0}) {
    final open = _open.contains(id);
    return ListTile(
      contentPadding: EdgeInsets.only(left: indent),
      title: Text(name),
      subtitle: about == null ? null : Text(about),
      trailing: Icon(open ? Icons.expand_less : Icons.expand_more),
      onTap: () => setState(() => open ? _open.remove(id) : _open.add(id)),
    );
  }

  List<Region> _sorted(S s, Iterable<Region> regions) {
    // Without accents, or Österreich would come after Zypern.
    String key(Region region) => region.nameIn(s.language).words.join(' ');
    return regions.toList()..sort((a, b) => key(a).compareTo(key(b)));
  }

  /// The continents, in them the countries and in those the regions, as far as
  /// they are open.
  List<Widget> _world(S s, Map<String, Region> all) => [
    for (final MapEntry(key: id, value: names)
        in _downloads.continents.entries) ...[
      _folder(id, names[s.language] ?? names.values.first, null),
      if (_open.contains(id))
        for (final country in _sorted(
          s,
          all.values.where((r) => r.continent == id),
        ))
          if (country.single)
            _row(s, country, indent: 16)
          else
            ..._country(s, country, all),
    ],
  ];

  /// A country and, when open, its regions, each with the smaller ones in it.
  /// Those are hidden once the bigger one is there.
  List<Widget> _country(S s, Region country, Map<String, Region> all) {
    final regions = _sorted(
      s,
      all.values.where((r) => r.country == country.id),
    );
    final name = country.nameIn(s.language);
    final count = s.regionCount(regions.length);
    final missing = [
      for (final id in _downloads.regionsOf(country.id))
        if (!_downloads.installed.containsKey(id) &&
            !_downloads.queue.contains(id))
          id,
    ];
    return [
      _folder(country.id, name, count, indent: 16),
      if (_open.contains(country.id)) ...[
        if (missing.isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => unawaited(_get(missing)),
            icon: const Icon(Icons.download),
            label: Text(s.wholeCountry(_downloads.sizeToGet(missing))),
          ),
        for (final region in regions)
          if (!all.containsKey(region.within)) ...[
            _row(s, region, indent: 32),
            if (!_downloads.installed.containsKey(region.id) ||
                _downloads.queue.contains(region.id))
              for (final part in regions)
                if (part.within == region.id) _row(s, part, indent: 48),
          ],
      ],
    ];
  }

  /// What is called like the text in the search field, or is in a country that
  /// is.
  List<Widget> _found(S s, Map<String, Region> all) {
    bool isCalled(Region? region) =>
        region != null &&
        region.names.values.any((name) => name.hasWords(_search.text));
    final offered = _sorted(s, all.values.where((r) => !r.shared)).toList();
    final called = [
      for (final region in offered)
        if (isCalled(region) || isCalled(all[region.country])) region,
    ];
    // No search is ever empty: a slip of the finger finds the closest names.
    final found = called.isNotEmpty
        ? called
        : fuzzyFilter(_search.text, offered, (region) => region.names.values);
    return [
      for (final region in found)
        _row(s, region, country: all[region.country]?.nameIn(s.language)),
    ];
  }

  /// What is on the device or on its way there.
  Set<String> get _chosenIds => {
    for (final region in _downloads.own) region.id,
    ..._downloads.queue,
  };

  List<Widget> _chosen(S s, Map<String, Region> all) {
    final ids = _chosenIds;
    if (ids.isEmpty) {
      return [
        const Icon(Icons.download_for_offline_outlined, size: 48),
        Center(child: Text(s.nothingChosen)),
      ];
    }
    final old = [
      for (final region in _downloads.own)
        if (!_downloads.queue.contains(region.id) &&
            _downloads.sizeToGet([region.id]) > 0)
          region.id,
    ];
    final has = _downloads.installed.values.expand((r) => r.parts.values);
    return [
      if (has.isNotEmpty) Text(s.onDevice(Region.sizeOf(has))),
      if (old.isNotEmpty)
        FilledButton(
          onPressed: () => unawaited(_get(old)),
          child: Text(s.updateAll(_downloads.sizeToGet(old))),
        ),
      if (_downloads.queue.isNotEmpty)
        TextButton(
          onPressed: () => _downloads.cancel(_downloads.queue),
          child: Text(s.cancelAll),
        ),
      for (final region in _sorted(s, ids.map((id) => all[id]).nonNulls))
        _row(s, region, country: all[region.country]?.nameIn(s.language)),
    ];
  }

  List<Widget> _all(S s, Map<String, Region> all) => [
    if (_downloads.continents.isNotEmpty) ...[
      const SizedBox(height: 16),
      TextField(
        controller: _search,
        decoration: InputDecoration(
          hintText: s.searchRegion,
          prefixIcon: const Icon(Icons.search),
        ),
      ),
      if (_search.text.trim().isEmpty) ..._world(s, all) else ..._found(s, all),
    ],
    const SizedBox(height: 24),
    Text(s.offlineSources, style: Theme.of(context).textTheme.bodySmall),
  ];

  /// What a download holds, how much of each is on the device, and that it
  /// works with no network.
  Widget _holds(S s) {
    final color = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Icon(Icons.wifi_off, color: color),
              const Icon(Icons.arrow_forward, size: 16),
              Icon(Icons.autorenew, color: color),
              Flexible(
                child: Text(s.offlineAuto, style: TextStyle(color: color)),
              ),
            ],
          ),
          for (final (part, icon) in const [
            (OfflinePart.map, Icons.map),
            (OfflinePart.places, Icons.place),
            (OfflinePart.timetable, Icons.directions_transit),
          ])
            _part(s, part, icon),
        ],
      ),
    );
  }

  /// One offline part; green with a check and its size once on the device.
  Widget _part(S s, OfflinePart part, IconData icon) {
    final has = [
      for (final region in _downloads.installed.values) ?region.parts[part],
    ];
    if (has.isEmpty) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpacing.xs,
        children: [
          Icon(icon, size: 16),
          Flexible(child: Text(s.offlinePart(part))),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        Icon(Icons.check, size: 16, color: context.statusColors.success),
        Flexible(
          child: Text('${s.offlinePart(part)} ${s.size(Region.sizeOf(has))}'),
        ),
      ],
    );
  }

  Widget _failure(S s) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
    child: AppCard(
      padding: EdgeInsets.zero,
      child: ListTile(
        leading: Icon(
          _downloads.full ? Icons.sd_card_alert : Icons.cloud_off,
          color: context.statusColors.danger,
        ),
        title: Text('${s.downloadFailed}: ${_downloads.cause}'),
        trailing: OutlinedButton(
          onPressed: () => unawaited(_retry()),
          child: Text(s.retry),
        ),
      ),
    ),
  );

  /// Two tabs, for the list not to move under the finger when more is chosen.
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return DefaultTabController(
      length: 2,
      child: ListenableBuilder(
        listenable: Listenable.merge([_downloads, _search]),
        builder: (context, _) {
          final all = {..._downloads.installed, ..._downloads.offered};
          return AppPage(
            name: s.offlineTitle,
            tabs: TabBar(
              tabs: [
                Tab(text: s.allRegions),
                Tab(text: s.chosenRegions(_chosenIds.length)),
              ],
            ),
            body: Column(
              children: [
                _holds(s),
                if (_downloads.failed) _failure(s),
                Expanded(
                  child: TabBarView(
                    children: [
                      for (final (at, rows) in [
                        _all(s, all),
                        _chosen(s, all),
                      ].indexed)
                        ListView(
                          key: PageStorageKey(at),
                          padding: const EdgeInsets.all(24).add(AppPage.room),
                          children: rows,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The [facts] about a region in a line, a dot between them.
List<InlineSpan> _facts(List<(IconData?, String)> facts) => [
  for (final (index, (icon, text)) in facts.indexed) ...[
    if (index > 0) const TextSpan(text: ' · '),
    if (icon != null)
      WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: Icon(icon, size: 16),
      ),
    TextSpan(text: text),
  ],
];
