import 'package:flutter/services.dart';

import 'places.dart';
import 'settings.dart';

class QuietStatus {
  const QuietStatus({
    this.watching = 0,
    this.insideName,
    this.quieted = false,
    this.remind = false,
    this.lat,
    this.lng,
  });

  factory QuietStatus.fromMap(Map<Object?, Object?> map) => QuietStatus(
    watching: (map['watching'] as num?)?.toInt() ?? 0,
    insideName: map['insideName'] as String?,
    quieted: map['quieted'] == true,
    remind: map['remind'] == true,
    lat: (map['lat'] as num?)?.toDouble(),
    lng: (map['lng'] as num?)?.toDouble(),
  );

  final int watching;
  final String? insideName;
  final bool quieted;

  /// Inside another religion's place with the sound on.
  final bool remind;
  final double? lat;
  final double? lng;
}

/// code is location_permission, location_off or watch_failed.
class QuietException implements Exception {
  const QuietException(this.code);

  final String code;

  @override
  String toString() => 'QuietException($code)';
}

/// The native side that watches places and changes the sound. Every method
/// returns null or false where that side is not there.
class Quiet {
  const Quiet();

  static const channel = MethodChannel('silent_pray/quiet');

  Future<QuietStatus?> configure(
    QuietMode mode,
    List<Place> places, {
    List<Place> reminders = const [],
  }) => _status('configure', {
    'mode': mode.name,
    'places': [
      for (final place in places) _place(place, place.title, false),
      // The phone writes "You are at <name>".
      for (final place in reminders)
        _place(
          place,
          place.name.isEmpty ? 'a ${place.religion.noun}' : place.name,
          true,
        ),
    ],
  });

  Map<String, Object> _place(Place place, String name, bool remind) => {
    'id': place.id,
    'name': name,
    'lat': place.lat,
    'lng': place.lng,
    'radius': place.radius,
    'remind': remind,
  };

  Future<QuietStatus?> status() => _status('status');

  Future<QuietStatus?> restore() => _status('restore');

  /// Android: go quiet at the reminder place the phone is in.
  Future<QuietStatus?> quietNow() => _status('quietNow');

  /// Android: asks to turn on location, with Google's Location Accuracy.
  Future<bool> turnOnLocation() => _bool('turnOnLocation');

  Future<bool> openShortcuts() => _bool('openShortcuts');

  Future<bool> runShortcut() => _bool('runShortcut');

  Future<QuietStatus?> _status(String method, [Object? arguments]) async {
    final map = await _invoke<Map<Object?, Object?>>(method, arguments);
    return map == null ? null : QuietStatus.fromMap(map);
  }

  Future<bool> _bool(String method) async {
    try {
      return await _invoke<bool>(method) ?? false;
    } on QuietException {
      return false;
    }
  }

  Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (error) {
      throw QuietException(error.code);
    }
  }
}
