import 'dart:convert';

import 'package:flutter/services.dart';

/// An emoji with what it is called.
class Emoji {
  const new(this.text, {required this.group, required this._words});

  factory _read(String line) {
    final [group, text, en, pl] = line.split('\t');
    return Emoji(
      text,
      group: int.parse(group),
      words: {'en': en.split('|'), 'pl': pl.split('|')},
    );
  }

  final String text;

  /// Its category: the place in `S.emojiGroups`.
  final int group;

  /// The name, then other words for it, by language.
  final Map<String, List<String>> _words;

  String name(String language) => _words[language]!.first;

  /// What it is found by: words of any language, or the emoji itself.
  Iterable<String> get texts => [text, ..._words.values.expand((w) => w)];
}

List<Emoji>? _all;

/// Every emoji, in the order of keyboards. `scripts/make_emoji.py` made the file.
Future<List<Emoji>> loadEmoji() async {
  // `loadString` would decode a file of this size on an isolate, which tests of
  // widgets wait for in vain.
  final bytes = await rootBundle.load('assets/emoji.tsv');
  final text = utf8.decode(Uint8List.sublistView(bytes));
  return _all ??= [
    for (final line in LineSplitter.split(text)) Emoji._read(line),
  ];
}
