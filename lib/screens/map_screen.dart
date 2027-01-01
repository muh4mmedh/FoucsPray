import 'dart:async';
import 'dart:io';
import 'dart:math' show Point, max, min;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../map_layers.dart';
import '../places.dart';
import '../quiet.dart';
import '../settings.dart';
import '../theme.dart';
import 'iphone_setup_screen.dart';
import 'panel.dart';
import 'permission_screen.dart';
import 'settings_screen.dart';

const _placesAsset = 'assets/places_lk.json';
const _mapHost = 'tiles.openfreemap.org';
const _lightStyle = 'https://tiles.openfreemap.org/styles/positron';
const _darkStyle = 'https://tiles.openfreemap.org/styles/fiord';

/// The whole of Sri Lanka, shown until the user's location is known.
const _sriLanka = CameraPosition(target: LatLng(7.87, 80.77), zoom: 6.3);

/// The room the pill and the settings button take under the status bar.
const _topBar = 68.0;

/// Opens outside the app.
Uri directionsUri(Place place, {required bool iPhone}) => iPhone
    ? Uri.parse('https://maps.apple.com/?daddr=${place.lat},${place.lng}')
    : Uri.parse(
        'https://www.google.com/maps/dir/?api=1'
        '&destination=${place.lat},${place.lng}',
      );

class MapScreen extends StatefulWidget {
  const MapScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

class _MapScreenState extends State<MapScreen> {
  static const _quiet = Quiet();

  late final AppLifecycleListener _lifecycle;

  List<Place>? _places;
  bool _loadFailed = false;

  QuietStatus? _status;
  String? _error;
  // Null means not known, which shows no warning.
  bool? _whileUsing;
  bool? _always;
  bool? _locationOn;
  bool? _dndAccess;
  bool? _batteryFree;
  // "Not now" on the battery card holds until the app is started again.
  static bool _batteryLater = false;
  bool _offline = false;

  /// Where the person is, as last heard from the map or the phone side.
  ({double lat, double lng})? _here;
  ({double lat, double lng})? _phoneHere;

  /// The places of the main religion, and the nearest of them.
  List<Place> _main = const [];
  List<Place> _near = const [];
  String? _selectedId;
  bool _listOpen = false;

  /// The place drawn with the heavier border, and a size still being chosen.
  (String, int, bool)? _focused;
  (String, int)? _sizing;

  double _panelHeight = 0;

  MapLibreMapController? _map;
  bool _styleReady = false;
  bool _layersReady = false;
  bool _centred = false;
  int _mapGeneration = 0;
  Brightness? _brightness;

  bool _syncing = false;
  bool _syncAgain = false;
  Timer? _poll;

  AppSettings get _settings => widget.settings;
  bool get _iPhone => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _onResume,
      onHide: _stopPolling,
    );
    _startPolling();
    _settings.addListener(_onSettingsChanged);
    _loadPlaces();
    _checkOnline();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final brightness = MediaQuery.platformBrightnessOf(context);
    if (_brightness != null && brightness != _brightness) {
      // A new style is on its way. Its layers are added when it has loaded.
      _styleReady = false;
      _layersReady = false;
    }
    _brightness = brightness;
  }

  @override
  void dispose() {
    _stopPolling();
    _lifecycle.dispose();
    _settings.removeListener(_onSettingsChanged);
    super.dispose();
  }

  Future<void> _loadPlaces() async {
    setState(() => _loadFailed = false);
    try {
      final places = parsePlaces(await rootBundle.loadString(_placesAsset));
      if (!mounted) return;
      setState(() {
        _places = places;
        _findMain();
      });
    } catch (error) {
      debugPrint('Could not load places: $error');
      if (mounted) setState(() => _loadFailed = true);
      return;
    }
    await _updateMap();
    await _sync();
  }

  void _onSettingsChanged() {
    setState(_findMain);
    _updateMap();
    _sync();
  }

  void _findMain() {
    _main = [
      for (final place in _settings.visiblePlaces(_places ?? const []))
        if (place.religion == _settings.religion) place,
    ];
    _findNear();
  }

  void _findNear() {
    final here = _here;
    _near = here == null
        ? const []
        : nearest(_main, here.lat, here.lng, count: 20);
  }

  /// Takes a newer position. Small wanderings are not worth a new search.
  void _moved(double lat, double lng) {
    final old = _here;
    if (old != null && distanceM(old.lat, old.lng, lat, lng) < 10) return;
    setState(() {
      _here = (lat: lat, lng: lng);
      _findNear();
    });
    _afterChange();
  }

  /// The phone side's position is only news when it differs from its last one.
  void _heard(QuietStatus? status) {
    final lat = status?.lat, lng = status?.lng;
    if (lat == null || lng == null) return;
    final old = _phoneHere;
    if (old != null && old.lat == lat && old.lng == lng) return;
    _phoneHere = (lat: lat, lng: lng);
    _moved(lat, lng);
  }

  /// The phone arrives and leaves while the card is on screen, so ask it often.
  void _startPolling() {
    _poll ??= Timer.periodic(const Duration(seconds: 5), (_) => _readStatus());
  }

  void _stopPolling() {
    _poll?.cancel();
    _poll = null;
  }

  Future<void> _readStatus() async {
    if (_places == null || _syncing) return;
    final QuietStatus? status;
    try {
      status = await _quiet.status();
    } on QuietException {
      return; // Keep the last card.
    }
    if (!mounted || _syncing || status == null) return;
    final old = _status;
    if (old != null &&
        old.watching == status.watching &&
        old.insideName == status.insideName &&
        old.quieted == status.quieted &&
        old.remind == status.remind &&
        old.lat == status.lat &&
        old.lng == status.lng) {
      return;
    }
    setState(() => _status = status);
    _heard(status);
    _afterChange();
  }

  Future<void> _onResume() async {
    _startPolling();
    final wasOffline = _offline;
    await _checkOnline();
    // A style that could not be fetched does not retry by itself.
    if (mounted && wasOffline && !_offline && !_styleReady) _rebuildMap();
    await _sync();
  }

  void _rebuildMap() {
    setState(() {
      _map = null;
      _styleReady = false;
      _layersReady = false;
      _mapGeneration++;
    });
  }

  Future<void> _checkOnline() async {
    var offline = false;
    try {
      await InternetAddress.lookup(_mapHost)
          .timeout(const Duration(seconds: 5));
    } catch (_) {
      offline = true;
    }
    if (mounted && offline != _offline) setState(() => _offline = offline);
  }

  /// Hands the active places to the phone and reads back what it is doing.
  /// Calls made while one is running are folded into one more run.
  Future<void> _sync() async {
    if (_places == null) return;
    if (_syncing) {
      _syncAgain = true;
      return;
    }
    _syncing = true;
    do {
      _syncAgain = false;
      await _syncOnce();
    } while (_syncAgain && mounted);
    _syncing = false;
  }

  Future<void> _syncOnce() async {
    if (!mounted) return;
    QuietStatus? status;
    String? error;
    try {
      status = await _quiet.configure(
        _settings.mode,
        _settings.activePlaces(_places!),
        reminders: _settings.reminderPlaces(_places!),
      );
    } on QuietException catch (e) {
      error = e.code;
      try {
        status = await _quiet.status();
      } on QuietException {
        // The first error is the one to show.
      }
    }

    bool? whileUsing, always, locationOn, dndAccess, batteryFree;
    try {
      whileUsing = await Permission.locationWhenInUse.isGranted;
      always = await Permission.locationAlways.isGranted;
      locationOn = await Permission.locationWhenInUse.serviceStatus.isEnabled;
      if (!_iPhone) {
        dndAccess = await Permission.accessNotificationPolicy.isGranted;
      }
      if (defaultTargetPlatform == TargetPlatform.android) {
        batteryFree = await Permission.ignoreBatteryOptimizations.isGranted;
      }
    } on MissingPluginException {
      // Nothing to read on this platform.
    } on PlatformException catch (e) {
      debugPrint('Permission check failed: ${e.code}');
    }

    if (!mounted) return;
    setState(() {
      _status = status;
      _error = error;
      _whileUsing = whileUsing;
      _always = always;
      _locationOn = locationOn;
      _dndAccess = dndAccess;
      _batteryFree = batteryFree;
    });
    _heard(status);
    await _afterChange();
  }

  Future<void> _quietNow() async {
    try {
      final status = await _quiet.quietNow();
      if (mounted && status != null) setState(() => _status = status);
    } on QuietException {
      await _sync();
    }
  }

  Future<void> _directions(Place place) async {
    final messenger = ScaffoldMessenger.of(context);
    var opened = false;
    try {
      opened = await launchUrl(
        directionsUri(place, iPhone: _iPhone),
        mode: LaunchMode.externalApplication,
      );
    } on PlatformException catch (e) {
      debugPrint('Directions failed: ${e.code}');
    } on MissingPluginException {
      // Nothing can open it here.
    }
    if (!opened) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open directions.')),
      );
    }
  }

  Future<void> _turnSoundBackOn() async {
    try {
      final status = await _quiet.restore();
      if (mounted && status != null) setState(() => _status = status);
    } on QuietException {
      await _sync();
    }
  }

  Future<void> _turnOnLocation() async {
    await _quiet.turnOnLocation();
    await _sync();
  }

  Future<void> _allowBattery() async {
    try {
      await Permission.ignoreBatteryOptimizations.request();
    } on PlatformException catch (e) {
      debugPrint('Battery request failed: ${e.code}');
    }
    await _sync();
  }

  Future<void> _turnOnDoNotDisturb() async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await _quiet.runShortcut()) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the Shortcuts app.')),
      );
    }
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));
    await _sync();
  }

  // Map.

  Place? _find(String? id) => id == null
      ? null
      : (_places ?? const <Place>[])
            .followedBy(_settings.customPlaces)
            .where((p) => p.id == id)
            .firstOrNull;

  /// The place the phone is in, as far as it is on the map.
  Place? get _insidePlace {
    final name = _status?.insideName, here = _here;
    if (name == null || here == null) return null;
    final named = _settings
        .visiblePlaces(_places ?? const [])
        .where((p) => p.title == name)
        .toList();
    return nearest(named, here.lat, here.lng).firstOrNull;
  }

  /// The tapped place, else the one the phone is in, else the nearest.
  Place? get _focus {
    final place = _find(_selectedId) ?? _insidePlace ?? _near.firstOrNull;
    if (place == null) return null;
    final sizing = _sizing;
    return place.withRadius(
      sizing != null && sizing.$1 == place.id
          ? sizing.$2
          : _settings.radiusOf(_find(place.id) ?? place),
    );
  }

  Future<void> _updateFocus() async {
    final map = _map;
    if (map == null || !_layersReady) return;
    final place = _focus;
    final off = _settings.offIds;
    final key = place == null
        ? null
        : (place.id, place.radius, off.contains(place.id));
    if (key == _focused) return;
    _focused = key;
    try {
      await setFocus(map, place, off);
    } on PlatformException catch (e) {
      debugPrint('Focus not drawn: ${e.code}');
    }
  }

  Future<void> _afterChange() async {
    await _updateFocus();
    await _centreOnce();
  }

  /// The first view: the person and the nearest place, above the panel.
  Future<void> _centreOnce() async {
    if (_centred || _here == null || _places == null || !_styleReady) return;
    _centred = true;
    // The panel has its new height after the next frame.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    await _setInsets();
    if (!mounted) return;
    final here = _here!;
    final first = _near.firstOrNull;
    if (first == null) {
      await _moveTo(LatLng(here.lat, here.lng), 14);
      return;
    }
    final size = MediaQuery.sizeOf(context);
    final free =
        size.height -
        MediaQuery.paddingOf(context).top -
        _topBar -
        _panelHeight;
    final view = frame(
      here.lat,
      here.lng,
      first.lat,
      first.lng,
      max(100, size.width - 96),
      // Room for the pin and its name.
      max(100, free - 96),
    );
    await _moveTo(LatLng(view.lat, view.lng), view.zoom);
  }

  /// Keeps the camera's centre in the part of the map that can be seen.
  Future<void> _setInsets() async {
    final map = _map;
    if (map == null || !_styleReady) return;
    try {
      await map.updateContentInsets(
        EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + _topBar,
          bottom: _panelHeight,
        ),
      );
    } on PlatformException catch (e) {
      debugPrint('Insets not set: ${e.code}');
    }
  }

  void _onPanelHeight(double height) {
    if (!mounted || height == _panelHeight) return;
    setState(() => _panelHeight = height);
    _setInsets();
  }

  Future<void> _moveTo(LatLng target, double zoom) async {
    final map = _map;
    if (map == null || !mounted) return;
    final update = CameraUpdate.newLatLngZoom(target, zoom);
    try {
      if (MediaQuery.disableAnimationsOf(context)) {
        await map.moveCamera(update);
      } else {
        await map.animateCamera(update);
      }
    } on PlatformException catch (e) {
      debugPrint('Camera move failed: ${e.code}');
    }
  }

  void _onMapCreated(MapLibreMapController map) {
    _map = map;
    map.onFeatureTapped.add((point, position, id, layerId, annotation) {
      if (!mounted) return;
      if (layerId == clusterLayer) {
        final zoom = map.cameraPosition?.zoom ?? _sriLanka.zoom;
        _moveTo(position, zoom + 2);
      } else if (layerId == pinLayer) {
        _select(id);
      }
    });
  }

  void _select(String? id) {
    setState(() {
      _selectedId = id;
      _sizing = null;
      _listOpen = false;
    });
    _updateFocus();
  }

  /// From the list or the compact row: show it on the map too.
  Future<void> _pick(Place place) async {
    _select(place.id);
    await WidgetsBinding.instance.endOfFrame;
    final zoom = _map?.cameraPosition?.zoom ?? 0;
    await _moveTo(LatLng(place.lat, place.lng), max(15, zoom));
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted) return;
    _styleReady = true;
    _layersReady = false;
    _focused = null;
    final colors = _colors;
    try {
      await _addPinImages();
      await addPlaceLayers(map, colors, _geoJson());
      _layersReady = true;
      // Settings or places may have changed while the layers were being added.
      await _updateMap();
    } on PlatformException catch (e) {
      // A newer style replaced this one; its own load adds everything again.
      debugPrint('Map layers not added: ${e.code}');
      return;
    }
    await _setInsets();
    await _centreOnce();
  }

  /// The colours of the current brightness, not ones part way through the
  /// theme's fade from light to dark.
  ColorScheme get _colors => buildTheme(_brightness!).colorScheme;

  Future<void> _addPinImages() => addPinImages(
    _map!,
    _settings.religion!,
    _colors,
    MediaQuery.devicePixelRatioOf(context),
  );

  Future<void> _updateMap() async {
    if (!mounted || !_layersReady || _map == null) return;
    try {
      await _addPinImages();
      await setPlaces(_map!, _geoJson());
    } on PlatformException catch (e) {
      debugPrint('Map not updated: ${e.code}');
    }
    _focused = null;
    await _updateFocus();
  }

  Map<String, dynamic> _geoJson() => placesGeoJson(
    _settings.visiblePlaces(_places ?? const []),
    _settings.offIds,
  );

  Future<void> _locate() async {
    if (_whileUsing == false) {
      await _push(PermissionScreen(settings: _settings));
      return;
    }
    final messenger = ScaffoldMessenger.of(context);
    LatLng? here;
    try {
      here = await _map?.requestMyLocationLatLng();
    } on PlatformException {
      here = null;
    }
    if (!mounted) return;
    if (here != null) _moved(here.latitude, here.longitude);
    final known = _here;
    if (here == null && known != null) here = LatLng(known.lat, known.lng);
    if (here == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Your location is not known yet.')),
      );
      return;
    }
    await _moveTo(here, 15);
  }

  Future<void> _addPlace(Point<double> point, LatLng position) async {
    final religion = _settings.religion!;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => _AddPlaceDialog(religion: religion),
    );
    if (name == null || !mounted) return;
    _settings.customPlaces = [
      ..._settings.customPlaces,
      Place(
        id: 'c${DateTime.now().millisecondsSinceEpoch}',
        religion: religion,
        name: name,
        lat: position.latitude,
        lng: position.longitude,
        radius: 100,
      ),
    ];
  }

  /// What stands in the way of the nearest place, most urgent first.
  Trouble? get _trouble {
    final status = _status;
    void allow() => _push(PermissionScreen(settings: _settings));
    if (_places == null && !_loadFailed) {
      return const Trouble('Loading places', busy: true);
    }
    if (_loadFailed) {
      return Trouble(
        'Could not load places',
        actions: [('Try again', _loadPlaces)],
      );
    }
    if (_always == false || _error == 'location_permission') {
      return Trouble(
        'Location is not allowed all the time',
        detail: 'The app cannot notice when you arrive.',
        icon: Icons.location_disabled_rounded,
        actions: [('Allow location', allow)],
      );
    }
    if (_locationOn == false || _error == 'location_off') {
      return Trouble(
        'Location is off',
        detail: 'The app cannot notice when you arrive.',
        icon: Icons.location_off_rounded,
        actions: [
          _iPhone
              ? ('Try again', _sync)
              : ('Turn on location', _turnOnLocation),
        ],
      );
    }
    if (_error != null) {
      return Trouble(
        'Could not start watching',
        detail: 'Your places are saved.',
        actions: [('Try again', _sync)],
      );
    }
    if (_offline) {
      return const Trouble(
        'The map needs internet. Quieting still works.',
        icon: Icons.cloud_off_rounded,
      );
    }
    if (status == null) {
      return Trouble(
        'Not watching yet',
        icon: Icons.info_outline_rounded,
        actions: [('Try again', _sync)],
      );
    }
    if (status.watching > 0 && _batteryFree == false && !_batteryLater) {
      return Trouble(
        'Let the app keep running',
        detail:
            'Some phones stop it to save battery. Then it cannot notice when '
            'you arrive.',
        icon: Icons.battery_alert_rounded,
        actions: [
          ('Allow', _allowBattery),
          ('Not now', () => setState(() => _batteryLater = true)),
        ],
      );
    }
    if (_main.isEmpty) {
      return const Trouble(
        'No places to watch',
        detail: 'Hold the map to add one.',
        icon: Icons.add_location_alt_rounded,
      );
    }
    if (_here == null) {
      return const Trouble('Finding your location', busy: true);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final dark = _brightness == Brightness.dark;
    // What the phone really does: without access it can only vibrate.
    final applied = _dndAccess == false ? QuietMode.vibrate : _settings.mode;
    final trouble = _trouble;
    final status = _status;
    final selected = _find(_selectedId);
    final covered =
        status != null && (status.quieted || status.insideName != null);
    final showingList = !covered && selected == null && _listOpen;
    final size = MediaQuery.sizeOf(context);
    final top = MediaQuery.paddingOf(context).top;
    // The pill, the settings button and the location button stay clear.
    final room = max(160.0, size.height - top - _topBar - 80);
    final ready =
        status != null && status.watching > 0 && trouble == null && !covered;

    final panel = Panel(
      religion: _settings.religion!,
      mode: applied,
      status: status,
      settings: _settings,
      trouble: trouble,
      selected: selected,
      here: _here,
      near: _near,
      listOpen: _listOpen,
      iPhone: _iPhone,
      maxHeight: room,
      maxListHeight: min(room, size.height * 0.65),
      onHeight: _onPanelHeight,
      onRestore: _turnSoundBackOn,
      onQuietNow: _quietNow,
      onDoNotDisturb: _turnOnDoNotDisturb,
      onSetUp: () => _push(const IphoneSetupScreen()),
      onDirections: _directions,
      onSelect: _pick,
      onDeselect: () => _select(null),
      onRemove: (place) {
        _select(null);
        _settings.removeCustomPlace(place.id);
      },
      onListOpen: (open) => setState(() => _listOpen = open),
      onSizing: (place, metres) {
        _sizing = metres == null ? null : (place.id, metres);
        _updateFocus();
      },
    );

    final style = dark ? const Color(0xFF2C364E) : const Color(0xFFF2F3F0);

    return PopScope(
      // Back closes what is open before it leaves the app.
      canPop: covered || (selected == null && !showingList),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (selected != null) {
          _select(null);
        } else {
          setState(() => _listOpen = false);
        }
      },
      child: Scaffold(
        body: Stack(
          children: [
            Positioned.fill(
              child: MapLibreMap(
                key: ValueKey(_mapGeneration),
                styleString: dark ? _darkStyle : _lightStyle,
                initialCameraPosition: _sriLanka,
                myLocationEnabled: _whileUsing == true,
                trackCameraPosition: true,
                rotateGesturesEnabled: false,
                tiltGesturesEnabled: false,
                // No annotation managers: all pins come from one source.
                annotationOrder: const [],
                attributionButtonPosition: AttributionButtonPosition.bottomLeft,
                attributionButtonMargins: Point(8, _panelHeight + 8),
                onMapCreated: _onMapCreated,
                onStyleLoadedCallback: _onStyleLoaded,
                onMapLongClick: _addPlace,
                onUserLocationUpdated: (location) => _moved(
                  location.position.latitude,
                  location.position.longitude,
                ),
              ),
            ),
            // Keeps the status bar readable over the map.
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: top + 64,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        style.withValues(alpha: 0.95),
                        style.withValues(alpha: 0),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: top + 8,
              left: 16,
              right: 16,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: ready
                          ? _Pill(
                              _iPhone
                                  ? 'Watching for your arrival'
                                  : 'Ready to go quiet',
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(width: 12),
                  _MapButton(
                    icon: Icons.settings_rounded,
                    label: 'Settings',
                    onPressed: () => _push(SettingsScreen(settings: _settings)),
                  ),
                ],
              ),
            ),
            if (!showingList || covered)
              AnimatedPositioned(
                duration: motion(context),
                curve: Curves.easeOut,
                right: 16,
                bottom: _panelHeight + 12,
                child: _MapButton(
                  icon: Icons.my_location_rounded,
                  label: 'Show my location',
                  onPressed: _locate,
                ),
              ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 560),
                  child: SizedBox(width: double.infinity, child: panel),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AddPlaceDialog extends StatefulWidget {
  const _AddPlaceDialog({required this.religion});

  final Religion religion;

  @override
  State<_AddPlaceDialog> createState() => _AddPlaceDialogState();
}

class _AddPlaceDialogState extends State<_AddPlaceDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Add a place here'),
      content: TextField(
        controller: _name,
        autofocus: true,
        maxLength: 60,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: '${widget.religion.singular} name',
        ),
        onSubmitted: (_) => _add(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        ValueListenableBuilder(
          valueListenable: _name,
          builder: (context, value, _) => TextButton(
            onPressed: value.text.trim().isEmpty ? null : _add,
            child: const Text('Add place'),
          ),
        ),
      ],
    );
  }
}

class _MapButton extends StatelessWidget {
  const _MapButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: kFloatingShadow,
      ),
      child: IconButton(
        icon: Icon(icon),
        tooltip: label,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          minimumSize: const Size.square(52),
          backgroundColor: colors.surfaceContainer,
          foregroundColor: colors.onSurface,
        ),
      ),
    );
  }
}

/// Says that arriving will be noticed.
class _Pill extends StatelessWidget {
  const _Pill(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // A label over the map: it grows with large text, but not without end.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Semantics(
        liveRegion: true,
        container: true,
        child: Container(
          constraints: const BoxConstraints(minHeight: 52),
          padding: const EdgeInsets.fromLTRB(16, 8, 20, 8),
          decoration: BoxDecoration(
            color: colors.surfaceContainer,
            borderRadius: BorderRadius.circular(26),
            boxShadow: kFloatingShadow,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.notifications_active_rounded,
                size: 22,
                color: colors.primary,
              ),
              const SizedBox(width: 10),
              Flexible(child: Text(label, style: theme.textTheme.titleSmall)),
            ],
          ),
        ),
      ),
    );
  }
}
