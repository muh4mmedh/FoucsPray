import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:silent_pray/map_layers.dart';
import 'package:silent_pray/places.dart';

const _mosque = Place(
  id: 'n1',
  religion: Religion.islam,
  name: 'Grand Mosque',
  lat: 6.94,
  lng: 79.86,
  radius: 100,
);
const _church = Place(
  id: 'w2',
  religion: Religion.christianity,
  name: '',
  lat: 6.95,
  lng: 79.87,
  radius: 200,
);

void main() {
  test('a border is its real size on the map', () {
    // 100 m at latitude 6.94 and zoom 15 is about 42 pixels.
    expect(borderQ(100, 6.94) * pow(2, 15), closeTo(42.2, 0.2));
    expect(borderQ(200, 6.94), closeTo(2 * borderQ(100, 6.94), 1e-12));
  });

  test('features carry what the layers read', () {
    final features =
        placesGeoJson([_mosque, _church], {'w2'})['features'] as List;
    final first = (features[0] as Map)['properties'] as Map;
    expect(first, {
      'id': 'n1',
      'name': 'Grand Mosque',
      'off': false,
      'pin': 'pin-muslim',
      'q': borderQ(100, 6.94),
    });
    final second = (features[1] as Map)['properties'] as Map;
    expect(second['off'], isTrue);
    expect(second['pin'], 'pin-christian');
    expect(second['name'], '');
  });

  test('the first view shows both, never too close or too far', () {
    final near = frame(6.94, 79.86, 6.9401, 79.86, 390, 500);
    expect(near.zoom, 15.5);
    expect(near.lat, closeTo(6.94005, 1e-9));
    expect(frame(6.94, 79.86, 7.9, 80.9, 390, 500).zoom, 11);
    // 0.01 degrees of longitude across 300 pixels.
    expect(
      frame(0, 0, 0, 0.01, 300, 500).zoom,
      closeTo(log(300 / (0.01 / 360 * 512)) / ln2, 1e-9),
    );
  });
}
