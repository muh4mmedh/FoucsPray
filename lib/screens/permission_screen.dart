import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../settings.dart';
import '../theme.dart';
import 'iphone_setup_screen.dart';

/// Google Play requires this wording before background location is requested.
const locationDisclosure =
    'Silent Pray uses your location to notice when you arrive at a place of '
    'worship and quiet your phone, even when the app is closed or not in use.';

enum _Problem { locationOff, whileUsing, notifications, always, unavailable }

class PermissionScreen extends StatefulWidget {
  const PermissionScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<PermissionScreen> createState() => _PermissionScreenState();
}

class _PermissionScreenState extends State<PermissionScreen> {
  late final AppLifecycleListener _lifecycle;
  _Problem? _problem;
  bool _busy = false;
  bool _finished = false;

  bool get _iPhone => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _recheck);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// The user may have allowed access in the phone's settings.
  Future<void> _recheck() async {
    if (_busy || _problem == null) return;
    try {
      final allowed = await Permission.locationAlways.isGranted;
      if (!mounted || !allowed) return;
      if (_problem == _Problem.always) await _finish();
      if (_problem == _Problem.whileUsing) await _allow();
    } on MissingPluginException {
      // Nothing to read on this platform.
    } on PlatformException {
      // The next tap on the button asks again.
    }
  }

  /// Android and iOS only offer "always" after "while using" is granted.
  Future<void> _allow({bool skipNotifications = false}) async {
    if (_busy) return;
    setState(() => _busy = true);
    _Problem? problem;
    try {
      if (!await Permission.locationWhenInUse.serviceStatus.isEnabled) {
        problem = _Problem.locationOff;
      } else if (!(await Permission.locationWhenInUse.request()).isGranted) {
        problem = _Problem.whileUsing;
      } else if (!(await Permission.notification.request()).isGranted &&
          !skipNotifications) {
        problem = _Problem.notifications;
      } else if (!(await Permission.locationAlways.request()).isGranted) {
        problem = _Problem.always;
      }
    } on MissingPluginException {
      problem = _Problem.unavailable;
    } on PlatformException {
      problem = _Problem.unavailable;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
    });
    if (problem == null) await _finish();
  }

  Future<void> _finish() async {
    if (_finished) return;
    _finished = true;
    final navigator = Navigator.of(context);
    final pushed = navigator.canPop();
    if (!widget.settings.onboarded && _iPhone) {
      await navigator.push(
        MaterialPageRoute<void>(builder: (_) => const IphoneSetupScreen()),
      );
    }
    widget.settings.onboarded = true;
    if (pushed) navigator.pop();
  }

  String get _problemText => switch (_problem!) {
    _Problem.locationOff =>
      'Location is turned off on this phone. Turn it on, then try again.',
    _Problem.whileUsing =>
      'Location was not allowed, so the app cannot tell when you arrive. '
          'Allow it in the phone settings for this app.',
    _Problem.notifications =>
      _iPhone
          ? 'Without notifications the app cannot tell you that you have '
                'arrived. Allow them in settings.'
          : 'Without notifications you will not see when your phone is quiet. '
                'You can allow them in settings.',
    _Problem.always =>
      _iPhone
          ? 'Location is only allowed while the app is open. In settings, '
                'choose Location, then Always.'
          : 'Location is only allowed while the app is open. In settings, '
                'choose Permissions, Location, then Allow all the time.',
    _Problem.unavailable => 'This phone did not answer the permission request.',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final choose = _iPhone
        ? 'When your phone asks about location, allow it while using the app, '
              'then choose Change to Always Allow.'
        : 'When your phone asks about location, allow it while using the app, '
              'then choose Allow all the time.';

    return Scaffold(
      appBar: Navigator.of(context).canPop() ? AppBar() : null,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 32, 20, kGap),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Icon(
                Icons.location_on_outlined,
                size: 56,
                color: colors.primary,
              ),
            ),
            const SizedBox(height: 24),
            Semantics(
              header: true,
              child: Text(
                'Let the app notice when you arrive',
                style: theme.textTheme.headlineMedium,
              ),
            ),
            const SizedBox(height: kGap),
            Text(locationDisclosure, style: theme.textTheme.bodyLarge),
            const SizedBox(height: 12),
            Text(choose, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 12),
            Text(
              'Your location stays on this phone.',
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 32),
            if (_problem != null) ...[
              Semantics(
                liveRegion: true,
                child: Card(
                  color: colors.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(kGap),
                    child: Text(_problemText, style: theme.textTheme.bodyLarge),
                  ),
                ),
              ),
              const SizedBox(height: kGap),
            ],
            FilledButton(
              onPressed: _busy ? null : _allow,
              child: Text(_problem == null ? 'Allow location' : 'Try again'),
            ),
            const SizedBox(height: 12),
            if (_problem != null && _problem != _Problem.locationOff) ...[
              OutlinedButton(
                onPressed: openAppSettings,
                child: const Text('Open settings'),
              ),
              const SizedBox(height: 12),
            ],
            if (_problem == _Problem.notifications)
              TextButton(
                onPressed: _busy ? null : () => _allow(skipNotifications: true),
                child: const Text('Continue without notifications'),
              ),
            TextButton(
              onPressed: _busy ? null : _finish,
              child: const Text('Not now'),
            ),
          ],
        ),
      ),
    );
  }
}
