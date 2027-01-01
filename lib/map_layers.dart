import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';

import 'places.dart';

const _source = 'places';
const _focusSource = 'focus';
const _borders = 'borders';
const _focusBorder = 'focus-border';
const clusterLayer = 'clusters';
const _counts = 'cluster-counts';
const pinLayer = 'pins';

const _pinSize = 32.0;

/// A circle's radius in pixels at zoom z is this times 2 to the power z.
double borderQ(num metres, double lat) =>
    metres / (78271.517 * cos(lat * pi / 180));

/// The camera that shows both points in a view of the given size.
({double lat, double lng, double zoom}) frame(
  double lat1,
  double lng1,
  double lat2,
  double lng2,
  double width,
  double height,
) {
  double y(double lat) {
    final s = sin(lat * pi / 180);
    return 0.5 - log((1 + s) / (1 - s)) / (4 * pi);
  }

  // The world is 512 pixels wide at zoom 0.
  final dx = (lng1 - lng2).abs() / 360 * 512;
  final dy = (y(lat1) - y(lat2)).abs() * 512;
  final scale = min(width / dx, height / dy);
  return (
    lat: (lat1 + lat2) / 2,
    lng: (lng1 + lng2) / 2,
    zoom: (log(scale) / ln2).clamp(11, 15.5).toDouble(),
  );
}

Map<String, dynamic> placesGeoJson(List<Place> places, Set<String> off) => {
  'type': 'FeatureCollection',
  'features': [for (final place in places) _feature(place, off)],
};

Map<String, dynamic> _feature(Place place, Set<String> off) => {
  'type': 'Feature',
  'id': place.id,
  'properties': {
    'id': place.id,
    'name': place.name,
    'off': off.contains(place.id),
    'pin': 'pin-${place.religion.osmTag}',
    'q': borderQ(place.radius, place.lat),
  },
  'geometry': {
    'type': 'Point',
    'coordinates': [place.lng, place.lat],
  },
};

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

const _radius = [
  'interpolate',
  ['exponential', 2],
  ['zoom'],
  10,
  [
    '*',
    ['get', 'q'],
    1024,
  ],
  20,
  [
    '*',
    ['get', 'q'],
    1048576,
  ],
];

CircleLayerProperties _border(ColorScheme colors, double width, double fill) =>
    CircleLayerProperties(
      circleRadius: _radius,
      circlePitchAlignment: 'map',
      circleColor: _hex(colors.primary),
      circleOpacity: [
        'case',
        ['get', 'off'],
        0,
        fill,
      ],
      circleStrokeWidth: width,
      circleStrokeColor: [
        'case',
        ['get', 'off'],
        _hex(colors.onSurfaceVariant),
        _hex(colors.primary),
      ],
    );

/// One picture per religion: the main one filled, the others outlined.
Future<void> addPinImages(
  MapLibreMapController map,
  Religion main,
  ColorScheme colors,
  double pixelRatio,
) async {
  for (final religion in Religion.values) {
    final filled = religion == main;
    final bytes = await renderPin(
      religion.icon,
      fill: filled ? colors.primary : colors.surfaceContainer,
      mark: filled ? colors.onPrimary : colors.primary,
      ring: filled ? colors.onPrimary : colors.primary,
      pixelRatio: pixelRatio,
    );
    await map.addImage('pin-${religion.osmTag}', bytes, false, pixelRatio);
  }
}

/// The sources and layers, borders underneath the pins.
Future<void> addPlaceLayers(
  MapLibreMapController map,
  ColorScheme colors,
  Map<String, dynamic> data,
) async {
  await map.addSource(
    _source,
    GeojsonSourceProperties(
      data: data,
      cluster: true,
      clusterRadius: 52,
      clusterMaxZoom: 13,
    ),
  );
  await map.addSource(
    _focusSource,
    GeojsonSourceProperties(data: placesGeoJson(const [], const {})),
  );
  await map.addCircleLayer(
    _source,
    _borders,
    _border(colors, 1.75, 0.1),
    minzoom: 13.5,
    filter: _bordersFilter(null),
    enableInteraction: false,
  );
  await map.addCircleLayer(
    _focusSource,
    _focusBorder,
    _border(colors, 3, 0.2),
    minzoom: 13.5,
    enableInteraction: false,
  );
  await map.addCircleLayer(
    _source,
    clusterLayer,
    CircleLayerProperties(
      circleColor: _hex(colors.primary),
      circleRadius: [
        'step',
        ['get', 'point_count'],
        18,
        50,
        22,
        500,
        27,
      ],
      circleStrokeWidth: 3,
      circleStrokeColor: _hex(colors.onPrimary),
    ),
    filter: ['has', 'point_count'],
  );
  await map.addSymbolLayer(
    _source,
    _counts,
    SymbolLayerProperties(
      textField: ['get', 'point_count_abbreviated'],
      // The OpenFreeMap styles only serve Noto Sans.
      textFont: ['Noto Sans Bold'],
      textSize: 14,
      textColor: _hex(colors.onPrimary),
      textAllowOverlap: true,
      textIgnorePlacement: true,
    ),
    filter: ['has', 'point_count'],
    enableInteraction: false,
  );
  await map.addSymbolLayer(
    _source,
    pinLayer,
    SymbolLayerProperties(
      iconImage: ['get', 'pin'],
      iconAllowOverlap: true,
      iconIgnorePlacement: true,
      iconOpacity: [
        'case',
        ['get', 'off'],
        0.45,
        1,
      ],
      textField: [
        'step',
        ['zoom'],
        '',
        14,
        ['get', 'name'],
      ],
      textFont: ['Noto Sans Bold'],
      textSize: 13,
      textAnchor: 'top',
      textOffset: [0, 1.4],
      textMaxWidth: 9,
      textOptional: true,
      textColor: _hex(colors.onSurface),
      textHaloColor: _hex(colors.surfaceContainer),
      textHaloWidth: 1.6,
    ),
    filter: [
      '!',
      ['has', 'point_count'],
    ],
  );
}

List<Object> _bordersFilter(String? focus) => [
  'all',
  [
    '!',
    ['has', 'point_count'],
  ],
  [
    '!=',
    ['get', 'id'],
    focus ?? '',
  ],
];

Future<void> setPlaces(MapLibreMapController map, Map<String, dynamic> data) =>
    map.setGeoJsonSource(_source, data);

/// Draws one place's border heavier, and takes its thin one away.
Future<void> setFocus(
  MapLibreMapController map,
  Place? place,
  Set<String> off,
) async {
  await map.setGeoJsonSource(_focusSource, placesGeoJson([?place], off));
  await map.setLayerFilter(_borders, _bordersFilter(place?.id));
}

/// A round pin with the religion's icon, as a PNG the map can draw.
Future<Uint8List> renderPin(
  IconData icon, {
  required Color fill,
  required Color mark,
  required double pixelRatio,
  Color? ring,
}) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  const centre = Offset(_pinSize / 2, _pinSize / 2);
  canvas.drawCircle(centre, _pinSize / 2, Paint()..color = ring ?? mark);
  canvas.drawCircle(centre, _pinSize / 2 - 2, Paint()..color = fill);

  final glyph = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: 19,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: mark,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  glyph.paint(canvas, centre - Offset(glyph.width / 2, glyph.height / 2));
  glyph.dispose();

  final picture = recorder.endRecording();
  final pixels = (_pinSize * pixelRatio).round();
  final image = await picture.toImage(pixels, pixels);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}
