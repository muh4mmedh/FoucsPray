import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../settings.dart';
import '../theme.dart';
import 'iphone_setup_screen.dart';
import 'religion_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final AppLifecycleListener _lifecycle;

  /// Do Not Disturb access, Android only. Null until known.
  bool? _access;

  bool get _iPhone => defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _readAccess);
    _readAccess();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _readAccess() async {
    if (_iPhone) return;
    try {
      final granted = await Permission.accessNotificationPolicy.isGranted;
      if (mounted) setState(() => _access = granted);
    } on MissingPluginException {
      // Unknown here, so no warning is shown.
    } on PlatformException {
      // Same as above.
    }
  }

  Future<void> _setMode(QuietMode? mode) async {
    if (mode == null) return;
    widget.settings.mode = mode;
    if (mode != QuietMode.vibrate && _access == false) await _askAccess();
  }

  Future<void> _askAccess() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Allow Do Not Disturb access'),
        content: const Text(
          'Android needs your permission before an app can make the phone '
          'silent. On the next screen, turn on Silent Pray, then come back.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Open settings'),
          ),
        ],
      ),
    );
    if (agreed != true) return;
    try {
      await Permission.accessNotificationPolicy.request();
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    await _readAccess();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.settings,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(kGap, 0, kGap, 32),
            children: [
              ..._religion(context),
              ..._sound(context),
              ..._added(context),
              ..._about(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _heading(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 24, 4, 8),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  List<Widget> _religion(BuildContext context) {
    final religion = widget.settings.religion;
    return [
      _heading(context, 'Religion'),
      if (religion != null)
        Card(
          child: ListTile(
            leading: Icon(religion.icon),
            title: Text(religion.label),
            subtitle: const Text('Change'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ReligionScreen(settings: widget.settings),
              ),
            ),
          ),
        ),
    ];
  }

  List<Widget> _sound(BuildContext context) {
    final mode = widget.settings.mode;
    return [
      _heading(context, 'When you arrive'),
      if (_iPhone)
        Card(
          child: ListTile(
            leading: const Icon(Icons.do_not_disturb_on_outlined),
            title: const Text('Do Not Disturb'),
            subtitle: const Text('Set up the shortcut'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const IphoneSetupScreen(),
              ),
            ),
          ),
        )
      else
        Card(
          child: RadioGroup<QuietMode>(
            groupValue: mode,
            onChanged: _setMode,
            child: const Column(
              children: [
                RadioListTile(value: QuietMode.vibrate, title: Text('Vibrate')),
                RadioListTile(value: QuietMode.silent, title: Text('Silent')),
                RadioListTile(
                  value: QuietMode.dnd,
                  title: Text('Do Not Disturb'),
                ),
              ],
            ),
          ),
        ),
      if (!_iPhone && mode != QuietMode.vibrate && _access == false) ...[
        const SizedBox(height: 8),
        Text(
          'Without Do Not Disturb access the phone will vibrate instead.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: _askAccess,
            child: const Text('Allow access'),
          ),
        ),
      ],
    ];
  }

  List<Widget> _added(BuildContext context) {
    final places = widget.settings.customPlaces;
    return [
      _heading(context, 'Places you added'),
      Card(
        child: places.isEmpty
            ? const ListTile(
                leading: Icon(Icons.add_location_alt_outlined),
                title: Text('None yet'),
                subtitle: Text('Hold the map to add a missing place.'),
              )
            : Column(
                children: [
                  for (final place in places)
                    ListTile(
                      leading: Icon(place.religion.icon),
                      title: Text(place.title),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline),
                        tooltip: 'Remove ${place.title}',
                        onPressed: () =>
                            widget.settings.removeCustomPlace(place.id),
                      ),
                    ),
                ],
              ),
      ),
    ];
  }

  List<Widget> _about(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium;
    return [
      _heading(context, 'About'),
      Text(
        'No account is needed. Your religion, added places and location stay '
        'on this phone. The map provider can see which area you are viewing.',
        style: style,
      ),
      const SizedBox(height: 12),
      Text('Map data © OpenStreetMap contributors', style: style),
      Text('Map background by OpenFreeMap', style: style),
    ];
  }
}
