import 'package:design_system/design_system.dart';
import 'package:fuzzy_search/fuzzy_search.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/emoji.dart';
import 'package:osm_transit_planner/core/strings.dart';

/// Lets the user choose an emoji from a list split into categories.
Future<String?> pickEmoji(BuildContext context) async {
  final all = await loadEmoji();
  if (!context.mounted) return null;
  return await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _EmojiSheet(all),
  );
}

class _EmojiSheet extends StatefulWidget {
  const new(this.all);

  final List<Emoji> all;

  @override
  State<_EmojiSheet> createState() => _EmojiSheetState();
}

class _EmojiSheetState extends State<_EmojiSheet> {
  /// One for each of `S.emojiGroups`.
  static const List<IconData> _icons = [
    Icons.emoji_emotions_outlined,
    Icons.emoji_people,
    Icons.pets,
    Icons.fastfood_outlined,
    Icons.directions_car_outlined,
    Icons.sports_soccer,
    Icons.lightbulb_outline,
    Icons.emoji_symbols,
    Icons.flag_outlined,
  ];

  String _text = '';

  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
              child: TextField(
                decoration: InputDecoration(
                  labelText: s.findEmoji,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (text) => setState(() => _text = text.trim()),
              ),
            ),
            Expanded(
              child: _text.isEmpty
                  ? _categories(s)
                  : _grid(
                      s,
                      fuzzySearch(_text, widget.all, (emoji) => emoji.texts),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _categories(S s) => DefaultTabController(
    length: _icons.length,
    child: Column(
      children: [
        TabBar(
          labelPadding: EdgeInsets.zero,
          tabs: [
            for (final (group, icon) in _icons.indexed)
              Tooltip(
                message: s.emojiGroups[group],
                child: Tab(child: Center(child: Icon(icon))),
              ),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              for (final (group, name) in s.emojiGroups.indexed)
                Column(
                  children: [
                    SectionHeader(name, padding: SectionHeader.defaultPadding),
                    Expanded(
                      child: _grid(s, [
                        ...widget.all.where((emoji) => emoji.group == group),
                      ]),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _grid(S s, List<Emoji> emoji) => GridView.builder(
    padding: EdgeInsets.fromLTRB(
      AppSpacing.sm,
      AppSpacing.sm,
      AppSpacing.sm,
      AppSpacing.sm + MediaQuery.paddingOf(context).bottom,
    ),
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 56,
    ),
    itemCount: emoji.length,
    itemBuilder: (context, i) => IconButton(
      tooltip: emoji[i].name(s.language),
      icon: Text(emoji[i].text, style: const TextStyle(fontSize: 28)),
      onPressed: () => Navigator.pop(context, emoji[i].text),
    ),
  );
}
