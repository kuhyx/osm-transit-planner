import 'package:flutter/widgets.dart';
import 'package:osm_transit_planner/core/place.dart';
import 'package:osm_transit_planner/core/place_store.dart';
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

  String get from => _t('Choose starting point', 'Wybierz punkt początkowy');
  String get to => _t('Where to?', 'Dokąd?');
  String get swap => _t('Swap start and end', 'Zamień miejscami');
  String get myLocation => _t('My location', 'Moja lokalizacja');
  String get noLocation =>
      _t('Your location is not available', 'Lokalizacja jest niedostępna');
  String get newWay =>
      _t('New route from where you are', 'Nowa trasa z miejsca, gdzie jesteś');
  String tooLateFor(String time) =>
      _t('too late to arrive by $time', 'za późno, by dotrzeć do $time');
  String get pin => _t('Point on the map', 'Punkt na mapie');
  String get fromHere => _t('Directions from here', 'Trasa stąd');
  String get toHere => _t('Directions to here', 'Trasa dotąd');
  String get share => _t('Share', 'Udostępnij');
  String get linkCopied => _t('Link copied', 'Skopiowano link');
  String get refresh => _t('Refresh', 'Odśwież');
  String get copy => _t('Copy trip', 'Kopiuj trasę');
  String get copied => _t('Trip copied', 'Skopiowano trasę');
  String get addToCalendar => _t('Add to calendar', 'Dodaj do kalendarza');
  String get noCalendar =>
      _t('Update or install Calendar', 'Zainstaluj lub zaktualizuj Calendar');
  String tripTo(String place) => _t('Trip to $place', 'Podróż do: $place');
  String arrival(String place, String clock) =>
      _t('Arrive at $place at $clock', 'Przyjazd: $place o $clock');
  String ride({
    required String line,
    required String? headsign,
    required String from,
    required String leaves,
    required String to,
    required String arrives,
    required String details,
  }) {
    final towards = headsign == null
        ? ''
        : _t(' towards $headsign', ' w kierunku: $headsign');
    return _t(
      '$line$towards from $from at $leaves. '
          'Get off at $to at $arrives ($details)',
      '$line$towards z: $from o $leaves. '
          'Wysiądź na przystanku: $to o $arrives ($details)',
    );
  }

  String get saved => _t('Saved', 'Zapisane');
  String savedList(SavedList list) => list.name.isNotEmpty
      ? list.name
      : list.style == SavedStyle.starred
      ? _t('Starred places', 'Miejsca z gwiazdką')
      : _t('Labelled places', 'Miejsca z etykietami');
  String get importTitle =>
      _t('Import from Google Maps', 'Import z Map Google');
  String get importSteps => _t(
    '1. Open Google Takeout and deselect all. Then select "Saved" and '
        '"Maps (your places)".\n'
        '2. Create the export and download the ZIP file. This works on a '
        'computer too: then copy the file to this device.\n'
        '3. Come back here and choose that file.',
    '1. Otwórz Google Takeout i odznacz wszystko. Potem zaznacz „Zapisane” '
        'i „Mapy (Twoje miejsca)”.\n'
        '2. Utwórz eksport i pobierz plik ZIP. Możesz to zrobić też na '
        'komputerze: potem skopiuj plik na to urządzenie.\n'
        '3. Wróć tutaj i wybierz ten plik.',
  );
  String noBrowser(String site) => _t(
    'No browser on this device can open $site. Use a computer.',
    'Żadna przeglądarka na tym urządzeniu nie otworzy $site. Użyj komputera.',
  );
  String get openTakeout => _t('Open Takeout', 'Otwórz Takeout');
  String get chooseFile => _t('Choose file', 'Wybierz plik');
  String imported(int count) => count == 0
      ? _t('No places found in this file', 'Brak miejsc w tym pliku')
      : _t('Places imported: $count', 'Zaimportowane miejsca: $count');
  String placeCount(int count) => _t('Places: $count', 'Miejsca: $count');
  String get emojiHint => _t('Emoji on the map', 'Emoji na mapie');
  String get findEmoji => _t('Find an emoji', 'Szukaj emoji');

  /// The categories of `assets/emoji.tsv`, as keyboards name them.
  List<String> get emojiGroups => [
    _t('Smileys & Emotion', 'Buźki i emocje'),
    _t('People & Body', 'Ludzie i ciało'),
    _t('Animals & Nature', 'Zwierzęta i przyroda'),
    _t('Food & Drink', 'Jedzenie i napoje'),
    _t('Travel & Places', 'Podróże i miejsca'),
    _t('Activities', 'Aktywności'),
    _t('Objects', 'Przedmioty'),
    _t('Symbols', 'Symbole'),
    _t('Flags', 'Flagi'),
  ];
  String get delete => _t('Delete', 'Usuń');
  String get save => _t('Save', 'Zapisz');
  String savePlace(String place) => _t('Save: $place', 'Zapisz: $place');
  String get move => _t('Move to another list', 'Przenieś na inną listę');
  String movePlace(String place) => _t('Move: $place', 'Przenieś: $place');
  String get deleteFromList => _t('Delete from this list', 'Usuń z tej listy');
  String get findList => _t('Find a list', 'Szukaj listy');
  String get newList => _t('New list', 'Nowa lista');
  String get listName => _t('Name', 'Nazwa');
  String get create => _t('Create', 'Utwórz');
  String savedIn(SavedList list) =>
      _t('Saved: ${savedList(list)}', 'Zapisano: ${savedList(list)}');
  String deleted(String what) => _t('Deleted: $what', 'Usunięto: $what');
  String get undo => _t('Undo', 'Cofnij');

  String get offlineTitle =>
      _t('Maps and timetables offline', 'Mapa i rozkłady offline');
  String get offlineAbout => _t(
    'Choose what to keep on this device: the map, addresses and timetables of '
        'buses, trams, metro and trains. The app uses them by itself when '
        'there is no internet.',
    'Wybierz, co ma być na tym urządzeniu: mapa, adresy oraz rozkłady '
        'autobusów, tramwajów, metra i pociągów. Aplikacja sama z nich '
        'korzysta, gdy nie ma internetu.',
  );
  String get offlineSources => _t(
    'Sources: OpenStreetMap, Protomaps, Geofabrik, Transitous, PKP PLK '
        '(mkuran.pl)',
    'Źródła: OpenStreetMap, Protomaps, Geofabrik, Transitous, PKP PLK '
        '(mkuran.pl)',
  );
  String get download => _t('Download', 'Pobierz');
  String downloading(String region) =>
      _t('Downloading: $region', 'Pobieranie: $region');
  String get downloadAnyway => _t('Download anyway', 'Pobierz mimo to');
  String get noWifi => _t('No Wi-Fi', 'Brak Wi-Fi');
  String mobileData(int bytes) => _t(
    'This would use ${size(bytes)} of mobile data.',
    'To zużyje ${size(bytes)} danych komórkowych.',
  );
  String get downloadFailed => _t(
    'Could not download. Check the connection and the free space.',
    'Nie udało się pobrać. Sprawdź połączenie i wolne miejsce.',
  );
  String get searchRegion =>
      _t('Search for a country or region', 'Szukaj kraju lub regionu');
  String chosenRegions(int count) => _t('Chosen ($count)', 'Wybrane ($count)');
  String get nothingChosen => _t(
    'Nothing yet. Download a region from the list of all countries.',
    'Jeszcze nic. Pobierz region z listy wszystkich krajów.',
  );
  String get allRegions => _t('All countries', 'Wszystkie kraje');
  String regionCount(int count) => _t('Regions: $count', 'Regiony: $count');
  String wholeCountry(int bytes) => _t(
    'Download the whole country (${size(bytes)})',
    'Pobierz cały kraj (${size(bytes)})',
  );
  String get waiting => _t('Waiting', 'Czeka');
  String get cancelAll => _t('Cancel all', 'Anuluj wszystko');
  String get updateOne => _t('Update', 'Aktualizuj');
  String update(int bytes) =>
      _t('update: ${size(bytes)}', 'aktualizacja: ${size(bytes)}');
  String updateAll(int bytes) =>
      _t('Update all (${size(bytes)})', 'Aktualizuj wszystko (${size(bytes)})');
  String progress(int done, int all) =>
      _t('${size(done)} of ${size(all)}', '${size(done)} z ${size(all)}');
  String validUntil(DateTime day) => _t(
    'Timetables valid until ${this.day(day)}',
    'Rozkłady ważne do: ${this.day(day)}',
  );
  String onDevice(int bytes) =>
      _t('On this device: ${size(bytes)}', 'Na tym urządzeniu: ${size(bytes)}');
  String get offlineTrips => _t(
    'No connection: planned times, estimated walks',
    'Brak połączenia: godziny z rozkładu, szacowane dojścia',
  );
  String siteSources(DateTime? taken) {
    final when = taken == null ? '' : ', ${day(taken)}';
    return _t(
      'Timetables: ZTM Warszawa, WKD, PKP PLK, KM (processed by '
          'mkuran.pl$when) · map: Protomaps',
      'Rozkłady: ZTM Warszawa, WKD, PKP PLK, KM (oprac. mkuran.pl$when) · '
          'mapa: Protomaps',
    );
  }

  String get siteTrips => _t(
    'Planned times from saved timetables (later weeks repeat them); walks '
        'are estimated',
    'Godziny z zapisanych rozkładów (dalsze tygodnie je powtarzają); dojścia '
        'szacowane',
  );
  String get cancel => _t('Cancel', 'Anuluj');

  String size(int bytes) {
    if (bytes < 1e9) return '${(bytes / 1e6).ceil()} MB';
    final large = (bytes / 1e9).toStringAsFixed(1);
    return '${_t(large, large.replaceFirst('.', ','))} GB';
  }

  String get back => _t('Back', 'Wstecz');
  String get close => _t('Close', 'Zamknij');
  String get retry => _t('Try again', 'Spróbuj ponownie');
  String get failed => _t(
    'Could not load the data. Check your connection.',
    'Nie udało się pobrać danych. Sprawdź połączenie.',
  );
  String get noTrips => _t(
    'No connections found. Try another time or more vehicles.',
    'Brak połączeń. Zmień godzinę lub środki transportu.',
  );
  String get noRoute => _t('No route found', 'Nie znaleziono trasy');
  String get noPlaces => _t('Nothing found', 'Brak wyników');
  String get noExactPlace => _t(
    'No exact match. Check the spelling or try the address.',
    'Brak dokładnego wyniku. Sprawdź pisownię albo wpisz adres.',
  );
  String get registeredOffice => _t('Registered office', 'Siedziba');
  String get earlier => _t('Earlier', 'Wcześniejsze');
  String get later => _t('Later', 'Późniejsze');
  String get hint => _t(
    'Search for a destination or hold a point on the map.',
    'Wyszukaj cel albo przytrzymaj punkt na mapie.',
  );
  String get setPlace => _t('Tap to set', 'Dotknij, aby ustawić');
  String get change => _t('Change', 'Zmień');

  String get departNow => _t('Leave now', 'Wyrusz teraz');
  String get departAt => _t('Depart at', 'Wyrusz o');
  String get arriveBy => _t('Arrive by', 'Dotrzyj do');
  String get done => _t('Done', 'Gotowe');
  String get vehicles => _t('Vehicles', 'Środki transportu');
  String get allVehicles => _t('All vehicles', 'Wszystkie pojazdy');
  String get wheelchair => _t('Wheelchair accessible', 'Dostępne dla wózków');
  String get sortBy => _t('Sort by', 'Sortuj wg');

  String get transfer => _t('Transfer', 'Przesiadka');
  String get cancelled => _t('Cancelled', 'Odwołany');
  String get scheduled => _t('Scheduled', 'Według rozkładu');
  String get onTime => _t('On time', 'O czasie');
  String get departures => _t('Departures', 'Odjazdy');
  String get noDepartures => _t('No departures', 'Brak odjazdów');
  String get timetables => _t('Timetable sources', 'Źródła rozkładów');

  String favourite(Favourite f) => switch (f) {
    Favourite.home => _t('Home', 'Dom'),
    Favourite.work => _t('Work', 'Praca'),
  };

  String mode(TravelMode m) => switch (m) {
    TravelMode.car => _t('Car', 'Samochód'),
    TravelMode.transit => _t('Public transport', 'Transport publiczny'),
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
    TripOrder.departure => _t('Departure time', 'Godzina odjazdu'),
    TripOrder.fastest => _t('Shortest trip', 'Najkrótsza podróż'),
    TripOrder.arrival => _t('Earliest arrival', 'Najwcześniejszy przyjazd'),
    TripOrder.transfers => _t('Fewer transfers', 'Mniej przesiadek'),
    TripOrder.walking => _t('Less walking', 'Mniej chodzenia'),
  };

  String departure(String clock, String stop) =>
      _t('Departs $clock from $stop', 'Odjazd: $clock z: $stop');

  String also(String clocks) => _t('Also at $clocks', 'A także: $clocks');

  String platform(String track) => _t('Platform $track', 'Peron $track');

  String delay(int minutes) => minutes > 0
      ? _t('$minutes min late', 'Opóźnienie $minutes min')
      : _t('${-minutes} min early', '${-minutes} min przed czasem');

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
