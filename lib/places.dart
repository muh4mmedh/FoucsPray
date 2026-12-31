import 'dart:convert';

import 'package:material_ui/material_ui.dart';

enum Religion {
  islam('muslim', 'Islam', 'mosques', 'Mosque', Icons.mosque),
  christianity('christian', 'Christianity', 'churches', 'Church', Icons.church),
  buddhism(
    'buddhist',
    'Buddhism',
    'Buddhist temples',
    'Buddhist temple',
    Icons.temple_buddhist,
  ),
  hinduism(
    'hindu',
    'Hinduism',
    'Hindu temples',
    'Hindu temple',
    Icons.temple_hindu,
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
