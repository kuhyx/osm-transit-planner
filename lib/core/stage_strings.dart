part of 'strings.dart';

/// The texts about trips in stages.
extension StageStrings on S {
  String stageTo(TravelMode m, String place) => '${mode(m)}: $place';

  String get addStage => _t('Stage', 'Etap');
  String get nextStop => _t('Next', 'Dalej');
  String get stages => _t('Stages', 'Etapy');
  String get stopOnTheWay => _t('Stop', 'Przystanek');
  String get removeStage => _t('Remove', 'Usuń');
  String get more => _t('More', 'Więcej');
  String get anyTime => _t('Anytime', 'Dowolnie');
  String get noStay => duration(Duration.zero);
  String stay(Duration d) => duration(d);
  String spare(Duration d) =>
      _t('Spare: ${duration(d)}', 'Zapas: ${duration(d)}');
  String tooLate(Duration d) =>
      _t('Late: ${duration(d)}', 'Spóźnienie: ${duration(d)}');
  String heldUp(Duration d) =>
      _t('Delayed: ${duration(d)}', 'Opóźnienie: ${duration(d)}');
  String get clash => _t('Clash', 'Konflikt');
  String get leaveClash => _t('Keep', 'Zostaw');
  String target(String place, String clock) => '$place · $clock';
  String noLater(String place, String clock) => '$place ≤ $clock';
  String noEarlier(String place, String clock) => '$place ≥ $clock';
  String get saveTrip => _t('Save', 'Zapisz');
  String get saveChanges => _t('Update', 'Aktualizuj');
  String get kept => _t('Saved', 'Zapisano');
  String get tripSaved => _t('Saved', 'Zapisano');
  String get changesSaved => _t('Saved', 'Zapisano');
  String get trips => _t('Trips', 'Podróże');
  String get places => _t('Places', 'Miejsca');
  String via(List<String> stops) =>
      _t('via ${stops.join(', ')}', 'przez: ${stops.join(', ')}');
  String tripMoved(String day) => _t('Moved: $day', 'Przeniesiono: $day');
  String noTimetableYet(String asked, String shown) => '$asked → $shown';
  String get noTripInLink => _t('Link ✗', 'Link ✗');
  String get addAllToCalendar => _t('Calendar', 'Kalendarz');
}
