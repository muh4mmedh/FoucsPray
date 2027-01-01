import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

enum Religion {
  islam('muslim', 'Islam', 'mosques', 'Mosque', Icons.mosque_rounded),
  christianity(
    'christian',
    'Christianity',
    'churches',
    'Church',
    Icons.church_rounded,
  ),
  buddhism(
    'buddhist',
    'Buddhism',
    'Buddhist temples',
    'Buddhist temple',
    Icons.temple_buddhist_rounded,
  ),
  hinduism(
    'hindu',
    'Hinduism',
    'Hindu temples',
    'Hindu temple',
    Icons.temple_hindu_rounded,
  );

  const Religion(
    this.osmTag,
    this.label,
    this.placesLabel,
    this.singular,
    this.icon,
  );

  final String osmTag;
  final String label;
  final String placesLabel;
  final String singular;
  final IconData icon;

  /// As it reads inside a sentence: "Nearest mosque".
  String get noun =>
      this == islam || this == christianity ? singular.toLowerCase() : singular;

  /// As a heading: "Mosques".
  String get title => placesLabel[0].toUpperCase() + placesLabel.substring(1);
}

class Place {
  const Place({
    required this.id,
    required this.religion,
    required this.name,
    required this.lat,
    required this.lng,
    required this.radius,
  });

  final String id;
  final Religion religion;
  final String name;
  final double lat;
  final double lng;
  final int radius;

  Place withRadius(int radius) => Place(
    id: id,
    religion: religion,
    name: name,
    lat: lat,
    lng: lng,
    radius: radius,
  );

  bool get isCustom => id.startsWith('c');
  String get title => name.isEmpty ? religion.singular : name;

  /// The same row layout the bundled asset uses.
  List<Object> toRow() => [id, religion.osmTag, name, lat, lng, radius];

  /// Null when the row is damaged or names an unknown religion.
  static Place? fromRow(Object? row) {
    if (row case [
      final String id,
      final String tag,
      final String name,
      final num lat,
      final num lng,
      final num radius,
    ]) {
      for (final religion in Religion.values) {
        if (religion.osmTag == tag) {
          return Place(
            id: id,
            religion: religion,
            name: name,
            lat: lat.toDouble(),
            lng: lng.toDouble(),
            radius: radius.toInt(),
          );
        }
      }
    }
    return null;
  }
}

/// Reads the asset written by tool/fetch_places.py. Damaged rows are skipped.
List<Place> parsePlaces(String json) {
  final rows = (jsonDecode(json) as Map<String, dynamic>)['places'] as List;
  return [for (final row in rows) ?Place.fromRow(row)];
}

/// Great circle distance in metres.
double distanceM(double lat1, double lng1, double lat2, double lng2) {
  const rad = pi / 180;
  final a =
      pow(sin((lat2 - lat1) * rad / 2), 2) +
      cos(lat1 * rad) * cos(lat2 * rad) * pow(sin((lng2 - lng1) * rad / 2), 2);
  return 2 * 6371000 * asin(min(1, sqrt(a)));
}

/// The `count` places closest to a position, closest first.
List<Place> nearest(
  List<Place> places,
  double lat,
  double lng, {
  int count = 1,
}) {
  final measured = [
    for (final p in places) (distanceM(lat, lng, p.lat, p.lng), p),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final (_, place) in measured.take(count)) place];
}

/// "480 m", "1.2 km", "14 km".
String distanceText(double m) {
  final tens = max(10, (m / 10).round() * 10);
  if (tens < 1000) return '$tens m';
  final km = (m / 100).round() / 10;
  return km < 10 ? '${km.toStringAsFixed(1)} km' : '${(m / 1000).round()} km';
}
