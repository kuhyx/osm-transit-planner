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
  String get addAllToCalendar =>
      _t('Add all stages to calendar', 'Dodaj wszystkie etapy do kalendarza');
  String get noCalendarForAll => _t(
    'Update the Calendar app to add all at once, or add the stages one by one.',
    'Zaktualizuj aplikację Calendar, aby dodać wszystko naraz, albo dodaj '
        'etapy pojedynczo.',
  );
}
