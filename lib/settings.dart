import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'places.dart';

enum QuietMode { vibrate, silent, dnd }

/// The circle size slider, in metres.
const maxRadius = 400;
const radiusStep = 25;

/// The user's choices, kept on the phone only.
class AppSettings extends ChangeNotifier {
  AppSettings._(this._prefs);

  final SharedPreferences _prefs;

  Religion? _religion;
  late QuietMode _mode;
  Set<String> _offIds = {};
  List<Place> _customPlaces = [];
  bool _onboarded = false;
  Set<Religion> _alsoQuiet = {};
  bool _remindOthers = true;
  Map<String, int> _radii = {};

  /// iOS does not watch smaller circles reliably.
  int get minRadius => defaultTargetPlatform == TargetPlatform.iOS ? 100 : 50;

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

    // On unless switched off, also for people updating.
    _remindOthers = _prefs.get('remindOthers') != false;

    final also = _prefs.get('alsoQuiet');
    if (also is List) {
      _alsoQuiet = {
        for (final r in Religion.values)
          if (r != _religion && also.contains(r.name)) r,
      };
    }

    final radii = _prefs.get('radii');
    if (radii is String) {
      try {
        final map = jsonDecode(radii);
        if (map is Map<String, dynamic>) {
          _radii = {
            for (final MapEntry(:key, :value) in map.entries)
              if (value is int && value >= 50 && value <= maxRadius) key: value,
          };
        }
      } on FormatException {
        _radii = {};
      }
    }
  }

  Religion? get religion => _religion;
  set religion(Religion? value) {
    if (value == _religion) return;
    _religion = value;
    value == null
        ? _prefs.remove('religion')
        : _prefs.setString('religion', value.name);
    if (_alsoQuiet.contains(value)) _saveAlsoQuiet(_alsoQuiet);
    notifyListeners();
  }

  /// Other religions whose places are quiet too. Never the main one.
  Set<Religion> get alsoQuiet => Set.unmodifiable(_alsoQuiet);
  set alsoQuiet(Set<Religion> value) {
    _saveAlsoQuiet(value);
    notifyListeners();
  }

  void _saveAlsoQuiet(Set<Religion> value) {
    _alsoQuiet = {...value}..remove(_religion);
    _prefs.setStringList('alsoQuiet', [for (final r in _alsoQuiet) r.name]);
  }

  /// Whether arriving at another religion's place sends a reminder.
  bool get remindOthers => _remindOthers;
  set remindOthers(bool value) {
    if (value == _remindOthers) return;
    _remindOthers = value;
    _prefs.setBool('remindOthers', value);
    notifyListeners();
  }

  /// Circle sizes the user changed, by place id.
  Map<String, int> get radii => Map.unmodifiable(_radii);

  /// The size used for `place`, which carries its own size.
  int radiusOf(Place place) {
    final chosen = _radii[place.id];
    return chosen == null ? place.radius : max(chosen, minRadius);
  }

  void setRadius(Place place, int metres) {
    final value = metres.clamp(minRadius, maxRadius);
    // A place's own size need not be on a step, so the step next to it counts.
    if ((value - place.radius).abs() <= radiusStep ~/ 2) {
      _radii.remove(place.id);
    } else {
      _radii[place.id] = value;
    }
    _saveRadii();
  }

  void _saveRadii() {
    _prefs.setString('radii', jsonEncode(_radii));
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
    if (_radii.remove(id) != null) _saveRadii();
    customPlaces = [
      for (final place in _customPlaces)
        if (place.id != id) place,
    ];
  }

  /// The places of the chosen religions plus every place the user added, each
  /// with its chosen circle size.
  List<Place> visiblePlaces(List<Place> all) => [
    for (final place in all.followedBy(_customPlaces))
      if (place.isCustom ||
          place.religion == _religion ||
          _alsoQuiet.contains(place.religion))
        _radii.containsKey(place.id)
            ? place.withRadius(radiusOf(place))
            : place,
  ];

  /// Other religions' places that only remind: not on the map, never quiet by
  /// themselves.
  List<Place> reminderPlaces(List<Place> all) => [
    if (_remindOthers)
      for (final place in all)
        if (place.religion != _religion &&
            !_alsoQuiet.contains(place.religion) &&
            !_offIds.contains(place.id))
          _radii.containsKey(place.id)
              ? place.withRadius(radiusOf(place))
              : place,
  ];

  List<Place> activePlaces(List<Place> all) => [
    for (final place in visiblePlaces(all))
      if (!_offIds.contains(place.id)) place,
  ];
}
