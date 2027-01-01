import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';

import '../places.dart';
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
      appBar: AppBar(),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.settings,
          builder: (context, _) => ListView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              Semantics(
                header: true,
                child: LargeTitle(
                  'Settings',
                  Theme.of(context).textTheme.headlineMedium!,
                ),
              ),
              ..._religion(context),
              ..._others(context),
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
    padding: const EdgeInsets.fromLTRB(4, 28, 4, 10),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
  );

  Widget _note(BuildContext context, String words) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 10, 4, 0),
    child: Text(words, style: Theme.of(context).textTheme.bodyMedium),
  );

  /// Large text needs the width more than the pictures.
  Widget? _tile(BuildContext context, IconData icon) =>
      MediaQuery.textScalerOf(context).scale(10) > 13 ? null : IconTile(icon);

  void _push(Widget screen) =>
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => screen));

  List<Widget> _religion(BuildContext context) {
    final religion = widget.settings.religion;
    return [
      _heading(context, 'Religion'),
      if (religion != null)
        Card(
          child: ListTile(
            leading: _tile(context, religion.icon),
            title: Text(religion.label),
            subtitle: const Text('Change'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _push(ReligionScreen(settings: widget.settings)),
          ),
        ),
    ];
  }

  List<Widget> _others(BuildContext context) {
    final settings = widget.settings;
    return [
      _heading(context, 'Other places of worship'),
      Card(
        child: SwitchListTile(
          title: const Text('Remind me to go quiet'),
          value: settings.remindOthers,
          onChanged: (on) => settings.remindOthers = on,
        ),
      ),
      _note(
        context,
        'You get a notification when you arrive at another religion\'s place.'
        '${_iPhone ? '' : ' Switching this off and on again brings back '
                  'places where you chose Not here.'}',
      ),
      _heading(context, 'Go quiet by itself at'),
      Card(
        child: Column(
          children: [
            for (final religion in Religion.values)
              if (religion != settings.religion)
                SwitchListTile(
                  secondary: _tile(context, religion.icon),
                  title: Text(religion.title),
                  value: settings.alsoQuiet.contains(religion),
                  onChanged: (on) => settings.alsoQuiet = on
                      ? settings.alsoQuiet.union({religion})
                      : settings.alsoQuiet.difference({religion}),
                ),
          ],
        ),
      ),
      _note(context, 'Useful for weddings, funerals and visits.'),
    ];
  }

  List<Widget> _sound(BuildContext context) {
    final mode = widget.settings.mode;
    return [
      _heading(context, 'When you arrive'),
      if (_iPhone)
        Card(
          child: ListTile(
            leading: _tile(context, Icons.do_not_disturb_on_rounded),
            title: const Text('Do Not Disturb'),
            subtitle: const Text('Set up the shortcut'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => _push(const IphoneSetupScreen()),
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
        _note(
          context,
          'Without Do Not Disturb access the phone will vibrate instead.',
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
            ? ListTile(
                leading: _tile(context, Icons.add_location_alt_rounded),
                title: const Text('None yet'),
                subtitle: const Text('Hold the map to add a missing place.'),
              )
            : Column(
                children: [
                  for (final place in places)
                    ListTile(
                      leading: _tile(context, place.religion.icon),
                      title: Text(place.title),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline_rounded),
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
    return [
      _heading(context, 'About'),
      _note(
        context,
        'No account is needed. Your religion, added places and location stay '
        'on this phone. The map provider can see which area you are viewing.',
      ),
      _note(
        context,
        'Map data © OpenStreetMap contributors\nMap background by OpenFreeMap',
      ),
    ];
  }
}
