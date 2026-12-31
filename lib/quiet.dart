import 'package:flutter/services.dart';

import 'places.dart';
import 'settings.dart';

class QuietStatus {
  const QuietStatus({
    this.watching = 0,
    this.insideName,
    this.quieted = false,
    this.lat,
    this.lng,
  });

  factory QuietStatus.fromMap(Map<Object?, Object?> map) => QuietStatus(
    watching: (map['watching'] as num?)?.toInt() ?? 0,
    insideName: map['insideName'] as String?,
    quieted: map['quieted'] == true,
    lat: (map['lat'] as num?)?.toDouble(),
    lng: (map['lng'] as num?)?.toDouble(),
  );

  final int watching;
  final String? insideName;
  final bool quieted;
  final double? lat;
  final double? lng;
}

/// code is location_permission, location_off, location_accuracy (Android) or
/// watch_failed.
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

  Future<QuietStatus?> configure(QuietMode mode, List<Place> places) =>
      _status('configure', {
        'mode': mode.name,
        'places': [
          for (final place in places)
            {
              'id': place.id,
              'name': place.title,
              'lat': place.lat,
              'lng': place.lng,
              'radius': place.radius,
            },
        ],
      });

  Future<QuietStatus?> status() => _status('status');

  Future<QuietStatus?> restore() => _status('restore');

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
