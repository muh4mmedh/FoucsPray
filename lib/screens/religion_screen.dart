import 'package:material_ui/material_ui.dart';

import '../places.dart';
import '../settings.dart';
import '../theme.dart';

/// First screen, and also where the religion is changed later.
class ReligionScreen extends StatefulWidget {
  const ReligionScreen({super.key, required this.settings});

  final AppSettings settings;

  @override
  State<ReligionScreen> createState() => _ReligionScreenState();
}

class _ReligionScreenState extends State<ReligionScreen> {
  late Religion? _chosen = widget.settings.religion;

  void _continue() {
    final navigator = Navigator.of(context);
    widget.settings.religion = _chosen;
    if (navigator.canPop()) navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: Navigator.of(context).canPop() ? AppBar() : null,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 32, 20, kGap),
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      'Which places should be quiet?',
                      style: text.headlineMedium,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'You can change this later in settings.',
                    style: text.bodyMedium,
                  ),
                  const SizedBox(height: 24),
                  for (final religion in Religion.values) ...[
                    _Choice(
                      religion: religion,
                      selected: religion == _chosen,
                      onTap: () => setState(() => _chosen = religion),
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, kGap),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _chosen == null ? null : _continue,
                  child: const Text('Continue'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.religion,
    required this.selected,
    required this.onTap,
  });

  final Religion religion;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // With large text the icon sits above the words, so names keep the width.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 13;
    final places =
        religion.placesLabel[0].toUpperCase() +
        religion.placesLabel.substring(1);

    final icon = Icon(religion.icon, size: 32, color: colors.primary);
    final mark = Icon(
      selected ? Icons.check_circle : Icons.circle_outlined,
      color: selected ? colors.primary : colors.outline,
    );
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(religion.label, style: theme.textTheme.titleMedium),
        Text(places, style: theme.textTheme.bodyMedium),
      ],
    );

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: Card(
        color: selected ? colors.primaryContainer : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(kRadius),
          side: BorderSide(
            color: selected ? colors.primary : colors.outlineVariant,
            width: 2,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(kGap),
            child: stacked
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(children: [icon, const Spacer(), mark]),
                      const SizedBox(height: 8),
                      words,
                    ],
                  )
                : Row(
                    children: [
                      icon,
                      const SizedBox(width: kGap),
                      Expanded(child: words),
                      const SizedBox(width: 12),
                      mark,
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
