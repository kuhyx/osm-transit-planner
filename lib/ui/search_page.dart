import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/core/transitous.dart';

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

  Timer? _timer;
  String _text = '';
  List<Place>? _found;
  bool _failed = false;

  PlaceStore get _store => widget.planner.store;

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
      if (_text.isEmpty) _found = null;
    });
    if (_text.isNotEmpty) _timer = Timer(_typingPause, _search);
  }

  Future<void> _search() async {
    final text = _text;
    final language = S.of(context).language;
    List<Place>? found;
    try {
      found = await widget.planner.api.search(
        text,
        language: language,
        near: (widget.planner.from ?? widget.planner.to)?.position,
      );
    } on ApiException {
      found = null;
    }
    if (!mounted || text != _text) return;
    setState(() {
      _found = found;
      _failed = found == null;
    });
  }

  Future<void> _choose(Place place) async {
    if (place.kind != PlaceKind.myLocation) await _store.addRecent(place);
    if (mounted) Navigator.pop(context, place);
  }

  Future<void> _useMyLocation() async {
    final s = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final here = await widget.planner.myLocation(s.myLocation);
    if (here == null) {
      messenger.showSnackBar(SnackBar(content: Text(s.noLocation)));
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
              _ => Icons.place_outlined,
            },
    ),
    title: Text(place.name),
    subtitle: place.area.isEmpty ? null : Text(place.area),
    onTap: () => unawaited(_choose(place)),
  );

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final found = _found;
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          onChanged: _typed,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: widget.title,
            border: InputBorder.none,
          ),
        ),
      ),
      body: ListView(
        children: [
          if (_failed)
            ListTile(
              leading: const Icon(Icons.cloud_off),
              title: Text(s.failed),
              trailing: TextButton(
                onPressed: () => unawaited(_search()),
                child: Text(s.retry),
              ),
            )
          else if (found != null) ...[
            if (found.isEmpty) ListTile(title: Text(s.noPlaces)),
            ...found.map(_placeTile),
          ] else ...[
            ListTile(
              leading: const Icon(Icons.my_location),
              title: Text(s.myLocation),
              onTap: () => unawaited(_useMyLocation()),
            ),
            if (widget.favourites) ...Favourite.values.map(_favouriteTile),
            const Divider(),
            for (final place in _store.recent) _placeTile(place, recent: true),
          ],
        ],
      ),
    );
  }
}
