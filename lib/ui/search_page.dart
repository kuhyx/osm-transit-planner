import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:fuzzy_search/fuzzy_search.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/transitous.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';

/// Finds a place by text; pops with the chosen [Place].
class SearchPage extends StatefulWidget {
  const new({
    required this.planner,
    required this.title,
    this.favourites = true,
    super.key,
  });

  final Planner planner;
  final String title;

  /// Off while choosing what home or work is.
  final bool favourites;

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  static const _typingPause = Duration(milliseconds: 350);
  static const _nearbyKm = 50;
  static const _mostSaved = 5;

  Timer? _timer;
  String _text = '';
  List<Place>? _found;
  bool _failed = false;
  String _cause = '';
  bool _askingCompanies = false;
  LatLng? _here;
  int _searches = 0;

  PlaceStore get _store => widget.planner.store;

  /// Where to look first: the trip's other end, here, home, the last place.
  LatLng? get _near =>
      (widget.planner.from ?? widget.planner.to)?.position ??
      _here ??
      (_store.favourite(Favourite.home) ?? _store.recent.firstOrNull)?.position;

  @override
  void initState() {
    super.initState();
    if (widget.planner.from == null && widget.planner.to == null) {
      unawaited(_locate());
    }
  }

  Future<void> _locate() async {
    final here = await widget.planner.locate();
    if (!mounted || here == null) return;
    _here = here;
    // A pending timer searches by itself.
    if (_text.isNotEmpty && !(_timer?.isActive ?? false)) await _search();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _typed(String value) {
    _timer?.cancel();
    setState(() {
      _text = value.trim();
      _failed = false;
      _askingCompanies = false;
      if (_text.isEmpty) _found = null;
    });
    if (_text.isNotEmpty) _timer = Timer(_typingPause, _search);
  }

  Future<void> _search() async {
    final text = _text;
    final id = ++_searches;
    final language = S.of(context).language;
    final near = _near;
    List<Place>? found;
    try {
      found = await widget.planner.api.search(
        text,
        language: language,
        near: near,
      );
    } on ApiException catch (e) {
      found = null;
      _cause = e.message;
    }
    if (!mounted || id != _searches || text != _text) return;
    final askCompanies = found != null && _lacks(found, text, near);
    setState(() {
      _found = found;
      _failed = found == null;
      _askingCompanies = askCompanies;
    });
    if (!askCompanies) return;
    final companies = await widget.planner.companies.search(text);
    if (!mounted || id != _searches || text != _text) return;
    setState(() {
      _found = [
        ...found!.where((p) => p.matches(text)),
        ...companies,
        ...found.where((p) => !p.matches(text)),
      ];
      _askingCompanies = false;
    });
  }

  /// Whether the map has neither the address nor anything nearby called
  /// [text], so that it may be a company.
  static bool _lacks(List<Place> found, String text, LatLng? near) =>
      !found.any(
        (p) =>
            p.matches(text) &&
            (near == null ||
                p.kind == PlaceKind.address ||
                distanceKm(near, p.position) < _nearbyKm),
      );

  Future<void> _choose(Place place) async {
    if (place.kind != PlaceKind.myLocation) await _store.addRecent(place);
    if (mounted) Navigator.pop(context, place);
  }

  Future<void> _chooseSaved(SavedList list, SavedPlace place) async {
    final settled = await widget.planner.saved.settle(
      list,
      place,
      widget.planner.api,
      language: S.of(context).language,
    );
    await _choose(Place(name: place.name, position: settled.position));
  }

  List<Widget> _savedTiles() => [
    for (final list in widget.planner.saved.lists)
      for (final place in list.places)
        if (place.name.hasWords(_text))
          ListTile(
            leading: SavedIcon(list),
            title: Text(place.name),
            subtitle: Text(S.of(context).savedList(list)),
            onTap: () => unawaited(_chooseSaved(list, place)),
          ),
  ].take(_mostSaved).toList();

  /// The saved or recent place closest to what was typed, for a search that
  /// found nothing at all; empty only while there are no such places.
  List<Widget> _closestTile() {
    final own = <(String, Widget Function())>[
      for (final list in widget.planner.saved.lists)
        for (final place in list.places)
          (
            place.name,
            () => ListTile(
              leading: SavedIcon(list),
              title: Text(place.name),
              subtitle: Text(S.of(context).savedList(list)),
              onTap: () => unawaited(_chooseSaved(list, place)),
            ),
          ),
      for (final place in _store.recent)
        ('${place.name} ${place.area}', () => _placeTile(place, recent: true)),
    ];
    return [
      for (final (_, tile) in fuzzySearch(_text, own, (o) => [o.$1]).take(1))
        tile(),
    ];
  }

  Future<void> _useMyLocation() async {
    final s = S.of(context);
    final here = await widget.planner.myLocation(s.myLocation);
    if (here == null) {
      if (mounted) showError(context, s.noLocation);
    } else {
      await _choose(here);
    }
  }

  Future<void> _setFavourite(Favourite which) async {
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(
        builder: (_) => SearchPage(
          planner: widget.planner,
          title: S.of(context).favourite(which),
          favourites: false,
        ),
      ),
    );
    if (place == null) return;
    await _store.setFavourite(which, place);
    if (mounted) setState(() {});
  }

  Widget _favouriteTile(Favourite which) {
    final s = S.of(context);
    final place = _store.favourite(which);
    final name = s.favourite(which);
    return ListTile(
      leading: Icon(which == Favourite.home ? Icons.home : Icons.work),
      title: Text(name),
      subtitle: Text(place?.name ?? s.setPlace),
      trailing: place == null
          ? null
          : IconButton(
              tooltip: s.change,
              icon: const Icon(Icons.edit),
              onPressed: () => unawaited(_setFavourite(which)),
            ),
      onTap: () => place == null
          ? unawaited(_setFavourite(which))
          : Navigator.pop(
              context,
              Place(
                name: name,
                area: place.name,
                position: place.position,
                kind: place.kind,
                tz: place.tz,
              ),
            ),
    );
  }

  Widget _placeTile(Place place, {bool recent = false}) => ListTile(
    leading: Icon(
      recent
          ? Icons.history
          : switch (place.kind) {
              PlaceKind.stop => Icons.directions_transit,
              PlaceKind.address => Icons.home_outlined,
              PlaceKind.company => Icons.business,
              _ => Icons.place_outlined,
            },
    ),
    title: Text(place.name),
    subtitle: place.area.isEmpty
        ? null
        : Text(
            place.kind == PlaceKind.company
                ? '${S.of(context).registeredOffice}: ${place.area}'
                : place.area,
          ),
    trailing: SaveButton(saved: widget.planner.saved, place: place),
    onTap: () => unawaited(_choose(place)),
  );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final found = _found;
    final saved = _text.isEmpty ? const <Widget>[] : _savedTiles();
    final closest = saved.isEmpty && (found?.isEmpty ?? false)
        ? _closestTile()
        : const <Widget>[];
    return AppPage(
      name: widget.title,
      // The field scrolls with the page: no bar on top of it.
      body: SingleChildScrollView(
        padding: AppPage.room,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                autofocus: true,
                onChanged: _typed,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(hintText: widget.title),
              ),
            ),
            ...saved,
            if (_failed)
              AppCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: Icon(
                    Icons.cloud_off,
                    color: context.statusColors.warning,
                  ),
                  title: Text('${s.failed}: $_cause'),
                  trailing: TextButton(
                    onPressed: () => unawaited(_search()),
                    child: Text(s.retry),
                  ),
                ),
              )
            else if (found != null) ...[
              if (_askingCompanies)
                const LinearProgressIndicator()
              else if (found.isEmpty && closest.isEmpty)
                ListTile(title: Text(s.noPlaces))
              else if (!found.any((p) => p.matches(_text))) ...[
                AppCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    leading: const Icon(Icons.search_off),
                    title: Text(s.noExactPlace),
                  ),
                ),
                ...closest,
              ],
              ...found.map(_placeTile),
            ] else ...[
              ListTile(
                leading: const Icon(Icons.my_location),
                title: Text(s.myLocation),
                onTap: () => unawaited(_useMyLocation()),
              ),
              if (widget.favourites) ...Favourite.values.map(_favouriteTile),
              const Divider(),
              for (final place in _store.recent)
                _placeTile(place, recent: true),
            ],
          ],
        ),
      ),
    );
  }
}
