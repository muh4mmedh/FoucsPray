import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../quiet.dart';
import '../theme.dart';

/// Apple does not let an app turn Do Not Disturb on, so the user sets up
/// something that does.
class IphoneSetupScreen extends StatelessWidget {
  const IphoneSetupScreen({super.key, this.iosMajor});

  /// Read from the phone when null.
  final int? iosMajor;

  // iOS reports "Version 27.1 (Build ...)".
  int get _major =>
      iosMajor ??
      int.tryParse(
        RegExp(r'\d+').stringMatch(Platform.operatingSystemVersion) ?? '',
      ) ??
      0;

  Future<void> _open(BuildContext context, Future<bool> Function() open) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await open()) {
      messenger.showSnackBar(
        const SnackBar(content: Text('Could not open the Shortcuts app.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    // iOS 27 added automations that start from an app's notification.
    final automatic = _major >= 27;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, kGap),
          children: [
            Semantics(
              header: true,
              child: Text('Set up Do Not Disturb', style: text.headlineMedium),
            ),
            const SizedBox(height: 12),
            Text(
              automatic
                  ? 'iPhone apps cannot turn on Do Not Disturb themselves. Set '
                        'this up once and your iPhone does it at every place.'
                  : 'iPhone apps cannot turn on Do Not Disturb themselves. Set '
                        'this up once, then tap the notification when you '
                        'arrive.',
              style: text.bodyLarge,
            ),
            const SizedBox(height: 24),
            if (automatic)
              const _Steps(
                title: 'Automatic at every place',
                steps: [
                  'Open Shortcuts, tap Automations, the plus button, then Edit.',
                  'Under Apps, choose Notification. For the app, choose Silent '
                      'Pray.',
                  'Add a filter: Title contains Arrived at.',
                  'Add the action Set Focus. Turn Do Not Disturb on until you '
                      'leave.',
                  'Name it Silent Pray and check that the automation is on.',
                ],
              )
            else ...[
              const _Steps(
                title: 'One tap at every place',
                steps: [
                  'Open Shortcuts and start a new shortcut.',
                  'Name it Silent Pray, spelled exactly like that.',
                  'Add the action Set Focus.',
                  'Set it to turn Do Not Disturb on until you leave.',
                ],
              ),
              const SizedBox(height: kGap),
              const _Steps(
                title: 'Automatic at a place you visit often',
                steps: [
                  'Open the Settings app, then Focus, then Do Not Disturb.',
                  'Tap Add Schedule, then Location.',
                  'Search for the place and save it.',
                ],
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => _open(context, const Quiet().openShortcuts),
              child: const Text('Open Shortcuts'),
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () => _open(context, const Quiet().runShortcut),
              child: const Text('Try it'),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Steps extends StatelessWidget {
  const _Steps({required this.title, required this.steps});

  final String title;
  final List<String> steps;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(title, style: text.titleMedium),
            ),
            const SizedBox(height: 8),
            for (final (index, step) in steps.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${index + 1}.',
                      style: text.titleMedium!.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(step, style: text.bodyLarge)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
