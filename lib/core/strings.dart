import 'package:flutter/widgets.dart';
import 'package:osm_transit_planner/core/offline/region.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
import 'package:osm_transit_planner/core/place_synonyms.dart';
import 'package:osm_transit_planner/core/place_type.dart';
import 'package:osm_transit_planner/core/saved_list.dart';
import 'package:osm_transit_planner/core/trip.dart';
import 'package:osm_transit_planner/core/zones.dart';

part 'nearby_strings.dart';
part 'stage_strings.dart';

/// Every text of the app, in Polish and English.
class S {
  const new(this.language);

  factory of(BuildContext context) =>
      S(Localizations.localeOf(context).languageCode);

  static const locales = [Locale('en'), Locale('pl')];

  final String language;

  String _t(String en, String pl) => language == 'pl' ? pl : en;

  String get from => _t('Start', 'Start');
  String get to => _t('Destination', 'Cel');
  String get swap => _t('Swap', 'Zamień');
  String get myLocation => _t('Location', 'Lokalizacja');
  String get noLocation => _t('GPS ✗', 'GPS ✗');
  String get newWay => _t('Rerouted', 'Przeliczono');
  String tooLateFor(String time) => _t('Late: $time', 'Spóźnienie: $time');
  String get pin => _t('Pin', 'Pinezka');
  String get fromHere => _t('Start', 'Start');
  String get toHere => _t('Destination', 'Cel');
  String get share => _t('Share', 'Udostępnij');
  String get linkCopied => _t('Copied', 'Skopiowano');
  String get refresh => _t('Refresh', 'Odśwież');
  String get copy => _t('Copy', 'Kopiuj');
  String get copied => _t('Copied', 'Skopiowano');
  String get addToCalendar => _t('Calendar', 'Kalendarz');
  String get noCalendar => _t('Calendar ✗', 'Kalendarz ✗');
  String tripTo(String place) => '→ $place';
  String arrival(String place, String clock) => '⚑ $clock $place';
  String ride({
    required String line,
    required String? headsign,
    required String from,
    required String leaves,
    required String to,
    required String arrives,
    required String details,
  }) {
    final towards = headsign == null ? '' : ' → $headsign';
    return '$line$towards\n$leaves $from\n$arrives $to ($details)';
  }

  String get map => _t('Map', 'Mapa');
  String get saved => _t('Saved', 'Zapisane');
  String savedList(SavedList list) => list.name.isNotEmpty
      ? list.name
      : list.style == SavedStyle.starred
      ? _t('Starred', 'Gwiazdka')
      : _t('Labelled', 'Etykiety');
  String get importTitle => _t('Import', 'Import');

  /// The two boxes to tick in Google Takeout.
  String get takeoutSaved => _t('Saved', 'Zapisane');
  String get takeoutMaps => _t('Maps', 'Mapy');

  /// The box that unticks every other one there.
  String get takeoutAll => _t('All', 'Wszystkie');

  /// The file type to download from there.
  String get zip => 'ZIP';
  String noBrowser(String site) =>
      _t('Browser ✗ $site', 'Przeglądarka ✗ $site');
  String get openTakeout => 'Takeout';
  String get chooseFile => _t('File', 'Plik');
  String imported(int count) => count == 0
      ? _t('Empty', 'Pusto')
      : _t('Imported: $count', 'Zaimportowano: $count');
  String placeCount(int count) => _t('Places: $count', 'Miejsca: $count');
  String get emojiHint => _t('Emoji', 'Emoji');
  String get findEmoji => _t('Emoji', 'Emoji');

  /// The categories of `assets/emoji.tsv`, as keyboards name them.
  List<String> get emojiGroups => [
    _t('Smileys', 'Buźki'),
    _t('People', 'Ludzie'),
    _t('Nature', 'Przyroda'),
    _t('Food', 'Jedzenie'),
    _t('Travel', 'Podróże'),
    _t('Activities', 'Aktywności'),
    _t('Objects', 'Przedmioty'),
    _t('Symbols', 'Symbole'),
    _t('Flags', 'Flagi'),
  ];
  String get delete => _t('Delete', 'Usuń');
  String get save => _t('Save', 'Zapisz');
  String savePlace(String place) => _t('Save: $place', 'Zapisz: $place');
  String get move => _t('Move', 'Przenieś');
  String movePlace(String place) => _t('Move: $place', 'Przenieś: $place');
  String get deleteFromList => _t('Delete', 'Usuń');
  String get findList => _t('Search', 'Szukaj');
  String get newList => _t('List', 'Lista');
  String get listName => _t('Name', 'Nazwa');
  String get create => _t('Create', 'Utwórz');
  String savedIn(SavedList list) =>
      _t('Saved: ${savedList(list)}', 'Zapisano: ${savedList(list)}');
  String deleted(String what) => _t('Deleted: $what', 'Usunięto: $what');
  String get undo => _t('Undo', 'Cofnij');

  String get offlineTitle => _t('Offline', 'Offline');
  String get offlineSources => [
    'OpenStreetMap',
    'Protomaps',
    'Geofabrik',
    'Transitous',
    'PKP PLK',
    'mkuran.pl',
  ].join(' · ');

  /// Downloaded parts are used by themselves when there is no network.
  String get offlineAuto => _t('Automatic', 'Automatycznie');
  String offlinePart(OfflinePart part) => switch (part) {
    OfflinePart.map => _t('Map', 'Mapa'),
    OfflinePart.places => _t('Addresses', 'Adresy'),
    OfflinePart.timetable => timetables,
  };

  String get download => _t('Download', 'Pobierz');
  String get install => _t('Install', 'Instaluj');
  String downloading(String region) =>
      _t('Downloading: $region', 'Pobieranie: $region');
  String get downloadAnyway => _t('Download', 'Pobierz');
  String get noWifi => _t('Wi-Fi', 'Wi-Fi');
  String mobileData(int bytes) => size(bytes);
  String get downloadFailed => _t('Failed', 'Błąd');
  String get searchRegion => _t('Search', 'Szukaj');
  String chosenRegions(int count) => _t('Chosen ($count)', 'Wybrane ($count)');
  String get nothingChosen => _t('Empty', 'Pusto');
  String get allRegions => _t('Countries', 'Kraje');
  String regionCount(int count) => _t('Regions: $count', 'Regiony: $count');
  String wholeCountry(int bytes) =>
      _t('All (${size(bytes)})', 'Całość (${size(bytes)})');
  String get waiting => _t('Waiting', 'Czeka');
  String get cancelAll => _t('Cancel', 'Anuluj');
  String get updateOne => _t('Update', 'Aktualizuj');
  String updateAll(int bytes) =>
      _t('Update (${size(bytes)})', 'Aktualizuj (${size(bytes)})');
  String progress(int done, int all) => '${size(done)} / ${size(all)}';
  String onDevice(int bytes) =>
      _t('Used: ${size(bytes)}', 'Zajęte: ${size(bytes)}');
  String get offlineTrips => _t('Offline', 'Offline');
  String get show => _t('Show', 'Pokaż');
  String get hide => _t('Hide', 'Ukryj');
  String get siteTrips => _t('Scheduled', 'Rozkładowo');

  /// The credits the page's data asks for: names only.
  String siteSources(DateTime? taken) => [
    'ZTM Warszawa',
    'WKD',
    'PKP PLK',
    'KM',
    'mkuran.pl${taken == null ? '' : ' ${day(taken)}'}',
    'Protomaps',
  ].join(' · ');

  String get cancel => _t('Cancel', 'Anuluj');

  String size(int bytes) {
    if (bytes < 1e9) return '${(bytes / 1e6).ceil()} MB';
    final large = (bytes / 1e9).toStringAsFixed(1);
    return '${_t(large, large.replaceFirst('.', ','))} GB';
  }

  String get back => _t('Back', 'Wstecz');
  String get close => _t('Close', 'Zamknij');
  String get retry => _t('Retry', 'Ponów');
  String get failed => _t('Failed', 'Błąd');
  String get noTrips => _t('Nothing', 'Brak');
  String get noRoute => _t('Unreachable', 'Nieosiągalne');
  String get noPlaces => _t('Nothing', 'Brak');
  String get noExactPlace => _t('Similar', 'Podobne');
  String get registeredOffice => _t('Office', 'Siedziba');
  String get earlier => _t('Earlier', 'Wcześniejsze');
  String get later => _t('Later', 'Późniejsze');
  String get hint => _t('Destination', 'Cel');
  String get setPlace => _t('Set', 'Ustaw');
  String get change => _t('Change', 'Zmień');

  String get departNow => _t('Now', 'Teraz');
  String get departAt => _t('Depart', 'Wyjazd');
  String get arriveBy => _t('Arrive', 'Przyjazd');
  String get done => _t('Done', 'Gotowe');
  String get vehicles => _t('Vehicles', 'Pojazdy');
  String get allVehicles => _t('All', 'Wszystkie');
  String get wheelchair => _t('Wheelchair', 'Wózek');
  String get sortBy => _t('Sort', 'Sortuj');

  String get transfer => _t('Transfer', 'Przesiadka');
  String get cancelled => _t('Cancelled', 'Odwołany');
  String get scheduled => _t('Scheduled', 'Rozkładowo');
  String get onTime => _t('Punctual', 'Punktualnie');
  String get departures => _t('Departures', 'Odjazdy');
  String get noDepartures => _t('Nothing', 'Brak');
  String get timetables => _t('Timetables', 'Rozkłady');

  String favourite(Favourite f) => switch (f) {
    Favourite.home => _t('Home', 'Dom'),
    Favourite.work => _t('Work', 'Praca'),
  };

  String mode(TravelMode m) => switch (m) {
    TravelMode.car => _t('Car', 'Samochód'),
    TravelMode.transit => _t('Transit', 'Komunikacja'),
    TravelMode.walk => _t('Walk', 'Pieszo'),
    TravelMode.bike => _t('Bike', 'Rower'),
  };

  String street(String apiMode) =>
      mode(TravelMode.values.firstWhere((m) => m.apiMode == apiMode));

  String vehicle(Vehicle v) => switch (v) {
    Vehicle.train => _t('Train', 'Pociąg'),
    Vehicle.subway => _t('Subway', 'Metro'),
    Vehicle.tram => _t('Tram', 'Tramwaj'),
    Vehicle.bus => _t('Bus', 'Autobus'),
    Vehicle.coach => _t('Coach', 'Autokar'),
    Vehicle.ferry => _t('Ferry', 'Prom'),
    Vehicle.plane => _t('Plane', 'Samolot'),
  };

  String order(TripOrder o) => switch (o) {
    TripOrder.departure => _t('Departure', 'Odjazd'),
    TripOrder.fastest => _t('Fastest', 'Najszybciej'),
    TripOrder.arrival => _t('Earliest', 'Najwcześniej'),
    TripOrder.transfers => _t('Transfers', 'Przesiadki'),
    TripOrder.walking => _t('Walking', 'Chodzenie'),
  };

  String departure(String clock, String stop) => '$clock · $stop';

  String also(String clocks) => '+ $clocks';

  String platform(String track) => _t('Platform $track', 'Peron $track');

  String delay(int minutes) => minutes > 0
      ? _t('$minutes min late', 'Opóźnienie $minutes min')
      : _t('${-minutes} min early', 'Wcześniej ${-minutes} min');

  String stops(int count) {
    if (language != 'pl') return count == 1 ? '1 stop' : '$count stops';
    if (count == 1) return '1 przystanek';
    final few = count % 10 >= 2 && count % 10 <= 4 && (count % 100) ~/ 10 != 1;
    return few ? '$count przystanki' : '$count przystanków';
  }

  String duration(Duration d) {
    final minutes = (d.inSeconds / 60).round();
    final days = minutes ~/ (24 * 60);
    final hours = minutes ~/ 60 % 24;
    if (days > 0) return hours == 0 ? '$days d' : '$days d $hours h';
    if (hours == 0) return '$minutes min';
    return minutes % 60 == 0 ? '$hours h' : '$hours h ${minutes % 60} min';
  }

  String distance(double meters) {
    if (meters < 1000) return '${(meters / 10).round() * 10} m';
    final km = (meters / 1000).toStringAsFixed(meters < 10000 ? 1 : 0);
    return '${language == 'pl' ? km.replaceAll('.', ',') : km} km';
  }

  /// `20:41`, with the weekday added when that is not the day of [now].
  String clock(DateTime time, String? zone, {DateTime? now}) {
    final t = wallClock(time, zone);
    final text = '${_two(t.hour)}:${_two(t.minute)}';
    if (now == null) return text;
    final today = wallClock(now, zone);
    return t.day == today.day && t.month == today.month
        ? text
        : '$text (${weekday(t)})';
  }

  String weekday(DateTime wall) => _t(
    const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][wall.weekday - 1],
    const ['pon.', 'wt.', 'śr.', 'czw.', 'pt.', 'sob.', 'niedz.'][wall.weekday -
        1],
  );

  String day(DateTime wall) =>
      '${weekday(wall)} ${wall.day}.${_two(wall.month)}';

  static String _two(int n) => n.toString().padLeft(2, '0');
}
