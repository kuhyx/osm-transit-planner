import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/links.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';

/// The lists of saved places: import, show or hide, choose an emoji.
class SavedPage extends StatefulWidget {
  const new({required this.saved, super.key});

  final SavedPlaces saved;

  @override
  State<SavedPage> createState() => _SavedPageState();
}

class _SavedPageState extends State<SavedPage> {
  bool _busy = false;

  Future<void> _import() async {
    final s = S.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['zip', 'csv', 'json'],
    );
    if (files.isEmpty || !mounted) return;
    setState(() => _busy = true);
    var count = 0;
    for (final file in files) {
      count += await widget.saved.import(file.name, await file.readAsBytes());
    }
    if (mounted) setState(() => _busy = false);
    messenger.showSnackBar(SnackBar(content: Text(s.imported(count))));
  }

  Future<void> _chooseEmoji(SavedList list) async {
    final s = S.of(context);
    final emoji = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.savedList(list)),
        content: TextField(
          autofocus: true,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 32),
          decoration: InputDecoration(helperText: s.emojiHint),
          onChanged: (text) {
            if (text.trim().isNotEmpty) {
              Navigator.pop(context, text.trim().characters.first);
            }
          },
        ),
      ),
    );
    if (emoji != null) await widget.saved.change(list, emoji: emoji);
  }

  Future<void> _delete(SavedList list) => changeSaved(
    context,
    widget.saved,
    () => widget.saved.remove(list),
    S.of(context).deleted(S.of(context).savedList(list)),
  );

  Widget _tile(SavedList list) {
    final s = S.of(context);
    return ListTile(
      leading: IconButton(
        tooltip: s.emojiHint,
        // 32, not the map's 34: the button is then 48, like every other.
        icon: SizedBox.square(dimension: 32, child: SavedIcon(list)),
        onPressed: () => unawaited(_chooseEmoji(list)),
      ),
      title: Text(s.savedList(list)),
      subtitle: Text(s.placeCount(list.places.length)),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Switch(
            value: !list.hidden,
            onChanged: (shown) =>
                unawaited(widget.saved.change(list, hidden: !shown)),
          ),
          IconButton(
            tooltip: s.delete,
            icon: const Icon(Icons.delete_outline),
            onPressed: () => unawaited(_delete(list)),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.savedPlaces)),
      body: ListenableBuilder(
        listenable: widget.saved,
        builder: (context, _) => ListView(
          children: [
            if (_busy) const LinearProgressIndicator(),
            ...widget.saved.lists.map(_tile),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 12,
                children: [
                  Text(
                    s.importTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  Text(s.importSteps),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        icon: const Icon(Icons.open_in_new),
                        label: Text(s.openTakeout),
                        onPressed: () => unawaited(
                          openPage(context, Uri.https('takeout.google.com')),
                        ),
                      ),
                      FilledButton.icon(
                        icon: const Icon(Icons.upload_file),
                        label: Text(s.chooseFile),
                        onPressed: _busy ? null : () => unawaited(_import()),
                      ),
                    ],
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
