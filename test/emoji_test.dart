import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/emoji.dart';
import 'package:osm_transit_planner/core/strings.dart';
import 'package:osm_transit_planner/ui/emoji_sheet.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every emoji has a category and a name in both languages', () async {
    final all = await loadEmoji();
    expect(all.length, greaterThan(1800));
    expect({for (final emoji in all) emoji.text}.length, all.length);
    for (final emoji in all) {
      expect(emoji.name('en'), isNotEmpty);
      expect(emoji.name('pl'), isNotEmpty);
    }
    for (final language in ['en', 'pl']) {
      final groups = S(language).emojiGroups;
      expect(
        {for (final emoji in all) emoji.group},
        {...groups.indexed.map((g) => g.$1)},
      );
    }
    final clapper = all.singleWhere((emoji) => emoji.text == '🎬');
    expect(clapper.name('pl'), 'klaps');
    expect(clapper.group, 6);
  });

  group('the sheet', () {
    String? picked;

    Future<void> open(WidgetTester tester, {String language = 'en'}) async {
      picked = null;
      tester.view
        ..physicalSize = const Size(420, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.platformDispatcher.localesTestValue = [Locale(language)];
      addTearDown(tester.platformDispatcher.clearLocalesTestValue);
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: S.locales,
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => picked = await pickEmoji(context),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('is split into categories', (tester) async {
      await open(tester);
      expect(find.text('Smileys & Emotion'), findsOneWidget);
      expect(find.text('😀'), findsOneWidget);
      expect(find.text('🐵'), findsNothing);
      await tester.tap(find.byTooltip('Animals & Nature'));
      await tester.pumpAndSettle();
      expect(find.text('Animals & Nature'), findsOneWidget);
      expect(find.text('😀'), findsNothing);
      await tester.tap(find.text('🐵'));
      await tester.pumpAndSettle();
      expect(picked, '🐵');
      expect(find.byType(TabBar), findsNothing);
    });

    testWidgets('finds an emoji by a word, typos included', (tester) async {
      await open(tester);
      Future<void> search(String text) async {
        await tester.enterText(find.byType(TextField), text);
        await tester.pumpAndSettle();
      }

      await search('kebba');
      expect(find.text('🥙'), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      // Also with the other language, or the emoji of the keyboard.
      await search('rower');
      expect(find.text('🚲'), findsOneWidget);
      await search('🎬');
      expect(find.text('🎬'), findsNWidgets(2));
      expect(find.text('🚲'), findsNothing);
      await search('');
      expect(find.byType(TabBar), findsOneWidget);
    });

    testWidgets('is in Polish too, and can be left', (tester) async {
      await open(tester, language: 'pl');
      expect(find.text('Buźki i emocje'), findsOneWidget);
      expect(find.byTooltip('Jedzenie i napoje'), findsOneWidget);
      await tester.tapAt(const Offset(200, 5));
      await tester.pumpAndSettle();
      expect(find.byType(TabBar), findsNothing);
      expect(picked, isNull);
    });
  });
}
