import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/map_screen.dart';
import 'screens/permission_screen.dart';
import 'screens/religion_screen.dart';
import 'settings.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(
      ['Figtree'],
      await rootBundle.loadString('assets/fonts/OFL.txt'),
    );
  });
  runApp(SilentPrayApp(settings: await AppSettings.load()));
}

class SilentPrayApp extends StatelessWidget {
  const SilentPrayApp({super.key, required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Silent Pray',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      // Keeps the status bar readable on screens without an app bar.
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: Theme.of(context).brightness == Brightness.dark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        child: child!,
      ),
      home: ListenableBuilder(
        listenable: settings,
        builder: (context, _) {
          if (settings.religion == null) {
            return ReligionScreen(settings: settings);
          }
          if (!settings.onboarded) return PermissionScreen(settings: settings);
          return MapScreen(settings: settings);
        },
      ),
    );
  }
}
