import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cross_file/cross_file.dart';
import 'package:design_system/testing.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';
import 'package:osm_transit_planner/ui/saved_page.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake.dart';
import 'takeout_files.dart';

final String _labels = geoJson([
  {
    'at': [20.9518, 52.2292],
    'name': 'Dom',
    'address': 'Wolska 117',
  },
  {
    'at': [21.036, 52.1893],
    'name': 'Work',
  },
  {
    'at': [21.0, 52.2],
    'name': 'Gym',
  },
]);

final String _starred = geoJson([
  {
    'at': [21.01, 52.24],
    'google_maps_url': 'http://maps.google.com/?cid=1',
    'location': {'name': 'Zoo', 'address': 'Ratuszowa 1'},
    'Comment': 'lions',
  },
  {
    'at': [0, 0],
    'Google Maps URL': 'http://maps.google.com/?q=52.25,21.02',
    'Location': {'Business Name': 'Fort'},
  },
  {
    'at': [0, 0],
    'google_maps_url': 'http://maps.google.com/?cid=2',
  },
]);

Uint8List _takeout(Map<String, String> files) => Uint8List.fromList(
  ZipEncoder().encode(
    files.entries.fold(
      Archive(),
      (zip, f) => zip..add(ArchiveFile.bytes(f.key, textBytes(f.value))),
    ),
  ),
);

final class _File extends PlatformFile {
  new(this.name, this._bytes);

  @override
  final String name;
  final Uint8List _bytes;

  @override
  Future<Uint8List> readAsBytes() async => _bytes;

  @override
  Uri get uri => Uri.file(name);

  @override
  XFile get xFile => throw UnimplementedError();

  @override
  Future<int> length() async => _bytes.length;

  @override
  int lengthSync() => _bytes.length;

  @override
  Stream<Uint8List> readAsByteStream() => Stream.value(_bytes);
}

class _Picker extends FilePickerPlatform {
  List<PlatformFile> files = [];

  @override
  Future<List<PlatformFile>> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    int compressionQuality = 0,
    AndroidOptions androidOptions = const AndroidOptions(),
    DarwinOptions darwinOptions = const DarwinOptions(),
    WindowsOptions windowsOptions = const WindowsOptions(),
    LinuxOptions linuxOptions = const LinuxOptions(),
    WebOptions webOptions = const WebOptions(),
  }) async => files;
}

void main() {
  late FakeServer server;
  late Planner planner;
  late _Picker picker;

  setUp(() async {
    server = FakeServer();
    planner = await fakePlanner(server);
    FilePickerPlatform.instance = picker = _Picker();
  });

  final zip = _takeout({
    'Takeout/Zapisane/🐝 Miód.csv':
        'T,N,URL\nPałac Kultury,big,$palaceLink\nPod Lipą,,$palaceLink',
    'Takeout/Zapisane/Ulubione.csv':
        'T,N,URL\nKino,,"$mapsUrl/search/52.2,21.05"\n'
        ',,"$mapsUrl/search/52.2,21.05"',
    'Takeout/Mapy/Oznaczone.json': _starred,
    'Takeout/Mapy/Etykiety.json': _labels,
    'Takeout/nested.zip': '',
  });

  Future<void> import(WidgetTester tester) async {
    picker.files = [_File('takeout.zip', zip)];
    await tap(tester, find.byTooltip('Saved'));
    await tap(tester, find.text('File'));
  }

  testWidgets('import, change, hide and delete lists', (tester) async {
    final real = UrlLauncherPlatform.instance;
    addTearDown(() => UrlLauncherPlatform.instance = real);
    final launcher = FakeLauncher();
    UrlLauncherPlatform.instance = launcher;
    await pumpApp(tester, planner);
    await tap(tester, find.byTooltip('Saved'));
    await expectWcagAaa(tester);
    // The steps in Google Takeout: all off, two on, a ZIP, then that file.
    for (final step in ['Takeout', 'All', 'Saved', 'Maps', 'ZIP', 'File']) {
      expect(find.text(step), findsWidgets, reason: step);
    }
    await tap(tester, find.text('Takeout'));
    expect(launcher.opened.single, startsWith('https://takeout.google.com'));
    expect(find.byType(SnackBar), findsNothing);
    launcher.noBrowser = true;
    await tap(tester, find.text('Takeout'));
    expect(find.text('Browser ✗ takeout.google.com'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(SavedPage)))
        .clearSnackBars();
    await tester.pumpAndSettle();
    await tap(tester, find.text('File'));
    expect(find.byType(SnackBar), findsNothing);
    // The first byte of the flags says that a password is needed.
    picker.files = [_File('locked.zip', Uint8List.fromList(zip)..[6] = 1)];
    await tap(tester, find.text('File'));
    expect(find.text('Empty'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(SavedPage)))
        .clearSnackBars();
    await tester.pumpAndSettle();

    picker.files = [_File('takeout.zip', zip)];
    await tap(tester, find.text('File'));
    expect(find.text('Imported: 9'), findsOneWidget);
    expect(find.text('Starred'), findsOneWidget);
    // A toast keeps its text colour when the theme changes under it.
    ScaffoldMessenger.of(tester.element(find.byType(SavedPage)))
        .clearSnackBars();
    await tester.pumpAndSettle();
    await expectWcagAaa(tester);
    expect(find.text('Labelled'), findsOneWidget);
    expect(planner.store.favourite(Favourite.home)!.name, 'Wolska 117');
    expect(planner.store.favourite(Favourite.work)!.name, 'Work');

    final honey = find.widgetWithText(ListTile, '🐝 Miód');
    Finder inHoney(Finder what) => find.descendant(of: honey, matching: what);
    expect(tester.getSize(inHoney(find.byType(IconButton).first)).height, 48);
    await tap(tester, inHoney(find.byType(SavedIcon)));
    await tester.enterText(find.byType(TextField), 'compass');
    await tester.pumpAndSettle();
    await tap(tester, find.text('🧭'));
    await tester.pumpAndSettle();
    await tap(tester, inHoney(find.byType(Checkbox)));
    await tap(tester, find.text('File'));

    final again = (await fakeSaved()).lists;
    final list = again.firstWhere((l) => l.name == '🐝 Miód');
    expect(again, hasLength(4), reason: 'replaced, not doubled');
    expect(list.icon, '🧭');
    expect(list.hidden, isTrue);
    expect(list.places.first.note, 'big');
    await tap(tester, inHoney(find.byTooltip('Delete')));
    expect(honey, findsNothing);
    expect(planner.saved.lists, hasLength(3));
  });

  test('emoji beside the lists are used, unless picked here', () async {
    Uint8List export(String kebab) => _takeout({
      'Takeout/Zapisano/Kebab.csv': 'T,N,URL\nA,,$palaceLink',
      'Takeout/Zapisano/Kino.csv': 'T,N,URL\nB,,$palaceLink',
      'Takeout/emoji.json': jsonEncode({'Kebab': kebab}),
    });
    final saved = planner.saved;
    await saved.import('takeout.zip', export('🌯'));
    expect(saved.lists.map((l) => l.icon), ['🌯', null]);

    await saved.change(saved.lists.first, emoji: '🥙');
    await saved.import('takeout.zip', export('🌯'));
    expect(saved.lists.map((l) => l.icon), ['🥙', null]);
  });

  test('home follows a new export, unless it was set here', () async {
    Uint8List labels(double lon) => textBytes(
      geoJson([
        for (final name in ['Home', 'Praca'])
          {
            'at': [lon, 52.2],
            'name': name,
            'address': '$name $lon',
          },
      ]),
    );
    final store = planner.store;
    await planner.saved.import('Labels.json', labels(21));
    expect(store.favourite(Favourite.home)!.name, 'Home 21.0');
    await store.setFavourite(Favourite.work, work);

    await planner.saved.import('Labels.json', labels(20));
    expect(store.favourite(Favourite.home)!.name, 'Home 20.0');
    expect(store.favourite(Favourite.work)!.name, work.name);
  });

  test('a new export keeps the exact positions known before', () async {
    var saved = planner.saved;
    String link(String ids, [String at = '']) =>
        '$mapsUrl/place/x/data=!4m2!3m1!1s$ids$at';
    Future<Map<String, SavedPlace>> import(String name, String text) async {
      await saved.import('$name.csv', textBytes('T,U\n$text'));
      return {
        for (final list in saved.lists)
          for (final place in list.places) '${list.name}/${place.name}': place,
      };
    }

    const cell = '0x471ecc8c92692e49';
    await import(
      'Kebab',
      'Amrit,${link('$cell:0xa1', '!8m2!3d52.1!4d21.1')}\n'
          'Efes,${link('0x0:0xe2', '!8m2!3d52.2!4d21.2')}\n'
          'Rough,${link('$cell:0xc3')}',
    );
    saved = await fakeSaved();
    final places = await import(
      'Kebab',
      'Amrit Bar,${link('$cell:0xa1')}\n'
          'Efes,${link('0x0:0xe2')}\n'
          'Rough,${link('$cell:0xc3')}\n'
          'Unknown,${link('0x0:0xd4')}',
    );
    expect(places.keys, ['Kebab/Amrit Bar', 'Kebab/Efes', 'Kebab/Rough']);
    expect(places['Kebab/Amrit Bar']!.position, const LatLng(52.1, 21.1));
    expect(places['Kebab/Efes']!.position, const LatLng(52.2, 21.2));
    expect(places['Kebab/Efes']!.exact, isTrue);
    expect(places['Kebab/Rough']!.exact, isFalse);

    // In another list too, and Google's own position wins.
    final more = await import(
      'Lunch',
      'Efes,${link('0x0:0xe2')}\n'
          'Amrit,${link('$cell:0xa1', '!8m2!3d52.3!4d21.3')}',
    );
    expect(more['Lunch/Efes']!.position, const LatLng(52.2, 21.2));
    expect(more['Lunch/Amrit']!.position, const LatLng(52.3, 21.3));
  });

  testWidgets('markers on the map lead to a trip', (tester) async {
    server
      ..geocode = '[]'
      ..photon = jsonEncode({
        'features': [
          for (final (name, lon) in [
            ('Pałac Kultury', 21.02),
            ('Pałac Kultury', 19.0),
          ])
            {
              'properties': {'name': name, 'city': 'W$lon'},
              'geometry': {
                'coordinates': [lon, 52.23],
              },
            },
        ],
      });
    await pumpApp(tester, planner);
    await import(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('🐝'), findsOneWidget);
    expect(find.byIcon(Icons.star), findsNWidgets(2));
    expect(find.byIcon(Icons.favorite), findsOneWidget);

    await tap(tester, find.text('🐝'));
    expect(find.text('Pałac Kultury'), findsOneWidget);
    expect(find.textContaining('big'), findsOneWidget);
    await tester.tapAt(const Offset(200, 300));
    await tester.pumpAndSettle();
    expect(planner.to, isNull);

    // It has moved, so another one beside it has room for its icon.
    final bee = planner.saved.lists.first;
    expect(bee.places.first.position, const LatLng(52.23, 21.02));
    tester
        .widget<SavedLayer>(find.byType(SavedLayer))
        .onTap(bee, bee.places.first);
    await tester.pumpAndSettle();
    await tap(
      tester,
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Destination'),
      ),
    );
    expect(planner.to!.position, const LatLng(52.23, 21.02));
    expect(planner.saved.lists.first.places.first.exact, isTrue);

    // It has no name of its own.
    final saved = planner.saved.lists[1];
    tester
        .widget<SavedLayer>(find.byType(SavedLayer))
        .onTap(saved, saved.places.last);
    await tester.pumpAndSettle();
    await tap(
      tester,
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Start'),
      ),
    );
    expect(planner.from!.name, 'Pin');
  });

  testWidgets('search knows them, also offline', (tester) async {
    server.broken.add('geocode');
    await pumpApp(tester, planner);
    await import(tester);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tap(tester, find.text('Destination'));
    await type(tester, 'palac kul');
    expect(find.text('🐝 Miód'), findsOneWidget);
    await tap(tester, find.text('Pałac Kultury'));
    expect(planner.to!.name, 'Pałac Kultury');
    expect(planner.saved.lists.first.places.first.exact, isFalse);
  });

  test('a chain of shops stays where it is', () async {
    await planner.saved.import('a.csv', textBytes('T,U\nDworzec,$palaceLink'));
    server
      ..geocode = '[]'
      ..photon = jsonEncode({
        'features': [
          for (final lon in [21.01, 21.02])
            {
              'properties': {'name': 'Dworzec'},
              'geometry': {
                'coordinates': [lon, 52.23],
              },
            },
        ],
      });
    final list = planner.saved.lists.single;
    final place = list.places.single;
    expect(
      await planner.saved.settle(list, place, planner.api, language: 'pl'),
      place,
    );
  });
}
