import 'dart:async';
import 'dart:io';
import 'dart:math' show Point, max;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../places.dart';
import '../quiet.dart';
import '../settings.dart';
import '../theme.dart';
import 'iphone_setup_screen.dart';
import 'permission_screen.dart';
import 'settings_screen.dart';

const _placesAsset = 'assets/places_lk.json';
const _mapHost = 'tiles.openfreemap.org';
const _lightStyle = 'https://tiles.openfreemap.org/styles/liberty';
const _darkStyle = 'https://tiles.openfreemap.org/styles/dark';

/// The whole of Sri Lanka, shown until the user's location is known.
const _sriLanka = CameraPosition(target: LatLng(7.87, 80.77), zoom: 6.3);

const _source = 'places';
const _clusters = 'clusters';
const _counts = 'cluster-counts';
const _pins = 'pins';
const _pinImage = 'pin';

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
      setState(() => _places = places);
    } catch (error) {
      debugPrint('Could not load places: $error');
      if (mounted) setState(() => _loadFailed = true);
      return;
    }
    await _updateMap();
    await _sync();
  }

  void _onSettingsChanged() {
    setState(() {});
    _updateMap();
    _sync();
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
        old.lat == status.lat &&
        old.lng == status.lng) {
      return;
    }
    setState(() => _status = status);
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
    final lat = status?.lat, lng = status?.lng;
    if (lat != null && lng != null) await _centreOnce(LatLng(lat, lng));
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

  Future<void> _centreOnce(LatLng target) async {
    if (_centred || _map == null || !_styleReady) return;
    _centred = true;
    await _moveTo(target, 13);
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
      if (layerId == _clusters) {
        final zoom = map.cameraPosition?.zoom ?? _sriLanka.zoom;
        _moveTo(position, zoom + 2);
      } else if (layerId == _pins) {
        _showPlace(id);
      }
    });
  }

  Future<void> _onStyleLoaded() async {
    final map = _map;
    if (map == null || !mounted) return;
    _styleReady = true;
    _layersReady = false;
    final colors = _colors;
    try {
      await _addPinImage();
      await map.addSource(
        _source,
        GeojsonSourceProperties(
          data: _geoJson(),
          cluster: true,
          clusterRadius: 52,
          clusterMaxZoom: 13,
        ),
      );
      await map.addCircleLayer(
        _source,
        _clusters,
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
        _pins,
        const SymbolLayerProperties(
          iconImage: _pinImage,
          iconAllowOverlap: true,
          iconIgnorePlacement: true,
          iconOpacity: [
            'case',
            ['get', 'off'],
            0.45,
            1,
          ],
        ),
        filter: [
          '!',
          ['has', 'point_count'],
        ],
      );
      _layersReady = true;
      // Settings or places may have changed while the layers were being added.
      await _updateMap();
    } on PlatformException catch (e) {
      // A newer style replaced this one; its own load adds everything again.
      debugPrint('Map layers not added: ${e.code}');
      return;
    }
    final lat = _status?.lat, lng = _status?.lng;
    if (lat != null && lng != null) await _centreOnce(LatLng(lat, lng));
  }

  /// The colours of the current brightness, not ones part way through the
  /// theme's fade from light to dark.
  ColorScheme get _colors => buildTheme(_brightness!).colorScheme;

  Future<void> _addPinImage() async {
    final colors = _colors;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final bytes = await renderPin(
      _settings.religion!.icon,
      fill: colors.primary,
      mark: colors.onPrimary,
      pixelRatio: ratio,
    );
    await _map?.addImage(_pinImage, bytes, false, ratio);
  }

  Future<void> _updateMap() async {
    if (!mounted || !_layersReady || _map == null) return;
    try {
      await _addPinImage();
      await _map?.setGeoJsonSource(_source, _geoJson());
    } on PlatformException catch (e) {
      debugPrint('Map not updated: ${e.code}');
    }
  }

  Map<String, dynamic> _geoJson() {
    final off = _settings.offIds;
    return {
      'type': 'FeatureCollection',
      'features': [
        for (final place in _settings.visiblePlaces(_places ?? const []))
          {
            'type': 'Feature',
            'id': place.id,
            'properties': {'off': off.contains(place.id)},
            'geometry': {
              'type': 'Point',
              'coordinates': [place.lng, place.lat],
            },
          },
      ],
    };
  }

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
    final lat = _status?.lat, lng = _status?.lng;
    if (here == null && lat != null && lng != null) here = LatLng(lat, lng);
    if (here == null) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Your location is not known yet.')),
      );
      return;
    }
    await _moveTo(here, 15);
  }

  Future<void> _showPlace(String id) async {
    final place = _settings
        .visiblePlaces(_places ?? const [])
        .where((p) => p.id == id)
        .firstOrNull;
    if (place == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => PlaceSheet(place: place, settings: _settings),
    );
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

  @override
  Widget build(BuildContext context) {
    final dark = _brightness == Brightness.dark;
    // What the phone really does: without access it can only vibrate.
    final applied = _dndAccess == false ? QuietMode.vibrate : _settings.mode;

    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                MapLibreMap(
                  key: ValueKey(_mapGeneration),
                  styleString: dark ? _darkStyle : _lightStyle,
                  initialCameraPosition: _sriLanka,
                  myLocationEnabled: _whileUsing == true,
                  trackCameraPosition: true,
                  rotateGesturesEnabled: false,
                  tiltGesturesEnabled: false,
                  // No annotation managers: all pins come from one source.
                  annotationOrder: const [],
                  attributionButtonPosition:
                      AttributionButtonPosition.bottomLeft,
                  onMapCreated: _onMapCreated,
                  onStyleLoadedCallback: _onStyleLoaded,
                  onMapLongClick: _addPlace,
                  onUserLocationUpdated: (location) =>
                      _centreOnce(location.position),
                ),
                Positioned.fill(
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.all(kGap),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          _MapButton(
                            icon: Icons.settings_outlined,
                            label: 'Settings',
                            onPressed: () =>
                                _push(SettingsScreen(settings: _settings)),
                          ),
                          const Spacer(),
                          _MapButton(
                            icon: Icons.my_location,
                            label: 'Show my location',
                            onPressed: _locate,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: max(160, MediaQuery.sizeOf(context).height * 0.45),
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(12),
                child: AnimatedSize(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  alignment: Alignment.topCenter,
                  child: StatusCard(
                    religion: _settings.religion!,
                    mode: applied,
                    status: _status,
                    error: _error,
                    loading: _places == null,
                    loadFailed: _loadFailed,
                    needsPermission: _always == false,
                    locationOff: _locationOn == false,
                    offline: _offline,
                    iPhone: _iPhone,
                    batteryLimited: _batteryFree == false && !_batteryLater,
                    onAllowBattery: _allowBattery,
                    onBatteryLater: () => setState(() => _batteryLater = true),
                    onRestore: _turnSoundBackOn,
                    onAllow: () => _push(PermissionScreen(settings: _settings)),
                    onRetry: _loadFailed ? _loadPlaces : _sync,
                    onDoNotDisturb: _turnOnDoNotDisturb,
                    onSetUp: () => _push(const IphoneSetupScreen()),
                    onTurnOnLocation: _turnOnLocation,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The card under the map. It shows one state at a time, most urgent first.
class StatusCard extends StatelessWidget {
  const StatusCard({
    super.key,
    required this.religion,
    required this.mode,
    required this.status,
    required this.onRestore,
    required this.onAllow,
    required this.onRetry,
    required this.onDoNotDisturb,
    required this.onSetUp,
    required this.onTurnOnLocation,
    required this.onAllowBattery,
    required this.onBatteryLater,
    this.batteryLimited = false,
    this.error,
    this.loading = false,
    this.loadFailed = false,
    this.needsPermission = false,
    this.locationOff = false,
    this.offline = false,
    this.iPhone = false,
  });

  final Religion religion;
  final QuietMode mode;
  final QuietStatus? status;
  final String? error;
  final bool loading;
  final bool loadFailed;
  final bool needsPermission;
  final bool locationOff;
  final bool offline;
  final bool iPhone;
  final VoidCallback onRestore;
  final VoidCallback onAllow;
  final VoidCallback onRetry;
  final VoidCallback onDoNotDisturb;
  final VoidCallback onSetUp;
  final VoidCallback onTurnOnLocation;
  final bool batteryLimited;
  final VoidCallback onAllowBattery;
  final VoidCallback onBatteryLater;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final status = this.status;
    final inside = status?.insideName;

    var icon = Icons.notifications_off_outlined;
    String title;
    String? detail;
    var actions = <Widget>[];
    var highlight = false;
    var busy = false;

    Widget button(String label, VoidCallback onPressed) =>
        FilledButton(onPressed: onPressed, child: Text(label));

    if (status != null && status.quieted) {
      highlight = true;
      final what = switch (mode) {
        QuietMode.vibrate => 'On vibrate',
        QuietMode.silent => 'On silent',
        QuietMode.dnd => 'Do Not Disturb on',
      };
      title = inside == null ? what : '$what at $inside';
      actions = [button('Turn sound back on', onRestore)];
    } else if (inside != null) {
      highlight = true;
      icon = Icons.place_outlined;
      title = "You're at $inside";
      if (iPhone) {
        detail = 'Run your shortcut to turn on Do Not Disturb.';
        actions = [
          button('Turn on Do Not Disturb', onDoNotDisturb),
          TextButton(
            onPressed: onSetUp,
            child: const Text('Set up the shortcut'),
          ),
        ];
      } else {
        detail = 'Your sound is left as it is.';
      }
    } else if (loading && !loadFailed) {
      busy = true;
      title = 'Loading places';
    } else if (loadFailed) {
      icon = Icons.error_outline;
      title = 'Could not load places';
      actions = [button('Try again', onRetry)];
    } else if (needsPermission || error == 'location_permission') {
      icon = Icons.location_disabled;
      title = 'Location is not allowed all the time';
      detail = 'The app cannot notice when you arrive.';
      actions = [button('Allow location', onAllow)];
    } else if (locationOff || error == 'location_off') {
      icon = Icons.location_off_outlined;
      title = 'Location is off';
      detail = 'The app cannot notice when you arrive.';
      actions = iPhone
          ? [button('Try again', onRetry)]
          : [button('Turn on location', onTurnOnLocation)];
    } else if (error != null) {
      icon = Icons.error_outline;
      title = 'Could not start watching';
      detail = 'Your places are saved.';
      actions = [button('Try again', onRetry)];
    } else if (offline) {
      icon = Icons.cloud_off_outlined;
      title = 'The map needs internet. Quieting still works.';
    } else if (status == null) {
      icon = Icons.info_outline;
      title = 'Not watching yet';
      actions = [button('Try again', onRetry)];
    } else if (status.watching == 0) {
      if (status.lat == null) {
        busy = true;
        title = 'Finding your location';
      } else {
        title = 'No places to watch';
        detail = 'Hold the map to add one.';
      }
    } else if (batteryLimited) {
      icon = Icons.battery_alert_outlined;
      title = 'Let the app keep running';
      detail =
          'Some phones stop it to save battery. Then it cannot notice when '
          'you arrive.';
      actions = [
        button('Allow', onAllowBattery),
        TextButton(onPressed: onBatteryLater, child: const Text('Not now')),
      ];
    } else {
      final count = status.watching;
      title = count == 1
          ? 'Watching 1 place'
          : 'Watching $count ${religion.placesLabel}';
      detail = 'Hold the map to add a missing place.';
    }

    return Semantics(
      liveRegion: true,
      container: true,
      child: Card(
        key: ValueKey(title),
        color: highlight ? colors.primaryContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox.square(
                    dimension: 28,
                    child: busy
                        ? Padding(
                            padding: const EdgeInsets.all(3),
                            child: CircularProgressIndicator(
                              strokeWidth: 3,
                              // A still ring when motion is reduced.
                              value: MediaQuery.disableAnimationsOf(context)
                                  ? 0.7
                                  : null,
                            ),
                          )
                        : Icon(icon, size: 28, color: colors.primary),
                  ),
                  const SizedBox(width: kGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: theme.textTheme.titleMedium),
                        if (detail != null) ...[
                          const SizedBox(height: 4),
                          Text(detail, style: theme.textTheme.bodyMedium),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              for (final action in actions) ...[
                const SizedBox(height: 12),
                action,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// What a tapped pin shows.
class PlaceSheet extends StatelessWidget {
  const PlaceSheet({super.key, required this.place, required this.settings});

  final Place place;
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ListenableBuilder(
        listenable: settings,
        builder: (context, _) => SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, kGap),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(place.title, style: text.titleLarge),
              Text(
                place.isCustom
                    ? '${place.religion.singular}, added by you'
                    : place.religion.singular,
                style: text.bodyMedium,
              ),
              const SizedBox(height: kGap),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Go quiet here'),
                value: !settings.offIds.contains(place.id),
                onChanged: (on) => settings.offIds = on
                    ? settings.offIds.difference({place.id})
                    : settings.offIds.union({place.id}),
              ),
              if (place.isCustom) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    settings.removeCustomPlace(place.id);
                  },
                  child: const Text('Remove'),
                ),
              ],
            ],
          ),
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
    return IconButton(
      icon: Icon(icon),
      tooltip: label,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(52),
        backgroundColor: colors.surfaceContainer,
        foregroundColor: colors.primary,
        elevation: 2,
        shadowColor: Colors.black,
      ),
    );
  }
}

/// A round pin with the religion's icon, as a PNG the map can draw.
Future<Uint8List> renderPin(
  IconData icon, {
  required Color fill,
  required Color mark,
  required double pixelRatio,
}) async {
  const size = 40.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(pixelRatio);
  const centre = Offset(size / 2, size / 2);
  canvas.drawCircle(centre, size / 2, Paint()..color = mark);
  canvas.drawCircle(centre, size / 2 - 2.5, Paint()..color = fill);

  final glyph = TextPainter(
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: 22,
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
  final pixels = (size * pixelRatio).round();
  final image = await picture.toImage(pixels, pixels);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  picture.dispose();
  return data!.buffer.asUint8List();
}

String _hex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';
