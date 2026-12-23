import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cross_file/cross_file.dart';
import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:osm_transit_planner/core/geo.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/planner.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/takeout.dart';
import 'package:osm_transit_planner/ui/saved_layer.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import 'fake.dart';

const _maps = 'https://www.google.com/maps';
const _palace = '$_maps/place/x/data=!4m2!3m1!1s0x471ecc8c92692e49:0x1';

Uint8List _bytes(String text) => utf8.encode(text);

String _json(List<Map<String, Object?>> features) => jsonEncode({
  'type': 'FeatureCollection',
  'features': [
    for (final f in features)
      {
        'geometry': {'coordinates': f.remove('at')},
        'properties': f,
      },
  ],
});

final String _labels = _json([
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

final String _starred = _json([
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
      (zip, f) => zip..add(ArchiveFile.bytes(f.key, _bytes(f.value))),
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
  group('Takeout', () {
    test('positions in links', () {
      const at = LatLng(52.25, 21.02);
      for (final link in [
        '$_maps/search/52.25,21.02',
        '$_maps/search/52.25,+21.02',
        '$_maps?q=52.25%2C21.02',
        '$_maps/@52.25,21.02,17z',
        '$_maps/place/A/@1.0,2.0,3z/data=!3d52.25!4d21.02',
      ]) {
        expect(linkPosition(link), (at, true), reason: link);
      }
      for (final link in [
        '$_maps/search/152.25,21.02',
        '$_maps/place/x/data=!1s0x0:0x1',
        'https://example.com/52.25,21.02',
        'http://[',
      ]) {
        expect(linkPosition(link), isNull, reason: link);
      }
      final (palace, exact) = linkPosition(_palace)!;
      expect(distanceKm(palace, const LatLng(52.2318, 21.006)), lessThan(0.1));
      expect(exact, isFalse);
    });

    test('place ids all over the world', () {
      // One S2 cell on each face of the cube, from s2geometry.
      for (final (id, lat, lon) in [
        ('1000000000000000', 0.0, 0.0),
        ('3000000000000000', 0.0, 90.0),
        ('5000000000000000', 90.0, null),
        ('7000000000000000', 0.0, 180.0),
        ('9000000000000000', 0.0, -90.0),
        ('b000000000000000', -90.0, null),
      ]) {
        final at = cellCentre(id);
        expect(at.latitude, closeTo(lat, 0.01), reason: id);
        if (lon != null) {
          expect(at.longitude.abs(), closeTo(lon.abs(), 0.01), reason: id);
        }
      }
      final liberty = cellCentre('89c25090129c363d');
      expect(distanceKm(liberty, const LatLng(40.6892, -74.0445)), lessThan(1));
    });

    test('a list keeps names and notes', () {
      final list = readTakeout(
        'Takeout/Zapisane/🐝 Miód.csv',
        _bytes('''
Tytuł,Notatka,URL,Tagi,Komentarz
"Pasieka ""U Jana"", Wola","good
honey",$_palace,,open late
,,$_maps/place/Pod+Lipą/data=!1s0x471ecc8c92692e49:0x1,,
No link,,,,
Shop,,https://example.com,,
$_palace
a"b,,$_palace'''),
      ).single;
      expect(list.name, '🐝 Miód');
      expect(list.icon, '🐝');
      expect(list.places.map((p) => p.name), [
        'Pasieka "U Jana", Wola',
        'Pod Lipą',
        'x',
        'a"b',
      ]);
      expect(list.places.first.note, 'good\nhoney\nopen late');
    });

    test('known lists have their own look', () {
      expect(SavedStyle.of('Ulubione'), SavedStyle.favourites);
      expect(SavedStyle.of('Want to go'), SavedStyle.wantToGo);
      expect(SavedStyle.of('Kebab'), SavedStyle.other);
      expect(SavedList(name: 'Kebab', places: const []).icon, isNull);
    });

    test('other files are ignored', () {
      final reviews = _json([
        {
          'at': [1, 2],
          'google_maps_url': _palace,
          'five_star_rating_published': 5,
        },
      ]);
      for (final (name, text) in [
        ('Reviews.json', reviews),
        ('a.json', '{'),
        ('a.json', '[]'),
        ('a.json', '{}'),
        ('videos.csv', 'Title,URL\na,https://youtu.be/x'),
        ('photo.jpg', ''),
        ('README', ''),
      ]) {
        expect(readTakeout(name, _bytes(text)), isEmpty, reason: name);
      }
    });
  });

  group('app', () {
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
          'T,N,URL\nPałac Kultury,big,$_palace\nPod Lipą,,$_palace',
      'Takeout/Zapisane/Ulubione.csv':
          'T,N,URL\nKino,,"$_maps/search/52.2,21.05"\n'
          ',,"$_maps/search/52.2,21.05"',
      'Takeout/Mapy/Oznaczone.json': _starred,
      'Takeout/Mapy/Etykiety.json': _labels,
      'Takeout/nested.zip': '',
    });

    Future<void> import(WidgetTester tester) async {
      picker.files = [_File('takeout.zip', zip)];
      await tap(tester, find.byTooltip('Saved places'));
      await tap(tester, find.text('Choose file'));
    }

    testWidgets('import, change, hide and delete lists', (tester) async {
      final real = UrlLauncherPlatform.instance;
      addTearDown(() => UrlLauncherPlatform.instance = real);
      final launcher = FakeLauncher();
      UrlLauncherPlatform.instance = launcher;
      await pumpApp(tester, planner);
      await tap(tester, find.byTooltip('Saved places'));
      await tap(tester, find.text('Open Takeout'));
      expect(launcher.opened.single, startsWith('https://takeout.google.com'));
      expect(find.byType(SnackBar), findsNothing);
      launcher.noBrowser = true;
      await tap(tester, find.text('Open Takeout'));
      expect(
        find.text(
          'No browser on this device can open takeout.google.com. '
          'Use a computer.',
        ),
        findsOneWidget,
      );
      ScaffoldMessenger.of(tester.element(find.byType(AppBar)))
          .clearSnackBars();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Choose file'));
      expect(find.byType(SnackBar), findsNothing);
      // The first byte of the flags says that a password is needed.
      picker.files = [_File('locked.zip', Uint8List.fromList(zip)..[6] = 1)];
      await tap(tester, find.text('Choose file'));
      expect(find.text('No places found in this file'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(AppBar)))
          .clearSnackBars();
      await tester.pumpAndSettle();

      picker.files = [_File('takeout.zip', zip)];
      await tap(tester, find.text('Choose file'));
      expect(find.text('Places imported: 9'), findsOneWidget);
      expect(find.text('Starred places'), findsOneWidget);
      expect(find.text('Labelled places'), findsOneWidget);
      expect(planner.store.favourite(Favourite.home)!.name, 'Wolska 117');
      expect(planner.store.favourite(Favourite.work)!.name, 'Work');

      final honey = find.widgetWithText(ListTile, '🐝 Miód');
      Finder inHoney(Finder what) => find.descendant(of: honey, matching: what);
      await tap(tester, inHoney(find.byType(SavedIcon)));
      await tester.enterText(find.byType(TextField), ' ');
      await tester.enterText(find.byType(TextField), '🧭');
      await tester.pumpAndSettle();
      await tap(tester, inHoney(find.byType(Switch)));
      await tap(tester, find.text('Choose file'));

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
        'Takeout/Zapisano/Kebab.csv': 'T,N,URL\nA,,$_palace',
        'Takeout/Zapisano/Kino.csv': 'T,N,URL\nB,,$_palace',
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
      Uint8List labels(double lon) => _bytes(
        _json([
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
      await tester.pageBack();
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

      await tap(tester, find.text('🐝'));
      await tap(tester, find.text('Directions to here'));
      expect(planner.to!.position, const LatLng(52.23, 21.02));
      expect(planner.saved.lists.first.places.first.exact, isTrue);

      // It has no name of its own.
      final saved = planner.saved.lists[1];
      tester
          .widget<SavedLayer>(find.byType(SavedLayer))
          .onTap(saved, saved.places.last);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Directions from here'));
      expect(planner.from!.name, 'Point on the map');
    });

    testWidgets('search knows them, also offline', (tester) async {
      server.broken.add('geocode');
      await pumpApp(tester, planner);
      await import(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(tester, find.text('Where to?'));
      await type(tester, 'palac kul');
      expect(find.text('🐝 Miód'), findsOneWidget);
      await tap(tester, find.text('Pałac Kultury'));
      expect(planner.to!.name, 'Pałac Kultury');
      expect(planner.saved.lists.first.places.first.exact, isFalse);
    });

    test('a chain of shops stays where it is', () async {
      await planner.saved.import('a.csv', _bytes('T,U\nDworzec,$_palace'));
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
  });
}
