import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silent_pray/main.dart';
import 'package:silent_pray/map_layers.dart';
import 'package:silent_pray/places.dart';
import 'package:silent_pray/quiet.dart';
import 'package:silent_pray/screens/iphone_setup_screen.dart';
import 'package:silent_pray/screens/map_screen.dart';
import 'package:silent_pray/screens/panel.dart';
import 'package:silent_pray/screens/permission_screen.dart';
import 'package:silent_pray/screens/religion_screen.dart';
import 'package:silent_pray/settings.dart';
import 'package:silent_pray/theme.dart';

const _json = '''
{"country":"LK","generated":"2026-12-31","places":[
  ["n1","muslim","Grand Mosque",6.93,79.85,120],
  ["w2","buddhist","",7.29,80.63,400],
  ["n3","muslim","",6.0,80.0,100],
  ["n4","jain","Unknown",6.0,80.0,100],
  ["broken"]
]}''';

const _custom = Place(
  id: 'c1',
  religion: Religion.christianity,
  name: 'Chapel',
  lat: 6.9,
  lng: 79.9,
  radius: 100,
);

Future<AppSettings> _settings([Map<String, Object> saved = const {}]) {
  SharedPreferences.setMockInitialValues(saved);
  return AppSettings.load();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parses rows and skips damaged or unknown ones', () {
    final places = parsePlaces(_json);
    expect(places.map((p) => p.id), ['n1', 'w2', 'n3']);
    expect(places.first.religion, Religion.islam);
    expect(places.first.radius, 120);
    expect(places.first.isCustom, isFalse);
  });

  test('the bundled asset parses in full', () {
    final text = File('assets/places_lk.json').readAsStringSync();
    final rows = (jsonDecode(text) as Map)['places'] as List;
    expect(parsePlaces(text), hasLength(rows.length));
  });

  test('a place without a name is titled by its kind', () {
    final places = parsePlaces(_json);
    expect(places[0].title, 'Grand Mosque');
    expect(places[1].title, 'Buddhist temple');
    expect(places[2].title, 'Mosque');
  });

  test('visible and active places follow religion, off and custom', () async {
    final all = parsePlaces(_json);
    final settings = await _settings();
    settings.religion = Religion.islam;
    settings.customPlaces = [_custom];
    settings.offIds = {'n1'};
    expect(settings.visiblePlaces(all).map((p) => p.id), ['n1', 'n3', 'c1']);
    expect(settings.activePlaces(all).map((p) => p.id), ['n3', 'c1']);
  });

  test('settings survive a reload', () async {
    final settings = await _settings();
    settings
      ..religion = Religion.hinduism
      ..mode = QuietMode.silent
      ..offIds = {'n1'}
      ..customPlaces = [_custom]
      ..onboarded = true;

    final again = await AppSettings.load();
    expect(again.religion, Religion.hinduism);
    expect(again.mode, QuietMode.silent);
    expect(again.offIds, {'n1'});
    expect(again.customPlaces.single.toRow(), _custom.toRow());
    expect(again.onboarded, isTrue);

    again.removeCustomPlace('c1');
    expect((await AppSettings.load()).customPlaces, isEmpty);
  });

  test('damaged saved data falls back to defaults', () async {
    final settings = await _settings({
      'religion': 7,
      'mode': 'loud',
      'offIds': 'n1',
      'customPlaces': '{not json',
      'onboarded': 'yes',
    });
    expect(settings.religion, isNull);
    expect(settings.mode, QuietMode.vibrate);
    expect(settings.offIds, isEmpty);
    expect(settings.customPlaces, isEmpty);
    expect(settings.onboarded, isFalse);
  });

  group('channel', () {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    tearDown(() => messenger.setMockMethodCallHandler(Quiet.channel, null));

    test('configure sends the agreed argument shape', () async {
      MethodCall? sent;
      messenger.setMockMethodCallHandler(Quiet.channel, (call) async {
        sent = call;
        return {
          'watching': 1,
          'insideName': null,
          'quieted': false,
          'lat': 6.9,
          'lng': 79.8,
        };
      });

      final status = await const Quiet().configure(
        QuietMode.dnd,
        [parsePlaces(_json)[1]],
        reminders: [parsePlaces(_json)[1]],
      );

      expect(sent!.method, 'configure');
      expect(sent!.arguments, {
        'mode': 'dnd',
        'places': [
          {
            'id': 'w2',
            'name': 'Buddhist temple',
            'lat': 7.29,
            'lng': 80.63,
            'radius': 400,
            'remind': false,
          },
          {
            'id': 'w2',
            'name': 'a Buddhist temple',
            'lat': 7.29,
            'lng': 80.63,
            'radius': 400,
            'remind': true,
          },
        ],
      });
      expect(status!.watching, 1);
      expect(status.lng, 79.8);
    });

    test('a native error keeps its code', () async {
      messenger.setMockMethodCallHandler(Quiet.channel, (call) async {
        throw PlatformException(code: 'location_off');
      });
      await expectLater(
        const Quiet().status(),
        throwsA(
          isA<QuietException>().having((e) => e.code, 'code', 'location_off'),
        ),
      );
    });

    test('a missing native side is not an error', () async {
      expect(await const Quiet().configure(QuietMode.vibrate, []), isNull);
      expect(await const Quiet().runShortcut(), isFalse);
    });
  });

  void smallPhone(WidgetTester tester) {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
  }

  testWidgets('religion screen fits a small phone with large text', (
    tester,
  ) async {
    smallPhone(tester);
    final settings = await _settings();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: ReligionScreen(settings: settings),
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(find.text('Hinduism'), 100);
    await tester.ensureVisible(find.text('Hinduism'));
    await tester.pump();
    await tester.tap(find.text('Hinduism'));
    await tester.pump();
    await tester.tap(find.text('Continue'));
    expect(settings.religion, Religion.hinduism);
    expect(tester.takeException(), isNull);
  });

  testWidgets('map screen builds and reports what the phone says', (
    tester,
  ) async {
    smallPhone(tester);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      Quiet.channel,
      (call) async => {
        'watching': 99,
        'quieted': false,
        'lat': 6.931,
        'lng': 79.851,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(Quiet.channel, null));
    final settings = await _settings({'religion': 'islam', 'onboarded': true});
    await tester.pumpWidget(SilentPrayApp(settings: settings));
    // The places load on a real isolate, so give it real time between frames.
    for (
      var i = 0;
      i < 20 && find.text('Ready to go quiet').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Settings'), findsOneWidget);
    expect(find.text('Ready to go quiet'), findsOneWidget);
    expect(find.text('Nearest mosque'), findsOneWidget);

    await tester.ensureVisible(find.text('More nearby'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('More nearby'));
    await tester.pumpAndSettle();
    expect(find.text('Mosques near you'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Mosques near you'), findsNothing);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Remind me to go quiet'), 100);
    await tester.ensureVisible(find.text('Remind me to go quiet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remind me to go quiet'));
    expect(settings.remindOthers, isFalse);
    await tester.scrollUntilVisible(find.text('Churches'), 100);
    await tester.ensureVisible(find.text('Churches'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Churches'));
    await tester.pumpAndSettle();
    expect(settings.alsoQuiet, {Religion.christianity});
    await tester.scrollUntilVisible(find.text('When you arrive'), 200);
    await tester.scrollUntilVisible(
      find.textContaining('OpenStreetMap contributors'),
      200,
    );
    expect(tester.takeException(), isNull);
    // Linux has no map view, so the screen is tested without the native one.
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the card follows the phone while the app is open', (
    tester,
  ) async {
    // A cached asset from an earlier test never finishes loading here.
    rootBundle.clear();
    var inside = true;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      Quiet.channel,
      (call) async => {
        'watching': 99,
        'quieted': false,
        'insideName': inside ? 'Grand Mosque' : null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(Quiet.channel, null));
    final settings = await _settings({'religion': 'islam', 'onboarded': true});
    await tester.pumpWidget(SilentPrayApp(settings: settings));
    for (
      var i = 0;
      i < 20 && find.textContaining('Grand Mosque').evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
    }
    expect(find.text("You're at Grand Mosque"), findsOneWidget);

    inside = false;
    await tester.pump(const Duration(seconds: 5));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text("You're at Grand Mosque"), findsNothing);
    expect(find.text('Finding your location'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('pin renders to a PNG', (tester) async {
    final bytes = await tester.runAsync(
      () => renderPin(
        Icons.mosque,
        fill: Colors.blue,
        mark: Colors.white,
        pixelRatio: 2,
      ),
    );
    expect(bytes!.sublist(1, 4), 'PNG'.codeUnits);
  });

  testWidgets('permission and iPhone setup screens fit with large text', (
    tester,
  ) async {
    smallPhone(tester);
    final settings = await _settings();
    for (final screen in [
      PermissionScreen(settings: settings),
      const IphoneSetupScreen(iosMajor: 18),
      const IphoneSetupScreen(iosMajor: 27),
    ]) {
      await tester.pumpWidget(
        MaterialApp(theme: buildTheme(Brightness.light), home: screen),
      );
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(
      MaterialApp(home: PermissionScreen(settings: settings)),
    );
    await tester.scrollUntilVisible(find.text('Not now'), 200);
    expect(tester.takeException(), isNull);
  });

  testWidgets('iPhone setup offers what the iOS version can do', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Future<void> show(int major) => tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: IphoneSetupScreen(iosMajor: major),
      ),
    );
    await show(27);
    expect(find.text('Automatic at every place'), findsOneWidget);
    expect(find.text('One tap at every place'), findsNothing);
    await show(26);
    expect(find.text('Automatic at every place'), findsNothing);
    expect(find.text('One tap at every place'), findsOneWidget);
    expect(find.text('Automatic at a place you visit often'), findsOneWidget);
  });

  testWidgets('the panel shows the most urgent state', (tester) async {
    smallPhone(tester);
    final called = <String>[];
    final settings = await _settings({'religion': 'islam'});
    final mosque = parsePlaces(_json).first;
    Future<void> show({
      QuietStatus status = const QuietStatus(watching: 99),
      Trouble? trouble,
      Place? selected,
      bool listOpen = false,
      bool iPhone = false,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: Align(
              alignment: Alignment.bottomCenter,
              child: Panel(
                religion: Religion.islam,
                mode: QuietMode.vibrate,
                status: status,
                settings: settings,
                trouble: trouble,
                selected: selected,
                listOpen: listOpen,
                iPhone: iPhone,
                here: (lat: 6.9343, lng: 79.85),
                near: [mosque],
                maxHeight: 420,
                maxListHeight: 370,
                onRestore: () => called.add('restore'),
                onQuietNow: () => called.add('quiet'),
                onDoNotDisturb: () => called.add('dnd'),
                onSetUp: () {},
                onDirections: (p) => called.add('go ${p.id}'),
                onSelect: (p) => called.add('select ${p.id}'),
                onDeselect: () => called.add('close'),
                onRemove: (_) {},
                onListOpen: (open) => called.add('list $open'),
                onSizing: (_, metres) => called.add('size $metres'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
    }

    await show();
    expect(find.text('Nearest mosque'), findsOneWidget);
    expect(find.text('480 m'), findsOneWidget);
    await tap(find.text('Directions'));
    await tap(find.text('More nearby'));
    expect(called, ['go n1', 'list true']);
    await tester.pumpWidget(const SizedBox());
    await show();
    // Pulling the handle up opens the list too.
    await tester.dragFrom(
      tester.getTopLeft(find.byType(Panel)) + const Offset(160, 12),
      const Offset(0, -80),
    );
    await tester.pumpAndSettle();
    expect(called.last, 'list true');
    expect(called, hasLength(3));

    await show(
      trouble: Trouble(
        'Location is off',
        actions: [('Turn on location', () => called.add('on'))],
      ),
    );
    expect(find.text('Location is off'), findsOneWidget);
    expect(find.text('Grand Mosque'), findsOneWidget);
    expect(find.text('Directions'), findsNothing);

    await show(listOpen: true);
    expect(find.text('Mosques near you'), findsOneWidget);
    called.clear();
    await tap(find.byTooltip('Close'));
    expect(called, ['list false']);

    await show(selected: mosque, listOpen: true);
    expect(find.text('Mosque · 480 m'), findsOneWidget);
    expect(find.text('Circle size'), findsOneWidget);
    expect(find.text('120 m'), findsOneWidget);
    expect(find.text('Small circles can miss you indoors.'), findsNothing);
    called.clear();
    await tester.ensureVisible(find.byType(Slider));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(-300, 0));
    await tester.pump();
    expect(settings.radiusOf(mosque), 50);
    expect(called.first, startsWith('size '));
    expect(called.last, 'size null');
    expect(find.text('Small circles can miss you indoors.'), findsOneWidget);
    await tap(find.text('Go quiet here'));
    expect(settings.offIds, {'n1'});

    const reminder = QuietStatus(
      watching: 99,
      insideName: 'a Buddhist temple',
      remind: true,
    );
    await show(status: reminder, selected: mosque);
    expect(find.text('You are at a Buddhist temple'), findsOneWidget);
    expect(find.text('Your sound is on.'), findsOneWidget);
    called.clear();
    await tap(find.text('Go quiet until I leave'));
    expect(called, ['quiet']);
    await show(status: reminder, iPhone: true);
    expect(find.text('Turn on Do Not Disturb'), findsOneWidget);
    expect(find.text('Go quiet until I leave'), findsNothing);

    await show(
      status: const QuietStatus(insideName: 'Grand Mosque', quieted: true),
      trouble: const Trouble('Location is off'),
      selected: mosque,
    );
    expect(find.text('You are at Grand Mosque'), findsOneWidget);
    expect(find.text('Your phone is on vibrate'), findsOneWidget);
    called.clear();
    await tap(find.text('Turn sound back on'));
    expect(called, ['restore']);
  });

  test('directions open in the phone\'s maps', () {
    final place = parsePlaces(_json).first;
    expect(
      directionsUri(place, iPhone: false).toString(),
      'https://www.google.com/maps/dir/?api=1&destination=6.93,79.85',
    );
    expect(
      directionsUri(place, iPhone: true).toString(),
      'https://maps.apple.com/?daddr=6.93,79.85',
    );
  });
}
