part of 'strings.dart';

/// The texts about trips in stages.
extension StageStrings on S {
  String stageTo(TravelMode m, String place) =>
      _t('${mode(m)} to $place', '${mode(m)} do: $place');

  String get addStage => _t('Add stage', 'Dodaj etap');
  String get nextStop => _t('Where next?', 'Dokąd dalej?');
  String get stages => _t('Trip in stages', 'Podróż w etapach');
  String get stopOnTheWay => _t('Stop on the way', 'Przystanek po drodze');
  String get removeStage => _t('Remove stage', 'Usuń etap');
  String get more => _t('More', 'Więcej');
  String get anyTime => _t('Any time', 'O dowolnej porze');
  String get noStay => _t('No stay', 'Bez postoju');
  String stay(Duration d) =>
      _t('Stay: ${duration(d)}', 'Postój: ${duration(d)}');
  String spare(Duration d) =>
      _t('Spare time: ${duration(d)}', 'Zapas czasu: ${duration(d)}');
  String tooLate(Duration d) => _t(
    'Too little time: you arrive ${duration(d)} late',
    'Za mało czasu: dotrzesz ${duration(d)} za późno',
  );
  String heldUp(Duration d) => _t(
    'Too little time: you leave ${duration(d)} late',
    'Za mało czasu: wyruszysz ${duration(d)} za późno',
  );
  String get clash => _t('These times clash', 'Te godziny się wykluczają');
  String get clashHint => _t(
    'Tap to see what can be done',
    'Dotknij, aby zobaczyć, co można zrobić',
  );
  String get clashChoice => _t(
    'There is too little time to keep both. What should change?',
    'Jest za mało czasu, aby dotrzymać obu. Co zmienić?',
  );
  String get clashOneWay => _t(
    'There is too little time to keep both, and it is too late to go sooner.',
    'Jest za mało czasu, aby dotrzymać obu, a na wcześniejszą porę jest '
        'już za późno.',
  );
  String get leaveClash => _t('Leave both as they are', 'Zostaw obie');
  String target(String place, String clock, {required bool arrive}) => arrive
      ? _t('Be at $place by $clock', 'Dotrzyj do: $place do $clock')
      : _t('Leave $place at $clock', 'Wyrusz z: $place o $clock');
  String noLater(String place, String clock, {required bool arrive}) => arrive
      ? _t(
          'Be at $place no later than $clock',
          'Dotrzyj do: $place nie później niż o $clock',
        )
      : _t(
          'Leave $place no later than $clock',
          'Wyrusz z: $place nie później niż o $clock',
        );
  String noEarlier(String place, String clock, {required bool arrive}) => arrive
      ? _t(
          'Be at $place no earlier than $clock',
          'Dotrzyj do: $place nie wcześniej niż o $clock',
        )
      : _t(
          'Leave $place no earlier than $clock',
          'Wyrusz z: $place nie wcześniej niż o $clock',
        );
  String get saveTrip => _t('Save trip', 'Zapisz podróż');
  String get saveChanges => _t('Save changes', 'Zapisz zmiany');
  String get kept => _t('Saved', 'Zapisano');
  String get tripSaved => _t(
    'Trip saved. The bookmark button on the map has it.',
    'Zapisano podróż. Znajdziesz ją na mapie, pod przyciskiem z zakładką.',
  );
  String get changesSaved => _t('Changes saved', 'Zapisano zmiany');
  String get trips => _t('Trips', 'Podróże');
  String get places => _t('Places', 'Miejsca');
  String via(List<String> stops) =>
      _t('via ${stops.join(', ')}', 'przez: ${stops.join(', ')}');
  String tripMoved(String day) => _t(
    'That day is over: planned for $day',
    'Ten dzień już minął: plan na $day',
  );
  String noTimetableYet(String asked, String shown) => _t(
    'No timetable for $asked yet. This is how it goes on $shown.',
    'Nie ma jeszcze rozkładu na $asked. Tak jedzie się $shown.',
  );
  String get noTripInLink =>
      _t('This link has no trip in it', 'Ten link nie zawiera podróży');
  String get addAllToCalendar =>
      _t('Add all stages to calendar', 'Dodaj wszystkie etapy do kalendarza');
}
