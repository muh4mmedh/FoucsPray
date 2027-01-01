import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silent_pray/places.dart';
import 'package:silent_pray/settings.dart';

Place _place(
  String id, {
  Religion religion = Religion.islam,
  double lat = 0,
  int radius = 100,
}) => Place(
  id: id,
  religion: religion,
  name: id,
  lat: lat,
  lng: 0,
  radius: radius,
);

Future<AppSettings> _settings([Map<String, Object> saved = const {}]) {
  SharedPreferences.setMockInitialValues(saved);
  return AppSettings.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('distance is in metres', () {
    expect(distanceM(0, 0, 1, 0), closeTo(111195, 100));
    expect(distanceM(6.93, 79.85, 6.93, 79.85), 0);
  });

  test('nearest sorts by distance and stops at the count', () {
    final places = [
      _place('far', lat: 0.3),
      _place('near', lat: 0.1),
      _place('middle', lat: -0.2),
    ];
    expect(nearest(places, 0, 0).map((p) => p.id), ['near']);
    expect(nearest(places, 0, 0, count: 20).map((p) => p.id), [
      'near',
      'middle',
      'far',
    ]);
    expect(nearest(const [], 0, 0), isEmpty);
  });

  test('distances read the way people say them', () {
    expect(distanceText(0), '10 m');
    expect(distanceText(4), '10 m');
    expect(distanceText(484), '480 m');
    expect(distanceText(994), '990 m');
    expect(distanceText(996), '1.0 km');
    expect(distanceText(1240), '1.2 km');
    expect(distanceText(9940), '9.9 km');
    expect(distanceText(9960), '10 km');
    expect(distanceText(115400), '115 km');
  });

  test('a religion has words for headings', () {
    expect(Religion.islam.noun, 'mosque');
    expect(Religion.christianity.noun, 'church');
    expect(Religion.buddhism.noun, 'Buddhist temple');
    expect(Religion.islam.title, 'Mosques');
    expect(Religion.hinduism.title, 'Hindu temples');
  });

  final all = [
    _place('m'),
    _place('x', religion: Religion.christianity, radius: 130),
    _place('h', religion: Religion.hinduism),
  ];

  test('other religions are quieted only when asked', () async {
    final settings = await _settings();
    settings.religion = Religion.islam;
    expect(settings.activePlaces(all).map((p) => p.id), ['m']);
    settings.alsoQuiet = {Religion.christianity, Religion.islam};
    expect(settings.alsoQuiet, {Religion.christianity});
    expect(settings.visiblePlaces(all).map((p) => p.id), ['m', 'x']);
    expect((await AppSettings.load()).alsoQuiet, {Religion.christianity});
    settings.religion = Religion.christianity;
    expect(settings.alsoQuiet, isEmpty);
    expect((await AppSettings.load()).alsoQuiet, isEmpty);
  });

  test('a circle size is kept per place and reaches the places', () async {
    final settings = await _settings();
    settings
      ..religion = Religion.islam
      ..setRadius(all[0], 250);
    expect(settings.radiusOf(all[0]), 250);
    expect(settings.activePlaces(all).single.radius, 250);
    expect((await AppSettings.load()).radiusOf(all[0]), 250);

    settings.setRadius(all[0], 100);
    expect(settings.radii, isEmpty);

    // Its own size is not on the slider's steps: the nearest step means it.
    settings.setRadius(all[1], 200);
    settings.setRadius(all[1], 125);
    expect(settings.radii, isEmpty);
    expect(settings.radiusOf(all[1]), 130);

    settings.setRadius(all[0], 10);
    expect(settings.radiusOf(all[0]), 50);
    settings.setRadius(all[0], 900);
    expect(settings.radiusOf(all[0]), 400);
  });

  test('iPhone circles are never under 100 m', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final settings = await _settings({'radii': '{"m":50}'});
    expect(settings.minRadius, 100);
    expect(settings.radiusOf(all[0]), 100);
    settings.setRadius(all[1], 50);
    expect(settings.radiusOf(all[1]), 100);
    debugDefaultTargetPlatformOverride = null;
  });

  test('removing an added place forgets its size', () async {
    final settings = await _settings();
    final own = _place('c1');
    settings
      ..customPlaces = [own]
      ..setRadius(own, 300)
      ..removeCustomPlace('c1');
    expect(settings.radii, isEmpty);
  });

  test('damaged new data resets only itself', () async {
    for (final radii in <Object>['{not json', '[1]', 7]) {
      final settings = await _settings({
        'religion': 'islam',
        'radii': radii,
        'alsoQuiet': 'christianity',
        'offIds': ['m'],
      });
      expect(settings.radii, isEmpty);
      expect(settings.alsoQuiet, isEmpty);
      expect(settings.religion, Religion.islam);
      expect(settings.offIds, {'m'});
    }
    final mixed = await _settings({
      'religion': 'islam',
      'radii': '{"a":200,"b":"x","c":5,"d":9000}',
      'alsoQuiet': ['jain', 'islam', 'hinduism'],
    });
    expect(mixed.radii, {'a': 200});
    expect(mixed.alsoQuiet, {Religion.hinduism});
  });

  test(
    'other religions only remind, unless switched on or turned off',
    () async {
      final settings = await _settings();
      settings
        ..religion = Religion.islam
        ..customPlaces = [_place('c1', religion: Religion.christianity)];
      expect(settings.remindOthers, isTrue);
      expect(settings.reminderPlaces(all).map((p) => p.id), ['x', 'h']);
      settings
        ..alsoQuiet = {Religion.christianity}
        ..offIds = {'h'};
      expect(settings.reminderPlaces(all), isEmpty);
      settings
        ..alsoQuiet = {}
        ..offIds = {}
        ..setRadius(all[1], 300);
      expect(settings.reminderPlaces(all).first.radius, 300);
      settings.remindOthers = false;
      expect(settings.reminderPlaces(all), isEmpty);
      expect((await AppSettings.load()).remindOthers, isFalse);
      expect((await _settings({'remindOthers': 'no'})).remindOthers, isTrue);
    },
  );

  test('settings written by 0.1.x still load', () async {
    final settings = await _settings({
      'religion': 'islam',
      'mode': 'silent',
      'offIds': ['n1'],
      'customPlaces': '[["c1","muslim","Mine",6.9,79.9,100]]',
      'onboarded': true,
    });
    expect(settings.mode, QuietMode.silent);
    expect(settings.offIds, {'n1'});
    expect(settings.customPlaces.single.name, 'Mine');
    expect(settings.onboarded, isTrue);
    expect(settings.alsoQuiet, isEmpty);
    expect(settings.radii, isEmpty);
    expect(settings.remindOthers, isTrue);
  });
}
