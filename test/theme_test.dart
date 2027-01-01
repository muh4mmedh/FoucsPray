import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:silent_pray/theme.dart';

double _ratio(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (max(x, y) + 0.05) / (min(x, y) + 0.05);
}

void main() {
  for (final brightness in Brightness.values) {
    test('${brightness.name} text has enough contrast', () {
      final c = buildTheme(brightness).colorScheme;
      final card = c.surfaceContainer;
      final pairs = {
        'ink on card': (c.onSurface, card),
        'ink on page': (c.onSurface, c.surface),
        'ink on tint': (c.onPrimaryContainer, c.primaryContainer),
        'muted on card': (c.onSurfaceVariant, card),
        'muted on page': (c.onSurfaceVariant, c.surface),
        'muted on tint': (c.onSurfaceVariant, c.primaryContainer),
        'accent on card': (c.primary, card),
        'accent on page': (c.primary, c.surface),
        'accent on tint': (c.onSecondaryContainer, c.secondaryContainer),
        'on accent': (c.onPrimary, c.primary),
        'soft on accent': (
          Color.alphaBlend(c.onPrimary.withValues(alpha: quietSoft), c.primary),
          c.primary,
        ),
      };
      for (final MapEntry(:key, :value) in pairs.entries) {
        expect(
          _ratio(value.$1, value.$2),
          greaterThanOrEqualTo(4.5),
          reason: key,
        );
      }
    });
  }

  test('the picture\'s accent colours', () {
    expect(
      buildTheme(Brightness.light).colorScheme.primary,
      const Color(0xFF0E5A4F),
    );
    expect(
      buildTheme(Brightness.dark).colorScheme.primary,
      const Color(0xFF86D9C6),
    );
    expect(
      buildTheme(Brightness.light).textTheme.bodyLarge!.fontFamily,
      'Figtree',
    );
  });
}
