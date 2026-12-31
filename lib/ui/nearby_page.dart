import 'package:design_system/design_system.dart';
import 'package:fuzzy_search/fuzzy_search.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/nearby.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_type.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/looks.dart';

/// Asks what to look for nearby; pops with a [Wanted].
class NearbyPage extends StatefulWidget {
  const new({super.key});

  @override
  State<NearbyPage> createState() => _NearbyPageState();
}

class _NearbyPageState extends State<NearbyPage> {
  String _text = '';

  /// A text without letters would find everything.
  bool get _asks => _text.words.isNotEmpty;

  void _choose(PlaceType? type, String text) =>
      Navigator.pop<Wanted>(context, (type: type, text: text));

  void _submit() {
    if (!_asks) return;
    final s = S.of(context);
    final type = s.placeTypeOf(_text);
    _choose(type, type == null ? _text : s.placeType(type));
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AppPage(
      name: s.nearbyHint,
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
                onChanged: (text) => setState(() => _text = text.trim()),
                onSubmitted: (_) => _submit(),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(hintText: s.nearbyHint),
              ),
            ),
            if (_asks)
              ListTile(
                leading: const Icon(Icons.search),
                title: Text(_text),
                onTap: _submit,
              ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final type in fuzzySearch(
                    _text,
                    PlaceType.values,
                    s.placeTypeNames,
                  ))
                    ActionChip(
                      avatar: Icon(placeTypeIcon(type)),
                      label: Text(s.placeType(type)),
                      onPressed: () => _choose(type, s.placeType(type)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
