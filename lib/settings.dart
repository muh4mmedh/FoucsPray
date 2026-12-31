import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'places.dart';

enum QuietMode { vibrate, silent, dnd }

/// The user's choices, kept on the phone only.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  final SharedPreferences _prefs;

  Religion? _religion;
  late QuietMode _mode;
  Set<String> _offIds = {};
  List<Place> _customPlaces = [];
  bool _onboarded = false;

  /// Each value is read on its own, so one damaged entry only resets itself.
  static Future<AppSettings> load() async {
    final settings = AppSettings._(await SharedPreferences.getInstance());
    settings._read();
    return settings;
  }

  void _read() {
    final religion = _prefs.get('religion');
    _religion = Religion.values.where((r) => r.name == religion).firstOrNull;

    // iPhone apps cannot change the ringer, so it only offers Do Not Disturb.
    final iPhone = defaultTargetPlatform == TargetPlatform.iOS;
    final mode = _prefs.get('mode');
    _mode =
        QuietMode.values
            .where((m) => m.name == mode && (!iPhone || m == QuietMode.dnd))
            .firstOrNull ??
        (iPhone ? QuietMode.dnd : QuietMode.vibrate);

    final off = _prefs.get('offIds');
    if (off is List) _offIds = off.whereType<String>().toSet();

    final custom = _prefs.get('customPlaces');
    if (custom is String) {
      try {
        final rows = jsonDecode(custom);
        if (rows is List) {
          _customPlaces = [for (final row in rows) ?Place.fromRow(row)];
        }
      } on FormatException {
        _customPlaces = [];
      }
    }

    _onboarded = _prefs.get('onboarded') == true;
  }

  Religion? get religion => _religion;
  set religion(Religion? value) {
    if (value == _religion) return;
    _religion = value;
    value == null
        ? _prefs.remove('religion')
        : _prefs.setString('religion', value.name);
    notifyListeners();
  }

  QuietMode get mode => _mode;
  set mode(QuietMode value) {
    if (value == _mode) return;
    _mode = value;
    _prefs.setString('mode', value.name);
    notifyListeners();
  }

  Set<String> get offIds => Set.unmodifiable(_offIds);
  set offIds(Set<String> value) {
    _offIds = {...value};
    _prefs.setStringList('offIds', _offIds.toList());
    notifyListeners();
  }

  List<Place> get customPlaces => List.unmodifiable(_customPlaces);
  set customPlaces(List<Place> value) {
    _customPlaces = [...value];
    _prefs.setString(
      'customPlaces',
      jsonEncode([for (final place in _customPlaces) place.toRow()]),
    );
    notifyListeners();
  }

  bool get onboarded => _onboarded;
  set onboarded(bool value) {
    if (value == _onboarded) return;
    _onboarded = value;
    _prefs.setBool('onboarded', value);
    notifyListeners();
  }

  void removeCustomPlace(String id) {
    if (_offIds.contains(id)) offIds = offIds.difference({id});
    customPlaces = [
      for (final place in _customPlaces)
        if (place.id != id) place,
    ];
  }

  /// The chosen religion's places plus every place the user added.
  List<Place> visiblePlaces(List<Place> all) => [
    for (final place in all)
      if (place.religion == _religion) place,
    ..._customPlaces,
  ];

  List<Place> activePlaces(List<Place> all) => [
    for (final place in visiblePlaces(all))
      if (!_offIds.contains(place.id)) place,
  ];
}
