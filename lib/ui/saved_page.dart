import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/saved_places.dart';
import 'package:osm_transit_planner/core/saved_trips.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/emoji_sheet.dart';
import 'package:osm_transit_planner/ui/links.dart';
import 'package:osm_transit_planner/ui/save_sheet.dart';
import 'package:osm_transit_planner/ui/save_trip.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';

/// The saved trips, which close the page with the one to open, and the lists
/// of saved places: import, show or hide, choose an emoji.
class SavedPage extends StatefulWidget {
  const new({required this.saved, required this.trips, super.key});

  final SavedPlaces saved;
  final SavedTrips trips;

  @override
  State<SavedPage> createState() => _SavedPageState();
}

class _SavedPageState extends State<SavedPage> {
  bool _busy = false;

  Future<void> _import() async {
    final s = S.of(context);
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
    if (!mounted) return;
    setState(() => _busy = false);
    showToast(context, s.imported(count));
  }

  Future<void> _chooseEmoji(SavedList list) async {
    final emoji = await pickEmoji(context);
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
          AppTip(
            word: list.hidden ? s.show : s.hide,
            demo: list.hidden ? AppDemo.show : AppDemo.hide,
            child: Checkbox(
              value: !list.hidden,
              onChanged: (shown) =>
                  unawaited(widget.saved.change(list, hidden: !shown!)),
            ),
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
    return AppPage(
      name: s.saved,
      body: ListenableBuilder(
        listenable: Listenable.merge([widget.saved, widget.trips]),
        builder: (context, _) => ListView(
          padding: AppPage.room,
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (widget.trips.all.isNotEmpty) ...[
              SectionHeader(s.trips, padding: SectionHeader.defaultPadding),
              for (final trip in widget.trips.all)
                SavedTripTile(widget.trips, trip),
              SectionHeader(s.places, padding: SectionHeader.defaultPadding),
            ],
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
                  // What to do in Google Takeout, in this order.
                  _step(
                    1,
                    OutlinedButton.icon(
                      icon: const Icon(Icons.open_in_new),
                      label: Text(s.openTakeout),
                      onPressed: () => unawaited(
                        openPage(context, Uri.https('takeout.google.com')),
                      ),
                    ),
                  ),
                  // Untick everything.
                  _step(
                    2,
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      children: [
                        const Icon(Icons.check_box),
                        const Icon(Icons.arrow_forward, size: 16),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: AppSpacing.xs,
                          children: [
                            const Icon(Icons.check_box_outline_blank, size: 16),
                            Flexible(child: Text(s.takeoutAll)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  // Then tick these two.
                  _step(
                    3,
                    Wrap(
                      spacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: AppSpacing.xs,
                          children: [
                            const Icon(Icons.check_box, size: 16),
                            Flexible(child: Text(s.takeoutSaved)),
                          ],
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          spacing: AppSpacing.xs,
                          children: [
                            const Icon(Icons.check_box, size: 16),
                            Flexible(child: Text(s.takeoutMaps)),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _step(
                    4,
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppSpacing.xs,
                      children: [
                        const Icon(Icons.download, size: 16),
                        Flexible(child: Text(s.zip)),
                      ],
                    ),
                  ),
                  _step(
                    5,
                    FilledButton.icon(
                      icon: const Icon(Icons.upload_file),
                      label: Text(s.chooseFile),
                      onPressed: _busy ? null : () => unawaited(_import()),
                    ),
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

/// One step of the import, with its number.
Widget _step(int number, Widget what) => Row(
  spacing: 12,
  children: [
    CircleAvatar(
      radius: 12,
      child: Text('$number', style: const TextStyle(fontSize: 13, height: 1)),
    ),
    Expanded(
      child: Align(alignment: Alignment.centerLeft, child: what),
    ),
  ],
);
