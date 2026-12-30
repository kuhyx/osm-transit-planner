import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:fuzzy_search/fuzzy_search.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/share.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/emoji_sheet.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';

/// What can be done with a point of the map.
enum PlaceAction {
  from(Icons.trip_origin),
  to(Icons.place_outlined),
  reviews(Icons.star_outline),
  share(Icons.share_outlined),
  save(Icons.bookmark_add_outlined),
  move(Icons.drive_file_move_outlined),
  delete(Icons.delete_outline);

  new(this.icon);

  final IconData icon;

  String label(S s) => switch (this) {
    from => s.fromHere,
    to => s.toHere,
    reviews => s.reviews,
    share => s.share,
    save => s.save,
    move => s.move,
    delete => s.deleteFromList,
  };
}

Future<PlaceAction?> askAction(
  BuildContext context,
  List<PlaceAction> actions, {
  Widget? about,
  Widget? below,
}) => showModalBottomSheet<PlaceAction>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?about,
          for (final action in actions)
            ListTile(
              leading: Icon(action.icon),
              title: Text(action.label(S.of(context))),
              onTap: () => Navigator.pop(context, action),
            ),
          ?below,
        ],
      ),
    ),
  ),
);

/// The name of a place and where that is; null while it is looked up.
class AboutPlace extends StatelessWidget {
  const new(this.place, {super.key});

  final Place? place;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(place?.name ?? '…'),
    subtitle: place?.area == '' ? null : Text(place?.area ?? ''),
  );
}

/// Sends a link to a place that others can open in Google Maps; [id] is the
/// `SavedPlace.id` of one whose [position] is rough.
Future<void> sharePlace(
  BuildContext context,
  String name,
  LatLng position, {
  String? id,
}) async {
  final s = S.of(context);
  final copied = await shareText(
    '$name\n${mapsLink(position, id: id)}',
    title: name,
  );
  if (copied && context.mounted) showToast(context, s.linkCopied);
}

/// Says what was done, with a button to [undo] it.
void offerUndo(
  BuildContext context,
  String message,
  Future<void> Function() undo,
) => showToast(
  context,
  message,
  action: (label: S.of(context).undo, onPressed: () => unawaited(undo())),
);

/// Makes a [change] to the saved places and offers to undo it: nothing else
/// has a copy of them.
Future<void> changeSaved(
  BuildContext context,
  SavedPlaces saved,
  Future<void> Function() change,
  String message,
) async {
  final before = saved.lists;
  offerUndo(context, message, () => saved.restore(before));
  await change();
}

/// Lets the user put [place] in a list, or take it off one it is in.
Future<void> savePlace(
  BuildContext context,
  SavedPlaces saved,
  Place place,
) async {
  final s = S.of(context);
  final own = SavedPlace.of(place);
  final list = await _pickList(
    context,
    title: s.savePlace(place.name),
    lists: saved.lists,
    place: own,
  );
  if (list == null || !context.mounted) return;
  await (list.has(own)
      ? deletePlace(context, saved, list, own)
      : changeSaved(
          context,
          saved,
          () => saved.addPlace(list, own),
          s.savedIn(list),
        ));
}

Future<void> movePlace(
  BuildContext context,
  SavedPlaces saved,
  SavedList from,
  SavedPlace place,
) async {
  final s = S.of(context);
  final to = await _pickList(
    context,
    title: s.movePlace(place.name.isEmpty ? s.pin : place.name),
    lists: [...saved.lists.where((l) => !l.isSame(from))],
    place: place,
  );
  if (to == null || !context.mounted) return;
  await changeSaved(
    context,
    saved,
    () => saved.movePlace(place, from: from, to: to),
    s.savedIn(to),
  );
}

Future<void> deletePlace(
  BuildContext context,
  SavedPlaces saved,
  SavedList list,
  SavedPlace place,
) {
  final s = S.of(context);
  return changeSaved(
    context,
    saved,
    () => saved.removePlace(list, place),
    s.deleted(place.name.isEmpty ? s.pin : place.name),
  );
}

/// A bookmark, filled when [place] is in a list.
class SaveButton extends StatelessWidget {
  const new({required this.saved, required this.place, super.key});

  final SavedPlaces saved;
  final Place place;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: saved,
    builder: (context, _) => AppTip(
      word: S.of(context).save,
      demo: AppDemo.pin,
      child: IconButton(
        icon: Icon(
          saved.has(SavedPlace.of(place))
              ? Icons.bookmark
              : Icons.bookmark_add_outlined,
        ),
        onPressed: () => unawaited(savePlace(context, saved, place)),
      ),
    ),
  );
}

/// Asks for one of the [lists] or a new one.
Future<SavedList?> _pickList(
  BuildContext context, {
  required String title,
  required List<SavedList> lists,
  required SavedPlace place,
}) => showModalBottomSheet<SavedList>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _ListPicker(title: title, lists: lists, place: place),
);

class _ListPicker extends StatefulWidget {
  const new({required this.title, required this.lists, required this.place});

  final String title;
  final List<SavedList> lists;
  final SavedPlace place;

  @override
  State<_ListPicker> createState() => _ListPickerState();
}

class _ListPickerState extends State<_ListPicker> {
  String _text = '';

  Future<void> _create() async {
    final list = await showDialog<SavedList>(
      context: context,
      builder: (_) => const _NewList(),
    );
    if (list != null && mounted) Navigator.pop(context, list);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    final lists = fuzzySearch(_text, widget.lists, (l) => [s.savedList(l)]);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              widget.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (widget.lists.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                decoration: InputDecoration(
                  labelText: s.findList,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (text) => setState(() => _text = text),
              ),
            ),
          ListTile(
            leading: const SizedBox.square(
              dimension: SavedIcon.size,
              child: Icon(Icons.add),
            ),
            title: Text(s.newList),
            onTap: () => unawaited(_create()),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.only(
                bottom: MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: lists.length,
              itemBuilder: (context, i) => ListTile(
                leading: SavedIcon(lists[i]),
                title: Text(s.savedList(lists[i])),
                trailing: lists[i].has(widget.place)
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, lists[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks for the name and the emoji of a new list.
class _NewList extends StatefulWidget {
  const new();

  @override
  State<_NewList> createState() => _NewListState();
}

class _NewListState extends State<_NewList> {
  String _name = '';
  String? _emoji;

  Future<void> _choose() async {
    final emoji = await pickEmoji(context);
    if (emoji != null && mounted) setState(() => _emoji = emoji);
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(s.newList),
      content: Column(
        spacing: 12,
        children: [
          TextField(
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: s.listName),
            onChanged: (text) => setState(() => _name = text.trim()),
          ),
          OutlinedButton.icon(
            icon: switch (_emoji) {
              null => const Icon(Icons.add_reaction_outlined),
              final emoji => Text(emoji),
            },
            label: Text(s.emojiHint),
            onPressed: () => unawaited(_choose()),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: _name.isEmpty
              ? null
              : () => Navigator.pop(
                  context,
                  SavedList(name: _name, emoji: _emoji, places: const []),
                ),
          child: Text(s.create),
        ),
      ],
    );
  }
}
